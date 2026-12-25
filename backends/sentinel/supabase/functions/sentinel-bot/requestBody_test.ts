import { assert, assertEquals } from '@std/assert'
import { estateHarness, post } from '../_shared/testing/fakeDb.ts'
import { handle, SENTINEL_BOT_REQUEST_LIMIT } from './router.ts'

const SECRET = 'test-sweep-secret'

function sweepHarness() {
  const h = estateHarness({ SENTINEL_SWEEP_SECRET: SECRET })
  h.db.rpcs['sentinel_acquire_lock'] = () => true
  h.db.rpcs['sentinel_release_lock'] = () => ({})
  return h
}

function request(body: string, headers: Record<string, string> = {}) {
  return new Request('https://fn.example/sentinel-bot', {
    method: 'POST',
    headers: {
      'content-type': 'application/json',
      'x-sentinel-sweep-secret': SECRET,
      ...headers,
    },
    body,
  })
}

function exactEnvelope(): string {
  const base = JSON.stringify({ action: 'run-all', pad: '' })
  const pad = 'x'.repeat(SENTINEL_BOT_REQUEST_LIMIT - base.length)
  return base.replace('"pad":""', `"pad":"${pad}"`)
}

function lockCalls(h: ReturnType<typeof sweepHarness>): number {
  return h.db.rpcCalls.filter((c) => c.fn === 'sentinel_acquire_lock').length
}

Deno.test('sentinel-bot: a declared over-limit request envelope is refused before sweep dispatch', async () => {
  const h = sweepHarness()
  const res = await handle(
    request('{}', { 'content-length': String(SENTINEL_BOT_REQUEST_LIMIT + 1) }),
    h.deps,
  )
  assertEquals(res.status, 413)
  assertEquals(await res.json(), { error: 'request_too_large' })
  assertEquals(lockCalls(h), 0)
})

Deno.test('sentinel-bot: a valid envelope exactly at the transport ceiling still runs', async () => {
  const body = exactEnvelope()
  assertEquals(body.length, SENTINEL_BOT_REQUEST_LIMIT)
  const h = sweepHarness()
  const res = await handle(request(body), h.deps)
  assertEquals(res.status, 200)
  assertEquals((await res.json()).organizations, 1)
  assertEquals(lockCalls(h), 1)
})

Deno.test('sentinel-bot: a false small length cannot stream past the request ceiling', async () => {
  const h = sweepHarness()
  const res = await handle(request(`${exactEnvelope()} `, { 'content-length': '4' }), h.deps)
  assertEquals(res.status, 413)
  assertEquals(await res.json(), { error: 'request_too_large' })
  assertEquals(lockCalls(h), 0)
})

Deno.test('sentinel-bot: malformed and non-object JSON stay on bad-input validation', async () => {
  for (const body of ['not json', 'null', '[]']) {
    const h = sweepHarness()
    const res = await handle(request(body), h.deps)
    assertEquals(res.status, 400)
    assertEquals(await res.json(), { error: 'bad_json' })
    assertEquals(lockCalls(h), 0)
  }
})

Deno.test('sentinel-bot: ordinary small unauthorized input still reaches sweep-secret validation', async () => {
  const h = estateHarness({ SENTINEL_SWEEP_SECRET: SECRET })
  const res = await handle(
    post({ action: 'run-all' }, null, { 'x-sentinel-sweep-secret': 'wrong' }),
    h.deps,
  )
  assertEquals(res.status, 403)
  assert(!(await res.text()).includes('request_too_large'))
})
