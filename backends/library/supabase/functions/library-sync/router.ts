import type { SyncBackend } from './types.ts'
import { RpcError } from '../_shared/rpc.ts'
import { bearer, fail, isUuid, ok } from '../_shared/http.ts'
import { readJsonObjectAtMost } from '../_shared/httpBody.ts'

export interface SyncDeps {
  backend: SyncBackend
}

/* shelf@2's largest accepted item record is 64 MiB. Canonical base64 makes
   that a little under 90 MiB; this outer JSON ceiling covers it without an
   unbounded read. It is a transport memory ceiling, not product policy. */
const REQUEST_BYTES = 96 * 1024 * 1024
const ITEM_CIPHER_BYTES = 64 * 1024 * 1024
const COLLECTION_CIPHER_BYTES = 1024 * 1024
const FEED_LIMIT = 50

interface Caller {
  userId: string
  deviceId?: string
}

async function authenticate(req: Request, deps: SyncDeps): Promise<Caller | Response> {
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
  const known = [
    'account_required',
    'invalid_write',
    'invalid_feed',
    'operation_conflict',
    'manifest_not_found',
    'upload_incomplete',
    'chunk_deleting',
    'invalid_device',
    'device_conflict',
    'device_revoked',
  ]
  return known.find((code) => err.message.includes(code)) ?? null
}

function rpcFailure(err: unknown, write: boolean): Response {
  const code = errorCode(err)
  if (code) {
    const status = code === 'account_required'
      ? 403
      : code === 'manifest_not_found'
      ? 404
      : code === 'invalid_write' || code === 'invalid_feed' || code === 'invalid_device'
      ? 400
      : code === 'device_revoked'
      ? 403
      : 409
    return fail(code, status)
  }
  return fail(write ? 'sync_write_failed' : 'sync_read_failed', 503)
}

async function limited(deps: SyncDeps, userId: string, action: string): Promise<Response | null> {
  try {
    const allowed = await deps.backend.rpc<boolean>('shelf_claim_storage_rate', {
      p_user_id: userId,
      p_action: action,
    })
    return allowed ? null : fail('rate_limited', 429)
  } catch (err) {
    return rpcFailure(err, action === 'sync_write')
  }
}

function base64Value(char: string): number {
  if (char >= 'A' && char <= 'Z') return char.charCodeAt(0) - 65
  if (char >= 'a' && char <= 'z') return char.charCodeAt(0) - 71
  if (char >= '0' && char <= '9') return char.charCodeAt(0) + 4
  if (char === '+') return 62
  if (char === '/') return 63
  return -1
}

export function canonicalBase64(value: unknown): value is string {
  if (
    typeof value !== 'string' || value.length % 4 !== 0 || !/^[A-Za-z0-9+/]*={0,2}$/.test(value)
  ) {
    return false
  }
  // Unused padding bits must be zero. Otherwise two different transport
  // strings can decode to the same ciphertext, despite the canonical contract.
  if (value.endsWith('==')) {
    return (base64Value(value[value.length - 3]) & 0x0f) === 0
  }
  if (value.endsWith('=')) {
    return (base64Value(value[value.length - 2]) & 0x03) === 0
  }
  return true
}

function base64Bytes(value: string): number {
  let bytes = Math.floor(value.length / 4) * 3
  if (value.endsWith('==')) bytes -= 2
  else if (value.endsWith('=')) bytes -= 1
  return bytes
}

function decodeCanonicalBase64(value: string): Uint8Array<ArrayBuffer> {
  const bytes = new Uint8Array(base64Bytes(value))
  let at = 0
  for (let index = 0; index < value.length; index += 4) {
    const a = base64Value(value[index])
    const b = base64Value(value[index + 1])
    const c = value[index + 2] === '=' ? 0 : base64Value(value[index + 2])
    const d = value[index + 3] === '=' ? 0 : base64Value(value[index + 3])
    bytes[at++] = (a << 2) | (b >> 4)
    if (value[index + 2] !== '=') bytes[at++] = ((b & 0x0f) << 4) | (c >> 2)
    if (value[index + 3] !== '=') bytes[at++] = ((c & 0x03) << 6) | d
  }
  return bytes
}

async function sha256Hex(bytes: Uint8Array<ArrayBuffer>): Promise<string> {
  const digest = await crypto.subtle.digest('SHA-256', bytes)
  return [...new Uint8Array(digest)].map((b) => b.toString(16).padStart(2, '0')).join('')
}

function validCiphertext(value: unknown, targetKind: string): value is string {
  if (!canonicalBase64(value)) return false
  const bytes = base64Bytes(value)
  const maximum = targetKind === 'item' ? ITEM_CIPHER_BYTES : COLLECTION_CIPHER_BYTES
  return bytes >= 40 && bytes <= maximum
}

function validRevision(value: unknown): value is number {
  return typeof value === 'number' && Number.isSafeInteger(value) && value >= 1
}

export async function syncPayloadHash(write: {
  targetKind: string
  targetId: string
  writeKind: string
  baseRevision: number | null
  ciphertext: string
  manifestId: string | null
}): Promise<string> {
  // Do not stringify a worst-case ciphertext into a second 90 MiB string.
  // The nested digest has the same exact-retry collision strength as hashing
  // the payload directly, while keeping one bounded ciphertext copy at a time.
  const ciphertextDigest = await sha256Hex(decodeCanonicalBase64(write.ciphertext))
  const canonical = JSON.stringify({
    v: 2,
    targetKind: write.targetKind,
    targetId: write.targetId,
    writeKind: write.writeKind,
    baseRevision: write.baseRevision,
    ciphertextSha256: ciphertextDigest,
    manifestId: write.manifestId,
  })
  return await sha256Hex(new TextEncoder().encode(canonical))
}

function validDeviceLabel(value: unknown): value is string {
  if (!canonicalBase64(value)) return false
  const bytes = base64Bytes(value)
  // An XChaCha20-Poly1305 shelf ciphertext is nonce plus authentication tag
  // even for a one-byte label; 1024 bytes is the database envelope ceiling.
  return bytes >= 40 && bytes <= 1024
}

function validRecoveryKeyCiphertext(value: unknown): value is string {
  if (!canonicalBase64(value)) return false
  const bytes = base64Bytes(value)
  return bytes >= 32 && bytes <= 4096
}

export async function renamePayloadHash(
  targetDeviceId: string,
  ciphertext: string,
): Promise<string> {
  const ciphertextDigest = await sha256Hex(decodeCanonicalBase64(ciphertext))
  const canonical = JSON.stringify({
    v: 1,
    targetDeviceId,
    ciphertextSha256: ciphertextDigest,
  })
  return await sha256Hex(new TextEncoder().encode(canonical))
}

export async function revocationPayloadHash(targetDeviceId: string): Promise<string> {
  const canonical = JSON.stringify({
    v: 1,
    action: 'revoke_device',
    targetDeviceId,
  })
  return await sha256Hex(new TextEncoder().encode(canonical))
}

export async function recoveryPayloadHash(ciphertext: string): Promise<string> {
  return await sha256Hex(decodeCanonicalBase64(ciphertext))
}

async function registerDevice(
  body: Record<string, unknown>,
  caller: Caller,
  deps: SyncDeps,
): Promise<Response> {
  if (!isUuid(body.deviceId) || !validDeviceLabel(body.labelCiphertext)) return invalid()
  if (credentialMismatch(caller, body)) return fail('device_credential_mismatch', 403)
  const rateLimited = await limited(deps, caller.userId, 'register_device')
  if (rateLimited) return rateLimited
  try {
    const result = await deps.backend.rpc<string>('shelf_register_device', {
      p_user_id: caller.userId,
      p_device_id: (body.deviceId as string).toLowerCase(),
      p_label_ciphertext_base64: body.labelCiphertext,
    })
    if (result !== 'registered') return fail('sync_write_failed', 503)
    return ok({ registered: true })
  } catch (err) {
    return rpcFailure(err, true)
  }
}

async function requireActiveDevice(
  body: Record<string, unknown>,
  caller: Caller,
  deps: SyncDeps,
): Promise<Response | null> {
  if (!isUuid(body.deviceId)) return invalid()
  let active = false
  try {
    active = await deps.backend.deviceActive(caller.userId, (body.deviceId as string).toLowerCase())
  } catch (err) {
    return rpcFailure(err, false)
  }
  return active ? null : fail('device_not_registered', 403)
}

async function renameDevice(
  body: Record<string, unknown>,
  caller: Caller,
  deps: SyncDeps,
): Promise<Response> {
  if (
    !isUuid(body.opId) || !isUuid(body.targetDeviceId) ||
    !validDeviceLabel(body.labelCiphertext)
  ) return invalid()
  const rateLimited = await limited(deps, caller.userId, 'rename_device')
  if (rateLimited) return rateLimited
  const targetDeviceId = (body.targetDeviceId as string).toLowerCase()
  const payloadHash = await renamePayloadHash(targetDeviceId, body.labelCiphertext as string)
  try {
    const result = await deps.backend.rpc<string>('shelf_rename_device', {
      p_user_id: caller.userId,
      p_operation_id: (body.opId as string).toLowerCase(),
      p_device_id: targetDeviceId,
      p_label_ciphertext_base64: body.labelCiphertext,
      p_payload_sha256: payloadHash,
    })
    if (result !== 'renamed' && result !== 'replayed') return fail('sync_write_failed', 503)
    return ok({ renamed: true, outcome: result })
  } catch (err) {
    return rpcFailure(err, true)
  }
}

async function revokeDevice(
  body: Record<string, unknown>,
  caller: Caller,
  deps: SyncDeps,
): Promise<Response> {
  if (!isUuid(body.opId) || !isUuid(body.targetDeviceId)) return invalid()
  const rateLimited = await limited(deps, caller.userId, 'revoke_device')
  if (rateLimited) return rateLimited
  const targetDeviceId = (body.targetDeviceId as string).toLowerCase()
  const payloadHash = await revocationPayloadHash(targetDeviceId)
  try {
    const result = await deps.backend.rpc<string>('shelf_revoke_device', {
      p_user_id: caller.userId,
      p_operation_id: (body.opId as string).toLowerCase(),
      p_device_id: targetDeviceId,
      p_payload_sha256: payloadHash,
    })
    if (result !== 'revoked' && result !== 'replayed') return fail('sync_write_failed', 503)
    return ok({ revoked: true, outcome: result })
  } catch (err) {
    return rpcFailure(err, true)
  }
}

async function putRecoveryKey(
  body: Record<string, unknown>,
  caller: Caller,
  deps: SyncDeps,
): Promise<Response> {
  if (!isUuid(body.opId) || !validRecoveryKeyCiphertext(body.ciphertext)) return invalid()
  const rateLimited = await limited(deps, caller.userId, 'put_recovery_key')
  if (rateLimited) return rateLimited
  const payloadHash = await recoveryPayloadHash(body.ciphertext as string)
  try {
    const result = await deps.backend.rpc<Record<string, unknown>>('shelf_put_recovery_key', {
      p_user_id: caller.userId,
      p_operation_id: (body.opId as string).toLowerCase(),
      p_ciphertext_base64: body.ciphertext,
      p_payload_sha256: payloadHash,
    })
    const outcome = result?.outcome
    if (outcome !== 'inserted' && outcome !== 'replaced') return fail('sync_write_failed', 503)
    return ok({ stored: true, outcome })
  } catch (err) {
    return rpcFailure(err, true)
  }
}

async function write(
  body: Record<string, unknown>,
  caller: Caller,
  deps: SyncDeps,
): Promise<Response> {
  const targetKind = body.targetKind
  const writeKind = body.writeKind
  if (!isUuid(body.opId) || !isUuid(body.targetId)) return invalid()
  if (targetKind !== 'item' && targetKind !== 'collection') return invalid()
  if (writeKind !== 'upsert' && writeKind !== 'delete') return invalid()
  const baseRevision = body.baseRevision
  if (baseRevision !== null && !validRevision(baseRevision)) return invalid()
  if (!validCiphertext(body.ciphertext, targetKind)) return invalid()
  const manifestId = body.manifestId
  if (targetKind === 'item' && writeKind === 'upsert' && !isUuid(manifestId)) return invalid()
  if (
    (targetKind === 'collection' || writeKind === 'delete') && manifestId !== undefined &&
    manifestId !== null
  ) {
    return invalid()
  }

  // PostgreSQL canonicalizes uuid input to lowercase. Canonicalize before
  // fingerprinting too; otherwise a case-only retry of the same logical write
  // would be misclassified as a conflicting operation.
  const opId = (body.opId as string).toLowerCase()
  const targetId = (body.targetId as string).toLowerCase()
  const writeShape = {
    targetKind,
    targetId,
    writeKind,
    baseRevision: baseRevision as number | null,
    ciphertext: body.ciphertext,
    manifestId: typeof manifestId === 'string' ? manifestId.toLowerCase() : null,
  }
  const rateLimited = await limited(deps, caller.userId, 'sync_write')
  if (rateLimited) return rateLimited
  const payloadHash = await syncPayloadHash(writeShape)
  try {
    const result = await deps.backend.rpc<Record<string, unknown>>('shelf_apply_sync_write', {
      p_user_id: caller.userId,
      p_operation_id: opId,
      p_target_kind: targetKind,
      p_target_id: targetId,
      p_write_kind: writeKind,
      p_base_revision: baseRevision,
      p_ciphertext_base64: body.ciphertext,
      p_manifest_id: writeShape.manifestId,
      p_payload_sha256: payloadHash,
    })
    const outcome = result?.outcome
    const serverRevision = result?.serverRevision
    if (
      (outcome !== 'applied' && outcome !== 'conflict') ||
      (serverRevision !== null && !validRevision(serverRevision))
    ) {
      return fail('sync_write_failed', 503)
    }
    return ok({ outcome, serverRevision })
  } catch (err) {
    return rpcFailure(err, true)
  }
}

function feedLimit(value: unknown): number | null {
  if (value === undefined) return FEED_LIMIT
  if (
    typeof value !== 'number' || !Number.isSafeInteger(value) || value < 1 || value > FEED_LIMIT
  ) return null
  return value
}

type FeedPage = {
  rows: Array<Record<string, unknown>>
  cursor: number
  complete: boolean
}

async function feedPage(
  body: Record<string, unknown>,
  caller: Caller,
  deps: SyncDeps,
  rateAction: 'sync_feed' | 'export',
): Promise<FeedPage | Response> {
  const cursor = body.cursor === undefined ? 0 : body.cursor
  if (typeof cursor !== 'number' || !Number.isSafeInteger(cursor) || cursor < 0) return invalid()
  const limit = feedLimit(body.limit)
  if (limit === null) return invalid()
  const rateLimited = await limited(deps, caller.userId, rateAction)
  if (rateLimited) return rateLimited
  try {
    const rows = await deps.backend.rpc<Array<Record<string, unknown>>>('shelf_sync_feed', {
      p_user_id: caller.userId,
      p_cursor: cursor,
      p_limit: limit,
    })
    if (!Array.isArray(rows)) return fail('sync_read_failed', 503)
    const mapped = []
    let hasMore = false
    for (const row of rows) {
      const revision = row.server_revision
      if (
        (row.target_kind !== 'item' && row.target_kind !== 'collection') ||
        !isUuid(row.target_id) || typeof row.record_version !== 'number' ||
        typeof row.ciphertext !== 'string' || !canonicalBase64(row.ciphertext) ||
        typeof row.tombstoned !== 'boolean' ||
        typeof revision !== 'number' || !Number.isSafeInteger(revision) ||
        typeof row.server_updated_at !== 'string' || typeof row.has_more !== 'boolean'
      ) {
        return fail('sync_read_failed', 503)
      }
      hasMore = row.has_more as boolean
      mapped.push({
        targetKind: row.target_kind,
        targetId: row.target_id,
        recordVersion: row.record_version,
        ciphertext: row.ciphertext,
        tombstoned: row.tombstoned,
        serverRevision: revision,
        serverUpdatedAt: row.server_updated_at,
      })
    }
    return {
      rows: mapped,
      cursor: mapped.length ? mapped[mapped.length - 1].serverRevision : cursor,
      complete: mapped.length === 0 ? true : !hasMore,
    }
  } catch (err) {
    return rpcFailure(err, false)
  }
}

async function feed(
  body: Record<string, unknown>,
  caller: Caller,
  deps: SyncDeps,
): Promise<Response> {
  const page = await feedPage(body, caller, deps, 'sync_feed')
  if (page instanceof Response) return page
  return ok(page)
}

function validExportMetadata(value: unknown): value is Record<string, unknown> {
  if (!value || typeof value !== 'object' || Array.isArray(value)) return false
  const metadata = value as Record<string, unknown>
  if (
    !Number.isSafeInteger(metadata.allowanceBytes) || (metadata.allowanceBytes as number) < 0 ||
    !Number.isSafeInteger(metadata.storedBytes) || (metadata.storedBytes as number) < 0 ||
    !Number.isSafeInteger(metadata.metadataBytes) || (metadata.metadataBytes as number) < 0 ||
    (metadata.usageUpdatedAt !== null && typeof metadata.usageUpdatedAt !== 'string') ||
    !Array.isArray(metadata.devices)
  ) {
    return false
  }
  for (const device of metadata.devices) {
    if (!device || typeof device !== 'object' || Array.isArray(device)) return false
    const row = device as Record<string, unknown>
    if (
      !isUuid(row.deviceId) || !validDeviceLabel(row.labelCiphertext) ||
      typeof row.registeredAt !== 'string' ||
      (row.revokedAt !== null && typeof row.revokedAt !== 'string')
    ) {
      return false
    }
  }
  if (metadata.recoveryKey === null) return true
  if (
    !metadata.recoveryKey || typeof metadata.recoveryKey !== 'object' ||
    Array.isArray(metadata.recoveryKey)
  ) {
    return false
  }
  const key = metadata.recoveryKey as Record<string, unknown>
  if (
    key.format !== 1 || !canonicalBase64(key.ciphertext) ||
    typeof key.createdAt !== 'string' || typeof key.updatedAt !== 'string'
  ) {
    return false
  }
  const bytes = base64Bytes(key.ciphertext as string)
  return bytes >= 32 && bytes <= 4096
}

async function inspectDevices(
  body: Record<string, unknown>,
  caller: Caller,
  deps: SyncDeps,
): Promise<Response> {
  if (!isUuid(body.deviceId)) return invalid()
  /* Registration preflight is intentionally narrow: a pairing-issued but not
     yet registered device may inspect only encrypted device-label inventory
     to prove library-key compatibility. It receives no sync rows, object
     metadata, usage gauge or recovery envelope. This does not widen access
     meaningfully: the same pairing credential is already authorization to
     register that device, after which ordinary inventory becomes available. */
  const rateLimited = await limited(deps, caller.userId, 'export')
  if (rateLimited) return rateLimited
  try {
    const metadata = await deps.backend.rpc<unknown>('shelf_export_metadata', {
      p_user_id: caller.userId,
    })
    if (!validExportMetadata(metadata)) return fail('sync_read_failed', 503)
    return ok({ devices: metadata.devices })
  } catch (err) {
    return rpcFailure(err, false)
  }
}

async function exportSnapshot(
  body: Record<string, unknown>,
  caller: Caller,
  deps: SyncDeps,
): Promise<Response> {
  const page = await feedPage(body, caller, deps, 'export')
  if (page instanceof Response) return page
  try {
    const metadata = await deps.backend.rpc<unknown>('shelf_export_metadata', {
      p_user_id: caller.userId,
    })
    if (!validExportMetadata(metadata)) return fail('sync_read_failed', 503)
    return ok({ ...metadata, rows: page.rows, cursor: page.cursor, complete: page.complete })
  } catch (err) {
    return rpcFailure(err, false)
  }
}

export async function handle(req: Request, deps: SyncDeps): Promise<Response> {
  if (req.method !== 'POST') return fail('method_not_allowed', 405)
  // Authenticate before reading a potentially large member-controlled body:
  // a bad or missing token must not be able to spend bounded-but-large edge
  // memory on ciphertext it could never write.
  const caller = await authenticate(req, deps)
  if (caller instanceof Response) return caller
  const read = await readJsonObjectAtMost(req, REQUEST_BYTES)
  if (read.kind === 'too_large') return fail('too_large', 413)
  if (read.kind === 'bad_json') return fail('bad_json', 400)
  if (read.value.action === 'register_device') return await registerDevice(read.value, caller, deps)
  if (
    read.value.action !== 'write' && read.value.action !== 'feed' &&
    read.value.action !== 'export' && read.value.action !== 'inspect_devices' &&
    read.value.action !== 'put_recovery_key' &&
    read.value.action !== 'rename_device' && read.value.action !== 'revoke_device'
  ) return invalid()
  if (credentialMismatch(caller, read.value)) return fail('device_credential_mismatch', 403)
  if (read.value.action === 'inspect_devices') return await inspectDevices(read.value, caller, deps)
  const deviceFailure = await requireActiveDevice(read.value, caller, deps)
  if (deviceFailure) return deviceFailure
  if (read.value.action === 'write') return await write(read.value, caller, deps)
  if (read.value.action === 'rename_device') return await renameDevice(read.value, caller, deps)
  if (read.value.action === 'revoke_device') return await revokeDevice(read.value, caller, deps)
  if (read.value.action === 'put_recovery_key') {
    return await putRecoveryKey(read.value, caller, deps)
  }
  if (read.value.action === 'export') return await exportSnapshot(read.value, caller, deps)
  return await feed(read.value, caller, deps)
}
