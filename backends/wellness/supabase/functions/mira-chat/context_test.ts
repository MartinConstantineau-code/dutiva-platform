import { assertEquals } from 'jsr:@std/assert'
import { buildContext } from './context.ts'

class Query implements PromiseLike<{ data: unknown[] }> {
  constructor(private readonly rows: unknown[]) {}
  select() { return this }
  eq() { return this }
  neq() { return this }
  is() { return this }
  not() { return this }
  gte() { return this }
  order() { return this }
  limit() { return this }
  maybeSingle() { return Promise.resolve({ data: null }) }
  then<TResult1 = { data: unknown[] }, TResult2 = never>(
    onfulfilled?: ((value: { data: unknown[] }) => TResult1 | PromiseLike<TResult1>) | null,
    onrejected?: ((reason: unknown) => TResult2 | PromiseLike<TResult2>) | null,
  ): PromiseLike<TResult1 | TResult2> {
    return Promise.resolve({ data: this.rows }).then(onfulfilled, onrejected)
  }
}

Deno.test('member context dates shared journal pages by their captured local day', async () => {
  const journalRows = [
    {
      body: 'A late-night page',
      created_at: '2026-11-10T02:30:00+00:00',
      local_day: '2026-11-09',
    },
    {
      body: 'A legacy page',
      created_at: '2026-11-10T03:30:00+00:00',
      local_day: null,
    },
  ]
  const db = {
    from(table: string) {
      return new Query(table === 'portal_journal_entries' ? journalRows : [])
    },
  }
  const built = await buildContext(db as never, '00000000-0000-4000-8000-000000000001', undefined, 'America/Toronto')

  assertEquals(
    built.text.includes('"A late-night page" (2026-11-09)'),
    true,
    built.text,
  )
  assertEquals(
    built.text.includes('"A late-night page" (2026-11-10)'),
    false,
    built.text,
  )
  assertEquals(
    built.text.includes('"A legacy page" (2026-11-09)'),
    true,
    built.text,
  )
})
