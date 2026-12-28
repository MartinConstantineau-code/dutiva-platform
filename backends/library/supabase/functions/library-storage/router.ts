import type { LibraryBackend } from './types.ts'
import { RpcError } from '../_shared/rpc.ts'
import { bearer, fail, isChunkId, isUuid, json, ok } from '../_shared/http.ts'
import { readJsonObjectAtMost } from '../_shared/httpBody.ts'
import { libraryObjectKey, presignObject, type S3Config, s3Config } from './s3.ts'

export interface StorageDeps {
  backend: LibraryBackend
  env: (name: string) => string | undefined
  fetch: (input: string | URL, init?: RequestInit) => Promise<Response>
  now: () => Date
}

const REQUEST_BYTES = 1024 * 1024
const SIGN_SECONDS = 900
const DELETE_BATCH = 16

interface Caller {
  userId: string
  deviceId?: string
}

async function authenticate(req: Request, deps: StorageDeps): Promise<Caller | Response> {
  const token = bearer(req)
  if (!token) return fail('not_signed_in', 401)
  if (deps.backend.principal) {
    const principal = await deps.backend.principal(token)
    if (!principal || !isUuid(principal.userId)) return fail('not_signed_in', 401)
    return principal
  }
  const userId = await deps.backend.userId(token)
  if (!userId || !isUuid(userId)) return fail('not_signed_in', 401)
  return { userId }
}

function credentialMismatch(caller: Caller, body: Record<string, unknown>): boolean {
  return caller.deviceId !== undefined &&
    (!isUuid(body.deviceId) || (body.deviceId as string).toLowerCase() !== caller.deviceId)
}

function invalid(): Response {
  return fail('invalid_request', 400)
}

function errorCode(err: unknown): string | null {
  if (!(err instanceof RpcError)) return null
  const message = err.message
  const known = [
    'account_required',
    'invalid_manifest',
    'invalid_chunk_batch',
    'invalid_deletion_claim',
    'invalid_export',
    'invalid_erasure',
    'operation_conflict',
    'manifest_not_found',
    'manifest_not_open',
    'manifest_expired',
    'manifest_overflow',
    'unexpected_chunk',
    'upload_incomplete',
    'quota_exceeded',
    'chunk_deleting',
    'chunk_size_conflict',
    'item_not_found',
    'item_not_tombstoned',
    'deletion_lease_mismatch',
    'chunk_referenced',
    'erasure_not_found',
    'erasure_incomplete',
    'deletion_incomplete',
    'invalid_rewrite',
    'invalid_cleanup_status',
    'chunk_not_found',
    'rewrite_not_referenced',
    'rewrite_in_progress',
    'rewrite_not_found',
    'rewrite_cancelled',
    'rewrite_expired',
    'rewrite_size_conflict',
    'chunk_upload_in_progress',
  ]
  return known.find((code) => message.includes(code)) ?? null
}

function rpcFailure(err: unknown): Response {
  const code = errorCode(err)
  if (code) {
    const status = code === 'account_required'
      ? 403
      : code === 'manifest_not_found' || code === 'item_not_found' ||
          code === 'erasure_not_found' ||
          code === 'chunk_not_found' || code === 'rewrite_not_found'
      ? 404
      : code === 'invalid_manifest' || code === 'invalid_chunk_batch' ||
          code === 'invalid_deletion_claim' || code === 'invalid_export' ||
          code === 'invalid_erasure' || code === 'invalid_rewrite' ||
          code === 'invalid_cleanup_status'
      ? 400
      : 409
    return fail(code, status)
  }
  return fail('storage_write_failed', 503)
}

async function limited(
  deps: StorageDeps,
  userId: string,
  action: string,
): Promise<Response | null> {
  try {
    const allowed = await deps.backend.rpc<boolean>('shelf_claim_storage_rate', {
      p_user_id: userId,
      p_action: action,
    })
    return allowed ? null : fail('rate_limited', 429)
  } catch (err) {
    return rpcFailure(err)
  }
}

async function deletionLeaseToken(userId: string, itemId: string): Promise<string> {
  const digest = await crypto.subtle.digest(
    'SHA-256',
    new TextEncoder().encode(`library deletion lease v1:${userId}:${itemId}`),
  )
  const hex = [...new Uint8Array(digest)].map((b) => b.toString(16).padStart(2, '0')).join('')
  return `${hex.slice(0, 8)}-${hex.slice(8, 12)}-${hex.slice(12, 16)}-${hex.slice(16, 20)}-${
    hex.slice(20, 32)
  }`
}

function validChunkBatch(value: unknown): value is Array<{ chunkId: string; sealedBytes: number }> {
  if (!Array.isArray(value) || value.length < 1 || value.length > 512) return false
  return value.every((row) =>
    row && typeof row === 'object' && !Array.isArray(row) &&
    isChunkId((row as Record<string, unknown>).chunkId) &&
    Number.isInteger((row as Record<string, unknown>).sealedBytes) &&
    (row as Record<string, number>).sealedBytes >= 43 &&
    (row as Record<string, number>).sealedBytes <= 262186
  )
}

function validChunkObjectKey(userId: string, chunkId: string, objectKey: string): boolean {
  const canonical = libraryObjectKey(userId, chunkId)
  if (objectKey === canonical) return true
  const prefix = `${canonical}/rewrite/`
  return objectKey.startsWith(prefix) && isUuid(objectKey.slice(prefix.length)) &&
    objectKey.slice(prefix.length) === objectKey.slice(prefix.length).toLowerCase()
}

async function headObject(
  deps: StorageDeps,
  config: S3Config,
  key: string,
): Promise<{ kind: 'ok'; bytes: number } | { kind: 'missing' } | { kind: 'unavailable' }> {
  let url: string
  try {
    url = await presignObject(config, 'HEAD', key, deps.now(), 300)
  } catch {
    return { kind: 'unavailable' }
  }
  let res: Response
  try {
    res = await deps.fetch(url, { method: 'HEAD' })
  } catch {
    return { kind: 'unavailable' }
  }
  if (res.status === 404) return { kind: 'missing' }
  if (!res.ok) return { kind: 'unavailable' }
  const raw = res.headers.get('content-length')
  if (!raw || !/^\d+$/.test(raw)) return { kind: 'unavailable' }
  return { kind: 'ok', bytes: Number(raw) }
}

async function openUpload(
  body: Record<string, unknown>,
  caller: Caller,
  deps: StorageDeps,
): Promise<Response> {
  if (!isUuid(body.opId) || !isUuid(body.itemId)) return invalid()
  const expected = body.expectedChunks
  const total = body.totalSealedBytes
  if (!Number.isInteger(expected) || !Number.isInteger(total)) return invalid()
  const rateLimited = await limited(deps, caller.userId, 'open_upload')
  if (rateLimited) return rateLimited
  try {
    const manifestId = await deps.backend.rpc<string>('shelf_open_upload', {
      p_user_id: caller.userId,
      p_operation_id: body.opId,
      p_item_id: body.itemId,
      p_expected_chunks: expected,
      p_total_sealed_bytes: total,
    })
    const manifest = await deps.backend.manifest(caller.userId, manifestId)
    if (!manifest) return fail('storage_write_failed', 503)
    return ok({ manifestId, state: manifest.state, expiresAt: manifest.expires_at })
  } catch (err) {
    return rpcFailure(err)
  }
}

async function addChunks(
  body: Record<string, unknown>,
  caller: Caller,
  deps: StorageDeps,
): Promise<Response> {
  if (!isUuid(body.manifestId) || !validChunkBatch(body.chunks)) return invalid()
  const rateLimited = await limited(deps, caller.userId, 'add_chunks')
  if (rateLimited) return rateLimited
  try {
    const inserted = await deps.backend.rpc<number>('shelf_add_manifest_chunks', {
      p_user_id: caller.userId,
      p_manifest_id: body.manifestId,
      p_chunks: body.chunks,
    })
    return ok({ inserted })
  } catch (err) {
    return rpcFailure(err)
  }
}

async function signUpload(
  body: Record<string, unknown>,
  caller: Caller,
  deps: StorageDeps,
  config: S3Config,
): Promise<Response> {
  if (!isUuid(body.manifestId) || !isChunkId(body.chunkId)) return invalid()
  const rateLimited = await limited(deps, caller.userId, 'sign_upload')
  if (rateLimited) return rateLimited
  try {
    const [manifest, declared] = await Promise.all([
      deps.backend.manifest(caller.userId, body.manifestId),
      deps.backend.manifestChunk(caller.userId, body.manifestId, body.chunkId),
    ])
    if (!manifest || !declared) return fail('manifest_not_found', 404)
    if (manifest.state !== 'open') return fail('manifest_not_open', 409)
    if (Date.parse(manifest.expires_at) <= deps.now().getTime()) {
      return fail('manifest_expired', 409)
    }
    if (await deps.backend.deletionPending(caller.userId, body.chunkId)) {
      return fail('chunk_deleting', 409)
    }
    const existing = await deps.backend.chunk(caller.userId, body.chunkId)
    if (existing) {
      // Recompaction permits several valid sealed byte lengths for the same
      // plaintext chunk id. A ledgered copy is already deduplicated regardless
      // of which compression generation the device is holding.
      return ok({ alreadyPresent: true, sealedBytes: existing.sealed_bytes })
    }
    // Record issuance in the database before creating the URL. Erasure and
    // lifecycle cleanup use this evidence to delay deletion until the signed
    // PUT can no longer land; if the response is lost after this point, the
    // delay is conservative rather than missing.
    await deps.backend.rpc('shelf_mark_chunk_sign', {
      p_user_id: caller.userId,
      p_manifest_id: body.manifestId,
      p_chunk_id: body.chunkId,
    })
    const raced = await deps.backend.chunk(caller.userId, body.chunkId)
    if (raced) {
      // The first completion may have won between the pre-check and signing
      // evidence. The extra sign row is conservative drainage evidence only;
      // never issue a capability that could overwrite the ledgered object.
      return ok({ alreadyPresent: true, sealedBytes: raced.sealed_bytes })
    }
    const url = await presignObject(
      config,
      'PUT',
      libraryObjectKey(caller.userId, body.chunkId),
      deps.now(),
      SIGN_SECONDS,
    )
    return ok({ alreadyPresent: false, url, expiresIn: SIGN_SECONDS })
  } catch (err) {
    return rpcFailure(err)
  }
}

async function completeChunk(
  body: Record<string, unknown>,
  caller: Caller,
  deps: StorageDeps,
  config: S3Config,
): Promise<Response> {
  if (!isUuid(body.manifestId) || !isChunkId(body.chunkId)) return invalid()
  const rateLimited = await limited(deps, caller.userId, 'complete_chunk')
  if (rateLimited) return rateLimited
  try {
    const [manifest, declared] = await Promise.all([
      deps.backend.manifest(caller.userId, body.manifestId),
      deps.backend.manifestChunk(caller.userId, body.manifestId, body.chunkId),
    ])
    if (!manifest) return fail('manifest_not_found', 404)
    if (!declared) return fail('unexpected_chunk', 409)
    if (manifest.state === 'aborted') return fail('manifest_not_open', 409)
    if (
      manifest.state === 'open' && Date.parse(manifest.expires_at) <= deps.now().getTime()
    ) {
      return fail('manifest_expired', 409)
    }
    if (await deps.backend.deletionPending(caller.userId, body.chunkId)) {
      return fail('chunk_deleting', 409)
    }
    const existing = await deps.backend.chunk(caller.userId, body.chunkId)
    if (existing) {
      // An already-ledgered chunk id is successful deduplication even when the
      // hosted generation is rewrite-specific. The database completion path is
      // still used so it can queue any obsolete canonical first-upload object
      // for object-only cleanup; no canonical HEAD is required.
      await deps.backend.rpc('shelf_complete_chunk', {
        p_user_id: caller.userId,
        p_manifest_id: body.manifestId,
        p_chunk_id: body.chunkId,
        p_sealed_bytes: existing.sealed_bytes,
      })
      return ok({ completed: true, sealedBytes: existing.sealed_bytes })
    }
    const key = libraryObjectKey(caller.userId, body.chunkId)
    const landed = await headObject(deps, config, key)
    if (landed.kind === 'unavailable') return fail('storage_unavailable', 503)
    if (landed.kind === 'missing' || landed.bytes !== declared.sealed_bytes) {
      return fail('upload_incomplete', 409)
    }
    await deps.backend.rpc('shelf_complete_chunk', {
      p_user_id: caller.userId,
      p_manifest_id: body.manifestId,
      p_chunk_id: body.chunkId,
      p_sealed_bytes: landed.bytes,
    })
    return ok({ completed: true, sealedBytes: landed.bytes })
  } catch (err) {
    return rpcFailure(err)
  }
}

async function commitUpload(
  body: Record<string, unknown>,
  caller: Caller,
  deps: StorageDeps,
): Promise<Response> {
  if (!isUuid(body.manifestId)) return invalid()
  const rateLimited = await limited(deps, caller.userId, 'commit_upload')
  if (rateLimited) return rateLimited
  try {
    await deps.backend.rpc('shelf_commit_manifest', {
      p_user_id: caller.userId,
      p_manifest_id: body.manifestId,
    })
    return ok({ committed: true })
  } catch (err) {
    return rpcFailure(err)
  }
}

async function signDownload(
  body: Record<string, unknown>,
  caller: Caller,
  deps: StorageDeps,
  config: S3Config,
): Promise<Response> {
  if (!isChunkId(body.chunkId)) return invalid()
  const rateLimited = await limited(deps, caller.userId, 'sign_download')
  if (rateLimited) return rateLimited
  try {
    const chunk = await deps.backend.chunk(caller.userId, body.chunkId)
    if (!chunk) return fail('chunk_not_found', 404)
    if (await deps.backend.deletionPending(caller.userId, body.chunkId)) {
      return fail('chunk_deleting', 409)
    }
    const url = await presignObject(config, 'GET', chunk.object_key, deps.now(), SIGN_SECONDS)
    return ok({ url, expiresIn: SIGN_SECONDS, sealedBytes: chunk.sealed_bytes })
  } catch (err) {
    return rpcFailure(err)
  }
}

interface RewriteOperation {
  state: 'signing' | 'completed' | 'cancelled'
  objectKey: string
  declaredSealedBytes: number
  expiresAt: string
}

function rewriteOperation(value: unknown): RewriteOperation | null {
  if (!value || typeof value !== 'object' || Array.isArray(value)) return null
  const row = value as Record<string, unknown>
  const objectKey = row.objectKey ?? row.object_key
  const declaredSealedBytes = row.declaredSealedBytes ?? row.declared_sealed_bytes
  const expiresAt = row.expiresAt ?? row.expires_at
  if (
    !(row.state === 'signing' || row.state === 'completed' || row.state === 'cancelled') ||
    typeof objectKey !== 'string' ||
    !Number.isSafeInteger(declaredSealedBytes) ||
    (declaredSealedBytes as number) < 43 ||
    (declaredSealedBytes as number) > 262186 ||
    typeof expiresAt !== 'string'
  ) return null
  return {
    state: row.state,
    objectKey,
    declaredSealedBytes: declaredSealedBytes as number,
    expiresAt,
  }
}

async function signRewrite(
  body: Record<string, unknown>,
  caller: Caller,
  deps: StorageDeps,
  config: S3Config,
): Promise<Response> {
  if (!isUuid(body.opId) || !isChunkId(body.chunkId) || !Number.isInteger(body.sealedBytes)) {
    return invalid()
  }
  const rateLimited = await limited(deps, caller.userId, 'sign_rewrite')
  if (rateLimited) return rateLimited
  try {
    const operation = await deps.backend.rpc<unknown>('shelf_sign_rewrite', {
      p_user_id: caller.userId,
      p_operation_id: (body.opId as string).toLowerCase(),
      p_chunk_id: body.chunkId,
      p_declared_sealed_bytes: body.sealedBytes,
    })
    const rewrite = rewriteOperation(operation)
    if (!rewrite) return fail('storage_write_failed', 503)
    if (rewrite.state !== 'signing') {
      return fail(rewrite.state === 'cancelled' ? 'rewrite_cancelled' : 'operation_conflict', 409)
    }
    if (!validChunkObjectKey(caller.userId, body.chunkId, rewrite.objectKey)) {
      return fail('storage_write_failed', 503)
    }
    const url = await presignObject(config, 'PUT', rewrite.objectKey, deps.now(), SIGN_SECONDS)
    return ok({
      url,
      expiresIn: SIGN_SECONDS,
      objectKey: rewrite.objectKey,
      declaredSealedBytes: rewrite.declaredSealedBytes,
    })
  } catch (err) {
    return rpcFailure(err)
  }
}

async function completeRewrite(
  body: Record<string, unknown>,
  caller: Caller,
  deps: StorageDeps,
  config: S3Config,
): Promise<Response> {
  if (!isUuid(body.opId) || !isChunkId(body.chunkId)) return invalid()
  const operationId = (body.opId as string).toLowerCase()
  const rateLimited = await limited(deps, caller.userId, 'complete_rewrite')
  if (rateLimited) return rateLimited
  try {
    const rows = await deps.backend.rpc<Array<unknown>>('shelf_rewrite_operation', {
      p_user_id: caller.userId,
      p_operation_id: operationId,
      p_chunk_id: body.chunkId,
    })
    const operation = rewriteOperation(Array.isArray(rows) && rows.length === 1 ? rows[0] : null)
    if (!operation) return fail('rewrite_not_found', 404)
    if (!validChunkObjectKey(caller.userId, body.chunkId, operation.objectKey)) {
      return fail('storage_read_failed', 503)
    }
    if (operation.state === 'completed') {
      return ok({ completed: true, sealedBytes: operation.declaredSealedBytes })
    }
    if (operation.state === 'cancelled') return fail('rewrite_cancelled', 409)
    if (Date.parse(operation.expiresAt) <= deps.now().getTime()) {
      return fail('rewrite_expired', 409)
    }

    const landed = await headObject(deps, config, operation.objectKey)
    if (landed.kind === 'unavailable') return fail('storage_unavailable', 503)
    if (landed.kind === 'missing') {
      await deps.backend.rpc('shelf_cancel_rewrite', {
        p_user_id: caller.userId,
        p_operation_id: operationId,
        p_chunk_id: body.chunkId,
      })
      return fail('rewrite_incomplete', 409)
    }
    if (landed.bytes !== operation.declaredSealedBytes) {
      await deps.backend.rpc('shelf_cancel_rewrite', {
        p_user_id: caller.userId,
        p_operation_id: operationId,
        p_chunk_id: body.chunkId,
      })
      return fail('rewrite_size_conflict', 409)
    }
    await deps.backend.rpc('shelf_complete_rewrite', {
      p_user_id: caller.userId,
      p_operation_id: operationId,
      p_chunk_id: body.chunkId,
      p_sealed_bytes: landed.bytes,
    })
    return ok({ completed: true, sealedBytes: landed.bytes })
  } catch (err) {
    return rpcFailure(err)
  }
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

async function exportChunks(
  body: Record<string, unknown>,
  caller: Caller,
  deps: StorageDeps,
  config: S3Config,
): Promise<Response> {
  const after = body.afterChunkId ?? null
  const limit = body.limit ?? 128
  if ((after !== null && !isChunkId(after)) || !Number.isInteger(limit)) return invalid()
  if ((limit as number) < 1 || (limit as number) > 256) return invalid()
  const rateLimited = await limited(deps, caller.userId, 'export_chunks')
  if (rateLimited) return rateLimited
  try {
    const rows = await deps.backend.rpc<Array<Record<string, unknown>>>('shelf_export_chunks', {
      p_user_id: caller.userId,
      p_after_chunk: after,
      p_limit: limit,
    })
    if (!Array.isArray(rows)) return fail('storage_read_failed', 503)
    const chunks = []
    let hasMore = false
    for (const row of rows) {
      if (
        !isChunkId(row.chunk_id) || typeof row.object_key !== 'string' ||
        !validChunkObjectKey(caller.userId, row.chunk_id, row.object_key) ||
        !Number.isSafeInteger(row.sealed_bytes) ||
        (row.sealed_bytes as number) < 43 || (row.sealed_bytes as number) > 262186 ||
        typeof row.has_more !== 'boolean'
      ) {
        return fail('storage_read_failed', 503)
      }
      hasMore = row.has_more
      chunks.push({
        chunkId: row.chunk_id,
        sealedBytes: row.sealed_bytes,
        url: await presignObject(config, 'GET', row.object_key, deps.now(), SIGN_SECONDS),
        expiresIn: SIGN_SECONDS,
      })
    }
    return ok({
      chunks,
      cursor: chunks.length ? chunks[chunks.length - 1].chunkId : after,
      complete: chunks.length === 0 ? true : !hasMore,
    })
  } catch (err) {
    return rpcFailure(err)
  }
}

async function eraseAccount(
  body: Record<string, unknown>,
  caller: Caller,
  deps: StorageDeps,
  config: S3Config,
): Promise<Response> {
  if (!isUuid(body.operationId)) return invalid()
  const operationId = (body.operationId as string).toLowerCase()
  let existing: Awaited<ReturnType<LibraryBackend['erasureOperation']>>
  try {
    existing = await deps.backend.erasureOperation(caller.userId)
  } catch (err) {
    return rpcFailure(err)
  }
  if (!existing) {
    const rateLimited = await limited(deps, caller.userId, 'erase_account')
    if (rateLimited) return rateLimited
  } else if (existing.operation_id !== operationId) {
    return fail('operation_conflict', 409)
  }

  let began: { stage: 'objects_pending' | 'finished'; chunkCount: number; sealedBytes: number }
  try {
    const value = await deps.backend.rpc<unknown>('shelf_begin_account_erasure', {
      p_user_id: caller.userId,
      p_operation_id: operationId,
    })
    if (!validErasureResult(value)) return fail('erasure_incomplete', 503, { retryable: true })
    began = value
  } catch (err) {
    return rpcFailure(err)
  }

  const incomplete = (deletedObjects: number) =>
    fail('erasure_incomplete', 503, { retryable: true, deletedObjects })
  const leaseToken = await deletionLeaseToken(caller.userId, operationId)
  let deletedObjects = 0
  for (;;) {
    let claimed: Array<{ chunk_id: string; object_key: string }>
    try {
      claimed = await deps.backend.rpc<Array<{ chunk_id: string; object_key: string }>>(
        'shelf_claim_object_deletions',
        {
          p_user_id: caller.userId,
          p_lease_token: leaseToken,
          p_limit: DELETE_BATCH,
          p_lease_seconds: 300,
        },
      )
    } catch {
      return incomplete(deletedObjects)
    }
    if (!Array.isArray(claimed)) return incomplete(deletedObjects)
    if (claimed.length === 0) break
    for (const row of claimed) {
      if (
        !isChunkId(row.chunk_id) || typeof row.object_key !== 'string' ||
        !validChunkObjectKey(caller.userId, row.chunk_id, row.object_key)
      ) {
        return incomplete(deletedObjects)
      }
      let res: Response
      try {
        const url = await presignObject(config, 'DELETE', row.object_key, deps.now(), 300)
        res = await deps.fetch(url, { method: 'DELETE' })
      } catch {
        return incomplete(deletedObjects)
      }
      if (!(res.status === 200 || res.status === 202 || res.status === 204 || res.status === 404)) {
        return incomplete(deletedObjects)
      }
      try {
        await deps.backend.rpc('shelf_finish_object_deletion', {
          p_user_id: caller.userId,
          p_chunk_id: row.chunk_id,
          p_object_key: row.object_key,
          p_lease_token: leaseToken,
        })
      } catch {
        // The object operation already happened. Exact retry treats a missing
        // object as success and then completes the durable deletion row.
        return incomplete(deletedObjects)
      }
      deletedObjects += 1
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
          p_user_id: caller.userId,
          p_lease_token: leaseToken,
          p_limit: DELETE_BATCH,
          p_lease_seconds: 300,
        },
      )
    } catch {
      return incomplete(deletedObjects)
    }
    if (!Array.isArray(claimedRewrites)) return incomplete(deletedObjects)
    if (claimedRewrites.length === 0) break
    for (const row of claimedRewrites) {
      if (
        !isUuid(row.operation_id) || !isChunkId(row.chunk_id) ||
        typeof row.object_key !== 'string' ||
        !validChunkObjectKey(caller.userId, row.chunk_id, row.object_key)
      ) {
        return incomplete(deletedObjects)
      }
      let res: Response
      try {
        const url = await presignObject(config, 'DELETE', row.object_key, deps.now(), 300)
        res = await deps.fetch(url, { method: 'DELETE' })
      } catch {
        return incomplete(deletedObjects)
      }
      if (!(res.status === 200 || res.status === 202 || res.status === 204 || res.status === 404)) {
        return incomplete(deletedObjects)
      }
      try {
        await deps.backend.rpc('shelf_finish_rewrite_cleanup', {
          p_user_id: caller.userId,
          p_operation_id: row.operation_id.toLowerCase(),
          p_lease_token: leaseToken,
        })
      } catch {
        return incomplete(deletedObjects)
      }
      deletedObjects += 1
    }
  }

  try {
    const finished = await deps.backend.rpc<unknown>('shelf_finish_account_erasure', {
      p_user_id: caller.userId,
      p_operation_id: operationId,
    })
    if (!validErasureResult(finished)) {
      return incomplete(deletedObjects)
    }
    const payload = {
      erased: true,
      stage: finished.stage,
      chunkCount: finished.chunkCount,
      sealedBytes: finished.sealedBytes,
      deletedObjects,
    }
    if (finished.stage !== 'finished') {
      return json({ ok: true, ...payload }, 202)
    }
    return ok(payload)
  } catch {
    return incomplete(deletedObjects)
  }
}

async function cleanupStatus(
  body: Record<string, unknown>,
  caller: Caller,
  deps: StorageDeps,
): Promise<Response> {
  if (!Array.isArray(body.itemIds) || body.itemIds.length < 1 || body.itemIds.length > 200) {
    return invalid()
  }
  const itemIds: string[] = []
  const seen = new Set<string>()
  for (const value of body.itemIds) {
    if (!isUuid(value)) return invalid()
    const itemId = (value as string).toLowerCase()
    if (seen.has(itemId)) return invalid()
    seen.add(itemId)
    itemIds.push(itemId)
  }
  const rateLimited = await limited(deps, caller.userId, 'cleanup_status')
  if (rateLimited) return rateLimited
  try {
    const rows = await deps.backend.rpc<Array<{ item_id: string; item_remaining: number }>>(
      'shelf_item_object_cleanup_pending_many',
      {
        p_user_id: caller.userId,
        p_item_ids: itemIds,
      },
    )
    if (!Array.isArray(rows)) return fail('storage_write_failed', 503)
    const byItem = new Map<string, number>()
    for (const row of rows) {
      if (
        !row || typeof row !== 'object' || !isUuid(row.item_id) ||
        !Number.isInteger(row.item_remaining) || row.item_remaining < 0 ||
        byItem.has(row.item_id.toLowerCase())
      ) {
        return fail('storage_write_failed', 503)
      }
      byItem.set(row.item_id.toLowerCase(), row.item_remaining)
    }
    const items = []
    for (const itemId of itemIds) {
      const itemRemaining = byItem.get(itemId)
      if (itemRemaining === undefined) return fail('storage_write_failed', 503)
      items.push({ itemId, itemRemaining })
    }
    return ok({ items })
  } catch (err) {
    return rpcFailure(err)
  }
}

async function deleteItemChunks(
  body: Record<string, unknown>,
  caller: Caller,
  deps: StorageDeps,
  config: S3Config,
): Promise<Response> {
  if (!isUuid(body.itemId)) return invalid()
  const rateLimited = await limited(deps, caller.userId, 'delete_item_chunks')
  if (rateLimited) return rateLimited
  try {
    const prepared = await deps.backend.rpc<number>('shelf_prepare_item_chunk_deletion', {
      p_user_id: caller.userId,
      p_item_id: body.itemId,
    })
    const leaseToken = await deletionLeaseToken(
      caller.userId,
      (body.itemId as string).toLowerCase(),
    )
    const claimed = await deps.backend.rpc<Array<{ chunk_id: string; object_key: string }>>(
      'shelf_claim_object_deletions',
      {
        p_user_id: caller.userId,
        p_lease_token: leaseToken,
        p_limit: DELETE_BATCH,
        p_lease_seconds: 300,
      },
    )
    let deleted = 0
    for (const row of claimed) {
      if (
        !isChunkId(row.chunk_id) || typeof row.object_key !== 'string' ||
        !validChunkObjectKey(caller.userId, row.chunk_id, row.object_key)
      ) {
        return fail('storage_read_failed', 503)
      }
      let res: Response
      try {
        const url = await presignObject(config, 'DELETE', row.object_key, deps.now(), 300)
        res = await deps.fetch(url, { method: 'DELETE' })
      } catch {
        return fail('deletion_incomplete', 503, { prepared, deleted, retryable: true })
      }
      if (!(res.status === 200 || res.status === 202 || res.status === 204 || res.status === 404)) {
        return fail('deletion_incomplete', 503, { prepared, deleted, retryable: true })
      }
      try {
        await deps.backend.rpc('shelf_finish_object_deletion', {
          p_user_id: caller.userId,
          p_chunk_id: row.chunk_id,
          p_object_key: row.object_key,
          p_lease_token: leaseToken,
        })
      } catch {
        // The object operation already happened. Calling this an ordinary
        // database failure would hide the uncertain external effect.
        return fail('deletion_incomplete', 503, { prepared, deleted, retryable: true })
      }
      deleted += 1
    }
    const remaining = await deps.backend.pendingDeletions(caller.userId)
    const itemRemaining = await deps.backend.rpc<number>('shelf_item_object_cleanup_pending', {
      p_user_id: caller.userId,
      p_item_id: body.itemId,
    })
    if (!Number.isInteger(itemRemaining) || itemRemaining < 0) {
      return fail('deletion_incomplete', 503, { prepared, deleted, retryable: true })
    }
    return ok({ prepared, deleted, remaining, itemRemaining })
  } catch (err) {
    return rpcFailure(err)
  }
}

export async function handle(req: Request, deps: StorageDeps): Promise<Response> {
  if (req.method !== 'POST') return fail('method_not_allowed', 405)
  const read = await readJsonObjectAtMost(req, REQUEST_BYTES)
  if (read.kind === 'too_large') return fail('too_large', 413)
  if (read.kind === 'bad_json') return fail('bad_json', 400)
  const body = read.value
  if (body.action === 'erase_account' && isUuid(body.operationId)) {
    let receipt: Awaited<ReturnType<LibraryBackend['erasureOperationById']>>
    try {
      receipt = await deps.backend.erasureOperationById((body.operationId as string).toLowerCase())
    } catch (err) {
      return rpcFailure(err)
    }
    if (receipt) {
      const token = bearer(req)
      const authenticatedUser = token ? await deps.backend.userId(token) : null
      if (authenticatedUser && authenticatedUser !== receipt.user_id) {
        return fail('forbidden', 403)
      }
      /* The random operation id is the retry credential after auth deletion.
         It permits only finishing or acknowledging the erasure receipt it
         names; it cannot create an erasure or reach any other storage action. */
      const config = s3Config(deps.env)
      if (!config) return fail('server_misconfigured', 500)
      return await eraseAccount(body, { userId: receipt.user_id }, deps, config)
    }
  }
  const caller = await authenticate(req, deps)
  if (caller instanceof Response) return caller
  // Account erasure is the leave path and needs only the verified member
  // session: requiring a still-active device would strand exactly the person
  // whose device is missing, revoked, incompatible or unable to open the
  // library key. Every storage object action still requires one.
  if (body.action !== 'erase_account') {
    if (!isUuid(body.deviceId)) return invalid()
    if (credentialMismatch(caller, body)) return fail('device_credential_mismatch', 403)
    try {
      if (
        !await deps.backend.deviceActive(caller.userId, (body.deviceId as string).toLowerCase())
      ) {
        return fail('device_not_registered', 403)
      }
    } catch (err) {
      return rpcFailure(err)
    }
  }
  const config = s3Config(deps.env)
  if (!config) return fail('server_misconfigured', 500)
  switch (body.action) {
    case 'open_upload':
      return await openUpload(body, caller, deps)
    case 'add_chunks':
      return await addChunks(body, caller, deps)
    case 'sign_upload':
      return await signUpload(body, caller, deps, config)
    case 'complete_chunk':
      return await completeChunk(body, caller, deps, config)
    case 'commit_upload':
      return await commitUpload(body, caller, deps)
    case 'sign_download':
      return await signDownload(body, caller, deps, config)
    case 'sign_rewrite':
      return await signRewrite(body, caller, deps, config)
    case 'complete_rewrite':
      return await completeRewrite(body, caller, deps, config)
    case 'export_chunks':
      return await exportChunks(body, caller, deps, config)
    case 'erase_account':
      return await eraseAccount(body, caller, deps, config)
    case 'cleanup_status':
      return await cleanupStatus(body, caller, deps)
    case 'delete_item_chunks':
      return await deleteItemChunks(body, caller, deps, config)
    default:
      return invalid()
  }
}
