import { assert, assertEquals, assertStringIncludes } from '@std/assert'
import { CACHE_FOUND, handle, type NewsroomEnv, parseRoute } from './handler.ts'

const BASE = 'https://press.dutiva.ca'
const ORG = { name: 'Érable & Cie', slug: 'erable-cie', newsroom_email: 'press@erable.example' }
const ASSET = {
  kind: 'logo',
  title: 'Logo',
  body_en: '',
  body_fr: '',
  storage_key:
    '00000000-0000-4000-8000-000000000001/00000000-0000-4000-8000-0000000000a1/00000000-0000-4000-8000-0000000000f1',
}
const LAUNCH = {
  slug: 'launch',
  title_en: 'We launch',
  title_fr: 'Nous lançons',
  body_en: 'Hello.',
  body_fr: 'Bonjour.',
  published_at: '2026-11-20T15:00:00Z',
}

interface Call {
  url: string
  init: RequestInit
}

/** A stand-in for the Press project: what the two functions answer. */
function fakeDb(
  answer: (fn: string, args: Record<string, string>) => unknown | Response = (fn, args) => {
    if (args.p_org !== 'erable-cie') return null
    if (fn === 'press_newsroom') return { org: ORG, releases: [LAUNCH], assets: [ASSET] }
    if (fn === 'press_newsroom_release') {
      return args.p_slug === 'launch' ? { org: ORG, release: LAUNCH } : null
    }
    return new Response('{}', { status: 404 })
  },
): { env: NewsroomEnv; calls: Call[] } {
  const calls: Call[] = []
  const f = (input: string | URL | Request, init?: RequestInit): Promise<Response> => {
    const url = String(input)
    calls.push({ url, init: init ?? {} })
    const fn = url.split('/rest/v1/rpc/')[1]
    const out = answer(fn, JSON.parse(String(init?.body ?? '{}')))
    if (out instanceof Response) return Promise.resolve(out)
    return Promise.resolve(
      new Response(JSON.stringify(out), { headers: { 'Content-Type': 'application/json' } }),
    )
  }
  return {
    env: {
      supabaseUrl: 'https://press-project.supabase.co/',
      anonKey: 'anon-public-key',
      fetch: f as typeof fetch,
    },
    calls,
  }
}

const get = (path: string, method = 'GET') => new Request(BASE + path, { method })

function assertSecurityHeaders(res: Response) {
  assertEquals(
    res.headers.get('Content-Security-Policy'),
    "default-src 'none'; style-src 'unsafe-inline'; img-src 'self' https:; base-uri 'none'; form-action 'none'; frame-ancestors 'none'",
  )
  assertEquals(res.headers.get('X-Content-Type-Options'), 'nosniff')
  assertEquals(res.headers.get('Referrer-Policy'), 'strict-origin-when-cross-origin')
  assertEquals(res.headers.get('Set-Cookie'), null)
}

Deno.test('routes: the four shapes and the rewrite target', () => {
  const r = (p: string) => parseRoute(new URL(BASE + p))
  assertEquals(r('/newsroom/erable-cie'), { kind: 'index', lang: 'en', org: 'erable-cie' })
  assertEquals(r('/newsroom/erable-cie/'), { kind: 'index', lang: 'en', org: 'erable-cie' })
  assertEquals(r('/newsroom/erable-cie/launch'), {
    kind: 'release',
    lang: 'en',
    org: 'erable-cie',
    release: 'launch',
  })
  assertEquals(r('/fr/salle-de-presse/erable-cie'), {
    kind: 'index',
    lang: 'fr',
    org: 'erable-cie',
  })
  assertEquals(r('/fr/salle-de-presse/erable-cie/launch'), {
    kind: 'release',
    lang: 'fr',
    org: 'erable-cie',
    release: 'launch',
  })
  assertEquals(r('/api/newsroom?lang=fr&org=erable-cie&release=launch'), {
    kind: 'release',
    lang: 'fr',
    org: 'erable-cie',
    release: 'launch',
  })
  assertEquals(r('/api/newsroom?lang=en&org=erable-cie'), {
    kind: 'index',
    lang: 'en',
    org: 'erable-cie',
  })
  for (
    const bad of [
      '/newsroom',
      '/newsroom/',
      '/newsroom/Erable',
      '/newsroom/erable_cie',
      '/newsroom/%3Cscript%3E',
      '/newsroom/erable-cie/launch/more',
      '/newsroom/' + 'a'.repeat(81),
      '/newsroom/erable-cie/' + 'a'.repeat(81),
      '/fr/newsroom/erable-cie',
      '/salle-de-presse/erable-cie',
      '/api/newsroom?lang=de&org=erable-cie',
      '/api/newsroom?lang=en',
      '/api/newsroom?lang=en&org=erable-cie&release=..%2F',
      '/',
    ]
  ) {
    assertEquals(r(bad), null, bad)
  }
  assert(r('/newsroom/' + 'a'.repeat(80)))
})

Deno.test('a found index: 200, HTML, cache, security headers, the anon read', async () => {
  const { env, calls } = fakeDb()
  const res = await handle(get('/newsroom/erable-cie'), env)
  assertEquals(res.status, 200)
  assertEquals(res.headers.get('Content-Type'), 'text/html; charset=utf-8')
  assertEquals(res.headers.get('Cache-Control'), CACHE_FOUND)
  assertEquals(CACHE_FOUND, 'no-store')
  assertSecurityHeaders(res)
  const body = await res.text()
  assertStringIncludes(body, '<html lang="en-CA">')
  assertStringIncludes(body, 'We launch')
  assertStringIncludes(
    body,
    'https://press-project.supabase.co/functions/v1/press-file?key=00000000-0000-4000-8000-000000000001%2F00000000-0000-4000-8000-0000000000a1%2F00000000-0000-4000-8000-0000000000f1',
  )
  assertEquals(calls.length, 1)
  assertEquals(calls[0].url, 'https://press-project.supabase.co/rest/v1/rpc/press_newsroom')
  assertEquals(calls[0].init.method, 'POST')
  assertEquals(JSON.parse(String(calls[0].init.body)), { p_org: 'erable-cie' })
  const h = new Headers(calls[0].init.headers)
  assertEquals(h.get('apikey'), 'anon-public-key')
  assertEquals(h.get('Authorization'), 'Bearer anon-public-key')
})

Deno.test('EN and FR routes render their own language', async () => {
  const { env, calls } = fakeDb()
  const en = await (await handle(get('/newsroom/erable-cie/launch'), env)).text()
  const fr = await (await handle(get('/fr/salle-de-presse/erable-cie/launch'), env)).text()
  assertStringIncludes(en, '<h1>We launch</h1>')
  assertStringIncludes(fr, '<h1>Nous lançons</h1>')
  assertStringIncludes(fr, '<html lang="fr-CA">')
  assertEquals(calls.map((c) => JSON.parse(String(c.init.body))), [
    { p_org: 'erable-cie', p_slug: 'launch' },
    { p_org: 'erable-cie', p_slug: 'launch' },
  ])
  // The rewrite target answers the same page.
  const viaRewrite =
    await (await handle(get('/api/newsroom?lang=fr&org=erable-cie&release=launch'), env)).text()
  assertEquals(viaRewrite, fr)
})

Deno.test('unknown org and unpublished release are the same 404', async () => {
  const { env } = fakeDb()
  const unknownOrg = await handle(get('/newsroom/nobody'), env)
  const unknownOrgRelease = await handle(get('/newsroom/nobody/launch'), env)
  const unpublished = await handle(get('/newsroom/erable-cie/internal-one'), env)
  const neverWas = await handle(get('/newsroom/erable-cie/never-was'), env)
  const bodies = await Promise.all(
    [unknownOrg, unknownOrgRelease, unpublished, neverWas].map((r) => r.text()),
  )
  for (const res of [unknownOrg, unknownOrgRelease, unpublished, neverWas]) {
    assertEquals(res.status, 404)
    assertEquals(res.headers.get('Content-Type'), 'text/html; charset=utf-8')
    assertSecurityHeaders(res)
  }
  assertEquals(new Set(bodies).size, 1)
  assertStringIncludes(bodies[0], 'Nothing is published at this address.')
  assertStringIncludes(bodies[0], '<meta name="robots" content="noindex">')
  assertEquals([...unknownOrg.headers.entries()], [...unpublished.headers.entries()])
  const fr = await handle(get('/fr/salle-de-presse/erable-cie/internal-one'), env)
  assertEquals(fr.status, 404)
  assertStringIncludes(await fr.text(), 'Rien n’est publié à cette adresse.')
})

Deno.test('a bad slug is a 404 before any read', async () => {
  const { env, calls } = fakeDb()
  for (
    const p of [
      '/newsroom/BAD',
      '/newsroom/a%20b',
      '/fr/salle-de-presse/x/y/z',
      '/newsroom/erable-cie/' + 'a'.repeat(81),
    ]
  ) {
    const res = await handle(get(p), env)
    assertEquals(res.status, 404, p)
    assertSecurityHeaders(res)
  }
  const notFound = await (await handle(get('/newsroom/nobody'), env)).text()
  calls.length = 0
  const bad = await (await handle(get('/newsroom/BAD'), env)).text()
  assertEquals(calls.length, 0)
  assertEquals(bad, notFound)
})

Deno.test('only GET and HEAD', async () => {
  const { env, calls } = fakeDb()
  for (const m of ['POST', 'PUT', 'PATCH', 'DELETE', 'OPTIONS']) {
    const res = await handle(get('/newsroom/erable-cie', m), env)
    assertEquals(res.status, 405, m)
    assertEquals(res.headers.get('Allow'), 'GET, HEAD')
    assertSecurityHeaders(res)
  }
  assertEquals(calls.length, 0)
  const head = await handle(get('/newsroom/erable-cie', 'HEAD'), env)
  assertEquals(head.status, 200)
  assertEquals(head.headers.get('Content-Type'), 'text/html; charset=utf-8')
  assertEquals(head.body, null)
})

Deno.test('a failed or malformed read is a 502, never a page or a 404', async () => {
  const down = fakeDb(() => new Response('{"message":"boom"}', { status: 500 }))
  const res = await handle(get('/newsroom/erable-cie'), down.env)
  assertEquals(res.status, 502)
  assertEquals(res.headers.get('Cache-Control'), 'no-store')
  assertSecurityHeaders(res)
  const text = await res.text()
  assert(!text.includes('boom'))

  const odd = fakeDb(() => ({ org: ORG, releases: 'not a list', assets: [] }))
  assertEquals((await handle(get('/newsroom/erable-cie'), odd.env)).status, 502)

  const oversized = fakeDb(() =>
    new Response('x'.repeat(2_000_001), {
      headers: { 'Content-Type': 'application/json' },
    })
  )
  assertEquals((await handle(get('/newsroom/erable-cie'), oversized.env)).status, 502)

  const throwing: NewsroomEnv = {
    ...fakeDb().env,
    fetch: (() => Promise.reject(new TypeError('network'))) as typeof fetch,
  }
  assertEquals((await handle(get('/newsroom/erable-cie'), throwing)).status, 502)
})

Deno.test('unconfigured is a 503 and reads nothing', async () => {
  const { env, calls } = fakeDb()
  for (
    const e of [
      { ...env, supabaseUrl: undefined },
      { ...env, anonKey: '' },
      { ...env, supabaseUrl: 'http://press-project.supabase.co' },
    ]
  ) {
    const res = await handle(get('/newsroom/erable-cie'), e)
    assertEquals(res.status, 503)
    assertEquals(res.headers.get('Cache-Control'), 'no-store')
  }
  assertEquals(calls.length, 0)
})
