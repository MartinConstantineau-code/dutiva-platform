import { assertEquals } from 'jsr:@std/assert'
import { portalEmbedHandler } from './handler.ts'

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
  }) as unknown as Record<string, unknown>
  return q
}

Deno.test(
  'portal-embed: no enabled provider answers cloud_off before any outbound request',
  async () => {
    const db = {
      from: (table: string) => query(table),
      rpc: () => Promise.resolve({ data: null, error: null }),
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
      const res = await portalEmbedHandler(
        new Request('https://functions.example/portal-embed', {
          method: 'POST',
          headers: {
            'content-type': 'application/json',
            authorization: 'Bearer test',
          },
          body: JSON.stringify({
            action: 'index',
            source_table: 'portal_checkins',
            source_id: 'checkin-1',
          }),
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
