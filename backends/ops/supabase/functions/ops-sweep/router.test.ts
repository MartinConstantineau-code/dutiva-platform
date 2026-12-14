/* ops-sweep end to end over the in-memory fake: the secret and the lease,
   one ops_sweep_runs row per run, each pass and its idempotence (run twice,
   the second finds nothing), a closing organization left alone but by the
   closures pass, and a failed pass that never stops the others. */
import { describe, it } from '@std/testing/bdd'
import { expect } from '@std/expect'
import { opsHarness, ORG, type Row } from '../_shared/testing/fakeDb.ts'
import { handle } from './router.ts'

const SECRET = 's3cret'
const OTHER = '55555555-5555-4555-8555-555555555555'

function sweepHarness() {
  const h = opsHarness({ OPS_SWEEP_SECRET: SECRET })
  const { db } = h
  let holder: string | null = null
  db.rpcs['ops_acquire_lock'] = (a) => {
    if (holder && holder !== a.p_instance) return false
    holder = String(a.p_instance)
    return true
  }
  db.rpcs['ops_release_lock'] = (a) => {
    if (holder === a.p_instance) holder = null
    return null
  }
  db.rpcs['ops_orgs_due_for_purge'] = () =>
    db.rows('organizations').filter((o) =>
      o.closing_requested_at != null && String(o.purge_after) <= h.clock.now.toISOString()
    ).map((o) => o.id)
  db.rpcs['ops_purge_org'] = (a) => {
    const id = String(a.p_org)
    const due = db.rows('organizations').some((o) =>
      o.id === id && o.closing_requested_at != null &&
      String(o.purge_after) <= h.clock.now.toISOString()
    )
    if (!due) return { error: 'not_due' }
    for (const t of Object.keys(db.tables)) {
      db.tables[t] = db.tables[t].filter((r) =>
        r.organization_id !== id && !(t === 'organizations' && r.id === id)
      )
    }
    db.seed('ops_org_deletions', { id })
    return {}
  }
  db.seed('organizations', {
    id: OTHER,
    name: 'Closing Co',
    default_locale: 'fr',
    closing_requested_at: '2026-10-01T00:00:00Z',
    purge_after: '2026-12-31T00:00:00Z',
  })
  db.seed('organization_members', {
    organization_id: OTHER,
    user_id: crypto.randomUUID(),
    role: 'owner',
    granted_modules: [],
    access_expires_at: null,
  })
  return { ...h, holder: () => holder, setHolder: (v: string | null) => (holder = v) }
}

type S = ReturnType<typeof sweepHarness>

const run = async (h: S, secret: string | null = SECRET, body: Row = { action: 'run-all' }) => {
  const res = await handle(
    new Request('https://fn.example/ops-sweep', {
      method: 'POST',
      headers: {
        'content-type': 'application/json',
        ...(secret ? { 'x-ops-sweep-secret': secret } : {}),
      },
      body: JSON.stringify(body),
    }),
    h.deps,
  )
  return { status: res.status, body: (await res.json()) as Row }
}
const passes = (r: { body: Row }) => r.body.passes as Record<string, Row>
const counts = (r: { body: Row }, pass: string) => (passes(r)[pass] as Row).counts as Row

describe('ops-sweep: who may run it', () => {
  it('refuses without the secret, with a wrong one, and when none is configured', async () => {
    const h = sweepHarness()
    expect((await run(h, null)).body).toEqual({ error: 'not_authorized' })
    expect((await run(h, 'guess')).status).toBe(401)
    const bare = opsHarness()
    const r = await handle(
      new Request('https://x/', {
        method: 'POST',
        headers: { 'x-ops-sweep-secret': '' },
        body: '{"action":"run-all"}',
      }),
      bare.deps,
    )
    expect(r.status).toBe(401)
    expect((await run(h, SECRET, { action: 'sync' })).body).toEqual({ error: 'unknown_action' })
    expect(h.db.writes).toHaveLength(0)
  })
  it('skips while another run holds the lease, and releases its own', async () => {
    const h = sweepHarness()
    h.setHolder('someone-else')
    expect((await run(h)).body).toEqual({ skipped: 'locked' })
    expect(h.db.rows('ops_sweep_runs')).toHaveLength(0)
    h.setHolder(null)
    const r = await run(h)
    expect(r.status).toBe(200)
    expect(h.holder()).toBeNull()
  })
  it('finishes an orphaned personal attachment cleanup before the passes', async () => {
    const h = sweepHarness()
    h.db.buckets['helm-chat-attachments'] = ['orphan.png']
    h.db.seed('ops_erasure_cleanups', {
      erased_user_id: '00000000-0000-0000-0000-000000000099',
      bucket: 'helm-chat-attachments',
      storage_keys: ['orphan.png'],
      attempts: 0,
    })
    const r = await run(h)
    expect(r.body.erasure).toEqual({ pending: 1, finished: 1, failed: 0 })
    expect(h.db.removedObjects).toEqual(['helm-chat-attachments/orphan.png'])
    expect(h.db.rows('ops_erasure_cleanups')).toHaveLength(0)
    expect(h.db.buckets['helm-chat-attachments']).toEqual([])
  })

  it('writes one run row: running, then finished with each pass and the status', async () => {
    const h = sweepHarness()
    const r = await run(h)
    const [row] = h.db.rows('ops_sweep_runs')
    expect(row.id).toBe(r.body.run_id)
    expect(row.status).toBe('ok')
    expect(Object.keys(row.passes as Row)).toEqual([
      'recurrence',
      'filings',
      'reminders',
      'dedupe',
      'closures',
    ])
    expect(row.finished_at).toBe('2026-11-23T15:00:00.000Z')
    expect(h.db.writesTo('ops_sweep_runs').map((w) => w.op)).toEqual(['insert', 'update'])
  })
})

describe('ops-sweep: recurrence', () => {
  it('a done recurring task gets one next instance, dated by its recurrence; never two', async () => {
    const h = sweepHarness()
    const [t] = h.db.seed('tasks', {
      organization_id: ORG,
      title: 'Weekly close',
      status: 'done',
      due_at: '2026-11-20T17:00:00.000Z',
      recurrence: { every: 1, unit: 'week' },
      assignee_member_id: h.people.member.memberId,
    })
    h.db.seed('tasks', {
      organization_id: OTHER,
      title: 'Closing org task',
      status: 'done',
      due_at: '2026-11-20T17:00:00.000Z',
      recurrence: { every: 1, unit: 'week' },
    })
    const r = await run(h)
    expect(counts(r, 'recurrence').tasks).toBe(1)
    const next = h.db.rows('tasks').find((x) => x.recurrence_of === t.id)!
    expect(next).toMatchObject({
      title: 'Weekly close',
      status: 'open',
      due_at: '2026-11-27T17:00:00.000Z',
      assignee_member_id: h.people.member.memberId,
    })
    expect(h.db.writesTo('tasks').every((w) => w.as === null)).toBe(true)
    expect(counts(await run(h), 'recurrence').tasks).toBe(0)
    expect(h.db.rows('tasks')).toHaveLength(3)
  })
  it('a late completion skips the missed weeks: one instance, not a stack', async () => {
    const h = sweepHarness()
    h.db.seed('tasks', {
      organization_id: ORG,
      title: 'Weekly close',
      status: 'done',
      due_at: '2026-09-01T17:00:00.000Z',
      recurrence: { every: 1, unit: 'week' },
    })
    await run(h)
    const open = h.db.rows('tasks').filter((x) => x.status === 'open')
    expect(open.map((x) => x.due_at)).toEqual(['2026-11-24T17:00:00.000Z'])
  })
  it('a series past its until ends; an open recurring task waits', async () => {
    const h = sweepHarness()
    h.db.seed('tasks', {
      organization_id: ORG,
      title: 'Ended',
      status: 'done',
      due_at: '2026-11-20T00:00:00.000Z',
      recurrence: { every: 1, unit: 'month', until: '2026-12-01' },
    }, {
      organization_id: ORG,
      title: 'Still open',
      status: 'open',
      due_at: '2026-11-20T00:00:00.000Z',
      recurrence: { every: 1, unit: 'day' },
    })
    const r = await run(h)
    expect(counts(r, 'recurrence')).toEqual({ tasks: 0, workflow_runs: 0, ended: 1 })
  })
  it('a recurring workflow fires when its interval has passed and the last run resolved', async () => {
    const h = sweepHarness()
    const [w] = h.db.seed('workflows', {
      organization_id: ORG,
      title: 'Month end',
      steps: [{ title: 'Reconcile' }, { title: 'Report' }],
      recurrence: { every: 1, unit: 'month' },
      active: true,
      created_at: '2026-09-01T00:00:00.000Z',
    })
    const [prev] = h.db.seed('workflow_runs', {
      organization_id: ORG,
      workflow_id: w.id,
      status: 'done',
      fired_at: '2026-10-01T00:00:00.000Z',
    })
    h.db.seed('tasks', {
      organization_id: ORG,
      title: 'Reconcile',
      status: 'open',
      source_type: 'workflow_run',
      source_id: prev.id,
    })
    const waiting = await run(h)
    expect(counts(waiting, 'recurrence').workflow_runs).toBe(0)
    h.db.rows('tasks')[0].status = 'done'
    const r = await run(h)
    expect(counts(r, 'recurrence').workflow_runs).toBe(1)
    const fresh = h.db.rows('workflow_runs').find((x) => x.id !== prev.id)!
    expect(fresh).toMatchObject({ status: 'done', ops_sweep_run_id: r.body.run_id })
    expect(
      h.db.rows('tasks').filter((x) => x.source_id === fresh.id).map((x) => x.title),
    ).toEqual(['Reconcile', 'Report'])
    expect(counts(await run(h), 'recurrence').workflow_runs).toBe(0)
  })
  it('a recurring workflow with no steps writes a failed run, never a silent skip', async () => {
    const h = sweepHarness()
    h.db.seed('workflows', {
      organization_id: ORG,
      title: 'Empty',
      steps: [],
      recurrence: { every: 1, unit: 'day' },
      active: true,
      created_at: '2026-11-01T00:00:00.000Z',
    })
    const r = await run(h)
    expect(h.db.rows('workflow_runs')[0]).toMatchObject({ status: 'failed', error: 'no_steps' })
    expect(r.body.status).toBe('partial')
  })
})

describe('ops-sweep: filings', () => {
  it('moves each filing by its date, makes one task per due filing, and leaves filed ones', async () => {
    const h = sweepHarness()
    const [due, late, far, filed] = h.db.seed('gov_filings', {
      organization_id: ORG,
      kind: 'annual_return',
      jurisdiction: 'CA-ON',
      due_at: '2026-12-10',
      status: 'upcoming',
    }, {
      organization_id: ORG,
      kind: 'gst',
      jurisdiction: '',
      due_at: '2026-11-01',
      status: 'due',
    }, {
      organization_id: ORG,
      kind: 'annual_return',
      jurisdiction: '',
      due_at: '2027-06-30',
      status: 'upcoming',
    }, {
      organization_id: ORG,
      kind: 'old',
      jurisdiction: '',
      due_at: '2026-01-01',
      status: 'filed',
      filed_at: '2026-01-01',
    })
    h.db.seed('gov_filings', {
      organization_id: OTHER,
      kind: 'closing',
      jurisdiction: '',
      due_at: '2026-11-01',
      status: 'upcoming',
    })
    const r = await run(h)
    const by = (id: unknown) => h.db.rows('gov_filings').find((f) => f.id === id)!.status
    expect([by(due.id), by(late.id), by(far.id), by(filed.id)]).toEqual([
      'due',
      'overdue',
      'upcoming',
      'filed',
    ])
    expect(counts(r, 'filings')).toEqual({ moved: 2, tasks: 2 })
    const tasks = h.db.rows('tasks').filter((t) => t.source_type === 'filing')
    expect(tasks.map((t) => [t.title, t.due_at, t.priority]).sort()).toEqual([
      ['File annual_return (CA-ON)', '2026-12-10T00:00:00Z', 'high'],
      ['File gst', '2026-11-01T00:00:00Z', 'high'],
    ])
    expect(counts(await run(h), 'filings')).toEqual({ moved: 0, tasks: 0 })
    expect(h.db.rows('gov_filings').find((f) => f.organization_id === OTHER)!.status).toBe(
      'upcoming',
    )
  })
})

describe('ops-sweep: reminders', () => {
  it('notifies in both languages, the right people, once per window', async () => {
    const h = sweepHarness()
    const p = h.people
    h.db.seed('tasks', {
      organization_id: ORG,
      title: 'Pay rent',
      status: 'open',
      due_at: '2026-11-24T09:00:00.000Z',
      assignee_member_id: p.member.memberId,
    }, {
      organization_id: ORG,
      title: 'Expired person’s task',
      status: 'open',
      due_at: '2026-11-22T09:00:00.000Z',
      assignee_member_id: p.expired.memberId,
    })
    h.db.seed('gov_filings', {
      organization_id: ORG,
      kind: 'gst',
      jurisdiction: '',
      due_at: '2026-11-01',
      status: 'overdue',
    })
    h.db.seed('approvals', {
      organization_id: ORG,
      subject_type: 'tasks',
      subject_id: crypto.randomUUID(),
      status: 'pending',
      requested_by_member_id: p.manager.memberId,
      created_at: '2026-11-20T00:00:00.000Z',
    })
    const r = await run(h)
    const notes = h.db.rows('notifications')
    const who = (kind: string) =>
      notes.filter((n) => n.kind === kind).map((n) =>
        Object.entries(p).find(([, x]) => x.memberId === n.member_id)![0]
      ).sort()
    expect(who('task_due')).toEqual(['member'])
    expect(who('task_overdue')).toEqual([])
    expect(who('filing_overdue')).toEqual([
      'admin',
      'consultant',
      'manager',
      'owner',
      'professional',
    ])
    expect(who('approval_waiting')).toEqual(['admin', 'owner'])
    const t = notes.find((n) => n.kind === 'task_due')!
    expect([t.title_en, t.title_fr, t.dedupe_key]).toEqual([
      'Due soon: Pay rent',
      'Bientôt dû : Pay rent',
      `task:${h.db.rows('tasks')[0].id}:2026-11-24`,
    ])
    expect(counts(r, 'reminders').notified).toBe(notes.length)
    const again = await run(h)
    expect(counts(again, 'reminders')).toEqual({ notified: 0, suppressed: notes.length })
    expect(h.db.rows('notifications')).toHaveLength(notes.length)
  })
})

describe('ops-sweep: dedupe and closures', () => {
  it('counts what looks duplicated and writes nothing', async () => {
    const h = sweepHarness()
    const hash = 'a'.repeat(64)
    h.db.seed('documents', {
      organization_id: ORG,
      title: 'A',
      status: 'active',
      content_hash: hash,
    }, {
      organization_id: ORG,
      title: 'B',
      status: 'draft',
      content_hash: hash,
    })
    h.db.seed(
      'crm_contacts',
      { organization_id: ORG, name: 'Zoé Tremblay', merged_into_id: null },
      {
        organization_id: ORG,
        name: 'zoe  tremblay!',
        merged_into_id: null,
      },
    )
    const r = await run(h)
    expect(counts(r, 'dedupe')).toEqual({ duplicate_documents: 1, possible_duplicate_contacts: 1 })
    expect(h.db.writes.filter((w) => w.table === 'documents' || w.table === 'crm_contacts'))
      .toHaveLength(0)
  })
  it('purges an organization closed 30 days ago: its files first, then its rows', async () => {
    const h = sweepHarness()
    h.db.buckets['org-documents'] = [`${OTHER}/doc/v1`, `${OTHER}/doc/v2`, `${ORG}/keep`]
    h.db.buckets['helm-chat-attachments'] = [`${OTHER}/a.png`]
    const early = await run(h)
    expect(counts(early, 'closures')).toEqual({ purged: 0, files: 0 })
    h.clock.now = new Date('2026-12-31T01:00:00Z')
    const r = await run(h)
    expect(counts(r, 'closures')).toEqual({ purged: 1, files: 3 })
    expect(h.db.removedObjects.sort()).toEqual([
      `helm-chat-attachments/${OTHER}/a.png`,
      `org-documents/${OTHER}/doc/v1`,
      `org-documents/${OTHER}/doc/v2`,
    ])
    expect(h.db.buckets['org-documents']).toEqual([`${ORG}/keep`])
    expect(h.db.rows('organizations').map((o) => o.id)).toEqual([ORG])
    expect(h.db.rows('ops_org_deletions').map((o) => o.id)).toEqual([OTHER])
    expect(counts(await run(h), 'closures')).toEqual({ purged: 0, files: 0 })
  })
})

describe('ops-sweep: a failed pass never stops the sweep', () => {
  it('records the failed pass, runs the rest, and reports partial', async () => {
    const h = sweepHarness()
    h.db.seed('tasks', {
      organization_id: ORG,
      title: 'Weekly close',
      status: 'done',
      due_at: '2026-11-20T17:00:00.000Z',
      recurrence: { every: 1, unit: 'week' },
    })
    h.db.failOn = (table, op) => table === 'gov_filings' && op === 'select'
    const r = await run(h)
    expect(r.body.status).toBe('partial')
    expect(passes(r).filings).toEqual({
      ok: false,
      counts: {},
      warnings: [{ error: 'read_failed:gov_filings' }],
    })
    expect(counts(r, 'recurrence').tasks).toBe(1)
    expect(h.db.rows('ops_sweep_runs')[0].status).toBe('partial')
  })
})
