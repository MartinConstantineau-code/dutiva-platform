import { assert, assertEquals } from "jsr:@std/assert";
import {
  CALL_TIMEOUT_MS,
  callTimeout,
  cleanExtractedPositions,
  fitChatPrompt,
  MAX_TOKENS,
  MIN_CALL_MS,
  PERSIST_MARGIN_MS,
  startTurn,
  subTurn,
  takeRetry,
} from "./limits.ts";
import { draftInputJson } from "./chat.ts";

Deno.test("every call kind has an output cap", () => {
  for (const k of ["chat", "voice", "digest", "draft", "reformat", "vision"] as const) {
    assert(MAX_TOKENS[k] > 0 && MAX_TOKENS[k] <= 1000, k);
  }
});

Deno.test("a turn's calls stay inside the edge wall clock", () => {
  const t = startTurn(0, 150_000);
  assertEquals(t.deadline, 150_000 - PERSIST_MARGIN_MS);
  // Early on, a call gets the full per-call timeout.
  assertEquals(callTimeout(t, 0), CALL_TIMEOUT_MS);
  // Later, only what's left.
  assertEquals(callTimeout(t, 100_000), 40_000);
  // Too little left to be worth starting.
  assertEquals(callTimeout(t, t.deadline - MIN_CALL_MS + 1), null);
});

Deno.test("one retry per turn, shared; each batch draft gets its own", () => {
  const t = startTurn(0, 150_000);
  assert(takeRetry(t));
  assert(!takeRetry(t));
  const d = subTurn(t);
  assertEquals(d.deadline, t.deadline);
  assert(takeRetry(d));
  assert(!takeRetry(d));
});

Deno.test("fitChatPrompt cuts history, then memories — never the portfolio", () => {
  const ctx = {
    portfolio: { holdings: [{ symbol: "XEQT.TO" }] },
    memories: Array.from({ length: 10 }, (_, i) => ({ text: `memory ${i} `.repeat(45) })),
    recentAlerts: [],
    watchlist: ["AAPL"],
  };
  const history = Array.from({ length: 12 }, (_, i) => ({
    role: i % 2 ? "assistant" : "user",
    content: `turn ${i} `.repeat(70),
  }));
  const full = fitChatPrompt(ctx, history, "Hi", 1_000_000);
  assertEquals(full.trimmed, []);
  assert(full.user.includes("turn 0"));

  const tight = fitChatPrompt(ctx, history, "How is XEQT doing?", 3_000);
  assert(tight.user.length <= 3_000);
  assert(tight.trimmed.includes("history"));
  assert(tight.trimmed.includes("memories"));
  assert(tight.user.includes("XEQT.TO"));
  assert(tight.user.includes("MESSAGE How is XEQT doing?"));
  assert(!tight.over);
  // The newest turn outlasts the oldest.
  const mid = fitChatPrompt(ctx, history, "Hi", 6_500);
  assert(!mid.user.includes("turn 0 "));
  assert(mid.user.includes("turn 11"));
});

Deno.test("fitChatPrompt reports a portfolio too big to fit", () => {
  const ctx = { portfolio: { holdings: "x".repeat(5_000) } };
  const r = fitChatPrompt(ctx, [], "Hi", 1_000);
  assert(r.over);
  assert(r.user.includes("x".repeat(5_000)));
});

Deno.test("cleanExtractedPositions keeps real rows, drops misreads", () => {
  const r = cleanExtractedPositions([
    { symbol: "xeqt.to", quantity: "10", avgCost: "$31.50" },
    { symbol: "VFV.TO", quantity: "1,250" },
    { symbol: "Total", quantity: "12" },
    { symbol: "AAPL", quantity: "0" },
    { symbol: "SHOP", quantity: "n/a" },
    { symbol: "MSFT", quantity: "2", avgCost: "about 400" },
  ]);
  assertEquals(r.kept, [
    { symbol: "XEQT.TO", quantity: "10", avgCost: "31.5" },
    { symbol: "VFV.TO", quantity: "1250" },
  ]);
  assertEquals(r.dropped, 4);
});

Deno.test("cleanExtractedPositions keeps exact small quantities and decimal commas", () => {
  const r = cleanExtractedPositions([
    { symbol: "BTC", quantity: "0.000000000000000123", avgCost: "102,450.25" },
    { symbol: "ETH", quantity: "0,5" },
  ]);
  assertEquals(r.kept, [
    { symbol: "BTC", quantity: "0.000000000000000123", avgCost: "102450.25" },
    { symbol: "ETH", quantity: "0.5" },
  ]);
  assertEquals(r.dropped, 0);
});

Deno.test("cleanExtractedPositions merges split rows for one symbol exactly", () => {
  const r = cleanExtractedPositions([
    { symbol: "VFV", quantity: "2", avgCost: "100", currency: "CAD" },
    { symbol: "vfv", quantity: "1", avgCost: "130" },
    { symbol: "VFV", quantity: "1" },
  ]);
  assertEquals(r.kept, [
    { symbol: "VFV", quantity: "4", avgCost: "110", currency: "CAD" },
  ]);
  assertEquals(r.dropped, 0);
});

Deno.test("draftInputJson keeps the figures when the input is long", () => {
  const input = {
    thesis: "long authored text ".repeat(300),
    breakRules: [{ title: "x".repeat(500) }],
    symbol: "SHOP",
    lang: "en",
    holder: { horizon: "long", mandate: "retirement" },
    context: { price: 152.4, ma200: 140.1 },
  };
  const out = draftInputJson(input, 1_000);
  assert(out.length <= 1_000);
  const parsed = JSON.parse(out);
  assertEquals(parsed.context, { price: 152.4, ma200: 140.1 });
  assertEquals(parsed.symbol, "SHOP");
  assertEquals(parsed.holder.mandate, "retirement");
  assertEquals(parsed.thesis, undefined);
  // Short input passes whole, head keys first.
  const short = draftInputJson({ note: "n", symbol: "X", context: { price: 1 } });
  assertEquals(short, '{"symbol":"X","context":{"price":1},"note":"n"}');
});
