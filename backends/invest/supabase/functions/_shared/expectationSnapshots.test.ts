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
    operatingCashflow: 25_000_000_000,
    totalRevenue: 100_000_000_000,
    operatingMarginPct: 30,
    quoteCurrency: "USD",
    financialCurrency: "USD",
    quoteType: "EQUITY",
    sector: "Technology",
    industry: "Consumer Electronics",
    holderNote: "never shared",
    reverseImpliedShadow: { transitional: true },
    bankResidualIncomeShadow: { transitional: true },
    insurerResidualIncomeShadow: { transitional: true },
    reitDistributionShadow: { transitional: true },
    cyclicalNormalizedEarningsShadow: { transitional: true },
    deepGapShadow: { transitional: true },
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
  assertEquals(row?.inputs.bankResidualIncomeShadow, undefined);
  assertEquals(row?.inputs.insurerResidualIncomeShadow, undefined);
  assertEquals(row?.inputs.reitDistributionShadow, undefined);
  assertEquals(row?.inputs.cyclicalNormalizedEarningsShadow, undefined);
  assertEquals(row?.inputs.deepGapShadow, undefined);
  const deepGap = row?.assessment.deepGap as Record<string, unknown>;
  assertEquals(deepGap.modelVersion, "deep_gap_shadow_v2");
  assertEquals(deepGap.status, "assessed");
  assertEquals(deepGap.evidenceOwnerCashFlowGrowthPct, 8);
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

Deno.test("expectation snapshot freezes bank inputs and the bank shadow artifact", () => {
  const row = expectationSnapshotRow({
    assetClass: "equity",
    symbol: "td.to",
    quotePrice: 151.2,
    quotePriceAsOf: "2026-12-01T15:05:00Z",
    fundamentals: {
      ...fundamentals(),
      sector: "Financial Services",
      industry: "Banks - Diversified",
      quoteCurrency: "CAD",
      financialCurrency: "CAD",
      priceToBook: 2,
      returnOnEquityPct: 13.5,
      bookValuePerShare: 75,
      bookValueAsOf: "2026-10-31",
    },
    now,
  });
  assertEquals(row?.inputs.priceToBook, 2);
  assertEquals(row?.inputs.bookValuePerShare, 75);
  assertEquals(row?.inputs.bookValueAsOf, "2026-10-31");
  const bank = row?.implied.bankResidualIncome as Record<string, unknown>;
  assertEquals(bank.modelVersion, "bank_residual_income_shadow_v1");
  assertEquals(bank.status, "supported");
  assertEquals(bank.requiredReturnOnEquityPct, 15.5);
  assertEquals(bank.bookValueCurrency, "CAD");
  assertEquals(row?.implied.status, "unsupported");
});

Deno.test("expectation snapshot freezes insurer inputs and the insurer shadow artifact", () => {
  const row = expectationSnapshotRow({
    assetClass: "equity",
    symbol: "ifu.to",
    quotePrice: 150,
    quotePriceAsOf: "2026-12-01T15:05:00Z",
    fundamentals: {
      ...fundamentals(),
      sector: "Financial Services",
      industry: "Insurance - Diversified",
      quoteCurrency: "CAD",
      financialCurrency: "CAD",
      priceToBook: 1.5,
      returnOnEquityPct: 13,
      bookValuePerShare: 50,
      bookValueAsOf: "2026-09-30",
    },
    now,
  });
  assertEquals(row?.inputs.priceToBook, 1.5);
  assertEquals(row?.inputs.bookValuePerShare, 50);
  const insurer = row?.implied.insurerResidualIncome as Record<string, unknown>;
  assertEquals(insurer.modelVersion, "insurer_residual_income_shadow_v1");
  assertEquals(insurer.status, "supported");
  assertEquals(insurer.requiredReturnOnEquityPct, 14);
  assertEquals(insurer.requiredReturnOnEquityLowPct, 12);
  assertEquals(insurer.requiredReturnOnEquityHighPct, 17.5);
  assertEquals(insurer.bookValueCurrency, "CAD");
  assertEquals(row?.implied.status, "unsupported");
});

Deno.test("expectation snapshot freezes REIT inputs and the distribution shadow artifact", () => {
  const row = expectationSnapshotRow({
    assetClass: "equity",
    symbol: "rei.un.to",
    quotePrice: 20,
    quotePriceAsOf: "2026-12-01T15:05:00Z",
    fundamentals: {
      ...fundamentals(),
      sector: "Real Estate",
      industry: "REIT - Retail",
      quoteCurrency: "CAD",
      financialCurrency: "CAD",
      dividendYield: 5,
    },
    now,
  });
  assertEquals(row?.inputs.dividendYield, 5);
  const reit = row?.implied.reitDistribution as Record<string, unknown>;
  assertEquals(reit.modelVersion, "reit_distribution_shadow_v1");
  assertEquals(reit.status, "supported");
  assertEquals(reit.requiredDistributionGrowthPct, 3);
  assertEquals(reit.requiredDistributionGrowthLowPct, 2);
  assertEquals(reit.requiredDistributionGrowthHighPct, 5);
  assertEquals(row?.implied.status, "unsupported");
});

Deno.test("expectation snapshot freezes cyclical inputs and the normalized-earnings artifact", () => {
  const row = expectationSnapshotRow({
    assetClass: "equity",
    symbol: "cnq.to",
    quotePrice: 45,
    quotePriceAsOf: "2026-12-01T15:05:00Z",
    fundamentals: {
      ...fundamentals(),
      sector: "Energy",
      industry: "Oil & Gas Integrated",
      quoteCurrency: "CAD",
      financialCurrency: "CAD",
      marketCap: 20_000_000_000,
      annualFinancials: [
        { year: 2022, earnings: 800_000_000, currency: "CAD" },
        { year: 2023, earnings: 1_200_000_000, currency: "CAD" },
        { year: 2024, earnings: 900_000_000, currency: "CAD" },
        { year: 2025, earnings: 1_500_000_000, currency: "CAD" },
      ],
    },
    now,
  });
  assertEquals(Array.isArray(row?.inputs.annualFinancials), true);
  const cyclical = row?.implied.cyclicalNormalizedEarnings as Record<
    string,
    unknown
  >;
  assertEquals(cyclical.modelVersion, "cyclical_normalized_earnings_shadow_v1");
  assertEquals(cyclical.status, "supported");
  assertEquals(cyclical.requiredNormalizedEarningsGrowthPct, 3.3);
  assertEquals(cyclical.normalizedEarnings, 1_100_000_000);
  assertEquals(cyclical.normalizedPriceToEarnings, 18.18);
  assertEquals(row?.implied.status, "unsupported");
});
