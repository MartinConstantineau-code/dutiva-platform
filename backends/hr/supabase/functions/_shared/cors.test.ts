import { existsSync, readdirSync, readFileSync } from 'node:fs'
import { join } from 'node:path'
import { fileURLToPath } from 'node:url'
import { describe, expect, it } from 'vitest'
import { corsOrigin, makeCorsHeaders } from './cors'

const from = (origin?: string) =>
  new Request('https://example.com', origin ? { headers: { Origin: origin } } : undefined)

describe('corsOrigin', () => {
  it('allows the canonical HR and Careers app origins', () => {
    expect(corsOrigin(from('https://hr.dutiva.ca'))).toBe('https://hr.dutiva.ca')
    expect(corsOrigin(from('https://careers.dutiva.ca'))).toBe('https://careers.dutiva.ca')
  })

  it('keeps the marketing origins and local development origins', () => {
    expect(corsOrigin(from('https://dutiva.ca'))).toBe('https://dutiva.ca')
    expect(corsOrigin(from('https://www.dutiva.ca'))).toBe('https://www.dutiva.ca')
    expect(corsOrigin(from('http://localhost:3000'))).toBe('http://localhost:3000')
    expect(corsOrigin(from('http://127.0.0.1:8080'))).toBe('http://127.0.0.1:8080')
  })

  it('falls back for a missing or unlisted origin', () => {
    expect(corsOrigin(from())).toBe('https://dutiva.ca')
    expect(corsOrigin(from('https://evil.example'))).toBe('https://dutiva.ca')
    expect(corsOrigin(from('https://hr.dutiva.ca.evil.example'))).toBe('https://dutiva.ca')
  })


  it('stamps the request origin on every browser-facing function response', () => {
    const functionsDir = fileURLToPath(new URL('..', import.meta.url))
    const unwrapped = readdirSync(functionsDir, { withFileTypes: true })
      .filter(
        (entry) =>
          entry.isDirectory() &&
          entry.name !== '_shared' &&
          existsSync(join(functionsDir, entry.name, 'index.ts')),
      )
      .map((entry) => {
        const source = readFileSync(join(functionsDir, entry.name, 'index.ts'), 'utf8')
        return { name: entry.name, source }
      })
      .filter(({ source }) => source.includes('makeCorsHeaders') && source.includes('Deno.serve'))
      .filter(({ source }) => !source.includes('withCors(req'))
      .map(({ name }) => name)
    expect(unwrapped).toEqual([])
  })

  it('marks preflight responses as varying by origin', () => {
    const headers = makeCorsHeaders()(from('https://hr.dutiva.ca'))
    expect(headers['Access-Control-Allow-Origin']).toBe('https://hr.dutiva.ca')
    expect(headers.Vary).toBe('Origin')
  })
})
