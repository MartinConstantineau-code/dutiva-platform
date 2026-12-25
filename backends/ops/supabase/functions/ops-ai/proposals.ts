/* The one executor (ARCHITECTURE.md, Boundaries; HELM.md, the gate): the
   only path from something the model proposed to a write.

   - In a chat turn, each action passes the gate (registered, in the
     member's tier, declared params). A draft runs at once on the member's
     own client and lands as a draft; a commit is filed as a helm_proposals
     row (`proposed`) and runs nothing.
   - confirm-proposal re-runs the gate for the confirming member (their
     tier now, not the proposer's), moves the proposal to `confirmed`, runs
     the tool on the confirmer's own client (RLS: the agent is the user),
     and records `executed` or `failed` with its result.
   - dismiss-proposal settles it `dismissed` on the member's own client
     (RLS decides who may settle an org-wide one).

   Every outcome — executed, failed, refused, dismissed — appends one
   agent_audit row (the server's; append-only). */

import { canonicalJson, ceilingAllows, sha256Hex } from '../_shared/agentAuthorization.ts'
import type { Member } from '../_shared/auth.ts'
import type { Deps } from '../_shared/deps.ts'
import { fail, isUuid, json, type Lang } from '../_shared/http.ts'
import { actionKindOf, gate, type Ref, type Tool, type ToolResult } from './tools.ts'
import type { Call } from './grammar.ts'
import type { Params } from './params.ts'

type Row = Record<string, unknown>

/** What a turn did with one action, as stored on the assistant message
    (`helm_messages.proposals`) and answered to the client. */
export type Outcome =
  | {
    kind: 'draft'
    tool_id: string
    ok: boolean
    summary_en: string
    summary_fr: string
    ref?: Ref
    result?: Row
    error?: string
    undone?: boolean
  }
  | {
    kind: 'proposal'
    tool_id: string
    proposal_id: string | null
    summary_en: string
    summary_fr: string
    params: Params
    error?: string
  }
  | { kind: 'refused'; tool_id: string; error: string; detail?: string }

export async function audit(
  deps: Deps,
  m: Member,
  row: {
    proposal_id?: string | null
    tool_id: string
    params?: unknown
    outcome: 'executed' | 'refused' | 'failed' | 'dismissed'
    refusal_reason?: string
  },
): Promise<void> {
  const params = row.params && typeof row.params === 'object' && !Array.isArray(row.params)
    ? row.params
    : {}
  const { error } = await deps.admin.from('agent_audit').insert({
    organization_id: m.orgId,
    proposal_id: row.proposal_id ?? null,
    actor_user_id: m.userId,
    tool_id: row.tool_id.slice(0, 100),
    params,
    outcome: row.outcome,
    refusal_reason: row.outcome === 'refused' ? (row.refusal_reason ?? 'refused') : null,
  })
  if (error) console.error('ops agent_audit insert failed')
}

interface OrgAuthority {
  ceiling: unknown
  revision: string
}

/** The organization's current ceiling, read with the caller's own JWT on
    every decision; a read failure fails closed. The revision is evidence of
    the authority observed at filing time, not client-supplied state. */
async function orgAuthority(m: Member): Promise<OrgAuthority | null> {
  const { data, error } = await m.db.from('organizations').select('agent_ceiling').eq(
    'id',
    m.orgId,
  ).maybeSingle()
  if (error || !data) return null
  const ceiling = (data as Row).agent_ceiling ?? {}
  return {
    ceiling,
    revision: await sha256Hex(canonicalJson({
      role: m.role,
      modules: m.modules,
      ceiling,
    })),
  }
}

async function proposalDigest(m: Member, tool: Tool, params: Params): Promise<string> {
  return await sha256Hex(canonicalJson({
    organization_id: m.orgId,
    member_id: m.memberId,
    requested_by_user_id: m.userId,
    tool_id: tool.id,
    params,
  }))
}

async function runTool(
  deps: Deps,
  m: Member,
  tool: Tool,
  params: Params,
  execution?: { id: string; at: Date; recovering: boolean },
): Promise<ToolResult> {
  try {
    return await tool.run({
      m,
      admin: deps.admin,
      now: execution?.at ?? deps.now(),
      executionId: execution?.id,
      recovering: execution?.recovering,
    }, params)
  } catch {
    return { ok: false, error: 'write_failed' }
  }
}

/** A chat turn's actions: drafts land, commits are filed, the rest refused. */
export async function settleActions(
  deps: Deps,
  m: Member,
  actions: Call[],
): Promise<Outcome[]> {
  const out: Outcome[] = []
  for (const a of actions) {
    const g = gate(m, a.tool, a.params)
    if (!g.ok) {
      await audit(deps, m, {
        tool_id: a.tool,
        params: a.params,
        outcome: 'refused',
        refusal_reason: g.error,
      })
      out.push({ kind: 'refused', tool_id: a.tool.slice(0, 100), error: g.error, detail: g.detail })
      continue
    }
    const { tool, params } = g
    const words = tool.describe(params)
    if (tool.risk === 'read') {
      out.push({ kind: 'refused', tool_id: tool.id, error: 'not_an_action' })
      continue
    }
    const authority = await orgAuthority(m)
    const stage = tool.risk === 'draft' ? 'requested_draft' as const : 'proposal' as const
    if (!authority || !ceilingAllows(authority.ceiling, actionKindOf(tool), stage)) {
      const reason = authority ? 'org_ceiling' : 'authority_unavailable'
      await audit(deps, m, {
        tool_id: tool.id,
        params,
        outcome: 'refused',
        refusal_reason: reason,
      })
      out.push({ kind: 'refused', tool_id: tool.id, error: reason })
      continue
    }
    if (tool.risk === 'draft') {
      const r = await runTool(deps, m, tool, params)
      await audit(deps, m, {
        tool_id: tool.id,
        params,
        outcome: r.ok ? 'executed' : 'failed',
      })
      out.push(
        r.ok
          ? {
            kind: 'draft',
            tool_id: tool.id,
            ok: true,
            summary_en: words.en,
            summary_fr: words.fr,
            ref: r.ref,
            result: r.result,
          }
          : {
            kind: 'draft',
            tool_id: tool.id,
            ok: false,
            summary_en: words.en,
            summary_fr: words.fr,
            error: r.error,
          },
      )
      continue
    }
    const digest = await proposalDigest(m, tool, params)
    let { data, error } = await deps.admin.from('helm_proposals').insert({
      organization_id: m.orgId,
      member_id: m.memberId,
      tool_id: tool.id,
      summary_en: words.en,
      summary_fr: words.fr,
      params,
      status: 'proposed',
      origin: 'chat',
      requested_by_user_id: m.userId,
      action_kind: actionKindOf(tool),
      payload_digest: digest,
      execution_id: crypto.randomUUID(),
      authorization_revision: authority.revision,
      expires_at: new Date(deps.now().getTime() + 7 * 24 * 60 * 60 * 1000).toISOString(),
    }).select('id').single()
    if ((error as { code?: string } | null)?.code === '23505') {
      const twin = await deps.admin.from('helm_proposals').select('id')
        .eq('organization_id', m.orgId).eq('payload_digest', digest).eq('status', 'proposed')
        .maybeSingle()
      data = twin.data
      error = twin.error
    }
    out.push({
      kind: 'proposal',
      tool_id: tool.id,
      proposal_id: error || !data ? null : String((data as Row).id),
      summary_en: words.en,
      summary_fr: words.fr,
      params,
      ...(error ? { error: 'write_failed' } : {}),
    })
  }
  return out
}

async function proposalOf(m: Member, id: unknown): Promise<Row | Response> {
  if (!isUuid(id)) return fail('proposal_id_required', 400)
  // On the member's own client: a proposal they can't read is not found.
  const { data, error } = await m.db.from('helm_proposals').select(
    'id, member_id, tool_id, params, status, origin, requested_by_user_id, payload_digest, expires_at, execution_id, decided_at, execution_lease_at',
  ).eq('id', id).eq('organization_id', m.orgId).maybeSingle()
  if (error) return fail('read_failed', 500)
  if (!data) return fail('not_found', 404)
  return data as Row
}

export async function confirmProposal(
  deps: Deps,
  m: Member,
  body: Row,
  _lang: Lang,
): Promise<Response> {
  const p = await proposalOf(m, body.proposal_id)
  if (p instanceof Response) return p
  const id = String(p.id)
  const toolId = String(p.tool_id)
  if (p.status === 'executed' || p.status === 'failed') {
    const result = p.result && typeof p.result === 'object' && !Array.isArray(p.result)
      ? p.result as Row
      : {}
    return json(
      p.status === 'executed'
        ? { proposal_id: id, status: p.status, result }
        : {
          proposal_id: id,
          status: p.status,
          error: typeof result.error === 'string' ? result.error : 'write_failed',
        },
    )
  }
  if (p.status !== 'proposed' && p.status !== 'confirmed') return fail('not_pending', 409)
  const recovering = p.status === 'confirmed'
  const stale = typeof p.expires_at !== 'string' ||
    Number.isNaN(new Date(String(p.expires_at)).getTime()) ||
    new Date(String(p.expires_at)).getTime() <= deps.now().getTime()
  if (stale && !recovering) {
    await audit(deps, m, {
      proposal_id: id,
      tool_id: toolId,
      params: {},
      outcome: 'refused',
      refusal_reason: 'stale_authority',
    })
    return fail('stale_authority', 409)
  }
  const g = gate(m, toolId, p.params)
  if (!g.ok || g.tool.risk !== 'commit') {
    const reason = g.ok ? 'not_a_commit' : g.error
    await audit(deps, m, {
      proposal_id: id,
      tool_id: toolId,
      params: p.params,
      outcome: 'refused',
      refusal_reason: reason,
    })
    const status = reason === 'not_in_tier' ? 403 : 422
    return fail(reason, status)
  }
  const authority = await orgAuthority(m)
  if (!authority || !ceilingAllows(authority.ceiling, actionKindOf(g.tool), 'approved_execution')) {
    const reason = authority ? 'org_ceiling' : 'authority_unavailable'
    await audit(deps, m, {
      proposal_id: id,
      tool_id: toolId,
      params: {},
      outcome: 'refused',
      refusal_reason: reason,
    })
    return fail(reason, authority ? 403 : 503)
  }
  const expectedDigest = typeof p.payload_digest === 'string' ? p.payload_digest : ''
  const actualDigest = await sha256Hex(canonicalJson({
    organization_id: m.orgId,
    member_id: typeof p.member_id === 'string' ? p.member_id : null,
    requested_by_user_id: typeof p.requested_by_user_id === 'string'
      ? p.requested_by_user_id
      : null,
    tool_id: toolId,
    params: p.params,
  }))
  if (expectedDigest !== actualDigest) {
    await audit(deps, m, {
      proposal_id: id,
      tool_id: toolId,
      params: {},
      outcome: 'refused',
      refusal_reason: 'payload_mismatch',
    })
    return fail('payload_mismatch', 409)
  }
  if (typeof p.execution_id !== 'string') return fail('execution_unavailable', 500)
  const executionId = p.execution_id
  let decidedAt = typeof p.decided_at === 'string' ? new Date(String(p.decided_at)) : null
  if (recovering) {
    // A recent confirmed row is another execution in flight, not a crashed
    // one. Internal commits finish in seconds; five minutes is deliberately
    // beyond the edge lifetime before a recovery attempt may continue it.
    const leaseText = typeof p.execution_lease_at === 'string'
      ? String(p.execution_lease_at)
      : (typeof p.decided_at === 'string' ? String(p.decided_at) : null)
    const leaseAt = leaseText ? new Date(leaseText) : null
    if (leaseAt && !Number.isNaN(leaseAt.getTime()) &&
      deps.now().getTime() - leaseAt.getTime() < 5 * 60_000) {
      return fail('execution_in_progress', 409)
    }
    // Recovery is itself claimed: lease_at moves only when the exact lease
    // read above is still current. decided_at stays the execution timestamp,
    // so retried facts do not drift while concurrent recoveries serialize.
    let leasedQuery = deps.admin.from('helm_proposals').update({
      execution_lease_at: deps.now().toISOString(),
    }).eq('id', id).eq('organization_id', m.orgId).eq('status', 'confirmed')
    leasedQuery = leaseText == null
      ? leasedQuery.is('execution_lease_at', null)
      : leasedQuery.eq('execution_lease_at', leaseText)
    const { data: leased, error: leaseError } = await leasedQuery.select('id')
    if (leaseError) return fail('write_failed', 500)
    if (((leased ?? []) as unknown[]).length === 0) return fail('execution_in_progress', 409)
  } else {
    // The server moves it to confirmed (0005: a member only dismisses), and
    // only from proposed: two confirms race to one.
    const { data: moved, error: me } = await deps.admin.from('helm_proposals').update({
      status: 'confirmed',
      execution_lease_at: deps.now().toISOString(),
    }).eq('id', id).eq('organization_id', m.orgId).eq('status', 'proposed').select(
      'id, decided_at',
    )
    if (me) return fail('write_failed', 500)
    if (((moved ?? []) as unknown[]).length === 0) return fail('execution_in_progress', 409)
    const claimed = ((moved ?? []) as Row[])[0]
    decidedAt = typeof claimed?.decided_at === 'string'
      ? new Date(String(claimed.decided_at))
      : deps.now()
  }
  const executionAt = decidedAt && !Number.isNaN(decidedAt.getTime()) ? decidedAt : deps.now()

  const r = await runTool(deps, m, g.tool, g.params, {
    id: executionId,
    at: executionAt,
    recovering,
  })
  const status = r.ok ? 'executed' : 'failed'
  const result = r.ok ? (r.result ?? {}) : { error: r.error }
  const { data: receiptRows, error: receiptError } = await deps.admin.from('helm_proposals').update({
    status,
    result,
  }).eq('id', id).eq('status', 'confirmed').select('id')
  if (receiptError || ((receiptRows ?? []) as unknown[]).length === 0) {
    return fail('write_failed', 502)
  }
  await audit(deps, m, { proposal_id: id, tool_id: toolId, params: g.params, outcome: status })
  return json(
    r.ok ? { proposal_id: id, status, result } : { proposal_id: id, status, error: r.error },
  )
}

export async function dismissProposal(deps: Deps, m: Member, body: Row): Promise<Response> {
  const p = await proposalOf(m, body.proposal_id)
  if (p instanceof Response) return p
  if (p.status !== 'proposed') return fail('not_pending', 409)
  // 0002's policy, said here too: a viewer or a consultant settles only their own.
  if (p.member_id == null && (m.role === 'viewer' || m.role === 'consultant')) {
    return fail('not_allowed', 403)
  }
  const { data, error } = await m.db.from('helm_proposals').update({ status: 'dismissed' }).eq(
    'id',
    String(p.id),
  ).eq('organization_id', m.orgId).eq('status', 'proposed').select('id')
  if (error) return fail('write_failed', 500)
  if (((data ?? []) as unknown[]).length === 0) return fail('not_allowed', 403)
  await audit(deps, m, {
    proposal_id: String(p.id),
    tool_id: String(p.tool_id),
    params: p.params,
    outcome: 'dismissed',
  })
  return json({ proposal_id: String(p.id), status: 'dismissed' })
}
