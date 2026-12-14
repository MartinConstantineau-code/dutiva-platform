import type { SupabaseClient } from '@supabase/supabase-js'

/**
 * Press attachment erasure outside Postgres. SQL commits exact keys in
 * press_erasure_cleanups; these helpers remove those objects and retire the
 * receipt only when every one is gone.
 */

const CHUNK = 100

export async function removeExactStorageKeys(
  admin: SupabaseClient,
  bucket: string,
  keys: string[],
): Promise<{ ok: boolean; removed: number; error?: string }> {
  const unique = [...new Set(keys.filter((key) => key.trim() !== ''))]
  for (let at = 0; at < unique.length; at += CHUNK) {
    const { error } = await admin.storage.from(bucket).remove(unique.slice(at, at + CHUNK))
    if (error) return { ok: false, removed: at, error: 'storage_remove_failed' }
  }
  return { ok: true, removed: unique.length }
}

export async function finishPressErasureCleanup(
  admin: SupabaseClient,
  uid: string,
  bucket: string,
  keys: string[],
  attempts = 0,
  beforeRetire?: () => Promise<boolean>,
): Promise<{ ok: boolean; error?: string }> {
  const removed = await removeExactStorageKeys(admin, bucket, keys)
  if (removed.ok) {
    if (beforeRetire != null && !(await beforeRetire())) {
      return { ok: false, error: 'cleanup_operation_update_failed' }
    }
    const { error } = await admin
      .from('press_erasure_cleanups')
      .delete()
      .eq('erased_user_id', uid)
    if (error) return { ok: false, error: 'cleanup_receipt_delete_failed' }
    return { ok: true }
  }
  await admin
    .from('press_erasure_cleanups')
    .update({
      attempts: attempts + 1,
      last_error: removed.error ?? 'storage_remove_failed',
      updated_at: new Date().toISOString(),
    })
    .eq('erased_user_id', uid)
  return { ok: false, error: removed.error ?? 'storage_remove_failed' }
}

export async function processPressErasureCleanups(
  admin: SupabaseClient,
): Promise<{ pending: number; finished: number; failed: number }> {
  const { data: rows, error } = await admin
    .from('press_erasure_cleanups')
    .select('erased_user_id,bucket,storage_keys,attempts')
    .order('created_at', { ascending: true })
    .limit(100)
  if (error) return { pending: 0, finished: 0, failed: 1 }
  let finished = 0
  let failed = 0
  for (const row of rows ?? []) {
    const keys = Array.isArray(row.storage_keys) ? row.storage_keys.map(String) : []
    const done = await finishPressErasureCleanup(
      admin,
      String(row.erased_user_id),
      String(row.bucket ?? 'press-chat-attachments'),
      keys,
      Number(row.attempts ?? 0),
      async () => {
        const { error: operationError } = await admin
          .from('press_erasure_operations')
          .update({ status: 'complete', updated_at: new Date().toISOString() })
          .eq('erased_user_id', String(row.erased_user_id))
        return operationError == null
      },
    ).catch(() => ({ ok: false }))
    if (done.ok) finished++
    else failed++
  }
  return { pending: (rows ?? []).length, finished, failed }
}
