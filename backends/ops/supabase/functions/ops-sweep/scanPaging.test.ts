import { assertEquals } from '@std/assert'
import { FakeDb, opsHarness, ORG } from '../_shared/testing/fakeDb.ts'
import { scan } from './sweep.ts'
import { handle } from './router.ts'

const uuid = (i: number) => `00000000-0000-4000-8000-${String(i).padStart(12, '0')}`

function seedOrganizations(db: FakeDb, n: number) {
  const rows = []
  for (let i = 0; i < n; i++) rows.push({ id: uuid(i), default_locale: 'en' })
  db.tables.organizations = rows
  return rows
}

/* A query wrapper that deletes `victimId` the moment the scan's second page
   is read: the row went out in page one, and a member removes it before the
   sweep comes back for the rest. */
function deletingOnSecondRead(db: FakeDb, victimId: string, build: () => unknown) {
  let reads = 0
  return () => {
    // deno-lint-ignore no-explicit-any
    const q: any = build()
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
              db.tables.organizations = db.tables.organizations.filter((r) => r.id !== victimId)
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
}

Deno.test('scan: a row deleted mid-scan does not hide the rows behind it', async () => {
  const db = new FakeDb()
  const rows = seedOrganizations(db, 1001)
  const victim = rows[0]
  const last = rows[1000]
  const build = deletingOnSecondRead(
    db,
    victim.id as string,
    () => db.from('organizations').select('id, default_locale'),
  )
  // deno-lint-ignore no-explicit-any
  const out = await scan(build as any, 'organizations')
  assertEquals(
    out.some((r) => r.id === last.id),
    true,
    'the row past the page boundary is still scanned',
  )
})

Deno.test('scan: a quiet table is read in full', async () => {
  const db = new FakeDb()
  seedOrganizations(db, 1001)
  // deno-lint-ignore no-explicit-any
  const build = () => db.from('organizations').select('id, default_locale') as any
  const out = await scan(build, 'organizations')
  assertEquals(out.length, 1001)
})

const SECRET = 's3cret'

function pagingHarness() {
  const h = opsHarness({ OPS_SWEEP_SECRET: SECRET })
  let holder: string | null = null
  h.db.rpcs['ops_acquire_lock'] = (a) => {
    if (holder && holder !== a.p_instance) return false
    holder = String(a.p_instance)
    return true
  }
  h.db.rpcs['ops_release_lock'] = (a) => {
    if (holder === a.p_instance) holder = null
    return null
  }
  h.db.rpcs['ops_orgs_due_for_purge'] = () => []
  h.db.rpcs['ops_purge_org'] = () => ({ error: 'not_due' })
  return h
}

Deno.test('sweep: a reminders scan paging past one thousand rows completes ok', async () => {
  const h = pagingHarness()
  h.db.seed('tasks', {
    organization_id: ORG,
    title: 'Pay rent',
    status: 'open',
    due_at: '2026-11-24T09:00:00.000Z',
    assignee_member_id: h.people.member.memberId,
  })
  for (let i = 0; i < 1001; i++) {
    h.db.seed('notifications', {
      organization_id: ORG,
      member_id: h.people.member.memberId,
      kind: 'task_due',
      dedupe_key: `old:${i}`,
      title_en: 'old',
      title_fr: 'ancien',
      created_at: '2026-11-22T00:00:00.000Z',
    })
  }
  const res = await handle(
    new Request('https://fn.example/ops-sweep', {
      method: 'POST',
      headers: { 'content-type': 'application/json', 'x-ops-sweep-secret': SECRET },
      body: JSON.stringify({ action: 'run-all' }),
    }),
    h.deps,
  )
  assertEquals(res.status, 200)
  const body = await res.json()
  assertEquals(body.status, 'ok')
})
