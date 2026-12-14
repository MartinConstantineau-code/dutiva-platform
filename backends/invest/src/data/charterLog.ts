/**
 * The decision log and the annual review (docs/CHARTER.md A10.2, A10.5,
 * D35). Rows are server-written; this module maps them, says which are due
 * a check-back, keeps the calibration record, and plans a review's re-sign.
 * The server and the dev seed both use it.
 */
import { decimalText } from "./fx.ts";
import type {
  CharterBody,
  CharterDecision,
  CharterOverride,
  DecisionOutcome,
  FalsificationResult,
  PlanBreak,
} from "./charterTypes.ts";

const DAY = 86_400_000;
export const OUTCOMES: DecisionOutcome[] = ["as_expected", "partly", "not_as_expected"];
export const FALSIFICATION_RESULTS: FalsificationResult[] = ["held", "failed", "unclear"];

const str = (v: unknown) => (v == null ? null : String(v));

export function mapDecision(r: Record<string, unknown>): CharterDecision {
  const p = (r.payload ?? {}) as {
    breaks?: unknown;
    results?: unknown;
    trade?: { side?: unknown; quantity?: unknown; symbol?: unknown };
  };
  const tradeQuantity = decimalText(p.trade?.quantity);
  return {
    id: String(r.id),
    userId: String(r.user_id ?? ""),
    kind: r.kind === "review" ? "review" : "override",
    charterId: str(r.charter_id),
    orderId: str(r.order_id),
    what: String(r.what ?? ""),
    why: String(r.why ?? ""),
    expected: str(r.expected),
    checkAt: str(r.check_at),
    outcome: OUTCOMES.includes(r.outcome as DecisionOutcome)
      ? (r.outcome as DecisionOutcome)
      : null,
    outcomeNote: str(r.outcome_note),
    checkedAt: str(r.checked_at),
    guardrail: str(r.guardrail),
    breaks: Array.isArray(p.breaks) ? (p.breaks as PlanBreak[]) : [],
    trade:
      p.trade && typeof p.trade.symbol === "string" && tradeQuantity !== null
        ? {
            side: p.trade.side === "sell" ? "sell" : "buy",
            quantity: tradeQuantity,
            symbol: p.trade.symbol,
          }
        : null,
    results: Array.isArray(p.results)
      ? (p.results as CharterDecision["results"]).filter((x) =>
          FALSIFICATION_RESULTS.includes(x?.result),
        )
      : [],
    createdAt: String(r.created_at ?? ""),
  };
}

/** Logged overrides, in the shape CH18 and the overrides monitor count.
    A8.4 counts occasions of going against the rules, not rows: one order
    is one occasion however many passes it logged, and a row with no
    order counts once each. The decision log itself still lists every
    pass — this is only the count. */
export const loggedOverrides = (log: CharterDecision[]): CharterOverride[] => {
  const seen = new Set<string>();
  return log
    .filter((d) => d.kind === "override")
    .filter((d) => {
      if (!d.orderId) return true;
      if (seen.has(d.orderId)) return false;
      seen.add(d.orderId);
      return true;
    })
    .map((d) => ({ id: d.id, at: d.createdAt, what: d.what, reason: d.why }));
};

/** Entries whose check date has come and that haven't been answered. */
export const dueCheckBacks = (log: CharterDecision[], now: Date = new Date()) =>
  log.filter((d) => d.checkAt && !d.outcome && Date.parse(d.checkAt) <= now.getTime());

/** How often things went as the holder expected — the calibration record. */
export function calibration(log: CharterDecision[]): Record<DecisionOutcome, number> & {
  answered: number;
} {
  const out = { as_expected: 0, partly: 0, not_as_expected: 0, answered: 0 };
  for (const d of log)
    if (d.outcome) {
      out[d.outcome]++;
      out.answered++;
    }
  return out;
}

export type AnswerPlan =
  | { ok: true; outcome: DecisionOutcome; note: string | null }
  | { ok: false; error: "decision_not_due" | "bad_outcome" | "decision_answered" };

/** A check-back answer, server-checked: due, unanswered, one of three. */
export function planAnswer(
  d: CharterDecision,
  outcome: unknown,
  note: unknown,
  now: Date,
): AnswerPlan {
  if (d.outcome) return { ok: false, error: "decision_answered" };
  if (!d.checkAt || Date.parse(d.checkAt) > now.getTime())
    return { ok: false, error: "decision_not_due" };
  if (!OUTCOMES.includes(outcome as DecisionOutcome)) return { ok: false, error: "bad_outcome" };
  const n = typeof note === "string" ? note.trim().slice(0, 2000) : "";
  return { ok: true, outcome: outcome as DecisionOutcome, note: n || null };
}

export type ReviewPlan =
  | { ok: true; body: CharterBody; results: CharterDecision["results"] }
  | { ok: false; error: "review_incomplete" };

/** The annual review's re-sign: every falsification test answered, the
    review date stamped and the next one set a year out (A10.1, A10.5). */
export function planReview(body: CharterBody, raw: unknown, now: Date): ReviewPlan {
  const given = Array.isArray(raw) ? (raw as { id?: unknown; result?: unknown }[]) : [];
  // Blank rows aren't tests — the review asks the same ones it checks.
  const results = body.governance.falsification
    .filter((t) => t.text.trim())
    .map((t) => ({
      id: t.id,
      result: given.find((g) => g?.id === t.id)?.result as FalsificationResult,
    }));
  if (results.some((r) => !FALSIFICATION_RESULTS.includes(r.result)))
    return { ok: false, error: "review_incomplete" };
  const next = new Date(now.getTime() + 365 * DAY).toISOString().slice(0, 10);
  return {
    ok: true,
    results,
    body: {
      ...body,
      governance: { ...body.governance, lastReviewAt: now.toISOString(), annualReview: next },
    },
  };
}

/** The newest review in the log. */
export const lastLoggedReview = (log: CharterDecision[]): string | null =>
  log
    .filter((d) => d.kind === "review")
    .map((d) => d.createdAt)
    .sort()
    .pop() ?? null;

/**
 * When the last review was done and when the next is due. A logged review
 * counts from the day it was done — even while the version it signed still
 * waits out a stress edit (A10.3), so the holder isn't asked again.
 */
export function reviewClock(
  body: CharterBody,
  signedAt: string | null,
  reviewedAt: string | null = null,
): { last: string | null; next: number } {
  const own = body.governance.lastReviewAt;
  const logged =
    reviewedAt && (!own || Date.parse(reviewedAt) > Date.parse(own)) ? reviewedAt : null;
  const last = logged ?? own ?? signedAt;
  const next = logged
    ? Date.parse(logged) + 365 * DAY
    : body.governance.annualReview
      ? Date.parse(body.governance.annualReview)
      : Date.parse(last ?? "") + 365 * DAY;
  return { last, next };
}

/** A review is due from 30 days before its date, or when none was ever done. */
export function reviewDue(
  body: CharterBody,
  signedAt: string | null,
  now: Date = new Date(),
  reviewedAt: string | null = null,
) {
  const { next } = reviewClock(body, signedAt, reviewedAt);
  return Number.isFinite(next) && next - 30 * DAY <= now.getTime();
}
