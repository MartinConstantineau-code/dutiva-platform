/**
 * Signing and re-confirming the Charter (docs/CHARTER.md A10.3–A10.4) —
 * the one decision path the server's `sign-charter` / `confirm-charter`
 * actions and the dev seed both run. The model never signs (Charter §5):
 * these are human-invoked only.
 */
import type { CharterBody, CharterOverride, InvestCharter } from "./charterTypes.ts";
import {
  charterErrors,
  lintCharterSafe,
  type CharterLintFinding,
  type HeldBet,
} from "./charterLint.ts";
import {
  activeCharter,
  isStressEdit,
  STRESS_EDIT_WAIT_DAYS,
  waitOver,
  waitingCharter,
} from "./charterEval.ts";

const DAY = 86_400_000;
/** "What changed and why" needs a few words, not a shrug. */
export const CHANGE_REASON_MIN_WORDS = 4;

export type SignRefusal = "not_ready" | "name_required" | "reason_required" | "waiting";

export type SignPlan =
  | { ok: false; error: SignRefusal; findings?: CharterLintFinding[] }
  | {
      ok: true;
      version: number;
      stressEdit: boolean;
      effectiveAt: string | null;
      /** The version this one replaces now — null while a stress edit waits. */
      supersedes: string | null;
    };

export interface SignInput {
  rows: InvestCharter[];
  body: CharterBody;
  name: string;
  reason: string;
  now: Date;
  investable: number | string | null;
  portfolioValue: number | string | null;
  bets: HeldBet[];
  drawdownPct: number | string | null;
  /** Out-of-plan trades from the decision log, for CH18. */
  overrides?: CharterOverride[];
}

/** How many words — the one rule for change reasons and override reasons. */
export const wordCount = (s: string) => s.trim().split(/\s+/).filter(Boolean).length;

export function planSign(input: SignInput): SignPlan {
  const { rows, body, now } = input;
  if (!input.name.trim()) return { ok: false, error: "name_required" };
  if (waitingCharter(rows)) return { ok: false, error: "waiting" };
  const previous = activeCharter(rows);
  if (previous && wordCount(input.reason) < CHANGE_REASON_MIN_WORDS)
    return { ok: false, error: "reason_required" };
  const recentBreaches =
    previous?.evalDetail?.monitors
      .filter((m) => m.status === "broken")
      .flatMap((m) => [m.id, ...(m.tier ? [`tier:${m.tier}`] : [])]) ?? [];
  /* lintCharterSafe — a body that breaks the lint walk answers CH0
     (not_ready), never a crash on sign. */
  const findings = lintCharterSafe(body, {
    now,
    investable: input.investable,
    portfolioValue: input.portfolioValue,
    bets: input.bets,
    overrides: input.overrides,
    previous: previous?.body ?? null,
    recentBreaches:
      previous?.lastEvaluatedAt && now.getTime() - Date.parse(previous.lastEvaluatedAt) < 30 * DAY
        ? recentBreaches
        : [],
  });
  if (charterErrors(findings).length) return { ok: false, error: "not_ready", findings };
  const stressEdit = isStressEdit(previous?.body ?? null, body, input.drawdownPct);
  const version = rows.reduce((v, r) => Math.max(v, r.version), 0) + 1;
  return {
    ok: true,
    version,
    stressEdit,
    effectiveAt: stressEdit
      ? new Date(now.getTime() + STRESS_EDIT_WAIT_DAYS * DAY).toISOString()
      : null,
    supersedes: stressEdit ? null : (previous?.id ?? null),
  };
}

export type ConfirmPlan =
  | { ok: false; error: "nothing_waiting" | "still_waiting" }
  | { ok: true; id: string; supersedes: string | null };

/** A stress edit takes effect only once its days are up and the holder confirms again. */
export function planConfirm(rows: InvestCharter[], id: string, now: Date): ConfirmPlan {
  const waiting = waitingCharter(rows);
  if (!waiting || waiting.id !== id) return { ok: false, error: "nothing_waiting" };
  if (!waitOver(waiting, now)) return { ok: false, error: "still_waiting" };
  return { ok: true, id, supersedes: activeCharter(rows)?.id ?? null };
}
