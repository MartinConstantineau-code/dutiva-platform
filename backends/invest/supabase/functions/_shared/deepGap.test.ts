import { describe, expect, it } from "./testExpect.ts";
import {
  assessDeepGap,
  DEEP_GAP_VERSION,
  ownerCashFlowProxyGrowthInputs,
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
  estimatesAsOf: "2026-12-15T12:00:00Z",
};

describe("assessDeepGap", () => {
  it("uses only revenue-growth inputs as explicit owner-cash-flow proxies", () => {
    expect(ownerCashFlowProxyGrowthInputs(fundamentals)).toEqual({
      nextYearConsensusRevenueGrowthPct: 8,
      trailingRevenueGrowthPct: 10,
      latestAnnualRevenueGrowthPct: 10,
    });
  });

  it("compares the derived range with the requirement using combined uncertainty", () => {
    const result = assessDeepGap(fundamentals, implied(20, 18, 22));
    expect(result).toMatchObject({
      modelVersion: DEEP_GAP_VERSION,
      status: "assessed",
      confidence: "low",
      expectationGap: "fragile",
      evidenceOwnerCashFlowGrowthPct: 10,
      evidenceOwnerCashFlowGrowthLowPct: 5,
      evidenceOwnerCashFlowGrowthHighPct: 15,
      requiredOwnerCashFlowGrowthPct: 20,
      deltaPct: -10,
      uncertaintyMarginPct: 7,
      horizonYears: 5,
      evidenceInputCount: 3,
      evidenceInputs: {
        nextYearConsensusRevenueGrowthPct: 8,
        trailingRevenueGrowthPct: 10,
        latestAnnualRevenueGrowthPct: 10,
      },
      evidenceAsOf: "2026-12-15T12:00:00Z",
    });
    expect(result.assumptions).toContain(
      "revenue_growth_proxy_for_owner_cash_flow",
    );
    expect(result.warnings).toContain(
      "derived_range_not_direct_owner_cash_flow_evidence",
    );
  });

  it("keeps small differences balanced and large positive differences favorable", () => {
    expect(assessDeepGap(fundamentals, implied(15, 14, 16)).expectationGap)
      .toBe("balanced");
    expect(assessDeepGap(fundamentals, implied(0, -1, 1)).expectationGap).toBe(
      "favorable",
    );
  });

  it("uses the five-point uncertainty floor for a single input", () => {
    const result = assessDeepGap(
      { nextYearRevenueGrowthPct: 12, estimatesAsOf: "2026-12-15T12:00:00Z" },
      implied(20, 18, 22),
    );
    expect(result).toMatchObject({
      status: "assessed",
      evidenceOwnerCashFlowGrowthPct: 12,
      evidenceOwnerCashFlowGrowthLowPct: 7,
      evidenceOwnerCashFlowGrowthHighPct: 17,
      evidenceInputCount: 1,
    });
    expect(result.warnings).toContain("single_revenue_growth_input");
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
      missing: ["revenue_growth_evidence"],
    });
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
