import { describe, expect, it } from "./testExpect.ts";
import {
  assessDeepGap,
  DEEP_GAP_VERSION,
  ownerCashFlowEvidenceInputs,
} from "../../../src/data/deepGap.ts";
import type { ReverseImpliedAssessment } from "../../../src/data/expectations.ts";

function implied(
  required: number | null,
  low: number | null,
  high: number | null,
  status: ReverseImpliedAssessment["status"] = "cash_generative",
): ReverseImpliedAssessment {
  return {
    modelVersion: "reverse_implied_shadow_v1",
    status,
    confidence: "low",
    requiredOwnerCashFlowGrowthPct: required,
    requiredOwnerCashFlowGrowthLowPct: low,
    requiredOwnerCashFlowGrowthHighPct: high,
    horizonYears: 5,
    discountRatePct: 9,
    terminalGrowthPct: 2.5,
    ownerCashFlow: 100,
    marketCap: 2000,
    businessShape: "operating_company",
    quoteType: "EQUITY",
    sector: "Technology",
    industry: "Software",
    missing: [],
    warnings: [],
  };
}

const fundamentals = {
  nextYearRevenueGrowthPct: 8,
  revenueGrowthTTMPct: 10,
  annualFinancials: [
    {
      year: 2026,
      revenue: 110,
      earnings: 20,
      profitMarginPct: 18.2,
      currency: "USD",
    },
    {
      year: 2025,
      revenue: 100,
      earnings: 18,
      profitMarginPct: 18,
      currency: "USD",
    },
  ],
  operatingCashflow: 120,
  freeCashflow: 100,
  totalRevenue: 500,
  estimatesAsOf: "2026-12-15T12:00:00Z",
};

describe("assessDeepGap", () => {
  it("collects revenue, margin and cash-conversion evidence inputs", () => {
    expect(ownerCashFlowEvidenceInputs(fundamentals)).toEqual({
      nextYearConsensusRevenueGrowthPct: 8,
      trailingRevenueGrowthPct: 10,
      latestAnnualRevenueGrowthPct: 10,
      freeCashflowMarginPct: 20,
      operatingMarginPct: null,
      profitMarginPct: null,
      latestAnnualProfitMarginPct: 18.2,
      profitMarginVolatilityPct: 0.2,
      cashConversionPct: 83.33,
    });
  });

  it("compares the converted range with the requirement using combined uncertainty", () => {
    const result = assessDeepGap(fundamentals, implied(20, 18, 22));
    expect(result).toMatchObject({
      modelVersion: DEEP_GAP_VERSION,
      status: "assessed",
      confidence: "low",
      expectationGap: "fragile",
      evidenceOwnerCashFlowGrowthPct: 10,
      evidenceOwnerCashFlowGrowthLowPct: 2.2,
      evidenceOwnerCashFlowGrowthHighPct: 15,
      requiredOwnerCashFlowGrowthPct: 20,
      deltaPct: -10,
      uncertaintyMarginPct: 8.4,
      horizonYears: 5,
      evidenceInputCount: 3,
      conversionInputCount: 3,
      marginDownsideScenarioPct: 8.1,
      cashConversionDownsideScenarioPct: 5,
      evidenceInputs: {
        nextYearConsensusRevenueGrowthPct: 8,
        trailingRevenueGrowthPct: 10,
        latestAnnualRevenueGrowthPct: 10,
        freeCashflowMarginPct: 20,
        operatingMarginPct: null,
        profitMarginPct: null,
        latestAnnualProfitMarginPct: 18.2,
        profitMarginVolatilityPct: 0.2,
        cashConversionPct: 83.3,
      },
      evidenceAsOf: "2026-12-15T12:00:00Z",
    });
    expect(result.assumptions).toContain(
      "cautious_margin_and_conversion_compression_over_five_years",
    );
    expect(result.warnings).toContain(
      "scenario_range_not_direct_owner_cash_flow_evidence",
    );
  });

  it("keeps small differences balanced and large positive differences favorable", () => {
    expect(assessDeepGap(fundamentals, implied(15, 14, 16)).expectationGap)
      .toBe("balanced");
    expect(assessDeepGap(fundamentals, implied(0, -1, 1)).expectationGap).toBe(
      "favorable",
    );
  });

  it("uses the five-point revenue uncertainty floor for a single input", () => {
    const result = assessDeepGap(
      {
        nextYearRevenueGrowthPct: 12,
        profitMarginPct: 18,
        operatingCashflow: 120,
        freeCashflow: 100,
        totalRevenue: 500,
        estimatesAsOf: "2026-12-15T12:00:00Z",
      },
      implied(20, 18, 22),
    );
    expect(result).toMatchObject({
      status: "assessed",
      evidenceOwnerCashFlowGrowthPct: 12,
      evidenceOwnerCashFlowGrowthLowPct: 2.5,
      evidenceOwnerCashFlowGrowthHighPct: 17,
      evidenceInputCount: 1,
    });
    expect(result.warnings).toContain("single_revenue_growth_input");
  });

  it("widens the cautious case for volatile margins and weak cash conversion", () => {
    const volatile = {
      ...fundamentals,
      annualFinancials: [
        { year: 2026, revenue: 110, profitMarginPct: 5 },
        { year: 2025, revenue: 100, profitMarginPct: 25 },
      ],
      operatingCashflow: 200,
      freeCashflow: 60,
    };
    const result = assessDeepGap(volatile, implied(20, 18, 22));
    expect(result.marginDownsideScenarioPct).toBe(18);
    expect(result.cashConversionDownsideScenarioPct).toBe(15);
    expect(result.warnings).toContain("low_cash_conversion");
    expect(
      (result.evidenceOwnerCashFlowGrowthLowPct ?? 99) < 2.2,
    ).toBe(true);
  });

  it("fails closed when no revenue-growth evidence exists", () => {
    const result = assessDeepGap(
      { estimatesAsOf: "2026-12-15T12:00:00Z" },
      implied(20, 18, 22),
    );
    expect(result).toMatchObject({
      status: "insufficient_evidence",
      expectationGap: "unknown",
      evidenceOwnerCashFlowGrowthPct: null,
      deltaPct: null,
      missing: [
        "revenue_growth_evidence",
        "margin_evidence",
        "cash_conversion_evidence",
      ],
    });
  });

  it("fails closed when margin or cash-conversion evidence is missing", () => {
    const noMargin = assessDeepGap(
      {
        nextYearRevenueGrowthPct: 12,
        operatingCashflow: 120,
        freeCashflow: 100,
      },
      implied(20, 18, 22),
    );
    expect(noMargin.status).toBe("insufficient_evidence");
    expect(noMargin.missing).toContain("margin_evidence");

    const noConversion = assessDeepGap(
      { nextYearRevenueGrowthPct: 12, profitMarginPct: 18 },
      implied(20, 18, 22),
    );
    expect(noConversion.status).toBe("insufficient_evidence");
    expect(noConversion.missing).toContain("cash_conversion_evidence");
  });

  it("never forces unsupported or unknown reverse-implied shapes through the gap", () => {
    expect(
      assessDeepGap(fundamentals, implied(null, null, null, "unsupported"))
        .status,
    ).toBe(
      "unsupported",
    );
    expect(
      assessDeepGap(fundamentals, implied(null, null, null, "unknown")).status,
    ).toBe("unknown");
  });
});
