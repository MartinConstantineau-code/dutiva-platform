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
