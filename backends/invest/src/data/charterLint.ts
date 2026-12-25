/**
 * The Charter's lint (docs/CHARTER.md §4, CH1–CH23) as code — one module
 * for the builder, the dev seed and the server's sign path, so "can this
 * be signed?" has one answer everywhere. Like the check-up lint it returns
 * rule IDs and where to fix them, never wording; the surfaces say them in
 * both languages.
 *
 * Errors block signing; warnings are suggestions. CH10, CH11 and CH14 read
 * the live portfolio and trades, so they surface as monitors (charterEval)
 * instead of here.
 */
import type { CharterBody, CharterOverride } from "./charterTypes.ts";
import {
  blendedReturnExact,
  emergencyRunwayExact,
  equityShareExact,
  goalMix,
  highInterestDebt,
  monthlyContributionsExact,
  PROFILES,
  requiredReturnExact,
  riskRead,
  yearsUntilExact,
} from "./charterMath.ts";
import { decAdd, decCmp, decDiv, decMul, decSub, decimalText } from "./fx.ts";
import { compileClause, sleeveOf } from "./charterRules.ts";
import { validTz } from "./charterTrade.ts";
import { RULES_PACK, rulesPackStale, type RulesPack } from "./rulesPack.ts";
import type { ThesisIntent, ThesisStatus } from "./types.ts";

export type CharterLintId =
  | "CH0"
  | "CH1"
  | "CH2"
  | "CH3"
  | "CH4"
  | "CH5"
  | "CH6"
  | "CH7"
  | "CH8"
  | "CH9"
  | "CH12"
  | "CH13"
  | "CH15"
  | "CH16"
  | "CH17"
  | "CH18"
  | "CH19"
  | "CH20"
  | "CH21"
  | "CH22"
  | "CH23"
  | "CH24"
  | "CH25"
  | "REHEARSAL";

/** The article each finding is fixed in — the builder opens there. */
export type ArticleId = "a1" | "a2" | "a3" | "a4" | "a5" | "a6" | "a7" | "a8" | "a9" | "a10";

export interface CharterLintFinding {
  id: CharterLintId;
  severity: "error" | "warn";
  article: ArticleId;
  /** What it's about — a goal name, an account, a symbol. Proper nouns only. */
  ref?: string;
  count?: number;
}

/** A holding's check-up as the lint and the live check read it. */
export interface HeldBet {
  symbol: string;
  role: ThesisIntent | null;
  /** Null when the holding has no check-up. */
  status: ThesisStatus | null;
}

export interface LintContext {
  now?: Date;
  /** What's invested today, base currency. */
  investable?: number | string | null;
  /** The whole portfolio, cash included — what the rehearsal was shown (CH23). */
  portfolioValue?: number | string | null;
  bets?: HeldBet[];
  pack?: RulesPack;
  /** The version in force, for CH19. */
  previous?: CharterBody | null;
  /** Monitors that went off track in the last 30 days, by id (CH19). */
  recentBreaches?: string[];
  /** Out-of-plan trades logged to the decision log (A8.2), for CH18. */
  overrides?: CharterOverride[];
}

const DAY = 86_400_000;
const exactRequired = (v: number | string): string => {
  const exact = decimalText(v);
  if (exact === null) throw new Error(`bad decimal: ${v}`);
  return exact;
};
const exactOptional = (v: number | string | null | undefined): string | null =>
  v === null || v === undefined ? null : exactRequired(v);
const exactPositive = (v: number | string): boolean => decCmp(exactRequired(v), "0") > 0;
const exactDifference = (a: string, b: string): string =>
  decCmp(a, b) >= 0 ? decSub(a, b) : decSub(b, a);

export function lintCharter(body: CharterBody, ctx: LintContext = {}): CharterLintFinding[] {
  const now = ctx.now ?? new Date();
  const pack = ctx.pack ?? RULES_PACK;
  const out: CharterLintFinding[] = [];
  const add = (f: CharterLintFinding) => out.push(f);
  const p = body.position;

  // A1 — the starting position the risk read depends on.
  if (
    p.takeHomeMonthly === null ||
    p.essentialSpendMonthly === null ||
    p.emergencyCash === null ||
    p.emergencyFloorMonths === null ||
    p.employment === null
  )
    add({ id: "CH2", severity: "error", article: "a1" });

  // CH2 — every goal has an amount, a date, a priority and an account.
  if (body.goals.length === 0) add({ id: "CH2", severity: "error", article: "a2", count: 0 });
  for (const g of body.goals) {
    if (!g.targetReal || !g.targetDate || !g.priority || g.accounts.length === 0)
      add({ id: "CH2", severity: "error", article: "a2", ref: g.name || undefined });
  }

  // The rehearsal sets the tolerance — nothing binds until it's done.
  const risk = riskRead(body, ctx.investable ?? null, now);
  if (risk.tolerancePct === null) add({ id: "REHEARSAL", severity: "error", article: "a3" });

  // CH1 / CH3 — the holder's own sentences must compile.
  for (const c of body.positions.ownRules) {
    const compiled = compileClause(c.text);
    if (compiled.kind === "none" && compiled.missing === "unit")
      add({ id: "CH3", severity: "error", article: "a6", ref: c.text.slice(0, 40) });
    else if (compiled.kind === "none" && compiled.missing !== "text")
      add({ id: "CH1", severity: "error", article: "a6", ref: c.text.slice(0, 40) });
  }

  // CH4 — every rule has a reason.
  const sleevesWithout = Object.values(body.allocation.sleeves).filter(
    (s) => s.targetPct > 0 && !s.reason.trim(),
  ).length;
  const themesWithout = body.allocation.themes.filter((t) => !t.reason.trim()).length;
  if (sleevesWithout + themesWithout > 0)
    add({ id: "CH4", severity: "warn", article: "a5", count: sleevesWithout + themesWithout });
  const ownWithout = body.positions.ownRules.filter((c) => !c.reason.trim()).length;
  if (ownWithout > 0) add({ id: "CH4", severity: "warn", article: "a6", count: ownWithout });

  // Sleeves add up to what's invested.
  const sleeveSum = Object.values(body.allocation.sleeves).reduce(
    (sum, x) => decAdd(sum, exactRequired(x.targetPct)),
    "0",
  );
  if (decCmp(exactDifference(sleeveSum, "100"), "0.5") > 0) {
    add({ id: "CH3", severity: "error", article: "a5", count: Math.round(Number(sleeveSum)) });
  }

  // CH5 — runway below the floor while speculation is being funded.
  const runway = emergencyRunwayExact(p);
  const runwayFloor = exactOptional(p.emergencyFloorMonths);
  if (
    runway !== null && runwayFloor !== null && decCmp(runway, runwayFloor) < 0 &&
    exactPositive(body.allocation.sleeves.speculation.targetPct)
  )
    add({ id: "CH5", severity: "error", article: "a1" });

  // CH6 — high-interest debt while contributions go to conviction or speculation.
  if (
    highInterestDebt(p) &&
    exactPositive(
      decAdd(
        exactRequired(body.allocation.sleeves.conviction.targetPct),
        exactRequired(body.allocation.sleeves.speculation.targetPct),
      ),
    )
  )
    add({ id: "CH6", severity: "warn", article: "a1" });

  // CH7 — an essential goal needs more than the high case can give.
  if (risk.profile) {
    for (const g of body.goals) {
      if (g.priority !== "essential") continue;
      const r = requiredReturnExact(g, now);
      // The goal's own mix — its horizon glide — under the high case.
      const high = blendedReturnExact(goalMix(g, risk.profile, now), body.assumptions, "high");
      if (high === null) throw new Error("bad return assumption");
      if (r.kind === "unreachable" || (r.kind === "rate" && decCmp(r.pct, high) > 0))
        add({ id: "CH7", severity: "error", article: "a2", ref: g.name });
    }
  }

  // CH8 — the mix carries more equity than the binding profile allows.
  const equity = equityShareExact(body);
  if (equity === null) throw new Error("bad asset-class target");
  if (
    risk.profile &&
    decCmp(equity, decAdd(String(PROFILES[risk.profile].equityMax), "0.5")) > 0
  )
    add({ id: "CH8", severity: "error", article: "a5" });

  // CH9 — speculation must never draw on an essential goal's money.
  const essentialAccounts = new Set(
    body.goals.filter((g) => g.priority === "essential").flatMap((g) => g.accounts),
  );
  if (
    exactPositive(body.allocation.sleeves.speculation.targetPct) &&
    body.allocation.speculationAccounts.some((a) => essentialAccounts.has(a))
  )
    add({ id: "CH9", severity: "error", article: "a5" });

  // CH12 / CH13 / CH16 — the account map.
  for (const a of body.accounts) {
    if (!a.held) continue;
    const room = exactOptional(a.roomAvailable);
    const contributed = exactOptional(a.contributedThisYear);
    if (room !== null && contributed !== null && decCmp(contributed, room) > 0)
      add({ id: "CH12", severity: "error", article: "a4", ref: a.type });
    const foreignCost = exactOptional(a.foreignCost) ?? "0";
    if (
      a.type === "nonreg" &&
      decCmp(foreignCost, exactRequired(pack.foreignPropertyReportingThreshold)) > 0 &&
      !a.t1135Reminder
    )
      add({ id: "CH13", severity: "warn", article: "a4" });
  }
  for (const g of body.goals) {
    const n = yearsUntilExact(g.targetDate, now);
    if (g.accounts.includes("lira") && n !== null && decCmp(n, "10") < 0)
      add({ id: "CH16", severity: "error", article: "a4", ref: g.name });
  }

  // CH15 — planned contributions match the goals' contributions.
  const planned = monthlyContributionsExact(body.cashFlow);
  const goalSum = body.goals.reduce(
    (sum, g) => decAdd(sum, exactOptional(g.monthlyContribution) ?? "0"),
    "0",
  );
  const fivePercent = decMul(goalSum, "0.05");
  const tolerance = decCmp("25", fivePercent) >= 0 ? "25" : fivePercent;
  if (
    planned !== null && decCmp(goalSum, "0") > 0 &&
    decCmp(exactDifference(planned, goalSum), tolerance) > 0
  )
    add({ id: "CH15", severity: "warn", article: "a7" });

  // CH17 — dependants with no life or disability cover recorded.
  if (p.dependants > 0 && !p.insurance.life && !p.insurance.disability)
    add({ id: "CH17", severity: "warn", article: "a1" });

  // CH18 — three overrides in a year with no review since.
  const yearAgo = now.getTime() - 365 * DAY;
  const lastReview = body.governance.lastReviewAt ? Date.parse(body.governance.lastReviewAt) : 0;
  const overrides = [...body.behaviour.overrides, ...(ctx.overrides ?? [])].filter(
    (o) => Date.parse(o.at) > yearAgo,
  );
  if (overrides.length >= 3 && !overrides.every((o) => Date.parse(o.at) < lastReview))
    add({ id: "CH18", severity: "warn", article: "a8", count: overrides.length });

  // CH19 — a cap loosened within 30 days of being broken.
  if (ctx.previous && ctx.recentBreaches?.length) {
    const loosened = loosenedCaps(ctx.previous, body).filter((id) =>
      ctx.recentBreaches!.includes(id),
    );
    if (loosened.length)
      add({ id: "CH19", severity: "warn", article: "a6", count: loosened.length });
  }

  // CH20 — a conviction or speculation holding with no checked check-up.
  const unchecked = (ctx.bets ?? []).filter((b) => {
    const sleeve = sleeveOf(b.role);
    return (sleeve === "conviction" || sleeve === "speculation") && b.status !== "healthy";
  });
  if (unchecked.length)
    add({ id: "CH20", severity: "error", article: "a6", count: unchecked.length });

  // CH21 — the rules pack is for a year that has passed.
  if (rulesPackStale(pack, now)) add({ id: "CH21", severity: "warn", article: "a4" });

  // CH22 — no falsification test.
  if (!body.governance.falsification.some((f) => f.text.trim()))
    add({ id: "CH22", severity: "warn", article: "a10" });

  // CH23 — the rehearsal is old, or the portfolio has moved a lot since.
  const r = body.rehearsal;
  if (r.date) {
    const old = now.getTime() - Date.parse(r.date) > 365 * DAY;
    const today = exactOptional(ctx.portfolioValue);
    const rehearsalValue = exactOptional(r.portfolioValue);
    const moved = rehearsalValue !== null && today !== null && decCmp(rehearsalValue, "0") > 0 &&
      decCmp(decDiv(exactDifference(today, rehearsalValue), rehearsalValue), "0.5") >= 0;
    if (old || moved) add({ id: "CH23", severity: "warn", article: "a3" });
  }

  // A8 — a pre-commitment needs words of its own.
  if (body.behaviour.precommitments.some((c) => !c.myWords.trim()))
    add({ id: "CH4", severity: "warn", article: "a8", count: 1 });

  // CH24 — a momentum window wider than the 30-day history the gate reads
  // could never resolve: unknown always blocks, so the window would too.
  const mo = body.behaviour.guardrails.momentum;
  if (mo.on && mo.days > 30) add({ id: "CH24", severity: "error", article: "a8" });

  // CH25 — quiet hours carry a zone name the gate can't read. The gate
  // falls back to the book's zone rather than breaking, and this names
  // the stray value so the holder can set it again.
  const tz = body.behaviour.guardrails.quietHours.tz;
  if (tz && !validTz(tz)) add({ id: "CH25", severity: "warn", article: "a8", ref: tz });

  return out;
}

export const charterErrors = (f: CharterLintFinding[]) => f.filter((x) => x.severity === "error");

/** lintCharter guarded: a malformed stored body (a gap in an array, a
    missing row field) must not lock the holder out of the Builder or a
    Tally interview — but it must not read as clean either. A throw
    becomes one "can't read this draft" finding (CH0), an error, so the
    page shows it and signing refuses instead of crashing or waving a
    broken body through. */
export function lintCharterSafe(body: CharterBody, ctx: LintContext = {}): CharterLintFinding[] {
  try {
    return lintCharter(body, ctx);
  } catch {
    return [{ id: "CH0", severity: "error", article: "a1" }];
  }
}

/** Monitor ids whose limit got looser from one version to the next (CH19). */
export function loosenedCaps(before: CharterBody, after: CharterBody): string[] {
  const out: string[] = [];
  for (const k of ["core", "conviction", "speculation"] as const) {
    const a = before.allocation.sleeves[k];
    const b = after.allocation.sleeves[k];
    if (
      decCmp(exactRequired(b.targetPct), exactRequired(a.targetPct)) > 0 ||
      decCmp(exactRequired(b.band.width), exactRequired(a.band.width)) > 0
    ) out.push(`sleeve:${k}`);
  }
  for (const t of after.allocation.themes) {
    const was = before.allocation.themes.find((x) => x.id === t.id);
    if (was && decCmp(exactRequired(t.capPct), exactRequired(was.capPct)) > 0) {
      out.push(`theme:${t.id}`);
    }
  }
  for (const k of ["t1", "t2", "t3", "t4"] as const) {
    if (
      decCmp(
        exactRequired(after.positions.tiers[k].marketCapPct),
        exactRequired(before.positions.tiers[k].marketCapPct),
      ) > 0
    ) out.push(`tier:${k}`);
  }
  return out;
}
