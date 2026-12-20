import { assertEquals } from '@std/assert'
import type { ErasureOperationRow, SweepBackend } from './backend.ts'
import { handle, type SweepDeps } from './router.ts'

const USER_ONE = '00000000-0000-0000-0000-000000000001'
const USER_TWO = '00000000-0000-0000-0000-000000000002'
const OP = '00000000-0000-0000-0000-000000000901'
const SECRET = 'library-sweep-test-secret'
const CHUNK_A = 'a'.repeat(64)
const CHUNK_B = 'b'.repeat(64)
const CHUNK_C = 'c'.repeat(64)

function key(user: string, chunk: string): string {
  return `owner/${user}/chunks/${chunk}`
}

class FakeBackend implements SweepBackend {
  rpcs: Array<{ name: string; args: Record<string, unknown> }> = []
  lifecycle: unknown = { expiredUploads: 0, retentionItems: 0, queuedChunks: 0, hasMore: false }
  deletions = new Map<string, Array<{ chunk_id: string; object_key: string }>>()
  rewriteCleanups = new Map<string, Array<{ operation_id: string; chunk_id: string; object_key: string }>>()
  pending = new Map<string, ErasureOperationRow>()
  finishErasure: unknown = { stage: 'finished', chunkCount: 0, sealedBytes: 0 }
  failFinishErasure = false

  rpc<T>(name: string, args: Record<string, unknown>): Promise<T> {
    this.rpcs.push({ name, args })
    if (name === 'shelf_prepare_lifecycle') return Promise.resolve(this.lifecycle as T)
    if (name === 'shelf_object_deletion_users') {
      const after = args.p_after_user as string | null
      const limit = args.p_limit as number
      const all = [...new Set([
        ...[...this.deletions.entries()].filter(([, rows]) => rows.length > 0).map(([user]) => user),
        ...[...this.rewriteCleanups.entries()].filter(([, rows]) => rows.length > 0).map(([user]) => user),
      ])].sort()
        .filter((user) => after === null || user > after)
      const candidates = all.slice(0, limit + 1)
      const page = candidates.slice(0, limit)
      return Promise.resolve(page.map((user) => ({
        user_id: user,
        has_more: candidates.length > limit,
      })) as T)
    }
    if (name === 'shelf_claim_object_deletions') {
      const rows = this.deletions.get(args.p_user_id as string) ?? []
      return Promise.resolve(rows.slice(0, args.p_limit as number) as T)
    }
    if (name === 'shelf_finish_object_deletion') {
      const user = args.p_user_id as string
      const chunk = args.p_chunk_id as string
      this.deletions.set(
        user,
        (this.deletions.get(user) ?? []).filter((row) => row.object_key !== args.p_object_key),
      )
      return Promise.resolve(null as T)
    }
    if (name === 'shelf_claim_rewrite_cleanups') {
      const rows = this.rewriteCleanups.get(args.p_user_id as string) ?? []
      return Promise.resolve(rows.slice(0, args.p_limit as number) as T)
    }
    if (name === 'shelf_finish_rewrite_cleanup') {
      const user = args.p_user_id as string
      this.rewriteCleanups.set(
        user,
        (this.rewriteCleanups.get(user) ?? []).filter((row) => row.operation_id !== args.p_operation_id),
      )
      return Promise.resolve(null as T)
    }
    if (name === 'shelf_finish_account_erasure') {
      if (this.failFinishErasure) return Promise.reject(new Error('database unavailable'))
      return Promise.resolve(this.finishErasure as T)
    }
    return Promise.reject(new Error(`unexpected RPC ${name}`))
  }

  pendingErasure(userId: string): Promise<ErasureOperationRow | null> {
    return Promise.resolve(this.pending.get(userId) ?? null)
  }
}

function harness(
  fetchImpl?: SweepDeps['fetch'],
  secret: string | undefined = SECRET,
): { deps: SweepDeps; backend: FakeBackend; calls: Array<{ url: string; method: string }> } {
  const backend = new FakeBackend()
  const calls: Array<{ url: string; method: string }> = []
  const deps: SweepDeps = {
    backend,
    env: (name) =>
      ({
        LIBRARY_SWEEP_SECRET: secret,
        LIBRARY_S3_ENDPOINT: 'http://127.0.0.1:43190',
        LIBRARY_S3_BUCKET: 'library-test',
        LIBRARY_S3_REGION: 'ca-east-006',
        LIBRARY_S3_ACCESS_KEY_ID: 'localkey',
        LIBRARY_S3_SECRET_ACCESS_KEY: 'localsecret',
      })[name],
    fetch: fetchImpl ?? ((input, init) => {
      calls.push({ url: String(input), method: init?.method ?? 'GET' })
      return Promise.resolve(new Response(null, { status: 204 }))
    }),
    now: () => new Date('2026-12-17T12:00:00Z'),
  }
  return { deps, backend, calls }
}

function request(body?: unknown, secret = SECRET): Request {
  return new Request('https://library.example/sweep', {
    method: 'POST',
    headers: {
      'content-type': 'application/json',
      ...(secret ? { 'x-library-sweep': secret } : {}),
    },
    body: body === undefined ? '' : JSON.stringify(body),
  })
}

async function responseBody(response: Response): Promise<Record<string, unknown>> {
  return await response.json() as Record<string, unknown>
}

Deno.test('sweep secret authenticates before body, database or object work', async () => {
  const { deps, backend, calls } = harness()
  const response = await handle(request({ itemLimit: 0 }, 'wrong-secret'), deps)
  assertEquals(response.status, 401)
  assertEquals((await responseBody(response)).error, 'not_authorized')
  assertEquals(backend.rpcs, [])
  assertEquals(calls, [])

  const missing = await handle(request({}, SECRET), {
    ...deps,
    env: (name) => name === 'LIBRARY_SWEEP_SECRET' ? undefined : deps.env(name),
  })
  assertEquals(missing.status, 401)
})

Deno.test('an empty sweep body uses bounded defaults without member authentication', async () => {
  const { deps, backend } = harness()
  const response = await handle(request(), deps)
  assertEquals(response.status, 200)
  const body = await responseBody(response)
  assertEquals(body.swept, true)
  assertEquals(body.deletedObjects, 0)
  assertEquals(body.deletionUsersComplete, true)
  assertEquals(backend.rpcs[0], {
    name: 'shelf_prepare_lifecycle',
    args: { p_item_limit: 64, p_manifest_limit: 64 },
  })
})

Deno.test('invalid sweep limits and malformed JSON fail closed', async () => {
  const { deps, backend } = harness()
  const invalid = await handle(request({ itemLimit: 0 }), deps)
  assertEquals(invalid.status, 400)
  const malformed = await handle(
    new Request('https://library.example/sweep', {
      method: 'POST',
      headers: { 'x-library-sweep': SECRET },
      body: '{',
    }),
    deps,
  )
  assertEquals(malformed.status, 400)
  assertEquals(backend.rpcs, [])
})

Deno.test('sweep prepares lifecycle work, deletes objects and finishes pending erasure', async () => {
  const { deps, backend, calls } = harness()
  backend.lifecycle = { expiredUploads: 1, retentionItems: 2, queuedChunks: 3, hasMore: false }
  backend.deletions.set(USER_ONE, [
    { chunk_id: CHUNK_A, object_key: key(USER_ONE, CHUNK_A) },
    { chunk_id: CHUNK_B, object_key: key(USER_ONE, CHUNK_B) },
  ])
  backend.deletions.set(USER_TWO, [
    { chunk_id: CHUNK_C, object_key: key(USER_TWO, CHUNK_C) },
  ])
  backend.pending.set(USER_TWO, {
    operation_id: OP,
    stage: 'objects_pending',
    chunk_count: 1,
    sealed_bytes: 100,
  })
  const response = await handle(request({ userLimit: 2, deleteBatch: 1 }), deps)
  assertEquals(response.status, 200)
  const body = await responseBody(response)
  assertEquals(body.swept, true)
  assertEquals(body.expiredUploads, 1)
  assertEquals(body.retentionItems, 2)
  assertEquals(body.queuedChunks, 3)
  assertEquals(body.objectUsers, 2)
  assertEquals(body.deletedObjects, 3)
  assertEquals(body.finishedErasures, 1)
  assertEquals(calls.map((call) => call.method), ['DELETE', 'DELETE', 'DELETE'])
  assertEquals(calls.every((call) => call.url.includes('/library-test/owner/')), true)
  assertEquals(
    backend.rpcs.some((row) =>
      row.name === 'shelf_finish_account_erasure' && row.args.p_user_id === USER_TWO &&
      row.args.p_operation_id === OP
    ),
    true,
  )
})

Deno.test('sweep deletes drained rewrite-specific objects and finishes their cleanup rows', async () => {
  const { deps, backend, calls } = harness()
  const objectKey = `${key(USER_ONE, CHUNK_A)}/rewrite/${OP}`
  backend.rewriteCleanups.set(USER_ONE, [
    { operation_id: OP, chunk_id: CHUNK_A, object_key: objectKey },
  ])
  const response = await handle(request(), deps)
  assertEquals(response.status, 200)
  const body = await responseBody(response)
  assertEquals(body.swept, true)
  assertEquals(body.deletedObjects, 1)
  assertEquals(calls.length, 1)
  assertEquals(calls[0].url.includes(objectKey.split('/').map(encodeURIComponent).join('/')), true)
  assertEquals(
    backend.rpcs.some((row) =>
      row.name === 'shelf_finish_rewrite_cleanup' && row.args.p_operation_id === OP
    ),
    true,
  )
  assertEquals(backend.rewriteCleanups.get(USER_ONE), [])
})

Deno.test('object DELETE failure is explicit, retryable and does not finish that row', async () => {
  let index = 0
  const { deps, backend } = harness((input, init) => {
    index += 1
    return Promise.resolve(new Response(null, { status: index === 1 ? 204 : 500 }))
  })
  backend.deletions.set(USER_ONE, [
    { chunk_id: CHUNK_A, object_key: key(USER_ONE, CHUNK_A) },
    { chunk_id: CHUNK_B, object_key: key(USER_ONE, CHUNK_B) },
  ])
  const response = await handle(request({ deleteBatch: 2 }), deps)
  assertEquals(response.status, 503)
  const body = await responseBody(response)
  assertEquals(body.error, 'sweep_incomplete')
  assertEquals(body.retryable, true)
  assertEquals(body.deletedObjects, 1)
  assertEquals(backend.deletions.get(USER_ONE)?.map((row) => row.chunk_id), [CHUNK_B])
})

Deno.test('a non-canonical or malformed deletion row stops before object mutation', async () => {
  const { deps, calls } = harness()
  const backend = deps.backend as FakeBackend
  backend.deletions.set(USER_ONE, [
    { chunk_id: CHUNK_A, object_key: `owner/${USER_ONE}/other/${CHUNK_A}` },
  ])
  const response = await handle(request(), deps)
  assertEquals(response.status, 503)
  assertEquals((await responseBody(response)).error, 'sweep_incomplete')
  assertEquals(calls, [])
})

Deno.test('a not-yet-due pending erasure is truthful work for a later sweep, not a failure', async () => {
  const { deps, backend } = harness()
  backend.deletions.set(USER_TWO, [
    { chunk_id: CHUNK_C, object_key: key(USER_TWO, CHUNK_C) },
  ])
  backend.pending.set(USER_TWO, {
    operation_id: OP,
    stage: 'objects_pending',
    chunk_count: 1,
    sealed_bytes: 100,
  })
  backend.finishErasure = { stage: 'objects_pending', chunkCount: 1, sealedBytes: 100 }
  const response = await handle(request(), deps)
  assertEquals(response.status, 200)
  const body = await responseBody(response)
  assertEquals(body.swept, true)
  assertEquals(body.deletedObjects, 1)
  assertEquals(body.finishedErasures, 0)
})

Deno.test('erasure finish failure is retryable after object cleanup', async () => {
  const { deps, backend } = harness()
  backend.deletions.set(USER_TWO, [
    { chunk_id: CHUNK_C, object_key: key(USER_TWO, CHUNK_C) },
  ])
  backend.pending.set(USER_TWO, {
    operation_id: OP,
    stage: 'objects_pending',
    chunk_count: 1,
    sealed_bytes: 100,
  })
  backend.failFinishErasure = true
  const response = await handle(request(), deps)
  assertEquals(response.status, 503)
  const body = await responseBody(response)
  assertEquals(body.error, 'sweep_incomplete')
  assertEquals(body.retryable, true)
  assertEquals(body.deletedObjects, 1)
})
