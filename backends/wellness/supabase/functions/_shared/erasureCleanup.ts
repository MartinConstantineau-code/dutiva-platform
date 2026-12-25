/**
 * Wellness media erasure outside Postgres. The database purge commits a
 * minimal portal_erasure_cleanups receipt; these helpers remove the bytes
 * repeatedly during the post-delete access-token window, then retire the
 * receipt only when the prefix is empty and that window has closed.
 */

const MEDIA_BUCKET = 'community-media'
const PAGE = 100

export function wellnessMediaPrefix(userId: string): string {
  return `member/${userId}`
}

export async function removeWellnessMediaPrefix(
  db: any,
  userId: string,
): Promise<{ ok: boolean; removed: number; error?: string }> {
  const prefix = wellnessMediaPrefix(userId)
  let removed = 0
  for (;;) {
    const { data: objects, error: listError } = await db.storage
      .from(MEDIA_BUCKET)
      .list(prefix, { limit: PAGE })
    if (listError) return { ok: false, removed, error: 'media_list_failed' }
    const names = (objects ?? [])
      .map((o: { name?: string }) => String(o.name ?? ''))
      .filter((name: string) => name && name !== '.emptyFolderPlaceholder')
    if (!names.length) break
    const { error: removeError } = await db.storage
      .from(MEDIA_BUCKET)
      .remove(names.map((name: string) => `${prefix}/${name}`))
    if (removeError) return { ok: false, removed, error: 'media_delete_failed' }
    removed += names.length
    if (names.length < PAGE) break
  }
  return { ok: true, removed }
}

export async function finishWellnessErasureCleanup(
  db: any,
  userId: string,
  attempts = 0,
  sweepUntil?: string,
  beforeRetire?: () => Promise<boolean>,
): Promise<{ ok: boolean; error?: string; retired?: boolean }> {
  const removed = await removeWellnessMediaPrefix(db, userId)
  if (removed.ok) {
    const windowClosed = sweepUntil != null && Date.parse(sweepUntil) <= Date.now()
    if (windowClosed && beforeRetire != null && !(await beforeRetire())) {
      return { ok: false, error: 'cleanup_operation_update_failed' }
    }
    const query = db.from('portal_erasure_cleanups')
    const { error } = windowClosed
      ? await query.delete().eq('erased_user_id', userId)
      : await query.update({ last_error: null, updated_at: new Date().toISOString() })
        .eq('erased_user_id', userId)
    if (error) return { ok: false, error: 'cleanup_receipt_update_failed' }
    return { ok: true, retired: windowClosed }
  }
  await db
    .from('portal_erasure_cleanups')
    .update({
      attempts: attempts + 1,
      last_error: removed.error ?? 'media_delete_failed',
      updated_at: new Date().toISOString(),
    })
    .eq('erased_user_id', userId)
  return { ok: false, error: removed.error ?? 'media_delete_failed' }
}

export async function processWellnessErasureCleanups(
  db: any,
): Promise<{ pending: number; finished: number; failed: number }> {
  const { data: rows, error } = await db
    .from('portal_erasure_cleanups')
    .select('erased_user_id,attempts,sweep_until')
    .order('created_at', { ascending: true })
    .limit(100)
  if (error) return { pending: 0, finished: 0, failed: 1 }
  let finished = 0
  let failed = 0
  for (const row of rows ?? []) {
    const done = await finishWellnessErasureCleanup(
      db,
      String(row.erased_user_id),
      Number(row.attempts ?? 0),
      row.sweep_until == null ? undefined : String(row.sweep_until),
      async () => {
        const { error: operationError } = await db
          .from('portal_erasure_operations')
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
