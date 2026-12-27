import { assertEquals, assertStringIncludes } from '@std/assert'
import type {
  ChunkRow,
  ErasureOperationRow,
  LibraryBackend,
  ManifestChunkRow,
  ManifestRow,
} from './backend.ts'
import { RpcError } from '../_shared/rpc.ts'
import { handle, type StorageDeps } from './router.ts'

const USER = '00000000-0000-0000-0000-000000000001'
const ITEM = '00000000-0000-0000-0000-000000000201'
const MANIFEST = '00000000-0000-0000-0000-000000000501'
const OP = '00000000-0000-0000-0000-000000000301'
const DEVICE = '00000000-0000-0000-0000-000000000101'
const CHUNK_A = 'a'.repeat(64)
const CHUNK_B = 'b'.repeat(64)

class FakeBackend implements LibraryBackend {
  rpcs: Array<{ name: string; args: Record<string, unknown> }> = []
  rpcAnswers: Record<string, unknown> = {}
  rpcQueues: Record<string, unknown[]> = {}
  erasureRow: ErasureOperationRow | null = null
  rpcErrors: Record<string, RpcError> = {}
  manifests = new Map<string, ManifestRow>()
  manifestChunks = new Map<string, ManifestChunkRow>()
  chunks = new Map<string, ChunkRow>()
  chunkReadResults: Array<ChunkRow | null> = []
  deleting = new Set<string>()
  devices = new Set([`${USER}:${DEVICE}`])
  users = new Map([['member-token', USER]])
  pending = 0

  userId(token: string): Promise<string | null> {
    return Promise.resolve(this.users.get(token) ?? null)
  }

  deviceActive(userId: string, deviceId: string): Promise<boolean> {
    return Promise.resolve(this.devices.has(`${userId}:${deviceId}`))
  }

  erasureOperation(): Promise<ErasureOperationRow | null> {
    return Promise.resolve(this.erasureRow)
  }

  erasureOperationById(operationId: string): Promise<ErasureOperationRow | null> {
    return Promise.resolve(this.erasureRow?.operation_id === operationId ? this.erasureRow : null)
  }

  rpc<T>(name: string, args: Record<string, unknown>): Promise<T> {
    this.rpcs.push({ name, args })
    if (
      name === 'shelf_claim_rewrite_cleanups' && !(name in this.rpcAnswers) && !this.rpcQueues[name]
    ) {
      return Promise.resolve([] as T)
    }
    if (name === 'shelf_finish_rewrite_cleanup' && !(name in this.rpcAnswers)) {
      return Promise.resolve(null as T)
    }
    if (this.rpcErrors[name]) return Promise.reject(this.rpcErrors[name])
    const queue = this.rpcQueues[name]
    if (queue?.length) return Promise.resolve(queue.shift() as T)
    if (!(name in this.rpcAnswers)) {
      return Promise.reject(new Error(`missing fake RPC answer: ${name}`))
    }
    return Promise.resolve(this.rpcAnswers[name] as T)
  }

  manifest(userId: string, manifestId: string): Promise<ManifestRow | null> {
    return Promise.resolve(this.manifests.get(`${userId}:${manifestId}`) ?? null)
  }

  manifestChunk(
    userId: string,
    manifestId: string,
    chunkId: string,
  ): Promise<ManifestChunkRow | null> {
    return Promise.resolve(this.manifestChunks.get(`${userId}:${manifestId}:${chunkId}`) ?? null)
  }

  chunk(userId: string, chunkId: string): Promise<ChunkRow | null> {
    if (this.chunkReadResults.length) return Promise.resolve(this.chunkReadResults.shift() ?? null)
    return Promise.resolve(this.chunks.get(`${userId}:${chunkId}`) ?? null)
  }

  deletionPending(userId: string, chunkId: string): Promise<boolean> {
    return Promise.resolve(this.deleting.has(`${userId}:${chunkId}`))
  }

  pendingDeletions(): Promise<number> {
    return Promise.resolve(this.pending)
  }
}

function manifest(): ManifestRow {
  return {
    manifest_id: MANIFEST,
    item_id: ITEM,
    expected_chunks: 2,
    total_sealed_bytes: 300,
    state: 'open',
    expires_at: '2027-01-01T00:00:00Z',
  }
}

function harness(
  fetchImpl?: StorageDeps['fetch'],
): { deps: StorageDeps; backend: FakeBackend; calls: Array<{ url: string; method: string }> } {
  const backend = new FakeBackend()
  backend.rpcAnswers['shelf_claim_storage_rate'] = true
  backend.rpcAnswers['shelf_mark_chunk_sign'] = 100
  const calls: Array<{ url: string; method: string }> = []
  const deps: StorageDeps = {
    backend,
    env: (name) =>
      ({
        LIBRARY_S3_ENDPOINT: 'http://127.0.0.1:9000',
        LIBRARY_S3_BUCKET: 'library-test',
        LIBRARY_S3_REGION: 'ca-east-006',
        LIBRARY_S3_ACCESS_KEY_ID: 'localkey',
        LIBRARY_S3_SECRET_ACCESS_KEY: 'localsecret',
      })[name],
    fetch: fetchImpl ?? ((input, init) => {
      calls.push({ url: String(input), method: init?.method ?? 'GET' })
      return Promise.resolve(
        new Response(null, { status: 200, headers: { 'content-length': '100' } }),
      )
    }),
    now: () => new Date('2026-01-02T03:04:05Z'),
  }
  return { deps, backend, calls }
}

function request(body: unknown, token = 'member-token'): Request {
  const payload = body && typeof body === 'object' && !Array.isArray(body) &&
      (body as Record<string, unknown>).deviceId === undefined
    ? { deviceId: DEVICE, ...(body as Record<string, unknown>) }
    : body
  return new Request('https://fn.example/library-storage', {
    method: 'POST',
    headers: { authorization: `Bearer ${token}`, 'content-type': 'application/json' },
    body: JSON.stringify(payload),
  })
}

function requestWithoutDevice(body: unknown, token = 'member-token'): Request {
  return new Request('https://fn.example/library-storage', {
    method: 'POST',
    headers: { authorization: `Bearer ${token}`, 'content-type': 'application/json' },
    body: JSON.stringify(body),
  })
}

async function errorOf(res: Response): Promise<string> {
  return (await res.json()).error
}

Deno.test('requires a verified member JWT', async () => {
  const { deps } = harness()
  const res = await handle(request({ action: 'open_upload' }, 'bad-token'), deps)
  assertEquals(res.status, 401)
  assertEquals(await errorOf(res), 'not_signed_in')
})

Deno.test('storage actions require a registered active device identity', async () => {
  const { deps } = harness()
  const missing = await handle(request({ action: 'open_upload', deviceId: null }), deps)
  assertEquals(missing.status, 400)
  assertEquals(await errorOf(missing), 'invalid_request')

  const unknown = await handle(
    request({ action: 'open_upload', deviceId: '00000000-0000-0000-0000-000000000199' }),
    deps,
  )
  assertEquals(unknown.status, 403)
  assertEquals(await errorOf(unknown), 'device_not_registered')
})

Deno.test('opens an upload through the exact database RPC', async () => {
  const { deps, backend } = harness()
  backend.rpcAnswers['shelf_open_upload'] = MANIFEST
  backend.manifests.set(`${USER}:${MANIFEST}`, manifest())
  const res = await handle(
    request({
      action: 'open_upload',
      opId: OP,
      itemId: ITEM,
      expectedChunks: 2,
      totalSealedBytes: 300,
    }),
    deps,
  )
  assertEquals(res.status, 200)
  const body = await res.json()
  assertEquals(body.ok, true)
  assertEquals(body.manifestId, MANIFEST)
  const rpc = backend.rpcs.find((r) => r.name === 'shelf_open_upload')
  assertEquals(rpc?.args.p_operation_id, OP)
  assertEquals(rpc?.args.p_expected_chunks, 2)
})

Deno.test('adds a bounded batch with chunk identities intact', async () => {
  const { deps, backend } = harness()
  backend.rpcAnswers['shelf_add_manifest_chunks'] = 2
  const chunks = [
    { chunkId: CHUNK_A, sealedBytes: 100 },
    { chunkId: CHUNK_B, sealedBytes: 200 },
  ]
  const res = await handle(request({ action: 'add_chunks', manifestId: MANIFEST, chunks }), deps)
  assertEquals(res.status, 200)
  assertEquals((await res.json()).inserted, 2)
  assertEquals(
    backend.rpcs.find((r) => r.name === 'shelf_add_manifest_chunks')?.args.p_chunks,
    chunks,
  )
})

Deno.test('signs a missing chunk upload without exposing the object secret', async () => {
  const { deps, backend } = harness()
  backend.manifests.set(`${USER}:${MANIFEST}`, manifest())
  backend.manifestChunks.set(`${USER}:${MANIFEST}:${CHUNK_A}`, {
    chunk_id: CHUNK_A,
    sealed_bytes: 100,
  })
  const res = await handle(
    request({ action: 'sign_upload', manifestId: MANIFEST, chunkId: CHUNK_A }),
    deps,
  )
  assertEquals(res.status, 200)
  const body = await res.json()
  assertEquals(body.alreadyPresent, false)
  assertStringIncludes(body.url, 'X-Amz-Signature=')
  assertEquals(body.url.includes('localsecret'), false)
  const mark = backend.rpcs.find((row) => row.name === 'shelf_mark_chunk_sign')
  assertEquals(mark?.args, {
    p_user_id: USER,
    p_manifest_id: MANIFEST,
    p_chunk_id: CHUNK_A,
  })
})

Deno.test('sign_upload does not issue a capability when completion wins the ledger race', async () => {
  const { deps, backend } = harness()
  backend.manifests.set(`${USER}:${MANIFEST}`, manifest())
  backend.manifestChunks.set(`${USER}:${MANIFEST}:${CHUNK_A}`, {
    chunk_id: CHUNK_A,
    sealed_bytes: 100,
  })
  backend.chunkReadResults = [
    null,
    {
      chunk_id: CHUNK_A,
      object_key: `owner/${USER}/chunks/${CHUNK_A}`,
      sealed_bytes: 100,
    },
  ]
  const res = await handle(
    request({ action: 'sign_upload', manifestId: MANIFEST, chunkId: CHUNK_A }),
    deps,
  )
  assertEquals(res.status, 200)
  assertEquals(await res.json(), { ok: true, alreadyPresent: true, sealedBytes: 100 })
  assertEquals(backend.rpcs.some((row) => row.name === 'shelf_mark_chunk_sign'), true)
})

Deno.test('sign_upload refuses a chunk already entering deletion before issuing a URL', async () => {
  const { deps, backend, calls } = harness()
  backend.manifests.set(`${USER}:${MANIFEST}`, manifest())
  backend.manifestChunks.set(`${USER}:${MANIFEST}:${CHUNK_A}`, {
    chunk_id: CHUNK_A,
    sealed_bytes: 100,
  })
  backend.rpcErrors['shelf_mark_chunk_sign'] = new RpcError('chunk_deleting')
  const res = await handle(
    request({ action: 'sign_upload', manifestId: MANIFEST, chunkId: CHUNK_A }),
    deps,
  )
  assertEquals(res.status, 409)
  assertEquals(await errorOf(res), 'chunk_deleting')
  assertEquals(calls.length, 0)
})

Deno.test('add_chunks surfaces reservation quota refusal before object signing', async () => {
  const { deps, backend } = harness()
  backend.rpcErrors['shelf_add_manifest_chunks'] = new RpcError('quota_exceeded')
  const res = await handle(
    request({
      action: 'add_chunks',
      manifestId: MANIFEST,
      chunks: [{ chunkId: CHUNK_A, sealedBytes: 100 }],
    }),
    deps,
  )
  assertEquals(res.status, 409)
  assertEquals(await errorOf(res), 'quota_exceeded')
})

Deno.test('sign_upload surfaces reservation quota refusal without issuing a URL', async () => {
  const { deps, backend, calls } = harness()
  backend.manifests.set(`${USER}:${MANIFEST}`, manifest())
  backend.manifestChunks.set(`${USER}:${MANIFEST}:${CHUNK_A}`, {
    chunk_id: CHUNK_A,
    sealed_bytes: 100,
  })
  backend.rpcErrors['shelf_mark_chunk_sign'] = new RpcError('quota_exceeded')
  const res = await handle(
    request({ action: 'sign_upload', manifestId: MANIFEST, chunkId: CHUNK_A }),
    deps,
  )
  assertEquals(res.status, 409)
  assertEquals(await errorOf(res), 'quota_exceeded')
  assertEquals(calls.length, 0)
})

Deno.test('upload signing distinguishes closed and expired manifests truthfully', async () => {
  for (
    const [state, expected] of [['committed', 'manifest_not_open'], [
      'aborted',
      'manifest_not_open',
    ]] as const
  ) {
    const { deps, backend } = harness()
    const closed = { ...manifest(), state }
    backend.manifests.set(`${USER}:${MANIFEST}`, closed)
    backend.manifestChunks.set(`${USER}:${MANIFEST}:${CHUNK_A}`, {
      chunk_id: CHUNK_A,
      sealed_bytes: 100,
    })
    const res = await handle(
      request({ action: 'sign_upload', manifestId: MANIFEST, chunkId: CHUNK_A }),
      deps,
    )
    assertEquals(await errorOf(res), expected)
  }
  const { deps, backend } = harness()
  backend.manifests.set(`${USER}:${MANIFEST}`, {
    ...manifest(),
    expires_at: '2026-01-02T03:04:05Z',
  })
  backend.manifestChunks.set(`${USER}:${MANIFEST}:${CHUNK_A}`, {
    chunk_id: CHUNK_A,
    sealed_bytes: 100,
  })
  const expired = await handle(
    request({ action: 'sign_upload', manifestId: MANIFEST, chunkId: CHUNK_A }),
    deps,
  )
  assertEquals(await errorOf(expired), 'manifest_expired')
})

Deno.test('an already ledgered exact chunk is not uploaded again', async () => {
  const { deps, backend } = harness()
  backend.manifests.set(`${USER}:${MANIFEST}`, manifest())
  backend.manifestChunks.set(`${USER}:${MANIFEST}:${CHUNK_A}`, {
    chunk_id: CHUNK_A,
    sealed_bytes: 100,
  })
  backend.chunks.set(`${USER}:${CHUNK_A}`, {
    chunk_id: CHUNK_A,
    object_key: `owner/${USER}/chunks/${CHUNK_A}`,
    sealed_bytes: 100,
  })
  const res = await handle(
    request({ action: 'sign_upload', manifestId: MANIFEST, chunkId: CHUNK_A }),
    deps,
  )
  assertEquals((await res.json()).alreadyPresent, true)
})

Deno.test('completion requires the exact landed object size before ledgering', async () => {
  const { deps, backend, calls } = harness()
  backend.manifests.set(`${USER}:${MANIFEST}`, manifest())
  backend.manifestChunks.set(`${USER}:${MANIFEST}:${CHUNK_A}`, {
    chunk_id: CHUNK_A,
    sealed_bytes: 100,
  })
  backend.rpcAnswers['shelf_complete_chunk'] = null
  const res = await handle(
    request({ action: 'complete_chunk', manifestId: MANIFEST, chunkId: CHUNK_A }),
    deps,
  )
  assertEquals(res.status, 200)
  assertEquals((await res.json()).sealedBytes, 100)
  assertEquals(calls[0]?.method, 'HEAD')
  assertEquals(
    backend.rpcs.find((r) => r.name === 'shelf_complete_chunk')?.args.p_sealed_bytes,
    100,
  )
})

Deno.test('completion returns upload_incomplete for a missing or wrong-sized object', async () => {
  for (const statusAndLength of [[404, '100'], [200, '99']]) {
    const { deps, backend } = harness(() =>
      Promise.resolve(
        new Response(null, {
          status: statusAndLength[0] as number,
          headers: { 'content-length': statusAndLength[1] as string },
        }),
      )
    )
    backend.manifests.set(`${USER}:${MANIFEST}`, manifest())
    backend.manifestChunks.set(`${USER}:${MANIFEST}:${CHUNK_A}`, {
      chunk_id: CHUNK_A,
      sealed_bytes: 100,
    })
    const res = await handle(
      request({ action: 'complete_chunk', manifestId: MANIFEST, chunkId: CHUNK_A }),
      deps,
    )
    assertEquals(res.status, 409)
    assertEquals(await errorOf(res), 'upload_incomplete')
  }
})

Deno.test('completion distinguishes a missing manifest from an undeclared chunk', async () => {
  const { deps, backend } = harness()
  backend.manifests.set(`${USER}:${MANIFEST}`, manifest())
  const res = await handle(
    request({ action: 'complete_chunk', manifestId: MANIFEST, chunkId: CHUNK_A }),
    deps,
  )
  assertEquals(await errorOf(res), 'unexpected_chunk')
  const missing = await handle(
    request({
      action: 'complete_chunk',
      manifestId: '00000000-0000-0000-0000-000000000599',
      chunkId: CHUNK_A,
    }),
    deps,
  )
  assertEquals(missing.status, 404)
  assertEquals(await errorOf(missing), 'manifest_not_found')
})

Deno.test('database quota refusal is surfaced as the stable code', async () => {
  const { deps, backend } = harness()
  backend.manifests.set(`${USER}:${MANIFEST}`, manifest())
  backend.manifestChunks.set(`${USER}:${MANIFEST}:${CHUNK_A}`, {
    chunk_id: CHUNK_A,
    sealed_bytes: 100,
  })
  backend.rpcErrors['shelf_complete_chunk'] = new RpcError('quota_exceeded')
  const res = await handle(
    request({ action: 'complete_chunk', manifestId: MANIFEST, chunkId: CHUNK_A }),
    deps,
  )
  assertEquals(res.status, 409)
  assertEquals(await errorOf(res), 'quota_exceeded')
})

Deno.test('commit maps database incompleteness truthfully', async () => {
  const { deps, backend } = harness()
  backend.rpcErrors['shelf_commit_manifest'] = new RpcError('upload_incomplete')
  const res = await handle(request({ action: 'commit_upload', manifestId: MANIFEST }), deps)
  assertEquals(res.status, 409)
  assertEquals(await errorOf(res), 'upload_incomplete')
})

Deno.test('download signing requires a ledgered non-deleting chunk', async () => {
  const { deps, backend } = harness()
  backend.chunks.set(`${USER}:${CHUNK_A}`, {
    chunk_id: CHUNK_A,
    object_key: `owner/${USER}/chunks/${CHUNK_A}`,
    sealed_bytes: 100,
  })
  const res = await handle(request({ action: 'sign_download', chunkId: CHUNK_A }), deps)
  assertEquals(res.status, 200)
  const body = await res.json()
  assertStringIncludes(body.url, 'X-Amz-Signature=')
  backend.deleting.add(`${USER}:${CHUNK_A}`)
  const deleting = await handle(request({ action: 'sign_download', chunkId: CHUNK_A }), deps)
  assertEquals(await errorOf(deleting), 'chunk_deleting')
})

Deno.test('cleanup_status returns exact batched per-item evidence', async () => {
  const { deps, backend } = harness()
  const second = '00000000-0000-0000-0000-000000000202'
  backend.rpcAnswers['shelf_item_object_cleanup_pending_many'] = [
    { item_id: second, item_remaining: 2 },
    { item_id: ITEM, item_remaining: 0 },
  ]
  const res = await handle(
    request({ action: 'cleanup_status', itemIds: [ITEM, second] }),
    deps,
  )
  assertEquals(res.status, 200)
  assertEquals(await res.json(), {
    ok: true,
    items: [
      { itemId: ITEM, itemRemaining: 0 },
      { itemId: second, itemRemaining: 2 },
    ],
  })
  assertEquals(
    backend.rpcs.find((r) => r.name === 'shelf_claim_storage_rate')?.args.p_action,
    'cleanup_status',
  )
  assertEquals(
    backend.rpcs.find((r) => r.name === 'shelf_item_object_cleanup_pending_many')?.args.p_item_ids,
    [ITEM, second],
  )
})

Deno.test('cleanup_status rejects malformed batches and malformed database rows', async () => {
  const { deps, backend } = harness()
  const duplicate = await handle(
    request({ action: 'cleanup_status', itemIds: [ITEM, ITEM] }),
    deps,
  )
  assertEquals(duplicate.status, 400)
  assertEquals(backend.rpcs.some((r) => r.name === 'shelf_item_object_cleanup_pending_many'), false)

  backend.rpcAnswers['shelf_item_object_cleanup_pending_many'] = [
    { item_id: ITEM, item_remaining: 0 },
  ]
  const missing = await handle(
    request({
      action: 'cleanup_status',
      itemIds: [ITEM, '00000000-0000-0000-0000-000000000202'],
    }),
    deps,
  )
  assertEquals(missing.status, 503)
})

Deno.test('deletion claims, deletes, finishes and reports remaining objects', async () => {
  const { deps, backend, calls } = harness()
  backend.rpcAnswers['shelf_prepare_item_chunk_deletion'] = 1
  backend.rpcAnswers['shelf_claim_object_deletions'] = [{
    chunk_id: CHUNK_A,
    object_key: `owner/${USER}/chunks/${CHUNK_A}`,
  }]
  backend.rpcAnswers['shelf_finish_object_deletion'] = null
  backend.pending = 1
  backend.rpcAnswers['shelf_item_object_cleanup_pending'] = 1
  const res = await handle(request({ action: 'delete_item_chunks', itemId: ITEM }), deps)
  assertEquals(res.status, 200)
  const body = await res.json()
  assertEquals(body, { ok: true, prepared: 1, deleted: 1, remaining: 1, itemRemaining: 1 })
  assertEquals(calls[0]?.method, 'DELETE')
  assertEquals(
    backend.rpcs.find((r) => r.name === 'shelf_finish_object_deletion')?.args.p_lease_token,
    '2d8f896b-93e0-8f50-a5d2-47db66d2ad6a',
  )
})

Deno.test('delete_item_chunks refuses a non-canonical object key before object mutation', async () => {
  const { deps, backend, calls } = harness()
  backend.rpcAnswers['shelf_prepare_item_chunk_deletion'] = 1
  backend.rpcAnswers['shelf_claim_object_deletions'] = [{
    chunk_id: CHUNK_A,
    object_key: 'shared/not-a-member-chunk',
  }]
  const res = await handle(request({ action: 'delete_item_chunks', itemId: ITEM }), deps)
  assertEquals(res.status, 503)
  assertEquals(await errorOf(res), 'storage_read_failed')
  assertEquals(calls.filter((call) => call.method === 'DELETE').length, 0)
  assertEquals(backend.rpcs.some((row) => row.name === 'shelf_finish_object_deletion'), false)
})

Deno.test('a failed object deletion is retryable and does not finish the ledger', async () => {
  const { deps, backend } = harness(() => Promise.resolve(new Response(null, { status: 500 })))
  backend.rpcAnswers['shelf_prepare_item_chunk_deletion'] = 1
  backend.rpcAnswers['shelf_claim_object_deletions'] = [{
    chunk_id: CHUNK_A,
    object_key: `owner/${USER}/chunks/${CHUNK_A}`,
  }]
  const res = await handle(request({ action: 'delete_item_chunks', itemId: ITEM }), deps)
  assertEquals(res.status, 503)
  assertEquals(await errorOf(res), 'deletion_incomplete')
  assertEquals(backend.rpcs.some((r) => r.name === 'shelf_finish_object_deletion'), false)
})

Deno.test('a failed deletion receipt remains retryable deletion evidence', async () => {
  const { deps, backend } = harness()
  backend.rpcAnswers['shelf_prepare_item_chunk_deletion'] = 1
  backend.rpcAnswers['shelf_claim_object_deletions'] = [{
    chunk_id: CHUNK_A,
    object_key: `owner/${USER}/chunks/${CHUNK_A}`,
  }]
  backend.rpcErrors['shelf_finish_object_deletion'] = new RpcError('database vanished')
  const res = await handle(request({ action: 'delete_item_chunks', itemId: ITEM }), deps)
  assertEquals(res.status, 503)
  assertEquals(await errorOf(res), 'deletion_incomplete')
})

Deno.test('rate limiting and request envelopes fail closed', async () => {
  const { deps, backend } = harness()
  backend.rpcAnswers['shelf_claim_storage_rate'] = false
  const limited = await handle(request({ action: 'commit_upload', manifestId: MANIFEST }), deps)
  assertEquals(limited.status, 429)
  assertEquals(await errorOf(limited), 'rate_limited')

  const padded = JSON.stringify({ action: 'bad', pad: 'x'.repeat(1024 * 1024) })
  const tooLarge = await handle(request(padded), deps)
  assertEquals(tooLarge.status, 413)
})

Deno.test('export_chunks signs a bounded opaque object page', async () => {
  const { deps, backend } = harness()
  backend.rpcAnswers['shelf_export_chunks'] = [
    {
      chunk_id: CHUNK_A,
      object_key: `owner/${USER}/chunks/${CHUNK_A}`,
      sealed_bytes: 100,
      has_more: true,
    },
    {
      chunk_id: CHUNK_B,
      object_key: `owner/${USER}/chunks/${CHUNK_B}`,
      sealed_bytes: 200,
      has_more: true,
    },
  ]
  const res = await handle(request({ action: 'export_chunks', limit: 2 }), deps)
  assertEquals(res.status, 200)
  const body = await res.json()
  assertEquals(body.chunks.length, 2)
  assertEquals(body.cursor, CHUNK_B)
  assertEquals(body.complete, false)
  assertStringIncludes(body.chunks[0].url, 'X-Amz-Signature=')
  assertEquals(body.chunks[0].expiresIn, 900)
  const rpc = backend.rpcs.find((r) => r.name === 'shelf_export_chunks')
  assertEquals(rpc?.args.p_after_chunk, null)
  assertEquals(rpc?.args.p_limit, 2)
})

Deno.test('export_chunks fails closed for malformed input or ledger rows', async () => {
  const { deps, backend } = harness()
  const badInput = await handle(request({ action: 'export_chunks', afterChunkId: 'bad' }), deps)
  assertEquals(badInput.status, 400)
  assertEquals(await errorOf(badInput), 'invalid_request')

  backend.rpcAnswers['shelf_export_chunks'] = [
    { chunk_id: CHUNK_A, object_key: 'unexpected/key', sealed_bytes: 100, has_more: false },
  ]
  const res = await handle(request({ action: 'export_chunks' }), deps)
  assertEquals(res.status, 503)
  assertEquals(await errorOf(res), 'storage_read_failed')
})

Deno.test('erase_account first call needs only a verified member session', async () => {
  const { deps, backend } = harness()
  backend.devices.clear()
  backend.rpcAnswers['shelf_begin_account_erasure'] = {
    stage: 'objects_pending',
    chunkCount: 0,
    sealedBytes: 0,
  }
  backend.rpcQueues['shelf_claim_object_deletions'] = [[]]
  backend.rpcAnswers['shelf_finish_account_erasure'] = {
    stage: 'finished',
    chunkCount: 0,
    sealedBytes: 0,
  }

  const res = await handle(
    requestWithoutDevice({ action: 'erase_account', operationId: OP }),
    deps,
  )

  assertEquals(res.status, 200)
  assertEquals((await res.json()).erased, true)
  assertEquals(backend.rpcs.some((r) => r.name === 'shelf_begin_account_erasure'), true)
})

Deno.test('erase_account removes every claimed object and finishes exactly', async () => {
  const { deps, backend, calls } = harness(undefined)
  backend.rpcAnswers['shelf_begin_account_erasure'] = {
    stage: 'objects_pending',
    chunkCount: 2,
    sealedBytes: 300,
  }
  backend.rpcQueues['shelf_claim_object_deletions'] = [
    [
      { chunk_id: CHUNK_A, object_key: `owner/${USER}/chunks/${CHUNK_A}` },
      { chunk_id: CHUNK_B, object_key: `owner/${USER}/chunks/${CHUNK_B}` },
    ],
    [],
  ]
  backend.rpcAnswers['shelf_finish_object_deletion'] = null
  backend.rpcAnswers['shelf_finish_account_erasure'] = {
    stage: 'finished',
    chunkCount: 2,
    sealedBytes: 300,
  }
  const res = await handle(
    request({ action: 'erase_account', operationId: OP.toUpperCase() }),
    deps,
  )
  assertEquals(res.status, 200)
  const body = await res.json()
  assertEquals(body.erased, true)
  assertEquals(body.deletedObjects, 2)
  assertEquals(body.chunkCount, 2)
  assertEquals(calls.filter((call) => call.method === 'DELETE').length, 2)
  const begin = backend.rpcs.find((r) => r.name === 'shelf_begin_account_erasure')
  assertEquals(begin?.args.p_operation_id, OP)
  assertEquals(
    backend.rpcs.filter((r) => r.name === 'shelf_finish_object_deletion').length,
    2,
  )
})

Deno.test('erase_account reports pending object cleanup instead of false completion', async () => {
  const { deps, backend, calls } = harness()
  backend.rpcAnswers['shelf_begin_account_erasure'] = {
    stage: 'objects_pending',
    chunkCount: 2,
    sealedBytes: 300,
  }
  backend.rpcQueues['shelf_claim_object_deletions'] = [[]]
  backend.rpcAnswers['shelf_finish_account_erasure'] = {
    stage: 'objects_pending',
    chunkCount: 2,
    sealedBytes: 300,
  }
  const res = await handle(request({ action: 'erase_account', operationId: OP }), deps)
  assertEquals(res.status, 202)
  const body = await res.json()
  assertEquals(body.erased, true)
  assertEquals(body.stage, 'objects_pending')
  assertEquals(body.deletedObjects, 0)
  assertEquals(calls.filter((call) => call.method === 'DELETE').length, 0)
})

Deno.test('erase_account bearer operation receipt finishes after the auth session is gone', async () => {
  const { deps, backend, calls } = harness()
  backend.erasureRow = {
    user_id: USER,
    operation_id: OP,
    stage: 'objects_pending',
    chunk_count: 1,
    sealed_bytes: 100,
  }
  backend.devices.clear()
  backend.rpcAnswers['shelf_begin_account_erasure'] = {
    stage: 'objects_pending',
    chunkCount: 1,
    sealedBytes: 100,
  }
  backend.rpcQueues['shelf_claim_object_deletions'] = [
    [{ chunk_id: CHUNK_A, object_key: `owner/${USER}/chunks/${CHUNK_A}` }],
    [],
  ]
  backend.rpcAnswers['shelf_finish_object_deletion'] = null
  backend.rpcAnswers['shelf_finish_account_erasure'] = {
    stage: 'finished',
    chunkCount: 1,
    sealedBytes: 100,
  }

  const res = await handle(request({ action: 'erase_account', operationId: OP }, ''), deps)

  assertEquals(res.status, 200)
  const body = await res.json()
  assertEquals(body.erased, true)
  assertEquals(body.stage, 'finished')
  assertEquals(body.deletedObjects, 1)
  assertEquals(calls.filter((call) => call.method === 'DELETE').length, 1)
  assertEquals(
    backend.rpcs.some((row) =>
      row.name === 'shelf_claim_storage_rate' && row.args.p_action === 'erase_account'
    ),
    false,
  )
})

Deno.test('erase_account bearer receipt cannot be used through another signed-in member', async () => {
  const { deps, backend } = harness()
  backend.erasureRow = {
    user_id: USER,
    operation_id: OP,
    stage: 'finished',
    chunk_count: 0,
    sealed_bytes: 0,
  }
  backend.users.set('member-token', '00000000-0000-0000-0000-000000000002')

  const res = await handle(request({ action: 'erase_account', operationId: OP }), deps)

  assertEquals(res.status, 403)
  assertEquals(await errorOf(res), 'forbidden')
  assertEquals(backend.rpcs.length, 0)
})

Deno.test('erase_account without a receipt still requires a verified member session', async () => {
  const { deps, backend } = harness()
  const res = await handle(request({ action: 'erase_account', operationId: OP }, ''), deps)
  assertEquals(res.status, 401)
  assertEquals(await errorOf(res), 'not_signed_in')
  assertEquals(backend.rpcs.length, 0)
})

Deno.test('erase_account exact retry skips rate work after the account row is gone', async () => {
  const { deps, backend } = harness()
  backend.erasureRow = {
    user_id: USER,
    operation_id: OP,
    stage: 'finished',
    chunk_count: 0,
    sealed_bytes: 0,
  }
  backend.devices.clear()
  backend.rpcAnswers['shelf_begin_account_erasure'] = {
    stage: 'finished',
    chunkCount: 0,
    sealedBytes: 0,
  }
  backend.rpcQueues['shelf_claim_object_deletions'] = [[]]
  backend.rpcAnswers['shelf_finish_account_erasure'] = {
    stage: 'finished',
    chunkCount: 0,
    sealedBytes: 0,
  }
  const res = await handle(request({ action: 'erase_account', operationId: OP }), deps)
  assertEquals(res.status, 200)
  assertEquals((await res.json()).erased, true)
  assertEquals(
    backend.rpcs.some((r) =>
      r.name === 'shelf_claim_storage_rate' && r.args.p_action === 'erase_account'
    ),
    false,
  )
})

Deno.test('erase_account conflict and object failure stay retryable and explicit', async () => {
  const first = harness()
  first.backend.erasureRow = {
    user_id: USER,
    operation_id: '00000000-0000-0000-0000-000000000399',
    stage: 'objects_pending',
    chunk_count: 1,
    sealed_bytes: 100,
  }
  first.backend.devices.clear()
  const conflict = await handle(
    request({ action: 'erase_account', operationId: OP }),
    first.deps,
  )
  assertEquals(conflict.status, 409)
  assertEquals(await errorOf(conflict), 'operation_conflict')

  const { deps, backend } = harness(() => Promise.resolve(new Response(null, { status: 500 })))
  backend.rpcAnswers['shelf_begin_account_erasure'] = {
    stage: 'objects_pending',
    chunkCount: 1,
    sealedBytes: 100,
  }
  backend.rpcQueues['shelf_claim_object_deletions'] = [
    [{ chunk_id: CHUNK_A, object_key: `owner/${USER}/chunks/${CHUNK_A}` }],
  ]
  const res = await handle(request({ action: 'erase_account', operationId: OP }), deps)
  assertEquals(res.status, 503)
  const body = await res.json()
  assertEquals(body.error, 'erasure_incomplete')
  assertEquals(body.retryable, true)
})

Deno.test('sign_rewrite signs only the versioned rewrite object key', async () => {
  const { deps, backend } = harness()
  const objectKey = `owner/${USER}/chunks/${CHUNK_A}/rewrite/${OP}`
  backend.rpcAnswers['shelf_sign_rewrite'] = {
    state: 'signing',
    objectKey,
    declaredSealedBytes: 80,
    expiresAt: '2026-01-02T04:04:05Z',
  }
  const res = await handle(
    request({ action: 'sign_rewrite', opId: OP, chunkId: CHUNK_A, sealedBytes: 80 }),
    deps,
  )
  assertEquals(res.status, 200)
  const body = await res.json()
  assertEquals(body.objectKey, objectKey)
  assertEquals(body.declaredSealedBytes, 80)
  assertStringIncludes(body.url, '/rewrite/')
  assertEquals(backend.rpcs.find((row) => row.name === 'shelf_sign_rewrite')?.args, {
    p_user_id: USER,
    p_operation_id: OP,
    p_chunk_id: CHUNK_A,
    p_declared_sealed_bytes: 80,
  })
  assertEquals(
    backend.rpcs.some((row) =>
      row.name === 'shelf_claim_storage_rate' && row.args.p_action === 'sign_rewrite'
    ),
    true,
  )
})

Deno.test('complete_rewrite requires exact rewrite object evidence before accounting', async () => {
  const { deps, backend, calls } = harness()
  const objectKey = `owner/${USER}/chunks/${CHUNK_A}/rewrite/${OP}`
  backend.rpcAnswers['shelf_rewrite_operation'] = [{
    state: 'signing',
    object_key: objectKey,
    declared_sealed_bytes: 100,
    expires_at: '2026-01-02T04:04:05Z',
  }]
  backend.rpcAnswers['shelf_complete_rewrite'] = 100
  const res = await handle(
    request({ action: 'complete_rewrite', opId: OP, chunkId: CHUNK_A }),
    deps,
  )
  assertEquals(res.status, 200)
  assertEquals((await res.json()).sealedBytes, 100)
  assertEquals(calls.map((call) => call.method), ['HEAD'])
  assertEquals(backend.rpcs.find((row) => row.name === 'shelf_complete_rewrite')?.args, {
    p_user_id: USER,
    p_operation_id: OP,
    p_chunk_id: CHUNK_A,
    p_sealed_bytes: 100,
  })
})

Deno.test('complete_rewrite cancels after contradictory object evidence and stays explicit', async () => {
  const { deps, backend } = harness((input, init) => {
    return Promise.resolve(new Response(null, { status: 200, headers: { 'content-length': '79' } }))
  })
  const objectKey = `owner/${USER}/chunks/${CHUNK_A}/rewrite/${OP}`
  backend.rpcAnswers['shelf_rewrite_operation'] = [{
    state: 'signing',
    object_key: objectKey,
    declared_sealed_bytes: 100,
    expires_at: '2026-01-02T04:04:05Z',
  }]
  backend.rpcAnswers['shelf_cancel_rewrite'] = null
  const res = await handle(
    request({ action: 'complete_rewrite', opId: OP, chunkId: CHUNK_A }),
    deps,
  )
  assertEquals(res.status, 409)
  assertEquals(await errorOf(res), 'rewrite_size_conflict')
  assertEquals(backend.rpcs.some((row) => row.name === 'shelf_cancel_rewrite'), true)
  assertEquals(backend.rpcs.some((row) => row.name === 'shelf_complete_rewrite'), false)
})

Deno.test('complete_rewrite exact retry uses durable completed evidence', async () => {
  const { deps, backend, calls } = harness()
  const objectKey = `owner/${USER}/chunks/${CHUNK_A}/rewrite/${OP}`
  backend.rpcAnswers['shelf_rewrite_operation'] = [{
    state: 'completed',
    object_key: objectKey,
    declared_sealed_bytes: 80,
    expires_at: '2026-01-02T04:04:05Z',
  }]
  const res = await handle(
    request({ action: 'complete_rewrite', opId: OP, chunkId: CHUNK_A }),
    deps,
  )
  assertEquals(res.status, 200)
  assertEquals((await res.json()).sealedBytes, 80)
  assertEquals(calls, [])
  assertEquals(backend.rpcs.some((row) => row.name === 'shelf_complete_rewrite'), false)
})

Deno.test('export_chunks accepts a valid rewrite object key but rejects foreign shape', async () => {
  const { deps, backend } = harness()
  const objectKey = `owner/${USER}/chunks/${CHUNK_A}/rewrite/${OP}`
  backend.rpcAnswers['shelf_export_chunks'] = [{
    chunk_id: CHUNK_A,
    object_key: objectKey,
    sealed_bytes: 80,
    has_more: false,
  }]
  const res = await handle(request({ action: 'export_chunks' }), deps)
  assertEquals(res.status, 200)
  assertEquals((await res.json()).chunks.length, 1)

  backend.rpcAnswers['shelf_export_chunks'] = [{
    chunk_id: CHUNK_A,
    object_key: `owner/${USER}/chunks/${CHUNK_A}/rewrite/not-a-uuid`,
    sealed_bytes: 80,
    has_more: false,
  }]
  const bad = await handle(request({ action: 'export_chunks' }), deps)
  assertEquals(bad.status, 503)
  assertEquals(await errorOf(bad), 'storage_read_failed')
})

Deno.test('sign_upload deduplicates an older recompaction generation already hosted', async () => {
  const { deps, backend } = harness()
  backend.manifests.set(`${USER}:${MANIFEST}`, manifest())
  backend.manifestChunks.set(`${USER}:${MANIFEST}:${CHUNK_A}`, {
    chunk_id: CHUNK_A,
    sealed_bytes: 200,
  })
  backend.chunks.set(`${USER}:${CHUNK_A}`, {
    chunk_id: CHUNK_A,
    object_key: `owner/${USER}/chunks/${CHUNK_A}/rewrite/${OP}`,
    sealed_bytes: 80,
  })
  const res = await handle(
    request({ action: 'sign_upload', manifestId: MANIFEST, chunkId: CHUNK_A }),
    deps,
  )
  assertEquals(res.status, 200)
  const body = await res.json()
  assertEquals(body.alreadyPresent, true)
  assertEquals(body.sealedBytes, 80)
  assertEquals(backend.rpcs.some((row) => row.name === 'shelf_mark_chunk_sign'), false)
})

Deno.test('complete_chunk accepts an already hosted rewrite generation without canonical object evidence', async () => {
  const { deps, backend, calls } = harness()
  backend.manifests.set(`${USER}:${MANIFEST}`, manifest())
  backend.manifestChunks.set(`${USER}:${MANIFEST}:${CHUNK_A}`, {
    chunk_id: CHUNK_A,
    sealed_bytes: 200,
  })
  backend.chunks.set(`${USER}:${CHUNK_A}`, {
    chunk_id: CHUNK_A,
    object_key: `owner/${USER}/chunks/${CHUNK_A}/rewrite/${OP}`,
    sealed_bytes: 80,
  })
  backend.rpcAnswers['shelf_complete_chunk'] = null
  const res = await handle(
    request({ action: 'complete_chunk', manifestId: MANIFEST, chunkId: CHUNK_A }),
    deps,
  )
  assertEquals(res.status, 200)
  assertEquals(await res.json(), { ok: true, completed: true, sealedBytes: 80 })
  assertEquals(calls.length, 0)
  const completion = backend.rpcs.find((row) => row.name === 'shelf_complete_chunk')
  assertEquals(completion?.args.p_sealed_bytes, 80)
})

Deno.test('erase_account refuses a non-canonical object key before object mutation', async () => {
  const { deps, backend, calls } = harness()
  backend.rpcAnswers['shelf_begin_account_erasure'] = {
    stage: 'objects_pending',
    chunkCount: 1,
    sealedBytes: 100,
  }
  backend.rpcQueues['shelf_claim_object_deletions'] = [
    [{ chunk_id: CHUNK_A, object_key: 'shared/not-a-member-chunk' }],
  ]
  const res = await handle(request({ action: 'erase_account', operationId: OP }), deps)
  assertEquals(res.status, 503)
  const body = await res.json()
  assertEquals(body.error, 'erasure_incomplete')
  assertEquals(body.retryable, true)
  assertEquals(calls.filter((call) => call.method === 'DELETE').length, 0)
  assertEquals(
    backend.rpcs.some((row) => row.name === 'shelf_finish_object_deletion'),
    false,
  )
})

Deno.test('erase_account drains rewrite-specific ciphertext objects before finishing', async () => {
  const { deps, backend, calls } = harness()
  backend.rpcAnswers['shelf_begin_account_erasure'] = {
    stage: 'objects_pending',
    chunkCount: 1,
    sealedBytes: 100,
  }
  backend.rpcQueues['shelf_claim_object_deletions'] = [[]]
  backend.rpcQueues['shelf_claim_rewrite_cleanups'] = [
    [{
      operation_id: OP,
      chunk_id: CHUNK_A,
      object_key: `owner/${USER}/chunks/${CHUNK_A}/rewrite/${OP}`,
    }],
    [],
  ]
  backend.rpcAnswers['shelf_finish_account_erasure'] = {
    stage: 'finished',
    chunkCount: 1,
    sealedBytes: 100,
  }
  const res = await handle(request({ action: 'erase_account', operationId: OP }), deps)
  assertEquals(res.status, 200)
  assertEquals((await res.json()).erased, true)
  assertEquals(calls.filter((call) => call.method === 'DELETE').length, 1)
  assertEquals(
    backend.rpcs.some((row) =>
      row.name === 'shelf_finish_rewrite_cleanup' && row.args.p_operation_id === OP
    ),
    true,
  )
})
