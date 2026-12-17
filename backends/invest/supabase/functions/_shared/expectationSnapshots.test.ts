import { assertEquals } from "jsr:@std/assert";
import {
  EXPECTATION_CALIBRATION_BENCHMARK,
  EXPECTATION_SNAPSHOT_VERSION,
  expectationHorizonDue,
  expectationOutcomeRow,
  expectationSnapshotRow,
  summarizeExpectationOutcomes,
} from "../../../src/data/expectationSnapshots.ts";

const now = new Date("2026-12-15T12:00:00Z");

function fundamentals(): Record<string, unknown> {
  return {
    expectationsInputVersion: "deep_inputs_v2",
    estimatesAsOf: "2026-12-01T15:00:00Z",
    estimatesSource: "yahoo_analysis",
    forwardPE: 45,
    nextYearEpsGrowthPct: 4,
    nextYearRevenueGrowthPct: 8,
    numberOfAnalystOpinions: 8,
    marketCap: 1_000_000_000_000,
    freeCashflow: 20_000_000_000,
    quoteCurrency: "USD",
    financialCurrency: "USD",
    quoteType: "EQUITY",
    sector: "Technology",
    industry: "Consumer Electronics",
    holderNote: "never shared",
    reverseImpliedShadow: { transitional: true },
  };
}

Deno.test("expectation snapshot freezes dated inputs, assessment and evidence", () => {
  const row = expectationSnapshotRow({
    assetClass: "equity",
    symbol: "aapl",
    quotePrice: "250.5",
    quotePriceAsOf: "2026-12-01T15:05:00Z",
    fundamentals: fundamentals(),
    now,
  });
  assertEquals(row?.asset_class, "equity");
  assertEquals(row?.symbol, "AAPL");
  assertEquals(row?.as_of, "2026-12-01");
  assertEquals(row?.model_version, EXPECTATION_SNAPSHOT_VERSION);
  assertEquals(row?.inputs.quotePrice, 250.5);
  assertEquals(
    row?.inputs.calibrationBenchmark,
    EXPECTATION_CALIBRATION_BENCHMARK,
  );
  assertEquals(row?.assessment.calibration, {
    benchmarkSymbol: EXPECTATION_CALIBRATION_BENCHMARK,
    horizonsMonths: [1, 3, 6, 12],
    activation: "research_only",
  });
  assertEquals(row?.implied.modelVersion, "reverse_implied_shadow_v1");
  assertEquals(row?.inputs.holderNote, undefined);
  assertEquals(row?.inputs.reverseImpliedShadow, undefined);
  assertEquals(Array.isArray(row?.evidence.atoms), true);
  assertEquals((row?.evidence.atoms as unknown[]).length > 0, true);
});

Deno.test("expectation snapshot fails closed without a reproducible dated input snapshot", () => {
  for (
    const patch of [
      { expectationsInputVersion: "deep_inputs_v1" },
      { estimatesAsOf: "2026-12-16T12:00:00Z" },
      { estimatesAsOf: "not-a-date" },
    ]
  ) {
    const row = expectationSnapshotRow({
      assetClass: "equity",
      symbol: "AAPL",
      quotePrice: 250,
      quotePriceAsOf: "2026-12-01T15:05:00Z",
      fundamentals: { ...fundamentals(), ...patch },
      now,
    });
    assertEquals(row, null);
  }
  assertEquals(
    expectationSnapshotRow({
      assetClass: "equity",
      symbol: "AAPL",
      quotePrice: 0,
      quotePriceAsOf: "2026-12-01T15:05:00Z",
      fundamentals: fundamentals(),
      now,
    }),
    null,
  );
});

Deno.test("expectation outcome measures raw and benchmark-adjusted returns", () => {
  const snapshot = expectationSnapshotRow({
    assetClass: "equity",
    symbol: "AAPL",
    quotePrice: 100,
    quotePriceAsOf: "2026-12-01T15:05:00Z",
    fundamentals: fundamentals(),
    now,
  })!;
  const row = expectationOutcomeRow({
    snapshot,
    horizonMonths: 1,
    closingMark: 110,
    benchmarkIssuedMark: 200,
    benchmarkClosingMark: 204,
    fxIssuedRate: 1.25,
    fxClosingRate: 1.5,
    now,
  });
  assertEquals(row?.symbol_return_pct, 10);
  assertEquals(row?.benchmark_return_pct, 2);
  assertEquals(row?.excess_vs_benchmark_pct, 8);
  assertEquals(row?.fx_adjusted_symbol_return_pct, 32);
  assertEquals(row?.fx_adjusted_excess_vs_benchmark_pct, 30);
  assertEquals(row?.symbol_currency, "USD");
  assertEquals(row?.benchmark_symbol, EXPECTATION_CALIBRATION_BENCHMARK);
  assertEquals(
    row?.expectation_gap,
    (snapshot.assessment.shallow as Record<string, unknown>).expectationGap,
  );
});

Deno.test("expectation horizon due uses the calibration month approximations", () => {
  assertEquals(expectationHorizonDue("2026-11-15", 1, now), true);
  assertEquals(expectationHorizonDue("2026-11-20", 1, now), false);
  assertEquals(expectationHorizonDue("2026-06-15", 6, now), true);
  assertEquals(expectationHorizonDue("bad-date", 6, now), false);
});

Deno.test("calibration summary buckets outcomes without activating a gate", () => {
  const rows = [
    {
      horizon_months: 1,
      expectation_gap: "favorable",
      confidence: "low",
      symbol_return_pct: 10,
      benchmark_return_pct: 2,
      excess_vs_benchmark_pct: 8,
      fx_adjusted_symbol_return_pct: 12,
      fx_adjusted_excess_vs_benchmark_pct: 10,
    },
    {
      horizon_months: 1,
      expectation_gap: "favorable",
      confidence: "low",
      symbol_return_pct: 4,
      benchmark_return_pct: 2,
      excess_vs_benchmark_pct: 2,
      fx_adjusted_symbol_return_pct: 4,
      fx_adjusted_excess_vs_benchmark_pct: 2,
    },
    {
      horizon_months: 1,
      expectation_gap: "fragile",
      confidence: "low",
      symbol_return_pct: -5,
      benchmark_return_pct: 1,
      excess_vs_benchmark_pct: -6,
      fx_adjusted_symbol_return_pct: -5,
      fx_adjusted_excess_vs_benchmark_pct: -6,
    },
  ];
  const summary = summarizeExpectationOutcomes(rows);
  assertEquals(summary.length, 2);
  const favorable = summary.find((row) => row.expectationGap === "favorable");
  assertEquals(favorable?.count, 2);
  assertEquals(favorable?.meanSymbolReturnPct, 7);
  assertEquals(favorable?.meanExcessVsBenchmarkPct, 5);
  assertEquals(favorable?.fxAdjustedCount, 2);
  assertEquals(favorable?.meanFxAdjustedSymbolReturnPct, 8);
  assertEquals(favorable?.meanFxAdjustedExcessVsBenchmarkPct, 6);
});
