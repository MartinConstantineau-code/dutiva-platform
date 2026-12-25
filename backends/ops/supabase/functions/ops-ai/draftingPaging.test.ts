import { assertEquals } from '@std/assert'
import { opsHarness, ORG, post, type Row } from '../_shared/testing/fakeDb.ts'
import { handle } from './router.ts'

/* summary finance_commitments paging: a commitment deleted after its page
   was read must not hide the rows behind it. The fake's query chain is
   proxied so the deletion lands exactly when the scan comes back for its
   second page. */
Deno.test('summary: a commitment deleted mid-scan does not hide the rows behind it', async () => {
  const h = opsHarness()
  const seeded = h.db.seed(
    'finance_commitments',
    ...Array.from({ length: 1001 }, () => ({
      organization_id: ORG,
      committed: '1.00',
      called: '0.00',
      currency: 'CAD',
    })),
  )
  const victim = String(seeded[0].id)
  let reads = 0
  const origFrom = h.db.from.bind(h.db) // deno-lint-ignore no-explicit-any
  ;(h.db as any).from = (table: string, as: string | null = null) => {
    // deno-lint-ignore no-explicit-any
    const q: any = origFrom(table, as)
    if (table !== 'finance_commitments') return q
    // deno-lint-ignore no-explicit-any
    const proxy: any = new Proxy(q, {
      get(target, prop) {
        if (prop === 'then') {
          // deno-lint-ignore no-explicit-any
          const original = (target as any).then.bind(target)
          // deno-lint-ignore no-explicit-any
          return (ok?: any, bad?: any) => {
            reads += 1
            if (reads === 2) {
              h.db.tables.finance_commitments = h.db.tables.finance_commitments.filter((r) =>
                r.id !== victim
              )
            }
            return original(ok, bad)
          }
        }
        const v = target[prop]
        if (typeof v !== 'function') return v
        // deno-lint-ignore no-explicit-any
        return (...args: any[]) => {
          const out = v.apply(target, args)
          return out === target ? proxy : out
        }
      },
    })
    return proxy
  }
  h.model.reply(JSON.stringify({ intro: 'x' }))
  const res = await handle(
    post({ kind: 'summary', scope: 'finance', org_id: ORG }, 'jwt-owner'),
    h.deps,
  )
  assertEquals(res.status, 200)
  const body = await res.json()
  assertEquals(((body.stats as Row).finance as Row).commitments, 1001)
})
