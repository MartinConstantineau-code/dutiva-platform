import { assertEquals } from 'jsr:@std/assert'
import { portalAccountHandler } from './handler.ts'

type Row = Record<string, unknown>

function query(rows: Row[], table: string, updates: Row[]) {
  const state = { values: null as Row | null }
  const q = {
    select: () => q,
    eq: () => q,
    maybeSingle: () =>
      Promise.resolve({ data: rows.find((r) => r.operation_id != null) ?? null, error: null }),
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

Deno.test('portal-account recovers a lost erasure response with only its operation id', async () => {
  const userId = '00000000-0000-4000-8000-000000000001'
  const operationId = '00000000-0000-4000-8000-0000000000aa'
  const operations = [{ operation_id: operationId, erased_user_id: userId, status: 'account_deleted' }]
  const updates: Row[] = []
  const db = {
    auth: { getUser: () => Promise.resolve({ data: { user: null }, error: { message: 'gone' } }) },
    from: (table: string) => {
      const rows = table === 'portal_erasure_operations' ? operations : []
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

  assertEquals(res.status, 200)
  assertEquals(await res.json(), { deleted: true, replayed: true })
  assertEquals(
    updates.some((u) => u.table === 'portal_erasure_operations' && u.status === 'complete'),
    true,
  )
})
