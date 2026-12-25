import { assertEquals } from 'jsr:@std/assert'
import { portalAccountHandler } from './handler.ts'

type Row = Record<string, unknown>

function query(rows: Row[], table: string, updates: Row[]) {
  const state = { values: null as Row | null }
  const q = {
    select: () => q,
    eq: () => q,
    maybeSingle: () =>
      Promise.resolve({ data: rows[0] ?? null, error: null }),
    update: (values: Row) => {
      state.values = values
      updates.push({ table, ...values })
      return q
    },
    delete: () => q,
    then: undefined,
  }
  // The helpers await the chained update/delete query itself. supabase-js is
  // thenable there; this tiny fake exposes the same terminal promise shape.
  Object.defineProperty(q, 'then', {
    value: (resolve: (value: { data: null; error: null }) => unknown) =>
      Promise.resolve({ data: null, error: null }).then(resolve),
  })
  return q
}

async function lostResponseResult(sweepUntil: string): Promise<{
  status: number
  body: unknown
  updates: Row[]
}> {
  const userId = '00000000-0000-4000-8000-000000000001'
  const operationId = '00000000-0000-4000-8000-0000000000aa'
  const operations = [{ operation_id: operationId, erased_user_id: userId, status: 'account_deleted' }]
  const updates: Row[] = []
  const db = {
    auth: { getUser: () => Promise.resolve({ data: { user: null }, error: { message: 'gone' } }) },
    from: (table: string) => {
      const rows = table === 'portal_erasure_operations'
        ? operations
        : table === 'portal_erasure_cleanups'
        ? [{ erased_user_id: userId, sweep_until: sweepUntil }]
        : []
      return query(rows, table, updates)
    },
    rpc: () => Promise.resolve({ data: null, error: null }),
    storage: {
      from: () => ({
        list: () => Promise.resolve({ data: [], error: null }),
        remove: () => Promise.resolve({ data: [], error: null }),
      }),
    },
  }
  const createDbClient = () => db

  const res = await portalAccountHandler(
    new Request('https://fn.example/portal-account', {
      method: 'POST',
      headers: { 'content-type': 'application/json' },
      body: JSON.stringify({ operationId }),
    }),
    createDbClient as never,
  )
  return { status: res.status, body: await res.json(), updates }
}

Deno.test('portal-account lost-response recovery stays internally incomplete during the token-tail window', async () => {
  const result = await lostResponseResult(new Date(Date.now() + 60_000).toISOString())
  assertEquals(result.status, 200)
  assertEquals(result.body, { deleted: true, replayed: true })
  assertEquals(
    result.updates.some((u) => u.table === 'portal_erasure_operations' && u.status === 'complete'),
    false,
  )
})

Deno.test('portal-account operation completion waits for the closed token-tail window', async () => {
  const result = await lostResponseResult(new Date(Date.now() - 60_000).toISOString())
  assertEquals(result.status, 200)
  assertEquals(result.body, { deleted: true, replayed: true })
  assertEquals(
    result.updates.some((u) => u.table === 'portal_erasure_operations' && u.status === 'complete'),
    true,
  )
})
