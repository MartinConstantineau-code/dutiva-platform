/**
 * The Charter's computed numbers (docs/CHARTER.md A1–A3): runway, savings
 * rate, each goal's required return and funded ratio, the shortfall
 * levers, the rehearsal's tolerance, capacity with its factors, and the
 * binding profile. Pure functions — the builder previews them, the server
 * recomputes them when it signs and checks.
 *
 * Nothing here picks for the holder: the levers are three numbers, never
 * a recommendation, and the profile comes from the rehearsal and the
 * formulas, never from Tally (Charter §5).
 */
import type {
  AssetMix,
  CashFlowPlan,
  CharterBody,
  CharterGoal,
  Rehearsal,
  RehearsalLevel,
  ReturnAssumptions,
  RiskProfile,
  StartingPosition,
} from "./charterTypes.ts";
import {
  decAdd,
  decCmp,
  decDiv,
  decMul,
  decPercent,
  decPow,
  decSub,
  decimalText,
} from "./fx.ts";

export const REHEARSAL_LEVELS: RehearsalLevel[] = [15, 25, 35, 50];

/** A3.4 — approximate equity share and the rehearsed drawdown limit. */
export const PROFILES: Record<
  RiskProfile,
  { equityMin: number; equityMax: number; drawdownPct: number }
> = {
  conservative: { equityMin: 20, equityMax: 40, drawdownPct: 15 },
  balanced: { equityMin: 40, equityMax: 65, drawdownPct: 25 },
  growth: { equityMin: 65, equityMax: 85, drawdownPct: 35 },
  aggressive: { equityMin: 85, equityMax: 100, drawdownPct: 50 },
};
export const PROFILE_ORDER: RiskProfile[] = ["conservative", "balanced", "growth", "aggressive"];

const DAY = 86_400_000;
const isNum = (n: number | null | undefined): n is number =>
  typeof n === "number" && Number.isFinite(n);

const exactInput = (v: number | string | null | undefined): string | null =>
  v === null || v === undefined ? null : decimalText(v);
const exactOut = (v: string | null): number | null => v === null ? null : Number(v);

/** Exact years from now until an ISO date; null without a date. */
export function yearsUntilExact(iso: string | null, now: Date = new Date()): string | null {
  if (!iso) return null;
  const t = Date.parse(iso);
  if (Number.isNaN(t)) return null;
  return decDiv(String(t - now.getTime()), "31557600000");
}

/** Years from now until an ISO date; null without a date. */
export function yearsUntil(iso: string | null, now: Date = new Date()): number | null {
  return exactOut(yearsUntilExact(iso, now));
}

/** A1 — exact months of essential spending the emergency cash covers. */
export function emergencyRunwayExact(p: StartingPosition): string | null {
  const cash = exactInput(p.emergencyCash);
  const spend = exactInput(p.essentialSpendMonthly);
  if (cash === null || spend === null || decCmp(spend, "0") <= 0) return null;
  return decDiv(cash, spend);
}

/** A1 — months of essential spending the emergency cash covers. */
export function emergencyRunway(p: StartingPosition): number | null {
  return exactOut(emergencyRunwayExact(p));
}

/** A7 — exact planned contributions, per month. */
export function monthlyContributionsExact(c: CashFlowPlan): string | null {
  const amount = exactInput(c.amount);
  if (amount === null) return null;
  if (c.frequency === "weekly") return decDiv(decMul(amount, "52"), "12");
  if (c.frequency === "biweekly") return decDiv(decMul(amount, "26"), "12");
  if (c.frequency === "semimonthly") return decMul(amount, "2");
  return amount;
}

/** A7 — planned contributions, per month. */
export function monthlyContributions(c: CashFlowPlan): number | null {
  return exactOut(monthlyContributionsExact(c));
}

/** A1 — exact monthly contributions ÷ take-home pay, percent. */
export function savingsRateExact(body: CharterBody): string | null {
  const monthly = monthlyContributionsExact(body.cashFlow);
  const pay = exactInput(body.position.takeHomeMonthly);
  if (monthly === null || pay === null || decCmp(pay, "0") <= 0) return null;
  return decPercent(monthly, pay);
}

/** A1 — monthly contributions ÷ take-home pay, percent. */
export function savingsRate(body: CharterBody): number | null {
  return exactOut(savingsRateExact(body));
}

/** A1 — any debt above the holder's rate threshold (CH6). */
export const highInterestDebt = (p: StartingPosition) => {
  const threshold = exactInput(p.debtRateThresholdPct);
  if (threshold === null) return false;
  return p.debts.some((d) => {
    const balance = exactInput(d.balance);
    const rate = exactInput(d.ratePct);
    return balance !== null && rate !== null && decCmp(balance, "0") > 0 &&
      decCmp(rate, threshold) > 0;
  });
};

/** A1 — exact investable assets ÷ net worth, percent. */
export function investableShareExact(
  investable: number | string | null,
  netWorth: number | null,
): string | null {
  const invested = exactInput(investable);
  const worth = exactInput(netWorth);
  if (invested === null || worth === null || decCmp(worth, "0") <= 0) return null;
  const share = decPercent(invested, worth);
  return decCmp(share, "100") > 0 ? "100" : share;
}

/** A1 — investable assets ÷ net worth, percent. */
export function investableShare(investable: number | string | null, netWorth: number | null) {
  return exactOut(investableShareExact(investable, netWorth));
}

/* ---------- A2: goals ---------- */

/** Exact future value of a balance and a yearly payment after n years at r. */
export function futureValueExact(
  balance: number | string,
  yearly: number | string,
  r: number | string,
  n: number | string,
): string | null {
  const balanceExact = exactInput(balance);
  const yearlyExact = exactInput(yearly);
  const rate = exactInput(r);
  const years = exactInput(n);
  if (balanceExact === null || yearlyExact === null || rate === null || years === null) return null;
  if (decCmp(years, "0") <= 0) return balanceExact;
  try {
    const growthFactor = decPow(decAdd("1", rate), years);
    const balancePart = decMul(balanceExact, growthFactor);
    const contributionPart = decCmp(rate, "0") === 0
      ? decMul(yearlyExact, years)
      : decDiv(decMul(yearlyExact, decSub(growthFactor, "1")), rate);
    return decAdd(balancePart, contributionPart);
  } catch {
    return null;
  }
}

/** Future value of a balance and a yearly payment after n years at r. */
export function futureValue(balance: number, yearly: number, r: number, n: number) {
  const exact = futureValueExact(balance, yearly, r, n);
  return exact === null ? NaN : Number(exact);
}

export type RequiredReturn =
  | { kind: "rate"; pct: number }
  | { kind: "funded" }
  | {
      kind: "unreachable";
    }
  | { kind: "unknown" };

export type RequiredReturnExact =
  | { kind: "rate"; pct: string }
  | { kind: "funded" }
  | { kind: "unreachable" }
  | { kind: "unknown" };

/**
 * A2 — the annual rate that solves target = balance·(1+r)^n + pmt·((1+r)^n − 1)/r,
 * by fixed-decimal bisection. "funded" when the target is met at 0%; "unreachable"
 * past 100% a year.
 */
export function requiredReturnExact(g: CharterGoal, now: Date = new Date()): RequiredReturnExact {
  const n = yearsUntilExact(g.targetDate, now);
  const target = exactInput(g.targetReal);
  const balance = exactInput(g.assignedBalance);
  const monthly = exactInput(g.monthlyContribution);
  if (
    target === null || balance === null || monthly === null || decCmp(target, "0") <= 0 ||
    n === null || decCmp(n, "0") <= 0
  ) return { kind: "unknown" };
  const yearly = decMul(monthly, "12");
  const f = (r: string) => {
    const value = futureValueExact(balance, yearly, r, n);
    return value === null ? null : decSub(value, target);
  };
  const atZero = f("0");
  if (atZero !== null && decCmp(atZero, "0") >= 0) return { kind: "funded" };
  let lo = "0";
  let hi = "1";
  const atOne = f(hi);
  if (atOne !== null && decCmp(atOne, "0") < 0) return { kind: "unreachable" };
  for (let i = 0; i < 100; i++) {
    const mid = decDiv(decAdd(lo, hi), "2");
    if (mid === lo || mid === hi) break;
    const atMid = f(mid);
    if (atMid !== null && decCmp(atMid, "0") >= 0) hi = mid;
    else lo = mid;
  }
  return { kind: "rate", pct: decMul(hi, "100") };
}

/**
 * A2 — the annual rate that solves target = balance·(1+r)^n + pmt·((1+r)^n − 1)/r,
 * by bisection. "funded" when the target is met at 0%; "unreachable"
 * past 100% a year.
 */
export function requiredReturn(g: CharterGoal, now: Date = new Date()): RequiredReturn {
  const exact = requiredReturnExact(g, now);
  return exact.kind === "rate" ? { kind: "rate", pct: Number(exact.pct) } : exact;
}

/** A2 — exact (balance + PV of contributions) ÷ PV of target, at rate r. Ratio, 1 = funded. */
export function fundedRatioExact(
  g: CharterGoal,
  ratePct: number | string,
  now: Date = new Date(),
): string | null {
  const n = yearsUntilExact(g.targetDate, now);
  const target = exactInput(g.targetReal);
  const balance = exactInput(g.assignedBalance);
  const monthly = exactInput(g.monthlyContribution);
  const pct = exactInput(ratePct);
  if (
    target === null || balance === null || monthly === null || pct === null ||
    decCmp(target, "0") <= 0 || n === null
  ) return null;
  if (decCmp(n, "0") <= 0) return decDiv(balance, target);
  try {
    const r = decDiv(pct, "100");
    const discount = decPow(decAdd("1", r), n);
    const yearly = decMul(monthly, "12");
    const pvContrib = decCmp(r, "0") === 0
      ? decMul(yearly, n)
      : decDiv(decMul(yearly, decSub("1", decDiv("1", discount))), r);
    const pvTarget = decDiv(target, discount);
    return decDiv(decAdd(balance, pvContrib), pvTarget);
  } catch {
    return null;
  }
}

/** A2 — (balance + PV of contributions) ÷ PV of target, at rate r. Ratio, 1 = funded. */
export function fundedRatio(g: CharterGoal, ratePct: number, now: Date = new Date()) {
  return exactOut(fundedRatioExact(g, ratePct, now));
}

export interface ShortfallLevers {
  /** Add this much a month. */
  addMonthly: number;
  /** Or push the date back this many months (null: more than 50 years). */
  delayMonths: number | null;
  /** Or lower the target by this much. */
  reduceTarget: number;
}

/** A2 — the three ways to close a gap, each as a number. Tally explains; it never picks. */
export function shortfallLevers(
  g: CharterGoal,
  ratePct: number,
  now: Date = new Date(),
): ShortfallLevers | null {
  const n = yearsUntilExact(g.targetDate, now);
  const target = exactInput(g.targetReal);
  const balance = exactInput(g.assignedBalance);
  const monthly = exactInput(g.monthlyContribution);
  const pct = exactInput(ratePct);
  if (
    target === null || balance === null || monthly === null || pct === null || n === null ||
    decCmp(n, "0") <= 0
  ) return null;
  const r = decDiv(pct, "100");
  const yearly = decMul(monthly, "12");
  const fv = futureValueExact(balance, yearly, r, n);
  if (fv === null) return null;
  const gap = decSub(target, fv);
  if (decCmp(gap, "0") <= 0) return null;
  const growthFactor = decPow(decAdd("1", r), n);
  const growth = decCmp(r, "0") === 0 ? n : decDiv(decSub(growthFactor, "1"), r);
  const addMonthly = decDiv(decDiv(gap, growth), "12");
  let delayMonths: number | null = null;
  for (let m = 1; m <= 600; m++) {
    const delayedYears = decAdd(n, decDiv(String(m), "12"));
    const delayed = futureValueExact(balance, yearly, r, delayedYears);
    if (delayed !== null && decCmp(delayed, target) >= 0) {
      delayMonths = m;
      break;
    }
  }
  return { addMonthly: Number(addMonthly), delayMonths, reduceTarget: Number(gap) };
}

/** The asset mix a goal sits in — the horizon glide (A2), editable later. */
export function goalMix(
  g: CharterGoal,
  profile: RiskProfile,
  now: Date = new Date(),
): Record<AssetMix, number> {
  const nExact = yearsUntilExact(g.targetDate, now);
  const p = PROFILES[profile];
  const full = (p.equityMin + p.equityMax) / 2;
  if (nExact !== null && decCmp(nExact, "2") < 0) return { cash: 60, fixedIncome: 40, equity: 0 };
  if (nExact !== null && decCmp(nExact, "5") < 0) {
    const equity = Math.min(full, 50);
    return { cash: 10, fixedIncome: 90 - equity, equity };
  }
  return { cash: 5, fixedIncome: 95 - full, equity: full };
}

/** An exact blended return for a mix under one assumption set. Percent. */
export function blendedReturnExact(
  mix: Record<AssetMix, number>,
  a: ReturnAssumptions,
  scenario: "low" | "base" | "high",
): string | null {
  const cashMix = exactInput(mix.cash);
  const fixedMix = exactInput(mix.fixedIncome);
  const equityMix = exactInput(mix.equity);
  const cashRate = exactInput(a.rows.cash[scenario]);
  const fixedRate = exactInput(a.rows.fixedIncome[scenario]);
  const equityRate = exactInput(a.rows.equity[scenario]);
  if (
    cashMix === null || fixedMix === null || equityMix === null || cashRate === null ||
    fixedRate === null || equityRate === null
  ) return null;
  return decDiv(
    decAdd(
      decAdd(decMul(cashMix, cashRate), decMul(fixedMix, fixedRate)),
      decMul(equityMix, equityRate),
    ),
    "100",
  );
}

/** A blended return for a mix under one assumption set. Percent. */
export function blendedReturn(
  mix: Record<AssetMix, number>,
  a: ReturnAssumptions,
  scenario: "low" | "base" | "high",
): number {
  const exact = blendedReturnExact(mix, a, scenario);
  return exact === null ? NaN : Number(exact);
}

/* ---------- A3: risk ---------- */

/**
 * A3.1 — the deepest level answered "hold" or better, with every shallower
 * level also held. Null until every level is answered.
 */
export function toleranceLimit(r: Rehearsal): number | null {
  if (REHEARSAL_LEVELS.some((l) => !r.answers[l])) return null;
  let limit = 0;
  for (const l of REHEARSAL_LEVELS) {
    const a = r.answers[l];
    if (a === "add" || a === "hold") limit = l;
    else break;
  }
  return limit;
}

export interface CapacityFactor {
  id: "horizon" | "runway" | "income" | "dependants" | "debt" | "share";
  points: number;
  max: number;
}

/**
 * A3.2 — capacity, scored from six factors, each showing its share so the
 * score is never a black box.
 */
export function capacity(
  body: CharterBody,
  investable: number | string | null,
  now: Date = new Date(),
): { score: number; limitPct: number; factors: CapacityFactor[] } {
  const p = body.position;
  const essentials = body.goals.filter((g) => g.priority === "essential");
  const nearest = essentials
    .map((g) => yearsUntil(g.targetDate, now))
    .filter(isNum)
    .sort((a, b) => a - b)[0];
  const horizon =
    nearest === undefined
      ? 20
      : nearest >= 15
        ? 25
        : nearest >= 10
          ? 20
          : nearest >= 5
            ? 12
            : nearest >= 2
              ? 5
              : 0;
  const runway = emergencyRunwayExact(p);
  const floor = exactInput(p.emergencyFloorMonths ?? 0) ?? "0";
  const halfFloor = decDiv(floor, "2");
  const runwayPts = runway === null
    ? 0
    : decCmp(runway, floor) >= 0
      ? 20
      : decCmp(runway, halfFloor) >= 0
        ? 10
        : 0;
  const income =
    p.employment === "salaried"
      ? 20
      : p.employment === "hourly"
        ? 14
        : p.employment === "self_employed"
          ? 8
          : p.employment === "variable"
            ? 6
            : 0;
  const dependants = p.dependants <= 0 ? 10 : p.dependants === 1 ? 6 : 3;
  const debt = highInterestDebt(p) ? 0 : 15;
  const share = investableShareExact(investable, p.netWorth);
  const sharePts = share === null
    ? 5
    : decCmp(share, "25") <= 0
      ? 10
      : decCmp(share, "50") <= 0
        ? 7
        : decCmp(share, "75") <= 0
          ? 4
          : 2;
  const factors: CapacityFactor[] = [
    { id: "horizon", points: horizon, max: 25 },
    { id: "runway", points: runwayPts, max: 20 },
    { id: "income", points: income, max: 20 },
    { id: "dependants", points: dependants, max: 10 },
    { id: "debt", points: debt, max: 15 },
    { id: "share", points: sharePts, max: 10 },
  ];
  const score = factors.reduce((s, f) => s + f.points, 0);
  const limitPct = score >= 75 ? 50 : score >= 55 ? 35 : score >= 35 ? 25 : 15;
  return { score, limitPct, factors };
}

/** The profile a drawdown limit reads as. */
export function profileFor(drawdownPct: number): RiskProfile {
  if (drawdownPct >= 50) return "aggressive";
  if (drawdownPct >= 35) return "growth";
  if (drawdownPct >= 25) return "balanced";
  return "conservative";
}

type NeedExact = string | "unreachable" | null;

function needExact(body: CharterBody, now: Date = new Date()): NeedExact {
  let max: string | null = null;
  for (const g of body.goals) {
    if (g.priority !== "essential") continue;
    const r = requiredReturnExact(g, now);
    if (r.kind === "unreachable") return "unreachable";
    if (r.kind === "rate" && (max === null || decCmp(r.pct, max) > 0)) max = r.pct;
  }
  return max;
}

/** A3.3 — the highest required return among essential goals. */
export function need(body: CharterBody, now: Date = new Date()): number | null {
  const exact = needExact(body, now);
  if (exact === "unreachable") return Infinity;
  return exactOut(exact);
}

export type Mismatch = "need_above" | "tolerance_above" | "profile_above";

export interface RiskRead {
  tolerancePct: number | null;
  capacityPct: number;
  capacityScore: number;
  factors: CapacityFactor[];
  /** min(tolerance, capacity) — null until the rehearsal is done. */
  bindingPct: number | null;
  profile: RiskProfile | null;
  needPct: number | null;
  /** The base-case return the binding profile's long-run mix implies. */
  profileReturnPct: number | null;
  mismatches: Mismatch[];
}

/** A3.4 — binding_max_drawdown = min(tolerance_limit, capacity_limit), and its mismatch cards. */
export function riskRead(
  body: CharterBody,
  investable: number | string | null,
  now: Date = new Date(),
): RiskRead {
  const tolerancePct = toleranceLimit(body.rehearsal);
  const cap = capacity(body, investable, now);
  const bindingPct = tolerancePct === null ? null : Math.min(tolerancePct, cap.limitPct);
  const profile = bindingPct === null ? null : profileFor(bindingPct);
  const needExactValue = needExact(body, now);
  const needPct = needExactValue === "unreachable" ? Infinity : exactOut(needExactValue);
  let profileReturnExact: string | null = null;
  if (profile) {
    const p = PROFILES[profile];
    const equity = (p.equityMin + p.equityMax) / 2;
    profileReturnExact = blendedReturnExact(
      { cash: 5, fixedIncome: 95 - equity, equity },
      body.assumptions,
      "base",
    );
  }
  const profileReturnPct = exactOut(profileReturnExact);
  const mismatches: Mismatch[] = [];
  if (
    needExactValue === "unreachable" ||
    (needExactValue !== null && profileReturnExact !== null &&
      decCmp(needExactValue, profileReturnExact) > 0)
  ) mismatches.push("need_above");
  if (tolerancePct !== null && tolerancePct > cap.limitPct) mismatches.push("tolerance_above");
  if (
    profileReturnExact !== null &&
    (needExactValue === null ||
      (needExactValue !== "unreachable" &&
        decCmp(decAdd(needExactValue, "2"), profileReturnExact) < 0)) &&
    profile !== "conservative"
  )
    mismatches.push("profile_above");
  return {
    tolerancePct,
    capacityPct: cap.limitPct,
    capacityScore: cap.score,
    factors: cap.factors,
    bindingPct,
    profile,
    needPct,
    profileReturnPct,
    mismatches,
  };
}

/** A3.1 — what a drop costs, in dollars and in months of take-home pay. */
export function rehearsalLoss(value: number, pct: number, takeHomeMonthly: number | null) {
  const exactValue = exactInput(value);
  const exactPct = exactInput(pct);
  if (exactValue === null || exactPct === null) return { loss: NaN, after: NaN, months: null };
  const loss = decDiv(decMul(exactValue, exactPct), "100");
  const pay = exactInput(takeHomeMonthly);
  return {
    loss: Number(loss),
    after: Number(decSub(exactValue, loss)),
    months: pay !== null && decCmp(pay, "0") > 0 ? Number(decDiv(loss, pay)) : null,
  };
}

/** The exact equity share the asset-class targets add up to (CH8). */
export function equityShareExact(body: CharterBody): string | null {
  const a = body.allocation.assetClasses;
  const parts = [
    exactInput(a.canadian_equity),
    exactInput(a.us_equity),
    exactInput(a.intl_equity),
    exactInput(a.crypto),
    exactInput(a.other),
  ];
  if (parts.some((v) => v === null)) return null;
  return (parts as string[]).reduce((sum, v) => decAdd(sum, v), "0");
}

/** The equity share the asset-class targets add up to (CH8). */
export function equityShare(body: CharterBody): number {
  const exact = equityShareExact(body);
  return exact === null ? NaN : Number(exact);
}
