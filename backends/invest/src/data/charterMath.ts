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
  ContributionFrequency,
  Rehearsal,
  RehearsalLevel,
  ReturnAssumptions,
  RiskProfile,
  StartingPosition,
} from "./charterTypes.ts";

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

const FREQ_PER_MONTH: Record<ContributionFrequency, number> = {
  weekly: 52 / 12,
  biweekly: 26 / 12,
  semimonthly: 2,
  monthly: 1,
};

const DAY = 86_400_000;
const isNum = (n: number | null | undefined): n is number =>
  typeof n === "number" && Number.isFinite(n);

/** Years from now until an ISO date; null without a date. */
export function yearsUntil(iso: string | null, now: Date = new Date()): number | null {
  if (!iso) return null;
  const t = Date.parse(iso);
  if (Number.isNaN(t)) return null;
  return (t - now.getTime()) / (365.25 * DAY);
}

/** A1 — months of essential spending the emergency cash covers. */
export function emergencyRunway(p: StartingPosition): number | null {
  if (!isNum(p.emergencyCash) || !isNum(p.essentialSpendMonthly) || p.essentialSpendMonthly <= 0)
    return null;
  return p.emergencyCash / p.essentialSpendMonthly;
}

/** A7 — planned contributions, per month. */
export function monthlyContributions(c: CashFlowPlan): number | null {
  return isNum(c.amount) ? c.amount * FREQ_PER_MONTH[c.frequency] : null;
}

/** A1 — monthly contributions ÷ take-home pay, percent. */
export function savingsRate(body: CharterBody): number | null {
  const monthly = monthlyContributions(body.cashFlow);
  const pay = body.position.takeHomeMonthly;
  if (monthly === null || !isNum(pay) || pay <= 0) return null;
  return (monthly / pay) * 100;
}

/** A1 — any debt above the holder's rate threshold (CH6). */
export const highInterestDebt = (p: StartingPosition) =>
  p.debts.some((d) => d.balance > 0 && d.ratePct > p.debtRateThresholdPct);

/** A1 — investable assets ÷ net worth, percent. */
export function investableShare(investable: number | null, netWorth: number | null) {
  if (!isNum(investable) || !isNum(netWorth) || netWorth <= 0) return null;
  return Math.min(100, (investable / netWorth) * 100);
}

/* ---------- A2: goals ---------- */

/** Future value of a balance and a yearly payment after n years at r. */
export function futureValue(balance: number, yearly: number, r: number, n: number) {
  if (n <= 0) return balance;
  const g = Math.pow(1 + r, n);
  return balance * g + (Math.abs(r) < 1e-9 ? yearly * n : (yearly * (g - 1)) / r);
}

export type RequiredReturn =
  | { kind: "rate"; pct: number }
  | { kind: "funded" }
  | {
      kind: "unreachable";
    }
  | { kind: "unknown" };

/**
 * A2 — the annual rate that solves target = balance·(1+r)^n + pmt·((1+r)^n − 1)/r,
 * by bisection. "funded" when the target is met at 0%; "unreachable"
 * past 100% a year.
 */
export function requiredReturn(g: CharterGoal, now: Date = new Date()): RequiredReturn {
  const n = yearsUntil(g.targetDate, now);
  if (!isNum(g.targetReal) || g.targetReal <= 0 || n === null || n <= 0) return { kind: "unknown" };
  const yearly = g.monthlyContribution * 12;
  const f = (r: number) => futureValue(g.assignedBalance, yearly, r, n) - (g.targetReal as number);
  if (f(0) >= 0) return { kind: "funded" };
  let lo = 0;
  let hi = 1;
  if (f(hi) < 0) return { kind: "unreachable" };
  for (let i = 0; i < 80; i++) {
    const mid = (lo + hi) / 2;
    if (f(mid) >= 0) hi = mid;
    else lo = mid;
  }
  return { kind: "rate", pct: hi * 100 };
}

/** A2 — (balance + PV of contributions) ÷ PV of target, at rate r. Ratio, 1 = funded. */
export function fundedRatio(g: CharterGoal, ratePct: number, now: Date = new Date()) {
  const n = yearsUntil(g.targetDate, now);
  if (!isNum(g.targetReal) || g.targetReal <= 0 || n === null) return null;
  if (n <= 0) return g.assignedBalance / g.targetReal;
  const r = ratePct / 100;
  const disc = Math.pow(1 + r, n);
  const yearly = g.monthlyContribution * 12;
  const pvContrib = Math.abs(r) < 1e-9 ? yearly * n : (yearly * (1 - 1 / disc)) / r;
  return (g.assignedBalance + pvContrib) / (g.targetReal / disc);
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
  const n = yearsUntil(g.targetDate, now);
  if (!isNum(g.targetReal) || n === null || n <= 0) return null;
  const r = ratePct / 100;
  const yearly = g.monthlyContribution * 12;
  const fv = futureValue(g.assignedBalance, yearly, r, n);
  const gap = g.targetReal - fv;
  if (gap <= 0) return null;
  const growth = Math.abs(r) < 1e-9 ? n : (Math.pow(1 + r, n) - 1) / r;
  const addMonthly = gap / growth / 12;
  let delayMonths: number | null = null;
  for (let m = 1; m <= 600; m++) {
    if (futureValue(g.assignedBalance, yearly, r, n + m / 12) >= g.targetReal) {
      delayMonths = m;
      break;
    }
  }
  return { addMonthly, delayMonths, reduceTarget: gap };
}

/** The asset mix a goal sits in — the horizon glide (A2), editable later. */
export function goalMix(
  g: CharterGoal,
  profile: RiskProfile,
  now: Date = new Date(),
): Record<AssetMix, number> {
  const n = yearsUntil(g.targetDate, now) ?? 10;
  const p = PROFILES[profile];
  const full = (p.equityMin + p.equityMax) / 2;
  if (n < 2) return { cash: 60, fixedIncome: 40, equity: 0 };
  if (n < 5) {
    const equity = Math.min(full, 50);
    return { cash: 10, fixedIncome: 90 - equity, equity };
  }
  return { cash: 5, fixedIncome: 95 - full, equity: full };
}

/** A blended return for a mix under one assumption set. Percent. */
export function blendedReturn(
  mix: Record<AssetMix, number>,
  a: ReturnAssumptions,
  scenario: "low" | "base" | "high",
): number {
  return (
    (mix.cash * a.rows.cash[scenario] +
      mix.fixedIncome * a.rows.fixedIncome[scenario] +
      mix.equity * a.rows.equity[scenario]) /
    100
  );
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
  investable: number | null,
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
  const runway = emergencyRunway(p);
  const floor = p.emergencyFloorMonths ?? 0;
  const runwayPts = runway === null ? 0 : runway >= floor ? 20 : runway >= floor / 2 ? 10 : 0;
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
  const share = investableShare(investable, p.netWorth);
  const sharePts = share === null ? 5 : share <= 25 ? 10 : share <= 50 ? 7 : share <= 75 ? 4 : 2;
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

/** A3.3 — the highest required return among essential goals. */
export function need(body: CharterBody, now: Date = new Date()): number | null {
  let max: number | null = null;
  for (const g of body.goals) {
    if (g.priority !== "essential") continue;
    const r = requiredReturn(g, now);
    if (r.kind === "unreachable") return Infinity;
    if (r.kind === "rate") max = Math.max(max ?? 0, r.pct);
  }
  return max;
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
  investable: number | null,
  now: Date = new Date(),
): RiskRead {
  const tolerancePct = toleranceLimit(body.rehearsal);
  const cap = capacity(body, investable, now);
  const bindingPct = tolerancePct === null ? null : Math.min(tolerancePct, cap.limitPct);
  const profile = bindingPct === null ? null : profileFor(bindingPct);
  const needPct = need(body, now);
  let profileReturnPct: number | null = null;
  if (profile) {
    const p = PROFILES[profile];
    const equity = (p.equityMin + p.equityMax) / 2;
    profileReturnPct = blendedReturn(
      { cash: 5, fixedIncome: 95 - equity, equity },
      body.assumptions,
      "base",
    );
  }
  const mismatches: Mismatch[] = [];
  if (needPct !== null && profileReturnPct !== null && needPct > profileReturnPct)
    mismatches.push("need_above");
  if (tolerancePct !== null && tolerancePct > cap.limitPct) mismatches.push("tolerance_above");
  if (
    profileReturnPct !== null &&
    (needPct === null || needPct + 2 < profileReturnPct) &&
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
  const loss = (value * pct) / 100;
  return {
    loss,
    after: value - loss,
    months: isNum(takeHomeMonthly) && takeHomeMonthly > 0 ? loss / takeHomeMonthly : null,
  };
}

/** The equity share the asset-class targets add up to (CH8). */
export function equityShare(body: CharterBody): number {
  const a = body.allocation.assetClasses;
  return a.canadian_equity + a.us_equity + a.intl_equity + a.crypto + a.other;
}
