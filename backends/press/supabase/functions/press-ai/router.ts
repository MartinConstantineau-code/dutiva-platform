/* press-ai — Paige and the desk's member actions, one function, the action
   by `kind`. Every request is a JSON POST with the caller's JWT; every kind
   but `delete-account` carries `org_id` and is refused `not_a_member`
   (403) unless the caller belongs to it. The contract is the core's Press
   facade and the request/answer shapes pinned by this router's tests. */

import { authenticate, requireMember } from '../_shared/auth.ts'
import type { Deps } from '../_shared/deps.ts'
import { fail, json, langOf } from '../_shared/http.ts'
import { readJsonObjectAtMost } from '../_shared/httpBody.ts'
import {
  deleteAccount,
  pressOperationIdFrom,
  readPressErasureOperation,
  resumePressErasure,
} from './account.ts'
import { uploadAsset } from './assets.ts'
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
  react,
} from './chat.ts'
import {
  clusters,
  crisisDraft,
  draft,
  fetchMeta,
  mediaList,
  pitch,
  prepBrief,
  prompts,
  summary,
  tone,
  writeRelease,
} from './ops.ts'
import { acceptSuggestion, dismissSuggestion, forgetMemory } from './review.ts'

/** Hard outer transport bound for one Paige/desk request envelope. The
    largest legitimate payload is four image data URLs just under their
    existing 7,000,000-character caps plus bounded text/context/routing
    fields; one press-kit upload is smaller than that. This is an
    edge-memory ceiling, not a message-length, attachment or file policy. */
export const PRESS_AI_REQUEST_LIMIT = 32 * 1024 * 1024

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
  'react',
  'tone',
  'draft',
  'write-release',
  'pitch',
  'media-list',
  'prep-brief',
  'crisis-draft',
  'summary',
  'clusters',
  'prompts',
  'fetch-meta',
  'accept-suggestion',
  'dismiss-suggestion',
  'forget-memory',
  'upload-asset',
  'delete-account',
] as const

export async function handle(req: Request, deps: Deps): Promise<Response> {
  if (req.method === 'OPTIONS') return new Response('ok')
  if (req.method !== 'POST') return fail('method_not_allowed', 405)
  const read = await readJsonObjectAtMost(req, PRESS_AI_REQUEST_LIMIT)
  if (read.kind === 'too_large') return fail('request_too_large', 413)
  if (read.kind === 'bad_json') return fail('bad_json', 400)
  const body = read.value
  const kind = body.kind === 'feedback' ? 'chat_feedback' : body.kind
  if (typeof kind !== 'string' || !(KINDS as readonly string[]).includes(kind)) {
    return fail('unknown_kind', 400)
  }

  let operationId: string | null = null
  if (kind === 'delete-account' && body.operationId !== undefined) {
    operationId = pressOperationIdFrom(body.operationId)
    if (operationId == null) return fail('invalid_operation_id', 400)
    const operation = await readPressErasureOperation(deps, operationId)
    if (operation) {
      const retrying = await authenticate(req, deps)
      if (!(retrying instanceof Response) && retrying.userId !== operation.erased_user_id) {
        return fail('forbidden', 403)
      }
      if (operation.status === 'complete') return json({ deleted: true, replayed: true })
      return await resumePressErasure(deps, operation)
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
      return await chatUndo(m, body)
    case 'chat_history':
      return await chatHistory(m, body)
    case 'chat_threads':
      return await chatThreads(m)
    case 'chat_thread_new':
      return await chatThreadNew(m)
    case 'chat_thread_rename':
      return await chatThreadRename(m, body)
    case 'chat_thread_delete':
      return await chatThreadDelete(m, body)
    case 'chat_clear':
      return await chatClear(m, body)
    case 'chat_feedback':
      return await chatFeedback(m, body)
    case 'react':
      return await react(deps, m, body, lang)
    case 'tone':
      return await tone(deps, m, body)
    case 'draft':
      return await draft(deps, m, body)
    case 'write-release':
      return await writeRelease(deps, m, body)
    case 'pitch':
      return await pitch(deps, m, body, lang)
    case 'media-list':
      return await mediaList(deps, m, body, lang)
    case 'prep-brief':
      return await prepBrief(deps, m, body, lang)
    case 'crisis-draft':
      return await crisisDraft(deps, m, body)
    case 'summary':
      return await summary(deps, m, body, lang)
    case 'clusters':
      return await clusters(deps, m, body, lang)
    case 'prompts':
      return await prompts(deps, m, lang)
    case 'fetch-meta':
      return await fetchMeta(deps, body)
    case 'upload-asset':
      return await uploadAsset(deps, m, body)
    case 'accept-suggestion':
      return await acceptSuggestion(deps, m, body, lang)
    case 'dismiss-suggestion':
      return await dismissSuggestion(m, body)
    case 'forget-memory':
      return await forgetMemory(m, body)
  }
  return json({ error: 'unknown_kind' }, 400)
}
