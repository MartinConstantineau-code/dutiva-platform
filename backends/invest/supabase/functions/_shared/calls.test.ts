import { assert, assertEquals } from "jsr:@std/assert";
import { gateToolCall, toolPromptBlock } from "./tools.ts";
import { readToolRegistry } from "./toolExec.ts";
import { shapeCall } from "./callsTool.ts";
import { buildCalls } from "./callsPass.ts";
import { entryTranches } from "../../../src/data/calls.ts";
import type { BookMark } from "../../../src/data/bookkeeping.ts";
import type { InvestThesis, MarketSnapshot } from "../../../src/data/types.ts";

/* dutiva-platform ADR-0036: calls are the internal tier's alone. */

Deno.test("read_calls registers only at the internal tier", () => {
  const external = readToolRegistry({ webSearch: false });
  assertEquals(external.read_calls, undefined);
  const refused = gateToolCall({ tool: "read_calls", args: {} }, external);
  assert(!refused.ok);
  assertEquals(refused.reason, "unknown_tool");
  assert(!toolPromptBlock(external).includes("read_calls"));

  const internal = readToolRegistry({ webSearch: false, calls: true });
  assert(toolPromptBlock(internal).includes("read_calls("));
  const one = gateToolCall({ tool: "read_calls", args: { symbol: " amd " } }, internal);
  assert(one.ok);
  if (one.ok) assertEquals(one.args, { symbol: "AMD" });
  const all = gateToolCall({ tool: "read_calls", args: {} }, internal);
  assert(all.ok);
  const bad = gateToolCall({ tool: "read_calls", args: { amount: 5 } }, internal);
  assert(!bad.ok);
});

Deno.test("a stored call reaches Tally with its figures citable", () => {
  const { data, figures } = shapeCall(
    {
      symbol: "AMD",
      asset_class: "equity",
      stance: "buy",
      reasons: [{ code: "uptrend", value: "110", limit: "95" }, { code: "entry_open" }],
      entry: [
        {
          n: 1,
          level: "110",
          basis: "last_close",
          when: "at_or_below",
          open: true,
          amountBase: "3333.33",
          quantity: "21",
        },
      ],
      exit: null,
      size: { budgetBase: "10000", bound: "cash", tier: "t1", sellQuantity: null },
      placement: {
        accountId: "a1",
        accountType: "tfsa",
        rule: "core",
        prefers: null,
        listingCurrency: "USD",
        conversion: true,
      },
      sleeve: "conviction",
      benchmark_symbol: "XQQ.TO",
      benchmark_mark: "101",
      defaults_used: true,
      missing: [],
      mark: "110",
      mark_as_of: "2026-11-30",
      issued_at: "2026-12-01T07:45:00Z",
    },
    (id) => (id === "a1" ? "TFSA" : null),
  );
  assertEquals((data.account as { name: string | null }).name, "TFSA");
  assertEquals((data.benchmark as { symbol: string }).symbol, "XQQ.TO");
  assertEquals(data.usingDefaultCaps, true);
  for (const f of [110, 3333.33, 21, 10000, 95]) assert(figures.includes(f), String(f));
});

Deno.test("the sweep's book becomes one call per symbol, in base currency", () => {
  const snap: MarketSnapshot = {
    assetClass: "equity",
    symbol: "AMD",
    price: "110",
    asOf: "2026-11-30",
    prevClose: null,
    ma50: "105",
    ma200: "95",
    rsi14: "55",
    return7d: null,
    return30d: null,
    vol30d: null,
    week52High: "120",
    week52Low: null,
    fundamentals: null,
    closes30d: ["108", "110"],
    source: "yahoo",
    quoteName: null,
    userId: null,
  };
  const thesis = {
    id: "t1",
    userId: "u1",
    assetClass: "equity",
    symbol: "AMD",
    thesis: "x",
    intent: "core",
    breakRules: [],
    driftRules: [],
    checks: [],
    archetype: "compounder",
    status: "healthy",
    evalDetail: null,
    lastEvaluatedAt: null,
    swot: null,
    reaffirmedAt: "2026-11-20T00:00:00Z",
    createdAt: "2026-01-01T00:00:00Z",
  } as InvestThesis;
  const marked = {
    baseCurrency: "CAD",
    cashTotal: "10000",
    positionsValue: "0",
    totalValue: "100000",
    positions: [],
    warnings: [],
  } as BookMark;
  const calls = buildCalls(
    {
      marked,
      accounts: [
        {
          id: "a1",
          userId: "u1",
          name: "TFSA",
          kind: "paper",
          baseCurrency: "CAD",
          cashBalance: "10000",
          status: "active",
          createdAt: "2026-01-01T00:00:00Z",
        },
      ],
      watchSymbols: new Map(),
      snapshots: new Map([["equity:AMD", snap]]),
      theses: [thesis],
      fxRates: new Map([["USD:CAD", "1.4"]]),
      base: "CAD",
      now: new Date("2026-12-01T12:00:00Z"),
    },
    null,
  );
  assertEquals(calls.length, 1);
  assertEquals(calls[0].stance, "buy");
  assertEquals(calls[0].placement.accountId, "a1");
  assertEquals(calls[0].entry[0].quantity, "21");
});

Deno.test("tranche crossing uses the rounded order level, not the unrounded intermediate", () => {
  const snap = {
    assetClass: "equity",
    symbol: "AMD",
    price: "100.00003",
    asOf: "2026-12-01",
    prevClose: null,
    ma50: "100.000049",
    ma200: "90",
    rsi14: "80",
    return7d: null,
    return30d: null,
    vol30d: null,
    week52High: "200",
    week52Low: null,
    fundamentals: null,
    closes30d: [],
    source: "yahoo",
    quoteName: null,
    userId: null,
  } as MarketSnapshot;
  const entry = entryTranches("100.00003", snap, "t1", "50", "300", "1", false);
  assertEquals(entry.tranches[0].level, "100");
  assertEquals(entry.tranches[0].open, false);
});

Deno.test("an exactly crossed tranche does not use a floating-point tolerance", () => {
  const snap = {
    assetClass: "equity",
    symbol: "AMD",
    price: "100.00005",
    asOf: "2026-12-01",
    prevClose: null,
    ma50: "100",
    ma200: "90",
    rsi14: "80",
    return7d: null,
    return30d: null,
    vol30d: null,
    week52High: "200",
    week52Low: null,
    fundamentals: null,
    closes30d: [],
    source: "yahoo",
    quoteName: null,
    userId: null,
  } as MarketSnapshot;
  const entry = entryTranches("100.00005", snap, "t1", "50", "300", "1", false);
  assertEquals(entry.tranches[0].basis, "ma50");
  assertEquals(entry.tranches[0].open, false);
});

Deno.test("crypto tranche sizing floors exact decimal division, not binary floating error", () => {
  const snap = {
    assetClass: "crypto",
    symbol: "BTC",
    price: "0.1",
    asOf: "2026-12-01",
    prevClose: null,
    ma50: "0.09",
    ma200: "0.08",
    rsi14: "55",
    return7d: null,
    return30d: null,
    vol30d: null,
    week52High: "0.12",
    week52Low: null,
    fundamentals: null,
    closes30d: [],
    source: "coingecko",
    quoteName: null,
    userId: null,
  } as MarketSnapshot;
  const entry = entryTranches("0.1", snap, "t1", "50", "0.3", "1", true);
  assertEquals(entry.tranches[0].quantity, "1");
});
