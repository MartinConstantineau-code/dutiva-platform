import { assert, assertEquals } from 'jsr:@std/assert'
import { MIRA_CHAT_REQUEST_LIMIT, miraChatHandler } from './handler.ts'

function query(table: string, withProvider: boolean) {
  const rows =
    table === 'portal_ai_routes' && withProvider
      ? [{ rung: 1, provider_id: 'provider-1', requires_consent: false }]
      : table === 'portal_ai_providers' && withProvider
        ? [{
            id: 'provider-1',
            kind: 'openai',
            endpoint: 'http://127.0.0.1:9/v1',
            model: 'test',
            api_key_env: null,
            secret_key_env: null,
            cf_id_env: null,
            cf_secret_env: null,
          }]
        : []
  const q = Object.assign(Promise.resolve({ data: rows, error: null }), {
    select: () => q,
    eq: () => q,
    in: () => q,
    order: () => q,
    limit: () => q,
    maybeSingle: () =>
      Promise.resolve({
        data:
          table === 'portal_members'
            ? {
                user_id: 'member-1',
                cloud_ai_consent_at: null,
                timezone: 'America/Toronto',
              }
            : null,
        error: null,
      }),
  }) as unknown as Record<string, unknown>
  return q
}

function harness(withProvider = false) {
  const counts = { rateTake: 0 }
  const db = {
    from: (table: string) => query(table, withProvider),
    rpc: (name: string) => {
      if (name === 'rate_take') counts.rateTake += 1
      return Promise.resolve({
        data: name === 'mira_ai_access' || name === 'rate_take' ? true : null,
        error: null,
      })
    },
  }
  const anon = {
    auth: {
      getUser: () =>
        Promise.resolve({
          data: { user: { id: 'member-1', email: 'member@example.ca' } },
          error: null,
        }),
    },
  }
  let clients = 0
  return {
    counts,
    makeClient: () => (++clients === 1 ? anon : db),
  }
}

function request(body: string, headers: Record<string, string> = {}) {
  return new Request('https://functions.example/mira-chat', {
    method: 'POST',
    headers: {
      'content-type': 'application/json',
      authorization: 'Bearer test',
      ...headers,
    },
    body,
  })
}

function exactEnvelope(): string {
  const base = JSON.stringify({ kind: 'greeting', lang: 'en', pad: '' })
  const pad = 'x'.repeat(MIRA_CHAT_REQUEST_LIMIT - base.length)
  return base.replace('"pad":""', `"pad":"${pad}"`)
}

Deno.test('mira-chat: a declared over-limit request envelope is refused before the turn limiter', async () => {
  const h = harness()
  const res = await miraChatHandler(
    request('{}', { 'content-length': String(MIRA_CHAT_REQUEST_LIMIT + 1) }),
    h.makeClient as never,
  )
  assertEquals(res.status, 413)
  assertEquals(await res.json(), { error: 'request_too_large' })
  assertEquals(h.counts.rateTake, 0)
})

Deno.test('mira-chat: a valid envelope exactly at the transport ceiling still runs', async () => {
  const body = exactEnvelope()
  assertEquals(body.length, MIRA_CHAT_REQUEST_LIMIT)
  const h = harness()
  const res = await miraChatHandler(request(body), h.makeClient as never)
  assertEquals(res.status, 503)
  assertEquals(await res.json(), { error: 'cloud_off' })
  assert(h.counts.rateTake > 0)
})

Deno.test('mira-chat: a false small length cannot stream past the request ceiling', async () => {
  const h = harness()
  const res = await miraChatHandler(
    request(`${exactEnvelope()} `, { 'content-length': '4' }),
    h.makeClient as never,
  )
  assertEquals(res.status, 413)
  assertEquals(await res.json(), { error: 'request_too_large' })
  assertEquals(h.counts.rateTake, 0)
})

Deno.test('mira-chat: malformed and non-object JSON stay on ordinary validation', async () => {
  for (const body of ['not json', 'null', '[]']) {
    const h = harness(true)
    const res = await miraChatHandler(request(body), h.makeClient as never)
    assertEquals(res.status, 400)
    assertEquals(await res.json(), { error: 'threadId and message or images required' })
  }
})
