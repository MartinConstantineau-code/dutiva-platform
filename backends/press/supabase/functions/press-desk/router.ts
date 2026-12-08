/* press-desk — the sweep (DESK.md; ARCHITECTURE.md, Edge-function contract).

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
import { secretEquals } from '../_shared/secretEqual.ts'
import {
  checkPrompts,
  MAX_PROMPTS_MANUAL,
  MAX_PROMPTS_PER_SWEEP,
  recordRun,
  type Scope,
  syncFeeds,
} from './sweep.ts'

export const LOCK_JOB = 'press-desk-sweep'
export const LOCK_TTL_SECONDS = 300

type R = Record<string, unknown>
const str = (v: unknown) => (typeof v === 'string' ? v : v == null ? '' : String(v))

export async function handle(req: Request, deps: Deps): Promise<Response> {
  if (req.method === 'OPTIONS') return new Response('ok')
  if (req.method !== 'POST') return fail('method_not_allowed', 405)
  let body: R
  try {
    const parsed = await req.json()
    if (!parsed || typeof parsed !== 'object' || Array.isArray(parsed)) return fail('bad_json', 400)
    body = parsed as R
  } catch {
    return fail('bad_json', 400)
  }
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
    const { data: orgs } = await deps.admin.from('press_orgs').select('id, name, website').order(
      'created_at',
      { ascending: true },
    )
    let promptBudget = MAX_PROMPTS_PER_SWEEP
    const runs: R[] = []
    for (const o of (orgs ?? []) as R[]) {
      const orgId = str(o.id)
      // An organization nobody belongs to any more is not swept.
      if (!members.has(orgId)) continue
      const scope: Scope = {
        db: deps.admin,
        orgId,
        org: { name: str(o.name), website: str(o.website) },
        meterUser: owners.get(orgId) ?? null,
        actor: null,
      }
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
    }
    return json({ kind, orgs: runs.length, runs })
  } finally {
    await deps.admin.rpc('press_release_lock', { p_job: LOCK_JOB, p_instance: instance })
  }
}
