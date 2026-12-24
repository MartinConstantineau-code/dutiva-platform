import { describe, expect, it } from "./testExpect.ts";
import {
  assessBankImplied,
  assessCyclicalImplied,
  assessExpectations,
  assessInsurerImplied,
  assessReitImplied,
  assessReverseImplied,
  classifyBusinessShape,
  expectationLevel,
  expectationPayload,
  mergeEquityExpectations,
  mergeExpectationInputs,
  parseYahooAnalysisHtml,
  parseYahooBusinessProfileJson,
  parseYahooKeyStatisticsHtml,
  parseYahooQuoteSummaryJson,
} from "../../../src/data/expectations.ts";

const NOW = new Date("2026-12-15T12:00:00Z");

function embeddedAnalysis(quoteSummary: Record<string, unknown>): string {
  const body = JSON.stringify({
    quoteSummary: { result: [quoteSummary], error: null },
  });
  const outer = JSON.stringify({ status: 200, body }).replaceAll('"', "&quot;");
  return `<html><script type="application/json" data-sveltekit-fetched data-url="x">${outer}</script></html>`;
}

const quoteSummary = {
  summaryDetail: {
    forwardPE: { raw: 31.5 },
    trailingPE: { raw: 36.2 },
    dividendYield: { raw: 0.0032 },
    marketCap: { raw: 4_000_000_000_000 },
  },
  price: {
    currency: "usd",
    quoteType: "EQUITY",
  },
  financialData: {
    targetMeanPrice: { raw: 350.5 },
    numberOfAnalystOpinions: { raw: 38 },
    freeCashflow: { raw: 105_658_376_192 },
    operatingCashflow: { raw: 145_096_998_912 },
    totalCash: { raw: 56_722_001_920 },
    totalDebt: { raw: 94_478_999_552 },
    totalRevenue: { raw: 478_833_999_872 },
    ebitda: { raw: 171_486_003_200 },
    grossMargins: { raw: 0.451 },
    operatingMargins: { raw: 0.3301 },
    profitMargins: { raw: 0.276 },
    returnOnAssets: { raw: 0.214 },
    returnOnEquity: { raw: 1.4226 },
    revenueGrowth: { raw: 0.117 },
    earningsGrowth: { raw: 0.141 },
    financialCurrency: "USD",
  },
  earningsTrend: {
    trend: [
      {
        period: "+1y",
        earningsEstimate: {
          avg: { raw: 10.6 },
          low: { raw: 9.8 },
          high: { raw: 11.4 },
          growth: { raw: 0.1235 },
          numberOfAnalysts: { raw: 31 },
          earningsCurrency: "USD",
        },
        revenueEstimate: {
          avg: { raw: 571_336_260_870 },
          low: { raw: 550_000_000_000 },
          high: { raw: 590_000_000_000 },
          growth: { raw: 0.0807 },
          numberOfAnalysts: { raw: 28 },
          revenueCurrency: "USD",
        },
        epsTrend: {
          current: { raw: 10.6 },
          "30daysAgo": { raw: 10.0 },
          "60daysAgo": { raw: 10.4 },
          "90daysAgo": { raw: 10.2 },
          epsTrendCurrency: "USD",
        },
        epsRevisions: {
          upLast7days: { raw: 1 },
          downLast7Days: { raw: 2 },
          upLast30days: { raw: 14 },
          downLast30days: { raw: 6 },
          downLast90days: { raw: 9 },
        },
      },
    ],
  },
  earnings: {
    financialsChart: {
      yearly: [
        {
          date: 2025,
          revenue: { raw: 416_161_000_000 },
          earnings: { raw: 112_010_000_000 },
          profitMargin: { raw: 0.2692 },
        },
        {
          date: 2026,
          revenue: { raw: 478_834_000_000 },
          earnings: { raw: 132_175_000_000 },
          profitMargin: { raw: 0.276 },
        },
      ],
    },
  },
  earningsHistory: {
    history: [
      {
        quarter: { raw: 1_767_139_200 },
        epsEstimate: { raw: 2.67 },
        epsActual: { raw: 2.84 },
        surprisePercent: { raw: 0.0634 },
        currency: "USD",
      },
    ],
  },
};

describe("parseYahooAnalysisHtml", () => {
  it("extracts forward estimates and valuation inputs from the embedded quote summary", () => {
    const parsed = parseYahooAnalysisHtml(embeddedAnalysis(quoteSummary), NOW);
    expect(parsed).toMatchObject({
      forwardPE: 31.5,
      trailingPE: 36.2,
      dividendYield: 0.32,
      marketCap: 4_000_000_000_000,
      quoteCurrency: "USD",
      quoteType: "EQUITY",
      sector: null,
      industry: null,
      targetMeanPrice: 350.5,
      numberOfAnalystOpinions: 38,
      nextYearEpsGrowthPct: 12.35,
      nextYearRevenueGrowthPct: 8.07,
      epsRevision30dPct: 6,
      estimatesAsOf: NOW.toISOString(),
      estimatesSource: "yahoo_analysis",
    });
  });

  it("extracts the same quote-summary payload from the endpoint fallback", () => {
    const parsed = parseYahooQuoteSummaryJson(
      { quoteSummary: { result: [quoteSummary], error: null } },
      NOW,
    );
    expect(parsed).toMatchObject({
      marketCap: 4_000_000_000_000,
      quoteCurrency: "USD",
      quoteType: "EQUITY",
      dividendYield: 0.32,
      freeCashflow: 105_658_376_192,
      financialCurrency: "USD",
      estimatesSource: "yahoo_quote_summary",
    });
    expect(parsed?.annualFinancials?.length).toBe(2);
    expect(parseYahooQuoteSummaryJson({ quoteSummary: { result: [] } }, NOW))
      .toBeNull();
  });

  it("extracts the deep input set with units, ranges, revisions, cash economics and history", () => {
    const parsed = parseYahooAnalysisHtml(embeddedAnalysis(quoteSummary), NOW);
    expect(parsed).toMatchObject({
      nextYearEpsAvg: 10.6,
      nextYearEpsLow: 9.8,
      nextYearEpsHigh: 11.4,
      nextYearEpsAnalystCount: 31,
      nextYearRevenueAvg: 571_336_260_870,
      nextYearRevenueLow: 550_000_000_000,
      nextYearRevenueHigh: 590_000_000_000,
      nextYearRevenueAnalystCount: 28,
      epsRevision60dPct: 1.92,
      epsRevision90dPct: 3.92,
      epsRevisionUp7dCount: 1,
      epsRevisionDown7dCount: 2,
      epsRevisionUp30dCount: 14,
      epsRevisionDown30dCount: 6,
      epsRevisionDown90dCount: 9,
      earningsCurrency: "USD",
      revenueCurrency: "USD",
      freeCashflow: 105_658_376_192,
      operatingCashflow: 145_096_998_912,
      totalCash: 56_722_001_920,
      totalDebt: 94_478_999_552,
      totalRevenue: 478_833_999_872,
      ebitda: 171_486_003_200,
      grossMarginPct: 45.1,
      operatingMarginPct: 33.01,
      profitMarginPct: 27.6,
      returnOnAssetsPct: 21.4,
      returnOnEquityPct: 142.26,
      revenueGrowthTTMPct: 11.7,
      earningsGrowthTTMPct: 14.1,
      freeCashflowMarginPct: 22.07,
      financialCurrency: "USD",
      expectationsInputVersion: "deep_inputs_v2",
    });
    expect(parsed?.annualFinancials).toEqual([
      {
        year: 2025,
        revenue: 416_161_000_000,
        earnings: 112_010_000_000,
        profitMarginPct: 26.92,
        currency: "USD",
      },
      {
        year: 2026,
        revenue: 478_834_000_000,
        earnings: 132_175_000_000,
        profitMarginPct: 27.6,
        currency: "USD",
      },
    ]);
    expect(parsed?.quarterlyEarningsSurprises).toEqual([
      {
        periodEndDate: "2025-12-31",
        epsEstimate: 2.67,
        epsActual: 2.84,
        surprisePct: 6.34,
        currency: "USD",
      },
    ]);
  });

  it("extracts bank book-value inputs from the key-statistics page", () => {
    const bankSummary = {
      summaryDetail: {
        forwardPE: { raw: 12.2 },
        marketCap: { raw: 245_000_000_000 },
      },
      price: {
        currency: "CAD",
        quoteType: "EQUITY",
      },
      financialData: {
        returnOnEquity: { raw: 0.1353 },
        financialCurrency: "CAD",
      },
      defaultKeyStatistics: {
        bookValue: { raw: 75.197 },
        priceToBook: { raw: 2.0115 },
        mostRecentQuarter: { raw: 1_793_404_800 },
      },
    };
    const parsed = parseYahooKeyStatisticsHtml(
      embeddedAnalysis(bankSummary),
      NOW,
    );
    expect(parsed).toMatchObject({
      forwardPE: 12.2,
      marketCap: 245_000_000_000,
      quoteCurrency: "CAD",
      returnOnEquityPct: 13.53,
      bookValuePerShare: 75.197,
      priceToBook: 2.0115,
      bookValueAsOf: "2026-10-31",
      financialCurrency: "CAD",
      estimatesSource: "yahoo_key_statistics",
    });
  });

  it("extracts labelled key-statistics rows when the embedded quote summary is absent", () => {
    const html =
      `<table><tr><td class="yf-lx8xrs">Price/Book</td> <td class="yf-lx8xrs">2.17 </td><td>2.53</td></tr></table>
      <table><tr><td class="label">Book Value Per Share  (mrq)</td> <td class="value">31.25</td></tr></table>`;
    expect(parseYahooKeyStatisticsHtml(html, NOW)).toMatchObject({
      priceToBook: 2.17,
      bookValuePerShare: 31.25,
      expectationsInputVersion: "deep_inputs_v2",
      estimatesAsOf: NOW.toISOString(),
      estimatesSource: "yahoo_key_statistics",
    });
    expect(
      parseYahooKeyStatisticsHtml(
        "<table><tr><td>Price/Book</td><td>--</td></tr></table>",
        NOW,
      ),
    )
      .toBeNull();
  });

  it("merges key statistics underneath non-null analysis inputs with explicit provenance", () => {
    const stats = parseYahooKeyStatisticsHtml(
      embeddedAnalysis(quoteSummary),
      NOW,
    );
    const analysis = parseYahooAnalysisHtml(
      embeddedAnalysis(quoteSummary),
      NOW,
    );
    const merged = mergeEquityExpectations(analysis, stats);
    expect(merged?.estimatesSource).toBe("yahoo_analysis_key_statistics");
    expect(merged?.forwardPE).toBe(31.5);
    expect(mergeEquityExpectations(null, stats)?.forwardPE).toBe(31.5);
    const endpoint = parseYahooQuoteSummaryJson(
      { quoteSummary: { result: [quoteSummary], error: null } },
      NOW,
    );
    expect(
      mergeEquityExpectations(
        mergeEquityExpectations(analysis, stats),
        endpoint,
      )
        ?.estimatesSource,
    ).toBe("yahoo_analysis_key_statistics_quote_summary");
  });

  it("keeps negative cash flow negative and never invents a margin from zero revenue", () => {
    const negative = structuredClone(quoteSummary);
    negative.financialData.freeCashflow.raw = -2_000_000_000;
    negative.financialData.totalRevenue.raw = 0;
    const parsed = parseYahooAnalysisHtml(embeddedAnalysis(negative), NOW);
    expect(parsed?.freeCashflow).toBe(-2_000_000_000);
    expect(parsed?.freeCashflowMarginPct).toBeNull();
  });

  it("replaces scrape-owned fields atomically so stale inputs cannot keep a fresh date", () => {
    const thinner = structuredClone(quoteSummary);
    (thinner.earningsTrend.trend[0].earningsEstimate as Record<string, unknown>)
      .avg = {};
    thinner.earnings.financialsChart.yearly = [];
    const parsed = parseYahooAnalysisHtml(embeddedAnalysis(thinner), NOW);
    expect(parsed).not.toBeNull();
    const merged = mergeExpectationInputs(
      {
        currency: "USD",
        customInput: "kept",
        nextYearEpsAvg: 99,
        annualFinancials: [{ year: 2020 }],
      },
      parsed!,
    );
    expect(merged).toMatchObject({
      currency: "USD",
      customInput: "kept",
      forwardPE: 31.5,
      estimatesAsOf: NOW.toISOString(),
    });
    expect("nextYearEpsAvg" in merged).toBe(false);
    expect("annualFinancials" in merged).toBe(false);
  });

  it("returns null when the embedded response is absent or malformed", () => {
    expect(parseYahooAnalysisHtml("<html></html>", NOW)).toBeNull();
    expect(
      parseYahooAnalysisHtml(
        '<script type="application/json" data-sveltekit-fetched>{"body":"not json"</script>',
        NOW,
      ),
    ).toBeNull();
  });

  it("does not turn a loss-to-profit estimate crossover into a meaningless percentage", () => {
    const crossing = structuredClone(quoteSummary);
    const row = crossing.earningsTrend.trend[0];
    row.epsTrend.current.raw = 0.1;
    row.epsTrend["30daysAgo"].raw = -0.1;
    expect(
      parseYahooAnalysisHtml(embeddedAnalysis(crossing), NOW)
        ?.epsRevision30dPct,
    ).toBeNull();
  });
});

describe("business shape inputs", () => {
  it("parses Yahoo asset-profile identity without inventing missing fields", () => {
    expect(
      parseYahooBusinessProfileJson({
        quoteSummary: {
          result: [
            {
              assetProfile: {
                sectorDisp: "Technology",
                industry: "Consumer Electronics",
              },
              price: { quoteType: "EQUITY" },
            },
          ],
        },
      }),
    ).toEqual({
      quoteType: "EQUITY",
      sector: "Technology",
      industry: "Consumer Electronics",
    });
    expect(
      parseYahooBusinessProfileJson({
        quoteSummary: { result: [{ price: { quoteType: "ETF" } }] },
      }),
    ).toEqual({ quoteType: "ETF", sector: null, industry: null });
  });

  it("classifies only supported operating companies as owner-cash-flow candidates", () => {
    expect(
      classifyBusinessShape({
        quoteType: "EQUITY",
        sector: "Technology",
        industry: "Consumer Electronics",
      }),
    ).toBe("operating_company");
    expect(
      classifyBusinessShape({
        quoteType: "EQUITY",
        sector: "Financial Services",
        industry: "Banks - Diversified",
      }),
    ).toBe("bank");
    expect(
      classifyBusinessShape({
        quoteType: "EQUITY",
        sector: "Financial Services",
        industry: "Insurance - Life",
      }),
    ).toBe("insurer");
    expect(
      classifyBusinessShape({
        quoteType: "EQUITY",
        sector: "Financial Services",
        industry: "Capital Markets",
      }),
    ).toBe("financial_services");
    expect(
      classifyBusinessShape({
        quoteType: "EQUITY",
        sector: "Real Estate",
        industry: "REIT - Retail",
      }),
    ).toBe("reit");
    expect(
      classifyBusinessShape({
        quoteType: "EQUITY",
        sector: "Real Estate",
        industry: "Real Estate Services",
      }),
    ).toBe("asset_owner");
    expect(
      classifyBusinessShape({
        quoteType: "EQUITY",
        sector: "Energy",
        industry: "Oil & Gas Integrated",
      }),
    ).toBe("deep_cyclical");
    expect(
      classifyBusinessShape({
        quoteType: "EQUITY",
        sector: "Healthcare",
        industry: "Biotechnology",
      }),
    ).toBe("milestone_biotech");
    expect(
      classifyBusinessShape({ quoteType: "ETF", sector: null, industry: null }),
    ).toBe(
      "etf_index",
    );
    expect(
      classifyBusinessShape({ quoteType: null, sector: null, industry: null }),
    ).toBe(
      "unknown",
    );
  });
});

describe("assessReverseImplied", () => {
  const inputs = {
    marketCap: 2_000_000_000,
    freeCashflow: 100_000_000,
    totalRevenue: 500_000_000,
    totalCash: 200_000_000,
    totalDebt: 100_000_000,
    currency: "USD",
    financialCurrency: "usd",
    quoteType: "EQUITY",
    sector: "Technology",
    industry: "Consumer Electronics",
  };

  it("solves required owner-cash-flow growth with a sensitivity range", () => {
    const a = assessReverseImplied(inputs);
    expect(a).toMatchObject({
      status: "cash_generative",
      confidence: "low",
      requiredOwnerCashFlowGrowthPct: 8.1,
      requiredOwnerCashFlowGrowthLowPct: 2.3,
      requiredOwnerCashFlowGrowthHighPct: 16.2,
      horizonYears: 5,
      discountRatePct: 9,
      terminalGrowthPct: 2.5,
    });
    expect(a.businessShape).toBe("operating_company");
    expect(a.warnings).not.toContain("business_shape_unclassified");
  });

  it("does not force unsupported business shapes through owner-cash-flow valuation", () => {
    for (
      const [sector, industry, businessShape] of [
      ["Financial Services", "Banks - Diversified", "bank"],
      ["Real Estate", "REIT - Retail", "reit"],
      ["Energy", "Oil & Gas Integrated", "deep_cyclical"],
      ["Healthcare", "Biotechnology", "milestone_biotech"],
      ] as const
    ) {
      const a = assessReverseImplied({ ...inputs, sector, industry });
      expect(a).toMatchObject({
        status: "unsupported",
        businessShape,
        requiredOwnerCashFlowGrowthPct: null,
      });
      expect(a.warnings).toContain("business_shape_unsupported");
    }
  });

  it("fails closed when business shape is missing", () => {
    const a = assessReverseImplied({ ...inputs, sector: null, industry: null });
    expect(a).toMatchObject({
      status: "unknown",
      businessShape: "unknown",
      requiredOwnerCashFlowGrowthPct: null,
    });
    expect(a.missing).toContain("business_shape");
    expect(a.warnings).toContain("business_shape_unclassified");
  });

  it("fails closed when listing and financial currencies differ", () => {
    const a = assessReverseImplied({ ...inputs, financialCurrency: "CAD" });
    expect(a).toMatchObject({
      status: "unknown",
      confidence: "low",
      requiredOwnerCashFlowGrowthPct: null,
    });
    expect(a.warnings).toContain("currency_mismatch");
  });

  it("does not force negative or absent cash flow through the model", () => {
    const negative = assessReverseImplied({ ...inputs, freeCashflow: -1 });
    expect(negative.status).toBe("unsupported");
    expect(negative.requiredOwnerCashFlowGrowthPct).toBeNull();
    expect(negative.warnings).toContain("nonpositive_owner_cash_flow");

    const missing = assessReverseImplied({ ...inputs, freeCashflow: null });
    expect(missing.status).toBe("unknown");
    expect(missing.missing).toContain("free_cash_flow");
  });

  it("keeps confidence low when capitalization inputs are absent", () => {
    const a = assessReverseImplied({
      marketCap: inputs.marketCap,
      freeCashflow: inputs.freeCashflow,
      totalRevenue: inputs.totalRevenue,
      currency: inputs.currency,
      financialCurrency: inputs.financialCurrency,
      quoteType: inputs.quoteType,
      sector: inputs.sector,
      industry: inputs.industry,
    });
    expect(a).toMatchObject({ status: "cash_generative", confidence: "low" });
    expect(a.warnings).toContain("capitalization_inputs_missing");
  });

  it("records material capitalization effects without blocking the shadow output", () => {
    const a = assessReverseImplied({
      ...inputs,
      totalCash: 0,
      totalDebt: 700_000_000,
    });
    expect(a).toMatchObject({ status: "cash_generative", confidence: "low" });
    expect(a.warnings).toContain("material_capitalization_effect");
  });

  it("returns no false precision outside the bounded growth envelope", () => {
    const a = assessReverseImplied({
      ...inputs,
      marketCap: 200_000_000_000,
    });
    expect(a.status).toBe("unknown");
    expect(a.requiredOwnerCashFlowGrowthPct).toBeNull();
    expect(a.warnings).toContain("required_growth_out_of_range");
    expect(Number.isNaN(a.requiredOwnerCashFlowGrowthPct)).toBe(false);
  });
});

describe("assessBankImplied", () => {
  const bankInputs = {
    quoteType: "EQUITY",
    sector: "Financial Services",
    industry: "Banks - Diversified",
    priceToBook: 2,
    quoteCurrency: "CAD",
    returnOnEquityPct: 13.5,
    bookValuePerShare: 75,
    bookValueAsOf: "2026-10-31",
  };

  it("translates price/book into required return on equity with sensitivity", () => {
    const a = assessBankImplied(bankInputs);
    expect(a).toMatchObject({
      modelVersion: "bank_residual_income_shadow_v1",
      status: "supported",
      confidence: "low",
      requiredReturnOnEquityPct: 15.5,
      requiredReturnOnEquityLowPct: 13,
      requiredReturnOnEquityHighPct: 20,
      costOfEquityPct: 9,
      bookCompoundingGrowthPct: 2.5,
      priceToBook: 2,
      currentReturnOnEquityPct: 13.5,
      bookValueCurrency: "CAD",
    });
    expect(a.warnings).toContain("tangible_book_unverified");
  });

  it("does not force non-bank shapes, missing price/book or negative book through the model", () => {
    expect(assessBankImplied({
      ...bankInputs,
      sector: "Technology",
      industry: "Consumer Electronics",
    })).toMatchObject({
      status: "unsupported",
      requiredReturnOnEquityPct: null,
    });
    const missing = assessBankImplied({ ...bankInputs, priceToBook: null });
    expect(missing.status).toBe("unknown");
    expect(missing.missing).toContain("price_to_book");
    const negative = assessBankImplied({
      ...bankInputs,
      bookValuePerShare: -1,
    });
    expect(negative.status).toBe("unsupported");
    expect(negative.warnings).toContain("nonpositive_book_value");
    const implausible = assessBankImplied({ ...bankInputs, priceToBook: -0.5 });
    expect(implausible.status).toBe("unsupported");
    expect(implausible.warnings).toContain("price_to_book_out_of_range");
  });

  it("flattens bank shadow fields for internal review without changing owner-cash-flow status", () => {
    const payload = expectationPayload({
      ...bankInputs,
      estimatesAsOf: NOW.toISOString(),
      expectationsInputVersion: "deep_inputs_v2",
    });
    expect(payload).toMatchObject({
      impliedStatus: "unsupported",
      bankImpliedStatus: "supported",
      bankRequiredReturnOnEquityPct: 15.5,
      bankRequiredReturnOnEquityRange: "13%–20%",
      bankPriceToBook: 2,
      bankCurrentReturnOnEquityPct: 13.5,
      bankBookValuePerShare: 75,
      bankBookValueCurrency: "CAD",
      bankBookValueAsOf: "2026-10-31",
    });
    expect(payload.deepGapStatus).toBeNull();
  });
});

describe("assessInsurerImplied", () => {
  const insurerInputs = {
    quoteType: "EQUITY",
    sector: "Financial Services",
    industry: "Insurance - Diversified",
    priceToBook: 1.5,
    quoteCurrency: "CAD",
    returnOnEquityPct: 13,
    bookValuePerShare: 50,
    bookValueAsOf: "2026-09-30",
  };

  it("translates insurer price/book into required return on equity with sensitivity", () => {
    const a = assessInsurerImplied(insurerInputs);
    expect(a).toMatchObject({
      modelVersion: "insurer_residual_income_shadow_v1",
      status: "supported",
      confidence: "low",
      requiredReturnOnEquityPct: 14,
      requiredReturnOnEquityLowPct: 12,
      requiredReturnOnEquityHighPct: 17.5,
      costOfEquityPct: 10,
      bookCompoundingGrowthPct: 2,
      priceToBook: 1.5,
      currentReturnOnEquityPct: 13,
      bookValueCurrency: "CAD",
    });
    expect(a.warnings).toContain("reserve_quality_unverified");
    expect(a.warnings).toContain("underwriting_profitability_unmodeled");
  });

  it("does not force non-insurer shapes, missing price/book or bad book inputs through the model", () => {
    expect(assessInsurerImplied({
      ...insurerInputs,
      sector: "Technology",
      industry: "Consumer Electronics",
    })).toMatchObject({
      status: "unsupported",
      requiredReturnOnEquityPct: null,
    });
    const missing = assessInsurerImplied({
      ...insurerInputs,
      priceToBook: null,
    });
    expect(missing.status).toBe("unknown");
    expect(missing.missing).toContain("price_to_book");
    const negative = assessInsurerImplied({
      ...insurerInputs,
      bookValuePerShare: -1,
    });
    expect(negative.status).toBe("unsupported");
    expect(negative.warnings).toContain("nonpositive_book_value");
    const implausible = assessInsurerImplied({
      ...insurerInputs,
      priceToBook: 7,
    });
    expect(implausible.status).toBe("unsupported");
    expect(implausible.warnings).toContain("price_to_book_out_of_range");
  });

  it("flattens insurer shadow fields for internal review without changing owner-cash-flow status", () => {
    const payload = expectationPayload({
      ...insurerInputs,
      estimatesAsOf: NOW.toISOString(),
      expectationsInputVersion: "deep_inputs_v2",
    });
    expect(payload).toMatchObject({
      impliedStatus: "unsupported",
      insurerImpliedStatus: "supported",
      insurerRequiredReturnOnEquityPct: 14,
      insurerRequiredReturnOnEquityRange: "12%–17.5%",
      insurerCostOfEquityPct: 10,
      insurerBookCompoundingGrowthPct: 2,
      insurerPriceToBook: 1.5,
      insurerCurrentReturnOnEquityPct: 13,
      insurerBookValuePerShare: 50,
      insurerBookValueCurrency: "CAD",
      insurerBookValueAsOf: "2026-09-30",
    });
    expect(payload.bankImpliedStatus).toBeNull();
    expect(payload.deepGapStatus).toBeNull();
  });
});

describe("assessReitImplied", () => {
  const reitInputs = {
    quoteType: "EQUITY",
    sector: "Real Estate",
    industry: "REIT - Retail",
    dividendYield: 5,
  };

  it("translates distribution yield into required perpetual distribution growth", () => {
    const a = assessReitImplied(reitInputs);
    expect(a).toMatchObject({
      modelVersion: "reit_distribution_shadow_v1",
      status: "supported",
      confidence: "low",
      requiredDistributionGrowthPct: 3,
      requiredDistributionGrowthLowPct: 2,
      requiredDistributionGrowthHighPct: 5,
      costOfEquityPct: 8,
      dividendYieldPct: 5,
    });
    expect(a.warnings).toContain("distribution_is_not_ffo_or_affo");
    expect(a.warnings).toContain("payout_ratio_unverified");
  });

  it("fails closed for non-REITs, missing yield and implausible yield", () => {
    expect(assessReitImplied({
      ...reitInputs,
      sector: "Technology",
      industry: "Consumer Electronics",
    })).toMatchObject({
      status: "unsupported",
      requiredDistributionGrowthPct: null,
    });
    const missing = assessReitImplied({ ...reitInputs, dividendYield: null });
    expect(missing.status).toBe("unknown");
    expect(missing.missing).toContain("dividend_yield");
    const implausible = assessReitImplied({ ...reitInputs, dividendYield: 18 });
    expect(implausible.status).toBe("unsupported");
    expect(implausible.warnings).toContain("distribution_yield_out_of_range");
  });

  it("flattens REIT shadow fields for internal review without forcing owner cash flow", () => {
    const payload = expectationPayload({
      ...reitInputs,
      estimatesAsOf: NOW.toISOString(),
      expectationsInputVersion: "deep_inputs_v2",
    });
    expect(payload).toMatchObject({
      impliedStatus: "unsupported",
      reitImpliedStatus: "supported",
      reitRequiredDistributionGrowthPct: 3,
      reitRequiredDistributionGrowthRange: "2%–5%",
      reitCostOfEquityPct: 8,
      reitDividendYieldPct: 5,
    });
    expect(payload.deepGapStatus).toBeNull();
    expect(payload.cyclicalImpliedStatus).toBeNull();
  });
});

describe("assessCyclicalImplied", () => {
  const cyclicalInputs = {
    quoteType: "EQUITY",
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
  };

  it("translates market cap over normalized earnings into required perpetual growth", () => {
    const a = assessCyclicalImplied(cyclicalInputs);
    expect(a).toMatchObject({
      modelVersion: "cyclical_normalized_earnings_shadow_v1",
      status: "supported",
      confidence: "low",
      requiredNormalizedEarningsGrowthPct: 3.3,
      requiredNormalizedEarningsGrowthLowPct: 2.4,
      requiredNormalizedEarningsGrowthHighPct: 5.2,
      costOfEquityPct: 9,
      normalizedEarnings: 1_100_000_000,
      normalizedEarningsCurrency: "CAD",
      normalizedEarningsYearCount: 4,
      normalizedPriceToEarnings: 18.18,
    });
    expect(a.warnings).toContain(
      "normalization_window_not_verified_full_cycle",
    );
    expect(a.warnings).toContain(
      "normalized_accounting_earnings_not_cash_flow",
    );
  });

  it("fails closed for wrong shapes, short history, negative normalized earnings and currency mismatch", () => {
    expect(assessCyclicalImplied({
      ...cyclicalInputs,
      sector: "Technology",
      industry: "Consumer Electronics",
    })).toMatchObject({
      status: "unsupported",
      requiredNormalizedEarningsGrowthPct: null,
    });
    const short = assessCyclicalImplied({
      ...cyclicalInputs,
      annualFinancials: cyclicalInputs.annualFinancials.slice(0, 3),
    });
    expect(short.status).toBe("unknown");
    expect(short.missing).toContain("normalized_earnings_history");
    const negative = assessCyclicalImplied({
      ...cyclicalInputs,
      annualFinancials: cyclicalInputs.annualFinancials.map((row) => ({
        ...row,
        earnings: -row.earnings,
      })),
    });
    expect(negative.status).toBe("unsupported");
    expect(negative.warnings).toContain("nonpositive_normalized_earnings");
    const mismatched = assessCyclicalImplied({
      ...cyclicalInputs,
      quoteCurrency: "USD",
    });
    expect(mismatched.status).toBe("unknown");
    expect(mismatched.requiredNormalizedEarningsGrowthPct).toBeNull();
    expect(mismatched.warnings).toContain("currency_mismatch");
  });

  it("flattens cyclical shadow fields for internal review without forcing owner cash flow", () => {
    const payload = expectationPayload({
      ...cyclicalInputs,
      estimatesAsOf: NOW.toISOString(),
      expectationsInputVersion: "deep_inputs_v2",
    });
    expect(payload).toMatchObject({
      impliedStatus: "unsupported",
      cyclicalImpliedStatus: "supported",
      cyclicalRequiredNormalizedEarningsGrowthPct: 3.3,
      cyclicalRequiredNormalizedEarningsGrowthRange: "2.4%–5.2%",
      cyclicalCostOfEquityPct: 9,
      cyclicalNormalizedEarnings: 1_100_000_000,
      cyclicalNormalizedEarningsCurrency: "CAD",
      cyclicalNormalizedEarningsYearCount: 4,
      cyclicalNormalizedPriceToEarnings: 18.18,
    });
    expect(payload.deepGapStatus).toBeNull();
    expect(payload.reitImpliedStatus).toBeNull();
  });
});

describe("assessExpectations", () => {
  it("separates valuation pressure from growth evidence", () => {
    expect(expectationLevel(12)).toBe("low");
    expect(expectationLevel(20)).toBe("moderate");
    expect(expectationLevel(30)).toBe("high");
    expect(expectationLevel(55)).toBe("very_high");
  });

  it("marks low-pressure strong-evidence inputs favorable", () => {
    const a = assessExpectations({
      forwardPE: 18,
      nextYearEpsGrowthPct: 18,
      numberOfAnalystOpinions: 8,
    });
    expect(a).toMatchObject({
      expectationLevel: "moderate",
      evidenceSupport: "strong",
      expectationGap: "favorable",
      expectationScore: 65,
    });
  });

  it("marks high-pressure weak-evidence inputs fragile", () => {
    const a = assessExpectations({
      forwardPE: 45,
      nextYearEpsGrowthPct: 4,
      numberOfAnalystOpinions: 8,
    });
    expect(a).toMatchObject({
      expectationLevel: "very_high",
      evidenceSupport: "weak",
      expectationGap: "fragile",
      expectationScore: -100,
    });
  });

  it("revisions move support one band and fewer than three analysts are unknown", () => {
    expect(
      assessExpectations({
        forwardPE: 20,
        nextYearEpsGrowthPct: 13,
        epsRevision30dPct: 2.4,
        numberOfAnalystOpinions: 5,
      }).evidenceSupport,
    ).toBe("strong");
    expect(
      assessExpectations({
        forwardPE: 20,
        nextYearEpsGrowthPct: 18,
        epsRevision30dPct: -2.4,
        numberOfAnalystOpinions: 5,
      }).evidenceSupport,
    ).toBe("mixed");
    expect(
      assessExpectations({
        forwardPE: 20,
        nextYearEpsGrowthPct: 18,
        numberOfAnalystOpinions: 2,
      }).expectationGap,
    ).toBe("unknown");
  });

  it("flattens assessment fields for a review payload", () => {
    const p = expectationPayload({
      forwardPE: 18,
      nextYearEpsGrowthPct: 18,
      numberOfAnalystOpinions: 8,
      estimatesAsOf: NOW.toISOString(),
    });
    expect(p).toMatchObject({
      expectationGap: "favorable",
      forwardPE: 18,
      estimatesAsOf: NOW.toISOString(),
      expectationsMissing: false,
      impliedStatus: "unknown",
    });
    expect(p.impliedRequiredCashFlowGrowthPct).toBeNull();
    expect(p.evidenceAtomCount).toBe(0);
    expect(p.evidenceAtoms).toEqual([]);
  });

  it("flattens reverse-implied shadow fields without changing the shallow assessment", () => {
    const p = expectationPayload(
      {
        forwardPE: 18,
        nextYearEpsGrowthPct: 18,
        nextYearRevenueGrowthPct: 14,
        epsRevision30dPct: 1.5,
        numberOfAnalystOpinions: 8,
        marketCap: 2_000_000_000,
        freeCashflow: 100_000_000,
        operatingCashflow: 125_000_000,
        totalRevenue: 500_000_000,
        totalCash: 200_000_000,
        totalDebt: 100_000_000,
        operatingMarginPct: 24,
        quoteCurrency: "USD",
        financialCurrency: "USD",
        quoteType: "EQUITY",
        sector: "Technology",
        industry: "Consumer Electronics",
        nextYearRevenueAnalystCount: 8,
        nextYearEpsAnalystCount: 8,
        estimatesAsOf: NOW.toISOString(),
      },
      "expectations:AAPL",
    );
    expect(p).toMatchObject({
      expectationGap: "favorable",
      impliedModelVersion: "reverse_implied_shadow_v1",
      impliedBusinessShape: "operating_company",
      impliedStatus: "cash_generative",
      impliedConfidence: "low",
      impliedRequiredCashFlowGrowthPct: 8.1,
      impliedRequiredCashFlowGrowthRange: "2.3%–16.2%",
      impliedRequiredCashFlowGrowthLowPct: 2.3,
      impliedRequiredCashFlowGrowthHighPct: 16.2,
      impliedHorizonYears: 5,
      impliedDiscountRatePct: 9,
      impliedTerminalGrowthPct: 2.5,
      deepGapModelVersion: "deep_gap_shadow_v2",
      deepGapStatus: "assessed",
      deepGapConfidence: "low",
      deepExpectationGap: "balanced",
      deepEvidenceOwnerCashFlowGrowthPct: 14,
      deepEvidenceOwnerCashFlowGrowthRange: "4.4%–19%",
      deepRequiredOwnerCashFlowGrowthPct: 8.1,
      deepDeltaPct: 5.9,
      deepUncertaintyMarginPct: 14.3,
      deepEvidenceInputCount: 1,
      deepConversionInputCount: 3,
      deepFreeCashflowMarginPct: 20,
      deepOperatingMarginPct: 24,
      deepCashConversionPct: 80,
      deepMarginDownsideScenarioPct: 15,
      deepCashConversionDownsideScenarioPct: 5,
      deepConsensusRevenueGrowthPct: 14,
      deepTrailingRevenueGrowthPct: null,
      deepAnnualRevenueGrowthPct: null,
      evidenceAtomsVersion: "evidence_atoms_v1",
      evidenceAtomCount: 5,
      commensurateEvidenceAtomCount: 0,
    });
    expect(
      Array.isArray(p.evidenceAtoms) &&
        p.evidenceAtoms.every(
          (atom) =>
            typeof atom === "object" &&
            atom !== null &&
            (atom as { sourceIds?: string[] }).sourceIds?.includes(
              "expectations:AAPL",
            ),
        ),
    ).toBe(true);
  });
});
