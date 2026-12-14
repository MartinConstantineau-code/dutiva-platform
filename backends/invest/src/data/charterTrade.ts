/**
 * The out-of-plan trade protocol (docs/CHARTER.md A8.2, D34): which of the
 * Charter's rules a trade breaks, the holder's own words to show before it,
 * the reason it needs and the date its cooling-off ends — plus the
 * guardrails of A8.3 and the break-glass of A8.4 (D38). One module for
 * invest-bot's execute-order and the Trades page, so the flag the holder
 * sees and the gate the server applies never disagree.
 */
import type { CharterLive, CharterLiveExact } from "./charterLive.ts";
import type { CharterBody, CharterOverride, PlanBreak } from "./charterTypes.ts";
import { firedPrecommitment } from "./charterEval.ts";
import { sleeveOf, tierOf } from "./charterRules.ts";
import { wordCount } from "./charterSign.ts";
import { snapshotStale } from "./freshness.ts";
import { decAdd, decCmp, decDiv, decimalText, decMul, decRound, decSub } from "./fx.ts";

export { wordCount };

/** A reason in a full sentence or two, not a shrug (A8.2). */
export const OVERRIDE_MIN_WORDS = 20;
/** When the decision log asks how an override played out (A10.2). */
export const OVERRIDE_CHECK_DAYS = 90;
const HOUR = 3_600_000;
const DAY = 24 * HOUR;

export interface TradeCheck {
  body: CharterBody;
  side: "buy" | "sell";
  symbol: string;
  /** What the trade moves, base currency — null when it can't be priced. */
  valueBase: string | null;
  live: CharterLiveExact;
  drawdownPct: number | string | null;
}

/** The rules this trade breaks — empty when it's part of the plan. */
export function planBreaks(input: TradeCheck): PlanBreak[] {
  const { body, live } = input;
  const sym = input.symbol.toUpperCase();
  const out: PlanBreak[] = [];
  if (input.side === "sell") {
    const fired = firedPrecommitment(body, input.drawdownPct);
    if (fired && input.drawdownPct !== null)
      out.push({ key: "drawdown_sell", precommitmentId: fired.id, drawdownPct: input.drawdownPct });
    return out;
  }
  const bet = live.bets.find((b) => b.symbol.toUpperCase() === sym);
  // New money can bring a holding up to its tier's cap at cost (A6).
  const tier = tierOf(bet?.archetype ?? null, bet?.role ?? null);
  const limitPct = body.positions.tiers[tier].costCapPct;
  const held = live.positions
    .filter((p) => p.symbol.toUpperCase() === sym)
    // At cost: what was paid, not what it's worth now — drift is the market cap's job.
    .reduce((s, p) => decAdd(s, p.costBase ?? p.valueBase ?? "0"), "0");
  if (input.valueBase !== null && decCmp(input.valueBase, "0") > 0) {
    // Cash is in the portfolio already, so a buy moves value, it doesn't add it.
    const whole = live.portfolioValue ?? decAdd(live.investable ?? "0", input.valueBase);
    if (decCmp(whole, "0") > 0) {
      const after = decAdd(held, input.valueBase);
      const afterPct = decMul(decDiv(after, whole), "100");
      const limit = decimalText(limitPct);
      if (limit !== null && decCmp(afterPct, limit) > 0) {
        out.push({ key: "tier_cap", symbol: sym, tier, limitPct: limit, afterPct });
      }
    }
  }
  const sleeve = sleeveOf(bet?.role);
  if ((sleeve === "conviction" || sleeve === "speculation") && bet?.status !== "healthy")
    out.push({ key: "unchecked", symbol: sym });
  return out;
}

/** The holder's own words for these breaks, deepest first: the
    pre-commitment that fired, the sleeve's reason, the rehearsal's reason. */
export function ownWords(
  body: CharterBody,
  breaks: PlanBreak[],
  live?: CharterLive | CharterLiveExact,
): string[] {
  const out: string[] = [];
  for (const b of breaks) {
    if (b.key === "drawdown_sell") {
      out.push(
        body.behaviour.precommitments.find((p) => p.id === b.precommitmentId)?.myWords ?? "",
      );
    } else if ("symbol" in b) {
      const bet = live?.bets.find((x) => x.symbol.toUpperCase() === b.symbol);
      const sleeve = sleeveOf(bet?.role);
      if (sleeve) out.push(body.allocation.sleeves[sleeve].reason);
    }
  }
  if (breaks.length) out.push(body.rehearsal.reason);
  return [...new Set(out.map((w) => w.trim()).filter(Boolean))];
}

/** The holder's cooling-off, in hours, inside the Charter's 24–72 (A8.2). */
export function coolingOffHours(body: CharterBody): number {
  const h = Number(body.behaviour.coolingOffHours);
  return Number.isFinite(h) ? Math.min(72, Math.max(24, h)) : 48;
}

export interface OrderOverrideState {
  coolingUntil: string | null;
  overrideReason: string | null;
}

export type OverridePlan =
  /** Part of the plan — execute as usual. */
  | { ok: true; step: "in_plan" }
  /** Reason accepted: record it and wait until the date. */
  | { ok: true; step: "start"; coolingUntil: string }
  /** The wait is over: execute and log the override. */
  | { ok: true; step: "go"; override: CharterOverride; checkAt: string }
  | {
      ok: false;
      error: "out_of_plan" | "reason_short" | "cooling";
      breaks: PlanBreak[];
      coolingUntil?: string;
    };

/** What execute-order does with an order the Charter would flag. The
    wait is a date the holder comes back after, never a countdown (§3). */
export function planOverride(input: {
  body: CharterBody;
  breaks: PlanBreak[];
  order: OrderOverrideState;
  /** The reason sent with this attempt, if any. */
  reason?: string | null;
  what: string;
  now: Date;
}): OverridePlan {
  const { breaks, order, now } = input;
  if (!breaks.length) return { ok: true, step: "in_plan" };
  if (!order.coolingUntil) {
    const reason = input.reason?.trim() ?? "";
    if (!reason) return { ok: false, error: "out_of_plan", breaks };
    if (wordCount(reason) < OVERRIDE_MIN_WORDS) return { ok: false, error: "reason_short", breaks };
    const until = new Date(now.getTime() + coolingOffHours(input.body) * HOUR).toISOString();
    return { ok: true, step: "start", coolingUntil: until };
  }
  if (Date.parse(order.coolingUntil) > now.getTime())
    return { ok: false, error: "cooling", breaks, coolingUntil: order.coolingUntil };
  return {
    ok: true,
    step: "go",
    override: {
      id: crypto.randomUUID(),
      at: now.toISOString(),
      what: input.what,
      reason: order.overrideReason ?? "",
    },
    checkAt: new Date(now.getTime() + OVERRIDE_CHECK_DAYS * DAY).toISOString().slice(0, 10),
  };
}

// ---------- A8.3 — the guardrails ----------

/** The book's zone, like torontoDate (bookkeeping) — the fallback when
    the Charter's quiet hours carry no zone of their own. */
export const HOLDER_TZ = "America/Toronto";

/** Is `tz` a named zone Intl accepts? A bad name ("Mars/Olympus", "")
    throws a RangeError — the gate must never see one raw. A bare offset
    ("-05:00") parses but isn't a zone — it has no DST rules, so it fails
    too; the builder only ever writes the device's IANA name. */
export const validTz = (tz: string | null | undefined): tz is string => {
  if (!tz || /^[+-]\d{1,2}:?\d{2}$/.test(tz)) return false;
  try {
    new Intl.DateTimeFormat("en-CA", { timeZone: tz });
    return true;
  } catch {
    return false;
  }
};

/** The zone the guardrails keep: the one the holder set quiet hours in,
    else the book's — so the monthly cap's calendar boundary follows the
    same clock (A8.3, D38). An invalid stored name falls back to the
    book's too — trading must not break on a stray zone (CH25 flags it). */
export const guardrailTz = (body: CharterBody): string => {
  const tz = body.behaviour.guardrails.quietHours.tz;
  return validTz(tz) ? tz : HOLDER_TZ;
};

function holderParts(now: Date, tz: string = HOLDER_TZ): { y: number; mo: number; min: number } {
  const p = new Intl.DateTimeFormat("en-CA", {
    timeZone: tz,
    year: "numeric",
    month: "2-digit",
    hour: "2-digit",
    minute: "2-digit",
    hourCycle: "h23",
  }).formatToParts(now);
  const get = (t: string) => Number(p.find((x) => x.type === t)?.value ?? 0);
  return { y: get("year"), mo: get("month"), min: get("hour") * 60 + get("minute") };
}

/** The holder's calendar month a stamp lands in ("2026-11"), null when
    the stamp won't parse — the monthly cap is a calendar count in the
    guardrails' zone (A8.3). */
export function holderMonthKey(iso: string, tz: string = HOLDER_TZ): string | null {
  if (!Number.isFinite(Date.parse(iso))) return null;
  const { y, mo } = holderParts(new Date(iso), tz);
  return `${y}-${String(mo).padStart(2, "0")}`;
}

/** How many plan overrides the log holds this calendar month, in the
    guardrails' zone. The cap is on out-of-plan trades (A8.3): break
    glass doesn't spend the allowance, and an order counts once however
    many of its rows landed. */
export function overridesThisMonth(
  rows: { kind: string; createdAt: string; guardrail?: string | null; orderId?: string | null }[],
  now: Date,
  tz: string = HOLDER_TZ,
): number {
  const m = holderMonthKey(now.toISOString(), tz);
  const seen = new Set<string>();
  let n = 0;
  for (const r of rows) {
    if (r.kind !== "override" || r.guardrail || holderMonthKey(r.createdAt, tz) !== m) continue;
    if (r.orderId) {
      if (seen.has(r.orderId)) continue;
      seen.add(r.orderId);
    }
    n++;
  }
  return n;
}

const hhmm = (s: string): number | null => {
  const m = /^(\d{1,2}):(\d{2})/.exec(s);
  if (!m) return null;
  const v = Number(m[1]) * 60 + Number(m[2]);
  return v < 1440 ? v : null;
};

/** Inside the quiet window, on the holder's clock? A window past midnight
    wraps — 23:00→07:00 covers 23:00–24:00 and 00:00–07:00. Equal ends
    mean the whole day. */
export function quietHoursActive(
  from: string,
  to: string,
  now: Date,
  tz: string = HOLDER_TZ,
): boolean {
  const f = hhmm(from);
  const t = hhmm(to);
  if (f === null || t === null) return false;
  if (f === t) return true;
  const min = holderParts(now, tz).min;
  return f < t ? min >= f && min < t : min >= f || min < t;
}

/** What the guardrail checks need that planBreaks' book doesn't carry:
    the month's log count, the symbol's price history, its freshest
    headline, and the check-up's deal-breaker state. */
export interface GuardrailContext {
  now: Date;
  /** Server-written override rows this calendar month (holder's zone). */
  overridesThisMonth: number;
  /** The symbol's daily closes, oldest first — null when no row stores any. */
  closes30d: (number | string)[] | null;
  snapshotAsOf: string | null;
  snapshotSource: string | null;
  assetClass: string;
  /** The newest headline tagged to the symbol in invest_market_news. */
  newsAt: string | null;
  /** The symbol is already a position — momentum only gates a NEW buy. */
  held: boolean;
  /** A check-up deal-breaker fired — the headline guardrail's exception. */
  dealBreaker: boolean;
}

/** closes_30d is 30 days of history — a momentum window past it can never
    resolve, so the builder caps days at 30 (CH24) and the gate trusts the
    data, never the field alone. */
export const MOMENTUM_MAX_DAYS = 30;

/** The guardrails this trade breaks right now. An empty answer means the
    trade is clear of every rule the Charter switched on — the margin one
    is always kept (the app has no margin, options or leverage orders), so
    there is nothing to check. */
export function guardrailBreaks(input: {
  body: CharterBody;
  /** The out-of-plan breaks — the monthly cap guards those only. */
  breaks: PlanBreak[];
  side: "buy" | "sell";
  symbol: string;
  ctx: GuardrailContext;
}): PlanBreak[] {
  const g = input.body.behaviour.guardrails;
  const { ctx } = input;
  const sym = input.symbol.toUpperCase();
  const out: PlanBreak[] = [];
  if (
    input.breaks.length > 0 &&
    g.maxOutOfPlanPerMonth !== null &&
    ctx.overridesThisMonth >= g.maxOutOfPlanPerMonth
  )
    out.push({ key: "monthly_limit", limit: g.maxOutOfPlanPerMonth, used: ctx.overridesThisMonth });
  if (input.side === "buy" && !ctx.held && g.momentum.on) {
    // Malformed numbers never read as "no rule" — they read as unknown.
    const days = Number.isFinite(g.momentum.days)
      ? Math.min(MOMENTUM_MAX_DAYS, Math.max(1, Math.floor(g.momentum.days)))
      : MOMENTUM_MAX_DAYS;
    const risePct = Number.isFinite(g.momentum.risePct) ? g.momentum.risePct : null;
    const stale =
      ctx.snapshotAsOf === null ||
      snapshotStale(ctx.snapshotAsOf, ctx.assetClass, ctx.snapshotSource ?? "", ctx.now, sym);
    if (!ctx.closes30d || ctx.closes30d.length < days + 1 || stale || risePct === null) {
      out.push({ key: "momentum_unknown", symbol: sym, days, risePct: risePct ?? 0 });
    } else {
      const latest = decimalText(ctx.closes30d[ctx.closes30d.length - 1]);
      const past = decimalText(ctx.closes30d[ctx.closes30d.length - 1 - days]);
      if (latest === null || past === null || decCmp(past, "0") <= 0) {
        out.push({ key: "momentum_unknown", symbol: sym, days, risePct });
      } else {
        const rose = decMul(decSub(decDiv(latest, past), "1"), "100");
        const limit = decimalText(risePct);
        // Exactly the line counts; nothing below it is dusted across.
        if (limit !== null && decCmp(rose, limit) >= 0) {
          out.push({
            key: "momentum",
            symbol: sym,
            days,
            risePct: limit,
            rosePct: decRound(rose, 2),
          });
        }
      }
    }
  }
  if (g.headlineHours !== null && ctx.newsAt && !ctx.dealBreaker) {
    const age = ctx.now.getTime() - Date.parse(ctx.newsAt);
    if (age >= 0 && age <= g.headlineHours * HOUR)
      out.push({ key: "headline", symbol: sym, hours: g.headlineHours });
  }
  if (
    g.quietHours.on &&
    quietHoursActive(g.quietHours.from, g.quietHours.to, ctx.now, guardrailTz(input.body))
  )
    out.push({ key: "quiet_hours", from: g.quietHours.from, to: g.quietHours.to });
  return out;
}

// ---------- A8.4 — break glass ----------

/** One granted pass: the guardrail's key and the holder's reason. */
export interface GlassGrant {
  key: string;
  reason: string;
}

/** A8.4 sets no other bar, so the out-of-plan reason's 20 words apply. */
export const glassOk = (reason: string | null | undefined): boolean =>
  wordCount(reason?.trim() ?? "") >= OVERRIDE_MIN_WORDS;

export type TradePlan =
  | { ok: true; step: "in_plan" }
  | { ok: true; step: "start"; coolingUntil: string }
  /** Go: the out-of-plan override to log (null when the trade was in
      plan) and the glass passes to log, one per guardrail. */
  | { ok: true; step: "go"; override: CharterOverride | null; checkAt: string; glass: GlassGrant[] }
  | {
      ok: false;
      error: "out_of_plan" | "reason_short" | "cooling" | "guardrail";
      breaks: PlanBreak[];
      glass: PlanBreak[];
      coolingUntil?: string;
      /** Guardrail keys still missing a reason. */
      needs: string[];
    };

/** What execute-order does with an order, plan and guardrails together:
    the cooling-off belongs to the out-of-plan part, break glass to the
    guardrail part — a trade that is both needs both (A8.4). Guardrails
    are judged at the moment the trade records, so they never block the
    wait's start. */
export function planTrade(input: {
  body: CharterBody;
  /** The out-of-plan breaks (planBreaks). */
  breaks: PlanBreak[];
  /** The guardrail breaks (guardrailBreaks). */
  glass: PlanBreak[];
  order: OrderOverrideState;
  reason?: string | null;
  /** Break-glass reasons, keyed by guardrail break key. */
  glassReasons?: Record<string, string> | null;
  what: string;
  now: Date;
}): TradePlan {
  const { breaks, glass, now } = input;
  const needs = glass.filter((b) => !glassOk(input.glassReasons?.[b.key])).map((b) => b.key);
  const grants = glass.map((b) => ({ key: b.key, reason: input.glassReasons?.[b.key] ?? "" }));
  if (!breaks.length) {
    if (!glass.length) return { ok: true, step: "in_plan" };
    if (needs.length) return { ok: false, error: "guardrail", breaks, glass, needs };
    return {
      ok: true,
      step: "go",
      override: null,
      checkAt: new Date(now.getTime() + OVERRIDE_CHECK_DAYS * DAY).toISOString().slice(0, 10),
      glass: grants,
    };
  }
  const plan = planOverride({ ...input, breaks });
  if (!plan.ok) return { ...plan, glass, needs };
  if (plan.step === "start" || plan.step === "in_plan") return plan;
  // The wait is over — the guardrails judged at the moment it records.
  if (needs.length) return { ok: false, error: "guardrail", breaks, glass, needs };
  return { ok: true, step: "go", override: plan.override, checkAt: plan.checkAt, glass: grants };
}
