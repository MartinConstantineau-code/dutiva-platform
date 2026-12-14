/* delete-account: the caller leaves Press entirely, without asking anyone
   (self-serve). Their own rows go — memories, chats, chat attachments (and
   the stored files), invitations carrying their address, memberships,
   profile — with the auth user in one verified `press_erase_account`
   transaction. Usage and cost ledgers keep their organization evidence with
   the person key blanked. The organizations' desk records stay: they are the
   organization's book, and `created_by` falls to null. Exact attachment keys
   commit in a minimal cleanup receipt because storage is outside SQL.

   Refused with `last_owner` while the caller is the only owner of an
   organization that still has other members (0003's rule: the last owner
   stays) — they name another owner first. An organization they are alone
   in keeps its records for now, but with no member left it closes and the
   sweep purges it after 30 days, as in HR. */

import type { Caller } from '../_shared/auth.ts'
import type { Deps } from '../_shared/deps.ts'
import { fail, json } from '../_shared/http.ts'
import {
  finishPressErasureCleanup,
  removeExactStorageKeys,
} from '../_shared/erasureCleanup.ts'

type R = Record<string, unknown>


const OPERATION_ID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i
export function pressOperationIdFrom(value: unknown): string | null {
  const id = typeof value === 'string' ? value.trim() : ''
  return OPERATION_ID.test(id) ? id : null
}

export type PressErasureOperation = {
  operation_id: string
  erased_user_id: string
  status: 'account_deleted' | 'complete'
}

export async function readPressErasureOperation(
  deps: Deps,
  operationId: string,
): Promise<PressErasureOperation | null> {
  const { data, error } = await deps.admin
    .from('press_erasure_operations')
    .select('operation_id,erased_user_id,status')
    .eq('operation_id', operationId)
    .maybeSingle()
  if (error) throw new Error(`erasure_operation_read:${error.message}`)
  return (data as PressErasureOperation | null) ?? null
}

const incomplete = () =>
  json({
    error: 'delete_incomplete',
    step: 'storage',
    accountDeleted: true,
    recovery: 'server_cleanup_scheduled',
  }, 502)

async function finishTrackedCleanup(
  deps: Deps,
  uid: string,
  bucket: string,
  keys: string[],
  operationId: string | null,
) {
  const done = await finishPressErasureCleanup(deps.admin, uid, bucket, keys)
  if (!done.ok || operationId == null) return done
  const { error } = await deps.admin
    .from('press_erasure_operations')
    .update({ status: 'complete', updated_at: new Date().toISOString() })
    .eq('operation_id', operationId)
  return error ? { ok: false, error: 'cleanup_operation_update_failed' } : done
}

export async function resumePressErasure(
  deps: Deps,
  operation: PressErasureOperation,
): Promise<Response> {
  const uid = operation.erased_user_id
  const { data: receipt, error } = await deps.admin
    .from('press_erasure_cleanups')
    .select('bucket,storage_keys')
    .eq('erased_user_id', uid)
    .maybeSingle()
  if (error) return incomplete()
  const bucket = String((receipt as R | null)?.bucket ?? deps.env('PRESS_ATTACHMENTS_BUCKET') ?? 'press-chat-attachments')
  const keys = Array.isArray((receipt as R | null)?.storage_keys)
    ? ((receipt as R).storage_keys as unknown[]).map(String)
    : []
  const done = await finishTrackedCleanup(deps, uid, bucket, keys, operation.operation_id)
  return done.ok ? json({ deleted: true, replayed: true }) : incomplete()
}

export async function deleteAccount(deps: Deps, caller: Caller, operationId: string | null): Promise<Response> {
  const admin = deps.admin
  const uid = caller.userId
  const bucket = deps.env('PRESS_ATTACHMENTS_BUCKET') ?? 'press-chat-attachments'

  // Storage cannot join the SQL transaction. Remove the currently mapped
  // bytes first; the RPC captures the complete key set again after its table
  // locks, so a concurrent write committed during the race is still erased.
  const { data: files, error: filesError } = await admin
    .from('press_chat_attachments')
    .select('storage_key')
    .eq('user_id', uid)
  if (filesError) return fail('delete_failed', 500, { table: 'press_chat_attachments' })
  const firstKeys = ((files ?? []) as R[])
    .map((f) => String(f.storage_key ?? ''))
    .filter((k) => k !== '')
  const firstPass = await removeExactStorageKeys(admin, bucket, firstKeys)
  if (!firstPass.ok) return fail('delete_failed', 500, { table: 'storage.objects' })

  // Ownership admission, member rows and the auth identity are one database
  // transaction. The exact attachment keys committed in its cleanup receipt
  // are the authoritative post-commit storage list.
  const email = caller.email.trim().toLowerCase()
  const { data: erased, error: eraseError } = await admin.rpc('press_erase_account', {
    p_user: uid,
    p_email: email,
    p_operation_id: operationId,
  })
  if (eraseError) return fail('delete_failed', 500, { table: 'database' })
  const body = (erased ?? {}) as R
  if (body.error === 'last_owner') {
    return fail('last_owner', 409, { org_ids: body.org_ids ?? [] })
  }
  if (body.error === 'not_found' && operationId != null) {
    const operation = await readPressErasureOperation(deps, operationId)
    if (operation) return await resumePressErasure(deps, operation)
  }
  if (body.ok !== true) return fail('delete_failed', 500, { table: 'database' })

  const keys = Array.isArray(body.storage_keys) ? body.storage_keys.map(String) : []
  const secondPass = await finishTrackedCleanup(
    deps,
    uid,
    String(body.bucket ?? bucket),
    keys,
    operationId,
  )
  if (!secondPass.ok) return incomplete()
  return json({ deleted: true })
}
