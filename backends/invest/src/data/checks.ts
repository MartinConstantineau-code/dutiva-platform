/**
 * Business checks (docs/EXPERIENCE.md D15) — deal-breakers and early
 * warnings the holder answers. One module for the server's verdict
 * (invest-bot) and the surfaces' scheduling, so "what counts" and "when
 * it's due" can never disagree.
 *
 * - "no" reaches the check in its own bucket (deal-breaker → off track,
 *   early warning → take a look);
 * - answering again within a day is a correction, not a second reading;
 * - "2 quarters in a row" needs two "no" a quarter apart, not two taps;
 * - a question asked on results comes back the day after the next
 *   results report when its date is known (D29), or on cadence if sooner;
 * - two "not sure" in a row reach it as an early warning;
 * - "yes" reaches nothing and sets the next due date;
 * - never answered is not "fine": it is unobserved, and the check-up
 *   says so.
 */
import type {
  BusinessCheck,
  CheckAnswer,
  CheckAnswerValue,
  EvalCheckResult,
  NextReview,
  TriggerCheckOn,
  TriggerOperator,
  TriggerPersistence,
  TriggerSource,
} from "./types.ts";

/** A quarter — results come out about every three months. */
export const CHECK_CADENCE_DAYS = 91;
/** "Not sure yet" asks again sooner. */
export const CHECK_UNSURE_DAYS = 14;
export const CHECK_QUESTION_MAX = 200;
/** D17 §5.1: up to 3 deal-breakers and 5 early warnings. */
export const MAX_CHECKS = 8;
/** Asked monthly when the trigger checks on a monthly figure. */
const MONTHLY_DAYS = 30;

const DAY = 86_400_000;
/** An answer changed within this window replaces the one before it. */
export const CHECK_CORRECTION_HOURS = 24;
/** Two readings count as two quarters only this far apart. */
export const CHECK_QUARTER_GAP_DAYS = 60;

/** Answers for one check, newest first — a correction (answered again
    within a day, say through Previous) replaces the one it corrects, so
    two taps never read as two quarters. */
function answersFor(checkId: string, answers: CheckAnswer[]): CheckAnswer[] {
  const mine = answers
    .filter((a) => a.checkId === checkId)
    .sort((a, b) => b.createdAt.localeCompare(a.createdAt));
  const kept: CheckAnswer[] = [];
  for (const a of mine) {
    const newer = kept[kept.length - 1];
    if (
      newer &&
      Date.parse(newer.createdAt) - Date.parse(a.createdAt) < CHECK_CORRECTION_HOURS * 3_600_000
    )
      continue;
    kept.push(a);
  }
  return kept;
}

/** The next results report's day, when the check-up reviews on results and knows it. */
export function earningsDay(x: { nextReview?: NextReview | null }): string | null {
  return x.nextReview?.kind === "earnings" ? (x.nextReview.date ?? null) : null;
}

export function checkResult(
  check: BusinessCheck,
  answers: CheckAnswer[],
  /** The next results report (YYYY-MM-DD), for checks asked on results. */
  earningsOn?: string | null,
): EvalCheckResult {
  const mine = answersFor(check.id, answers);
  const latest = mine[0] ?? null;
  let firedAs: EvalCheckResult["firedAs"] = null;
  /* Persistence (P4): "2 quarters in a row" needs two "no" answers in a
     row, so one bad print doesn't reach it; anything else reaches on one. */
  const needs = check.persistence === "2_consecutive_quarters" ? 2 : 1;
  const run = mine.slice(0, needs);
  const apart =
    needs === 1 ||
    (run.length === needs &&
      Date.parse(run[0].createdAt) - Date.parse(run[needs - 1].createdAt) >=
        CHECK_QUARTER_GAP_DAYS * DAY);
  if (run.length === needs && apart && run.every((a) => a.answer === "no")) firedAs = check.bucket;
  else if (latest?.answer === "unsure" && mine[1]?.answer === "unsure") firedAs = "drift";
  const from = Date.parse(latest?.createdAt ?? check.addedAt);
  const cadence =
    check.cadenceDays ?? (check.checkOn === "monthly" ? MONTHLY_DAYS : CHECK_CADENCE_DAYS);
  const days = latest?.answer === "unsure" ? CHECK_UNSURE_DAYS : cadence;
  // A dated trigger ("launch by Dec 31") is asked on its date, then on cadence.
  const dated = check.checkOn === "date" && check.checkOnDate ? Date.parse(check.checkOnDate) : NaN;
  let next = latest ? from + days * DAY : from;
  /* Asked on results (D29): an answer given before the next report is
     asked again the day after it — or on cadence, if that comes first,
     so a report date that slipped never leaves the question unasked. */
  const results = check.checkOn === "earnings" && earningsOn ? Date.parse(earningsOn) + DAY : NaN;
  if (latest && Number.isFinite(results) && Date.parse(latest.createdAt) < results - DAY)
    next = Math.min(next, results);
  return {
    checkId: check.id,
    answer: latest?.answer ?? null,
    answeredAt: latest?.createdAt ?? null,
    firedAs,
    // A brand-new check is due at once: it has never been answered.
    dueAt: new Date(
      Number.isFinite(dated) && (!latest || Date.parse(latest.createdAt) < dated) ? dated : next,
    ).toISOString(),
  };
}

export function checkResults(
  checks: BusinessCheck[],
  answers: CheckAnswer[],
  earningsOn?: string | null,
): EvalCheckResult[] {
  return checks.map((c) => checkResult(c, answers, earningsOn));
}

/** Waiting for an answer: due, or never answered. */
export function checkDue(r: EvalCheckResult, now: Date = new Date()): boolean {
  return r.answer === null || Date.parse(r.dueAt) <= now.getTime();
}

/** The condition in the reader's language, when the trigger has one. */
export function checkLabel(c: BusinessCheck, lang: "en" | "fr"): string | null {
  const fr = lang === "fr" && c.labelFr?.trim() ? c.labelFr.trim() : null;
  return fr ?? (c.label?.trim() || null);
}

/** The question in the reader's language — the holder's own words otherwise. */
export function checkQuestion(c: BusinessCheck, lang: "en" | "fr"): string {
  return lang === "fr" && c.questionFr?.trim() ? c.questionFr.trim() : c.question.trim();
}

export const CHECK_ANSWERS: CheckAnswerValue[] = ["yes", "no", "unsure"];

/**
 * Checks as stored — from a draft, an edit or the database. Drops what
 * can't be asked (blank, too long, unknown bucket); mints an id and a
 * date when missing; keeps at most MAX_CHECKS.
 */
export function normalizeChecks(raw: unknown, now: Date = new Date()): BusinessCheck[] {
  if (!Array.isArray(raw)) return [];
  const out: BusinessCheck[] = [];
  for (const item of raw) {
    if (!item || typeof item !== "object") continue;
    const o = item as Record<string, unknown>;
    const question = typeof o.question === "string" ? o.question.trim() : "";
    if (!question || question.length > CHECK_QUESTION_MAX) continue;
    const bucket = o.bucket === "drift" ? "drift" : o.bucket === "break" ? "break" : null;
    if (!bucket) continue;
    const fr = typeof o.questionFr === "string" ? o.questionFr.trim() : "";
    const days = Number(o.cadenceDays);
    const str = (v: unknown, max = 160) =>
      typeof v === "string" && v.trim() ? v.trim().slice(0, max) : null;
    const pick = <T extends string>(v: unknown, set: readonly T[]) =>
      set.includes(v as T) ? (v as T) : null;
    const threshold =
      typeof o.threshold === "number" && Number.isFinite(o.threshold)
        ? o.threshold
        : str(o.threshold, 40);
    /* The trigger structure (D17 §5.2) rides along when present; a field
       that doesn't parse is dropped, and lint names what's missing. */
    const trigger = {
      label: str(o.label, CHECK_QUESTION_MAX),
      labelFr: str(o.labelFr, CHECK_QUESTION_MAX),
      driverId: str(o.driverId, 64),
      metric: str(o.metric, 120),
      operator: pick<TriggerOperator>(o.operator, ["<", "<=", ">", ">=", "="]),
      threshold,
      unit: str(o.unit, 24),
      persistence: pick<TriggerPersistence>(o.persistence, [
        "single_event",
        "2_consecutive_quarters",
        "3_months",
        "1_quarter",
      ]),
      source: pick<TriggerSource>(o.source, [
        "earnings_release",
        "earnings_guidance",
        "filing",
        "on_chain",
        "etf_flows",
        "company_announcement",
        "news",
      ]),
      checkOn: pick<TriggerCheckOn>(o.checkOn, ["earnings", "monthly", "event", "date"]),
      checkOnDate:
        typeof o.checkOnDate === "string" && !Number.isNaN(Date.parse(o.checkOnDate))
          ? o.checkOnDate.slice(0, 10)
          : null,
    };
    out.push({
      id: typeof o.id === "string" && o.id.trim() ? o.id.trim() : crypto.randomUUID(),
      bucket,
      question,
      ...(fr && fr.length <= CHECK_QUESTION_MAX ? { questionFr: fr } : {}),
      ...(Number.isFinite(days) && days >= 7 && days <= 366 ? { cadenceDays: days } : {}),
      addedAt:
        typeof o.addedAt === "string" && !Number.isNaN(Date.parse(o.addedAt))
          ? o.addedAt
          : now.toISOString(),
      ...Object.fromEntries(Object.entries(trigger).filter(([, v]) => v !== null)),
    });
    if (out.length >= MAX_CHECKS) break;
  }
  return out;
}
