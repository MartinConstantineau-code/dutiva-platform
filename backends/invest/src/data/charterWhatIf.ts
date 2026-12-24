/**
 * charterWhatIf.ts — the §5 what-if: a read-only projection over one A2
 * goal (docs/EXPERIENCE.md D41, CHARTER.md step 6). The model names a
 * lever and a value — `{ goalId, lever, value }` and nothing else; this
 * module computes the result deterministically over the holder's own
 * Charter body (draft first, else the signed one — the caller picks).
 *
 * Every number here comes from charterMath.ts — no second projection
 * engine: the goal's horizon mix (goalMix over the binding profile,
 * same convention as charterEval), the assumption rows (blendedReturn),
 * the projected value (futureValue) and the funded ratio (fundedRatio).
 * A missing goal, target, date, assumptions row or fee measure answers
 * unknown, naming what's missing — never a guess and never a default;
 * a value outside the lever's own field schema (charterDraft.ts's leaf
 * schemas) is refused. Nothing writes back: a what-if is read-only.
 */
import {
  blendedReturnExact,
  fundedRatioExact,
  futureValueExact,
  goalMix,
  riskRead,
  yearsUntilExact,
} from "./charterMath.ts";
import { DRAFTABLE, numericValue, valueMatchesSchema } from "./charterDraft.ts";
import { decAdd, decCmp, decDiv, decMul, decSub, decimalText } from "./fx.ts";
import type { CharterBody, CharterGoal } from "./charterTypes.ts";

export const WHAT_IF_LEVERS = [
  "monthlyContribution",
  "targetDate",
  "targetReal",
  "assignedBalance",
  "feePct",
] as const;
export type WhatIfLever = (typeof WHAT_IF_LEVERS)[number];

/** The model-facing input — exactly these three fields. */
export interface WhatIfAsk {
  goalId: unknown;
  lever: unknown;
  value: unknown;
}

/** The holder's Charter context the server injects — never from the model. */
export interface WhatIfContext {
  /** The normalized draft-or-signed body. */
  body: CharterBody;
  /** What's invested — feeds the binding profile, as in charterEval. */
  investable: number | string | null;
  /** The book's base currency — the card's money unit. */
  currency?: string;
  now?: Date;
}

export type WhatIfScenario = "low" | "base" | "high";

export interface WhatIfCase {
  scenario: WhatIfScenario;
  /** The blended return used, percent — the Charter's own on the before
      side; on a feePct what-if the after side moves by the fee change. */
  returnPct: number;
  /** The goal's projected value at its target date. */
  projected: number;
  /** Funded ratio at the target date — 1 is funded. */
  fundedRatio: number;
  /** targetReal − projected; negative is a surplus. */
  gap: number;
}

/** One side of the card — the goal's lever-visible fields and its cases. */
export interface WhatIfSide {
  monthlyContribution: number;
  assignedBalance: number;
  targetReal: number | null;
  targetDate: string | null;
  /** The recorded A9 fee drag (weightedMerPct + fxCostPct), or null when
      nothing is measured — displayed as it is, never defaulted. */
  feePct: number | null;
  cases: WhatIfCase[];
}

export type WhatIfResult =
  | {
      kind: "ok";
      goal: { id: string; name: string };
      lever: WhatIfLever;
      /** The value as sent — the holder's own input. */
      value: unknown;
      before: WhatIfSide;
      after: WhatIfSide;
      assumptions: { source: string; date: string };
      /** The book's base currency — the card's money unit. */
      currency: string;
      /** Every number the card shows, in display units (ratio as percent). */
      figures: number[];
    }
  | {
      kind: "unknown";
      goal: { id: string; name: string } | null;
      lever: WhatIfLever | null;
      /** What the projection can't run without — leaf paths or "goal". */
      missing: string[];
    }
  | {
      kind: "refused";
      goal: { id: string; name: string } | null;
      lever: WhatIfLever | null;
      reason: string;
    };

const SCENARIOS: WhatIfScenario[] = ["low", "base", "high"];
const MIX_KEYS = ["cash", "fixedIncome", "equity"] as const;

/* Every lever reads its bounds from the field's own leaf schema —
   feePct from the A9 fee percentage, not an invented range. */
const LEVER_FIELD: Record<WhatIfLever, string> = {
  monthlyContribution: "goals.N.monthlyContribution",
  targetDate: "goals.N.targetDate",
  targetReal: "goals.N.targetReal",
  assignedBalance: "goals.N.assignedBalance",
  feePct: "costsRisks.feeBudgetPct",
};

/** The goal the holder means — its id, its name, or one unambiguous
    name the words fall inside. Two matching names refuse: a guess is
    worse than a refusal. */
function resolveGoal(goals: CharterGoal[], asked: string) {
  const id = goals.find((g) => g.id === asked);
  if (id) return { goal: id };
  const fold = (s: string) => s.trim().toLowerCase();
  const named = goals.filter((g) => fold(g.name) === fold(asked));
  if (named.length === 1) return { goal: named[0] };
  if (named.length > 1) return { ambiguous: true };
  const inside = goals.filter((g) => asked.length >= 3 && fold(g.name).includes(fold(asked)));
  if (inside.length === 1) return { goal: inside[0] };
  if (inside.length > 1) return { ambiguous: true };
  return { missing: true };
}

const decimalInput = (value: unknown): string | null =>
  typeof value === "number" || typeof value === "string" ? decimalText(value) : null;

/* The lever writes ONE goal field — or, for feePct, nothing on the goal
   at all (the drag nets out of the blended return instead). The value
   to write is validated here; applying it stays the caller's. */
function leverValue(
  g: CharterGoal,
  lever: WhatIfLever,
  value: unknown,
): { ok: true; write: number | string | null; dragAfter?: number } | { ok: false } {
  const schema = DRAFTABLE[LEVER_FIELD[lever]].schema;
  if (lever === "monthlyContribution") {
    /* "Set to" a number, or "change by" one — {"change": -200}. The
       field's own schema judges the value the goal would carry. */
    let next = decimalInput(value);
    if (value && typeof value === "object" && !Array.isArray(value)) {
      const v = value as Record<string, unknown>;
      const current = decimalText(g.monthlyContribution);
      const change = decimalInput(v.change);
      const set = decimalInput(v.set);
      if ("change" in v) {
        next = current !== null && change !== null ? decAdd(current, change) : null;
      } else if ("set" in v) next = set;
    }
    const n = next === null ? NaN : numericValue(next);
    if (!Number.isFinite(n) || !valueMatchesSchema(schema, n)) return { ok: false };
    return { ok: true, write: n };
  }
  if (lever === "targetDate") {
    const s = typeof value === "string" ? value.trim() : "";
    /* The leaf schema plus a date the math can read — an unparseable
       day would project to unknown, not answer. */
    if (!valueMatchesSchema(schema, s) || Number.isNaN(Date.parse(s))) return { ok: false };
    return { ok: true, write: s };
  }
  const exact = decimalInput(value);
  const n = exact === null ? NaN : numericValue(exact);
  if (!Number.isFinite(n) || !valueMatchesSchema(schema, n)) return { ok: false };
  return { ok: true, write: n, ...(lever === "feePct" ? { dragAfter: n } : {}) };
}

/** The recorded A9 fee drag — weightedMerPct + fxCostPct. A null part
    is a missing input, not a zero: names the field, never defaults. */
function measuredFeeDrag(body: CharterBody): { drag: number | null; missing: string[] } {
  const c = body.costsRisks;
  const missing: string[] = [];
  if (c.weightedMerPct === null || !Number.isFinite(c.weightedMerPct)) {
    missing.push("costsRisks.weightedMerPct");
  }
  if (c.fxCostPct === null || !Number.isFinite(c.fxCostPct)) {
    missing.push("costsRisks.fxCostPct");
  }
  const mer = decimalText(c.weightedMerPct);
  const fx = decimalText(c.fxCostPct);
  return {
    drag: missing.length || mer === null || fx === null ? null : Number(decAdd(mer, fx)),
    missing,
  };
}

/** What a side can't project without — the leaf paths it names. */
function missingFor(body: CharterBody, g: CharterGoal, needsFeeDrag: boolean): string[] {
  const missing: string[] = [];
  if (!Number.isFinite(g.targetReal) || (g.targetReal as number) <= 0) {
    missing.push("goals.N.targetReal");
  }
  if (typeof g.targetDate !== "string" || !g.targetDate) missing.push("goals.N.targetDate");
  for (const m of MIX_KEYS) {
    const row = body.assumptions.rows?.[m];
    if (
      !row ||
      ![row.low, row.base, row.high].every((x) => typeof x === "number" && Number.isFinite(x))
    ) {
      missing.push(`assumptions.rows.${m}`);
    }
  }
  if (needsFeeDrag) missing.push(...measuredFeeDrag(body).missing);
  return missing;
}

function sideOf(
  g: CharterGoal,
  feePct: number | null,
  drag: number,
  body: CharterBody,
  profile: string,
  now: Date,
): WhatIfSide {
  const n = yearsUntilExact(g.targetDate, now) ?? "0";
  const mix = goalMix(g, profile as never, now);
  const cases = SCENARIOS.map((scenario) => {
    const blended = blendedReturnExact(mix, body.assumptions, scenario);
    const returnExact = blended === null ? null : decSub(blended, decimalText(drag) ?? "0");
    const yearlyExact = decimalText(g.monthlyContribution);
    const targetExact = decimalText(g.targetReal);
    const projectedExact = returnExact === null || yearlyExact === null
      ? null
      : futureValueExact(
        g.assignedBalance,
        decMul(yearlyExact, "12"),
        decDiv(returnExact, "100"),
        n,
      );
    const ratioExact = returnExact === null ? null : fundedRatioExact(g, returnExact, now);
    const projected = projectedExact === null ? NaN : Number(projectedExact);
    return {
      scenario,
      returnPct: returnExact === null ? NaN : Number(returnExact),
      projected,
      fundedRatio: ratioExact === null ? 0 : Number(ratioExact),
      gap: targetExact === null || projectedExact === null
        ? NaN
        : Number(decSub(targetExact, projectedExact)),
    };
  });
  return {
    monthlyContribution: g.monthlyContribution,
    assignedBalance: g.assignedBalance,
    targetReal: g.targetReal,
    targetDate: g.targetDate,
    feePct,
    cases,
  };
}

/**
 * Run a what-if: { goalId, lever, value } over the holder's body.
 * ok — both sides' three cases; unknown — a named missing input;
 * refused — an out-of-schema value or an unnameable goal. Never throws.
 */
export function runWhatIf(ask: WhatIfAsk, ctx: WhatIfContext): WhatIfResult {
  const lever = WHAT_IF_LEVERS.includes(ask.lever as WhatIfLever)
    ? (ask.lever as WhatIfLever)
    : null;
  if (!lever) return { kind: "refused", goal: null, lever: null, reason: "bad_lever" };
  const asked = typeof ask.goalId === "string" ? ask.goalId.trim() : "";
  if (!asked) return { kind: "unknown", goal: null, lever, missing: ["goal"] };
  const body = ctx.body;
  const found = resolveGoal(body.goals, asked);
  /* An ambiguous name refuses without naming candidates — a guess is
     worse than a refusal. */
  if (found.ambiguous) return { kind: "refused", goal: null, lever, reason: "ambiguous_goal" };
  if (!found.goal) {
    return { kind: "unknown", goal: null, lever, missing: ["goal"] };
  }
  const goal = found.goal;
  const now = ctx.now ?? new Date();
  const profile = riskRead(body, ctx.investable, now).profile ?? "balanced";

  const applied = leverValue(goal, lever, ask.value);
  if (!applied.ok) {
    return {
      kind: "refused",
      goal: { id: goal.id, name: goal.name },
      lever,
      reason: "out_of_bounds",
    };
  }

  const dragBefore = lever === "feePct" ? measuredFeeDrag(body).drag : null;
  const after: CharterGoal =
    lever === "monthlyContribution"
      ? { ...goal, monthlyContribution: applied.write as number }
      : lever === "targetDate"
        ? { ...goal, targetDate: applied.write as string }
        : lever === "targetReal"
          ? { ...goal, targetReal: applied.write as number }
          : lever === "assignedBalance"
            ? { ...goal, assignedBalance: applied.write as number }
            : goal; // feePct moves no goal field — the drag does.

  /* Missing inputs across both sides — the comparison doesn't exist
     without them, so the whole answer is unknown and says what. */
  const missing = [
    ...missingFor(body, goal, lever === "feePct"),
    ...missingFor(body, after, lever === "feePct"),
  ];
  if (missing.length) {
    return {
      kind: "unknown",
      goal: { id: goal.id, name: goal.name },
      lever,
      missing: [...new Set(missing)],
    };
  }

  /* The before side is the Charter's own A2 projection — charterEval's
     funded ratio runs on the plain blended return, the recorded fees
     already inside it — so it nets nothing, on every lever. A feePct
     what-if moves the after side's return by the change alone: the new
     fee less the measured one (a cut lifts it, a rise lowers it). */
  const beforeDrag = 0;
  const afterDrag = lever === "feePct" ? (applied.dragAfter as number) - (dragBefore as number) : 0;
  const before = sideOf(goal, dragBefore, beforeDrag, body, profile, now);
  const afterSide = sideOf(
    after,
    lever === "feePct" ? (applied.dragAfter as number) : dragBefore,
    afterDrag,
    body,
    profile,
    now,
  );

  /* Every number the card shows, in its display unit — the funded ratio
     as the percent it renders, so a reply's figure check sees what the
     holder sees. */
  const figures = new Set<number>();
  const add = (v: unknown) => {
    if (typeof v === "number" && Number.isFinite(v)) figures.add(v);
  };
  add(goal.targetReal);
  for (const s of [before, afterSide]) {
    add(s.monthlyContribution);
    add(s.assignedBalance);
    add(s.targetReal);
    add(s.feePct);
    for (const c of s.cases) {
      add(c.returnPct);
      add(c.projected);
      add(c.fundedRatio * 100);
      add(c.gap);
    }
  }
  if (typeof ask.value === "number") add(ask.value);
  else if (ask.value && typeof ask.value === "object") {
    for (const x of Object.values(ask.value as Record<string, unknown>)) add(x);
  }

  return {
    kind: "ok",
    goal: { id: goal.id, name: goal.name },
    lever,
    value: ask.value,
    before,
    after: afterSide,
    assumptions: { source: body.assumptions.source, date: body.assumptions.date },
    currency: ctx.currency ?? "CAD",
    figures: [...figures],
  };
}
