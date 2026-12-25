/* ops-ai — Helm on `dutiva` (ADR-0023 decision 5; HELM.md), one function,
   the action by `kind`. Every request is a JSON POST with the caller's
   JWT; every kind but `delete-account` carries `org_id` and is refused
   `not_a_member` (403) unless the caller is an unexpired member of an open
   organization — the role, a consultant's modules and the member id come
   from the server (ops_memberships on the caller's own JWT), never the
   request. The contract (request and answer per kind) is
   docs/ARCHITECTURE.md, Edge-function contract. */

import { authenticate, requireMember } from '../_shared/auth.ts'
import type { Deps } from '../_shared/deps.ts'
import { fail, json, langOf, readBody } from '../_shared/http.ts'
import { tierOf } from '../_shared/reach.ts'
import {
  deleteAccount,
  opsOperationIdFrom,
  readOpsErasureOperation,
  resumeOpsErasure,
} from './account.ts'
import {
  chatClear,
  chatFeedback,
  chatHistory,
  chatRegenerate,
  chatThreadDelete,
  chatThreadNew,
  chatThreadRename,
  chatThreads,
  chatTurn,
  chatUndo,
} from './chat.ts'
import { draftComms, draftDocument, draftPlan, reviewMemories, summary } from './drafting.ts'
import { confirmProposal, dismissProposal } from './proposals.ts'
import { toolsFor } from './tools.ts'

/** Hard outer transport bound for one Helm request envelope. The largest
    legitimate payload is four image data URLs just under their existing
    7,000,000-character caps plus bounded text/context/routing fields. This
    is an edge-memory ceiling, not a message-length or attachment policy. */
export const OPS_AI_REQUEST_LIMIT = 32 * 1024 * 1024

export const KINDS = [
  'chat',
  'chat_regenerate',
  'chat_undo',
  'chat_history',
  'chat_threads',
  'chat_thread_new',
  'chat_thread_rename',
  'chat_thread_delete',
  'chat_clear',
  'chat_feedback',
  'tools',
  'confirm-proposal',
  'dismiss-proposal',
  'review-memories',
  'draft-comms',
  'draft-document',
  'draft-plan',
  'summary',
  'delete-account',
] as const

export async function handle(req: Request, deps: Deps): Promise<Response> {
  if (req.method === 'OPTIONS') return new Response('ok')
  const body = await readBody(req, OPS_AI_REQUEST_LIMIT)
  if (body instanceof Response) return body
  const kind = body.kind === 'feedback' ? 'chat_feedback' : body.kind
  if (typeof kind !== 'string' || !(KINDS as readonly string[]).includes(kind)) {
    return fail('unknown_kind', 400)
  }

  let operationId: string | null = null
  if (kind === 'delete-account' && body.operationId !== undefined) {
    operationId = opsOperationIdFrom(body.operationId)
    if (operationId == null) return fail('invalid_operation_id', 400)
    const operation = await readOpsErasureOperation(deps, operationId)
    if (operation) {
      const retrying = await authenticate(req, deps)
      if (!(retrying instanceof Response) && retrying.userId !== operation.erased_user_id) {
        return fail('forbidden', 403)
      }
      if (operation.status === 'complete') return json({ deleted: true, replayed: true })
      return await resumeOpsErasure(deps, operation)
    }
  }

  const caller = await authenticate(req, deps)
  if (caller instanceof Response) return caller
  if (kind === 'delete-account') return await deleteAccount(deps, caller, operationId)

  const m = await requireMember(caller, body.org_id)
  if (m instanceof Response) return m
  const lang = langOf(body.lang)

  switch (kind) {
    case 'chat':
      return await chatTurn(deps, m, body, lang)
    case 'chat_regenerate':
      return await chatRegenerate(deps, m, body, lang)
    case 'chat_undo':
      return await chatUndo(deps, m, body)
    case 'chat_history':
      return await chatHistory(m, body)
    case 'chat_threads':
      return await chatThreads(m)
    case 'chat_thread_new':
      return await chatThreadNew(m, body)
    case 'chat_thread_rename':
      return await chatThreadRename(m, body)
    case 'chat_thread_delete':
      return await chatThreadDelete(m, body)
    case 'chat_clear':
      return await chatClear(m, body)
    case 'chat_feedback':
      return await chatFeedback(deps, m, body)
    case 'tools':
      return json({
        role: m.role,
        tier: tierOf(m.role),
        tools: toolsFor(m).map((t) => ({ id: t.id, risk: t.risk, module: t.module })),
      })
    case 'confirm-proposal':
      return await confirmProposal(deps, m, body, lang)
    case 'dismiss-proposal':
      return await dismissProposal(deps, m, body)
    case 'review-memories':
      return await reviewMemories(deps, m, body, lang)
    case 'draft-comms':
      return await draftComms(deps, m, body, lang)
    case 'draft-document':
      return await draftDocument(deps, m, body, lang)
    case 'draft-plan':
      return await draftPlan(deps, m, body, lang)
    case 'summary':
      return await summary(deps, m, body, lang)
  }
  return fail('unknown_kind', 400)
}
