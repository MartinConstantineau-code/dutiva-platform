import { describe, expect, it } from 'vitest'
import {
  actionKindOf,
  canonicalJson,
  ceilingAllows,
  proposalDigest,
} from '../_shared/agentAuthorization.ts'
import { fileAdvisorProposals } from './agentProposalStore.ts'

const ORG = 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa'
const USER = '11111111-1111-4111-8111-111111111111'
const PROPOSAL = '33333333-3333-4333-8333-333333333333'

function memberClient(opts: {
  role?: string | null
  ceiling?: unknown
  moduleAllowed?: boolean
  expired?: boolean
  targetRows?: Record<string, unknown>[]
}) {
  const membership =
    opts.role === null
      ? null
      : {
          role: opts.role ?? 'admin',
          status: 'active',
          access_expires_at: opts.expired ? '2020-01-01T00:00:00Z' : null,
          granted_modules: [],
        }
  return {
    from(table: string) {
      if (table === 'compliance_tasks') {
        return {
          select: () => ({
            eq: () => ({
              neq: () => ({
                limit: async () => ({ data: opts.targetRows ?? [], error: null }),
              }),
            }),
          }),
        }
      }
      return {
        select: () => ({
          eq: () => ({
            eq: () => ({
              maybeSingle: async () => ({ data: membership, error: null }),
            }),
            maybeSingle: async () => ({
              data: table === 'organizations' ? { agent_ceiling: opts.ceiling ?? {} } : null,
              error: null,
            }),
          }),
        }),
      }
    },
    rpc: async () => ({ data: opts.moduleAllowed !== false, error: null }),
  }
}

function adminClient(inserted: Record<string, unknown>[]) {
  return {
    from() {
      return {
        insert(row: Record<string, unknown>) {
          inserted.push(row)
          return {
            select: () => ({
              single: async () => ({
                data: { id: PROPOSAL, expires_at: '2026-12-15T00:00:00Z' },
                error: null,
              }),
            }),
          }
        },
        select() {
          return {
            eq() {
              return this
            },
            maybeSingle: async () => ({ data: null, error: null }),
          }
        },
      }
    },
  }
}

describe('agent authorization identity and ceilings', () => {
  it('canonicalizes object keys recursively so key order cannot alter identity', async () => {
    const a = canonicalJson({ z: 1, a: { d: 2, c: [3, { b: 4, a: 5 }] } })
    const b = canonicalJson({ a: { c: [3, { a: 5, b: 4 }], d: 2 }, z: 1 })
    expect(a).toBe(b)
    expect(actionKindOf('documents.send_for_signature')).toBe('send')
    expect(actionKindOf('tasks.create')).toBe('record')
    expect(ceilingAllows({ record: 'suggest' }, 'record', 'proposal')).toBe(false)
    expect(ceilingAllows({ record: 'prepare' }, 'record', 'approved_execution')).toBe(true)
    expect(ceilingAllows({ record: 'off' }, 'record', 'proposal')).toBe(false)
  })
})

describe('server filing of advisor proposals', () => {
  const action = {
    toolId: 'tasks.create',
    summary: { en: 'Add a task', fr: 'Ajouter une tâche' },
    params: { title: 'Synthetic task', dueDate: '2026-12-15' },
  }

  it('files exact immutable payload identity and returns routing metadata', async () => {
    const inserted: Record<string, unknown>[] = []
    const out = await fileAdvisorProposals(
      memberClient({}) as never,
      adminClient(inserted) as never,
      { orgId: ORG, userId: USER, conversationId: 'conv', actions: [action] },
    )
    expect(out).toHaveLength(1)
    expect(out[0].proposalId).toBe(PROPOSAL)
    expect(out[0].params.__serverProposalId).toBe(PROPOSAL)
    expect(out[0].params.__serverOrganizationId).toBe(ORG)
    expect(inserted).toHaveLength(1)
    expect(inserted[0].payload).toEqual(action.params)
    expect(inserted[0].payload_digest).toBe(
      await proposalDigest({
        orgId: ORG,
        requestedByUserId: USER,
        toolId: 'tasks.create',
        actionKind: 'record',
        payload: action.params,
      }),
    )
  })

  it('suppresses write proposals when the ceiling, role, membership or module fails closed', async () => {
    for (const client of [
      memberClient({ ceiling: { record: 'off' } }),
      memberClient({ role: null }),
      memberClient({ moduleAllowed: false }),
      memberClient({ expired: true }),
    ]) {
      const inserted: Record<string, unknown>[] = []
      const out = await fileAdvisorProposals(client as never, adminClient(inserted) as never, {
        orgId: ORG,
        userId: USER,
        conversationId: 'conv',
        actions: [action],
      })
      expect(out).toEqual([])
      expect(inserted).toEqual([])
    }
  })

  it("files a task for a member, the agent layer's write floor, but not a communication", async () => {
    const inserted: Record<string, unknown>[] = []
    const client = memberClient({ role: 'member' })
    const out = await fileAdvisorProposals(client as never, adminClient(inserted) as never, {
      orgId: ORG,
      userId: USER,
      conversationId: 'conv',
      actions: [action],
    })
    expect(out).toHaveLength(1)
    expect(inserted).toHaveLength(1)

    inserted.length = 0
    const communication = {
      ...action,
      toolId: 'communications.log',
      params: { title: 'Synthetic notice', audience: 'All staff' },
    }
    const suppressed = await fileAdvisorProposals(client as never, adminClient(inserted) as never, {
      orgId: ORG,
      userId: USER,
      conversationId: 'conv',
      actions: [communication],
    })
    expect(suppressed).toEqual([])
    expect(inserted).toEqual([])
  })

  it('binds a changing-title action to one exact immutable target without exposing it in wire params', async () => {
    const target = '22222222-2222-4222-8222-222222222222'
    const complete = {
      toolId: 'tasks.complete',
      summary: { en: 'Complete a task', fr: 'Terminer une tâche' },
      params: { title: 'Synthetic task' },
    }
    const inserted: Record<string, unknown>[] = []
    const out = await fileAdvisorProposals(
      memberClient({ targetRows: [{ id: target, title: 'Synthetic task' }] }) as never,
      adminClient(inserted) as never,
      { orgId: ORG, userId: USER, conversationId: 'conv', actions: [complete] },
    )
    expect(out).toHaveLength(1)
    expect(out[0].params.targetId).toBeUndefined()
    expect(out[0].params.__serverTargetId).toBe(target)
    expect(inserted[0].payload).toEqual({ title: 'Synthetic task', targetId: target })
    expect(inserted[0].payload_digest).toBe(
      await proposalDigest({
        orgId: ORG,
        requestedByUserId: USER,
        toolId: 'tasks.complete',
        actionKind: 'record',
        payload: { title: 'Synthetic task', targetId: target },
      }),
    )
  })

  it('suppresses an ambiguous target rather than guessing a row', async () => {
    const complete = {
      toolId: 'tasks.complete',
      summary: { en: 'Complete a task', fr: 'Terminer une tâche' },
      params: { title: 'Synthetic task' },
    }
    const inserted: Record<string, unknown>[] = []
    const out = await fileAdvisorProposals(
      memberClient({
        targetRows: [
          { id: '22222222-2222-4222-8222-222222222222', title: 'Synthetic task' },
          { id: '44444444-4444-4444-8444-444444444444', title: 'Synthetic task' },
        ],
      }) as never,
      adminClient(inserted) as never,
      { orgId: ORG, userId: USER, conversationId: 'conv', actions: [complete] },
    )
    expect(out).toEqual([])
    expect(inserted).toEqual([])
  })
})
