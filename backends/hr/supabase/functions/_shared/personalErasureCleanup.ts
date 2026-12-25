import type { SupabaseClient } from 'npm:@supabase/supabase-js@2'

/**
 * Personal storage erasure outside the auth-delete transaction. SQL commits
 * minimal personal_erasure_cleanups receipts; these helpers remove the bytes
 * repeatedly during the post-delete access-token window, then retire each
 * receipt only when its uid prefix is empty and that window has closed.
 */

const PAGE = 100
const OPTIONAL_LEGACY_BUCKET = 'health-journal-images'

async function keysUnder(
  admin: SupabaseClient,
  bucket: string,
  prefix: string,
): Promise<string[]> {
  const out: string[] = []
  const walk = async (folder: string): Promise<void> => {
    for (let offset = 0; ; offset += PAGE) {
      const { data, error } = await admin.storage.from(bucket).list(folder, { limit: PAGE, offset })
      if (error) throw new Error('storage_list_failed')
      for (const item of data ?? []) {
        if (!item.name || item.name === '.emptyFolderPlaceholder') continue
        const path = folder ? `${folder}/${item.name}` : item.name
        if (item.id == null) await walk(path)
        else out.push(path)
      }
      if ((data ?? []).length < PAGE) break
    }
  }
  await walk(prefix)
  return out
}

export async function removePersonalObjects(
  admin: SupabaseClient,
  bucket: string,
  uid: string,
): Promise<{ ok: boolean; removed: number; error?: string }> {
  const { data: buckets, error: bucketsError } = await admin.storage.listBuckets()
  if (bucketsError) return { ok: false, removed: 0, error: 'storage_bucket_list_failed' }
  const exists = (buckets ?? []).some((b) => b.id === bucket || b.name === bucket)
  if (!exists) {
    // The legacy wrong-product health bucket is absent where that data was
    // never migrated. Its absence is complete erasure; every other missing
    // bucket is a deployment failure and must not be treated as success.
    if (bucket === OPTIONAL_LEGACY_BUCKET) return { ok: true, removed: 0 }
    return { ok: false, removed: 0, error: 'storage_bucket_missing' }
  }

  let keys: string[] = []
  try {
    keys = await keysUnder(admin, bucket, uid)
  } catch (_) {
    return { ok: false, removed: 0, error: 'storage_list_failed' }
  }
  for (let at = 0; at < keys.length; at += PAGE) {
    const { error } = await admin.storage.from(bucket).remove(keys.slice(at, at + PAGE))
    if (error) return { ok: false, removed: at, error: 'storage_remove_failed' }
  }
  return { ok: true, removed: keys.length }
}

export async function finishPersonalErasureCleanup(
  admin: SupabaseClient,
  uid: string,
  bucket: string,
  attempts = 0,
  sweepUntil?: string,
  beforeRetire?: () => Promise<boolean>,
): Promise<{ ok: boolean; error?: string; retired?: boolean }> {
  const removed = await removePersonalObjects(admin, bucket, uid)
  if (removed.ok) {
    const windowClosed = sweepUntil != null && Date.parse(sweepUntil) <= Date.now()
    if (windowClosed && beforeRetire != null && !(await beforeRetire())) {
      return { ok: false, error: 'cleanup_operation_update_failed' }
    }
    const query = admin.from('personal_erasure_cleanups')
    const { error } = windowClosed
      ? await query.delete().eq('erased_user_id', uid).eq('bucket', bucket)
      : await query.update({ last_error: null, updated_at: new Date().toISOString() })
        .eq('erased_user_id', uid)
        .eq('bucket', bucket)
    if (error) return { ok: false, error: 'cleanup_receipt_update_failed' }
    return { ok: true, retired: windowClosed }
  }
  await admin
    .from('personal_erasure_cleanups')
    .update({
      attempts: attempts + 1,
      last_error: removed.error ?? 'storage_remove_failed',
      updated_at: new Date().toISOString(),
    })
    .eq('erased_user_id', uid)
    .eq('bucket', bucket)
  return { ok: false, error: removed.error ?? 'storage_remove_failed' }
}

export async function completePersonalErasureOperations(
  admin: SupabaseClient,
  uid: string,
  currentBucket: string,
  operationId?: string,
): Promise<boolean> {
  const { data: receipts, error: receiptsError } = await admin
    .from('personal_erasure_cleanups')
    .select('bucket')
    .eq('erased_user_id', uid)
  if (receiptsError) return false
  const lastReceipt = (receipts ?? []).every((row) => String(row.bucket) === currentBucket)
  if (!lastReceipt) return true
  let query = admin
    .from('personal_erasure_operations')
    .update({ status: 'complete', updated_at: new Date().toISOString() })
    .eq('erased_user_id', uid)
  if (operationId != null) query = query.eq('operation_id', operationId)
  const { error } = await query
  return error == null
}

export async function processPersonalErasureCleanups(
  admin: SupabaseClient,
): Promise<{ pending: number; finished: number; failed: number }> {
  const { data: rows, error } = await admin
    .from('personal_erasure_cleanups')
    .select('erased_user_id,bucket,attempts,sweep_until')
    .order('created_at', { ascending: true })
    .limit(100)
  if (error) return { pending: 0, finished: 0, failed: 1 }
  let finished = 0
  let failed = 0
  for (const row of rows ?? []) {
    const done = await finishPersonalErasureCleanup(
      admin,
      String(row.erased_user_id),
      String(row.bucket),
      Number(row.attempts ?? 0),
      row.sweep_until == null ? undefined : String(row.sweep_until),
      async () =>
        await completePersonalErasureOperations(
          admin,
          String(row.erased_user_id),
          String(row.bucket),
        ),
    ).catch(() => ({ ok: false }))
    if (done.ok) finished++
    else failed++
  }
  return { pending: (rows ?? []).length, finished, failed }
}
