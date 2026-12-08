import { describe, it } from 'jsr:@std/testing/bdd'
import { expect } from 'jsr:@std/expect'
import { fetchTarget, normalizeFetchUrl } from './fetchGuard.ts'

describe('web_fetch guard', () => {
  const searched = new Set([normalizeFetchUrl('https://example.org/sleep-tips/?utm=x')!])

  it('allows a page that came from this turn’s search, minus query and fragment', () => {
    expect(fetchTarget('https://Example.org/sleep-tips?ref=a#top', searched)).toBe(
      'https://example.org/sleep-tips',
    )
  })

  it('refuses an attacker URL that never appeared in search', () => {
    expect(fetchTarget('https://evil.example/?d=journal+notes', searched)).toBeNull()
  })

  it('strips data smuggled in the query string of an allowed page', () => {
    expect(fetchTarget('https://example.org/sleep-tips?d=her+notes', searched)).toBe(
      'https://example.org/sleep-tips',
    )
  })

  it('allows public-health hosts and their subdomains without a search', () => {
    expect(fetchTarget('https://www.canada.ca/en/public-health.html', new Set())).toBe(
      'https://www.canada.ca/en/public-health.html',
    )
    expect(fetchTarget('https://notcanada.ca/x', new Set())).toBeNull()
  })

  it('refuses http, credentials, custom ports and garbage', () => {
    for (const bad of [
      'http://example.org/sleep-tips',
      'https://u:p@example.org/sleep-tips',
      'https://example.org:8443/sleep-tips',
      'not a url',
    ]) {
      expect(fetchTarget(bad, searched)).toBeNull()
    }
  })

  it('refuses over-long paths (data smuggled into the path)', () => {
    expect(fetchTarget('https://www.canada.ca/' + 'a'.repeat(400), new Set())).toBeNull()
  })
})
