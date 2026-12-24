import { assertEquals } from "jsr:@std/assert";
import {
  buildExpectationCalibrationReport,
  EXPECTATION_CALIBRATION_REPORT_VERSION,
  expectationCalibrationReportEnvelope,
  SHALLOW_EXPECTATION_MODEL_VERSION,
} from "../../../src/data/expectationCalibration.ts";

const now = new Date("2026-12-16T12:00:00Z");

function snapshot(overrides: Record<string, unknown> = {}) {
  return {
    asset_class: "equity",
    symbol: "AAPL",
    as_of: "2026-11-01",
    model_version: "expectation_research_v1",
    implied: {
      modelVersion: "reverse_implied_shadow_v1",
      status: "cash_generative",
      bankResidualIncome: {
        modelVersion: "bank_residual_income_shadow_v1",
        status: "unsupported",
      },
      insurerResidualIncome: {
        modelVersion: "insurer_residual_income_shadow_v1",
        status: "unsupported",
      },
      reitDistribution: {
        modelVersion: "reit_distribution_shadow_v1",
        status: "unsupported",
      },
      cyclicalNormalizedEarnings: {
        modelVersion: "cyclical_normalized_earnings_shadow_v1",
        status: "unsupported",
      },
    },
    assessment: {
      shallow: { expectationGap: "favorable" },
      deepGap: {
        modelVersion: "deep_gap_shadow_v1",
        status: "assessed",
        expectationGap: "fragile",
        confidence: "low",
      },
    },
    ...overrides,
  };
}

function outcome(overrides: Record<string, unknown> = {}) {
  return {
    asset_class: "equity",
    symbol: "AAPL",
    as_of: "2026-11-01",
    model_version: "expectation_research_v1",
    horizon_months: 1,
    expectation_gap: "favorable",
    confidence: "low",
    symbol_return_pct: 10,
    benchmark_return_pct: 2,
    excess_vs_benchmark_pct: 8,
    fx_adjusted_symbol_return_pct: 9,
    fx_adjusted_excess_vs_benchmark_pct: 7,
    ...overrides,
  };
}

Deno.test("calibration report aggregates coverage and shallow/deep outcome buckets", () => {
  const operating = snapshot();
  const bank = snapshot({
    symbol: "TD.TO",
    implied: {
      modelVersion: "reverse_implied_shadow_v1",
      status: "unsupported",
      bankResidualIncome: {
        modelVersion: "bank_residual_income_shadow_v1",
        status: "supported",
      },
      insurerResidualIncome: {
        modelVersion: "insurer_residual_income_shadow_v1",
        status: "unsupported",
      },
      reitDistribution: {
        modelVersion: "reit_distribution_shadow_v1",
        status: "supported",
      },
      cyclicalNormalizedEarnings: {
        modelVersion: "cyclical_normalized_earnings_shadow_v1",
        status: "supported",
      },
    },
    assessment: {
      shallow: { expectationGap: "unknown" },
      deepGap: {
        modelVersion: "deep_gap_shadow_v1",
        status: "insufficient_evidence",
        expectationGap: "unknown",
        confidence: "low",
      },
    },
  });
  const report = buildExpectationCalibrationReport({
    snapshots: [bank, operating, operating],
    outcomes: [
      outcome({ symbol: "UNMATCHED" }),
      outcome(),
      outcome(),
    ],
    now,
  });

  assertEquals(report.reportVersion, EXPECTATION_CALIBRATION_REPORT_VERSION);
  assertEquals(report.generatedAt, now.toISOString());
  assertEquals(report.activation, "research_only");
  assertEquals(report.snapshotCount, 2);
  assertEquals(report.outcomeCount, 2);
  assertEquals(report.matchedOutcomeCount, 1);
  assertEquals(report.unmatchedOutcomeCount, 1);
  assertEquals(
    report.coverage.find((row) => row.model === "shallow"),
    {
      model: "shallow",
      modelVersion: SHALLOW_EXPECTATION_MODEL_VERSION,
      snapshotCount: 2,
      assessedCount: 1,
      coveragePct: 50,
      unassessedCount: 1,
    },
  );
  assertEquals(
    report.coverage.find((row) => row.model === "reverse_implied")
      ?.assessedCount,
    1,
  );
  assertEquals(
    report.coverage.find((row) => row.model === "deep_gap")?.assessedCount,
    1,
  );
  assertEquals(
    report.coverage.find((row) => row.model === "bank_residual_income")
      ?.assessedCount,
    1,
  );
  assertEquals(
    report.coverage.find((row) => row.model === "insurer_residual_income")
      ?.assessedCount,
    0,
  );
  assertEquals(
    report.coverage.find((row) => row.model === "reit_distribution")
      ?.assessedCount,
    1,
  );
  assertEquals(
    report.coverage.find((row) => row.model === "cyclical_normalized_earnings")
      ?.assessedCount,
    1,
  );
  assertEquals(report.buckets.length, 2);
  assertEquals(report.buckets[0], {
    model: "deep_gap",
    modelVersion: "deep_gap_shadow_v1",
    horizonMonths: 1,
    expectationGap: "fragile",
    confidence: "low",
    count: 1,
    uniqueSymbolCount: 1,
    benchmarkedCount: 1,
    meanSymbolReturnPct: 10,
    meanBenchmarkReturnPct: 2,
    meanExcessVsBenchmarkPct: 8,
    fxAdjustedCount: 1,
    meanFxAdjustedSymbolReturnPct: 9,
    meanFxAdjustedExcessVsBenchmarkPct: 7,
  });
  assertEquals(report.buckets[1].model, "shallow");
  assertEquals(report.buckets[1].expectationGap, "favorable");
  assertEquals(report.buckets[1].confidence, "unscored");
  assertEquals(
    report.limitations.includes("research_only_not_activation"),
    true,
  );
  assertEquals(
    report.limitations.includes("shallow_gap_confidence_is_unscored"),
    true,
  );
});

Deno.test("coverage stays separated by artifact model version", () => {
  const current = snapshot();
  const prior = snapshot({
    symbol: "OLD",
    model_version: "expectation_research_v0",
    implied: {
      modelVersion: "reverse_implied_shadow_v0",
      status: "unsupported",
    },
    assessment: {
      shallow: { expectationGap: "unknown" },
    },
  });
  const report = buildExpectationCalibrationReport({
    snapshots: [current, prior],
    outcomes: [],
    now,
  });
  const reverse = report.coverage.filter((row) =>
    row.model === "reverse_implied"
  );
  assertEquals(reverse.length, 2);
  assertEquals(
    reverse.find((row) => row.modelVersion === "reverse_implied_shadow_v0"),
    {
      model: "reverse_implied",
      modelVersion: "reverse_implied_shadow_v0",
      snapshotCount: 1,
      assessedCount: 0,
      coveragePct: 0,
      unassessedCount: 1,
    },
  );
  assertEquals(
    reverse.find((row) => row.modelVersion === "reverse_implied_shadow_v1")
      ?.assessedCount,
    1,
  );
  assertEquals(
    report.coverage.find((row) =>
      row.model === "deep_gap" && row.modelVersion === "missing"
    )
      ?.assessedCount,
    0,
  );
});

Deno.test("calibration report is order-independent and drops invalid deep gaps", () => {
  const invalidDeep = snapshot({
    assessment: {
      shallow: { expectationGap: "balanced" },
      deepGap: {
        modelVersion: "deep_gap_shadow_v1",
        status: "assessed",
        expectationGap: "certainty",
        confidence: "low",
      },
    },
  });
  const one = buildExpectationCalibrationReport({
    snapshots: [invalidDeep],
    outcomes: [outcome({ expectation_gap: "balanced", horizon_months: 3 })],
    now,
  });
  const two = buildExpectationCalibrationReport({
    snapshots: [invalidDeep],
    outcomes: [outcome({ expectation_gap: "balanced", horizon_months: 3 })],
    now,
  });
  assertEquals(one, two);
  assertEquals(one.buckets.length, 1);
  assertEquals(one.buckets[0].model, "shallow");
  assertEquals(one.buckets[0].expectationGap, "balanced");
  assertEquals(one.buckets[0].confidence, "unscored");
});

Deno.test("calibration report envelope is explicit and fails closed", () => {
  const report = buildExpectationCalibrationReport({
    snapshots: [snapshot()],
    outcomes: [],
    now,
  });
  assertEquals(
    expectationCalibrationReportEnvelope({
      as_of: "2026-12-16",
      report_version: EXPECTATION_CALIBRATION_REPORT_VERSION,
      generated_at: now.toISOString(),
      report,
    }),
    {
      asOf: "2026-12-16",
      reportVersion: EXPECTATION_CALIBRATION_REPORT_VERSION,
      generatedAt: now.toISOString(),
      report: report as unknown as Record<string, unknown>,
    },
  );
  assertEquals(expectationCalibrationReportEnvelope(null), null);
  assertEquals(expectationCalibrationReportEnvelope(null, true), {
    error: "read_failed",
  });
  assertEquals(
    expectationCalibrationReportEnvelope({
      as_of: "2026-12-16",
      report_version: EXPECTATION_CALIBRATION_REPORT_VERSION,
      generated_at: now.toISOString(),
      report: { activation: "active_gate" },
    }),
    { error: "invalid_report" },
  );
  const incomplete = { ...report } as Record<string, unknown>;
  delete incomplete.snapshotCount;
  assertEquals(
    expectationCalibrationReportEnvelope({
      as_of: "2026-12-16",
      report_version: EXPECTATION_CALIBRATION_REPORT_VERSION,
      generated_at: now.toISOString(),
      report: incomplete,
    }),
    { error: "invalid_report" },
  );
});
