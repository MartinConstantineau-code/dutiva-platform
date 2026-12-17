import { type SweepBackend } from './backend.ts'
import { RpcError } from '../_shared/rpc.ts'
import { fail, isChunkId, isUuid, ok } from '../_shared/http.ts'
import { declaredOver, readStreamAtMost } from '../_shared/httpBody.ts'
import { libraryObjectKey, presignObject, type S3Config, s3Config } from '../library-storage/s3.ts'

export interface SweepDeps {
  backend: SweepBackend
  env: (name: string) => string | undefined
  fetch: (input: string | URL, init?: RequestInit) => Promise<Response>
  now: () => Date
}

const REQUEST_BYTES = 16 * 1024
const DELETE_LEASE_SECONDS = 300

function invalid(): Response {
  return fail('invalid_request', 400)
}

async function secretMatches(given: string | null, expected: string | undefined): Promise<boolean> {
  if (!given || !expected) return false
  const encoder = new TextEncoder()
  const [left, right] = await Promise.all([
    crypto.subtle.digest('SHA-256', encoder.encode(given)),
    crypto.subtle.digest('SHA-256', encoder.encode(expected)),
  ])
  const a = new Uint8Array(left)
  const b = new Uint8Array(right)
  let diff = 0
  for (let index = 0; index < a.length; index += 1) diff |= a[index] ^ b[index]
  return diff === 0
}

async function sweepLeaseToken(userId: string): Promise<string> {
  const digest = await crypto.subtle.digest(
    'SHA-256',
    new TextEncoder().encode(`library lifecycle sweep v1:${userId}`),
  )
  const hex = [...new Uint8Array(digest)].map((b) => b.toString(16).padStart(2, '0')).join('')
  return `${hex.slice(0, 8)}-${hex.slice(8, 12)}-${hex.slice(12, 16)}-${hex.slice(16, 20)}-${
    hex.slice(20, 32)
  }`
}

function boundedInteger(value: unknown, fallback: number, maximum: number): number | null {
  const result = value === undefined ? fallback : value
  if (!Number.isInteger(result) || (result as number) < 1 || (result as number) > maximum) {
    return null
  }
  return result as number
}

function validLifecycleSummary(value: unknown): value is {
  expiredUploads: number
  retentionItems: number
  queuedChunks: number
  hasMore: boolean
} {
  if (!value || typeof value !== 'object' || Array.isArray(value)) return false
  const row = value as Record<string, unknown>
  return Number.isSafeInteger(row.expiredUploads) && (row.expiredUploads as number) >= 0 &&
    Number.isSafeInteger(row.retentionItems) && (row.retentionItems as number) >= 0 &&
    Number.isSafeInteger(row.queuedChunks) && (row.queuedChunks as number) >= 0 &&
    typeof row.hasMore === 'boolean'
}

function validErasureResult(value: unknown): value is {
  stage: 'objects_pending' | 'finished'
  chunkCount: number
  sealedBytes: number
} {
  if (!value || typeof value !== 'object' || Array.isArray(value)) return false
  const row = value as Record<string, unknown>
  return (row.stage === 'objects_pending' || row.stage === 'finished') &&
    Number.isSafeInteger(row.chunkCount) && (row.chunkCount as number) >= 0 &&
    Number.isSafeInteger(row.sealedBytes) && (row.sealedBytes as number) >= 0
}

function validChunkObjectKey(userId: string, chunkId: string, objectKey: string): boolean {
  const canonical = libraryObjectKey(userId, chunkId)
  if (objectKey === canonical) return true
  const prefix = `${canonical}/rewrite/`
  return objectKey.startsWith(prefix) && isUuid(objectKey.slice(prefix.length)) &&
    objectKey.slice(prefix.length) === objectKey.slice(prefix.length).toLowerCase()
}

async function drainUserObjects(
  userId: string,
  deleteBatch: number,
  deps: SweepDeps,
  config: S3Config,
): Promise<{ ok: boolean; deleted: number; erasureFinished: boolean }> {
  const leaseToken = await sweepLeaseToken(userId)
  let deleted = 0
  for (;;) {
    let claimed: Array<{ chunk_id: string; object_key: string }>
    try {
      claimed = await deps.backend.rpc<Array<{ chunk_id: string; object_key: string }>>(
        'shelf_claim_object_deletions',
        {
          p_user_id: userId,
          p_lease_token: leaseToken,
          p_limit: deleteBatch,
          p_lease_seconds: DELETE_LEASE_SECONDS,
        },
      )
    } catch {
      return { ok: false, deleted, erasureFinished: false }
    }
    if (!Array.isArray(claimed)) return { ok: false, deleted, erasureFinished: false }
    if (claimed.length === 0) break
    for (const row of claimed) {
      if (
        !isChunkId(row.chunk_id) || typeof row.object_key !== 'string' ||
        !validChunkObjectKey(userId, row.chunk_id, row.object_key)
      ) {
        return { ok: false, deleted, erasureFinished: false }
      }
      let response: Response
      try {
        const url = await presignObject(
          config,
          'DELETE',
          row.object_key,
          deps.now(),
          DELETE_LEASE_SECONDS,
        )
        response = await deps.fetch(url, { method: 'DELETE' })
      } catch {
        return { ok: false, deleted, erasureFinished: false }
      }
      if (
        !(response.status === 200 || response.status === 202 || response.status === 204 ||
          response.status === 404)
      ) {
        return { ok: false, deleted, erasureFinished: false }
      }
      try {
        await deps.backend.rpc('shelf_finish_object_deletion', {
          p_user_id: userId,
          p_chunk_id: row.chunk_id,
          p_object_key: row.object_key,
          p_lease_token: leaseToken,
        })
      } catch {
        return { ok: false, deleted, erasureFinished: false }
      }
      deleted += 1
    }
  }

  for (;;) {
    let claimedRewrites: Array<{ operation_id: string; chunk_id: string; object_key: string }>
    try {
      claimedRewrites = await deps.backend.rpc<
        Array<{ operation_id: string; chunk_id: string; object_key: string }>
      >(
        'shelf_claim_rewrite_cleanups',
        {
          p_user_id: userId,
          p_lease_token: leaseToken,
          p_limit: deleteBatch,
          p_lease_seconds: DELETE_LEASE_SECONDS,
        },
      )
    } catch {
      return { ok: false, deleted, erasureFinished: false }
    }
    if (!Array.isArray(claimedRewrites)) return { ok: false, deleted, erasureFinished: false }
    if (claimedRewrites.length === 0) break
    for (const row of claimedRewrites) {
      if (
        !isUuid(row.operation_id) || !isChunkId(row.chunk_id) ||
        typeof row.object_key !== 'string' ||
        !validChunkObjectKey(userId, row.chunk_id, row.object_key)
      ) {
        return { ok: false, deleted, erasureFinished: false }
      }
      let response: Response
      try {
        const url = await presignObject(
          config,
          'DELETE',
          row.object_key,
          deps.now(),
          DELETE_LEASE_SECONDS,
        )
        response = await deps.fetch(url, { method: 'DELETE' })
      } catch {
        return { ok: false, deleted, erasureFinished: false }
      }
      if (
        !(response.status === 200 || response.status === 202 || response.status === 204 ||
          response.status === 404)
      ) {
        return { ok: false, deleted, erasureFinished: false }
      }
      try {
        await deps.backend.rpc('shelf_finish_rewrite_cleanup', {
          p_user_id: userId,
          p_operation_id: row.operation_id.toLowerCase(),
          p_lease_token: leaseToken,
        })
      } catch {
        return { ok: false, deleted, erasureFinished: false }
      }
      deleted += 1
    }
  }

  let erasureFinished = false
  try {
    const erasure = await deps.backend.pendingErasure(userId)
    if (erasure && erasure.stage === 'objects_pending' && isUuid(erasure.operation_id)) {
      const finished = await deps.backend.rpc<unknown>('shelf_finish_account_erasure', {
        p_user_id: userId,
        p_operation_id: erasure.operation_id.toLowerCase(),
      })
      if (!validErasureResult(finished)) {
        return { ok: false, deleted, erasureFinished }
      }
      erasureFinished = finished.stage === 'finished'
    }
  } catch {
    return { ok: false, deleted, erasureFinished }
  }
  return { ok: true, deleted, erasureFinished }
}

export async function handle(req: Request, deps: SweepDeps): Promise<Response> {
  if (req.method !== 'POST') return fail('method_not_allowed', 405)
  if (!await secretMatches(req.headers.get('x-library-sweep'), deps.env('LIBRARY_SWEEP_SECRET'))) {
    return fail('not_authorized', 401)
  }
  if (declaredOver(req.headers, REQUEST_BYTES)) return fail('too_large', 413)
  const bytes = await readStreamAtMost(req.body, REQUEST_BYTES)
  if (bytes === null) return fail('too_large', 413)
  let body: Record<string, unknown> = {}
  if (bytes.length) {
    try {
      const parsed = JSON.parse(new TextDecoder().decode(bytes))
      if (!parsed || typeof parsed !== 'object' || Array.isArray(parsed)) {
        return fail('bad_json', 400)
      }
      body = parsed as Record<string, unknown>
    } catch {
      return fail('bad_json', 400)
    }
  }

  const itemLimit = boundedInteger(body.itemLimit, 64, 256)
  const manifestLimit = boundedInteger(body.manifestLimit, 64, 256)
  const userLimit = boundedInteger(body.userLimit, 16, 64)
  const deleteBatch = boundedInteger(body.deleteBatch, 16, 64)
  if (
    itemLimit === null || manifestLimit === null || userLimit === null || deleteBatch === null ||
    (body.prepare !== undefined && typeof body.prepare !== 'boolean')
  ) {
    return invalid()
  }
  const config = s3Config(deps.env)
  if (!config) return fail('server_misconfigured', 500)

  let preparation = {
    expiredUploads: 0,
    retentionItems: 0,
    queuedChunks: 0,
    hasMore: false,
  }
  if (body.prepare !== false) {
    try {
      const value = await deps.backend.rpc<unknown>('shelf_prepare_lifecycle', {
        p_item_limit: itemLimit,
        p_manifest_limit: manifestLimit,
      })
      if (!validLifecycleSummary(value)) return fail('lifecycle_prepare_failed', 503)
      preparation = value
    } catch (err) {
      if (err instanceof RpcError && err.message.includes('invalid_lifecycle')) return invalid()
      return fail('lifecycle_prepare_failed', 503)
    }
  }

  let users: string[] = []
  let deletionUsersComplete = true
  try {
    const rows = await deps.backend.rpc<Array<Record<string, unknown>>>(
      'shelf_object_deletion_users',
      {
        p_after_user: null,
        p_limit: userLimit,
      },
    )
    if (!Array.isArray(rows)) return fail('sweep_incomplete', 503, { retryable: true })
    let hasMore = false
    for (const row of rows) {
      if (!isUuid(row.user_id) || typeof row.has_more !== 'boolean') {
        return fail('sweep_incomplete', 503, { retryable: true })
      }
      hasMore = row.has_more
      users.push((row.user_id as string).toLowerCase())
    }
    deletionUsersComplete = users.length === 0 ? true : !hasMore
  } catch {
    return fail('sweep_incomplete', 503, { retryable: true })
  }

  let deletedObjects = 0
  let finishedErasures = 0
  let incomplete = false
  for (const userId of users) {
    const drained = await drainUserObjects(userId, deleteBatch, deps, config)
    deletedObjects += drained.deleted
    if (drained.erasureFinished) finishedErasures += 1
    if (!drained.ok) {
      incomplete = true
      break
    }
  }

  const result = {
    swept: !incomplete,
    expiredUploads: preparation.expiredUploads,
    retentionItems: preparation.retentionItems,
    queuedChunks: preparation.queuedChunks,
    preparationComplete: !preparation.hasMore,
    objectUsers: users.length,
    deletedObjects,
    finishedErasures,
    deletionUsersComplete,
  }
  if (incomplete) {
    return fail('sweep_incomplete', 503, { ...result, retryable: true })
  }
  return ok(result)
}
