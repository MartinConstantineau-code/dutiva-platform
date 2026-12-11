import { describe, it } from 'jsr:@std/testing/bdd'
import { expect } from 'jsr:@std/expect'
import { isDue, localParts } from './due.ts'
import type { NotifyPref } from './due.ts'

const base: NotifyPref = {
  checkin_enabled: true,
  habits_enabled: false,
  time_local: '19:30',
  days: 127,
  quiet_until: null,
  last_sent_on: null,
}

// 2026-10-22 is a Thursday.
const at = (iso: string) => new Date(iso)

describe('localParts', () => {
  it('expresses UTC in the member timezone', () => {
    const l = localParts(at('2026-10-23T01:00:00Z'), 'America/Toronto')
    expect(l.day).toBe('2026-10-22') // still Thursday evening there
    expect(l.minutes).toBe(21 * 60)
    expect(l.weekdayBit).toBe(8) // Thu
  })

  it('falls back to UTC on a bogus timezone', () => {
    const l = localParts(at('2026-10-23T01:00:00Z'), 'Mars/Olympus')
    expect(l.day).toBe('2026-10-23')
  })
})

describe('isDue', () => {
  it('due inside the member-local slot', () => {
    // 19:35 Toronto = 23:35 UTC (EDT)
    expect(isDue(base, at('2026-10-22T23:35:00Z'), 'America/Toronto').due).toBe(true)
  })

  it('not due before or after the 15-minute slot', () => {
    expect(isDue(base, at('2026-10-22T23:25:00Z'), 'America/Toronto').due).toBe(false) // 19:25 local
    expect(isDue(base, at('2026-10-22T23:45:00Z'), 'America/Toronto').due).toBe(false) // 19:45 local
  })

  it('weekday mask respected', () => {
    const weekdaysOnly = { ...base, days: 31 } // Mon–Fri
    // Thursday → due; next day is Friday 23:35Z? no — Friday Oct 23 19:35 local = Oct 23 23:35Z
    expect(isDue(weekdaysOnly, at('2026-10-22T23:35:00Z'), 'America/Toronto').due).toBe(true)
    // Saturday Oct 24 19:35 local = Oct 24 23:35Z → not due
    expect(isDue(weekdaysOnly, at('2026-10-24T23:35:00Z'), 'America/Toronto').due).toBe(false)
  })

  it('quiet_until pauses through the date inclusively', () => {
    const quiet = { ...base, quiet_until: '2026-10-22' }
    expect(isDue(quiet, at('2026-10-22T23:35:00Z'), 'America/Toronto').due).toBe(false)
    expect(isDue(quiet, at('2026-10-23T23:35:00Z'), 'America/Toronto').due).toBe(true)
  })

  it('never pings twice in one member-local day', () => {
    const sent = { ...base, last_sent_on: '2026-10-22' }
    expect(isDue(sent, at('2026-10-22T23:35:00Z'), 'America/Toronto').due).toBe(false)
    expect(isDue(sent, at('2026-10-23T23:35:00Z'), 'America/Toronto').due).toBe(true)
  })

  it('an arbitrary minute fires at the first cron tick inside its slot', () => {
    const pref = { ...base, time_local: '21:05' }
    // 21:15 Toronto is the first quarter-hour cron tick inside [21:05, 21:20).
    const result = isDue(pref, at('2026-10-23T01:15:00Z'), 'America/Toronto')
    expect(result).toEqual({ due: true, day: '2026-10-22' })
  })

  it('an end-of-day slot spilling past midnight still belongs to its starting day', () => {
    const thursdayOnly = { ...base, time_local: '23:50', days: 8 }
    // Friday 00:00 in Toronto is ten minutes into Thursday's 23:50 slot.
    const result = isDue(thursdayOnly, at('2026-10-23T04:00:00Z'), 'America/Toronto')
    expect(result).toEqual({ due: true, day: '2026-10-22' })
  })

  it('the spillover slot ends fifteen minutes after its start', () => {
    const pref = { ...base, time_local: '23:50' }
    expect(isDue(pref, at('2026-10-23T04:05:00Z'), 'America/Toronto').due).toBe(false)
  })

  it('the once-a-day marker for the starting day suppresses a spillover repeat', () => {
    const sent = { ...base, time_local: '23:50', last_sent_on: '2026-10-22' }
    expect(isDue(sent, at('2026-10-23T04:00:00Z'), 'America/Toronto').due).toBe(false)
  })

  it('a quiet week through the spillover calendar day still suppresses the late ping', () => {
    const quiet = { ...base, time_local: '23:50', quiet_until: '2026-10-23' }
    expect(isDue(quiet, at('2026-10-23T04:00:00Z'), 'America/Toronto').due).toBe(false)
  })

  it('a quiet week ending on the starting day does not suppress the spillover ping', () => {
    const quiet = { ...base, time_local: '23:50', quiet_until: '2026-10-22' }
    expect(isDue(quiet, at('2026-10-23T04:00:00Z'), 'America/Toronto').due).toBe(true)
  })

  it('all toggles off → never due', () => {
    const off = { ...base, checkin_enabled: false }
    expect(isDue(off, at('2026-10-22T23:35:00Z'), 'America/Toronto').due).toBe(false)
  })
})
