import { assertEquals } from 'jsr:@std/assert'
import { miraChatHandler } from './handler.ts'

function query(table: string) {
  const rows =
    table === 'portal_ai_routes'
      ? [{ rung: 1, provider_id: 'provider-off', requires_consent: false }]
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

Deno.test(
  'mira-chat: no enabled provider answers cloud_off before any outbound request',
  async () => {
    const db = {
      from: (table: string) => query(table),
      rpc: (name: string) =>
        Promise.resolve({
          data: name === 'mira_ai_access' || name === 'rate_take' ? true : null,
          error: null,
        }),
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
          body: JSON.stringify({ kind: 'greeting', lang: 'en' }),
        }),
        makeClient as never,
      )
      assertEquals(res.status, 503)
      assertEquals(await res.json(), { error: 'cloud_off' })
      assertEquals(outbound, 0)
    } finally {
      globalThis.fetch = originalFetch
    }
  },
)
