import { assert, assertEquals } from '@std/assert'
import { deskHarness } from '../_shared/testing/fakeDb.ts'
import { handle, PRESS_DESK_REQUEST_LIMIT } from './router.ts'

const SECRET = 'test-sweep-secret'

function sweepHarness() {
  const h = deskHarness({ PRESS_SWEEP_SECRET: SECRET })
  h.db.rpcs['press_acquire_lock'] = () => true
  h.db.rpcs['press_release_lock'] = () => ({})
  h.db.rpcs['press_orgs_due_for_purge'] = () => []
  return h
}

function request(body: string, headers: Record<string, string> = {}) {
  return new Request('https://fn.example/press-desk', {
    method: 'POST',
    headers: {
      'content-type': 'application/json',
      'x-press-sweep-secret': SECRET,
      ...headers,
    },
    body,
  })
}

function exactEnvelope(): string {
  const base = JSON.stringify({ action: 'run-all', kind: 'feeds', pad: '' })
  const pad = 'x'.repeat(PRESS_DESK_REQUEST_LIMIT - base.length)
  return base.replace('"pad":""', `"pad":"${pad}"`)
}

function lockCalls(h: ReturnType<typeof sweepHarness>): number {
  return h.db.rpcCalls.filter((c) => c.fn === 'press_acquire_lock').length
}

Deno.test('press-desk: a declared over-limit request envelope is refused before sweep dispatch', async () => {
  const h = sweepHarness()
  const res = await handle(
    request('{}', { 'content-length': String(PRESS_DESK_REQUEST_LIMIT + 1) }),
    h.deps,
  )
  assertEquals(res.status, 413)
  assertEquals(await res.json(), { error: 'request_too_large' })
  assertEquals(lockCalls(h), 0)
})

Deno.test('press-desk: a valid envelope exactly at the transport ceiling still runs', async () => {
  const body = exactEnvelope()
  assertEquals(body.length, PRESS_DESK_REQUEST_LIMIT)
  const h = sweepHarness()
  const res = await handle(request(body), h.deps)
  assertEquals(res.status, 200)
  assert(lockCalls(h) > 0)
})

Deno.test('press-desk: a false small length cannot stream past the request ceiling', async () => {
  const h = sweepHarness()
  const res = await handle(request(`${exactEnvelope()} `, { 'content-length': '4' }), h.deps)
  assertEquals(res.status, 413)
  assertEquals(await res.json(), { error: 'request_too_large' })
  assertEquals(lockCalls(h), 0)
})

Deno.test('press-desk: malformed and non-object JSON stay on bad-input validation', async () => {
  for (const body of ['not json', 'null', '[]']) {
    const h = sweepHarness()
    const res = await handle(request(body), h.deps)
    assertEquals(res.status, 400)
    assertEquals(await res.json(), { error: 'bad_json' })
    assertEquals(lockCalls(h), 0)
  }
})
