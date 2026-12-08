/* A recurrence (DATA_MODEL.md, JSON shapes: `{every, unit, until}`) stepped
   in UTC. A month or a year keeps the day of the month where it can and
   clamps it where it can't (31 January + 1 month is 28 or 29 February). */

export interface Recurrence {
  every: number
  unit: 'day' | 'week' | 'month' | 'year'
  until: string | null
}

export function parseRecurrence(v: unknown): Recurrence | null {
  if (!v || typeof v !== 'object' || Array.isArray(v)) return null
  const r = v as Record<string, unknown>
  const every = r.every
  const unit = r.unit
  if (typeof every !== 'number' || !Number.isInteger(every) || every < 1 || every > 366) return null
  if (unit !== 'day' && unit !== 'week' && unit !== 'month' && unit !== 'year') return null
  const until = typeof r.until === 'string' && /^\d{4}-\d{2}-\d{2}$/.test(r.until) ? r.until : null
  return { every, unit, until }
}

const daysIn = (y: number, m: number) => new Date(Date.UTC(y, m + 1, 0)).getUTCDate()

export function step(from: Date, r: Recurrence): Date {
  const d = new Date(from)
  if (r.unit === 'day' || r.unit === 'week') {
    d.setUTCDate(d.getUTCDate() + r.every * (r.unit === 'week' ? 7 : 1))
    return d
  }
  const months = r.unit === 'month' ? r.every : r.every * 12
  const y = d.getUTCFullYear()
  const m = d.getUTCMonth() + months
  const ty = y + Math.floor(m / 12)
  const tm = ((m % 12) + 12) % 12
  const day = Math.min(d.getUTCDate(), daysIn(ty, tm))
  return new Date(Date.UTC(
    ty,
    tm,
    day,
    d.getUTCHours(),
    d.getUTCMinutes(),
    d.getUTCSeconds(),
    d.getUTCMilliseconds(),
  ))
}

/** The one next instance after `from` that is later than `now` (missed
    occurrences are skipped, never stacked), or null past `until`. */
export function nextAfter(from: Date, r: Recurrence, now: Date): Date | null {
  let next = step(from, r)
  for (let i = 0; next <= now && i < 5000; i++) next = step(next, r)
  if (r.until && next.toISOString().slice(0, 10) > r.until) return null
  return next
}

/** A filing's status by its date (the sweep is its only writer): past its
    day, overdue; within the window, due; else upcoming. */
export function filingStatus(dueAt: string, today: string, windowDays: number): string {
  if (dueAt < today) return 'overdue'
  const edge = new Date(Date.parse(`${today}T00:00:00Z`) + windowDays * 86_400_000)
  return dueAt <= edge.toISOString().slice(0, 10) ? 'due' : 'upcoming'
}
