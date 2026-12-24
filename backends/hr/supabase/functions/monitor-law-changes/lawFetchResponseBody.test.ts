import { afterEach, describe, expect, it, vi } from 'vitest'
import {
  fetchWithTimeout,
  LAW_HTML_RESPONSE_LIMIT,
  LAW_XML_RESPONSE_LIMIT,
  LAW_ZIP_FALLBACK_RESPONSE_LIMIT,
  zipRangeFetcher,
} from './lawFetch'

afterEach(() => {
  vi.unstubAllGlobals()
})

describe('law monitor response byte ceilings', () => {
  it('accepts exactly the HTML ceiling and refuses one byte more', async () => {
    const exact = 'x'.repeat(LAW_HTML_RESPONSE_LIMIT)
    const over = 'x'.repeat(LAW_HTML_RESPONSE_LIMIT + 1)
    vi.stubGlobal('fetch', async () => new Response(exact, { status: 200 }))
    const ok = await fetchWithTimeout('https://laws.example.ca/act')
    expect(ok.ok).toBe(true)
    expect(ok.text).toBe(exact)
    vi.stubGlobal('fetch', async () => new Response(over, { status: 200 }))
    const refused = await fetchWithTimeout('https://laws.example.ca/act')
    expect(refused.ok).toBe(false)
    expect(refused.text).toBeNull()
  })

  it('accepts exactly the XML fallback ceiling and refuses one byte more', async () => {
    const exact = 'x'.repeat(LAW_XML_RESPONSE_LIMIT)
    const over = 'x'.repeat(LAW_XML_RESPONSE_LIMIT + 1)
    vi.stubGlobal('fetch', async () => new Response(exact, { status: 200 }))
    const ok = await fetchWithTimeout('https://laws.example.ca/act.xml', 18000, 16384)
    expect(ok.ok).toBe(true)
    expect(ok.text).toBe(exact)
    vi.stubGlobal('fetch', async () => new Response(over, { status: 200 }))
    const refused = await fetchWithTimeout('https://laws.example.ca/act.xml', 18000, 16384)
    expect(refused.ok).toBe(false)
    expect(refused.text).toBeNull()
  })


  it('follows a redirect only when the target stays in the reviewed law authority set', async () => {
    const calls: string[] = []
    vi.stubGlobal('fetch', async (input: RequestInfo | URL) => {
      const url = String(input)
      calls.push(url)
      if (calls.length === 1) {
        return new Response(null, {
          status: 302,
          headers: { location: 'https://www.ontario.ca/laws/statute/00e41' },
        })
      }
      return new Response('consolidated act', { status: 200 })
    })
    const result = await fetchWithTimeout('https://ontario.ca/laws/api/v2/legislation/en/act-versions/statute/00e41')
    expect(result.ok).toBe(true)
    expect(result.wasRedirected).toBe(true)
    expect(result.finalUrl).toBe('https://www.ontario.ca/laws/statute/00e41')
    expect(calls).toHaveLength(2)
  })

  it('refuses an arbitrary redirect target before contacting it', async () => {
    const calls: string[] = []
    vi.stubGlobal('fetch', async (input: RequestInfo | URL) => {
      calls.push(String(input))
      return new Response(null, {
        status: 302,
        headers: { location: 'http://127.0.0.1:8080/internal' },
      })
    })
    const result = await fetchWithTimeout('https://www.ontario.ca/laws/statute/00e41')
    expect(result.ok).toBe(false)
    expect(calls).toEqual(['https://www.ontario.ca/laws/statute/00e41'])
  })

  it('bounds a 206 range answer to the requested window', async () => {
    vi.stubGlobal('fetch', async () => new Response('x'.repeat(10), { status: 206 }))
    await expect(zipRangeFetcher('https://data.example.ca/laws.zip')(0, 9)).resolves.toHaveLength(10)
    vi.stubGlobal('fetch', async () => new Response('x'.repeat(11), { status: 206 }))
    await expect(zipRangeFetcher('https://data.example.ca/laws.zip')(0, 9)).rejects.toThrow(
      /byte ceiling/,
    )
  })

  it('refuses a declared over-ceiling whole-file fallback before reading it', async () => {
    vi.stubGlobal(
      'fetch',
      async () =>
        new Response('small', {
          status: 200,
          headers: { 'content-length': String(LAW_ZIP_FALLBACK_RESPONSE_LIMIT + 1) },
        }),
    )
    await expect(zipRangeFetcher('https://data.example.ca/laws.zip')(0, 99)).rejects.toThrow(
      /byte ceiling/,
    )
  })
})
