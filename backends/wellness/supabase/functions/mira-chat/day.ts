function memberDayFormat(timeZone: string | null | undefined): Intl.DateTimeFormat {
  try {
    // en-CA formats as YYYY-MM-DD.
    return new Intl.DateTimeFormat('en-CA', { timeZone: timeZone || 'America/Toronto' })
  } catch {
    return new Intl.DateTimeFormat('en-CA', { timeZone: 'America/Toronto' })
  }
}

/**
 * The member's calendar day — not the edge runtime's (UTC). A check-in
 * logged at 21:00 in Toronto belongs to today there, not tomorrow.
 * Pure; falls back to Toronto for an unset or unknown zone.
 *
 * `daysAgo` is calendar arithmetic after the member's current day is known,
 * not subtraction of fixed 24-hour intervals. Those intervals cross a DST
 * boundary at the wrong wall-clock day.
 */
export function dayKeyIn(timeZone: string | null | undefined, daysAgo = 0, now = new Date()): string {
  const today = memberDayFormat(timeZone).format(now)
  if (daysAgo === 0) return today
  const todayAtUtcMidnight = Date.parse(`${today}T00:00:00Z`)
  return new Date(todayAtUtcMidnight - daysAgo * 86_400_000).toISOString().slice(0, 10)
}

/**
 * The member's calendar day for a stored instant. Unlike a UTC prefix or
 * today's fixed offset, Intl applies the zone's historical DST and
 * date-line rules. A malformed legacy instant keeps its old UTC-prefix
 * fallback rather than throwing inside context assembly.
 */
export function dayKeyAt(at: string, timeZone: string | null | undefined): string {
  const instant = new Date(at)
  if (Number.isNaN(instant.getTime())) return at.slice(0, 10)
  return dayKeyIn(timeZone, 0, instant)
}

/**
 * How long ago a day key was, in words the model can't misread. A bare
 * "2026-10-22" next to no date at all reads as today — Mira once greeted
 * a member with "glad you're feeling good today" off a check-in twelve
 * days old.
 */
export function daysAgoLabel(dayKey: string, todayKey: string): string {
  const n = Math.round((Date.parse(todayKey) - Date.parse(dayKey)) / 86_400_000)
  if (n <= 0) return 'today'
  if (n === 1) return 'yesterday'
  return `${n} days ago`
}
