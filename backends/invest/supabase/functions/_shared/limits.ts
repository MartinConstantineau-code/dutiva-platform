/**
 * limits.ts — the bounds every model call runs inside: how much it may
 * write, how long the turn may take, how many retries it gets, and how big
 * the chat prompt may grow. Pure — the edge passes in clocks and rows.
 */
import { TICKER } from "./chat.ts";
import { decAdd, decCmp, decDiv, decMul, fromScaled, parseAmount, toScaled } from "../../../src/data/fx.ts";

/* Output caps per call kind. A bilingual 4-sentence reply plus one action
   is ~400 tokens; a bilingual check-up draft with six rules is ~600. The
   caps leave room and stop a runaway reply long before the call timeout. */
export const MAX_TOKENS = {
  chat: 700,
  /* Depth mode (D36): 8–12 short sentences in each language plus the JSON
     envelope is ~1,000 tokens; the cap leaves room for one action. */
  chatDeep: 1500,
  voice: 120,
  digest: 300,
  /* The digest plus its story → check-up links (D18). */
  digestLinks: 500,
  draft: 900,
  reformat: 700,
  vision: 800,
} as const;

/** One model call never waits longer than this, whatever time is left. */
export const CALL_TIMEOUT_MS = 110_000;
/** A call isn't started with less than this left — it would only time out. */
export const MIN_CALL_MS = 15_000;
/** Time kept back after the last call to write the thread, cards and claim. */
export const PERSIST_MARGIN_MS = 10_000;

/**
 * The chat prompt (CONTEXT + HISTORY + MESSAGE) in characters, ~4 per
 * token: ~5k tokens, which with the ~1.3k-token system prompt and the
 * 700-token reply cap fits the self-hosted 8,192-token window. Over it,
 * the start of the prompt — the portfolio — is what a server cuts.
 */
export const CHAT_PROMPT_BUDGET_CHARS = 20_000;

/**
 * A turn's clock and retry budget. One retry per turn, shared by transient
 * failures and the reply-contract repair — not one per call — so a turn is
 * at most two calls on a rung before it walks to the next one.
 */
export interface Turn {
  deadline: number;
  retriesLeft: number;
}

export function startTurn(startedAt: number, wallMs: number, retries = 1): Turn {
  return { deadline: startedAt + wallMs - PERSIST_MARGIN_MS, retriesLeft: retries };
}

/** A fresh retry budget on the same clock — each draft in a batch gets one. */
export function subTurn(turn: Turn, retries = 1): Turn {
  return { deadline: turn.deadline, retriesLeft: retries };
}

/** Timeout for the next call, or null when the turn has no time for one. */
export function callTimeout(turn: Turn, now = Date.now()): number | null {
  const left = turn.deadline - now;
  return left < MIN_CALL_MS ? null : Math.min(CALL_TIMEOUT_MS, left);
}

/** Spend the turn's retry if it has one. */
export function takeRetry(turn: Turn): boolean {
  if (turn.retriesLeft <= 0) return false;
  turn.retriesLeft--;
  return true;
}

/**
 * The chat user prompt inside the budget. What goes first: the oldest
 * history turns, then memories, then the recent-alert list, then the
 * watchlist — never the portfolio, check-ups, goals or the message. Returns
 * what was cut (kinds only) so telemetry can count it.
 */
export function fitChatPrompt(
  ctx: Record<string, unknown>,
  history: { role: string; content: string }[],
  message: string,
  budget = CHAT_PROMPT_BUDGET_CHARS,
): { user: string; trimmed: string[]; over: boolean } {
  const c: Record<string, unknown> = { ...ctx };
  const h = [...history];
  const trimmed = new Set<string>();
  const build = () =>
    `CONTEXT ${JSON.stringify(c)}\n\n` +
    (h.length ? `HISTORY ${JSON.stringify(h)}\n\n` : "") +
    `MESSAGE ${message}`;
  let user = build();
  while (user.length > budget && h.length) {
    h.shift();
    trimmed.add("history");
    user = build();
  }
  for (const key of ["memories", "recentAlerts", "watchlist"]) {
    const list = Array.isArray(c[key]) ? [...(c[key] as unknown[])] : [];
    while (user.length > budget && list.length) {
      list.pop();
      c[key] = [...list];
      trimmed.add(key);
      user = build();
    }
  }
  return { user, trimmed: [...trimmed], over: user.length > budget };
}

/**
 * Rows read off a statement image become a positions card only when each
 * one is a real ticker with a positive quantity (and, when given, a cost
 * that is a number). The rest drop — a card of misread rows is worse than
 * a shorter one — and the count is reported.
 */
/* Statement row labels that pass as tickers once uppercased. */
const STATEMENT_WORDS = new Set([
  "TOTAL",
  "SUBTOTAL",
  "CASH",
  "BALANCE",
  "ACCOUNT",
  "TOTAL.",
  "TOTAUX",
  "ESPECES",
  "SOLDE",
]);

export interface ExtractedPosition {
  symbol: string;
  quantity: string;
  avgCost?: string;
  currency?: string;
}

export function cleanExtractedPositions(
  rows: ExtractedPosition[],
): { kept: ExtractedPosition[]; dropped: number } {
  /* Quantities and costs stay decimal text end to end. Number() would
     round small crypto quantities before the fixed-precision path ever saw
     them; parseAmount keeps the statement's grouping and decimal marks. */
  const decimal = (v: string): string | null => {
    const parsed = parseAmount(v.replace(/[$£€]/g, ""));
    return parsed === null ? null : fromScaled(toScaled(parsed));
  };
  type Acc = {
    quantity: string;
    costedQuantity: string;
    costTotal: string;
    costRows: number;
    firstCost: string | null;
    currency?: string;
  };
  const bySymbol = new Map<string, Acc>();
  let valid = 0;
  for (const r of rows) {
    const symbol = r.symbol.trim().toUpperCase();
    const q = decimal(r.quantity);
    if (!TICKER.test(symbol) || STATEMENT_WORDS.has(symbol) || q === null || decCmp(q, "0") <= 0) {
      continue;
    }
    let cost: string | null = null;
    if (r.avgCost !== undefined && r.avgCost !== "") {
      cost = decimal(r.avgCost);
      if (cost === null || decCmp(cost, "0") < 0) continue;
    }
    valid++;
    const currency = String(r.currency ?? "").trim().toUpperCase();
    const acc = bySymbol.get(symbol) ?? {
      quantity: "0",
      costedQuantity: "0",
      costTotal: "0",
      costRows: 0,
      firstCost: null,
    };
    if (acc.currency === undefined && /^[A-Z]{3}$/.test(currency)) acc.currency = currency;
    acc.quantity = decAdd(acc.quantity, q);
    /* A statement can split one holding across rows. The position table has
       one row per symbol, so the rows merge here; the cost is the exact
       quantity-weighted average of the rows that carried one. */
    if (cost !== null) {
      acc.costedQuantity = decAdd(acc.costedQuantity, q);
      acc.costTotal = decAdd(acc.costTotal, decMul(q, cost));
      acc.costRows++;
      acc.firstCost ??= cost;
    }
    bySymbol.set(symbol, acc);
  }
  const kept = [...bySymbol.entries()].map(([symbol, acc]) => ({
    symbol,
    quantity: acc.quantity,
    ...(decCmp(acc.costedQuantity, "0") > 0
      ? {
        avgCost: acc.costRows === 1 && acc.firstCost !== null
          ? acc.firstCost
          : decDiv(acc.costTotal, acc.costedQuantity),
      }
      : {}),
    ...(acc.currency !== undefined ? { currency: acc.currency } : {}),
  }));
  return { kept, dropped: rows.length - valid };
}
