/**
 * Staleness is data, not rendering guesswork. This is the single module that
 * turns stored stamps into "stale" decisions (ENGINE.md §Freshness).
 */

export const SNAPSHOT_TTL_MINUTES = 60;
export const SNAPSHOT_STALE_SESSIONS = 2;
export const DRAFT_EXPIRY_DAYS = 7;
export const DEDUPE_WINDOW_MS = 7 * 24 * 60 * 60 * 1000;
export const SUGGEST_DISMISS_SUPPRESS_DAYS = 30;
export const SUGGEST_KIND_COOLDOWN_THRESHOLD = 3;
export const SUGGEST_KIND_COOLDOWN_WINDOW_DAYS = 90;
export const SUGGEST_KIND_COOLDOWN_DISMISS_RATIO = 0.8;
export const SUGGEST_RANK_TOP_N = 5;
export const SUGGEST_REGEN_MIN_HOURS = 20;
export const THESIS_HEAL_EVALS = 2;
export const AGENT_RUN_STALE_MS = 26 * 60 * 60 * 1000;
export const GOAL_BEHIND_DAYS = 30;
export const GOAL_BEHIND_PACE_FRACTION = 0.25;
export const GOAL_BEHIND_PROGRESS_FRACTION = 0.5;
export const MANUAL_SCAN_COOLDOWN_MS = 5 * 60 * 1000;
export const TEST_SCAN_MAX_SYMBOLS = 64;
export const NEWS_MAX_SYMBOL_FEEDS = 8;
export const BENCHMARK_SYMBOLS = ["XEQT.TO", "SPY"];

export type Exchange = "tsx" | "nyse";

const isoDay = (y: number, m: number, d: number) =>
  new Date(Date.UTC(y, m, d)).toISOString().slice(0, 10);

/** n-th `dow` (0=Sun) of month m; n = -1 is the last one. */
function nthWeekday(y: number, m: number, dow: number, n: number): number {
  if (n > 0) {
    const first = new Date(Date.UTC(y, m, 1)).getUTCDay();
    return 1 + ((dow - first + 7) % 7) + (n - 1) * 7;
  }
  const lastDate = new Date(Date.UTC(y, m + 1, 0)).getUTCDate();
  const lastDow = new Date(Date.UTC(y, m, lastDate)).getUTCDay();
  return lastDate - ((lastDow - dow + 7) % 7);
}

/** Gregorian Easter Sunday (anonymous algorithm) as [month, day]. */
function easter(y: number): [number, number] {
  const a = y % 19;
  const b = Math.floor(y / 100);
  const c = y % 100;
  const d = Math.floor(b / 4);
  const e = b % 4;
  const f = Math.floor((b + 8) / 25);
  const g = Math.floor((b - f + 1) / 3);
  const h = (19 * a + b - d - g + 15) % 30;
  const i = Math.floor(c / 4);
  const k = c % 4;
  const l = (32 + 2 * e + 2 * i - h - k) % 7;
  const m = Math.floor((a + 11 * h + 22 * l) / 451);
  const month = Math.floor((h + l - 7 * m + 114) / 31) - 1;
  const day = ((h + l - 7 * m + 114) % 31) + 1;
  return [month, day];
}

const dowOf = (y: number, m: number, d: number) => new Date(Date.UTC(y, m, d)).getUTCDay();

/** TSX moves a weekend holiday to the following Monday. */
function tsxObserved(y: number, m: number, d: number): string {
  const dow = dowOf(y, m, d);
  return isoDay(y, m, d + (dow === 6 ? 2 : dow === 0 ? 1 : 0));
}

/** NYSE: Saturday → the Friday before, Sunday → the Monday after. */
function nyseObserved(y: number, m: number, d: number): string {
  const dow = dowOf(y, m, d);
  return isoDay(y, m, d + (dow === 6 ? -1 : dow === 0 ? 1 : 0));
}

const holidayCache = new Map<string, Set<string>>();

/** Full-day closures for one exchange-year, as YYYY-MM-DD (UTC calendar). */
export function marketHolidays(exchange: Exchange, year: number): Set<string> {
  const key = `${exchange}:${year}`;
  const hit = holidayCache.get(key);
  if (hit) return hit;
  const out = new Set<string>();
  const [em, ed] = easter(year);
  out.add(isoDay(year, em, ed - 2)); // Good Friday
  if (exchange === "tsx") {
    out.add(tsxObserved(year, 0, 1));
    out.add(isoDay(year, 1, nthWeekday(year, 1, 1, 3))); // Family Day
    out.add(isoDay(year, 4, 25 - ((dowOf(year, 4, 25) + 6) % 7 || 7))); // Victoria Day
    out.add(tsxObserved(year, 6, 1)); // Canada Day
    out.add(isoDay(year, 7, nthWeekday(year, 7, 1, 1))); // Civic Holiday
    out.add(isoDay(year, 8, nthWeekday(year, 8, 1, 1))); // Labour Day
    out.add(isoDay(year, 9, nthWeekday(year, 9, 1, 2))); // Thanksgiving
    // Christmas + Boxing Day land on the first two weekdays from Dec 25.
    let added = 0;
    for (let d = 25; added < 2; d++) {
      const dow = dowOf(year, 11, d);
      if (dow !== 0 && dow !== 6) {
        out.add(isoDay(year, 11, d));
        added++;
      }
    }
  } else {
    // A Saturday New Year's Day is not observed (it would close Dec 31).
    if (dowOf(year, 0, 1) !== 6) out.add(nyseObserved(year, 0, 1));
    out.add(isoDay(year, 0, nthWeekday(year, 0, 1, 3))); // MLK Day
    out.add(isoDay(year, 1, nthWeekday(year, 1, 1, 3))); // Presidents' Day
    out.add(isoDay(year, 4, nthWeekday(year, 4, 1, -1))); // Memorial Day
    if (year >= 2022) out.add(nyseObserved(year, 5, 19)); // Juneteenth
    out.add(nyseObserved(year, 6, 4)); // Independence Day
    out.add(isoDay(year, 8, nthWeekday(year, 8, 1, 1))); // Labor Day
    out.add(isoDay(year, 10, nthWeekday(year, 10, 4, 4))); // Thanksgiving
    out.add(nyseObserved(year, 11, 25));
  }
  holidayCache.set(key, out);
  return out;
}

/** Listing venue from the Yahoo-style suffix; unsuffixed symbols are US. */
export function exchangeFor(symbol: string): Exchange {
  return /\.(TO|V|NE|CN)$/i.test(symbol) ? "tsx" : "nyse";
}

/**
 * Weekday that isn't a full-day closure. Without an exchange the day counts
 * if either venue trades — a holiday on one side alone doesn't hide a
 * missed session on the other.
 */
export function isTradingDay(day: Date, exchange?: Exchange): boolean {
  const dow = day.getUTCDay();
  if (dow === 0 || dow === 6) return false;
  const iso = day.toISOString().slice(0, 10);
  const y = day.getUTCFullYear();
  const open = (ex: Exchange) => !marketHolidays(ex, y).has(iso);
  return exchange ? open(exchange) : open("tsx") || open("nyse");
}

/** Count closed market sessions between `asOf` and `now` (UTC). Crypto trades
 * 24/7 — every calendar day is a session; equities/ETFs trade the venue's
 * weekdays minus its holidays. */
export function sessionsMissed(
  asOf: Date,
  now: Date,
  always24: boolean,
  exchange?: Exchange,
): number {
  if (asOf.getTime() >= now.getTime()) return 0;
  let missed = 0;
  const cursor = new Date(Date.UTC(asOf.getUTCFullYear(), asOf.getUTCMonth(), asOf.getUTCDate()));
  const end = new Date(Date.UTC(now.getUTCFullYear(), now.getUTCMonth(), now.getUTCDate()));
  while (cursor.getTime() < end.getTime()) {
    cursor.setUTCDate(cursor.getUTCDate() + 1);
    const isSession = always24 || isTradingDay(cursor, exchange);
    // a session counts as missed only once it has fully closed (end of day UTC)
    if (isSession && cursor.getTime() < end.getTime()) missed += 1;
  }
  return missed;
}

/**
 * A snapshot older than SNAPSHOT_STALE_SESSIONS closed sessions still prices
 * the book but never fires a rule. Manual marks carry no feed cadence.
 */
export function snapshotStale(
  asOf: string,
  assetClass: string,
  source: string,
  now: Date,
  symbol?: string,
): boolean {
  if (source === "manual") return false;
  const t = new Date(asOf).getTime();
  // Corrupt or far-future stamps are bad data — stale, never fresh.
  if (!Number.isFinite(t) || t > now.getTime() + SNAPSHOT_TTL_MINUTES * 60 * 1000) return true;
  const always24 = assetClass === "crypto";
  const exchange = symbol ? exchangeFor(symbol) : undefined;
  return sessionsMissed(new Date(asOf), now, always24, exchange) >= SNAPSHOT_STALE_SESSIONS;
}

/**
 * FX rates publish on weekdays — a rate older than SNAPSHOT_STALE_SESSIONS
 * sessions still converts, but the book says so. Corrupt stamps are stale.
 */
export function fxRateStale(asOf: string, now: Date): boolean {
  const t = new Date(asOf).getTime();
  if (!Number.isFinite(t)) return true;
  return sessionsMissed(new Date(asOf), now, false) >= SNAPSHOT_STALE_SESSIONS;
}

export function snapshotWithinTtl(asOf: string, now: Date): boolean {
  const t = new Date(asOf).getTime();
  if (!Number.isFinite(t)) return false;
  // A future-dated mark is clock-skewed data — fresh inside the TTL, dead past it.
  return Math.abs(now.getTime() - t) < SNAPSHOT_TTL_MINUTES * 60 * 1000;
}

export function draftExpired(createdAt: string, now: Date): boolean {
  return now.getTime() - new Date(createdAt).getTime() > DRAFT_EXPIRY_DAYS * 24 * 60 * 60 * 1000;
}

/** A dismissed signal re-arms after DEDUPE_WINDOW_MS; null = not dismissed. */
export function dismissalActive(dismissedAt: string | null, now: Date): boolean {
  if (!dismissedAt) return false;
  return now.getTime() - new Date(dismissedAt).getTime() < DEDUPE_WINDOW_MS;
}

export function agentRunStale(lastRunAt: string | null, now: Date): boolean {
  if (!lastRunAt) return true;
  return now.getTime() - new Date(lastRunAt).getTime() > AGENT_RUN_STALE_MS;
}

/** Cadence gate — applies to the scheduled sweep only; `manual` never passes. */
export function cadenceDue(
  cadence: "manual" | "daily" | "weekly" | "monthly",
  lastEvaluatedAt: string | null,
  now: Date,
): boolean {
  if (cadence === "manual") return false;
  if (!lastEvaluatedAt) return true; // never-run timed strategy is always due
  const elapsed = now.getTime() - new Date(lastEvaluatedAt).getTime();
  const day = 24 * 60 * 60 * 1000;
  if (cadence === "daily") return true; // every sweep
  if (cadence === "weekly") return elapsed >= 7 * day;
  return elapsed >= 30 * day;
}
