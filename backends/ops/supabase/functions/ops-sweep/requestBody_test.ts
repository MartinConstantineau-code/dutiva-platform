import { assertEquals } from '@std/assert'
import { opsHarness } from '../_shared/testing/fakeDb.ts'
import { handle, OPS_SWEEP_REQUEST_LIMIT } from './router.ts'

const SECRET = 'test-sweep-secret'

function sweepHarness() {
  const h = opsHarness({ OPS_SWEEP_SECRET: SECRET })
  h.db.rpcs['ops_acquire_lock'] = () => true
  h.db.rpcs['ops_release_lock'] = () => ({})
  h.db.rpcs['ops_orgs_due_for_purge'] = () => []
  return h
}

function request(body: string, headers: Record<string, string> = {}) {
  return new Request('https://fn.example/ops-sweep', {
    method: 'POST',
    headers: {
      'content-type': 'application/json',
      'x-ops-sweep-secret': SECRET,
      ...headers,
    },
    body,
  })
}

function exactEnvelope(): string {
  const base = JSON.stringify({ action: 'run-all', pad: '' })
  const pad = 'x'.repeat(OPS_SWEEP_REQUEST_LIMIT - base.length)
  return base.replace('"pad":""', `"pad":"${pad}"`)
}

function lockCalls(h: ReturnType<typeof sweepHarness>): number {
  return h.db.rpcCalls.filter((c) => c.fn === 'ops_acquire_lock').length
}

Deno.test('ops-sweep: a declared over-limit request envelope is refused before sweep dispatch', async () => {
  const h = sweepHarness()
  const res = await handle(
    request('{}', { 'content-length': String(OPS_SWEEP_REQUEST_LIMIT + 1) }),
    h.deps,
  )
  assertEquals(res.status, 413)
  assertEquals(await res.json(), { error: 'request_too_large' })
  assertEquals(lockCalls(h), 0)
})

Deno.test('ops-sweep: a valid envelope exactly at the transport ceiling still runs', async () => {
  const body = exactEnvelope()
  assertEquals(body.length, OPS_SWEEP_REQUEST_LIMIT)
  const h = sweepHarness()
  const res = await handle(request(body), h.deps)
  assertEquals(res.status, 200)
  assertEquals(lockCalls(h), 1)
})

Deno.test('ops-sweep: a false small length cannot stream past the request ceiling', async () => {
  const h = sweepHarness()
  const res = await handle(request(`${exactEnvelope()} `, { 'content-length': '4' }), h.deps)
  assertEquals(res.status, 413)
  assertEquals(await res.json(), { error: 'request_too_large' })
  assertEquals(lockCalls(h), 0)
})

Deno.test('ops-sweep: malformed and non-object JSON stay on bad-input validation', async () => {
  for (const body of ['not json', 'null', '[]']) {
    const h = sweepHarness()
    const res = await handle(request(body), h.deps)
    assertEquals(res.status, 400)
    assertEquals(await res.json(), { error: 'bad_json' })
    assertEquals(lockCalls(h), 0)
  }
})
