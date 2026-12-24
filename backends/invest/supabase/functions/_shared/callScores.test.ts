import { assertEquals } from "jsr:@std/assert";
import { snapKey } from "../../../src/data/types.ts";
import type { MarketSnapshot } from "../../../src/data/types.ts";
import { scoreShape } from "./callScores.ts";

const base = {
  id: "c1",
  user_id: "u1",
  asset_class: "equity",
  symbol: "VRT",
  stance: "buy",
  reasons: [{ code: "entry_open" }],
  sleeve: "conviction",
  benchmark_symbol: "XQQ.TO",
  mark: 100,
  benchmark_mark: 200,
  issued_at: "2026-01-01T00:00:00Z",
  size: {},
};

function snaps(symbolPrice: number, benchmarkPrice: number): Map<string, MarketSnapshot> {
  const out = new Map<string, MarketSnapshot>();
  for (const [assetClass, symbol, price] of [
    ["equity", "VRT", symbolPrice],
    ["etf", "XQQ.TO", benchmarkPrice],
  ] as const) {
    out.set(snapKey(assetClass, symbol), {
      assetClass,
      symbol,
      price: String(price),
      asOf: "2026-02-01",
    } as MarketSnapshot);
  }
  return out;
}

const now = new Date("2026-02-01T00:00:00Z");

Deno.test("call scoring: a buy is measured against the benchmark and doing nothing", () => {
  const s = scoreShape(base, 1, snaps(110, 204), now)!;
  assertEquals(s.symbol_return_pct, "10");
  assertEquals(s.benchmark_return_pct, "2");
  assertEquals(s.excess_vs_benchmark_pct, "8");
  assertEquals(s.excess_vs_doing_nothing_pct, "10");
  assertEquals(s.reasons, ["entry_open"]);
});

Deno.test("call scoring: an exit is credited when the symbol falls", () => {
  const s = scoreShape({ ...base, stance: "exit" }, 1, snaps(90, 196), now)!;
  assertEquals(s.symbol_return_pct, "-10");
  assertEquals(s.benchmark_return_pct, "-2");
  assertEquals(s.excess_vs_benchmark_pct, "12");
  assertEquals(s.excess_vs_doing_nothing_pct, "10");
});

Deno.test("call scoring: a partial trim is proportional to the sold share", () => {
  const s = scoreShape(
    { ...base, stance: "trim", size: { sellQuantity: "1", positionQuantity: "4" } },
    1,
    snaps(90, 200),
    now,
  )!;
  assertEquals(s.excess_vs_doing_nothing_pct, "2.5");
});

Deno.test("call scoring: a missing close does not invent a score", () => {
  const s = scoreShape(base, 1, new Map(), now);
  assertEquals(s, null);
});
