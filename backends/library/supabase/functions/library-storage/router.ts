import { type LibraryBackend } from './backend.ts'
import { RpcError } from '../_shared/rpc.ts'
import { bearer, fail, isChunkId, isUuid, ok } from '../_shared/http.ts'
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
}

async function authenticate(req: Request, deps: StorageDeps): Promise<Caller | Response> {
  const token = bearer(req)
  if (!token) return fail('not_signed_in', 401)
  const userId = await deps.backend.userId(token)
  if (!userId || !isUuid(userId)) return fail('not_signed_in', 401)
  return { userId }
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
  ]
  return known.find((code) => message.includes(code)) ?? null
}

function rpcFailure(err: unknown): Response {
  const code = errorCode(err)
  if (code) {
    const status = code === 'account_required'
      ? 403
      : code === 'manifest_not_found' || code === 'item_not_found'
      ? 404
      : code === 'invalid_manifest' || code === 'invalid_chunk_batch' ||
          code === 'invalid_deletion_claim'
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
      if (existing.sealed_bytes === declared.sealed_bytes) {
        return ok({ alreadyPresent: true, sealedBytes: existing.sealed_bytes })
      }
      return fail('chunk_size_conflict', 409)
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
    const leaseToken = await deletionLeaseToken(caller.userId, body.itemId)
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
    return ok({ prepared, deleted, remaining })
  } catch (err) {
    return rpcFailure(err)
  }
}

export async function handle(req: Request, deps: StorageDeps): Promise<Response> {
  if (req.method !== 'POST') return fail('method_not_allowed', 405)
  const read = await readJsonObjectAtMost(req, REQUEST_BYTES)
  if (read.kind === 'too_large') return fail('too_large', 413)
  if (read.kind === 'bad_json') return fail('bad_json', 400)
  const caller = await authenticate(req, deps)
  if (caller instanceof Response) return caller
  const body = read.value
  if (!isUuid(body.deviceId)) return invalid()
  try {
    if (!await deps.backend.deviceActive(caller.userId, (body.deviceId as string).toLowerCase())) {
      return fail('device_not_registered', 403)
    }
  } catch (err) {
    return rpcFailure(err)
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
    case 'delete_item_chunks':
      return await deleteItemChunks(body, caller, deps, config)
    default:
      return invalid()
  }
}
