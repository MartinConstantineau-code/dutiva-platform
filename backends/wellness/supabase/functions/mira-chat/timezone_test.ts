import { assert, assertEquals } from 'jsr:@std/assert'
import { miraChatHandler } from './handler.ts'
import { dayKeyAt, dayKeyIn } from './day.ts'

class Query implements PromiseLike<{ data: unknown[]; error: null }> {
  constructor(
    private readonly table: string,
    private readonly rows: unknown[],
    private readonly member: Record<string, unknown>,
    private readonly inserts: Record<string, unknown>[],
  ) {}

  select() { return this }
  eq() { return this }
  neq() { return this }
  is() { return this }
  not() { return this }
  gte() { return this }
  in() { return this }
  order() { return this }
  limit() { return this }
  insert(row: Record<string, unknown>) {
    if (this.table === 'portal_ai_telemetry') this.inserts.push(row)
    return Promise.resolve({ data: null, error: null })
  }
  maybeSingle() {
    return Promise.resolve({
      data: this.table === 'portal_members' ? this.member : null,
      error: null,
    })
  }
  single() {
    return Promise.resolve({ data: null, error: null })
  }
  then<TResult1 = { data: unknown[]; error: null }, TResult2 = never>(
    onfulfilled?: ((value: { data: unknown[]; error: null }) => TResult1 | PromiseLike<TResult1>) | null,
    onrejected?: ((reason: unknown) => TResult2 | PromiseLike<TResult2>) | null,
  ): PromiseLike<TResult1 | TResult2> {
    return Promise.resolve({ data: this.rows, error: null }).then(onfulfilled, onrejected)
  }
}

function requestZoneDifferentFrom(stored: string): string {
  const zones = [
    'Pacific/Kiritimati',
    'Pacific/Auckland',
    'Australia/Sydney',
    'America/Vancouver',
    'America/Halifax',
    'Pacific/Honolulu',
    'America/Argentina/Buenos_Aires',
  ]
  const storedDay = dayKeyIn(stored)
  const found = zones.find((zone) => dayKeyIn(zone) !== storedDay)
  if (!found) throw new Error('test could not find differing calendar zones')
  return found
}

Deno.test('mira-chat uses the device calendar zone carried by the request for member dates', async () => {
  const storedZone = 'America/Toronto'
  const deviceZone = requestZoneDifferentFrom(storedZone)
  const deviceDay = dayKeyIn(deviceZone)
  const storedDay = dayKeyIn(storedZone)
  const providerRequests: Record<string, unknown>[] = []

  const provider = Deno.serve({ hostname: '127.0.0.1', port: 0 }, async (req) => {
    providerRequests.push(await req.json())
    return new Response(
      JSON.stringify({ choices: [{ message: { content: 'A quiet hello.' } }] }),
      { headers: { 'content-type': 'application/json' } },
    )
  })
  const port = provider.addr.transport === 'tcp' ? provider.addr.port : 0
  const endpoint = `http://127.0.0.1:${port}`
  const member = {
    user_id: 'member-1',
    cloud_ai_consent_at: null,
    timezone: storedZone,
    display_name: 'Member',
    locale: 'en',
    focus: null,
    journey_mood_chart: true,
    journey_milestones: true,
    journey_journal: true,
    journey_patterns: true,
  }
  const telemetry: Record<string, unknown>[] = []
  const db = {
    from(table: string) {
      const rows = table === 'portal_ai_routes'
        ? [{ rung: 1, provider_id: 'provider-1', requires_consent: false }]
        : table === 'portal_ai_providers'
          ? [{
              id: 'provider-1',
              kind: 'openai',
              endpoint,
              model: 'fixture',
              api_key_env: null,
              secret_key_env: null,
              cf_id_env: null,
              cf_secret_env: null,
            }]
          : []
      return new Query(table, rows, member, telemetry)
    },
    rpc(name: string) {
      return Promise.resolve({
        data: name === 'mira_ai_access' || name === 'rate_take'
          ? true
          : name === 'portal_voice_record_trusted_text'
            ? 'trusted-text-id'
            : null,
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
  const makeClient = () => (++clients === 1 ? anon : db)

  try {
    const res = await miraChatHandler(
      new Request('https://functions.example/mira-chat', {
        method: 'POST',
        headers: {
          'content-type': 'application/json',
          authorization: 'Bearer test',
        },
        body: JSON.stringify({ kind: 'greeting', lang: 'en', timeZone: deviceZone }),
      }),
      makeClient as never,
    )
    assertEquals(res.status, 200)
    assertEquals(providerRequests.length, 1)
    const messages = providerRequests[0].messages as { content?: string }[]
    const prompt = String(messages.at(-1)?.content ?? '')
    assert(
      prompt.includes(`TODAY (member's calendar): ${deviceDay}`),
      `expected device day ${deviceDay} in prompt, got: ${prompt}`,
    )
    assert(
      !prompt.includes(`TODAY (member's calendar): ${storedDay}`),
      `stored-zone day ${storedDay} must not replace the device day in the prompt: ${prompt}`,
    )
  } finally {
    await provider.shutdown()
  }
})

Deno.test('mira-chat rejects a malformed device calendar zone before context or a provider', async () => {
  const member = {
    user_id: 'member-1',
    cloud_ai_consent_at: null,
    timezone: 'America/Toronto',
  }
  const telemetry: Record<string, unknown>[] = []
  const db = {
    from(table: string) {
      return new Query(table, [], member, telemetry)
    },
    rpc(name: string) {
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
  const makeClient = () => (++clients === 1 ? anon : db)
  const originalFetch = globalThis.fetch
  let outbound = 0
  globalThis.fetch = ((...args: Parameters<typeof fetch>) => {
    outbound += 1
    return originalFetch(...args)
  }) as typeof fetch
  try {
    const res = await miraChatHandler(
      new Request('https://functions.example/mira-chat', {
        method: 'POST',
        headers: {
          'content-type': 'application/json',
          authorization: 'Bearer test',
        },
        body: JSON.stringify({ kind: 'greeting', lang: 'en', timeZone: '+05:30' }),
      }),
      makeClient as never,
    )
    assertEquals(res.status, 400)
    assertEquals(await res.json(), { error: 'invalid_timezone' })
    assertEquals(outbound, 0)
  } finally {
    globalThis.fetch = originalFetch
  }
})

Deno.test('dayKeyIn subtracts calendar days across daylight-saving transitions', () => {
  // 2026-03-09T04:30Z is 00:30 EDT on 9 March in Toronto. Yesterday is
  // 8 March even though subtracting 24 elapsed hours lands on 7 March.
  assertEquals(dayKeyIn('America/Toronto', 1, new Date('2026-03-09T04:30:00Z')), '2026-03-08')
  assertEquals(dayKeyIn('America/Toronto', 13, new Date('2026-03-09T04:30:00Z')), '2026-02-24')
})

Deno.test('dayKeyAt follows historical IANA rules for a stored instant', () => {
  assertEquals(dayKeyAt('2026-03-08T04:30:00Z', 'America/Toronto'), '2026-03-07')
  assertEquals(dayKeyAt('2026-01-01T12:30:00Z', 'Pacific/Kiritimati'), '2026-01-02')
  assertEquals(dayKeyAt('2026-01-01T12:30:00Z', 'Pacific/Pago_Pago'), '2026-01-01')
  assertEquals(dayKeyAt('malformed', 'America/Toronto'), 'malformed')
})
