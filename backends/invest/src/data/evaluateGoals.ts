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
  observed: string | null;
  baseline: string | null;
  status: GoalStatus;
  transitioned: boolean;
  evalDetail: { observed: string | null; baseline: string | null; deadline: string | null };
}

/** Observed value for a goal metric against the same marked book. */
export function observeGoalMetric(
  goal: Pick<InvestGoal, "metric">,
  book: BookMark,
  thesisSymbols: Set<string>,
): string | null {
  switch (goal.metric) {
    case "book_value":
      return book.totalValue;
    case "cash_pct": {
      if (book.cashTotal === null || book.totalValue === null) return null;
      if (decCmp(book.totalValue, "0") <= 0) return null;
      return decMul(decDiv(book.cashTotal, book.totalValue), "100");
    }
    case "max_weight_pct": {
      const weights = book.positions.map((p) => p.weightPct).filter((w): w is string => w !== null);
      return weights.length ? weights.reduce((a, b) => (decCmp(a, b) >= 0 ? a : b)) : null;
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
        ? decMul(decDiv(decSub(value, cost), cost), "100")
        : null;
    }
    case "thesis_coverage": {
      // Share of held positions carrying a standing thesis, by count.
      const held = book.positions;
      if (held.length === 0) return null;
      const covered = held.filter((p) => thesisSymbols.has(p.position.symbol)).length;
      return decMul(decDiv(String(covered), String(held.length)), "100");
    }
    case "position_count":
      return String(book.positions.length);
    default:
      // An unknown metric is unobservable — never a verdict on nothing.
      return null;
  }
}

function metTarget(observed: string, op: "gte" | "lte", target: string): boolean {
  try {
    const cmp = decCmp(observed, target);
    return op === "gte" ? cmp >= 0 : cmp <= 0;
  } catch {
    /* A malformed stored target is not evidence of achievement. */
    return false;
  }
}

/**
 * Status ladder: achieved/missed are terminal; behind needs a deadline —
 * inside GOAL_BEHIND_DAYS of it unmet, or materially behind pace (a quarter of
 * the window gone with less than half the expected progress). Open-ended
 * goals can't be behind.
 */
export function evaluateGoal(goal: InvestGoal, observed: string | null, now: Date): GoalEval {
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
        if (!behind && goal.lastEvaluatedAt !== null && baseline !== null) {
          // materially behind pace: ≥25% of window gone, <50% expected progress
          const windowStart = new Date(goal.createdAt);
          const total = deadline.getTime() - windowStart.getTime();
          const elapsed = now.getTime() - windowStart.getTime();
          try {
            const pace = decDiv(String(elapsed), String(total));
            if (
              total > 0 &&
              decCmp(pace, String(GOAL_BEHIND_PACE_FRACTION)) >= 0
            ) {
              /* Pace is a heuristic warning, not the achievement verdict; the
                 exact target comparison above is the verdict. Its arithmetic
                 still uses fixed decimal digits because even that warning is
                 a server-written state. */
              const change = decMul(decSub(goal.target, baseline), pace);
              const needed = goal.op === "gte" ? change : decMul(change, "-1");
              const progress = goal.op === "gte"
                ? decSub(observed, baseline)
                : decSub(baseline, observed);
              behind = decCmp(needed, "0") > 0 &&
                decCmp(progress, decMul(needed, String(GOAL_BEHIND_PROGRESS_FRACTION))) < 0;
            }
          } catch {
            /* Malformed persisted decimals leave the pace warning unknown,
               never evidence of being behind. */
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
