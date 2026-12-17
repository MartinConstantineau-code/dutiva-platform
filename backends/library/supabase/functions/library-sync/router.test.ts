import { assertEquals, assertStringIncludes } from '@std/assert'
import { RpcError, type SyncBackend } from './backend.ts'
import { handle, type SyncDeps, syncPayloadHash } from './router.ts'

const USER = '00000000-0000-0000-0000-000000000001'
const ITEM = '00000000-0000-0000-0000-000000000201'
const COLLECTION = '00000000-0000-0000-0000-000000000401'
const MANIFEST = '00000000-0000-0000-0000-000000000501'
const OP = '00000000-0000-0000-0000-000000000601'
const CIPHER = 'eHh4eHh4eHh4eHh4eHh4eHh4eHh4eHh4eHh4eHh4eHh4eHh4eHh4eA=='
const HASH = '5c231d1e4d00fd9e909d450289a3f4a6bcd6b5c43f62e8fcc0587a980e006e0a'

class FakeBackend implements SyncBackend {
  calls: Array<{ name: string; args: Record<string, unknown> }> = []
  user: string | null = USER
  rate = true
  writeResult: Record<string, unknown> = { outcome: 'applied', serverRevision: 7 }
  feedRows: Array<Record<string, unknown>> = []
  errors: Record<string, Error> = {}

  userId(_token: string): Promise<string | null> {
    return Promise.resolve(this.user)
  }

  rpc<T>(name: string, args: Record<string, unknown>): Promise<T> {
    this.calls.push({ name, args })
    const error = this.errors[name]
    if (error) return Promise.reject(error)
    if (name === 'shelf_claim_storage_rate') return Promise.resolve(this.rate as T)
    if (name === 'shelf_apply_sync_write') return Promise.resolve(this.writeResult as T)
    if (name === 'shelf_sync_feed') return Promise.resolve(this.feedRows as T)
    return Promise.reject(new Error(`unexpected rpc ${name}`))
  }
}

function deps(backend: FakeBackend): SyncDeps {
  return { backend }
}

function request(body: unknown, token = 'member-token', method = 'POST'): Request {
  return new Request('http://localhost/', {
    method,
    headers: { authorization: `Bearer ${token}`, 'content-type': 'application/json' },
    body: typeof body === 'string' ? body : JSON.stringify(body),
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
