/**
 * Due-window math for portal-notify — pure, no Deno deps, so the same
 * logic is unit-testable under vitest. All interpretation happens in
 * the member's own timezone (portal_members.timezone); the cron tick
 * itself stays dumb.
 */

export interface NotifyPref {
  checkin_enabled: boolean
  habits_enabled: boolean
  /** 'HH:MM' or 'HH:MM:SS' — member-local wall-clock. */
  time_local: string
  /** Weekday bitmask — Mon=1 … Sun=64; 127 = every day. */
  days: number
  /** Pause through this member-local date (inclusive), or null. */
  quiet_until: string | null
  /** Last member-local day a push went out, or null. */
  last_sent_on: string | null
}

export interface LocalNow {
  /** 'YYYY-MM-DD' in the member's timezone. */
  day: string
  /** Minutes since local midnight. */
  minutes: number
  /** Bit for the local weekday (Mon=1 … Sun=64). */
  weekdayBit: number
}

const pad2 = (n: number) => String(n).padStart(2, '0')

/** Now expressed in the member's timezone via Intl — Deno + Node both. */
export function localParts(nowUtc: Date, tz: string): LocalNow {
  let fmt: Intl.DateTimeFormat
  try {
    fmt = new Intl.DateTimeFormat('en-CA', {
      timeZone: tz,
      year: 'numeric',
      month: '2-digit',
      day: '2-digit',
      hour: '2-digit',
      minute: '2-digit',
      weekday: 'short',
      hour12: false,
    })
  } catch {
    // Bogus timezone — fall back to UTC rather than fail the whole run.
    fmt = new Intl.DateTimeFormat('en-CA', {
      timeZone: 'UTC',
      year: 'numeric',
      month: '2-digit',
      day: '2-digit',
      hour: '2-digit',
      minute: '2-digit',
      weekday: 'short',
      hour12: false,
    })
  }
  const parts = Object.fromEntries(
    fmt.formatToParts(nowUtc).map((p) => [p.type, p.value]),
  ) as Record<string, string>
  const weekdayBits: Record<string, number> = {
    Mon: 1,
    Tue: 2,
    Wed: 4,
    Thu: 8,
    Fri: 16,
    Sat: 32,
    Sun: 64,
  }
  return {
    day: `${parts.year}-${pad2(Number(parts.month))}-${pad2(Number(parts.day))}`,
    minutes: (Number(parts.hour) % 24) * 60 + Number(parts.minute),
    weekdayBit: weekdayBits[parts.weekday] ?? 0,
  }
}

/** The 15-minute cron granularity — the slot is [t, t+15min). */
export const SLOT_MINUTES = 15

function previousDay(day: string): { day: string; weekdayBit: number } {
  const d = new Date(`${day}T00:00:00Z`)
  d.setUTCDate(d.getUTCDate() - 1)
  const bits = [1, 2, 4, 8, 16, 32, 64]
  return {
    day: d.toISOString().slice(0, 10),
    weekdayBit: bits[(d.getUTCDay() + 6) % 7],
  }
}

export function isDue(pref: NotifyPref, nowUtc: Date, tz: string): { due: boolean; day: string } {
  const local = localParts(nowUtc, tz)
  const [h, m] = pref.time_local.split(':').map(Number)
  const slotStart = h * 60 + m
  // Modular arithmetic keeps the end-of-day slot intact: a 23:50 reminder's
  // fifteen-minute window continues past midnight. When the cron tick is in
  // that spillover, the reminder still belongs to the day it started on — its
  // weekday mask, once-a-day marker and completion checks all use that day.
  // A quiet week is different: it pauses notifications through the member's
  // actual calendar date, so it is evaluated against the tick's own day.
  const elapsed = (local.minutes - slotStart + 1440) % 1440
  const inSlot = elapsed < SLOT_MINUTES
  const spillover = inSlot && local.minutes < slotStart
  const previous = spillover ? previousDay(local.day) : null
  const day = previous?.day ?? local.day
  const weekdayBit = previous?.weekdayBit ?? local.weekdayBit

  if (!pref.checkin_enabled && !pref.habits_enabled) return { due: false, day }
  if (pref.quiet_until && pref.quiet_until >= local.day) return { due: false, day }
  if (pref.last_sent_on === day) return { due: false, day }
  if (!(pref.days & weekdayBit)) return { due: false, day }

  return { due: inSlot, day }
}
