import { describe, expect, it } from 'vitest'
import { fetchAll } from './fetchAll'

type Row = { id: string; status?: string }

const uuid = (i: number) => `00000000-0000-4000-8000-${String(i).padStart(12, '0')}`

/* A minimal supabase-js fake with exact PostgREST range/limit semantics
   over a live table. When `victim` is set, that row is deleted the moment
   the second page is read: it went out in page one, and a member removes
   it before the sweep comes back for the rest. */
function fakeSupabase(count: number, victim: string | null) {
  const state = {
    rows: Array.from({ length: count }, (_, i) => ({ id: uuid(i), status: 'open' })) as Row[],
    reads: 0,
  }
  const supabase = {
    from: (_table: string) => {
      const q: {
        filters: ((r: Row) => boolean)[]
        off: number
        lim: number | null
        select: () => typeof q
        order: () => typeof q
        eq: (c: string, v: unknown) => typeof q
        gt: (c: string, v: unknown) => typeof q
        range: (f: number, t: number) => typeof q
        limit: (n: number) => typeof q
        // deno-lint-ignore no-explicit-any
        then: (ok?: any, bad?: any) => Promise<unknown>
      } = {
        filters: [],
        off: 0,
        lim: null,
        select: () => q,
        order: () => q,
        eq: (c, v) => {
          q.filters.push((r) => String(r[c as keyof Row] ?? '') === String(v))
          return q
        },
        gt: (c, v) => {
          q.filters.push((r) => String(r[c as keyof Row] ?? '') > String(v))
          return q
        },
        range: (f, t) => {
          q.off = f
          q.lim = t - f + 1
          return q
        },
        limit: (n) => {
          q.lim = n
          q.off = 0
          return q
        },
        then: (ok, bad) => {
          state.reads += 1
          if (state.reads === 2 && victim !== null) {
            state.rows = state.rows.filter((r) => r.id !== victim)
          }
          let rows = state.rows.filter((r) => q.filters.every((f) => f(r)))
          rows = [...rows].sort((a, b) => (a.id < b.id ? -1 : a.id > b.id ? 1 : 0))
          if (q.lim !== null) rows = rows.slice(q.off, q.off + q.lim)
          return Promise.resolve({ data: rows, error: null }).then(ok, bad)
        },
      }
      return q
    },
  }
  return { supabase, state }
}

describe('fetchAll paging', () => {
  it('a row deleted mid-scan does not hide the rows behind it', async () => {
    const victim = uuid(0)
    const last = uuid(1000)
    const { supabase } = fakeSupabase(1001, victim)
    // deno-lint-ignore no-explicit-any
    const out = await fetchAll<Row>(supabase as any, 'employees', 'id, status', null)
    expect(out.some((r) => r.id === last)).toBe(true)
  })

  it('a quiet table is read in full', async () => {
    const { supabase } = fakeSupabase(1001, null)
    // deno-lint-ignore no-explicit-any
    const out = await fetchAll<Row>(supabase as any, 'employees', 'id, status', null)
    expect(out.length).toBe(1001)
  })
})
