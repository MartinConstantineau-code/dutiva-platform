/**
 * The turn gate — ADR-0006 as one pure, injectable module.
 *
 * Order of checks (the order is the rule):
 *   1. crisis — detected on the member's message before any limit; a
 *      crisis turn never meets a limit error and never counts
 *   2. abuse limit — the existing rate_take buckets; a limited crisis
 *      turn still gets the route, without a model call
 *   3. ceiling — the founder's monthly spend cap; at/over it (or
 *      unreadable) every plan is refused before any provider call
 *   4. allowance — the member's own daily turns; past it, a fixed reply
 *
 * `admitChat` owns step 1→2 (async — the limiter is an RPC); `decideTurn`
 * owns 3→4 (sync — the caller reads the verdicts first). Fixed replies
 * live here next to the verdicts they answer, EN/FR like safety.ts.
 *
 * Pure of Deno — vitest covers it.
 */
import { detectCrisis } from './safety.ts'
import type { CrisisSignal } from './safety.ts'

export type Lang = 'en' | 'fr'
export type Plan = 'free' | 'plus'

/** The member's day — the timezone their own record uses. */
export const FALLBACK_TZ = 'America/Toronto'

/** The ceiling's month — the founder's books run on Toronto. */
export const CEILING_TZ = 'America/Toronto'

/**
 * An IANA zone the member actually set — anything else falls back.
 * Rejects bare UTC offsets ("+05:30" — accepted by Intl but never what
 * a picker stored) and junk a bad write could leave behind, so the
 * day boundary can never throw mid-turn.
 */
export function validTz(tz: string | null | undefined): tz is string {
  if (!tz || /^[+-]\d{1,2}:?\d{2}$/.test(tz)) return false
  try {
    new Intl.DateTimeFormat('en-CA', { timeZone: tz })
    return true
  } catch {
    return false
  }
}

/** The member's stored zone, validated once — a bad zone can never
    throw in day/month math downstream. */
export function memberTz(tz: string | null | undefined): string {
  return validTz(tz) ? tz : FALLBACK_TZ
}

const DAY_FMT: Record<string, Intl.DateTimeFormat> = {}
function dayFmt(tz: string): Intl.DateTimeFormat {
  return (DAY_FMT[tz] ??= new Intl.DateTimeFormat('en-CA', {
    timeZone: tz,
    year: 'numeric',
    month: '2-digit',
    day: '2-digit',
  }))
}

const PARTS_FMT: Record<string, Intl.DateTimeFormat> = {}
function partsFmt(tz: string): Intl.DateTimeFormat {
  return (PARTS_FMT[tz] ??= new Intl.DateTimeFormat('en-CA', {
    timeZone: tz,
    year: 'numeric',
    month: '2-digit',
    day: '2-digit',
    hour: '2-digit',
    minute: '2-digit',
    second: '2-digit',
    hourCycle: 'h23',
  }))
}

/** 'YYYY-MM-DD' — the day a claim is counted against. */
export function memberDay(now: Date, tz: string): string {
  return dayFmt(tz).format(now)
}

function localParts(
  d: Date,
  tz: string,
): { y: number; mo: number; da: number; h: number; mi: number; s: number } {
  const p = partsFmt(tz).formatToParts(d)
  const n = (t: string) => Number(p.find((x) => x.type === t)?.value ?? 0)
  return {
    y: n('year'),
    mo: n('month'),
    da: n('day'),
    h: n('hour'),
    mi: n('minute'),
    s: n('second'),
  }
}

/**
 * The next local midnight in `tz` as an instant — when the allowance
 * comes back. Iterate the UTC guess against the zone's own clock;
 * two passes land on the far side of any DST shift (midnight itself
 * is never a skipped hour in the zones members use).
 */
export function nextLocalMidnight(now: Date, tz: string): Date {
  const t = localParts(now, tz)
  const want = Date.UTC(t.y, t.mo - 1, t.da) + 86_400_000 // next day 00:00, read as UTC
  let guess = want
  for (let i = 0; i < 3; i++) {
    const g = localParts(new Date(guess), tz)
    const got = Date.UTC(g.y, g.mo - 1, g.da, g.h, g.mi, g.s)
    const err = want - got
    if (!err) return new Date(guess)
    guess += err
  }
  return new Date(guess)
}

/* ── Step 1→2: crisis, then the abuse limit ─────────────────────────── */

export type AdmitVerdict = 'serve' | 'rate_limited' | 'crisis_reply'

/**
 * Crisis detection runs on the member's words before the limit is
 * asked — a member in crisis must never meet the bare 429. When the
 * abuse limit says no on a crisis turn, Mira still answers with the
 * fixed route line (no model call — abuse can't buy unlimited turns).
 * Under the limit a crisis turn runs exactly as today.
 *
 * A crisis turn isn't only the member's own words: a follow-up like
 * "I don't know" on a thread already marked in crisis inherits the
 * mark (resolveMarkCrisis' window). So when the limit says no and the
 * message itself is clean, `threadMarked` reads the thread's window —
 * no insert — before the 429 goes out. A failed read counts as
 * marked, the same safe default resolveMarkCrisis uses.
 *
 * The ORDER is the behaviour: the limiter is consulted only after the
 * signal exists, and `crisis_reply` is only reachable through a denied
 * check — a test that removes the signal fails, not just an eyeball.
 */
export async function admitChat(deps: {
  message: string
  allow: () => Promise<boolean>
  /** The thread's crisis window — read-only, asked only when the
      member's own words carry no signal and the limit already said
      no. A throw counts as marked. */
  threadMarked?: () => Promise<boolean>
}): Promise<{ verdict: AdmitVerdict; signal: CrisisSignal }> {
  const signal = detectCrisis(deps.message)
  if (await deps.allow()) return { verdict: 'serve', signal }
  if (signal.self || signal.others) return { verdict: 'crisis_reply', signal }
  if (deps.threadMarked) {
    const marked = await deps.threadMarked().catch(() => true)
    // An inherited mark is the self variant — the window stores only
    // the boolean, same convention as resolveMarkCrisis' failed read.
    if (marked) return { verdict: 'crisis_reply', signal: { self: true, others: false } }
  }
  return { verdict: 'rate_limited', signal }
}

/* ── Steps 3→4: ceiling, then allowance ─────────────────────────────── */

/** The spend read's verdict — 'none' when no ceiling is set. */
export type SpendVerdict = 'none' | 'under' | 'near' | 'reached' | 'unreadable'

export interface AllowanceSettings {
  /** mira_free_daily_turns — unset means unlimited. */
  freeDaily: number | null
  /** mira_plus_fair_use_daily_turns — unset means unlimited. */
  plusDaily: number | null
  /** mira_ceiling_shrink — the near-ceiling factor on the free allowance. */
  shrink: number
  /** mira_monthly_ceiling's presence — when unset the spend RPC is
      never asked, so 'unreadable' can only exist when the founder
      actually configured a ceiling (ADR-0006: unset = unlimited). */
  ceilingSet: boolean
  /** A set-but-invalid shrink was defaulted — the caller alerts the
      founder ('config' notice); never silently kept. */
  shrinkDefaulted: boolean
}

/**
 * The mira_allowance_config read, parsed strictly — a settings row is
 * founder input, and a misread must never go unnoticed:
 *
 *   - a turn count: only unset means unlimited. Zero means no server
 *     turns at all; a numeric string ("10") parses like the number; a
 *     negative reads as zero — anything set is set.
 *   - shrink: numbers and numeric strings inside [0, 1]; anything
 *     else falls back to the default and flags shrinkDefaulted so the
 *     founder hears about it.
 *   - ceiling: presence only — the row existing (any shape) means the
 *     edge asks mira_ceiling(), which itself validates the shape.
 */
export function parseAllowanceConfig(cfg: unknown): AllowanceSettings {
  const c = (cfg ?? {}) as {
    free_daily?: unknown
    plus_daily?: unknown
    shrink?: unknown
    ceiling?: unknown
  }
  const turns = (v: unknown): number | null => {
    if (v == null) return null
    const n = Number(v)
    return Number.isFinite(n) ? Math.max(0, Math.floor(n)) : null
  }
  const rawShrink = c.shrink
  const nShrink = rawShrink == null ? 0.5 : Number(rawShrink)
  const shrinkBad = rawShrink != null && (!Number.isFinite(nShrink) || nShrink < 0 || nShrink > 1)
  return {
    freeDaily: turns(c.free_daily),
    plusDaily: turns(c.plus_daily),
    shrink: rawShrink == null || shrinkBad ? 0.5 : nShrink,
    ceilingSet: c.ceiling != null,
    shrinkDefaulted: shrinkBad,
  }
}

export type GateVerdict =
  | { kind: 'serve'; limit: number | null }
  | { kind: 'fixed'; reply: 'used_up' | 'paused'; limit: number | null }

/**
 * The daily-allowance decision for one chat turn. The caller resolves
 * `crisis` (the member's own signal or an inherited mark — either one
 * means safety), `plan`, `used` (today's counted turns, member-local
 * day) and `spend`.
 *
 *   - a crisis turn is served, uncounted and unmetered — no limit
 *     comes back, so no claim is taken and no allowance rides the
 *     wire. Safety is never metered is a rule of this gate, not a
 *     check the caller happens to skip
 *   - unreadable spend is never read as zero — every plan behaves exactly
 *     as at the ceiling; the founder's alert is the caller's side-effect
 *   - near the ceiling the FREE allowance shrinks first; plus keeps the
 *     fair-use cap untouched while the ceiling itself is not yet reached
 *   - an unset allowance is unlimited — `limit: null`, no claim
 */
export function decideTurn(opts: {
  /** The turn's crisis signal — own or inherited; null on an ordinary
      turn. A crisis turn is served before any input is consulted. */
  crisis: CrisisSignal | null
  plan: Plan
  used: number
  settings: AllowanceSettings
  spend: SpendVerdict
}): GateVerdict {
  if (opts.crisis) return { kind: 'serve', limit: null }
  const limit = opts.plan === 'plus' ? opts.settings.plusDaily : opts.settings.freeDaily
  if (opts.spend === 'reached' || opts.spend === 'unreadable') {
    return { kind: 'fixed', reply: 'paused', limit }
  }
  let eff = limit
  if (opts.plan === 'free' && opts.spend === 'near' && eff != null) {
    eff = Math.floor(eff * opts.settings.shrink)
  }
  if (eff == null) return { kind: 'serve', limit: null }
  if (opts.used >= eff) return { kind: 'fixed', reply: 'used_up', limit: eff }
  return { kind: 'serve', limit: eff }
}

/** What the reply carries — `null` when no allowance applies. */
export interface AllowanceMeta {
  remaining: number
  limit: number
  resets_at: string
}

export function allowanceMeta(limit: number, used: number, now: Date, tz: string): AllowanceMeta {
  return {
    remaining: Math.max(0, limit - used),
    limit,
    resets_at: nextLocalMidnight(now, tz).toISOString(),
  }
}

/* ── The claim's settle — once, whichever way the turn ends ────────── */

export interface ClaimSettler {
  /** The held claim — taken after mira_turn_claim returns it. */
  take(claim: string): void
  /** Settle exactly once: a rung that answered counts (served), every
      other ending voids — including a throw before the turn could
      stream, which the caller's catch reports as served:false. */
  finish(served: boolean): Promise<void>
}

/**
 * The day's claim settles exactly once, whichever way the turn ends.
 * A claim taken but never settled holds its slot for the ledger's
 * 15-minute stale window — this guard exists so a throw between the
 * claim and the stream (context build, provider resolution) voids the
 * slot immediately instead of parking it. `settle` carries its own
 * error handling — a failed settle just lets the claim expire.
 */
export function claimSettler(
  settle: (claim: string, served: boolean) => Promise<unknown>,
): ClaimSettler {
  let held: string | null = null
  let done = false
  return {
    take(c) {
      if (!done) held = c
    },
    async finish(served) {
      if (done || !held) return
      done = true
      await settle(held, served).then(
        () => undefined,
        () => undefined,
      )
    },
  }
}

/* ── The fixed replies — Mira's own words, no model call ────────────── */

export type FixedKind = 'used_up' | 'paused' | 'crisis_limited' | 'invite_only'

/**
 * used_up — today's server turns are spent; names the reset in the
 * member's own time and what still works. No upsell, no price, no
 * nagging — there is no plan to buy yet. When the member's stored
 * zone was missing or unreadable the reset is Toronto's — the copy
 * says so instead of pretending to know "your time".
 * paused — the monthly ceiling: her server turns pause for everyone on
 * the free plan; what still works, plainly.
 */
export function fixedReply(
  lang: Lang,
  kind: 'used_up' | 'paused' | 'invite_only',
  opts?: { /** The member's zone fell back — the reset is Toronto's. */ torontoReset?: boolean },
): string {
  // invite_only — sign-up is open, the cloud AI isn't yet (ADR-0011):
  // said plainly, with what still works. No upsell, no waitlist push.
  if (kind === 'invite_only') {
    return lang === 'fr'
      ? 'Mes réponses dans le nuage sont sur invitation pour l’instant — la bibliothèque, les exercices et ton mode d’emploi fonctionnent toujours.'
      : 'My cloud replies are invite-only for now — the library, the exercises and the field guide all still work.'
  }
  if (kind === 'paused') {
    return lang === 'fr'
      ? 'Mes réponses serveur sont en pause pour l’instant — la bibliothèque, les exercices et ton mode d’emploi fonctionnent toujours.'
      : 'My server turns are paused for now — the library, the exercises and the field guide all still work.'
  }
  const reset =
    lang === 'fr'
      ? opts?.torontoReset
        ? 'elles reviennent à minuit, heure de Toronto'
        : 'elles reviennent à minuit, heure locale'
      : opts?.torontoReset
        ? 'they come back at midnight Toronto time'
        : 'they come back at midnight your time'
  return lang === 'fr'
    ? `Mes réponses serveur pour aujourd’hui sont épuisées — ${reset}. La bibliothèque, les exercices et ton mode d’emploi fonctionnent toujours.`
    : `My server turns for today are used up — ${reset}. The library, the exercises and the field guide all still work.`
}
