import { assertEquals } from '@std/assert'
import { opsHarness, ORG } from '../_shared/testing/fakeDb.ts'
import { handle, OPS_AI_REQUEST_LIMIT } from './router.ts'

function request(body: string, headers: Record<string, string> = {}) {
  return new Request('https://fn.example/ops-ai', {
    method: 'POST',
    headers: {
      'content-type': 'application/json',
      authorization: 'Bearer jwt-member',
      ...headers,
    },
    body,
  })
}

function exactEnvelope(): string {
  const base = JSON.stringify({ kind: 'tools', org_id: ORG, pad: '' })
  const pad = 'x'.repeat(OPS_AI_REQUEST_LIMIT - base.length)
  return base.replace('"pad":""', `"pad":"${pad}"`)
}

Deno.test('ops-ai: a declared over-limit request envelope is refused before authentication or work', async () => {
  const h = opsHarness()
  const res = await handle(
    request('{}', { 'content-length': String(OPS_AI_REQUEST_LIMIT + 1) }),
    h.deps,
  )
  assertEquals(res.status, 413)
  assertEquals(await res.json(), { error: 'request_too_large' })
  assertEquals(h.db.writes.length, 0)
  assertEquals(h.model.calls.length, 0)
})

Deno.test('ops-ai: a valid envelope exactly at the transport ceiling still runs', async () => {
  const body = exactEnvelope()
  assertEquals(body.length, OPS_AI_REQUEST_LIMIT)
  const h = opsHarness()
  const res = await handle(request(body), h.deps)
  assertEquals(res.status, 200)
  assertEquals((await res.json()).role, 'member')
})

Deno.test('ops-ai: a false small length cannot stream past the request ceiling', async () => {
  const h = opsHarness()
  const res = await handle(request(`${exactEnvelope()} `, { 'content-length': '4' }), h.deps)
  assertEquals(res.status, 413)
  assertEquals(await res.json(), { error: 'request_too_large' })
  assertEquals(h.db.writes.length, 0)
  assertEquals(h.model.calls.length, 0)
})

Deno.test('ops-ai: malformed and non-object JSON stay on bad-input validation', async () => {
  for (const body of ['not json', 'null', '[]']) {
    const h = opsHarness()
    const res = await handle(request(body), h.deps)
    assertEquals(res.status, 400)
    assertEquals(await res.json(), { error: 'bad_json' })
    assertEquals(h.model.calls.length, 0)
  }
})
