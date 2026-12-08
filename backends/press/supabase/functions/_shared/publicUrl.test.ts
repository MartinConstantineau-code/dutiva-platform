/* Ported from the portal's pr-fetch-meta.test.ts (assertPublicHttpUrl),
   with the spec's tightening: every literal IP is refused (DESK.md: "no
   loopback/private/literal-IP hosts"), and so are credentials, single-label
   hosts and non-web ports. Plus the capped, re-checked fetch. */
import { describe, it } from '@std/testing/bdd'
import { expect } from '@std/expect'
import { assertPublicHttpUrl, type FetchImpl, fetchPublic } from './publicUrl.ts'

describe('assertPublicHttpUrl', () => {
  it('accepts ordinary http(s) URLs', () => {
    expect(assertPublicHttpUrl('https://example.com/a?b=1').hostname).toBe('example.com')
    expect(assertPublicHttpUrl('http://news.example.ca:443/rss').hostname).toBe('news.example.ca')
  })

  it('rejects non-http schemes and unparseable input', () => {
    for (
      const bad of [
        '',
        'not a url',
        'file:///etc/passwd',
        'ftp://x.test/',
        'javascript:alert(1)',
        'data:text/html,hi',
      ]
    ) {
      expect(() => assertPublicHttpUrl(bad)).toThrow('invalid_url')
    }
  })

  it('rejects loopback, private ranges, internal names and any literal IP', () => {
    for (
      const url of [
        'http://127.0.0.1/',
        'http://10.0.0.4/',
        'http://192.168.1.1/',
        'http://172.16.0.1/',
        'http://169.254.169.254/latest/meta-data',
        'http://localhost/',
        'http://app.localhost/',
        'https://metadata.google.internal/',
        'http://router.local/',
        'http://printer.lan/',
        'http://[::1]/',
        'http://[fd00::1]/',
        'http://0.1.2.3/',
        'http://100.64.0.1/',
        'http://8.8.8.8/',
        'http://2130706433/',
        'http://0x7f.0.0.1/',
        'http://intranet/',
        'http://user:pw@example.com/',
        'http://example.com:22/',
        'http://example.com:6379/',
      ]
    ) expect(() => assertPublicHttpUrl(url), url).toThrow('private_url')
  })
})

describe('fetchPublic', () => {
  const opts = (fetchImpl: FetchImpl, overflow: 'fail' | 'truncate' = 'fail') => ({
    timeoutMs: 1000,
    maxBytes: 16,
    maxRedirects: 2,
    overflow,
    accept: '*/*',
    userAgent: 'test',
    fetchImpl,
  })

  it('re-checks every redirect hop — a bounce into a private host is refused', async () => {
    const seen: string[] = []
    const f: FetchImpl = (u) => {
      seen.push(String(u))
      return Promise.resolve(
        new Response(null, { status: 302, headers: { location: 'http://169.254.169.254/' } }),
      )
    }
    expect(await fetchPublic('https://feeds.example/rss', opts(f))).toEqual({
      ok: false,
      error: 'private_url',
    })
    expect(seen).toEqual(['https://feeds.example/rss'])
  })

  it('never fetches a private URL at all', async () => {
    let called = false
    const f: FetchImpl = () => {
      called = true
      return Promise.resolve(new Response('x'))
    }
    expect((await fetchPublic('http://localhost/', opts(f))).ok).toBe(false)
    expect(called).toBe(false)
  })

  it('caps the body: refused over the cap, or truncated when asked', async () => {
    const big: FetchImpl = () => Promise.resolve(new Response('x'.repeat(64)))
    expect(await fetchPublic('https://a.example/', opts(big))).toEqual({
      ok: false,
      error: 'too_large',
    })
    const cut = await fetchPublic('https://a.example/', opts(big, 'truncate'))
    expect(cut.ok && cut.text.length).toBe(16)
  })

  it('a non-2xx or a network failure is a failure, never a result', async () => {
    const down: FetchImpl = () => Promise.resolve(new Response('no', { status: 503 }))
    expect(await fetchPublic('https://a.example/', opts(down))).toEqual({
      ok: false,
      error: 'fetch_failed',
      status: 503,
    })
    const boom: FetchImpl = () => Promise.reject(new Error('net'))
    expect(await fetchPublic('https://a.example/', opts(boom))).toEqual({
      ok: false,
      error: 'fetch_failed',
    })
  })

  it('gives up after the redirect cap', async () => {
    const loop: FetchImpl = () =>
      Promise.resolve(
        new Response(null, { status: 301, headers: { location: 'https://b.example/' } }),
      )
    expect(await fetchPublic('https://a.example/', opts(loop))).toEqual({
      ok: false,
      error: 'fetch_failed',
    })
  })
})
