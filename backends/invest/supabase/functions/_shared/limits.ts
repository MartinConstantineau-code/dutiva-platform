/**
 * limits.ts — the bounds every model call runs inside: how much it may
 * write, how long the turn may take, how many retries it gets, and how big
 * the chat prompt may grow. Pure — the edge passes in clocks and rows.
 */
import { TICKER } from "./chat.ts";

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

export function cleanExtractedPositions(
  rows: { symbol: string; quantity: string; avgCost?: string }[],
): { kept: { symbol: string; quantity: string; avgCost?: string }[]; dropped: number } {
  const num = (v: string) => Number(v.replace(/[,\s$]/g, ""));
  const kept: { symbol: string; quantity: string; avgCost?: string }[] = [];
  for (const r of rows) {
    const symbol = r.symbol.trim().toUpperCase();
    const q = num(r.quantity);
    if (!TICKER.test(symbol) || STATEMENT_WORDS.has(symbol) || !Number.isFinite(q) || q <= 0) {
      continue;
    }
    const row: { symbol: string; quantity: string; avgCost?: string } = {
      symbol,
      quantity: String(q),
    };
    if (r.avgCost !== undefined && r.avgCost !== "") {
      const c = num(r.avgCost);
      if (!Number.isFinite(c) || c < 0) continue;
      row.avgCost = String(c);
    }
    kept.push(row);
  }
  return { kept, dropped: rows.length - kept.length };
}
