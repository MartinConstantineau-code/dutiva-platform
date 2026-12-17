/**
 * Calls (dutiva-platform ADR-0036): for the holder's own book, at the
 * internal tier only, each symbol's next move (buy, add, hold, wait, trim
 * or exit) with its levels, its size, the account it belongs in and the
 * reasons, built from the holder's own check-up and Charter (A6's
 * defaults when none is signed). Pure: the sweep gathers the inputs and
 * writes the result (AGENTS.md rule 3).
 *
 * Weeks to months, on daily closes. No method reliably times a market:
 * a call applies the holder's plan every day and keeps score (phase 2),
 * so the holder can see whether it helps.
 */
import type { AssetClass, InvestThesis, MarketSnapshot } from "./types.ts";
import { assessExpectations } from "./expectations.ts";
import type { CharterBody, RegisteredAccount, Sleeve, Tier, TierCaps } from "./charterTypes.ts";
import { DEFAULT_TIERS, sleeveOf, tierOf } from "./charterRules.ts";
import { estimateCallTax, type CallTaxEstimate } from "./callTax.ts";

export type CallStance = "buy" | "add" | "hold" | "wait" | "trim" | "exit";

export type CallReasonCode =
  | "no_thesis"
  | "thesis_unchecked"
  | "thesis_drifting"
  | "thesis_broken"
  | "review_after_earnings"
  | "earnings_soon"
  | "plan_wait"
  | "at_cost_cap"
  | "no_budget"
  | "no_account"
  | "missing_data"
  | "expectations_stretched"
  | "expectations_supportive"
  | "uptrend"
  | "downtrend"
  | "stretched"
  | "entry_open"
  | "entry_waiting"
  | "below_trailing_line"
  | "over_market_cap"
  | "trim_ladder"
  | "trend_break"
  | "review_due"
  | "no_charter";

export interface CallReason {
  code: CallReasonCode;
  /** The observed value the reason rests on, when there is one. */
  value?: number | string | null;
  /** The line it was measured against. */
  limit?: number | string | null;
}

export type TrancheBasis =
  | "last_close"
  | "ma50"
  | "ma200"
  | "third_of_drop"
  | "two_thirds_of_drop"
  | "half_of_drop"
  | "full_drop"
  | "reclaim_ma50";

export interface CallTranche {
  n: number;
  /** The price that opens it, in the listing's currency. */
  level: number;
  basis: TrancheBasis;
  /** Opens at or below the level, or on a close back above it. */
  when: "at_or_below" | "close_above";
  open: boolean;
  /** Money for this tranche, in the book's base currency. */
  amountBase: number;
  /** Units at the level (whole for securities, to 6 places for crypto). */
  quantity: number;
}

export interface CallExitPlan {
  /** A close below this (listing currency) makes the call an exit, for review. */
  trailingLine: number | null;
  referenceHigh: number | null;
  normalDropPct: number;
  /** Market weight above which it trims, and the weight it trims to. */
  trimAbovePct: number;
  trimToPct: number;
  letRun: boolean;
  reviewDate: string | null;
  /** Non-registered sell context; registered accounts carry no estimate here. */
  tax: CallTaxEstimate | null;
}

export interface CallSize {
  /** New money the call may add, base currency; 0 when none. */
  budgetBase: number;
  bound: "cost_cap" | "sleeve" | "cash" | "none";
  tier: Tier;
  costCapPct: number;
  marketCapPct: number;
  /** Units to sell on a trim or an exit; null otherwise. */
  sellQuantity: number | null;
  /** Units held when the call was issued, for scoring a partial trim. */
  positionQuantity: number | null;
}

export type PlacementRule = "PL-1" | "PL-2" | "PL-3" | "PL-4" | "core" | "held" | "only_account";

export interface CallPlacement {
  accountId: string | null;
  accountType: RegisteredAccount | null;
  rule: PlacementRule | null;
  /** The type placement would choose, when the holder has no account of it. */
  prefers: RegisteredAccount | null;
  listingCurrency: string;
  /** The account's currency differs from the listing's: convert first. */
  conversion: boolean;
  /** Invest can draft an order there; a tracked-only (external) account can't. */
  orderable: boolean;
}

export interface Call {
  symbol: string;
  assetClass: AssetClass;
  stance: CallStance;
  reasons: CallReason[];
  entry: CallTranche[];
  exit: CallExitPlan | null;
  size: CallSize;
  placement: CallPlacement;
  /** No signed Charter: A6's default caps stood in. */
  defaultsUsed: boolean;
  /** Inputs the call needed and didn't have. */
  missing: string[];
  /** The sleeve benchmark and its close when the call was issued. */
  benchmark: { sleeve: Sleeve; symbol: string; mark: number | null } | null;
  /** The close the call was made on, listing currency. */
  mark: number | null;
  asOf: string | null;
}

/** A thesis without a normal drop: by size tier (ADR-0036, decision 4). */
export const DEFAULT_DROP_PCT: Record<Tier, number> = { t1: 25, t2: 35, t3: 45, t4: 60 };
/** Crypto keeps the same rules, with wider defaults for its deeper normal drops. */
export const DEFAULT_CRYPTO_DROP_PCT: Record<Tier, number> = { t1: 35, t2: 50, t3: 70, t4: 85 };
/** The track record's one benchmark per sleeve (ADR-0036 open question, decided). */
export const CALL_BENCHMARKS: Record<Sleeve, string> = {
  core: "XEQT.TO",
  conviction: "XQQ.TO",
  speculation: "IWM",
};
/** Above this 14-day RSI the first tranche waits for the second's level. */
export const STRETCHED_RSI = 75;
/** No entry this close to a report (calendar days, about 5 trading days). */
export const EARNINGS_QUIET_DAYS = 7;
/** Closes in a row under the 200-day average that, with a drifting thesis, trim half. */
export const TREND_BREAK_CLOSES = 10;
export const TRANCHES = 3;

export interface CallAccount {
  id: string;
  name: string;
  kind: "paper" | "live" | "external";
  currency: string;
  /** Cash in the book's base currency; null when it couldn't be converted. */
  cashBase: number | null;
  active: boolean;
}

/** One symbol's holding across accounts. */
export interface CallPosition {
  quantity: number;
  /** Average cost in the position's currency. */
  avgCost: number;
  /** The same cost in the listing's currency; null when no rate. */
  avgCostListing?: number | null;
  currency: string;
  /** The account holding most of it. */
  accountId: string;
  /** The part held in that account, when the book is spread across accounts. */
  accountQuantity?: number | null;
  accountAvgCost?: number | null;
  /** The same account cost in the listing's currency, when conversion exists. */
  accountAvgCostListing?: number | null;
  accountCostBase?: number | null;
  /** The first buy. */
  createdAt: string;
  valueBase: number | null;
  costBase: number | null;
}

export interface CallInput {
  symbol: string;
  assetClass: AssetClass;
  snap: MarketSnapshot | null;
  thesis: InvestThesis | null;
  position: CallPosition | null;
  bookValueBase: number | null;
  /** The book's base currency for tax context; CAD when unspecified. */
  baseCurrency?: string;
  /** Listing currency → base currency; null when no rate. */
  fxToBase: number | null;
  accounts: CallAccount[];
  charter: CharterBody | null;
  /** Room left in this holding's sleeve, base currency; null = no Charter or no sleeve. */
  sleeveRoomBase: number | null;
  /** A behaviour-contract wait is open (A8). */
  waitOpen: boolean;
  benchmark?: { sleeve: Sleeve; symbol: string; mark: number | null } | null;
  now: Date;
}

const quotedCurrency = (snap: MarketSnapshot | null): string | null => {
  const c = snap?.fundamentals?.currency;
  return typeof c === "string" && /^[A-Z]{3}$/.test(c) ? c : null;
};
const num = (s: string | number | null | undefined): number | null => {
  if (s === null || s === undefined || s === "") return null;
  const n = typeof s === "number" ? s : Number(s);
  return Number.isFinite(n) ? n : null;
};
const round = (n: number, dp: number) => Number(n.toFixed(dp));
const day = (d: Date) => d.toISOString().slice(0, 10);
const daysBetween = (fromIso: string, to: Date) =>
  (to.getTime() - new Date(fromIso).getTime()) / 86_400_000;

/** The account's registered type, read from its name (Invest accounts carry no type). */
export function accountTypeOf(name: string): RegisteredAccount {
  const n = name.toLowerCase();
  if (/\b(fhsa|celiapp)\b/.test(n)) return "fhsa";
  if (/\b(tfsa|celi)\b/.test(n)) return "tfsa";
  if (/\b(rrsp|reer|rrif|ferr|rsp)\b/.test(n)) return "rrsp";
  if (/\b(lira|crl|cri)\b/.test(n)) return "lira";
  return "nonreg";
}

/** The currency a symbol is quoted in: the feed's word first, else its suffix; crypto in US dollars. */
export function listingCurrencyOf(
  symbol: string,
  assetClass: AssetClass,
  quoted?: string | null,
): string {
  if (quoted) return quoted;
  if (assetClass === "crypto") return "USD";
  return /\.(TO|V|NE|CN)$/i.test(symbol) ? "CAD" : "USD";
}

function normalDrop(thesis: InvestThesis | null, tier: Tier, assetClass: AssetClass): number {
  const max = thesis?.expectedDrawdown?.maxPct;
  if (typeof max === "number" && max > 0 && max < 100) return max;
  return assetClass === "crypto" ? DEFAULT_CRYPTO_DROP_PCT[tier] : DEFAULT_DROP_PCT[tier];
}

function tierCaps(charter: CharterBody | null, tier: Tier): TierCaps {
  return charter?.positions?.tiers?.[tier] ?? DEFAULT_TIERS[tier];
}

/** A4.3: the account types to try, in order, and the rule that orders them. */
export function placementOrder(
  assetClass: AssetClass,
  thesis: InvestThesis | null,
  tier: Tier,
  snap: MarketSnapshot | null,
  listingCurrency: string,
): { order: RegisteredAccount[]; rule: PlacementRule } {
  if (assetClass === "crypto") return { order: ["nonreg"], rule: "PL-3" };
  const yieldPct = num((snap?.fundamentals?.dividendYield as number | string | undefined) ?? null);
  if (
    listingCurrency === "USD" &&
    yieldPct !== null &&
    yieldPct > 0 &&
    (assetClass === "equity" || assetClass === "etf")
  ) {
    return { order: ["rrsp", "tfsa", "nonreg"], rule: "PL-1" };
  }
  if (assetClass === "bond" || thesis?.intent === "income") {
    return { order: ["rrsp", "tfsa", "nonreg"], rule: "PL-4" };
  }
  if (
    tier === "t3" ||
    tier === "t4" ||
    thesis?.intent === "growth" ||
    thesis?.intent === "speculative"
  ) {
    return { order: ["tfsa", "nonreg"], rule: "PL-2" };
  }
  return { order: ["tfsa", "rrsp", "nonreg"], rule: "core" };
}

function place(input: CallInput, tier: Tier, listingCurrency: string): CallPlacement {
  /* A tracked-only account is never an order target, but it is where the
     holder's real money sits: a call may name it, marked not orderable. */
  const usable = input.accounts.filter((a) => a.active);
  const withCurrency = (
    a: CallAccount | undefined,
    rule: PlacementRule | null,
    prefers: RegisteredAccount | null,
  ): CallPlacement => ({
    accountId: a?.id ?? null,
    accountType: a ? accountTypeOf(a.name) : null,
    rule: a ? rule : null,
    prefers,
    listingCurrency,
    conversion: a ? a.currency !== listingCurrency : false,
    orderable: a ? a.kind !== "external" : false,
  });
  if (input.position) {
    const held = usable.find((a) => a.id === input.position!.accountId);
    if (held) return withCurrency(held, "held", null);
  }
  const { order, rule } = placementOrder(
    input.assetClass,
    input.thesis,
    tier,
    input.snap,
    listingCurrency,
  );
  const richest = (xs: CallAccount[]) =>
    [...xs].sort((a, b) => (b.cashBase ?? -1) - (a.cashBase ?? -1))[0];
  for (const type of order) {
    const of = usable.filter((a) => accountTypeOf(a.name) === type);
    if (of.length) return withCurrency(richest(of), rule, null);
  }
  /* Crypto held directly never goes in a registered account (PL-3). */
  if (input.assetClass === "crypto" || usable.length === 0)
    return withCurrency(undefined, null, order[0]);
  return withCurrency(richest(usable), "only_account", order[0]);
}

interface Entry {
  tranches: CallTranche[];
  reasons: CallReason[];
}

/** ADR-0036 decision 3: three tranches by trend. Levels in the listing's currency. */
export function entryTranches(
  price: number,
  snap: MarketSnapshot,
  tier: Tier,
  dropPct: number,
  budgetBase: number,
  fxToBase: number,
  crypto: boolean,
): Entry {
  const ma50 = num(snap.ma50);
  const ma200 = num(snap.ma200);
  const high = num(snap.week52High) ?? price;
  const rsi = snap.rsi14;
  const reasons: CallReason[] = [];
  const legs: Omit<CallTranche, "amountBase" | "quantity" | "n" | "open">[] = [];
  const trendLine = ma200 ?? ma50;
  if (trendLine === null) return { tranches: [], reasons };
  const below = (level: number, basis: TrancheBasis) =>
    legs.push({ level, basis, when: "at_or_below" });
  if (price >= trendLine) {
    reasons.push({ code: "uptrend", value: round(price, 4), limit: round(trendLine, 4) });
    const third = high * (1 - dropPct / 300);
    const twoThirds = high * (1 - (2 * dropPct) / 300);
    const t2 =
      ma50 !== null && ma50 < third
        ? { l: ma50, b: "ma50" as const }
        : { l: third, b: "third_of_drop" as const };
    const t3 =
      ma200 !== null && ma200 < twoThirds
        ? { l: ma200, b: "ma200" as const }
        : { l: twoThirds, b: "two_thirds_of_drop" as const };
    if (rsi !== null && rsi > STRETCHED_RSI) {
      reasons.push({ code: "stretched", value: round(rsi, 1), limit: STRETCHED_RSI });
      below(t2.l, t2.b);
    } else {
      below(price, "last_close");
    }
    below(t2.l, t2.b);
    below(t3.l, t3.b);
  } else {
    reasons.push({ code: "downtrend", value: round(price, 4), limit: round(trendLine, 4) });
    if (tier === "t1") {
      below(high * (1 - dropPct / 200), "half_of_drop");
      below(high * (1 - dropPct / 100), "full_drop");
      if (ma50 !== null) legs.push({ level: ma50, basis: "reclaim_ma50", when: "close_above" });
    } else if (ma50 !== null) {
      /* No tranche until the price reclaims its 50-day average; the
         uptrend's tranches follow from the sweep after that. */
      legs.push({ level: ma50, basis: "reclaim_ma50", when: "close_above" });
    }
  }
  const per = budgetBase / TRANCHES;
  const tranches = legs.map((leg, i) => {
    const levelBase = leg.level * fxToBase;
    const raw = levelBase > 0 ? per / levelBase : 0;
    const quantity = crypto ? Math.floor(raw * 1e6) / 1e6 : Math.floor(raw);
    const open = leg.when === "at_or_below" ? price <= leg.level * 1.000001 : price > leg.level;
    return {
      ...leg,
      n: i + 1,
      level: round(leg.level, 4),
      open,
      amountBase: round(per, 2),
      quantity,
    };
  });
  return { tranches, reasons };
}

/** One symbol's call. */
export function computeCall(input: CallInput): Call {
  const { snap, thesis, position, charter, now } = input;
  const reasons: CallReason[] = [];
  const missing: string[] = [];
  const tier = tierOf(thesis?.archetype ?? null, thesis?.intent ?? null);
  const caps = tierCaps(charter, tier);
  const dropPct = normalDrop(thesis, tier, input.assetClass);
  const price = num(snap?.price);
  if (price === null) missing.push("price");
  const held = position !== null && position.quantity > 0;
  const book = input.bookValueBase;
  const weightPct =
    held && book && position!.valueBase !== null
      ? (position!.valueBase / book) * 100
      : held
        ? null
        : 0;
  const costWeightPct =
    held && book && position!.costBase !== null
      ? (position!.costBase / book) * 100
      : held
        ? null
        : 0;
  const listingCurrency = listingCurrencyOf(input.symbol, input.assetClass, quotedCurrency(snap));
  const placement = place(input, tier, listingCurrency);
  const today = day(now);

  const letRun = (charter?.positions?.letRun ?? []).some(
    (l) => l.symbol === input.symbol && (!l.until || l.until >= today),
  );
  const ladder = (charter?.positions?.trimLadders ?? []).find((l) => l.symbol === input.symbol);
  const reviewDate = thesis?.nextReview?.date ?? null;

  let exit: CallExitPlan | null = null;
  if (held) {
    const closes = snap?.closes30d ?? [];
    const heldYear = daysBetween(position!.createdAt, now) >= 365;
    const high52 = num(snap?.week52High);
    /* The buy price only counts in the listing's currency, and never above
       the year's high: a cost above it is a currency or entry mix-up, not
       a high the holder lived through. */
    const costListing =
      position!.avgCostListing ?? (position!.currency === listingCurrency ? position!.avgCost : 0);
    const cost = high52 !== null ? Math.min(costListing, high52) : costListing;
    const recentHigh = Math.max(cost, ...(closes.length ? closes : [0]), price ?? 0);
    const referenceHigh = heldYear ? (high52 ?? recentHigh) : recentHigh;
    exit = {
      trailingLine: referenceHigh > 0 ? round(referenceHigh * (1 - dropPct / 100), 4) : null,
      referenceHigh: referenceHigh > 0 ? round(referenceHigh, 4) : null,
      normalDropPct: dropPct,
      trimAbovePct: ladder?.abovePct ?? caps.marketCapPct,
      trimToPct: ladder?.trimToPct ?? caps.costCapPct,
      letRun,
      reviewDate,
      tax: null,
    };
  }

  const size: CallSize = {
    budgetBase: 0,
    bound: "none",
    tier,
    costCapPct: caps.costCapPct,
    marketCapPct: caps.marketCapPct,
    sellQuantity: null,
    positionQuantity: position?.quantity ?? null,
  };
  const call = (stance: CallStance, entry: CallTranche[] = []): Call => {
    if (
      size.sellQuantity !== null &&
      position?.accountQuantity != null &&
      size.sellQuantity > position.accountQuantity
    ) {
      size.sellQuantity = units(Math.min(size.sellQuantity, position.accountQuantity));
    }
    return {
      symbol: input.symbol,
      assetClass: input.assetClass,
      stance,
      reasons,
      entry,
      exit: exit
        ? {
            ...exit,
            tax: estimateCallTax({
              held,
              accountType: placement.accountType,
              sellQuantity: size.sellQuantity,
              position,
              listingCurrency,
              price,
              priceBase,
              baseCurrency: input.baseCurrency ?? "CAD",
              now,
            }),
          }
        : null,
      size,
      placement,
      benchmark: input.benchmark ?? null,
      defaultsUsed: !charter,
      missing,
      mark: price,
      asOf: snap?.asOf ?? null,
    };
  };
  const priceBase = price !== null && input.fxToBase !== null ? price * input.fxToBase : null;
  const units = (n: number) =>
    input.assetClass === "crypto" ? Math.floor(n * 1e6) / 1e6 : Math.floor(n);

  /* ── Exits first (decision 4), in order ── */
  if (held) {
    if (thesis?.status === "broken") {
      reasons.push({ code: "thesis_broken" });
      size.sellQuantity = position!.quantity;
      return call("exit");
    }
    if (price !== null && exit!.trailingLine !== null && price < exit!.trailingLine) {
      reasons.push({
        code: "below_trailing_line",
        value: round(price, 4),
        limit: exit!.trailingLine,
      });
      size.sellQuantity = position!.quantity;
      return call("exit");
    }
    if (weightPct !== null && weightPct > exit!.trimAbovePct && !letRun) {
      reasons.push({
        code: ladder ? "trim_ladder" : "over_market_cap",
        value: round(weightPct, 2),
        limit: exit!.trimAbovePct,
      });
      /* A6's template caps aren't the holder's plan: without a signed
         Charter an over-cap is a review, never a trim (A6: a market cap
         triggers a review, not a sale). */
      if (!charter) {
        reasons.push({ code: "no_charter" });
        return call("hold");
      }
      if (book && priceBase) {
        size.sellQuantity = units((((weightPct - exit!.trimToPct) / 100) * book) / priceBase);
      }
      return call("trim");
    }
    const ma200 = num(snap?.ma200);
    const closes = snap?.closes30d ?? [];
    if (
      thesis?.status === "drifting" &&
      ma200 !== null &&
      closes.length >= TREND_BREAK_CLOSES &&
      closes.slice(-TREND_BREAK_CLOSES).every((c) => c < ma200)
    ) {
      reasons.push({ code: "trend_break", value: TREND_BREAK_CLOSES, limit: round(ma200, 4) });
      size.sellQuantity = units(position!.quantity / 2);
      return call("trim");
    }
    if (reviewDate && reviewDate < today && thesis?.nextReview?.kind !== "earnings") {
      reasons.push({ code: "review_due", value: reviewDate });
      return call("hold");
    }
  }

  /* ── Entry (decision 3): its gates, then the size, then the tranches ── */
  const notNow = (
    code: CallReasonCode,
    value?: number | string | null,
    limit?: number | string | null,
  ) => {
    reasons.push({
      code,
      ...(value !== undefined ? { value } : {}),
      ...(limit !== undefined ? { limit } : {}),
    });
    return call(held ? "hold" : "wait");
  };
  if (!thesis) return notNow("no_thesis");
  if (thesis.status === "broken") return notNow("thesis_broken");
  if (thesis.status === "unscanned") return notNow("thesis_unchecked");
  if (thesis.status === "drifting") return notNow("thesis_drifting");
  const next = thesis.nextReview;
  if (next?.kind === "earnings" && next.date) {
    const reviewed = thesis.lastReview?.at ?? thesis.reaffirmedAt ?? thesis.createdAt;
    if (next.date < today && reviewed.slice(0, 10) < next.date) {
      return notNow("review_after_earnings", reviewed.slice(0, 10), next.date);
    }
    if (next.date >= today && daysBetween(next.date, now) > -EARNINGS_QUIET_DAYS) {
      return notNow("earnings_soon", next.date);
    }
  }
  if (input.waitOpen) return notNow("plan_wait");
  if (costWeightPct !== null && costWeightPct >= caps.costCapPct) {
    return notNow("at_cost_cap", round(costWeightPct, 2), caps.costCapPct);
  }
  if (price === null || !snap || input.fxToBase === null) {
    if (input.fxToBase === null) missing.push("fx");
    return notNow("missing_data");
  }
  if (num(snap.ma200) === null) missing.push("ma200");
  if (num(snap.ma50) === null) missing.push("ma50");

  /* Positioning evidence, never thesis evidence: a fragile gap blocks a
     fresh entry; a favorable one only supports it. */
  const expectations = input.assetClass === "equity" ? assessExpectations(snap.fundamentals) : null;
  if (input.assetClass === "equity") {
    if (!expectations || expectations.expectationGap === "unknown") missing.push("estimates");
    if (expectations?.expectationGap === "fragile") {
      return notNow("expectations_stretched", expectations.expectationScore);
    }
  }

  /* Size (decision 5): the cost cap, then the sleeve, then the account's cash. */
  const limits: { bound: CallSize["bound"]; v: number }[] = [];
  if (book !== null) {
    const costNow = held ? (position!.costBase ?? 0) : 0;
    limits.push({ bound: "cost_cap", v: Math.max(0, (caps.costCapPct / 100) * book - costNow) });
  }
  if (input.sleeveRoomBase !== null)
    limits.push({ bound: "sleeve", v: Math.max(0, input.sleeveRoomBase) });
  const account = input.accounts.find((a) => a.id === placement.accountId);
  if (!account) return notNow("no_account");
  if (account.cashBase !== null) limits.push({ bound: "cash", v: Math.max(0, account.cashBase) });
  const tightest = limits.sort((a, b) => a.v - b.v)[0];
  size.budgetBase = tightest ? round(tightest.v, 2) : 0;
  size.bound = tightest?.bound ?? "none";
  if (size.budgetBase <= 0) return notNow("no_budget", size.bound);

  const entry = entryTranches(
    price,
    snap,
    tier,
    dropPct,
    size.budgetBase,
    input.fxToBase,
    input.assetClass === "crypto",
  );
  reasons.push(...entry.reasons);
  if (expectations?.expectationGap === "favorable") {
    reasons.push({ code: "expectations_supportive", value: expectations.expectationScore });
  }
  if (entry.tranches.length === 0) return notNow("missing_data");
  if (entry.tranches.some((t) => t.open && t.quantity > 0)) {
    reasons.push({ code: "entry_open" });
    return call(held ? "add" : "buy", entry.tranches);
  }
  reasons.push({ code: "entry_waiting" });
  return call(held ? "hold" : "wait", entry.tranches);
}

export interface CallsBookPosition {
  symbol: string;
  assetClass: AssetClass;
  quantity: number;
  avgCost: number;
  currency: string;
  accountId: string;
  createdAt: string;
  valueBase: number | null;
  costBase: number | null;
}

export interface CallsBookInput {
  positions: CallsBookPosition[];
  watch: { symbol: string; assetClass: AssetClass }[];
  snapshots: Map<string, MarketSnapshot>;
  findSnapshot: (symbol: string, assetClass: AssetClass) => MarketSnapshot | null;
  theses: InvestThesis[];
  accounts: CallAccount[];
  totalValueBase: number | null;
  /** The book's base currency for tax context. */
  baseCurrency?: string;
  charter: CharterBody | null;
  waitOpen: boolean;
  /** A currency's rate into the book's base; null when there is none. */
  fxToBase: (ccy: string) => number | null;
  now: Date;
}

/** Every symbol the holder owns, watches or has a check-up for, one call each. */
export function computeCalls(input: CallsBookInput): Call[] {
  const key = (s: string, c: string) => `${c}:${s}`;
  const held = new Map<string, CallsBookPosition & { valueMax: number }>();
  for (const p of input.positions) {
    if (!(p.quantity > 0)) continue;
    const k = key(p.symbol, p.assetClass);
    const prev = held.get(k);
    if (!prev) {
      held.set(k, { ...p, valueMax: p.valueBase ?? 0 });
      continue;
    }
    const qty = prev.quantity + p.quantity;
    prev.avgCost =
      qty > 0 ? (prev.avgCost * prev.quantity + p.avgCost * p.quantity) / qty : prev.avgCost;
    prev.quantity = qty;
    prev.valueBase =
      prev.valueBase !== null && p.valueBase !== null ? prev.valueBase + p.valueBase : null;
    prev.costBase =
      prev.costBase !== null && p.costBase !== null ? prev.costBase + p.costBase : null;
    if (p.createdAt < prev.createdAt) prev.createdAt = p.createdAt;
    if ((p.valueBase ?? 0) > prev.valueMax) {
      prev.valueMax = p.valueBase ?? 0;
      prev.accountId = p.accountId;
    }
  }
  const symbols = new Map<string, { symbol: string; assetClass: AssetClass }>();
  for (const p of held.values()) symbols.set(key(p.symbol, p.assetClass), p);
  for (const w of input.watch) symbols.set(key(w.symbol, w.assetClass), w);
  for (const t of input.theses) symbols.set(key(t.symbol, t.assetClass), t);

  /* Sleeve room (A5): target share of the book less what the sleeve holds. */
  const sleeveValue = new Map<Sleeve, number>();
  const thesisOf = (s: string, c: string) =>
    input.theses.find((t) => t.symbol === s && t.assetClass === c) ?? null;
  for (const p of held.values()) {
    const sleeve = sleeveOf(thesisOf(p.symbol, p.assetClass)?.intent ?? null);
    if (sleeve && p.valueBase !== null)
      sleeveValue.set(sleeve, (sleeveValue.get(sleeve) ?? 0) + p.valueBase);
  }
  const roomOf = (sleeve: Sleeve | null): number | null => {
    const policy = sleeve ? input.charter?.allocation?.sleeves?.[sleeve] : undefined;
    if (!policy || input.totalValueBase === null) return null;
    return (policy.targetPct / 100) * input.totalValueBase - (sleeveValue.get(sleeve!) ?? 0);
  };

  const out: Call[] = [];
  for (const { symbol, assetClass } of [...symbols.values()].sort((a, b) =>
    a.symbol.localeCompare(b.symbol),
  )) {
    if (assetClass === "cash") continue;
    const k = key(symbol, assetClass);
    const p = held.get(k) ?? null;
    const thesis = thesisOf(symbol, assetClass);
    const snap = input.findSnapshot(symbol, assetClass);
    const sleeve = sleeveOf(thesis?.intent ?? null);
    const benchSymbol = sleeve ? CALL_BENCHMARKS[sleeve] : null;
    const benchSnap = benchSymbol ? input.findSnapshot(benchSymbol, "etf") : null;
    const benchmark =
      sleeve && benchSymbol ? { sleeve, symbol: benchSymbol, mark: num(benchSnap?.price) } : null;
    const listing = listingCurrencyOf(symbol, assetClass, quotedCurrency(snap));
    const toBase = input.fxToBase(listing);
    const costToBase = p ? input.fxToBase(p.currency) : null;
    const accountRows = p
      ? input.positions.filter(
          (x) => x.symbol === symbol && x.assetClass === assetClass && x.accountId === p.accountId,
        )
      : [];
    const accountQuantity = accountRows.reduce((sum, x) => sum + x.quantity, 0);
    const accountCost = accountRows.reduce((sum, x) => sum + x.avgCost * x.quantity, 0);
    const accountCostBase = accountRows.every((x) => x.costBase !== null)
      ? accountRows.reduce((sum, x) => sum + x.costBase!, 0)
      : null;
    out.push(
      computeCall({
        symbol,
        assetClass,
        snap,
        thesis,
        position: p
          ? {
              quantity: p.quantity,
              avgCost: p.avgCost,
              avgCostListing:
                toBase && costToBase !== null ? (p.avgCost * costToBase) / toBase : null,
              currency: p.currency,
              accountId: p.accountId,
              accountQuantity,
              accountAvgCost: accountQuantity > 0 ? accountCost / accountQuantity : null,
              accountAvgCostListing:
                accountQuantity > 0 && toBase && costToBase !== null
                  ? ((accountCost / accountQuantity) * costToBase) / toBase
                  : null,
              accountCostBase,
              createdAt: p.createdAt,
              valueBase: p.valueBase,
              costBase: p.costBase,
            }
          : null,
        bookValueBase: input.totalValueBase,
        baseCurrency: input.baseCurrency,
        fxToBase: toBase,
        accounts: input.accounts,
        charter: input.charter,
        sleeveRoomBase: roomOf(sleeveOf(thesis?.intent ?? null)),
        waitOpen: input.waitOpen,
        benchmark,
        now: input.now,
      }),
    );
  }
  return out;
}

export interface CallOrderDraft {
  accountId: string;
  assetClass: AssetClass;
  symbol: string;
  side: "buy" | "sell";
  quantity: number;
  requestedPrice: number | null;
  dedupeKey: string;
}

/**
 * The order a crossed call drafts (ADR-0036, phase 2). Only the first open
 * tranche goes forward — the deeper tranches still wait their turn — and a
 * tracked-only account never receives one. The row remains a draft for the
 * holder's yes; execution keeps execute-order's Charter gate.
 */
export function callOrderDrafts(c: Call, now: Date): CallOrderDraft[] {
  if (!c.placement.orderable || !c.placement.accountId) return [];
  const day = now.toISOString().slice(0, 10);
  const base = `call:${c.assetClass}:${c.symbol}`;
  if ((c.stance === "buy" || c.stance === "add") && c.entry.length > 0) {
    const t = c.entry.find((x) => x.open && x.quantity > 0);
    if (!t) return [];
    return [
      {
        accountId: c.placement.accountId,
        assetClass: c.assetClass,
        symbol: c.symbol,
        side: "buy",
        quantity: t.quantity,
        requestedPrice: t.level,
        dedupeKey: `${base}:buy:t${t.n}:${day}`,
      },
    ];
  }
  if (
    (c.stance === "trim" || c.stance === "exit") &&
    c.size.sellQuantity !== null &&
    c.size.sellQuantity > 0
  ) {
    return [
      {
        accountId: c.placement.accountId,
        assetClass: c.assetClass,
        symbol: c.symbol,
        side: "sell",
        quantity: c.size.sellQuantity,
        requestedPrice: c.mark,
        dedupeKey: `${base}:sell:${c.stance}:${day}`,
      },
    ];
  }
  return [];
}

/** What a stored call is compared on, so an unchanged call isn't rewritten. */
export function callFingerprint(c: Call): string {
  /* The verdict's content, not the marks it was measured at: a same call
     keeps its scoring baseline while prices move, but a changed level,
     reason, size, account or benchmark identity is a new call. Tax amounts
     are context attached to that verdict, not a verdict change in themselves. */
  return JSON.stringify([
    c.stance,
    c.reasons,
    c.entry.map((t) => [t.n, t.level, t.basis, t.when, t.open, t.amountBase, t.quantity]),
    c.exit && [
      c.exit.trailingLine,
      c.exit.referenceHigh,
      c.exit.normalDropPct,
      c.exit.trimAbovePct,
      c.exit.trimToPct,
      c.exit.letRun,
      c.exit.reviewDate,
    ],
    [
      c.size.budgetBase,
      c.size.bound,
      c.size.tier,
      c.size.costCapPct,
      c.size.marketCapPct,
      c.size.sellQuantity,
      c.size.positionQuantity,
    ],
    [
      c.placement.accountId,
      c.placement.accountType,
      c.placement.rule,
      c.placement.prefers,
      c.placement.listingCurrency,
      c.placement.conversion,
      c.placement.orderable,
    ],
    c.benchmark && [c.benchmark.sleeve, c.benchmark.symbol],
    c.defaultsUsed,
    c.missing,
  ]);
}
