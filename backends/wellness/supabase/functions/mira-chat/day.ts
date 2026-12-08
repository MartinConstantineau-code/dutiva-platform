/**
 * The member's calendar day — not the edge runtime's (UTC). A check-in
 * logged at 21:00 in Toronto belongs to today there, not tomorrow.
 * Pure; falls back to Toronto for an unset or unknown zone.
 */
export function dayKeyIn(timeZone: string | null | undefined, daysAgo = 0, now = new Date()): string {
  const at = new Date(now.getTime() - daysAgo * 86_400_000)
  try {
    // en-CA formats as YYYY-MM-DD.
    return new Intl.DateTimeFormat('en-CA', { timeZone: timeZone || 'America/Toronto' }).format(at)
  } catch {
    return new Intl.DateTimeFormat('en-CA', { timeZone: 'America/Toronto' }).format(at)
  }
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
