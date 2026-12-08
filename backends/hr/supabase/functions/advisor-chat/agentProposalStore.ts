/* Server filing for Advisor action proposals. A write proposal is emitted
   only when current server authority allows it; its row is the immutable
   identity the later human approval consumes. Read-only proposals need no
   mutation permit and pass through unchanged. */

import type { SupabaseClient } from 'npm:@supabase/supabase-js@2'
import {
  actionKindOf,
  advisorAuthority,
  ceilingAllows,
  moduleOf,
  proposalDigest,
  roleWrites,
} from '../_shared/agentAuthorization.ts'
import { validAgentActionPayload } from '../_shared/agentActionPayload.ts'
import type { ProposedActionDraft } from './agentPropose.ts'

export const SERVER_WRITE_TOOLS = new Set([
  'tasks.create',
  'tasks.complete',
  'communications.log',
  'communications.mark_sent',
  'documents.approve',
  'documents.send_for_signature',
])

type Row = Record<string, unknown>

const str = (v: unknown) => (typeof v === 'string' ? v : '')

function oneTarget(list: Row[], keys: string[], needle: string): string | null {
  const wanted = needle.trim().toLowerCase()
  if (!wanted) return null
  const exact = list.filter((row) =>
    keys.some((key) => str(row[key]).trim().toLowerCase() === wanted),
  )
  const partial =
    exact.length > 0
      ? []
      : list.filter((row) =>
          keys.some((key) => str(row[key]).trim().toLowerCase().includes(wanted)),
        )
  const matches = exact.length > 0 ? exact : partial
  return matches.length === 1 && typeof matches[0].id === 'string' ? matches[0].id : null
}

async function resolveTargetId(
  userClient: SupabaseClient,
  orgId: string,
  toolId: string,
  params: Row,
): Promise<string | null> {
  const title = str(params.title)
  if (!title.trim()) return null
  if (toolId === 'tasks.complete') {
    const { data, error } = await userClient
      .from('compliance_tasks')
      .select('id,title')
      .eq('organization_id', orgId)
      .neq('status', 'cancelled')
      .limit(200)
    if (error || !Array.isArray(data)) return null
    return oneTarget(data as Row[], ['title'], title)
  }
  if (toolId === 'communications.mark_sent') {
    const { data, error } = await userClient
      .from('hr_communications')
      .select('id,title')
      .eq('organization_id', orgId)
      .limit(200)
    if (error || !Array.isArray(data)) return null
    return oneTarget(data as Row[], ['title'], title)
  }
  if (toolId === 'documents.approve' || toolId === 'documents.send_for_signature') {
    const { data, error } = await userClient
      .from('hr_generated_documents')
      .select('id,ref,title_en,title_fr')
      .eq('organization_id', orgId)
      .limit(300)
    if (error || !Array.isArray(data)) return null
    return oneTarget(data as Row[], ['title_en', 'title_fr', 'ref'], title)
  }
  return null
}

function targetRequired(toolId: string): boolean {
  return toolId !== 'tasks.create' && toolId !== 'communications.log'
}

export async function fileAdvisorProposals(
  userClient: SupabaseClient,
  admin: SupabaseClient,
  parts: {
    orgId: string
    userId: string
    conversationId: string
    actions: ProposedActionDraft[]
  },
): Promise<ProposedActionDraft[]> {
  const out: ProposedActionDraft[] = []
  for (const action of parts.actions) {
    if (!SERVER_WRITE_TOOLS.has(action.toolId)) {
      out.push(action)
      continue
    }
    const actionKind = actionKindOf(action.toolId)
    const module = moduleOf(action.toolId)
    const authority = await advisorAuthority(userClient, parts.orgId, parts.userId, module)
    if (
      !authority ||
      !authority.moduleAllowed ||
      !roleWrites(action.toolId, authority.role) ||
      !ceilingAllows(authority.ceiling, actionKind, 'proposal')
    ) {
      continue
    }
    const storedPayload: Row = { ...action.params }
    let targetId: string | null = null
    if (targetRequired(action.toolId)) {
      targetId = await resolveTargetId(userClient, parts.orgId, action.toolId, action.params)
      if (!targetId) continue
      /* The member sees the title; the immutable authority object also
         carries the exact row it named at filing time. Execution never
         rematches a mutable title. */
      storedPayload.targetId = targetId
    }
    if (!validAgentActionPayload(action.toolId, storedPayload)) continue
    const digest = await proposalDigest({
      orgId: parts.orgId,
      requestedByUserId: parts.userId,
      toolId: action.toolId,
      actionKind,
      payload: storedPayload,
    })
    const expiresAt = new Date(Date.now() + 7 * 24 * 60 * 60 * 1000).toISOString()
    const { data: inserted, error } = await admin
      .from('advisor_agent_proposals')
      .insert({
        organization_id: parts.orgId,
        conversation_id: parts.conversationId,
        requested_by_user_id: parts.userId,
        tool_id: action.toolId,
        action_kind: actionKind,
        payload: storedPayload,
        payload_digest: digest,
        authorization_revision: authority.revision,
        expires_at: expiresAt,
      })
      .select('id,expires_at')
      .single()
    let proposalId = typeof inserted?.id === 'string' ? inserted.id : null
    let storedExpiry = typeof inserted?.expires_at === 'string' ? inserted.expires_at : expiresAt
    if (error?.code === '23505') {
      const { data: existing } = await admin
        .from('advisor_agent_proposals')
        .select('id,expires_at')
        .eq('organization_id', parts.orgId)
        .eq('payload_digest', digest)
        .eq('status', 'pending')
        .maybeSingle()
      proposalId = typeof existing?.id === 'string' ? existing.id : null
      storedExpiry = typeof existing?.expires_at === 'string' ? existing.expires_at : storedExpiry
    }
    if (proposalId) {
      out.push({
        ...action,
        /* The core passes these back unchanged when the member confirms.
           They are routing identity, not authority: the server reloads the
           immutable row and never trusts the client-supplied params. */
        params: {
          ...action.params,
          ...(targetId ? { __serverTargetId: targetId } : {}),
          __serverProposalId: proposalId,
          __serverOrganizationId: parts.orgId,
        },
        proposalId,
        expiresAt: storedExpiry,
      })
    }
  }
  return out
}
