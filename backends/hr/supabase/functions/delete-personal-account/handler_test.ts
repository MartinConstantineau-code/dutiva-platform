import { assertEquals } from 'jsr:@std/assert'
import { deletePersonalAccountHandler } from './handler.ts'

type Row = Record<string, unknown>

function terminal() {
  return Promise.resolve({ data: null, error: null })
}

function query(rows: Row[], table: string, updates: Row[]) {
  const q: any = {
    select: () => q,
    eq: () => q,
    maybeSingle: () =>
      Promise.resolve({ data: rows.find((r) => r.operation_id != null) ?? null, error: null }),
    update: (values: Row) => {
      updates.push({ table, ...values })
      return q
    },
    upsert: (values: Row) => {
      rows.push(values)
      return terminal()
    },
    delete: () => q,
    then: (resolve: (value: { data: null; error: null }) => unknown) => terminal().then(resolve),
  }
  return q
}

Deno.test('delete-personal-account recovers a lost response with only its operation id', async () => {
  Deno.env.set('SUPABASE_URL', 'https://db.example')
  Deno.env.set('SUPABASE_ANON_KEY', 'anon')
  Deno.env.set('SUPABASE_SERVICE_ROLE_KEY', 'service')
  const userId = '00000000-0000-4000-8000-000000000001'
  const operationId = '00000000-0000-4000-8000-0000000000aa'
  const operations = [{ operation_id: operationId, erased_user_id: userId, status: 'account_deleted' }]
  const updates: Row[] = []
  const db = {
    auth: {
      getUser: () => Promise.resolve({ data: { user: null }, error: { message: 'gone' } }),
      admin: { deleteUser: () => Promise.resolve({ data: null, error: null }) },
    },
    from: (table: string) => {
      const rows = table === 'personal_erasure_operations' ? operations : []
      return query(rows, table, updates)
    },
    storage: {
      listBuckets: () =>
        Promise.resolve({
          data: [
            { id: 'support-attachments', name: 'support-attachments' },
            { id: 'health-journal-images', name: 'health-journal-images' },
          ],
          error: null,
        }),
      from: () => ({
        list: () => Promise.resolve({ data: [], error: null }),
        remove: () => Promise.resolve({ data: [], error: null }),
      }),
    },
  }

  const res = await deletePersonalAccountHandler(
    new Request('https://fn.example/delete-personal-account', {
      method: 'POST',
      headers: { 'content-type': 'application/json' },
      body: JSON.stringify({ operationId }),
    }),
    (() => db) as never,
  )

  assertEquals(res.status, 200)
  assertEquals(await res.json(), { deleted: true, replayed: true })
  assertEquals(
    updates.some((u) => u.table === 'personal_erasure_operations' && u.status === 'complete'),
    true,
  )
})

Deno.test('delete-personal-account treats losing the duplicate auth-delete race as post-commit recovery', async () => {
  const userId = '00000000-0000-4000-8000-000000000002'
  const operationId = '00000000-0000-4000-8000-0000000000bb'
  const operations: Row[] = []
  const updates: Row[] = []
  const db = {
    auth: {
      getUser: () => Promise.resolve({ data: { user: { id: userId } }, error: null }),
      admin: {
        deleteUser: () => {
          for (const row of operations) row.status = 'account_deleted'
          return Promise.resolve({ data: null, error: { message: 'user not found' } })
        },
      },
    },
    from: (table: string) => {
      const rows = table === 'personal_erasure_operations' ? operations : []
      return query(rows, table, updates)
    },
    storage: {
      listBuckets: () =>
        Promise.resolve({
          data: [
            { id: 'support-attachments', name: 'support-attachments' },
            { id: 'health-journal-images', name: 'health-journal-images' },
          ],
          error: null,
        }),
      from: () => ({
        list: () => Promise.resolve({ data: [], error: null }),
        remove: () => Promise.resolve({ data: [], error: null }),
      }),
    },
  }

  const res = await deletePersonalAccountHandler(
    new Request('https://fn.example/delete-personal-account', {
      method: 'POST',
      headers: { 'content-type': 'application/json', authorization: 'Bearer member' },
      body: JSON.stringify({ operationId }),
    }),
    (() => db) as never,
  )

  assertEquals(res.status, 200)
  assertEquals(await res.json(), { deleted: true, replayed: true })
})
