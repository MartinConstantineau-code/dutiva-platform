import { assert, assertEquals } from 'jsr:@std/assert'
import { executeTool, MIRA_WEB_RESPONSE_LIMIT } from './tools.ts'

const PAGE_URL = 'https://www.canada.ca/en/public-health.html'

function toolContext() {
  return {
    db: {} as never,
    userId: 'user-fixture',
    searchedUrls: new Set<string>(),
    outsideCanada: true,
    timeZone: null,
  }
}

function searchBody(content: string): string {
  return JSON.stringify({ results: [{ title: 'fixture', url: PAGE_URL, content }] })
}

function fetchBody(content: string): string {
  return JSON.stringify({ title: 'fixture', content })
}

async function withWebEndpoint<T>(
  envName: 'MIRA_SEARCH_URL' | 'MIRA_SEARCH_FETCH_URL',
  body: string,
  run: (port: number) => Promise<T>,
): Promise<T> {
  const server = Deno.serve({ hostname: '127.0.0.1', port: 0 }, () =>
    new Response(body, { headers: { 'content-type': 'application/json' } })
  )
  const port = server.addr.transport === 'tcp' ? server.addr.port : 0
  const priorUrl = Deno.env.get(envName)
  const priorKey = Deno.env.get('MIRA_SEARCH_KEY')
  Deno.env.set(envName, `http://127.0.0.1:${port}/`)
  Deno.env.set('MIRA_SEARCH_KEY', 'fixture')
  try {
    return await run(port)
  } finally {
    if (priorUrl === undefined) {
      Deno.env.delete(envName)
    } else {
      Deno.env.set(envName, priorUrl)
    }
    if (priorKey === undefined) {
      Deno.env.delete('MIRA_SEARCH_KEY')
    } else {
      Deno.env.set('MIRA_SEARCH_KEY', priorKey)
    }
    await server.shutdown()
  }
}

async function withCredentialedWebEndpoint<T>(
  envName: 'MIRA_SEARCH_URL' | 'MIRA_SEARCH_FETCH_URL',
  run: () => Promise<T>,
): Promise<{ out: T; hits: number }> {
  let hits = 0
  const server = Deno.serve({ hostname: '127.0.0.1', port: 0 }, () => {
    hits += 1
    return new Response(searchBody('contacted'), { headers: { 'content-type': 'application/json' } })
  })
  const port = server.addr.transport === 'tcp' ? server.addr.port : 0
  const priorUrl = Deno.env.get(envName)
  const priorKey = Deno.env.get('MIRA_SEARCH_KEY')
  Deno.env.set(envName, `http://user@127.0.0.1:${port}/`)
  Deno.env.set('MIRA_SEARCH_KEY', 'fixture')
  try {
    return { out: await run(), hits }
  } finally {
    if (priorUrl === undefined) {
      Deno.env.delete(envName)
    } else {
      Deno.env.set(envName, priorUrl)
    }
    if (priorKey === undefined) {
      Deno.env.delete('MIRA_SEARCH_KEY')
    } else {
      Deno.env.set('MIRA_SEARCH_KEY', priorKey)
    }
    await server.shutdown()
  }
}

Deno.test('mira web search refuses a credentialed endpoint before any upstream call', async () => {
  const { out, hits } = await withCredentialedWebEndpoint('MIRA_SEARCH_URL', () =>
    executeTool('web_search', { query: 'sleep' }, toolContext())
  )
  assertEquals(out.text, 'web search not configured — answer from the curated corpus or stay hedged')
  assertEquals(hits, 0)
})

Deno.test('mira web fetch refuses a credentialed endpoint before any upstream call', async () => {
  const { out, hits } = await withCredentialedWebEndpoint('MIRA_SEARCH_FETCH_URL', () =>
    executeTool('web_fetch', { url: PAGE_URL }, toolContext())
  )
  assertEquals(out.text, 'web fetch not configured')
  assertEquals(hits, 0)
})

Deno.test('mira web search accepts a response exactly at its byte ceiling', async () => {
  const base = searchBody('')
  const padding = MIRA_WEB_RESPONSE_LIMIT - new TextEncoder().encode(base).length
  const content = 'x'.repeat(padding)
  const body = searchBody(content)
  assertEquals(new TextEncoder().encode(body).length, MIRA_WEB_RESPONSE_LIMIT)
  const out = await withWebEndpoint('MIRA_SEARCH_URL', body, () =>
    executeTool('web_search', { query: 'sleep' }, toolContext())
  )
  assert(out.text.startsWith('EXTERNAL SEARCH RESULTS'))
  assert(out.text.includes('x'.repeat(400)))
})

Deno.test('mira web search refuses an over-ceiling response as unavailable', async () => {
  const body = searchBody('x'.repeat(MIRA_WEB_RESPONSE_LIMIT))
  const out = await withWebEndpoint('MIRA_SEARCH_URL', body, () =>
    executeTool('web_search', { query: 'sleep' }, toolContext())
  )
  assertEquals(out.text, 'web search unavailable')
})

Deno.test('mira web fetch accepts a response exactly at its byte ceiling', async () => {
  const base = fetchBody('')
  const padding = MIRA_WEB_RESPONSE_LIMIT - new TextEncoder().encode(base).length
  const content = 'x'.repeat(padding)
  const body = fetchBody(content)
  assertEquals(new TextEncoder().encode(body).length, MIRA_WEB_RESPONSE_LIMIT)
  const out = await withWebEndpoint('MIRA_SEARCH_FETCH_URL', body, () =>
    executeTool('web_fetch', { url: PAGE_URL }, toolContext())
  )
  assert(out.text.startsWith('EXTERNAL PAGE'))
  assert(out.text.includes('x'.repeat(2400)))
})

Deno.test('mira web fetch refuses an over-ceiling response as unavailable', async () => {
  const body = fetchBody('x'.repeat(MIRA_WEB_RESPONSE_LIMIT))
  const out = await withWebEndpoint('MIRA_SEARCH_FETCH_URL', body, () =>
    executeTool('web_fetch', { url: PAGE_URL }, toolContext())
  )
  assertEquals(out.text, 'web fetch unavailable')
})
