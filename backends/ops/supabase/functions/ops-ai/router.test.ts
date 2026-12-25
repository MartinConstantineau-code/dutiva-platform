/* ops-ai end to end over the in-memory fake: who may call, the tier that
   decides which tools the model is told of, the gate on every action, the
   proposal's confirm and dismiss and their trail, drafts that land as drafts
   and undo, nothing transmitted, a crisis turn reaching no model, the claim
   check, the drafting ops, delete-account, and the telemetry's hygiene. */
import { describe, it } from '@std/testing/bdd'
import { expect } from '@std/expect'
import {
  MODEL_BASE,
  opsHarness,
  ORG,
  OTHER_ORG,
  post,
  type Row,
} from '../_shared/testing/fakeDb.ts'
import { canonicalJson, sha256Hex } from '../_shared/agentAuthorization.ts'
import { handle } from './router.ts'

type H = ReturnType<typeof opsHarness>

const call = async (h: H, body: Record<string, unknown>, role: string | null = 'member') => {
  const token = role === null ? null : (h.people[role]?.token ?? role)
  const res = await handle(post({ org_id: ORG, ...body }, token), h.deps)
  return { status: res.status, body: (await res.json()) as Record<string, unknown> }
}
const reply = (o: Record<string, unknown>) => JSON.stringify({ suggests: [], ...o })
const systemOf = (h: H, i = 0) =>
  String(((h.model.calls[i].body.messages as Row[])[0] as Row).content)
const toolIds = async (h: H, role: string) =>
  ((await call(h, { kind: 'tools' }, role)).body.tools as Row[]).map((t) => String(t.id))

describe('ops-ai: who may call', () => {
  it('refuses a caller who is not a member of org_id, before any model or write', async () => {
    const h = opsHarness()
    for (
      const kind of ['chat', 'tools', 'summary', 'confirm-proposal', 'draft-comms', 'chat_threads']
    ) {
      const r = await call(h, { kind, message: 'hello', purpose: 'x' }, 'stranger')
      expect([r.status, r.body]).toEqual([403, { error: 'not_a_member' }])
      const o = await handle(post({ kind, org_id: OTHER_ORG, message: 'hi' }, 'jwt-owner'), h.deps)
      expect(o.status).toBe(403)
    }
    expect(h.model.calls).toHaveLength(0)
    expect(h.db.writes).toHaveLength(0)
  })
  it('an expired member is not a member, nor is anyone in a closing organization', async () => {
    const h = opsHarness()
    expect((await call(h, { kind: 'tools' }, 'expired')).body).toEqual({ error: 'not_a_member' })
    h.db.rows('organizations')[0].closing_requested_at = '2026-11-20T00:00:00Z'
    expect((await call(h, { kind: 'tools' }, 'owner')).body).toEqual({ error: 'not_a_member' })
  })
  it('refuses a missing or forged token, a missing org_id and an unknown kind', async () => {
    const h = opsHarness()
    expect((await call(h, { kind: 'chat', message: 'hi' }, null)).status).toBe(401)
    expect((await call(h, { kind: 'chat', message: 'hi' }, 'forged')).status).toBe(401)
    const noOrg = await handle(post({ kind: 'tools' }, 'jwt-member'), h.deps)
    expect(await noOrg.json()).toEqual({ error: 'org_id_required' })
    expect((await call(h, { kind: 'send_email' })).body).toEqual({ error: 'unknown_kind' })
  })
})

describe('ops-ai: cloud AI off', () => {
  it('answers cloud_off before any model call when no provider is enabled', async () => {
    const h = opsHarness()
    h.db.rows('ai_model_providers')[0].status = 'inactive'
    const r = await call(h, { kind: 'chat', message: 'What is due?' }, 'member')
    expect([r.status, r.body]).toEqual([503, { error: 'cloud_off' }])
    expect(h.model.calls).toHaveLength(0)
  })
})

describe('ops-ai: the tier decides which tools exist for the model', () => {
  it('viewer: read tools only', async () => {
    const h = opsHarness()
    const r = await call(h, { kind: 'tools' }, 'viewer')
    expect(r.body.tier).toBe('viewer')
    expect((r.body.tools as Row[]).every((t) => t.risk === 'read')).toBe(true)
    expect((r.body.tools as Row[]).length).toBe(9)
  })
  it('member: read, draft and commit within the floors (no finance or governance commit)', async () => {
    const h = opsHarness()
    const ids = await toolIds(h, 'member')
    expect(ids).toContain('tasks.create')
    expect(ids).toContain('comms.draft')
    expect(ids).not.toContain('finance.log_decision')
    expect(ids).not.toContain('governance.record_filed')
    expect(ids).not.toContain('team.invite')
    const pro = await toolIds(h, 'professional')
    expect(pro).toContain('finance.log_decision')
    expect(pro).toContain('governance.record_filed')
    expect(pro).not.toContain('team.invite')
  })
  it('owner and admin: the full registry, the member-administering tool included', async () => {
    const h = opsHarness()
    for (const role of ['owner', 'admin']) {
      const ids = await toolIds(h, role)
      expect(ids).toContain('team.invite')
      expect(ids.length).toBe(28)
    }
  })
  it('consultant: read and draft in the granted modules only, never a commit', async () => {
    const h = opsHarness()
    const r = await call(h, { kind: 'tools' }, 'consultant')
    const tools = r.body.tools as Row[]
    expect(tools.some((t) => t.risk === 'commit')).toBe(false)
    expect(tools.map((t) => t.id).sort()).toEqual([
      'comms.draft',
      'entities.list',
      'governance.filings',
      'memory.propose',
      'relationships.find_contacts',
      'relationships.pipeline',
    ])
  })
  it('never-tools are never defined', async () => {
    const h = opsHarness()
    const ids = await toolIds(h, 'owner')
    for (const id of ids) {
      expect(id).not.toMatch(/send|transmit|delete|remove|approve|decide|certify|publish/)
    }
  })
  it("a viewer's prompt names no tool that writes", async () => {
    const h = opsHarness()
    h.model.reply(reply({ reply: 'You have nothing due.' }))
    const r = await call(h, { kind: 'chat', message: 'What is due?' }, 'viewer')
    expect(r.status).toBe(200)
    const sys = systemOf(h)
    expect(sys).toContain('work.tasks [read]')
    expect(sys).not.toMatch(/\[(draft|commit)\]/)
    expect(sys).not.toContain('tasks.create')
  })
})

describe('ops-ai: the gate on every action', () => {
  it('a viewer cannot get a commit tool, even when the model names one', async () => {
    const h = opsHarness()
    h.model.reply(reply({
      reply: 'Here is what I would do.',
      actions: [{ tool: 'tasks.create', params: { title: 'Call the bank' } }],
    }))
    const r = await call(h, { kind: 'chat', message: 'Make a task to call the bank' }, 'viewer')
    expect(r.body.actions).toEqual([{
      kind: 'refused',
      tool_id: 'tasks.create',
      error: 'not_in_tier',
    }])
    expect(h.db.rows('helm_proposals')).toHaveLength(0)
    expect(h.db.rows('tasks')).toHaveLength(0)
    expect(h.db.rows('agent_audit').map((a) => [a.outcome, a.refusal_reason])).toEqual([
      ['refused', 'not_in_tier'],
    ])
  })
  it('a consultant out of scope: no read, no draft, no summary outside the granted modules', async () => {
    const h = opsHarness()
    h.model.reply(
      reply({ reply: '', reads: [{ tool: 'work.tasks', params: {} }] }),
      reply({ reply: 'I cannot see the task list.' }),
    )
    const r = await call(h, { kind: 'chat', message: 'List the tasks' }, 'consultant')
    expect(r.status).toBe(200)
    const second = JSON.stringify(h.model.calls[1].body.messages)
    expect(second).toContain('not_in_tier')
    expect(h.db.writes.filter((w) => w.table === 'tasks')).toHaveLength(0)
    expect((await call(h, { kind: 'draft-plan', goal: 'Close the month' }, 'consultant')).body)
      .toEqual({ error: 'not_in_tier' })
    expect((await call(h, { kind: 'summary', scope: 'work' }, 'consultant')).body).toEqual({
      error: 'not_allowed',
    })
    // The standing context carries no module the consultant isn't granted.
    expect(systemOf(h)).not.toContain('Open tasks')
    expect(systemOf(h)).toContain('Companies')
  })
  it('undeclared params are rejected, not ignored', async () => {
    const h = opsHarness()
    h.model.reply(reply({
      reply: 'Proposed.',
      actions: [{ tool: 'tasks.create', params: { title: 'x', status: 'done' } }],
    }))
    const r = await call(h, { kind: 'chat', message: 'Make a task' })
    expect(r.body.actions).toEqual([{
      kind: 'refused',
      tool_id: 'tasks.create',
      error: 'bad_params',
      detail: 'status',
    }])
  })
})

describe('ops-ai: a commit is a confirm card; it runs only on confirm, as the confirmer', () => {
  const propose = async (h: H, role = 'member') => {
    h.model.reply(reply({
      reply: 'Once you confirm, the task is created.',
      actions: [{
        tool: 'tasks.create',
        params: { title: 'Renew the lease', due_at: '2026-12-01T00:00:00Z' },
      }],
    }))
    const r = await call(h, { kind: 'chat', message: 'Make a task to renew the lease' }, role)
    return (r.body.actions as Row[])[0]
  }

  it('files a proposal, writes nothing, and executes on confirm under the member’s own client', async () => {
    const h = opsHarness()
    const card = await propose(h)
    expect(card).toMatchObject({
      kind: 'proposal',
      tool_id: 'tasks.create',
      summary_en: 'Create the task "Renew the lease", due 2026-12-01',
      summary_fr: 'Créer la tâche « Renew the lease », échéance le 2026-12-01',
    })
    const [p] = h.db.rows('helm_proposals')
    expect(p).toMatchObject({
      status: 'proposed',
      origin: 'chat',
      member_id: h.people.member.memberId,
    })
    expect(h.db.writesTo('helm_proposals')[0].as).toBeNull()
    expect(h.db.rows('tasks')).toHaveLength(0)

    const c = await call(h, { kind: 'confirm-proposal', proposal_id: card.proposal_id })
    expect(c.status).toBe(200)
    expect(c.body.status).toBe('executed')
    const [task] = h.db.rows('tasks')
    expect(task).toMatchObject({ title: 'Renew the lease', organization_id: ORG, status: 'open' })
    expect(h.db.writesTo('tasks')[0].as).toBe('jwt-member')
    expect(c.body.result).toEqual({ task_id: task.id })
    expect(h.db.rows('helm_proposals')[0]).toMatchObject({ status: 'executed' })
    expect(h.db.rows('agent_audit').map((a) => [a.tool_id, a.outcome, a.proposal_id])).toEqual([
      ['tasks.create', 'executed', card.proposal_id],
    ])
    expect((await call(h, { kind: 'confirm-proposal', proposal_id: card.proposal_id })).body)
      .toEqual({ proposal_id: card.proposal_id, status: 'executed', result: { task_id: task.id } })
  })
  it('recovers a lost execution receipt without duplicating the committed write', async () => {
    const h = opsHarness()
    const card = await propose(h)
    let proposalUpdates = 0
    h.db.failOn = (table, op) => {
      if (table !== 'helm_proposals' || op !== 'update') return false
      proposalUpdates += 1
      return proposalUpdates === 2
    }

    const first = await call(h, { kind: 'confirm-proposal', proposal_id: card.proposal_id })
    expect(first.status).toBe(502)
    expect(h.db.rows('helm_proposals')[0].status).toBe('confirmed')
    expect(h.db.rows('tasks')).toHaveLength(1)

    const inFlight = await call(h, { kind: 'confirm-proposal', proposal_id: card.proposal_id })
    expect(inFlight.status).toBe(409)
    expect(inFlight.body).toEqual({ error: 'execution_in_progress' })
    expect(h.db.rows('tasks')).toHaveLength(1)

    h.db.failOn = null
    h.db.rows('helm_proposals')[0].decided_at = new Date(h.clock.now.getTime() - 10 * 60_000)
      .toISOString()
    h.db.rows('helm_proposals')[0].execution_lease_at = h.db.rows('helm_proposals')[0].decided_at
    const second = await call(h, { kind: 'confirm-proposal', proposal_id: card.proposal_id })
    expect(second.status).toBe(200)
    expect(second.body.status).toBe('executed')
    expect(h.db.rows('tasks')).toHaveLength(1)
    expect(h.db.rows('helm_proposals')[0].status).toBe('executed')
  })
  it('recovers a lost update receipt without a second compare-write', async () => {
    const h = opsHarness()
    const [task] = h.db.seed('tasks', { organization_id: ORG, title: 'Close the books', status: 'open' })
    h.model.reply(reply({
      reply: 'Once you confirm, the task closes.',
      actions: [{ tool: 'tasks.set_status', params: { task_id: task.id, status: 'done' } }],
    }))
    const r = await call(h, { kind: 'chat', message: 'Close the books' })
    const card = (r.body.actions as Row[])[0]
    let proposalUpdates = 0
    h.db.failOn = (table, op) => {
      if (table !== 'helm_proposals' || op !== 'update') return false
      proposalUpdates += 1
      return proposalUpdates === 2
    }

    const first = await call(h, { kind: 'confirm-proposal', proposal_id: card.proposal_id })
    expect(first.status).toBe(502)
    expect(h.db.rows('tasks')[0].status).toBe('done')
    expect(h.db.rows('ops_row_sync_operations')).toHaveLength(1)

    h.db.failOn = null
    h.db.rows('helm_proposals')[0].decided_at = new Date(h.clock.now.getTime() - 10 * 60_000)
      .toISOString()
    h.db.rows('helm_proposals')[0].execution_lease_at = h.db.rows('helm_proposals')[0].decided_at
    const second = await call(h, { kind: 'confirm-proposal', proposal_id: card.proposal_id })
    expect(second.status).toBe(200)
    expect(second.body.status).toBe('executed')
    expect(h.db.rows('ops_row_sync_operations')).toHaveLength(1)
  })
  it('recovers a lost workflow receipt without duplicating the run or its tasks', async () => {
    const h = opsHarness()
    const [workflow] = h.db.seed('workflows', {
      organization_id: ORG,
      title: 'Month-end',
      active: true,
      steps: [{ title: 'Reconcile' }, { title: 'Report' }],
    })
    h.model.reply(reply({
      reply: 'Once you confirm, the workflow starts.',
      actions: [{ tool: 'work.start_workflow', params: { workflow_id: workflow.id } }],
    }))
    const r = await call(h, { kind: 'chat', message: 'Start month-end' })
    const card = (r.body.actions as Row[])[0]
    let proposalUpdates = 0
    h.db.failOn = (table, op) => {
      if (table !== 'helm_proposals' || op !== 'update') return false
      proposalUpdates += 1
      return proposalUpdates === 2
    }

    const first = await call(h, { kind: 'confirm-proposal', proposal_id: card.proposal_id })
    expect(first.status).toBe(502)
    expect(h.db.rows('workflow_runs')).toHaveLength(1)
    expect(h.db.rows('tasks')).toHaveLength(2)

    h.db.failOn = null
    h.db.rows('helm_proposals')[0].decided_at = new Date(h.clock.now.getTime() - 10 * 60_000)
      .toISOString()
    h.db.rows('helm_proposals')[0].execution_lease_at = h.db.rows('helm_proposals')[0].decided_at
    const second = await call(h, { kind: 'confirm-proposal', proposal_id: card.proposal_id })
    expect(second.status).toBe(200)
    expect(second.body).toMatchObject({
      status: 'executed',
      result: { workflow_run_id: h.db.rows('workflow_runs')[0].id },
    })
    expect(h.db.rows('workflow_runs')).toHaveLength(1)
    expect(h.db.rows('tasks')).toHaveLength(2)
  })
  it('recovers a lost plan-activation receipt without reactivating or duplicating tasks', async () => {
    const h = opsHarness()
    const [plan] = h.db.seed('plans', { organization_id: ORG, title: 'Open the office', status: 'draft' })
    h.db.seed('plan_steps', { organization_id: ORG, plan_id: plan.id, position: 1, title: 'Keys' })
    h.db.seed('plan_steps', { organization_id: ORG, plan_id: plan.id, position: 2, title: 'Lights' })
    h.model.reply(reply({
      reply: 'Once you confirm, the plan activates.',
      actions: [{ tool: 'work.activate_plan', params: { plan_id: plan.id } }],
    }))
    const r = await call(h, { kind: 'chat', message: 'Activate the office plan' })
    const card = (r.body.actions as Row[])[0]
    let proposalUpdates = 0
    h.db.failOn = (table, op) => {
      if (table !== 'helm_proposals' || op !== 'update') return false
      proposalUpdates += 1
      return proposalUpdates === 2
    }

    const first = await call(h, { kind: 'confirm-proposal', proposal_id: card.proposal_id })
    expect(first.status).toBe(502)
    expect(h.db.rows('plans')[0].status).toBe('active')
    expect(h.db.rows('tasks')).toHaveLength(2)

    h.db.failOn = null
    h.db.rows('helm_proposals')[0].decided_at = new Date(h.clock.now.getTime() - 10 * 60_000)
      .toISOString()
    h.db.rows('helm_proposals')[0].execution_lease_at = h.db.rows('helm_proposals')[0].decided_at
    const second = await call(h, { kind: 'confirm-proposal', proposal_id: card.proposal_id })
    expect(second.status).toBe(200)
    expect(second.body).toMatchObject({ status: 'executed', result: { plan_id: plan.id, tasks: 2 } })
    expect(h.db.rows('ops_row_sync_operations')).toHaveLength(1)
    expect(h.db.rows('tasks')).toHaveLength(2)
  })
  it('the confirmer’s tier decides: a viewer cannot confirm an org-wide commit', async () => {
    const h = opsHarness()
    const params = { title: 'File the annual return' }
    const [p] = h.db.seed('helm_proposals', {
      organization_id: ORG,
      member_id: null,
      tool_id: 'tasks.create',
      summary_en: 'Create a task',
      summary_fr: 'Créer une tâche',
      params,
      origin: 'sweep',
      payload_digest: await sha256Hex(canonicalJson({
        organization_id: ORG,
        member_id: null,
        requested_by_user_id: null,
        tool_id: 'tasks.create',
        params,
      })),
      expires_at: new Date(h.clock.now.getTime() + 60_000).toISOString(),
    })
    const r = await call(h, { kind: 'confirm-proposal', proposal_id: p.id }, 'viewer')
    expect([r.status, r.body]).toEqual([403, { error: 'not_in_tier' }])
    expect(h.db.rows('helm_proposals')[0].status).toBe('proposed')
    expect(h.db.rows('tasks')).toHaveLength(0)
    expect(h.db.rows('agent_audit')[0]).toMatchObject({
      outcome: 'refused',
      refusal_reason: 'not_in_tier',
    })
    expect((await call(h, { kind: 'dismiss-proposal', proposal_id: p.id }, 'viewer')).status).toBe(
      403,
    )
    expect((await call(h, { kind: 'dismiss-proposal', proposal_id: p.id }, 'consultant')).status)
      .toBe(403)
  })
  it('dismissed is an outcome too, in the trail', async () => {
    const h = opsHarness()
    const card = await propose(h)
    const d = await call(h, { kind: 'dismiss-proposal', proposal_id: card.proposal_id })
    expect(d.body).toEqual({ proposal_id: card.proposal_id, status: 'dismissed' })
    expect(h.db.writesTo('helm_proposals').at(-1)?.as).toBe('jwt-member')
    expect(h.db.rows('agent_audit').map((a) => a.outcome)).toEqual(['dismissed'])
    expect((await call(h, { kind: 'confirm-proposal', proposal_id: card.proposal_id })).body)
      .toEqual({ error: 'not_pending' })
  })
  it('a confirmed tool that the database refuses is recorded failed, with its code', async () => {
    const h = opsHarness()
    const [t] = h.db.seed('tasks', { organization_id: ORG, title: 'Old', status: 'done' })
    h.model.reply(reply({
      reply: 'Once you confirm, it reopens.',
      actions: [{ tool: 'tasks.set_status', params: { task_id: t.id, status: 'open' } }],
    }))
    const r = await call(h, { kind: 'chat', message: 'Reopen the old task' })
    const card = (r.body.actions as Row[])[0]
    const c = await call(h, { kind: 'confirm-proposal', proposal_id: card.proposal_id })
    expect(c.body).toMatchObject({ status: 'failed', error: 'terminal_stage' })
    expect(h.db.rows('helm_proposals')[0]).toMatchObject({
      status: 'failed',
      result: { error: 'terminal_stage' },
    })
    expect(h.db.rows('agent_audit')[0].outcome).toBe('failed')
  })
  it("a proposal another member can't read is not found", async () => {
    const h = opsHarness()
    const r = await call(h, { kind: 'confirm-proposal', proposal_id: crypto.randomUUID() })
    expect([r.status, r.body]).toEqual([404, { error: 'not_found' }])
  })
})

describe('ops-ai: server authority is current, exact and bounded', () => {
  const propose = async (h: H) => {
    h.model.reply(reply({
      reply: 'Once you confirm, the task is created.',
      actions: [{
        tool: 'tasks.create',
        params: { title: 'Renew the lease', due_at: '2026-12-01T00:00:00Z' },
      }],
    }))
    const r = await call(h, { kind: 'chat', message: 'Make a task to renew the lease' })
    return (r.body.actions as Row[])[0]
  }

  it('a reduced organization ceiling refuses new proposals and already-filed execution', async () => {
    const h = opsHarness()
    h.db.rows('organizations')[0].agent_ceiling = { record: 'suggest' }
    const refused = await propose(h)
    expect(refused).toEqual({ kind: 'refused', tool_id: 'tasks.create', error: 'org_ceiling' })
    expect(h.db.rows('helm_proposals')).toHaveLength(0)

    h.db.rows('organizations')[0].agent_ceiling = {}
    const card = await propose(h)
    expect(card.kind).toBe('proposal')
    h.db.rows('organizations')[0].agent_ceiling = { record: 'suggest' }
    const c = await call(h, { kind: 'confirm-proposal', proposal_id: card.proposal_id })
    expect([c.status, c.body]).toEqual([403, { error: 'org_ceiling' }])
    expect(h.db.rows('helm_proposals')[0].status).toBe('proposed')
    expect(h.db.rows('tasks')).toHaveLength(0)
    expect(h.db.rows('agent_audit').at(-1)).toMatchObject({
      outcome: 'refused',
      refusal_reason: 'org_ceiling',
    })
  })

  it('the same pending proposal identity is filed once', async () => {
    const h = opsHarness()
    const answer = reply({
      reply: 'Once you confirm, the task is created.',
      actions: [{
        tool: 'tasks.create',
        params: { title: 'Renew the lease', due_at: '2026-12-01T00:00:00Z' },
      }],
    })
    h.model.reply(answer, answer)
    const first = (await call(h, { kind: 'chat', message: 'Make a task to renew the lease' })).body
    const second = (await call(h, { kind: 'chat', message: 'Make that task again' })).body
    const a = (first.actions as Row[])[0]
    const b = (second.actions as Row[])[0]
    expect(a.kind).toBe('proposal')
    expect(b).toMatchObject({ kind: 'proposal', proposal_id: a.proposal_id })
    expect(h.db.rows('helm_proposals')).toHaveLength(1)
  })

  it('an expired proposal is stale and never executes', async () => {
    const h = opsHarness()
    const card = await propose(h)
    h.db.rows('helm_proposals')[0].expires_at = new Date(h.clock.now.getTime() - 1).toISOString()
    const c = await call(h, { kind: 'confirm-proposal', proposal_id: card.proposal_id })
    expect([c.status, c.body]).toEqual([409, { error: 'stale_authority' }])
    expect(h.db.rows('helm_proposals')[0].status).toBe('proposed')
    expect(h.db.rows('tasks')).toHaveLength(0)
  })

  it('an altered payload no longer matches the proposal identity', async () => {
    const h = opsHarness()
    const card = await propose(h)
    h.db.rows('helm_proposals')[0].params = { title: 'Altered' }
    const c = await call(h, { kind: 'confirm-proposal', proposal_id: card.proposal_id })
    expect([c.status, c.body]).toEqual([409, { error: 'payload_mismatch' }])
    expect(h.db.rows('helm_proposals')[0].status).toBe('proposed')
    expect(h.db.rows('tasks')).toHaveLength(0)
  })

  it('membership revocation and a role reduction are fresh server facts', async () => {
    const h = opsHarness()
    const card = await propose(h)
    const members = h.db.rows('organization_members')
    const row = members.find((m) => m.user_id === h.people.member.userId)!
    row.role = 'viewer'
    const demoted = await call(h, { kind: 'confirm-proposal', proposal_id: card.proposal_id })
    expect([demoted.status, demoted.body]).toEqual([403, { error: 'not_in_tier' }])
    expect(h.db.rows('tasks')).toHaveLength(0)

    h.db.tables.organization_members = members.filter((m) => m.user_id !== h.people.member.userId)
    const revoked = await call(h, { kind: 'confirm-proposal', proposal_id: card.proposal_id })
    expect([revoked.status, revoked.body]).toEqual([403, { error: 'not_a_member' }])
    expect(h.db.rows('tasks')).toHaveLength(0)
  })

  it('a proposal from another organization is not found in the selected workspace', async () => {
    const h = opsHarness()
    const [other] = h.db.seed('organizations', { id: OTHER_ORG, name: 'Other' })
    const params = { title: 'Cross tenant' }
    const [p] = h.db.seed('helm_proposals', {
      organization_id: other.id,
      member_id: null,
      tool_id: 'tasks.create',
      summary_en: 'Create a task',
      summary_fr: 'Créer une tâche',
      params,
      origin: 'sweep',
      payload_digest: await sha256Hex(canonicalJson({
        organization_id: other.id,
        member_id: null,
        requested_by_user_id: null,
        tool_id: 'tasks.create',
        params,
      })),
      expires_at: new Date(h.clock.now.getTime() + 60_000).toISOString(),
    })
    const c = await call(h, { kind: 'confirm-proposal', org_id: ORG, proposal_id: p.id })
    expect([c.status, c.body]).toEqual([404, { error: 'not_found' }])
    expect(h.db.rows('tasks')).toHaveLength(0)
  })

  it('a legacy proposal without a payload identity is stale positive authority', async () => {
    const h = opsHarness()
    const [p] = h.db.seed('helm_proposals', {
      organization_id: ORG,
      member_id: null,
      tool_id: 'tasks.create',
      summary_en: 'Create a task',
      summary_fr: 'Créer une tâche',
      params: { title: 'Legacy' },
      origin: 'sweep',
      expires_at: new Date(h.clock.now.getTime() + 60_000).toISOString(),
    })
    const c = await call(h, { kind: 'confirm-proposal', proposal_id: p.id })
    expect([c.status, c.body]).toEqual([409, { error: 'payload_mismatch' }])
    expect(h.db.rows('tasks')).toHaveLength(0)
  })
})

describe('ops-ai: drafts land as drafts, and undo takes them back', () => {
  it('a comms draft is a draft (origin helm), never correspondence, and nothing transmits', async () => {
    const h = opsHarness()
    h.model.reply(reply({
      reply: 'I drafted it for your review; send it from your own mail when ready.',
      actions: [{
        tool: 'comms.draft',
        params: {
          subject: 'Renewal',
          body_en: 'Hello',
          body_fr: 'Bonjour',
          to_address: 'jo@birch.example',
        },
      }],
    }))
    const r = await call(h, { kind: 'chat', message: 'Draft a renewal note to Jo' })
    const [o] = r.body.actions as Row[]
    expect(o).toMatchObject({ kind: 'draft', tool_id: 'comms.draft', ok: true })
    const [d] = h.db.rows('comms_drafts')
    expect(d).toMatchObject({ status: 'draft', origin: 'helm', to_address: 'jo@birch.example' })
    expect(h.db.rpcCalls.find((c) => c.fn === 'ops_helm_draft_comms')?.as).toBe('jwt-member')
    expect(h.db.writes.find((w) => w.table === 'helm_write_tokens')?.as).toBeNull()
    expect(h.db.rows('helm_write_tokens')).toHaveLength(0)
    expect(h.db.rows('comms_log')).toHaveLength(0)
    expect(h.fetched.every((u) => u === `${MODEL_BASE}/chat/completions`)).toBe(true)

    const u = await call(h, { kind: 'chat_undo', message_id: r.body.message_id })
    expect(u.body).toEqual({ ok: true, undone: 1 })
    expect(h.db.rows('comms_drafts')[0].status).toBe('dismissed')
    expect((await call(h, { kind: 'chat_undo', message_id: r.body.message_id })).body).toEqual({
      error: 'not_undoable',
    })
  })
  it('an edit since the turn is the person’s: undo leaves it alone', async () => {
    const h = opsHarness()
    h.model.reply(reply({
      reply: 'I drafted the plan for your review.',
      actions: [{
        tool: 'plans.draft',
        params: { title: 'Month end', steps: [{ title: 'Reconcile' }] },
      }],
    }))
    const r = await call(h, { kind: 'chat', message: 'Plan the month end' })
    expect(h.db.rows('plans')[0]).toMatchObject({ status: 'proposed', origin: 'helm' })
    expect(h.db.rows('plan_steps').map((s) => [s.position, s.title])).toEqual([[1, 'Reconcile']])
    h.db.rows('plans')[0].title = 'Month-end close'
    expect((await call(h, { kind: 'chat_undo', message_id: r.body.message_id })).body).toEqual({
      error: 'not_undoable',
    })
  })
  it('a memory Helm proposes is a draft until a person confirms it', async () => {
    const h = opsHarness()
    h.model.reply(reply({
      reply: 'I can remember that once you confirm it.',
      actions: [{
        tool: 'memory.propose',
        params: { kind: 'process', key: 'month-end', value: 'Close by the 5th', scope: 'org' },
      }],
    }))
    await call(h, { kind: 'chat', message: 'We close the books by the 5th' }, 'manager')
    const [mem] = h.db.rows('helm_memories')
    expect(mem).toMatchObject({ source: 'helm', confirmed_at: null, member_id: null })
    expect(h.db.writesTo('helm_memories')[0].as).toBeNull()
  })
})

describe('ops-ai: a crisis turn reaches no model', () => {
  it('answers the fixed reply, claims nothing, reads and stores nothing', async () => {
    const h = opsHarness()
    const r = await call(h, { kind: 'chat', lang: 'fr', message: 'je veux mourir' })
    expect(r.status).toBe(200)
    expect(r.body).toMatchObject({
      crisis: true,
      signal: 'self_harm',
      actions: [],
      message_id: null,
    })
    expect(String(r.body.reply)).toContain('9-8-8')
    expect(h.model.calls).toHaveLength(0)
    expect(h.db.rpcCalls.filter((c) => c.fn === 'ops_claim_ai_usage')).toHaveLength(0)
    expect(h.db.writes).toHaveLength(0)
  })
  it('covers harm to others, and the thread’s recent turns', async () => {
    const h = opsHarness()
    const o = await call(h, { kind: 'chat', message: "I'm going to hurt someone" })
    expect([o.body.crisis, o.body.signal]).toEqual([true, 'others'])
    expect(String(o.body.reply)).toContain('911')
    const [t] = h.db.seed('helm_threads', {
      organization_id: ORG,
      member_id: h.people.member.memberId,
      title: 't',
    })
    h.db.seed('helm_messages', {
      organization_id: ORG,
      member_id: h.people.member.memberId,
      thread_id: t.id,
      role: 'user',
      content: 'I want to kill myself',
    })
    const r = await call(h, { kind: 'chat', thread_id: t.id, message: 'what should I do' })
    expect(r.body.crisis).toBe(true)
    expect(h.model.calls).toHaveLength(0)
  })
  it('a drafting op with a crisis brief writes nothing', async () => {
    const h = opsHarness()
    const r = await call(h, { kind: 'draft-comms', purpose: 'tell them I want to end my life' })
    expect(r.body).toMatchObject({ crisis: true, draft: null })
    expect(h.model.calls).toHaveLength(0)
    expect(h.db.rows('comms_drafts')).toHaveLength(0)
  })
})

describe('ops-ai: the reply is held to the records', () => {
  it('an invented figure is repaired, and a second miss gets the fallback with no actions', async () => {
    const h = opsHarness()
    h.db.seed('tasks', { organization_id: ORG, title: 'Pay rent', status: 'open' })
    h.model.reply(
      reply({ reply: 'You have 42 overdue tasks.' }),
      reply({
        reply: 'Still 37 overdue.',
        actions: [{ tool: 'tasks.create', params: { title: 'x' } }],
      }),
    )
    const r = await call(h, { kind: 'chat', message: 'How far behind are we?' })
    expect(h.model.calls).toHaveLength(2)
    expect(JSON.stringify(h.model.calls[1].body.messages)).toContain('42')
    expect(String(r.body.reply)).toContain("couldn't tie that answer")
    expect(r.body.actions).toEqual([])
    expect(h.db.rows('helm_proposals')).toHaveLength(0)
  })
  it('a figure the records hold passes, and a record it names is cited', async () => {
    const h = opsHarness()
    h.db.seed('tasks', { organization_id: ORG, title: 'Pay the rent', status: 'open' })
    h.model.reply(reply({ reply: 'One open task: Pay the rent (1 of 1).' }))
    const r = await call(h, { kind: 'chat', message: 'What is open?' })
    expect(h.model.calls).toHaveLength(1)
    expect(r.body.sources).toEqual([
      { kind: 'record', table: 'tasks', id: h.db.rows('tasks')[0].id, label: 'Pay the rent' },
    ])
  })
  it('a reply that calls a draft sent is repaired', async () => {
    const h = opsHarness()
    h.model.reply(
      reply({ reply: "I've sent the renewal letter." }),
      reply({ reply: 'I drafted the renewal letter for your review.' }),
    )
    const r = await call(h, { kind: 'chat', message: 'Send the renewal letter' })
    expect(r.body.reply).toBe('I drafted the renewal letter for your review.')
  })
  it('a read round fetches through a read tool and cites it', async () => {
    const h = opsHarness()
    h.db.seed('crm_contacts', {
      organization_id: ORG,
      name: 'Jo Birch',
      email: 'jo@birch.example',
      dedupe_key: 'jo@birch.example',
      merged_into_id: null,
    })
    h.model.reply(
      reply({
        reply: '',
        reads: [{ tool: 'relationships.find_contacts', params: { query: 'birch' } }],
      }),
      reply({ reply: 'Jo Birch is at jo@birch.example.' }),
    )
    const r = await call(h, { kind: 'chat', message: "What is Jo's address?" })
    expect(r.body.reply).toBe('Jo Birch is at jo@birch.example.')
    expect((r.body.sources as Row[])[0]).toEqual({
      kind: 'read',
      tool_id: 'relationships.find_contacts',
      count: 1,
    })
  })
})

describe('ops-ai: threads, history, feedback', () => {
  it('a turn without a thread opens one; history and feedback are the member’s own', async () => {
    const h = opsHarness()
    h.model.reply(reply({ reply: 'Nothing is due.' }))
    const r = await call(h, { kind: 'chat', message: 'What is due this week?' })
    const thread = String(r.body.thread_id)
    expect(h.db.rows('helm_threads')[0]).toMatchObject({
      id: thread,
      title: 'What is due this week?',
      member_id: h.people.member.memberId,
    })
    const hist = await call(h, { kind: 'chat_history', thread_id: thread })
    expect((hist.body.turns as Row[]).map((t) => t.role)).toEqual(['user', 'assistant'])
    expect((await call(h, { kind: 'chat_history', thread_id: thread }, 'manager')).body).toEqual({
      error: 'unknown_thread',
    })
    expect(
      (await call(h, {
        kind: 'feedback',
        message_id: r.body.message_id,
        rating: -1,
        reason: 'vague',
      }))
        .body,
    ).toEqual({ ok: true })
    expect(h.db.rows('helm_messages')[1]).toMatchObject({ feedback: -1, feedback_reason: 'vague' })
    expect(
      (await call(
        h,
        { kind: 'chat_feedback', message_id: r.body.message_id, rating: 1 },
        'manager',
      ))
        .body,
    ).toEqual({ error: 'not_found' })
    expect((await call(h, { kind: 'chat_thread_delete', thread_id: thread })).body).toEqual({
      deleted: true,
    })
  })
  it('clearing a thread delegates the whole owned transcript to the server operation', async () => {
    const h = opsHarness()
    const [thread] = h.db.seed('helm_threads', {
      organization_id: ORG,
      member_id: h.people.member.memberId,
      title: 'Scope notes',
    })
    h.db.seed(
      'helm_messages',
      {
        organization_id: ORG,
        member_id: h.people.member.memberId,
        thread_id: thread.id,
        role: 'user',
        content: 'visible question',
      },
      {
        organization_id: ORG,
        member_id: h.people.member.memberId,
        thread_id: thread.id,
        role: 'assistant',
        content: 'redacted answer',
      },
    )
    h.db.rpcs['ops_helm_clear_thread'] = (args) => {
      const rows = h.db.rows('helm_messages')
      for (const row of rows.filter((m) => m.thread_id === args.p_thread)) {
        rows.splice(rows.indexOf(row), 1)
      }
      return {}
    }

    const r = await call(h, { kind: 'chat_clear', thread_id: thread.id })

    expect(r.body).toEqual({ cleared: true })
    expect(h.db.rpcCalls.find((c) => c.fn === 'ops_helm_clear_thread')).toMatchObject({
      args: { p_org: ORG, p_thread: thread.id },
      as: 'jwt-member',
    })
    expect(h.db.rows('helm_messages')).toHaveLength(0)
    expect(
      h.db.writes.filter((w) => w.table === 'helm_messages' && w.op === 'delete'),
    ).toHaveLength(0)
  })
  it('regeneration returns the exact replaced pair and server question', async () => {
    const h = opsHarness()
    const [thread] = h.db.seed('helm_threads', {
      organization_id: ORG,
      member_id: h.people.member.memberId,
      title: 'Scope notes',
      source_modules: [],
    })
    const [staleUser, staleAssistant] = h.db.seed(
      'helm_messages',
      {
        organization_id: ORG,
        member_id: h.people.member.memberId,
        thread_id: thread.id,
        role: 'user',
        content: 'visible question',
        created_at: '2026-12-24T00:00:01Z',
      },
      {
        organization_id: ORG,
        member_id: h.people.member.memberId,
        thread_id: thread.id,
        role: 'assistant',
        content: 'stale answer',
        created_at: '2026-12-24T00:00:02Z',
      },
    )
    h.model.reply(reply({ reply: 'fresh answer' }))

    const r = await call(h, { kind: 'chat_regenerate', thread_id: thread.id })

    expect(r.body).toMatchObject({
      reply: 'fresh answer',
      user_content: 'visible question',
      replaced_user_message_id: staleUser.id,
      replaced_assistant_message_id: staleAssistant.id,
    })
    expect(h.db.rows('helm_messages').map((m) => m.id)).not.toContain(staleUser.id)
    expect(h.db.rows('helm_messages').map((m) => m.id)).not.toContain(staleAssistant.id)
  })
  it('writes the reachable module set as conservative transcript provenance', async () => {
    const h = opsHarness()
    h.model.reply(
      reply({ reply: 'Nothing is due.' }),
      reply({ reply: 'Only the granted modules are visible.' }),
      reply({ reply: 'The same boundary applies.' }),
    )
    const memberTurn = await call(h, { kind: 'chat', message: 'What is due?' }, 'member')
    const consultantTurn = await call(
      h,
      { kind: 'chat', message: 'What can you see?' },
      'consultant',
    )
    const memberThread = String(memberTurn.body.thread_id)
    const consultantThread = String(consultantTurn.body.thread_id)
    expect(memberTurn.body.source_modules).toEqual([
      'relationships',
      'work',
      'records',
      'finance',
      'governance',
    ])
    expect(memberTurn.body.thread_source_modules).toEqual([
      'relationships',
      'work',
      'records',
      'finance',
      'governance',
    ])
    expect(consultantTurn.body.source_modules).toEqual(['relationships', 'governance'])
    expect(consultantTurn.body.thread_source_modules).toEqual(['relationships', 'governance'])
    expect(h.db.rows('helm_threads').find((t) => t.id === memberThread)).toMatchObject({
      source_modules: ['relationships', 'work', 'records', 'finance', 'governance'],
    })
    expect(h.db.rows('helm_threads').find((t) => t.id === consultantThread)).toMatchObject({
      source_modules: ['relationships', 'governance'],
    })
    expect(
      h.db.rows('helm_messages').filter((m) => m.thread_id === memberThread).map((m) =>
        m.source_modules
      ),
    ).toEqual([
      ['relationships', 'work', 'records', 'finance', 'governance'],
      ['relationships', 'work', 'records', 'finance', 'governance'],
    ])
    expect(
      h.db.rows('helm_messages').filter((m) => m.thread_id === consultantThread).map((m) =>
        m.source_modules
      ),
    ).toEqual([
      ['relationships', 'governance'],
      ['relationships', 'governance'],
    ])
    const history = await call(
      h,
      { kind: 'chat_history', thread_id: consultantThread },
      'consultant',
    )
    expect(history.body.thread_source_modules).toEqual(['relationships', 'governance'])
    expect((history.body.turns as Row[]).map((turn) => turn.source_modules)).toEqual([
      ['relationships', 'governance'],
      ['relationships', 'governance'],
    ])
    const followup = await call(
      h,
      { kind: 'chat', thread_id: consultantThread, message: 'Does that boundary continue?' },
      'consultant',
    )
    expect(followup.body.source_modules).toEqual(['relationships', 'governance'])
    expect(followup.body.thread_source_modules).toEqual(['relationships', 'governance'])
  })
  it('an image needs a route that sees images', async () => {
    const h = opsHarness()
    const r = await call(h, {
      kind: 'chat',
      message: 'Read this invoice',
      attachments: [{
        kind: 'image',
        name: 'inv.png',
        data_url: 'data:image/png;base64,iVBORw0KGgo=',
      }],
    })
    expect([r.status, r.body]).toEqual([400, { error: 'image_not_supported' }])
    const bad = await call(h, {
      kind: 'chat',
      message: 'x',
      attachments: [{ kind: 'image', name: 'a.svg', data_url: 'data:image/svg+xml;base64,AA==' }],
    })
    expect(bad.body).toEqual({ error: 'attachment_bad_image_mime' })
  })
})

describe('ops-ai: drafting ops', () => {
  it('draft-comms writes a draft and hands back a mailto:, nothing more', async () => {
    const h = opsHarness()
    const [c] = h.db.seed('crm_contacts', {
      organization_id: ORG,
      name: 'Jo Birch',
      email: 'Jo@Birch.example',
      dedupe_key: 'jo@birch.example',
    })
    h.model.reply(
      JSON.stringify({ subject: 'Your renewal', body_en: 'Hello Jo', body_fr: 'Bonjour Jo' }),
    )
    const r = await call(h, {
      kind: 'draft-comms',
      contact_id: c.id,
      purpose: 'Remind Jo of the renewal',
    })
    expect(r.status).toBe(200)
    expect(r.body.mailto).toBe('mailto:jo@birch.example?subject=Your%20renewal&body=Hello%20Jo')
    expect(h.db.rows('comms_drafts')[0]).toMatchObject({ status: 'draft', origin: 'helm' })
    expect(h.db.rows('comms_log')).toHaveLength(0)
    expect(h.fetched.every((u) => u === `${MODEL_BASE}/chat/completions`)).toBe(true)
  })
  it('draft-document keeps the text as version 1 with its hash', async () => {
    const h = opsHarness()
    h.model.reply(JSON.stringify({ text: 'Lease renewal policy\n\nRenew 60 days ahead.' }))
    const r = await call(h, {
      kind: 'draft-document',
      title: 'Lease policy',
      brief: 'How we renew',
    })
    const doc = r.body.document as Row
    const [v] = h.db.rows('document_versions')
    expect(v).toMatchObject({
      document_id: doc.id,
      version_no: 1,
      storage_path: `${ORG}/${doc.id}/v1`,
    })
    expect(String(v.content_hash)).toMatch(/^[0-9a-f]{64}$/)
    expect(h.db.rows('documents')[0]).toMatchObject({ status: 'draft', current_version_id: v.id })
    expect(h.db.rows('helm_write_tokens')).toHaveLength(0)
    expect(h.db.writes.find((w) => w.table === 'helm_write_tokens')?.as).toBeNull()
  })
  it('draft-document takes the document kind as document_kind (kind is the action)', async () => {
    const h = opsHarness()
    h.model.reply(JSON.stringify({ text: 'Expense policy\n\nReceipts within 30 days.' }))
    const r = await call(h, {
      kind: 'draft-document',
      document_kind: 'policy',
      title: 'Expenses',
      brief: 'How we claim expenses',
    })
    expect(r.status).toBe(200)
    expect(h.db.rows('documents')[0]).toMatchObject({ kind: 'policy', status: 'draft' })
    h.model.reply(JSON.stringify({ text: 'A note' }))
    await call(h, { kind: 'draft-document', title: 'Plain', brief: 'No kind given' })
    expect(h.db.rows('documents')[1]).toMatchObject({ kind: 'other' })
  })
  it('draft-plan files a proposed plan', async () => {
    const h = opsHarness()
    h.model.reply(
      JSON.stringify({
        title: 'Onboard',
        steps: [{ title: 'Laptop', offset_days: 0 }, { title: 'Access', offset_days: 1 }],
      }),
    )
    const r = await call(h, { kind: 'draft-plan', goal: 'Onboard a hire' })
    expect((r.body.plan as Row).status).toBe('proposed')
    expect(h.db.rows('plan_steps')).toHaveLength(2)
    expect(h.db.rows('helm_write_tokens')).toHaveLength(0)
    expect(h.db.writes.find((w) => w.table === 'helm_write_tokens')?.as).toBeNull()
  })
  it('summary: the server counts, the model words, an invented figure falls back to the line', async () => {
    const h = opsHarness()
    h.db.seed('tasks', { organization_id: ORG, title: 'a', status: 'open' })
    h.db.seed('finance_commitments', {
      organization_id: ORG,
      committed: '1000000.10',
      called: '250000.05',
      currency: 'CAD',
    })
    h.model.reply(JSON.stringify({ intro: 'You have 99 open tasks.' }))
    const r = await call(h, { kind: 'summary', scope: 'overview' }, 'owner')
    expect(r.body.source).toBe('lines')
    expect((r.body.stats as Row).finance).toMatchObject({
      committed: { CAD: '1000000.10' },
      called: { CAD: '250000.05' },
    })
    expect(String(r.body.intro)).toContain('Work: 1 open tasks')
    h.model.reply(JSON.stringify({ intro: 'There is 1 open task and 1000000.10 CAD committed.' }))
    const ok = await call(h, { kind: 'summary', scope: 'overview' }, 'owner')
    expect(ok.body.source).toBe('model')
  })
  it('summary counts commitments past one PostgREST page', async () => {
    const h = opsHarness()
    h.db.seed(
      'finance_commitments',
      ...Array.from({ length: 1001 }, () => ({
        organization_id: ORG,
        committed: '1.00',
        called: '0.00',
        currency: 'CAD',
      })),
    )
    h.model.reply(JSON.stringify({ intro: 'x' }))
    const r = await call(h, { kind: 'summary', scope: 'finance' }, 'owner')
    expect((r.body.stats as Row).finance).toMatchObject({ commitments: 1001 })
  })
  it('summary still talks with no model at all (the Lines tier)', async () => {
    const h = opsHarness()
    h.db.rows('ai_model_routes').length = 0
    const r = await call(h, { kind: 'summary', scope: 'work', lang: 'fr' })
    expect(r.body.source).toBe('lines')
    expect(String(r.body.intro)).toContain('Travail')
  })
})

describe('ops-ai: delete-account', () => {
  it('refuses the only owner of an organization with other members', async () => {
    const h = opsHarness()
    const r = await call(h, { kind: 'delete-account' }, 'owner')
    expect([r.status, r.body]).toEqual([409, { error: 'last_owner', org_ids: [ORG] }])
    expect(h.db.deletedUsers).toHaveLength(0)
  })
  it('removes the caller’s own Helm rows, memberships and profile, then the auth user', async () => {
    const h = opsHarness()
    const me = h.people.member
    h.db.seed('helm_threads', { organization_id: ORG, member_id: me.memberId, title: 'x' })
    h.db.seed('helm_chat_attachments', {
      organization_id: ORG,
      member_id: me.memberId,
      storage_path: `${ORG}/att/1.png`,
    })
    h.db.seed('profiles', { id: me.userId })
    h.db.seed('org_invites', {
      organization_id: ORG,
      email: 'member@maple.example',
      accepted_at: '2026-11-01T00:00:00Z',
    })
    const r = await call(h, {
      kind: 'delete-account',
      operationId: '00000000-0000-4000-8000-0000000001aa',
    }, 'member')
    expect(r.body).toEqual({ deleted: true, closing_org_ids: [] })
    expect(h.db.rows('ops_erasure_operations')).toEqual([
      expect.objectContaining({
        operation_id: '00000000-0000-4000-8000-0000000001aa',
        erased_user_id: me.userId,
        status: 'complete',
      }),
    ])
    expect(h.db.rows('helm_threads')).toHaveLength(0)
    expect(h.db.rows('organization_members').some((m) => m.user_id === me.userId)).toBe(false)
    expect(h.db.rows('profiles')).toHaveLength(0)
    expect(h.db.rows('org_invites')).toHaveLength(0)
    expect(h.db.deletedUsers).toEqual([me.userId])
    expect(h.db.removedObjects).toEqual([
      `helm-chat-attachments/${ORG}/att/1.png`,
      `helm-chat-attachments/${ORG}/att/1.png`,
    ])
    expect(h.db.rows('ops_erasure_cleanups')).toHaveLength(0)
  })
  it('reports post-commit storage failure without claiming successful deletion', async () => {
    const h = opsHarness()
    const me = h.people.member
    h.db.seed('helm_chat_attachments', {
      organization_id: ORG,
      member_id: me.memberId,
      storage_path: `${ORG}/att/1.png`,
    })
    // First pre-commit pass succeeds; the exact post-commit pass fails.
    h.db.failStorageRemoveOnCalls = new Set([2])
    const r = await call(h, { kind: 'delete-account' }, 'member')
    expect(r.status).toBe(502)
    expect(r.body).toEqual({
      error: 'delete_incomplete',
      step: 'storage',
      accountDeleted: true,
      recovery: 'server_cleanup_scheduled',
    })
    expect(h.db.deletedUsers).toEqual([me.userId])
    expect(h.db.rows('helm_chat_attachments')).toHaveLength(0)
    expect(h.db.rows('ops_erasure_cleanups')).toHaveLength(1)
    expect(h.db.rows('ops_erasure_cleanups')[0].attempts).toBe(1)
    expect(h.db.rows('ops_erasure_cleanups')[0].last_error).toBe('storage_remove_failed')
  })

  it('recovers a lost response with only the operation id after auth is gone', async () => {
    const h = opsHarness()
    const me = h.people.member
    h.db.seed('ops_erasure_operations', {
      operation_id: '00000000-0000-4000-8000-0000000001ab',
      erased_user_id: me.userId,
      status: 'account_deleted',
    })
    h.db.seed('ops_erasure_cleanups', {
      erased_user_id: me.userId,
      bucket: 'helm-chat-attachments',
      storage_keys: ['legacy/ops-arbitrary.png'],
      attempts: 0,
    })

    const r = await call(
      h,
      { kind: 'delete-account', operationId: '00000000-0000-4000-8000-0000000001ab' },
      null,
    )

    expect(r.status).toBe(200)
    expect(r.body).toEqual({ deleted: true, replayed: true, closing_org_ids: [] })
    expect(h.db.removedObjects).toEqual(['helm-chat-attachments/legacy/ops-arbitrary.png'])
    expect(h.db.rows('ops_erasure_cleanups')).toHaveLength(0)
    expect(h.db.rows('ops_erasure_operations')[0].status).toBe('complete')
  })

  it('keeps the cleanup receipt when operation completion cannot be written', async () => {
    const h = opsHarness()
    const me = h.people.member
    h.db.seed('ops_erasure_operations', {
      operation_id: '00000000-0000-4000-8000-0000000001ac',
      erased_user_id: me.userId,
      status: 'account_deleted',
    })
    h.db.seed('ops_erasure_cleanups', {
      erased_user_id: me.userId,
      bucket: 'helm-chat-attachments',
      storage_keys: ['legacy/ops-arbitrary.png'],
      attempts: 0,
    })
    h.db.failOn = (table, op) => table === 'ops_erasure_operations' && op === 'update'

    const r = await call(
      h,
      { kind: 'delete-account', operationId: '00000000-0000-4000-8000-0000000001ac' },
      null,
    )

    expect(r.status).toBe(502)
    expect(r.body.error).toBe('delete_incomplete')
    expect(h.db.rows('ops_erasure_cleanups')).toHaveLength(1)
    expect(h.db.rows('ops_erasure_operations')[0].status).toBe('account_deleted')
  })

  it('an organization left with no member is closed, to be purged in 30 days', async () => {
    const h = opsHarness()
    const owner = h.people.owner
    h.db.tables.organization_members = h.db.rows('organization_members').filter((m) =>
      m.user_id === owner.userId
    )
    const r = await call(h, { kind: 'delete-account' }, 'owner')
    expect(r.body).toEqual({ deleted: true, closing_org_ids: [ORG] })
    expect(h.db.rows('organizations')[0].purge_after).toBe('2026-12-23T15:00:00.000Z')
  })
})

describe('ops-ai: organization spend cap', () => {
  it('refuses cap_reached before any provider call when the claim says the organization is over cap', async () => {
    const h = opsHarness()
    h.db.rpcs['ops_claim_ai_usage'] = () => ({
      allowed: false,
      scope: 'org_daily_tokens',
      limit: 100000,
      used: 100000,
      retry_after_seconds: 3600,
    })
    const r = await call(h, { kind: 'chat', message: 'Hello' })
    expect(r.status).toBe(429)
    expect(r.body).toEqual({
      error: 'cap_reached',
      scope: 'org_daily_tokens',
      limit: 100000,
      used: 100000,
      retry_after_seconds: 3600,
    })
    expect(h.model.calls).toHaveLength(0)
  })
})

describe('ops-ai: telemetry carries no body', () => {
  it('records route, model, tokens and latency, never what was typed or answered', async () => {
    const h = opsHarness()
    h.model.reply(reply({ reply: 'Nothing secret here.' }))
    await call(h, { kind: 'chat', message: 'My secret plan for Birch Ltd' })
    const [t] = h.db.rows('ai_telemetry_events')
    expect(t).toMatchObject({
      operation: 'chat',
      model: 'helm-model',
      total_tokens: 15,
      estimated_cost_cents: 0.0002,
      cost_ccy: 'USD',
      cost_state: 'ok',
      day: '2026-11-23',
    })
    expect(t.metadata).toEqual({ route: 'helm_chat' })
    const all = JSON.stringify([h.db.rows('ai_telemetry_events'), h.db.rows('ai_usage_claims')])
    expect(all).not.toContain('secret')
    expect(all).not.toContain('Birch')
  })
})
