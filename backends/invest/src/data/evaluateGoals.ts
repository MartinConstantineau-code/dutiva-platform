/**
 * evaluateGoals — the sweep's analysis pass (ENGINE.md §pass 6) and the
 * connectScan link between scan items and freshly degraded theses.
 * Goal metrics are a goal vocabulary, not the rule vocabulary; percent
 * metrics read in percent points.
 */
import { decAdd, decCmp, decDiv, decMul, decSub } from "./fx.ts";
import {
  GOAL_BEHIND_DAYS,
  GOAL_BEHIND_PACE_FRACTION,
  GOAL_BEHIND_PROGRESS_FRACTION,
} from "./freshness.ts";
import type { BookMark } from "./bookkeeping.ts";
import type { GoalStatus, InvestGoal, InvestScanItem, InvestThesis } from "./types.ts";

export interface GoalEval {
  goalId: string;
  observed: number | null;
  baseline: number | null;
  status: GoalStatus;
  transitioned: boolean;
  evalDetail: { observed: number | null; baseline: number | null; deadline: string | null };
}

/** Observed value for a goal metric against the same marked book. */
export function observeGoalMetric(
  goal: Pick<InvestGoal, "metric">,
  book: BookMark,
  thesisSymbols: Set<string>,
): number | null {
  switch (goal.metric) {
    case "book_value":
      return book.totalValue === null ? null : Number(book.totalValue);
    case "cash_pct": {
      if (book.cashTotal === null || book.totalValue === null) return null;
      if (decCmp(book.totalValue, "0") <= 0) return null;
      return (Number(book.cashTotal) / Number(book.totalValue)) * 100;
    }
    case "max_weight_pct": {
      const weights = book.positions.map((p) => p.weightPct).filter((w): w is number => w !== null);
      return weights.length ? Math.max(...weights) : null;
    }
    case "unrealized_gain_pct": {
      /* Aggregate across positions: Σ(value−cost) / Σcost, both base, summed
         from the decimal legs. A total loss counts in full (it was skipped,
         so a book at −45% could read +10% and "achieve" a gain goal), and
         one unobservable leg makes the aggregate unobservable, not partial. */
      let value = "0";
      let cost = "0";
      for (const p of book.positions) {
        if (p.valueBase === null || p.costBase === null) return null;
        value = decAdd(value, p.valueBase);
        cost = decAdd(cost, p.costBase);
      }
      return decCmp(cost, "0") > 0
        ? Number(decMul(decDiv(decSub(value, cost), cost), "100"))
        : null;
    }
    case "thesis_coverage": {
      // Share of held positions carrying a standing thesis, by count.
      const held = book.positions;
      if (held.length === 0) return null;
      const covered = held.filter((p) => thesisSymbols.has(p.position.symbol)).length;
      return (covered / held.length) * 100;
    }
    case "position_count":
      return book.positions.length;
    default:
      // An unknown metric is unobservable — never a verdict on nothing.
      return null;
  }
}

function metTarget(observed: number, op: "gte" | "lte", target: number): boolean {
  return op === "gte" ? observed >= target : observed <= target;
}

/**
 * Status ladder: achieved/missed are terminal; behind needs a deadline —
 * inside GOAL_BEHIND_DAYS of it unmet, or materially behind pace (a quarter of
 * the window gone with less than half the expected progress). Open-ended
 * goals can't be behind.
 */
export function evaluateGoal(goal: InvestGoal, observed: number | null, now: Date): GoalEval {
  const baseline = goal.baseline ?? observed;
  const evalDetail = { observed, baseline, deadline: goal.deadline };
  const terminal = goal.status === "achieved" || goal.status === "missed";
  let status: GoalStatus = goal.status;

  if (!terminal && observed !== null) {
    if (metTarget(observed, goal.op, goal.target)) {
      status = "achieved";
    } else if (goal.deadline) {
      const deadline = new Date(goal.deadline);
      // A date-only deadline ("YYYY-MM-DD") means end of that day —
      // anything finer compares as-is.
      const dateOnly = /^\d{4}-\d{2}-\d{2}$/.test(goal.deadline);
      const cutoff = deadline.getTime() + (dateOnly ? 86_400_000 : 0);
      if (cutoff <= now.getTime()) {
        status = "missed"; // deadline passed unmet
      } else {
        const daysLeft = (cutoff - now.getTime()) / 86_400_000;
        let behind = daysLeft <= GOAL_BEHIND_DAYS;
        if (!behind && goal.lastEvaluatedAt !== null) {
          // materially behind pace: ≥25% of window gone, <50% expected progress
          const windowStart = baseline !== null ? new Date(goal.createdAt) : null;
          if (windowStart && baseline !== null) {
            const total = deadline.getTime() - windowStart.getTime();
            const elapsed = now.getTime() - windowStart.getTime();
            if (total > 0 && elapsed / total >= GOAL_BEHIND_PACE_FRACTION) {
              const expected = baseline + (goal.target - baseline) * (elapsed / total);
              const progress = goal.op === "gte" ? observed - baseline : baseline - observed;
              const needed = goal.op === "gte" ? expected - baseline : baseline - expected;
              behind = needed > 0 && progress < needed * GOAL_BEHIND_PROGRESS_FRACTION;
            }
          }
        }
        status = behind ? "behind" : "on_track";
      }
    } else {
      status = "on_track"; // open-ended can't be behind
    }
  }

  return {
    goalId: goal.id,
    observed,
    baseline,
    status,
    transitioned: status !== goal.status,
    evalDetail,
  };
}

export function evaluateGoals(
  goals: InvestGoal[],
  book: BookMark,
  thesisSymbols: Set<string>,
  now: Date,
): GoalEval[] {
  return goals.map((g) => evaluateGoal(g, observeGoalMetric(g, book, thesisSymbols), now));
}

/**
 * connectScan — a watching scan item names the connection to a freshly
 * degraded thesis as a `scan` signal ("your currency watch may explain
 * ARM's drift"). Dedupes per item+symbol in the caller.
 */
export function connectScan(
  scanItems: InvestScanItem[],
  degradedTheses: InvestThesis[],
): { scanItemId: string; symbol: string; theme: string; dedupeKey: string }[] {
  const out: { scanItemId: string; symbol: string; theme: string; dedupeKey: string }[] = [];
  const degraded = degradedTheses.filter((t) => t.status === "drifting" || t.status === "broken");
  for (const item of scanItems) {
    for (const thesis of degraded) {
      // empty symbols = whole-book watch
      if (item.symbols.length > 0 && !item.symbols.includes(thesis.symbol)) continue;
      out.push({
        scanItemId: item.id,
        symbol: thesis.symbol,
        theme: item.theme,
        dedupeKey: `scan:${item.id}:${thesis.symbol}`,
      });
    }
  }
  return out;
}
