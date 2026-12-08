/**
 * The vendored crisis export — integrity, version, parity.
 *
 * `supabase/functions/_shared/crisis.export.json` is the core's
 * `export/crisis.json` byte for byte; `scripts/sync-crisis.mjs` copies
 * it and records the platform commit + SHA-256 in
 * `crisis.export.origin.json`. `npm run check:crisis` runs this file:
 * a hand edit fails the hash, a `v` the matcher doesn't read fails the
 * version gate — and every case the core publishes must give the
 * core's own answer against the TypeScript matcher, the proof the two
 * lists can't drift silently.
 */
/// <reference types="node" />
import { createHash } from 'node:crypto'
import { readFileSync } from 'node:fs'
import { join, resolve } from 'node:path'
import { describe, expect, it, vi } from 'vitest'
import { CRISIS_EXPORT_VERSIONS, detectCrisis } from './crisis'

const DIR = resolve(process.cwd(), 'supabase/functions/_shared')
const bytes = readFileSync(join(DIR, 'crisis.export.json'))
const origin = JSON.parse(readFileSync(join(DIR, 'crisis.export.origin.json'), 'utf8')) as {
  commit?: string
  sha256?: string
}
const data = JSON.parse(bytes.toString('utf8')) as {
  v: number
  cases: { in: string; self_harm: boolean; others: boolean }[]
}

describe('the vendored crisis export', () => {
  it('is byte-for-byte what the recorded platform commit produced', () => {
    expect(origin.commit).toMatch(/^[0-9a-f]{40}$/)
    expect(origin.sha256).toMatch(/^[0-9a-f]{64}$/)
    expect(createHash('sha256').update(bytes).digest('hex')).toBe(origin.sha256)
  })

  it('is a version the matcher reads', () => {
    expect(CRISIS_EXPORT_VERSIONS.has(data.v)).toBe(true)
  })

  it.each(data.cases)('case %# gives the core’s answer: %j', (c) => {
    expect(detectCrisis(c.in)).toEqual({ self: c.self_harm, others: c.others })
  })
})

/* Fail closed: the JSON is bundled at import, so each case rebuilds the
   matcher against a different bad export — the runtime shape of a
   missing or corrupt file. */
describe.each([
  ['a missing export', undefined],
  ['an export the matcher doesn’t know', { v: 99 }],
  ['a pattern that won’t compile', { v: 1, window: 4, rule: { normalize: { order: [] } }, self: ['('], others: [] }],
  ['a truncated export', '{"v": 1, "win'],
])('%s fails closed', (_name, badExport) => {
  it('marks an ordinary turn as a crisis turn', async () => {
    vi.resetModules()
    vi.doMock('./crisis.export.json', () => ({ default: badExport }))
    const crisis = await import('./crisis.ts')
    expect(crisis.detectCrisis('drove 20 kms to see my sister')).toEqual({ self: true, others: false })
    vi.doUnmock('./crisis.export.json')
    vi.resetModules()
  })
})
