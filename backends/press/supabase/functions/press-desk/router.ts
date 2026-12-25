/* press-desk — the sweep.

     sync-feeds     a member's "Sync now": pass 0 for their org, on their JWT
     check-prompts  a member's "Check now": pass 1 for their org, on their JWT
     run-all        pg_cron: both passes (kind 'daily') or pass 0 alone
                    (kind 'feeds') across every organization with members,
                    authorized by the x-press-sweep-secret header
                    (PRESS_SWEEP_SECRET, compared in constant time) and held
                    under one lease (press_acquire_lock, TTL 5 min) so an
                    overlapping run skips instead of double-ingesting.

   Each manual call writes one press_desk_runs row for its org; run-all
   writes one per organization swept, so every desk sees its own
   heartbeat. A member's manual runs are spaced (PRESS_DESK_COOLDOWN_SECONDS,
   default 60) so one person can't hammer the feeds or the model route. */

import { authenticate, requireMember } from '../_shared/auth.ts'
import type { Deps } from '../_shared/deps.ts'
import { fail, isUuid, json } from '../_shared/http.ts'
import { readJsonObjectAtMost } from '../_shared/httpBody.ts'
import { secretEquals } from '../_shared/secretEqual.ts'
import { processPressErasureCleanups } from '../_shared/erasureCleanup.ts'
import {
  checkPrompts,
  MAX_PROMPTS_MANUAL,
  MAX_PROMPTS_PER_SWEEP,
  recordRun,
  type Scope,
  SWEEP_TIME_BUDGET_MS,
  syncFeeds,
} from './sweep.ts'

export const LOCK_JOB = 'press-desk-sweep'
export const LOCK_TTL_SECONDS = 300

/** Hard outer transport bound for one desk-sweep envelope. Legitimate bodies
    are an action, organization/feed/prompt ids and small routing fields;
    this is an edge-memory ceiling, not an input policy. */
export const PRESS_DESK_REQUEST_LIMIT = 64 * 1024

interface OrgLease {
  instance: string
  busy: boolean
  error: boolean
}

/* One ingest per organization at a time. The cooldown row is
   written only after a run, so without this lease simultaneous manual
   requests (or a manual run during the cron pass) all pass the check. */
async function acquireOrgRun(deps: Deps, orgId: string): Promise<OrgLease> {
  const instance = crypto.randomUUID()
  const { data, error } = await deps.admin.rpc('press_acquire_lock', {
    p_job: `press-desk-org:${orgId}`,
    p_instance: instance,
    p_ttl_seconds: LOCK_TTL_SECONDS,
  })
  return { instance, busy: data !== true, error: !!error }
}

async function releaseOrgRun(deps: Deps, orgId: string, instance: string) {
  await deps.admin.rpc('press_release_lock', {
    p_job: `press-desk-org:${orgId}`,
    p_instance: instance,
  })
}

type R = Record<string, unknown>
const str = (v: unknown) => (typeof v === 'string' ? v : v == null ? '' : String(v))

interface PurgeOutcome {
  purged: number
  files: number
  warnings: R[]
}

/* Closing organizations whose 30 days have run out. Exact object keys are
   read before the SQL cascade; files go first so a storage failure leaves
   the organization whole for the next sweep, as HR's closure pass does. */
async function purgeDueOrgs(deps: Deps): Promise<PurgeOutcome> {
  const out: PurgeOutcome = { purged: 0, files: 0, warnings: [] }
  const { data: due, error } = await deps.admin.rpc('press_orgs_due_for_purge', {})
  if (error) return { ...out, warnings: [{ error: 'read_failed' }] }
  for (const org of (Array.isArray(due) ? due : []) as unknown[]) {
    const id = str(org)
    try {
      const groups: [string, string][] = [
        [
          'press_chat_attachments',
          deps.env('PRESS_ATTACHMENTS_BUCKET') ?? 'press-chat-attachments',
        ],
        ['press_assets', deps.env('PRESS_ASSETS_BUCKET') ?? 'press-assets'],
      ]
      const files: [string, string[]][] = []
      for (const [table, bucket] of groups) {
        const { data: rows, error: readError } = await deps.admin.from(table)
          .select('storage_key').eq('org_id', id)
        if (readError) throw new Error(`read_failed:${table}`)
        const keys = ((rows ?? []) as R[]).map((r) => str(r.storage_key)).filter((k) => k !== '')
        if (keys.length > 0) files.push([bucket, keys])
      }
      for (const [bucket, keys] of files) {
        const { error: removeError } = await deps.admin.storage.from(bucket).remove(keys)
        if (removeError) throw new Error('storage_remove_failed')
        out.files += keys.length
      }
      const { data, error: purgeError } = await deps.admin.rpc('press_purge_org', { p_org: id })
      const v = (data ?? {}) as R
      if (purgeError || v.error) throw new Error(str(v.error) || 'purge_failed')
      out.purged++
    } catch (e) {
      out.warnings.push({ id, error: e instanceof Error ? e.message : 'purge_failed' })
    }
  }
  return out
}

export async function handle(req: Request, deps: Deps): Promise<Response> {
  if (req.method === 'OPTIONS') return new Response('ok')
  if (req.method !== 'POST') return fail('method_not_allowed', 405)
  const read = await readJsonObjectAtMost(req, PRESS_DESK_REQUEST_LIMIT)
  if (read.kind === 'too_large') return fail('request_too_large', 413)
  if (read.kind === 'bad_json') return fail('bad_json', 400)
  const body = read.value
  if (body.action === 'run-all') return await runAll(req, deps, body)
  if (body.action !== 'sync-feeds' && body.action !== 'check-prompts') {
    return fail('unknown_action', 400)
  }

  const caller = await authenticate(req, deps)
  if (caller instanceof Response) return caller
  const m = await requireMember(caller, body.org_id)
  if (m instanceof Response) return m
  const one = body.action === 'sync-feeds' ? body.feed_id : body.prompt_id
  if (one !== undefined && one !== null && !isUuid(one)) return fail('bad_id', 400)

  const kind = body.action === 'sync-feeds' ? 'feeds' : 'prompts'
  const lease = await acquireOrgRun(deps, m.orgId)
  if (lease.error) return fail('lock_unavailable', 503)
  if (lease.busy) return fail('too_soon', 429, { retry_after_seconds: 30 })
  try {
    const cooldown = Number(deps.env('PRESS_DESK_COOLDOWN_SECONDS')) || 60
    const since = new Date(Date.now() - cooldown * 1000).toISOString()
    const { data: recent } = await deps.admin.from('press_desk_runs').select('id').eq(
      'org_id',
      m.orgId,
    ).eq('kind', kind)
      .gte('created_at', since).limit(1)
    if (((recent ?? []) as unknown[]).length > 0) {
      return fail('too_soon', 429, { retry_after_seconds: cooldown })
    }

    const { data: org } = await m.db.from('press_orgs').select('name, website').eq('id', m.orgId)
      .maybeSingle()
    const scope: Scope = {
      db: m.db,
      orgId: m.orgId,
      org: { name: str((org as R | null)?.name), website: str((org as R | null)?.website) },
      meterUser: m.userId,
      actor: m.userId,
      deadlineMs: Date.now() + SWEEP_TIME_BUDGET_MS,
    }
    const startedAt = Date.now()
    if (kind === 'feeds') {
      const pass = await syncFeeds(deps, scope, isUuid(one) ? one : undefined)
      const failedFeeds = new Set(pass.warnings.filter((w) => w.id).map((w) => w.id)).size
      const run = await recordRun(deps.admin, {
        orgId: m.orgId,
        kind,
        feedsPolled: pass.feedsPolled,
        itemsAdded: pass.itemsAdded,
        promptsChecked: 0,
        warnings: pass.warnings,
        startedAt,
        attempted: pass.feedsPolled,
        succeeded: pass.feedsPolled - failedFeeds,
      })
      return json({
        run_id: run.id,
        status: run.status,
        feeds_polled: pass.feedsPolled,
        items_added: pass.itemsAdded,
        warnings: pass.warnings,
      })
    }
    const pass = await checkPrompts(deps, scope, MAX_PROMPTS_MANUAL, isUuid(one) ? one : undefined)
    const run = await recordRun(deps.admin, {
      orgId: m.orgId,
      kind,
      feedsPolled: 0,
      itemsAdded: 0,
      promptsChecked: pass.promptsChecked,
      warnings: pass.warnings,
      startedAt,
      attempted: pass.results.length || (pass.warnings.length > 0 ? 1 : 0),
      succeeded: pass.promptsChecked,
    })
    return json({
      run_id: run.id,
      status: run.status,
      prompts_checked: pass.promptsChecked,
      results: pass.results,
      model: pass.model,
      warnings: pass.warnings,
    })
  } finally {
    await releaseOrgRun(deps, m.orgId, lease.instance)
  }
}

async function runAll(req: Request, deps: Deps, body: R): Promise<Response> {
  const secret = deps.env('PRESS_SWEEP_SECRET') ?? ''
  if (!secretEquals(req.headers.get('x-press-sweep-secret') ?? '', secret)) {
    return fail('not_authorized', 401)
  }
  const kind = body.kind === 'feeds' ? 'feeds' : 'daily'
  const instance = crypto.randomUUID()
  const { data: got, error: lockError } = await deps.admin.rpc('press_acquire_lock', {
    p_job: LOCK_JOB,
    p_instance: instance,
    p_ttl_seconds: LOCK_TTL_SECONDS,
  })
  // No lease, no sweep: two overlapping runs must never both ingest.
  if (lockError) return fail('lock_unavailable', 503)
  if (got !== true) return json({ skipped: 'locked' })
  try {
    // Erasure receipts are time-sensitive privacy work. Finish any exact-key
    // attachment cleanup the member-facing delete request could not.
    const erasure = await processPressErasureCleanups(deps.admin).catch(() => ({
      pending: 0,
      finished: 0,
      failed: 1,
    }))
    const purge = await purgeDueOrgs(deps)
    const { data: access } = await deps.admin.from('press_access').select(
      'org_id, user_id, role, granted_at',
    )
    const owners = new Map<string, string>()
    const members = new Set<string>()
    for (
      const a of ((access ?? []) as R[]).sort((x, y) =>
        str(x.granted_at).localeCompare(str(y.granted_at))
      )
    ) {
      members.add(str(a.org_id))
      if (a.role === 'owner' && !owners.has(str(a.org_id))) {
        owners.set(str(a.org_id), str(a.user_id))
      }
    }
    const { data: orgs } = await deps.admin.from('press_orgs').select(
      'id, name, website, closing_requested_at',
    ).order(
      'created_at',
      { ascending: true },
    )
    let promptBudget = MAX_PROMPTS_PER_SWEEP
    const sweepEndsAt = Date.now() + SWEEP_TIME_BUDGET_MS
    // A full sweep can legitimately not fit in its lease. Rotate the stable
    // order each hour so the organizations past the time budget are not
    // always the same ones.
    const ordered = ((orgs ?? []) as R[]).sort((a, b) => str(a.id).localeCompare(str(b.id)))
    const rotation = ordered.length === 0 ? 0 : Math.floor(Date.now() / 3_600_000) % ordered.length
    const sweepOrgs = [...ordered.slice(rotation), ...ordered.slice(0, rotation)]
    const runs: R[] = []
    for (const o of sweepOrgs) {
      if (Date.now() >= sweepEndsAt) break
      const orgId = str(o.id)
      // An organization nobody belongs to any more is not swept; neither is
      // one already closed for deletion.
      if (!members.has(orgId) || o.closing_requested_at != null) continue
      const scope: Scope = {
        db: deps.admin,
        orgId,
        org: { name: str(o.name), website: str(o.website) },
        meterUser: owners.get(orgId) ?? null,
        actor: null,
        deadlineMs: sweepEndsAt,
      }
      const orgLease = await acquireOrgRun(deps, orgId)
      if (orgLease.error) return fail('lock_unavailable', 503)
      if (orgLease.busy) continue
      try {
        const startedAt = Date.now()
        const feeds = await syncFeeds(deps, scope)
        const prompts = kind === 'daily'
          ? await checkPrompts(deps, scope, promptBudget)
          : { promptsChecked: 0, results: [], warnings: [], model: null }
        promptBudget -= prompts.results.length
        if (
          feeds.feedsPolled === 0 && prompts.results.length === 0 &&
          feeds.warnings.length + prompts.warnings.length === 0
        ) continue
        const warnings = [...feeds.warnings, ...prompts.warnings]
        const failedFeeds = new Set(feeds.warnings.filter((w) => w.id).map((w) => w.id)).size
        const run = await recordRun(deps.admin, {
          orgId,
          kind,
          feedsPolled: feeds.feedsPolled,
          itemsAdded: feeds.itemsAdded,
          promptsChecked: prompts.promptsChecked,
          warnings,
          startedAt,
          attempted: feeds.feedsPolled + prompts.results.length,
          succeeded: feeds.feedsPolled - failedFeeds + prompts.promptsChecked,
        })
        runs.push({
          org_id: orgId,
          run_id: run.id,
          status: run.status,
          feeds_polled: feeds.feedsPolled,
          items_added: feeds.itemsAdded,
          prompts_checked: prompts.promptsChecked,
          warnings: warnings.length,
        })
      } finally {
        await releaseOrgRun(deps, orgId, orgLease.instance)
      }
    }
    return json({
      kind,
      orgs: runs.length,
      runs,
      erasure,
      purged: purge.purged,
      purge_files: purge.files,
      purge_warnings: purge.warnings,
    })
  } finally {
    await deps.admin.rpc('press_release_lock', { p_job: LOCK_JOB, p_instance: instance })
  }
}
