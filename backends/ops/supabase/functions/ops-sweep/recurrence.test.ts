import { assertEquals } from '@std/assert'
import { filingStatus, nextAfter, parseRecurrence, step } from './recurrence.ts'

const at = (s: string) => new Date(s)

Deno.test('recurrence: only the declared shape parses', () => {
  assertEquals(parseRecurrence({ every: 2, unit: 'week' }), { every: 2, unit: 'week', until: null })
  assertEquals(parseRecurrence({ every: 0, unit: 'week' }), null)
  assertEquals(parseRecurrence({ every: 1, unit: 'hour' }), null)
  assertEquals(parseRecurrence({ every: 1.5, unit: 'day' }), null)
  assertEquals(parseRecurrence(null), null)
})

Deno.test('recurrence: a month keeps the day where it can and clamps where it cannot', () => {
  const m = { every: 1, unit: 'month' as const, until: null }
  assertEquals(step(at('2026-01-31T09:00:00Z'), m).toISOString(), '2026-02-28T09:00:00.000Z')
  assertEquals(step(at('2028-01-31T09:00:00Z'), m).toISOString(), '2028-02-29T09:00:00.000Z')
  assertEquals(step(at('2026-12-15T09:00:00Z'), m).toISOString(), '2027-01-15T09:00:00.000Z')
  const y = { every: 1, unit: 'year' as const, until: null }
  assertEquals(step(at('2028-02-29T00:00:00Z'), y).toISOString(), '2029-02-28T00:00:00.000Z')
})

Deno.test('recurrence: the next instance is the first one after now, or none past until', () => {
  const w = { every: 1, unit: 'week' as const, until: null }
  const now = at('2026-11-23T15:00:00Z')
  assertEquals(
    nextAfter(at('2026-11-20T17:00:00Z'), w, now)?.toISOString(),
    '2026-11-27T17:00:00.000Z',
  )
  assertEquals(
    nextAfter(at('2026-09-01T17:00:00Z'), w, now)?.toISOString(),
    '2026-11-24T17:00:00.000Z',
  )
  assertEquals(nextAfter(at('2026-11-20T00:00:00Z'), { ...w, until: '2026-11-26' }, now), null)
})

Deno.test('filings: late is overdue, within 30 days is due, else upcoming', () => {
  assertEquals(filingStatus('2026-11-22', '2026-11-23', 30), 'overdue')
  assertEquals(filingStatus('2026-11-23', '2026-11-23', 30), 'due')
  assertEquals(filingStatus('2026-12-23', '2026-11-23', 30), 'due')
  assertEquals(filingStatus('2026-12-24', '2026-11-23', 30), 'upcoming')
})
