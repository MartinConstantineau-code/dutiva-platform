import { assertEquals } from 'jsr:@std/assert'
import { miraChatHandler } from './handler.ts'

const TRUSTED_ID = '11111111-1111-4111-8111-111111111111'

function memberQuery() {
  const q = Object.assign(Promise.resolve({ data: null, error: null }), {
    select: () => q,
    eq: () => q,
    maybeSingle: () =>
      Promise.resolve({
        data: { user_id: 'member-1', cloud_ai_consent_at: null, timezone: 'America/Toronto' },
        error: null,
      }),
  })
  return q
}

Deno.test(
  'voice_permit: trusted id only, server-chosen voice and no caller text or safety input',
  async () => {
    const prior = ['MIRA_VOICE_URL', 'MIRA_VOICE_KEY', 'MIRA_VOICE_ID', 'MIRA_VOICE_LANGS'].map(
      (k) => [k, Deno.env.get(k)],
    )
    Deno.env.set('MIRA_VOICE_URL', 'https://voice.dutiva.ca')
    Deno.env.set('MIRA_VOICE_KEY', 'server-only')
    Deno.env.set('MIRA_VOICE_ID', 'june@1')
    Deno.env.set('MIRA_VOICE_LANGS', 'en')
    const rpcCalls: Array<{ name: string; args: Record<string, unknown> }> = []
    const db = {
      from: () => memberQuery(),
      rpc: (name: string, args: Record<string, unknown>) => {
        rpcCalls.push({ name, args })
        if (name === 'mira_ai_access' || name === 'rate_take')
          return Promise.resolve({ data: true, error: null })
        if (name === 'portal_voice_issue_permit') {
          return Promise.resolve({ data: '22222222-2222-4222-8222-222222222222', error: null })
        }
        return Promise.resolve({ data: null, error: null })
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
          headers: { 'content-type': 'application/json', authorization: 'Bearer test' },
          body: JSON.stringify({
            kind: 'voice_permit',
            trustedTextId: TRUSTED_ID,
            route: 'parts',
            lang: 'en',
            // Deliberately hostile caller-controlled fields: they must not
            // reach the RPC or alter the trusted server-side classification.
            text: 'caller altered text',
            safety: 'non_safety',
            voice: 'vera@9',
          }),
        }),
        makeClient as never,
      )
      assertEquals(res.status, 200)
      const body = await res.json()
      assertEquals(body.permitId, '22222222-2222-4222-8222-222222222222')
      assertEquals(body.route, 'parts')
      assertEquals(body.voice, 'june@1')
      const issue = rpcCalls.find((c) => c.name === 'portal_voice_issue_permit')
      if (!issue) throw new Error('issue RPC missing')
      assertEquals(issue.args.p_user_id, 'member-1')
      assertEquals(issue.args.p_trusted_text_id, TRUSTED_ID)
      assertEquals(issue.args.p_route, 'parts')
      assertEquals(issue.args.p_voice, 'june@1')
      assertEquals(issue.args.p_lang, 'en')
      assertEquals(
        issue.args.p_provider_revision,
        'e870710661913eb28d82a833e4ee2fd52d6aa88e71213ad7c2658a2a938b7808',
      )
      assertEquals(issue.args.p_ttl_seconds, 150)
      assertEquals(body.expiresInSeconds, 150)
      assertEquals('p_text' in issue.args, false)
      assertEquals('p_trusted_non_safety' in issue.args, false)
    } finally {
      for (const [k, v] of prior) {
        if (v === undefined) Deno.env.delete(String(k))
        else Deno.env.set(String(k), String(v))
      }
    }
  },
)

Deno.test('voice_permit: an unconfigured provider fails closed before issuance', async () => {
  const prior = Deno.env.get('MIRA_VOICE_URL')
  Deno.env.delete('MIRA_VOICE_URL')
  let issued = 0
  const db = {
    from: () => memberQuery(),
    rpc: (name: string) => {
      if (name === 'portal_voice_issue_permit') issued++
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
  try {
    const res = await miraChatHandler(
      new Request('https://functions.example/mira-chat', {
        method: 'POST',
        headers: { 'content-type': 'application/json', authorization: 'Bearer test' },
        body: JSON.stringify({
          kind: 'voice_permit',
          trustedTextId: TRUSTED_ID,
          route: 'parts',
          lang: 'en',
        }),
      }),
      makeClient as never,
    )
    assertEquals(res.status, 503)
    assertEquals(await res.json(), { error: 'cloud_off' })
    assertEquals(issued, 0)
  } finally {
    if (prior !== undefined) Deno.env.set('MIRA_VOICE_URL', prior)
  }
})

Deno.test('voice_permit: an invalid legacy provider URL fails closed before issuance', async () => {
  const prior = ['MIRA_TTS_URL', 'MIRA_TTS_KEY'].map((k) => [k, Deno.env.get(k)])
  Deno.env.set('MIRA_TTS_URL', 'http://tts.example')
  Deno.env.set('MIRA_TTS_KEY', 'server-only')
  let issued = 0
  const db = {
    from: () => memberQuery(),
    rpc: (name: string) => {
      if (name === 'portal_voice_issue_permit') issued++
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
  try {
    const res = await miraChatHandler(
      new Request('https://functions.example/mira-chat', {
        method: 'POST',
        headers: { 'content-type': 'application/json', authorization: 'Bearer test' },
        body: JSON.stringify({
          kind: 'voice_permit',
          trustedTextId: TRUSTED_ID,
          route: 'legacy',
          lang: 'en',
        }),
      }),
      makeClient as never,
    )
    assertEquals(res.status, 503)
    assertEquals(await res.json(), { error: 'cloud_off' })
    assertEquals(issued, 0)
  } finally {
    for (const [k, v] of prior) {
      if (v === undefined) Deno.env.delete(String(k))
      else Deno.env.set(String(k), String(v))
    }
  }
})
