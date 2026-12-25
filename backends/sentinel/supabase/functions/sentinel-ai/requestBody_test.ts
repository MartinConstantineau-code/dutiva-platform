import { assertEquals } from '@std/assert'
import { estateHarness, ORG } from '../_shared/testing/fakeDb.ts'
import { handle, SENTINEL_AI_REQUEST_LIMIT } from './router.ts'

function request(body: string, headers: Record<string, string> = {}) {
  return new Request('https://fn.example/sentinel-ai', {
    method: 'POST',
    headers: {
      'content-type': 'application/json',
      authorization: 'Bearer jwt-ada',
      ...headers,
    },
    body,
  })
}

function exactEnvelope(): string {
  const base = JSON.stringify({
    kind: 'chat',
    organization_id: ORG,
    text: 'I want to kill myself',
    lang: 'en',
    pad: '',
  })
  const pad = 'x'.repeat(SENTINEL_AI_REQUEST_LIMIT - base.length)
  return base.replace('"pad":""', `"pad":"${pad}"`)
}

Deno.test('sentinel-ai: a declared over-limit request envelope is refused before authentication or a model call', async () => {
  const h = estateHarness()
  const res = await handle(
    request('{}', { 'content-length': String(SENTINEL_AI_REQUEST_LIMIT + 1) }),
    h.deps,
  )
  assertEquals(res.status, 413)
  assertEquals(await res.json(), { error: 'request_too_large' })
  assertEquals(h.model.calls.length, 0)
})

Deno.test('sentinel-ai: a valid envelope exactly at the transport ceiling still runs', async () => {
  const body = exactEnvelope()
  assertEquals(body.length, SENTINEL_AI_REQUEST_LIMIT)
  const h = estateHarness()
  const res = await handle(request(body), h.deps)
  assertEquals(res.status, 200)
  assertEquals((await res.json()).crisis, true)
  assertEquals(h.model.calls.length, 0, 'the fixed crisis path must not use a model')
})

Deno.test('sentinel-ai: a false small length cannot stream past the request ceiling', async () => {
  const h = estateHarness()
  const res = await handle(request(`${exactEnvelope()} `, { 'content-length': '4' }), h.deps)
  assertEquals(res.status, 413)
  assertEquals(await res.json(), { error: 'request_too_large' })
  assertEquals(h.model.calls.length, 0)
})

Deno.test('sentinel-ai: malformed and non-object JSON stay on bad-input validation', async () => {
  for (const body of ['not json', 'null', '[]']) {
    const h = estateHarness()
    const res = await handle(request(body), h.deps)
    assertEquals(res.status, 400)
    assertEquals(await res.json(), { error: 'bad_json' })
    assertEquals(h.model.calls.length, 0)
  }
})
