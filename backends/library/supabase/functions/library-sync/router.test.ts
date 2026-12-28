import { assertEquals, assertStringIncludes } from '@std/assert'
import { RpcError, type SyncBackend } from './backend.ts'
import {
  canonicalBase64,
  handle,
  recoveryPayloadHash,
  renamePayloadHash,
  revocationPayloadHash,
  type SyncDeps,
  syncPayloadHash,
} from './router.ts'

const USER = '00000000-0000-0000-0000-000000000001'
const ITEM = '00000000-0000-0000-0000-000000000201'
const COLLECTION = '00000000-0000-0000-0000-000000000401'
const MANIFEST = '00000000-0000-0000-0000-000000000501'
const OP = '00000000-0000-0000-0000-000000000601'
const DEVICE = '00000000-0000-0000-0000-000000000101'
const TARGET_DEVICE = '00000000-0000-0000-0000-000000000102'
const CIPHER = 'eHh4eHh4eHh4eHh4eHh4eHh4eHh4eHh4eHh4eHh4eHh4eHh4eHh4eA=='
const HASH = '5c231d1e4d00fd9e909d450289a3f4a6bcd6b5c43f62e8fcc0587a980e006e0a'
const REVOKE_HASH = 'cbef9b7c79e76829b636c65f16e98b9a46f7e8b6e30e11cd088316c6b09df2c8'

class FakeBackend implements SyncBackend {
  calls: Array<{ name: string; args: Record<string, unknown> }> = []
  user: string | null = USER
  devices = new Set([`${USER}:${DEVICE}`])
  rate = true
  writeResult: Record<string, unknown> = { outcome: 'applied', serverRevision: 7 }
  registerResult: unknown = 'registered'
  recoveryResult: unknown = { outcome: 'inserted' }
  renameResult: unknown = 'renamed'
  revokeResult: unknown = 'revoked'
  feedRows: Array<Record<string, unknown>> = []
  exportMetadata: unknown = null
  errors: Record<string, Error> = {}

  userId(_token: string): Promise<string | null> {
    return Promise.resolve(this.user)
  }

  deviceActive(userId: string, deviceId: string): Promise<boolean> {
    return Promise.resolve(this.devices.has(`${userId}:${deviceId}`))
  }

  rpc<T>(name: string, args: Record<string, unknown>): Promise<T> {
    this.calls.push({ name, args })
    const error = this.errors[name]
    if (error) return Promise.reject(error)
    if (name === 'shelf_claim_storage_rate') return Promise.resolve(this.rate as T)
    if (name === 'shelf_apply_sync_write') return Promise.resolve(this.writeResult as T)
    if (name === 'shelf_register_device') return Promise.resolve(this.registerResult as T)
    if (name === 'shelf_put_recovery_key') return Promise.resolve(this.recoveryResult as T)
    if (name === 'shelf_rename_device') return Promise.resolve(this.renameResult as T)
    if (name === 'shelf_revoke_device') return Promise.resolve(this.revokeResult as T)
    if (name === 'shelf_sync_feed') return Promise.resolve(this.feedRows as T)
    if (name === 'shelf_export_metadata') return Promise.resolve(this.exportMetadata as T)
    return Promise.reject(new Error(`unexpected rpc ${name}`))
  }
}

function deps(backend: FakeBackend): SyncDeps {
  return { backend }
}

function request(body: unknown, token = 'member-token', method = 'POST'): Request {
  let payload = body
  if (
    payload && typeof payload === 'object' && !Array.isArray(payload) &&
    (payload as Record<string, unknown>).action !== 'register_device' &&
    (payload as Record<string, unknown>).deviceId === undefined
  ) {
    payload = { deviceId: DEVICE, ...(payload as Record<string, unknown>) }
  }
  return new Request('http://localhost/', {
    method,
    headers: { authorization: `Bearer ${token}`, 'content-type': 'application/json' },
    body: typeof payload === 'string' ? payload : JSON.stringify(payload),
  })
}

function writeBody(extra: Record<string, unknown> = {}): Record<string, unknown> {
  return {
    action: 'write',
    opId: OP,
    targetKind: 'item',
    targetId: ITEM,
    writeKind: 'upsert',
    baseRevision: null,
    ciphertext: CIPHER,
    manifestId: MANIFEST,
    ...extra,
  }
}

Deno.test('write authenticates before database work', async () => {
  const backend = new FakeBackend()
  backend.user = null
  const res = await handle(request(writeBody()), deps(backend))
  assertEquals(res.status, 401)
  assertEquals((await res.json()).error, 'not_signed_in')
  assertEquals(backend.calls, [])
})

Deno.test('authentication happens before malformed request-body work', async () => {
  const backend = new FakeBackend()
  backend.user = null
  const req = new Request('http://localhost/', {
    method: 'POST',
    headers: { 'content-type': 'application/json' },
    body: '{',
  })
  const res = await handle(req, deps(backend))
  assertEquals(res.status, 401)
  assertEquals((await res.json()).error, 'not_signed_in')
  assertEquals(backend.calls, [])
})

Deno.test('write validates shape before rate or writer work', async () => {
  const backend = new FakeBackend()
  const res = await handle(request(writeBody({ manifestId: null })), deps(backend))
  assertEquals(res.status, 400)
  assertEquals((await res.json()).error, 'invalid_request')
  assertEquals(backend.calls, [])
})

Deno.test('write and feed require a registered active device identity', async () => {
  const backend = new FakeBackend()
  const missing = await handle(request(writeBody({ deviceId: null })), deps(backend))
  assertEquals(missing.status, 400)
  assertEquals((await missing.json()).error, 'invalid_request')

  const unknown = await handle(
    request({ action: 'feed', deviceId: '00000000-0000-0000-0000-000000000199', cursor: 0 }),
    deps(backend),
  )
  assertEquals(unknown.status, 403)
  assertEquals((await unknown.json()).error, 'device_not_registered')
  assertEquals(backend.calls, [])
})

Deno.test('register_device validates and writes an exact ciphertext label', async () => {
  const backend = new FakeBackend()
  backend.errors['shelf_register_device'] = new Error('missing fake RPC answer')
  const bad = await handle(
    request({
      action: 'register_device',
      deviceId: DEVICE,
      labelCiphertext: 'not-base64',
    }),
    deps(backend),
  )
  assertEquals(bad.status, 400)
  assertEquals((await bad.json()).error, 'invalid_request')
  assertEquals(backend.calls, [])

  backend.errors = {}
  const res = await handle(
    request({
      action: 'register_device',
      deviceId: DEVICE.toUpperCase(),
      labelCiphertext: CIPHER,
    }),
    deps(backend),
  )
  assertEquals(res.status, 200)
  assertEquals(await res.json(), { ok: true, registered: true })
  assertEquals(backend.calls.map((c) => c.name), [
    'shelf_claim_storage_rate',
    'shelf_register_device',
  ])
  assertEquals(backend.calls[1].args, {
    p_user_id: USER,
    p_device_id: DEVICE,
    p_label_ciphertext_base64: CIPHER,
  })
})

Deno.test('rename_device requires an active caller and writes an exact ciphertext operation', async () => {
  const backend = new FakeBackend()
  const bad = await handle(
    request({
      action: 'rename_device',
      opId: OP,
      targetDeviceId: TARGET_DEVICE,
      labelCiphertext: 'not-base64',
    }),
    deps(backend),
  )
  assertEquals(bad.status, 400)
  assertEquals((await bad.json()).error, 'invalid_request')
  assertEquals(backend.calls, [])

  const inactive = await handle(
    request({
      action: 'rename_device',
      deviceId: '00000000-0000-0000-0000-000000000199',
      opId: OP,
      targetDeviceId: TARGET_DEVICE,
      labelCiphertext: CIPHER,
    }),
    deps(backend),
  )
  assertEquals(inactive.status, 403)
  assertEquals((await inactive.json()).error, 'device_not_registered')
  assertEquals(backend.calls, [])

  const res = await handle(
    request({
      action: 'rename_device',
      opId: OP.toUpperCase(),
      targetDeviceId: TARGET_DEVICE.toUpperCase(),
      labelCiphertext: CIPHER,
    }),
    deps(backend),
  )
  assertEquals(res.status, 200)
  assertEquals(await res.json(), { ok: true, renamed: true, outcome: 'renamed' })
  assertEquals(backend.calls.map((c) => c.name), [
    'shelf_claim_storage_rate',
    'shelf_rename_device',
  ])
  assertEquals(backend.calls[0].args, { p_user_id: USER, p_action: 'rename_device' })
  assertEquals(backend.calls[1].args, {
    p_user_id: USER,
    p_operation_id: OP,
    p_device_id: TARGET_DEVICE,
    p_label_ciphertext_base64: CIPHER,
    p_payload_sha256: 'a859b1574864a99e571afc5701108ac4ef93a810e0b01f9aabed23fa7af0aaf5',
  })

  backend.errors.shelf_rename_device = new RpcError('operation_conflict')
  const conflict = await handle(
    request({
      action: 'rename_device',
      opId: OP,
      targetDeviceId: TARGET_DEVICE,
      labelCiphertext: CIPHER,
    }),
    deps(backend),
  )
  assertEquals(conflict.status, 409)
  assertEquals((await conflict.json()).error, 'operation_conflict')
})

Deno.test('revoke_device revokes the target through exact retry evidence', async () => {
  const backend = new FakeBackend()
  const res = await handle(
    request({ action: 'revoke_device', opId: OP, targetDeviceId: TARGET_DEVICE.toUpperCase() }),
    deps(backend),
  )

  assertEquals(res.status, 200)
  assertEquals(await res.json(), { ok: true, revoked: true, outcome: 'revoked' })
  const rate = backend.calls.find((call) => call.name === 'shelf_claim_storage_rate')
  assertEquals(rate?.args.p_action, 'revoke_device')
  const rpc = backend.calls.find((call) => call.name === 'shelf_revoke_device')
  assertEquals(rpc?.args.p_user_id, USER)
  assertEquals(rpc?.args.p_operation_id, OP)
  assertEquals(rpc?.args.p_device_id, TARGET_DEVICE)
  assertEquals(rpc?.args.p_payload_sha256, REVOKE_HASH)
})

Deno.test('revoke_device requires an active caller and accepts exact replay', async () => {
  const backend = new FakeBackend()
  backend.devices.clear()
  const inactive = await handle(
    request({ action: 'revoke_device', opId: OP, targetDeviceId: TARGET_DEVICE }),
    deps(backend),
  )
  assertEquals(inactive.status, 403)
  assertEquals((await inactive.json()).error, 'device_not_registered')
  assertEquals(backend.calls.some((call) => call.name === 'shelf_revoke_device'), false)

  backend.devices.add(`${USER}:${DEVICE}`)
  backend.revokeResult = 'replayed'
  const replayed = await handle(
    request({ action: 'revoke_device', opId: OP, targetDeviceId: TARGET_DEVICE }),
    deps(backend),
  )
  assertEquals(replayed.status, 200)
  assertEquals((await replayed.json()).outcome, 'replayed')
})

Deno.test('put_recovery_key writes only a canonical ciphertext envelope with exact retry evidence', async () => {
  const backend = new FakeBackend()
  const bad = await handle(
    request({ action: 'put_recovery_key', opId: OP, ciphertext: 'not-base64' }),
    deps(backend),
  )
  assertEquals(bad.status, 400)
  assertEquals((await bad.json()).error, 'invalid_request')
  assertEquals(backend.calls, [])

  const res = await handle(
    request({ action: 'put_recovery_key', opId: OP.toUpperCase(), ciphertext: CIPHER }),
    deps(backend),
  )
  assertEquals(res.status, 200)
  assertEquals(await res.json(), { ok: true, stored: true, outcome: 'inserted' })
  assertEquals(backend.calls[0], {
    name: 'shelf_claim_storage_rate',
    args: { p_user_id: USER, p_action: 'put_recovery_key' },
  })
  assertEquals(backend.calls[1], {
    name: 'shelf_put_recovery_key',
    args: {
      p_user_id: USER,
      p_operation_id: OP,
      p_ciphertext_base64: CIPHER,
      p_payload_sha256: 'bd913ff68243d41b9611b2690dfbf2b0f6e42ea14536a98232af60e9f64ffdaa',
    },
  })

  backend.errors.shelf_put_recovery_key = new RpcError('operation_conflict')
  const conflict = await handle(
    request({ action: 'put_recovery_key', opId: OP, ciphertext: CIPHER }),
    deps(backend),
  )
  assertEquals(conflict.status, 409)
  assertEquals((await conflict.json()).error, 'operation_conflict')
})

Deno.test('write sends exact conditional write shape and payload fingerprint', async () => {
  const backend = new FakeBackend()
  const res = await handle(request(writeBody()), deps(backend))
  assertEquals(res.status, 200)
  assertEquals(await res.json(), { ok: true, outcome: 'applied', serverRevision: 7 })
  assertEquals(backend.calls.map((c) => c.name), [
    'shelf_claim_storage_rate',
    'shelf_apply_sync_write',
  ])
  assertEquals(backend.calls[1].args, {
    p_user_id: USER,
    p_operation_id: OP,
    p_target_kind: 'item',
    p_target_id: ITEM,
    p_write_kind: 'upsert',
    p_base_revision: null,
    p_ciphertext_base64: CIPHER,
    p_manifest_id: MANIFEST,
    p_payload_sha256: HASH,
  })
})

Deno.test('payload fingerprint vectors cover every base64 padding shape', async () => {
  const base = {
    targetKind: 'collection',
    targetId: COLLECTION,
    writeKind: 'upsert',
    baseRevision: 2,
    manifestId: null,
  }
  for (
    const [ciphertext, hash] of [
      [
        'YWFhYWFhYWFhYWFhYWFhYWFhYWFhYWFhYWFhYWFhYWFhYWFhYWFhYQ==',
        '2f084d994173f8f2f0cd3c3e2c325b65c116101794f0f671ac9a80fda0bb2e5a',
      ],
      [
        'YWFhYWFhYWFhYWFhYWFhYWFhYWFhYWFhYWFhYWFhYWFhYWFhYWFhYWE=',
        'c4eb9b65f591c8358d33266fc22a699cbafac7ad5066ffbb69b49896187d04f7',
      ],
      [
        'YWFhYWFhYWFhYWFhYWFhYWFhYWFhYWFhYWFhYWFhYWFhYWFhYWFhYWFh',
        'b39e8d70ab132d11cf28204a4d247b5e51e3bb1781dc71a024fc8a856c335839',
      ],
    ]
  ) {
    assertEquals(await syncPayloadHash({ ...base, ciphertext }), hash)
  }
})

type FingerprintVector =
  | {
    kind: 'syncWrite'
    targetKind: string
    targetId: string
    writeKind: string
    baseRevision: number | null
    ciphertextBase64: string
    manifestId: string | null
    sha256: string
  }
  | {
    kind: 'deviceRename'
    targetDeviceId: string
    ciphertextBase64: string
    sha256: string
  }
  | { kind: 'deviceRevocation'; targetDeviceId: string; sha256: string }
  | { kind: 'recoveryEnvelope'; ciphertextBase64: string; sha256: string }

type VectorFile = {
  version: number
  canonicalBase64: Array<{ name: string; input: string; valid: boolean }>
  fingerprints: FingerprintVector[]
}

Deno.test('reference implementation matches checked-in protocol golden vectors', async () => {
  const vectorPath = new URL(
    '../../../../../docs/specs/library-sync-vectors.json',
    import.meta.url,
  )
  const vectors = JSON.parse(await Deno.readTextFile(vectorPath)) as VectorFile
  assertEquals(vectors.version, 1)
  for (const row of vectors.canonicalBase64) {
    assertEquals(canonicalBase64(row.input), row.valid, row.name)
  }
  for (const row of vectors.fingerprints) {
    if (row.kind === 'syncWrite') {
      assertEquals(
        await syncPayloadHash({
          targetKind: row.targetKind,
          targetId: row.targetId,
          writeKind: row.writeKind,
          baseRevision: row.baseRevision,
          ciphertext: row.ciphertextBase64,
          manifestId: row.manifestId,
        }),
        row.sha256,
      )
    } else if (row.kind === 'deviceRename') {
      assertEquals(await renamePayloadHash(row.targetDeviceId, row.ciphertextBase64), row.sha256)
    } else if (row.kind === 'deviceRevocation') {
      assertEquals(await revocationPayloadHash(row.targetDeviceId), row.sha256)
    } else {
      assertEquals(await recoveryPayloadHash(row.ciphertextBase64), row.sha256)
    }
  }
})

Deno.test('uuid write fields canonicalize before fingerprint and RPC admission', async () => {
  const backend = new FakeBackend()
  const res = await handle(
    request(writeBody({
      opId: OP.toUpperCase(),
      targetId: ITEM.toUpperCase(),
      manifestId: MANIFEST.toUpperCase(),
    })),
    deps(backend),
  )
  assertEquals(res.status, 200)
  assertEquals(backend.calls[1].args.p_operation_id, OP)
  assertEquals(backend.calls[1].args.p_target_id, ITEM)
  assertEquals(backend.calls[1].args.p_manifest_id, MANIFEST)
  assertEquals(backend.calls[1].args.p_payload_sha256, HASH)
})

Deno.test('write passes a durable conflict outcome through successfully', async () => {
  const backend = new FakeBackend()
  backend.writeResult = { outcome: 'conflict', serverRevision: null }
  const res = await handle(request(writeBody({ baseRevision: 3 })), deps(backend))
  assertEquals(res.status, 200)
  assertEquals(await res.json(), { ok: true, outcome: 'conflict', serverRevision: null })
})

Deno.test('same operation payload mismatch remains a stable operation conflict', async () => {
  const backend = new FakeBackend()
  backend.errors.shelf_apply_sync_write = new RpcError('operation_conflict')
  const res = await handle(request(writeBody()), deps(backend))
  assertEquals(res.status, 409)
  assertEquals((await res.json()).error, 'operation_conflict')
})

Deno.test('writer failure does not masquerade as a conflict', async () => {
  const backend = new FakeBackend()
  backend.errors.shelf_apply_sync_write = new RpcError('connection reset')
  const res = await handle(request(writeBody()), deps(backend))
  assertEquals(res.status, 503)
  assertEquals((await res.json()).error, 'sync_write_failed')
})

Deno.test('feed maps rows and advances the cursor to the last revision', async () => {
  const backend = new FakeBackend()
  backend.feedRows = [{
    target_kind: 'collection',
    target_id: COLLECTION,
    record_version: 1,
    ciphertext: CIPHER,
    tombstoned: true,
    server_revision: 12,
    server_updated_at: '2026-01-02T03:04:05+00:00',
    has_more: false,
  }]
  const res = await handle(request({ action: 'feed', cursor: 4, limit: 10 }), deps(backend))
  assertEquals(res.status, 200)
  assertEquals(await res.json(), {
    ok: true,
    rows: [{
      targetKind: 'collection',
      targetId: COLLECTION,
      recordVersion: 1,
      ciphertext: CIPHER,
      tombstoned: true,
      serverRevision: 12,
      serverUpdatedAt: '2026-01-02T03:04:05+00:00',
    }],
    cursor: 12,
    complete: true,
  })
  assertEquals(backend.calls[1].args, {
    p_user_id: USER,
    p_cursor: 4,
    p_limit: 10,
  })
})

Deno.test('feed malformed database row fails closed', async () => {
  for (
    const row of [
      { target_kind: 'item' },
      {
        target_kind: 'item',
        target_id: ITEM,
        record_version: 2,
        ciphertext: CIPHER,
        tombstoned: false,
        server_revision: 12,
        server_updated_at: '2026-01-02T03:04:05+00:00',
      },
    ]
  ) {
    const backend = new FakeBackend()
    backend.feedRows = [row]
    const res = await handle(request({ action: 'feed' }), deps(backend))
    assertEquals(res.status, 503)
    assertEquals((await res.json()).error, 'sync_read_failed')
  }
})

Deno.test('feed truthfully continues when the database reports another row', async () => {
  const backend = new FakeBackend()
  backend.feedRows = [{
    target_kind: 'item',
    target_id: ITEM,
    record_version: 2,
    ciphertext: CIPHER,
    tombstoned: false,
    server_revision: 12,
    server_updated_at: '2026-01-02T03:04:05+00:00',
    has_more: true,
  }]
  const res = await handle(request({ action: 'feed' }), deps(backend))
  assertEquals(res.status, 200)
  assertEquals((await res.json()).complete, false)
})

Deno.test('fixed action ceilings produce rate_limited before write work', async () => {
  const backend = new FakeBackend()
  backend.rate = false
  const res = await handle(request(writeBody()), deps(backend))
  assertEquals(res.status, 429)
  assertEquals((await res.json()).error, 'rate_limited')
  assertEquals(backend.calls.map((c) => c.name), ['shelf_claim_storage_rate'])
})

Deno.test('malformed ciphertext transport never reaches the database', async () => {
  for (
    const ciphertext of [
      'not canonical base64!',
      `${CIPHER.slice(0, -3)}B==`,
    ]
  ) {
    const backend = new FakeBackend()
    const res = await handle(request(writeBody({ ciphertext })), deps(backend))
    assertEquals(res.status, 400)
    assertEquals((await res.json()).error, 'invalid_request')
    assertEquals(backend.calls, [])
  }
})

Deno.test('delete rejects a manifest and collection rejects borrowed item chunks', async () => {
  for (
    const body of [
      writeBody({ writeKind: 'delete', manifestId: MANIFEST }),
      writeBody({ targetKind: 'collection', targetId: COLLECTION, manifestId: MANIFEST }),
    ]
  ) {
    const backend = new FakeBackend()
    const res = await handle(request(body), deps(backend))
    assertEquals(res.status, 400)
    assertEquals((await res.json()).error, 'invalid_request')
    assertEquals(backend.calls, [])
  }
})

Deno.test('bad JSON and oversized declared envelopes have stable transport refusals', async () => {
  const backend = new FakeBackend()
  const bad = await handle(request('{'), deps(backend))
  assertEquals((await bad.json()).error, 'bad_json')
  const large = new Request('http://localhost/', {
    method: 'POST',
    headers: {
      authorization: 'Bearer member-token',
      'content-type': 'application/json',
      'content-length': String(96 * 1024 * 1024 + 1),
    },
    body: '{}',
  })
  const over = await handle(large, deps(backend))
  assertEquals(over.status, 413)
  assertEquals((await over.json()).error, 'too_large')
})

Deno.test('unknown action and non-POST methods are explicit refusals', async () => {
  const backend = new FakeBackend()
  const unknown = await handle(request({ action: 'unknown' }), deps(backend))
  assertEquals((await unknown.json()).error, 'invalid_request')
  const method = await handle(request(writeBody(), 'member-token', 'PUT'), deps(backend))
  assertEquals(method.status, 405)
  const text = await method.text()
  assertStringIncludes(text, 'method_not_allowed')
})

function feedRow(revision = 7, hasMore = false): Record<string, unknown> {
  return {
    target_kind: 'item',
    target_id: ITEM,
    record_version: 2,
    ciphertext: CIPHER,
    tombstoned: false,
    server_revision: revision,
    server_updated_at: '2026-12-17T00:00:00+00:00',
    has_more: hasMore,
  }
}

function exportMetadata(): Record<string, unknown> {
  return {
    allowanceBytes: 5000000000,
    storedBytes: 300,
    metadataBytes: 85,
    usageUpdatedAt: '2026-12-17T00:00:00+00:00',
    devices: [{
      deviceId: DEVICE,
      labelCiphertext: CIPHER,
      registeredAt: '2026-12-17T00:00:00+00:00',
      revokedAt: null,
    }],
    recoveryKey: {
      format: 1,
      ciphertext: CIPHER,
      createdAt: '2026-12-17T00:00:00+00:00',
      updatedAt: '2026-12-17T00:00:00+00:00',
    },
  }
}

Deno.test('export returns ciphertext feed rows plus ciphertext-only account metadata', async () => {
  const backend = new FakeBackend()
  backend.feedRows = [feedRow(7)]
  backend.exportMetadata = exportMetadata()
  const res = await handle(request({ action: 'export', cursor: 0, limit: 10 }), deps(backend))
  assertEquals(res.status, 200)
  const body = await res.json()
  assertEquals(body.allowanceBytes, 5000000000)
  assertEquals(body.storedBytes, 300)
  assertEquals(body.metadataBytes, 85)
  assertEquals(body.devices[0].deviceId, DEVICE)
  assertEquals(body.recoveryKey.format, 1)
  assertEquals(body.rows.length, 1)
  assertEquals(body.rows[0].ciphertext, CIPHER)
  assertEquals(body.cursor, 7)
  assertEquals(body.complete, true)
  const rate = backend.calls.find((call) => call.name === 'shelf_claim_storage_rate')
  assertEquals(rate?.args.p_action, 'export')
})

Deno.test('inspect_devices is narrow registration preflight before activation', async () => {
  const backend = new FakeBackend()
  backend.exportMetadata = exportMetadata()
  const pending = '00000000-0000-0000-0000-000000000199'
  const res = await handle(
    request({ action: 'inspect_devices', deviceId: pending }),
    deps(backend),
  )
  assertEquals(res.status, 200)
  assertEquals(await res.json(), { ok: true, devices: exportMetadata().devices })
  const rate = backend.calls.find((call) => call.name === 'shelf_claim_storage_rate')
  assertEquals(rate?.args.p_action, 'export')
  assertEquals(backend.calls.some((call) => call.name === 'shelf_sync_feed'), false)
})

Deno.test('inspect_devices validates shape and malformed metadata', async () => {
  const backend = new FakeBackend()
  backend.exportMetadata = exportMetadata()
  const badShape = await handle(
    request({ action: 'inspect_devices', deviceId: 'not-a-device' }),
    deps(backend),
  )
  assertEquals(badShape.status, 400)
  assertEquals((await badShape.json()).error, 'invalid_request')
  assertEquals(backend.calls, [])

  backend.exportMetadata = { ...exportMetadata(), recoveryKey: { format: 2 } }
  const badMetadata = await handle(
    request({ action: 'inspect_devices', deviceId: DEVICE }),
    deps(backend),
  )
  assertEquals(badMetadata.status, 503)
  assertEquals((await badMetadata.json()).error, 'sync_read_failed')
})

Deno.test('export fails closed for malformed metadata or feed rows', async () => {
  const backend = new FakeBackend()
  backend.feedRows = [feedRow(7)]
  backend.exportMetadata = { allowanceBytes: '5000000000' }
  const badMetadata = await handle(request({ action: 'export', cursor: 0 }), deps(backend))
  assertEquals(badMetadata.status, 503)
  assertEquals((await badMetadata.json()).error, 'sync_read_failed')

  backend.exportMetadata = { ...exportMetadata(), metadataBytes: -1 }
  const badMeasurement = await handle(request({ action: 'export', cursor: 0 }), deps(backend))
  assertEquals(badMeasurement.status, 503)
  assertEquals((await badMeasurement.json()).error, 'sync_read_failed')

  backend.exportMetadata = exportMetadata()
  backend.feedRows = [{ ...feedRow(7), ciphertext: 'not canonical!' }]
  const badFeed = await handle(request({ action: 'export', cursor: 0 }), deps(backend))
  assertEquals(badFeed.status, 503)
  assertEquals((await badFeed.json()).error, 'sync_read_failed')
})
