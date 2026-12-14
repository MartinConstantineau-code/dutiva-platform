/* delete-account: the caller leaves Ops entirely, without asking anyone
   (self-serve). Their own rows go — Helm's attachments (rows and stored
   files), messages, threads, proposals and their own memories, their
   memberships (with them their notifications), their profile — with the
   auth user in one verified `ops_erase_account` transaction. The
   organizations' records stay: they are the organization's book, and
   `created_by` falls to null. Exact legacy attachment keys commit in a
   minimal cleanup receipt because storage is outside SQL.

   Refused with `last_owner` while the caller is the only owner of an open
   organization that still has other members (0003's rule: the last owner
   stays); they name another owner first. An organization they leave with no
   member at all is closed in the same transaction, to be purged by the
   sweep 30 days later. */

import type { Caller } from '../_shared/auth.ts'
import type { Deps } from '../_shared/deps.ts'
import { fail, json } from '../_shared/http.ts'
import {
  finishOpsErasureCleanup,
  removeExactStorageKeys,
} from '../_shared/erasureCleanup.ts'

type Row = Record<string, unknown>


const OPERATION_ID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i
export function opsOperationIdFrom(value: unknown): string | null {
  const id = typeof value === 'string' ? value.trim() : ''
  return OPERATION_ID.test(id) ? id : null
}

export type OpsErasureOperation = {
  operation_id: string
  erased_user_id: string
  status: 'account_deleted' | 'complete'
}

export async function readOpsErasureOperation(
  deps: Deps,
  operationId: string,
): Promise<OpsErasureOperation | null> {
  const { data, error } = await deps.admin
    .from('ops_erasure_operations')
    .select('operation_id,erased_user_id,status')
    .eq('operation_id', operationId)
    .maybeSingle()
  if (error) throw new Error(`erasure_operation_read:${error.message}`)
  return (data as OpsErasureOperation | null) ?? null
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
  const done = await finishOpsErasureCleanup(deps.admin, uid, bucket, keys)
  if (!done.ok || operationId == null) return done
  const { error } = await deps.admin
    .from('ops_erasure_operations')
    .update({ status: 'complete', updated_at: new Date().toISOString() })
    .eq('operation_id', operationId)
  return error ? { ok: false, error: 'cleanup_operation_update_failed' } : done
}

export async function resumeOpsErasure(
  deps: Deps,
  operation: OpsErasureOperation,
): Promise<Response> {
  const uid = operation.erased_user_id
  const { data: receipt, error } = await deps.admin
    .from('ops_erasure_cleanups')
    .select('bucket,storage_keys')
    .eq('erased_user_id', uid)
    .maybeSingle()
  if (error) return incomplete()
  const bucket = String((receipt as Row | null)?.bucket ?? deps.env('OPS_ATTACHMENTS_BUCKET') ?? 'helm-chat-attachments')
  const keys = Array.isArray((receipt as Row | null)?.storage_keys)
    ? ((receipt as Row).storage_keys as unknown[]).map(String)
    : []
  const done = await finishTrackedCleanup(deps, uid, bucket, keys, operation.operation_id)
  return done.ok ? json({ deleted: true, replayed: true, closing_org_ids: [] }) : incomplete()
}

export async function deleteAccount(deps: Deps, caller: Caller, operationId: string | null): Promise<Response> {
  const admin = deps.admin
  const uid = caller.userId
  const bucket = deps.env('OPS_ATTACHMENTS_BUCKET') ?? 'helm-chat-attachments'

  // Storage cannot join the SQL transaction. Remove the currently mapped
  // bytes first; the RPC captures the complete exact-key set again after its
  // table locks, so a row committed during the race is still erased.
  const { data: mine, error: memberError } = await admin
    .from('organization_members')
    .select('id')
    .eq('user_id', uid)
  if (memberError) return fail('read_failed', 500, { table: 'organization_members' })
  const memberIds = ((mine ?? []) as Row[]).map((m) => String(m.id))
  if (memberIds.length > 0) {
    const { data: files, error: filesError } = await admin
      .from('helm_chat_attachments')
      .select('storage_path')
      .in('member_id', memberIds)
    if (filesError) return fail('read_failed', 500, { table: 'helm_chat_attachments' })
    const firstKeys = ((files ?? []) as Row[])
      .map((f) => String(f.storage_path ?? ''))
      .filter((k) => k !== '')
    const firstPass = await removeExactStorageKeys(admin, bucket, firstKeys)
    if (!firstPass.ok) return fail('delete_failed', 500, { table: 'storage.objects' })
  }

  // Ownership admission, organization closure, member rows and the auth
  // identity are one database transaction. Its exact keys are authoritative
  // for the post-commit storage pass.
  const { data: erased, error: eraseError } = await admin.rpc('ops_erase_account', {
    p_user: uid,
    p_email: null,
    p_operation_id: operationId,
  })
  if (eraseError) return fail('delete_failed', 500, { table: 'database' })
  const body = (erased ?? {}) as Row
  if (body.error === 'last_owner') {
    return fail('last_owner', 409, { org_ids: body.org_ids ?? [] })
  }
  if (body.error === 'not_found' && operationId != null) {
    const operation = await readOpsErasureOperation(deps, operationId)
    if (operation) return await resumeOpsErasure(deps, operation)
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
  return json({ deleted: true, closing_org_ids: body.closing_org_ids ?? [] })
}
