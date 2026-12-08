/* The sweep's passes (MODULES.md, Cross-cutting machinery; ADR-0023
   decision 2), in order, each never fatal: a pass that throws is recorded
   as failed on the run and the next pass runs. All of them write as the
   server (the service role: no auth.uid(), so `created_by` stays null and
   the trail's actor is the server), and only over open organizations — a
   closing one is touched by the closures pass alone.

     recurrence  a recurring task's next instance once it is done (one at a
                 time: `recurrence_of` is unique), a recurring workflow's
                 next run when its interval has passed and the last run's
                 tasks are all resolved
     filings     each unfiled filing moved between upcoming, due (within 30
                 days) and overdue by its date — the only writer of those
                 three — and one task per filing once it is due
     reminders   in-app notifications, both languages from the server: a
                 task due within a day or late (its assignee), a filing due
                 or late (members who write governance), an approval waiting
                 two days (managers and up, not its requester); a repeat is
                 suppressed by (member, kind, dedupe key) for 7 days
     dedupe      counts what looks duplicated (documents by content hash,
                 contacts by folded name and company); it writes nothing —
                 the warning is the core's
     closures    an organization closed 30 days ago: its stored files (every
                 bucket, keys under `<org id>/`), then ops_purge_org

   Every pass is idempotent: run twice, the second run finds nothing to do.
   No model is called: the sweep's own writes are deterministic state. */

import type { Db, Deps } from '../_shared/deps.ts'
import { RANK, type Role } from '../_shared/reach.ts'
import { dedupeKey } from '../ops-ai/tools.ts'
import { filingStatus, nextAfter, parseRecurrence, step } from './recurrence.ts'

type Row = Record<string, unknown>
const str = (v: unknown) => (typeof v === 'string' ? v : v == null ? '' : String(v))

export const FILING_DUE_DAYS = 30
export const REMINDER_WINDOW_DAYS = 7
export const APPROVAL_WAIT_HOURS = 48
const PAGE = 1000

export interface PassResult {
  ok: boolean
  counts: Record<string, number>
  warnings: { id?: string; error: string }[]
}

interface Scope {
  admin: Db
  now: Date
  runId: string
  /** Open organizations: id → default locale. */
  open: Map<string, 'en' | 'fr'>
}

async function rows(
  q: PromiseLike<{ data: unknown; error: unknown }>,
  what: string,
): Promise<Row[]> {
  const { data, error } = await q
  if (error) throw new Error(`read_failed:${what}`)
  return (data ?? []) as Row[]
}

// The Supabase builder's own types are too deep to name here.
// deno-lint-ignore no-explicit-any
type Build = () => any

/** Every row a query matches, a page at a time: PostgREST caps one answer
    at its max_rows, so one big select would be cut short without a word. */
async function scan(build: Build, what: string): Promise<Row[]> {
  const out: Row[] = []
  for (let from = 0;; from += PAGE) {
    const { data, error } = await build().order('id').range(from, from + PAGE - 1)
    if (error) throw new Error(`read_failed:${what}`)
    const page = (data ?? []) as Row[]
    out.push(...page)
    if (page.length < PAGE) return out
  }
}

/** `scan` over an `in` list, a chunk at a time (a long list overflows a URL). */
async function scanIn(
  ids: unknown[],
  // deno-lint-ignore no-explicit-any
  build: (chunk: unknown[]) => any,
  what: string,
): Promise<Row[]> {
  const out: Row[] = []
  for (let i = 0; i < ids.length; i += 100) {
    out.push(...await scan(() => build(ids.slice(i, i + 100)), what))
  }
  return out
}

export async function openOrgs(admin: Db): Promise<Map<string, 'en' | 'fr'>> {
  const list = await scan(
    () => admin.from('organizations').select('id, default_locale').is('closing_requested_at', null),
    'organizations',
  )
  return new Map(list.map((o) => [str(o.id), o.default_locale === 'fr' ? 'fr' : 'en']))
}

/* ── recurrence ─────────────────────────────────────────────────────────── */

export async function passRecurrence(s: Scope): Promise<PassResult> {
  const out: PassResult = {
    ok: true,
    counts: { tasks: 0, workflow_runs: 0, ended: 0 },
    warnings: [],
  }
  const done = (await scan(
    () =>
      s.admin.from('tasks').select(
        'id, organization_id, title, assignee_member_id, due_at, priority, recurrence, links, updated_at',
      ).eq('status', 'done').not('recurrence', 'is', null),
    'tasks',
  )).filter((t) => s.open.has(str(t.organization_id)))
  if (done.length > 0) {
    const followed = new Set(
      (await scanIn(
        done.map((t) => t.id),
        (ids) => s.admin.from('tasks').select('id, recurrence_of').in('recurrence_of', ids),
        'tasks',
      )).map((t) => str(t.recurrence_of)),
    )
    for (const t of done) {
      if (followed.has(str(t.id))) continue
      const r = parseRecurrence(t.recurrence)
      if (!r) continue
      const base = new Date(str(t.due_at) || str(t.updated_at) || s.now.toISOString())
      const next = nextAfter(base, r, s.now)
      if (!next) {
        out.counts.ended++
        continue
      }
      const { error } = await s.admin.from('tasks').insert({
        organization_id: t.organization_id,
        title: t.title,
        assignee_member_id: t.assignee_member_id ?? null,
        due_at: next.toISOString(),
        priority: t.priority ?? 'normal',
        recurrence: t.recurrence,
        links: t.links ?? [],
        status: 'open',
        recurrence_of: t.id,
      })
      if (!error) out.counts.tasks++
      else if ((error as { code?: string }).code !== '23505') {
        out.warnings.push({ id: str(t.id), error: 'insert_failed' })
      }
    }
  }

  const workflows = (await scan(
    () =>
      s.admin.from('workflows').select('id, organization_id, steps, recurrence, created_at')
        .eq('active', true).not('recurrence', 'is', null),
    'workflows',
  )).filter((w) => s.open.has(str(w.organization_id)))
  if (workflows.length === 0) return out
  const runs = await scanIn(
    workflows.map((w) => w.id),
    (ids) =>
      s.admin.from('workflow_runs').select('id, workflow_id, fired_at').in('workflow_id', ids),
    'workflow_runs',
  )
  // The latest run of each workflow, whichever started it (the sweep or a hand).
  const last = new Map<string, Row>()
  for (const r of runs) {
    const k = str(r.workflow_id)
    if (!last.has(k) || str(r.fired_at) > str(last.get(k)!.fired_at)) last.set(k, r)
  }
  for (const w of workflows) {
    const r = parseRecurrence(w.recurrence)
    if (!r) continue
    const prev = last.get(str(w.id))
    const due = step(new Date(str(prev?.fired_at) || str(w.created_at)), r)
    if (due > s.now) continue
    if (r.until && due.toISOString().slice(0, 10) > r.until) {
      out.counts.ended++
      continue
    }
    if (prev) {
      const waiting = await rows(
        s.admin.from('tasks').select('id').eq('source_type', 'workflow_run').eq(
          'source_id',
          prev.id,
        )
          .in('status', ['open', 'in_progress', 'blocked']).limit(1),
        'tasks',
      )
      // Recurring work never stacks behind a dormant team.
      if (waiting.length > 0) continue
    }
    await fireRun(s, w, out)
  }
  return out
}

async function fireRun(s: Scope, w: Row, out: PassResult): Promise<void> {
  const steps = Array.isArray(w.steps) ? (w.steps as Row[]) : []
  const base = {
    organization_id: w.organization_id,
    workflow_id: w.id,
    fired_at: s.now.toISOString(),
    ops_sweep_run_id: s.runId,
  }
  if (steps.length === 0) {
    // A failed run is a failed row with its error, never a silent skip.
    await s.admin.from('workflow_runs').insert({ ...base, status: 'failed', error: 'no_steps' })
    out.warnings.push({ id: str(w.id), error: 'no_steps' })
    return
  }
  const { data: run, error } = await s.admin.from('workflow_runs').insert({
    ...base,
    status: 'running',
  }).select('id').single()
  if (error || !run) {
    out.warnings.push({ id: str(w.id), error: 'insert_failed' })
    return
  }
  const runId = str((run as Row).id)
  const { error: te } = await s.admin.from('tasks').insert(steps.map((st) => ({
    organization_id: w.organization_id,
    title: str(st.title),
    status: 'open',
    source_type: 'workflow_run',
    source_id: runId,
  })))
  if (te) {
    await s.admin.from('workflow_runs').update({ status: 'failed', error: 'tasks_failed' }).eq(
      'id',
      runId,
    )
    out.warnings.push({ id: str(w.id), error: 'tasks_failed' })
    return
  }
  await s.admin.from('workflow_runs').update({ status: 'done' }).eq('id', runId)
  out.counts.workflow_runs++
}

/* ── filings ────────────────────────────────────────────────────────────── */

const FILE_TITLE = {
  en: (kind: string, j: string) => `File ${kind}${j ? ` (${j})` : ''}`,
  fr: (kind: string, j: string) => `Déposer : ${kind}${j ? ` (${j})` : ''}`,
}

export async function passFilings(s: Scope): Promise<PassResult> {
  const out: PassResult = { ok: true, counts: { moved: 0, tasks: 0 }, warnings: [] }
  const today = s.now.toISOString().slice(0, 10)
  const filings = (await scan(
    () =>
      s.admin.from('gov_filings').select('id, organization_id, kind, jurisdiction, due_at, status')
        .neq('status', 'filed'),
    'gov_filings',
  )).filter((f) => s.open.has(str(f.organization_id)))
  const dueNow: Row[] = []
  for (const f of filings) {
    const want = filingStatus(str(f.due_at).slice(0, 10), today, FILING_DUE_DAYS)
    if (want !== f.status) {
      // Only from the status it was read in: a member's `filed` since wins.
      const { data, error } = await s.admin.from('gov_filings').update({ status: want }).eq(
        'id',
        f.id,
      ).eq('status', str(f.status)).select('id')
      if (error) out.warnings.push({ id: str(f.id), error: 'write_failed' })
      else if (((data ?? []) as unknown[]).length > 0) out.counts.moved++
    }
    if (want === 'due' || want === 'overdue') dueNow.push({ ...f, status: want })
  }
  if (dueNow.length === 0) return out
  const have = new Set(
    (await scanIn(
      dueNow.map((f) => f.id),
      (ids) =>
        s.admin.from('tasks').select('id, source_id').eq('source_type', 'filing').in(
          'source_id',
          ids,
        ),
      'tasks',
    )).map((t) => str(t.source_id)),
  )
  for (const f of dueNow) {
    if (have.has(str(f.id))) continue
    const lang = s.open.get(str(f.organization_id)) ?? 'en'
    const { error } = await s.admin.from('tasks').insert({
      organization_id: f.organization_id,
      title: FILE_TITLE[lang](str(f.kind), str(f.jurisdiction)).slice(0, 300),
      status: 'open',
      priority: 'high',
      due_at: `${str(f.due_at).slice(0, 10)}T00:00:00Z`,
      source_type: 'filing',
      source_id: f.id,
      links: [{ entity_type: 'gov_filings', entity_id: f.id }],
    })
    if (!error) out.counts.tasks++
    else if ((error as { code?: string }).code !== '23505') {
      out.warnings.push({ id: str(f.id), error: 'insert_failed' })
    }
  }
  return out
}

/* ── reminders ──────────────────────────────────────────────────────────── */

interface Notice {
  created_at: string
  organization_id: string
  member_id: string
  kind: string
  dedupe_key: string
  title_en: string
  title_fr: string
  body_en: string
  body_fr: string
  route_link: string
}

const clip = (t: string, n = 120) => (t.length > n ? `${t.slice(0, n - 1)}…` : t)

export async function passReminders(s: Scope): Promise<PassResult> {
  const out: PassResult = { ok: true, counts: { notified: 0, suppressed: 0 }, warnings: [] }
  const nowIso = s.now.toISOString()
  const members = (await scan(
    () =>
      s.admin.from('organization_members').select(
        'id, organization_id, role, granted_modules, access_expires_at',
      ),
    'organization_members',
  )).filter((m) =>
    s.open.has(str(m.organization_id)) &&
    (m.access_expires_at == null || str(m.access_expires_at) > nowIso)
  )
  const byId = new Map(members.map((m) => [str(m.id), m]))
  const byOrg = new Map<string, Row[]>()
  for (const m of members) {
    const k = str(m.organization_id)
    byOrg.set(k, [...(byOrg.get(k) ?? []), m])
  }
  const reachesWork = (m: Row) =>
    m.role !== 'consultant' || (m.granted_modules as string[] ?? []).includes('work')
  const writesGovernance = (m: Row) =>
    m.role === 'consultant'
      ? (m.granted_modules as string[] ?? []).includes('governance')
      : RANK[m.role as Role] >= RANK.professional
  const notices: Notice[] = []

  const tasks = await scan(
    () =>
      s.admin.from('tasks').select('id, organization_id, title, due_at, assignee_member_id').in(
        'status',
        ['open', 'in_progress', 'blocked'],
      ).not('assignee_member_id', 'is', null).lte(
        'due_at',
        new Date(s.now.getTime() + 86_400_000).toISOString(),
      ),
    'tasks',
  )
  for (const t of tasks) {
    const m = byId.get(str(t.assignee_member_id))
    if (!m || m.organization_id !== t.organization_id || !reachesWork(m)) continue
    const late = str(t.due_at) < nowIso
    const title = clip(str(t.title))
    notices.push({
      created_at: nowIso,
      organization_id: str(t.organization_id),
      member_id: str(m.id),
      kind: late ? 'task_overdue' : 'task_due',
      dedupe_key: `task:${str(t.id)}:${str(t.due_at).slice(0, 10)}`,
      title_en: late ? `Late: ${title}` : `Due soon: ${title}`,
      title_fr: late ? `En retard : ${title}` : `Bientôt dû : ${title}`,
      body_en: `Due ${str(t.due_at).slice(0, 10)}.`,
      body_fr: `Échéance le ${str(t.due_at).slice(0, 10)}.`,
      route_link: `/work/tasks/${str(t.id)}`,
    })
  }

  const filings = await scan(
    () =>
      s.admin.from('gov_filings').select('id, organization_id, kind, due_at, status').in('status', [
        'due',
        'overdue',
      ]),
    'gov_filings',
  )
  for (const f of filings) {
    const late = f.status === 'overdue'
    const kind = clip(str(f.kind), 80)
    for (const m of (byOrg.get(str(f.organization_id)) ?? []).filter(writesGovernance)) {
      notices.push({
        created_at: nowIso,
        organization_id: str(f.organization_id),
        member_id: str(m.id),
        kind: late ? 'filing_overdue' : 'filing_due',
        dedupe_key: `filing:${str(f.id)}:${str(f.status)}`,
        title_en: late ? `Filing late: ${kind}` : `Filing due: ${kind}`,
        title_fr: late ? `Déclaration en retard : ${kind}` : `Déclaration à déposer : ${kind}`,
        body_en: `Due ${str(f.due_at).slice(0, 10)}. Record it as filed once it is.`,
        body_fr: `Échéance le ${
          str(f.due_at).slice(0, 10)
        }. Consignez-la comme déposée une fois faite.`,
        route_link: `/entities/filings/${str(f.id)}`,
      })
    }
  }

  const approvals = await scan(
    () =>
      s.admin.from('approvals').select('id, organization_id, subject_type, requested_by_member_id')
        .eq('status', 'pending').lte(
          'created_at',
          new Date(s.now.getTime() - APPROVAL_WAIT_HOURS * 3_600_000).toISOString(),
        ),
    'approvals',
  )
  for (const a of approvals) {
    const what = str(a.subject_type).replace(/_/g, ' ')
    for (
      const m of (byOrg.get(str(a.organization_id)) ?? []).filter((x) =>
        RANK[x.role as Role] >= RANK.manager && x.id !== a.requested_by_member_id
      )
    ) {
      notices.push({
        created_at: nowIso,
        organization_id: str(a.organization_id),
        member_id: str(m.id),
        kind: 'approval_waiting',
        dedupe_key: `approval:${str(a.id)}`,
        title_en: `An approval is waiting (${what})`,
        title_fr: `Une approbation attend (${what})`,
        body_en: 'Waiting two days or more for a decision.',
        body_fr: 'En attente d’une décision depuis au moins deux jours.',
        route_link: `/work/approvals/${str(a.id)}`,
      })
    }
  }

  if (notices.length === 0) return out
  const since = new Date(s.now.getTime() - REMINDER_WINDOW_DAYS * 86_400_000).toISOString()
  const recent = await scan(
    () =>
      s.admin.from('notifications').select('member_id, kind, dedupe_key').in(
        'kind',
        [...new Set(notices.map((n) => n.kind))],
      ).gte('created_at', since).not('dedupe_key', 'is', null),
    'notifications',
  )
  const seen = new Set(recent.map((n) => `${str(n.member_id)}|${str(n.kind)}|${str(n.dedupe_key)}`))
  const fresh: Notice[] = []
  for (const n of notices) {
    const k = `${n.member_id}|${n.kind}|${n.dedupe_key}`
    if (seen.has(k)) {
      out.counts.suppressed++
      continue
    }
    seen.add(k)
    fresh.push(n)
  }
  for (let i = 0; i < fresh.length; i += 500) {
    const batch = fresh.slice(i, i + 500)
    const { error } = await s.admin.from('notifications').insert(batch)
    if (error) out.warnings.push({ error: 'insert_failed' })
    else out.counts.notified += batch.length
  }
  return out
}

/* ── dedupe ─────────────────────────────────────────────────────────────── */

export async function passDedupe(s: Scope): Promise<PassResult> {
  const out: PassResult = {
    ok: true,
    counts: { duplicate_documents: 0, possible_duplicate_contacts: 0 },
    warnings: [],
  }
  const docs = (await scan(
    () =>
      s.admin.from('documents').select('organization_id, content_hash').not(
        'content_hash',
        'is',
        null,
      )
        .neq('status', 'archived'),
    'documents',
  )).filter((d) => s.open.has(str(d.organization_id)))
  const hashes = new Map<string, number>()
  for (const d of docs) {
    const k = `${str(d.organization_id)}|${str(d.content_hash)}`
    hashes.set(k, (hashes.get(k) ?? 0) + 1)
  }
  out.counts.duplicate_documents = [...hashes.values()].filter((n) => n > 1).length
  const contacts = (await scan(
    () =>
      s.admin.from('crm_contacts').select('organization_id, name, company_id').is(
        'merged_into_id',
        null,
      ),
    'crm_contacts',
  )).filter((c) => s.open.has(str(c.organization_id)))
  const names = new Map<string, number>()
  for (const c of contacts) {
    const k = `${str(c.organization_id)}|${dedupeKey(str(c.name), '', str(c.company_id) || null)}`
    names.set(k, (names.get(k) ?? 0) + 1)
  }
  out.counts.possible_duplicate_contacts = [...names.values()].filter((n) => n > 1).length
  return out
}

/* ── closures ───────────────────────────────────────────────────────────── */

/** Every object key under `prefix`, folders walked (HR's purge worker). */
async function keysUnder(admin: Db, bucket: string, prefix: string): Promise<string[]> {
  const keys: string[] = []
  const folders = [prefix]
  while (folders.length > 0) {
    const folder = folders.pop()!
    for (let offset = 0;; offset += PAGE) {
      const { data, error } = await admin.storage.from(bucket).list(folder, {
        limit: PAGE,
        offset,
      })
      if (error) throw new Error(`storage_list_failed`)
      const items = (data ?? []) as { name: string; id: string | null }[]
      for (const item of items) {
        const path = `${folder}/${item.name}`
        if (item.id === null) folders.push(path)
        else keys.push(path)
      }
      if (items.length < PAGE) break
    }
  }
  return keys
}

async function removeFiles(admin: Db, org: string): Promise<number> {
  const { data: buckets, error } = await admin.storage.listBuckets()
  if (error) throw new Error('storage_list_failed')
  let removed = 0
  for (const b of buckets ?? []) {
    const keys = await keysUnder(admin, b.id, org)
    for (let i = 0; i < keys.length; i += PAGE) {
      const batch = keys.slice(i, i + PAGE)
      const { error: re } = await admin.storage.from(b.id).remove(batch)
      if (re) throw new Error('storage_remove_failed')
      removed += batch.length
    }
  }
  return removed
}

export async function passClosures(s: Scope): Promise<PassResult> {
  const out: PassResult = { ok: true, counts: { purged: 0, files: 0 }, warnings: [] }
  const { data: due, error } = await s.admin.rpc('ops_orgs_due_for_purge', {})
  if (error) throw new Error('read_failed:ops_orgs_due_for_purge')
  for (const org of (Array.isArray(due) ? due : []) as unknown[]) {
    const id = str(org)
    try {
      // Files first: a failed run leaves the organization whole, to retry.
      out.counts.files += await removeFiles(s.admin, id)
      const { data, error: pe } = await s.admin.rpc('ops_purge_org', { p_org: id })
      const v = (data ?? {}) as Row
      if (pe || v.error) throw new Error(str(v.error) || 'purge_failed')
      out.counts.purged++
    } catch (e) {
      out.warnings.push({ id, error: e instanceof Error ? e.message : 'purge_failed' })
    }
  }
  return out
}

/* ── the run ────────────────────────────────────────────────────────────── */

export const PASSES = ['recurrence', 'filings', 'reminders', 'dedupe', 'closures'] as const

export async function runPasses(
  deps: Deps,
  runId: string,
): Promise<{ status: 'ok' | 'partial' | 'failed'; passes: Record<string, PassResult> }> {
  const now = deps.now()
  const passes: Record<string, PassResult> = {}
  let open = new Map<string, 'en' | 'fr'>()
  let openOk = true
  try {
    open = await openOrgs(deps.admin)
  } catch {
    openOk = false
  }
  const s: Scope = { admin: deps.admin, now, runId, open }
  const fns: Record<(typeof PASSES)[number], (s: Scope) => Promise<PassResult>> = {
    recurrence: passRecurrence,
    filings: passFilings,
    reminders: passReminders,
    dedupe: passDedupe,
    closures: passClosures,
  }
  for (const name of PASSES) {
    if (!openOk && name !== 'closures') {
      passes[name] = { ok: false, counts: {}, warnings: [{ error: 'read_failed:organizations' }] }
      continue
    }
    try {
      passes[name] = await fns[name](s)
    } catch (e) {
      passes[name] = {
        ok: false,
        counts: {},
        warnings: [{ error: e instanceof Error ? e.message : 'pass_failed' }],
      }
    }
  }
  const all = Object.values(passes)
  const status = all.every((p) => !p.ok)
    ? 'failed'
    : all.some((p) => !p.ok || p.warnings.length > 0)
    ? 'partial'
    : 'ok'
  return { status, passes }
}
