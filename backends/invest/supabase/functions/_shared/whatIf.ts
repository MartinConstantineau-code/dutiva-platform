/**
 * whatIf.ts — the server side of the what_if read tool (§5 step 6, D41).
 * The model names {goalId, lever, value} and nothing else; the pure
 * charterWhatIf module computes the projection over the holder's own
 * Charter body — normalized, draft first else signed, chosen by the
 * caller. The result rides TOOL_RESULTS as data; the transcript card
 * renders from the stored result, never from the model's words.
 *
 * ok:true means the read ran — an "unknown" or "refused" outcome is a
 * real answer the card shows, not a transport failure.
 */
import { runWhatIf, type WhatIfResult } from "../../../src/data/charterWhatIf.ts";
import type { CharterBody } from "../../../src/data/charterTypes.ts";
import type { ToolExecutor } from "./tools.ts";

/** The what-if results a turn produced — the card's content and the
    figure check's allowed set. */
export function whatIfResults(
  used: { tool: string; ok: boolean; data?: unknown }[],
): WhatIfResult[] {
  return used
    .filter((r) => r.tool === "what_if" && r.ok && r.data != null)
    .map((r) => r.data as WhatIfResult);
}

/** The lever kinds the turn computed — telemetry's whole picture of a
    what-if (never the value, never Charter text). */
export function whatIfLevers(results: WhatIfResult[]): string[] {
  return results.map((r) => r.lever ?? "?");
}

export function whatIfExecutor(deps: {
  /** The holder's normalized Charter body — draft first, else signed. */
  body: CharterBody;
  /** What's invested — feeds the binding profile, as in charterEval. */
  investable: number | null;
  /** The book's base currency — the card's money unit. */
  currency?: string;
}): ToolExecutor {
  return async (args) => {
    const result = runWhatIf(
      { goalId: args.goalId, lever: args.lever, value: args.value },
      { body: deps.body, investable: deps.investable, currency: deps.currency },
    );
    return {
      id: `whatif:${result.goal?.id ?? String(args.goalId ?? "?").slice(0, 40)}`,
      ok: true,
      data: result,
      /* The card's figures are the reply's citable set — the generic
         tool path admits them, and verifyWhatIfFigures holds the reply
         to them plus the holder's own input (D41). */
      figures: result.kind === "ok" ? result.figures : [],
    };
  };
}
