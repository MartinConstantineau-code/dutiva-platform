/**
 * Expectation-gap assessment (docs/plans/invest-expectations.md): deterministic inputs,
 * deterministic classification. The score is a transparent heuristic for
 * ordering research, never a target price, probability or verdict.
 */

import {
  buildExpectationEvidenceAtoms,
  EVIDENCE_ATOMS_VERSION,
  isEvidenceAtomCommensurable,
} from "./evidenceAtoms.ts";
import { assessDeepGap } from "./deepGap.ts";

export type ExpectationLevel = "low" | "moderate" | "high" | "very_high" | "unknown";
export type EvidenceSupport = "weak" | "mixed" | "strong" | "unknown";
export type ExpectationGap = "favorable" | "balanced" | "fragile" | "unknown";

export interface AnnualFinancialInput {
  year: number | null;
  revenue: number | null;
  earnings: number | null;
  profitMarginPct: number | null;
  currency: string | null;
}

export interface EarningsSurpriseInput {
  periodEndDate: string | null;
  epsEstimate: number | null;
  epsActual: number | null;
  surprisePct: number | null;
  currency: string | null;
}

export type ExpectationsEstimatesSource =
  | "yahoo_analysis"
  | "yahoo_key_statistics"
  | "yahoo_quote_summary"
  | "yahoo_analysis_key_statistics"
  | "yahoo_analysis_quote_summary"
  | "yahoo_key_statistics_quote_summary"
  | "yahoo_analysis_key_statistics_quote_summary";

export interface EquityExpectations {
  forwardPE: number | null;
  trailingPE: number | null;
  /** Percent, matching the placement logic's existing units. */
  dividendYield: number | null;
  marketCap: number | null;
  /** Listing currency reported beside the quote/market cap. */
  quoteCurrency: string | null;
  /** Yahoo quote type, uppercase when present (for example EQUITY or ETF). */
  quoteType: string | null;
  /** Yahoo sector/industry identity used only to determine model fit. */
  sector: string | null;
  industry: string | null;
  targetMeanPrice: number | null;
  numberOfAnalystOpinions: number | null;
  nextYearEpsGrowthPct: number | null;
  nextYearRevenueGrowthPct: number | null;
  epsRevision30dPct: number | null;
  nextYearEpsAvg: number | null;
  nextYearEpsLow: number | null;
  nextYearEpsHigh: number | null;
  nextYearEpsAnalystCount: number | null;
  nextYearRevenueAvg: number | null;
  nextYearRevenueLow: number | null;
  nextYearRevenueHigh: number | null;
  nextYearRevenueAnalystCount: number | null;
  epsRevision60dPct: number | null;
  epsRevision90dPct: number | null;
  epsRevisionUp7dCount: number | null;
  epsRevisionDown7dCount: number | null;
  epsRevisionUp30dCount: number | null;
  epsRevisionDown30dCount: number | null;
  epsRevisionDown90dCount: number | null;
  earningsCurrency: string | null;
  revenueCurrency: string | null;
  freeCashflow: number | null;
  operatingCashflow: number | null;
  totalCash: number | null;
  totalDebt: number | null;
  totalRevenue: number | null;
  ebitda: number | null;
  grossMarginPct: number | null;
  operatingMarginPct: number | null;
  profitMarginPct: number | null;
  returnOnAssetsPct: number | null;
  returnOnEquityPct: number | null;
  revenueGrowthTTMPct: number | null;
  earningsGrowthTTMPct: number | null;
  freeCashflowMarginPct: number | null;
  /** Per-share book value in listing currency, price/book ratio, and the fiscal
      date attached to that book value when Yahoo supplies them. */
  bookValuePerShare: number | null;
  priceToBook: number | null;
  bookValueAsOf: string | null;
  financialCurrency: string | null;
  annualFinancials: AnnualFinancialInput[] | null;
  quarterlyEarningsSurprises: EarningsSurpriseInput[] | null;
  expectationsInputVersion: "deep_inputs_v2";
  estimatesAsOf: string;
  estimatesSource: ExpectationsEstimatesSource;
}

export interface ExpectationAssessment {
  expectationLevel: ExpectationLevel;
  evidenceSupport: EvidenceSupport;
  expectationGap: ExpectationGap;
  expectationScore: number | null;
  inputs: {
    forwardPE: number | null;
    nextYearEpsGrowthPct: number | null;
    nextYearRevenueGrowthPct: number | null;
    epsRevision30dPct: number | null;
    numberOfAnalystOpinions: number | null;
  };
  missing: string[];
}

export type ReverseImpliedStatus = "cash_generative" | "unsupported" | "unknown";
export type ReverseImpliedConfidence = "low" | "medium" | "high";
export type BusinessShape =
  | "operating_company"
  | "bank"
  | "insurer"
  | "financial_services"
  | "reit"
  | "asset_owner"
  | "deep_cyclical"
  | "milestone_biotech"
  | "etf_index"
  | "unknown";

export interface BusinessProfileInput {
  quoteType: string | null;
  sector: string | null;
  industry: string | null;
}

export type BankImpliedStatus = "supported" | "unsupported" | "unknown";

export interface BankImpliedAssessment {
  modelVersion: "bank_residual_income_shadow_v1";
  status: BankImpliedStatus;
  confidence: ReverseImpliedConfidence;
  /** Perpetual return on equity required by the current price/book ratio under
      the visible constant-growth residual-income approximation, percent. */
  requiredReturnOnEquityPct: number | null;
  requiredReturnOnEquityLowPct: number | null;
  requiredReturnOnEquityHighPct: number | null;
  costOfEquityPct: 9;
  bookCompoundingGrowthPct: 2.5;
  priceToBook: number | null;
  currentReturnOnEquityPct: number | null;
  bookValuePerShare: number | null;
  bookValueCurrency: string | null;
  bookValueAsOf: string | null;
  businessShape: BusinessShape;
  missing: string[];
  warnings: string[];
}

export type InsurerImpliedStatus = "supported" | "unsupported" | "unknown";

export interface InsurerImpliedAssessment {
  modelVersion: "insurer_residual_income_shadow_v1";
  status: InsurerImpliedStatus;
  confidence: ReverseImpliedConfidence;
  /** Perpetual return on equity required by the current price/book ratio under
      insurer-specific residual-income assumptions, percent. */
  requiredReturnOnEquityPct: number | null;
  requiredReturnOnEquityLowPct: number | null;
  requiredReturnOnEquityHighPct: number | null;
  costOfEquityPct: 10;
  bookCompoundingGrowthPct: 2;
  priceToBook: number | null;
  currentReturnOnEquityPct: number | null;
  bookValuePerShare: number | null;
  bookValueCurrency: string | null;
  bookValueAsOf: string | null;
  businessShape: BusinessShape;
  missing: string[];
  warnings: string[];
}

export type ReitImpliedStatus = "supported" | "unsupported" | "unknown";

export interface ReitImpliedAssessment {
  modelVersion: "reit_distribution_shadow_v1";
  status: ReitImpliedStatus;
  confidence: ReverseImpliedConfidence;
  /** Perpetual distribution growth implied by the current distribution yield
      under the constant-growth cost-of-equity approximation, percent. */
  requiredDistributionGrowthPct: number | null;
  requiredDistributionGrowthLowPct: number | null;
  requiredDistributionGrowthHighPct: number | null;
  costOfEquityPct: 8;
  dividendYieldPct: number | null;
  businessShape: BusinessShape;
  missing: string[];
  warnings: string[];
}

export type CyclicalImpliedStatus = "supported" | "unsupported" | "unknown";

export interface CyclicalImpliedAssessment {
  modelVersion: "cyclical_normalized_earnings_shadow_v1";
  status: CyclicalImpliedStatus;
  confidence: ReverseImpliedConfidence;
  /** Perpetual normalized-earnings growth implied by market cap over the
      average realized earnings in the visible cycle window, percent. */
  requiredNormalizedEarningsGrowthPct: number | null;
  requiredNormalizedEarningsGrowthLowPct: number | null;
  requiredNormalizedEarningsGrowthHighPct: number | null;
  costOfEquityPct: 9;
  normalizedEarnings: number | null;
  normalizedEarningsCurrency: string | null;
  normalizedEarningsYearCount: number;
  normalizedPriceToEarnings: number | null;
  marketCap: number | null;
  businessShape: BusinessShape;
  missing: string[];
  warnings: string[];
}

export interface ReverseImpliedAssessment {
  modelVersion: "reverse_implied_shadow_v1";
  status: ReverseImpliedStatus;
  confidence: ReverseImpliedConfidence;
  /** Required annual owner-cash-flow growth over five years, percent. */
  requiredOwnerCashFlowGrowthPct: number | null;
  /** Assumption-sensitivity range around the required growth, percent. */
  requiredOwnerCashFlowGrowthLowPct: number | null;
  requiredOwnerCashFlowGrowthHighPct: number | null;
  horizonYears: 5;
  discountRatePct: 9;
  terminalGrowthPct: 2.5;
  ownerCashFlow: number | null;
  marketCap: number | null;
  businessShape: BusinessShape;
  quoteType: string | null;
  sector: string | null;
  industry: string | null;
  missing: string[];
  warnings: string[];
}

const num = (v: unknown): number | null => {
  const n = typeof v === "number" ? v : typeof v === "string" ? Number(v) : NaN;
  return Number.isFinite(n) ? n : null;
};
const positive = (v: unknown): number | null => {
  const n = num(v);
  return n !== null && n > 0 ? n : null;
};
const round = (n: number, dp = 2) => Number(n.toFixed(dp));
const clamp = (n: number, lo: number, hi: number) => Math.min(hi, Math.max(lo, n));

function rawNumber(v: unknown): number | null {
  if (typeof v === "number" && Number.isFinite(v)) return v;
  if (v && typeof v === "object") {
    const raw = (v as { raw?: unknown }).raw;
    if (typeof raw === "number" && Number.isFinite(raw)) return raw;
  }
  return null;
}

const ratioPct = (v: unknown): number | null => {
  const n = rawNumber(v);
  return n === null ? null : round(n * 100, 2);
};

const asRecord = (v: unknown): Record<string, unknown> =>
  v && typeof v === "object" ? (v as Record<string, unknown>) : {};

const asObjects = (v: unknown): Record<string, unknown>[] =>
  Array.isArray(v)
    ? v.filter((row): row is Record<string, unknown> => row !== null && typeof row === "object")
    : [];

const stringValue = (v: unknown): string | null =>
  typeof v === "string" && v.trim() ? v.trim() : null;

const uppercaseValue = (v: unknown): string | null => stringValue(v)?.toUpperCase() ?? null;
const currencyValue = uppercaseValue;

const countValue = (v: unknown): number | null => {
  const n = rawNumber(v);
  return n !== null && n >= 0 ? Math.round(n) : null;
};

function revisionPct(epsTrend: Record<string, unknown>, key: string): number | null {
  const epsNow = rawNumber(epsTrend.current);
  const prior = rawNumber(epsTrend[key]);
  return epsNow !== null && prior !== null && prior > 0
    ? round(((epsNow - prior) / prior) * 100)
    : null;
}

function isoDateFromEpoch(v: unknown): string | null {
  const epoch = rawNumber(v);
  if (epoch === null || epoch <= 0) return null;
  const date = new Date(epoch * 1000);
  return Number.isFinite(date.getTime()) ? date.toISOString().slice(0, 10) : null;
}

function decodeHtmlEntities(text: string): string {
  return text.replace(/&(#x?[0-9a-f]+|\w+);/gi, (whole, entity: string) => {
    const named: Record<string, string> = {
      amp: "&",
      quot: '"',
      apos: "'",
      lt: "<",
      gt: ">",
      nbsp: " ",
    };
    if (named[entity.toLowerCase()]) return named[entity.toLowerCase()];
    if (entity.startsWith("#x") || entity.startsWith("#X")) {
      const code = Number.parseInt(entity.slice(2), 16);
      return Number.isFinite(code) ? String.fromCodePoint(code) : whole;
    }
    if (entity.startsWith("#")) {
      const code = Number.parseInt(entity.slice(1), 10);
      return Number.isFinite(code) ? String.fromCodePoint(code) : whole;
    }
    return whole;
  });
}

function trendRow(quoteSummary: Record<string, unknown>): Record<string, unknown> | null {
  const trend = (quoteSummary.earningsTrend as { trend?: unknown[] } | undefined)?.trend;
  if (!Array.isArray(trend)) return null;
  const rows = trend.filter(
    (row): row is Record<string, unknown> => row !== null && typeof row === "object",
  );
  return (
    rows.find((row) => row.period === "+1y") ?? rows.find((row) => row.period === "0y") ?? null
  );
}

function annualFinancialsFromSummary(
  quoteSummary: Record<string, unknown>,
  currency: string | null,
): AnnualFinancialInput[] | null {
  const earningsModule = asRecord(quoteSummary.earnings);
  const financialsChart = asRecord(earningsModule.financialsChart);
  const rows = asObjects(financialsChart.yearly)
    .slice(-6)
    .map((row) => ({
      year: num(row.date),
      revenue: rawNumber(row.revenue),
      earnings: rawNumber(row.earnings),
      profitMarginPct: ratioPct(row.profitMargin),
      currency,
    }))
    .filter(
      (row) =>
        row.year !== null ||
        row.revenue !== null ||
        row.earnings !== null ||
        row.profitMarginPct !== null,
    );
  return rows.length ? rows : null;
}

function earningsSurprisesFromSummary(
  quoteSummary: Record<string, unknown>,
): EarningsSurpriseInput[] | null {
  const history = asRecord(quoteSummary.earningsHistory);
  const rows = asObjects(history.history)
    .slice(-8)
    .map((row) => ({
      periodEndDate: isoDateFromEpoch(row.quarter),
      epsEstimate: rawNumber(row.epsEstimate),
      epsActual: rawNumber(row.epsActual),
      surprisePct: ratioPct(row.surprisePercent),
      currency: currencyValue(row.currency),
    }))
    .filter(
      (row) =>
        row.periodEndDate !== null ||
        row.epsEstimate !== null ||
        row.epsActual !== null ||
        row.surprisePct !== null,
    );
  return rows.length ? rows : null;
}

function expectationsFromQuoteSummary(
  quoteSummary: Record<string, unknown>,
  now: Date,
  source: EquityExpectations["estimatesSource"] = "yahoo_analysis",
): EquityExpectations {
  const summary = asRecord(quoteSummary.summaryDetail);
  const financial = asRecord(quoteSummary.financialData);
  const price = asRecord(quoteSummary.price);
  const keyStatistics = asRecord(quoteSummary.defaultKeyStatistics);
  const trend = trendRow(quoteSummary) ?? {};
  const earnings = asRecord(trend.earningsEstimate);
  const revenue = asRecord(trend.revenueEstimate);
  const epsTrend = asRecord(trend.epsTrend);
  const epsRevisions = asRecord(trend.epsRevisions);
  const analystCount =
    countValue(financial.numberOfAnalystOpinions) ?? countValue(earnings.numberOfAnalysts);
  const freeCashflow = rawNumber(financial.freeCashflow);
  const totalRevenue = rawNumber(financial.totalRevenue);
  const financialCurrency = currencyValue(financial.financialCurrency);
  return {
    forwardPE: positive(rawNumber(summary.forwardPE)),
    trailingPE: positive(rawNumber(summary.trailingPE)),
    dividendYield: ratioPct(summary.dividendYield),
    marketCap: positive(rawNumber(summary.marketCap) ?? rawNumber(price.marketCap)),
    quoteCurrency: currencyValue(price.currency) ?? currencyValue(summary.currency),
    quoteType: uppercaseValue(price.quoteType),
    sector: null,
    industry: null,
    targetMeanPrice: positive(rawNumber(financial.targetMeanPrice)),
    numberOfAnalystOpinions: analystCount,
    nextYearEpsGrowthPct: ratioPct(earnings.growth),
    nextYearRevenueGrowthPct: ratioPct(revenue.growth),
    epsRevision30dPct: revisionPct(epsTrend, "30daysAgo"),
    nextYearEpsAvg: rawNumber(earnings.avg),
    nextYearEpsLow: rawNumber(earnings.low),
    nextYearEpsHigh: rawNumber(earnings.high),
    nextYearEpsAnalystCount: countValue(earnings.numberOfAnalysts),
    nextYearRevenueAvg: rawNumber(revenue.avg),
    nextYearRevenueLow: rawNumber(revenue.low),
    nextYearRevenueHigh: rawNumber(revenue.high),
    nextYearRevenueAnalystCount: countValue(revenue.numberOfAnalysts),
    epsRevision60dPct: revisionPct(epsTrend, "60daysAgo"),
    epsRevision90dPct: revisionPct(epsTrend, "90daysAgo"),
    epsRevisionUp7dCount: countValue(epsRevisions.upLast7days),
    epsRevisionDown7dCount:
      countValue(epsRevisions.downLast7Days) ?? countValue(epsRevisions.downLast7days),
    epsRevisionUp30dCount: countValue(epsRevisions.upLast30days),
    epsRevisionDown30dCount: countValue(epsRevisions.downLast30days),
    epsRevisionDown90dCount: countValue(epsRevisions.downLast90days),
    earningsCurrency:
      currencyValue(earnings.earningsCurrency) ?? currencyValue(epsTrend.epsTrendCurrency),
    revenueCurrency: currencyValue(revenue.revenueCurrency),
    freeCashflow,
    operatingCashflow: rawNumber(financial.operatingCashflow),
    totalCash: rawNumber(financial.totalCash),
    totalDebt: rawNumber(financial.totalDebt),
    totalRevenue,
    ebitda: rawNumber(financial.ebitda),
    grossMarginPct: ratioPct(financial.grossMargins),
    operatingMarginPct: ratioPct(financial.operatingMargins),
    profitMarginPct: ratioPct(financial.profitMargins),
    returnOnAssetsPct: ratioPct(financial.returnOnAssets),
    returnOnEquityPct: ratioPct(financial.returnOnEquity),
    revenueGrowthTTMPct: ratioPct(financial.revenueGrowth),
    earningsGrowthTTMPct: ratioPct(financial.earningsGrowth),
    freeCashflowMarginPct:
      freeCashflow !== null && totalRevenue !== null && totalRevenue > 0
        ? round((freeCashflow / totalRevenue) * 100)
        : null,
    bookValuePerShare: num(rawNumber(keyStatistics.bookValue)),
    priceToBook: num(rawNumber(keyStatistics.priceToBook)),
    bookValueAsOf:
      isoDateFromEpoch(keyStatistics.mostRecentQuarter) ??
      isoDateFromEpoch(keyStatistics.lastFiscalYearEnd),
    financialCurrency,
    annualFinancials: annualFinancialsFromSummary(quoteSummary, financialCurrency),
    quarterlyEarningsSurprises: earningsSurprisesFromSummary(quoteSummary),
    expectationsInputVersion: "deep_inputs_v2",
    estimatesAsOf: now.toISOString(),
    estimatesSource: source,
  };
}

function quoteSummaryFromHtml(html: string): Record<string, unknown> | null {
  const scripts = html.matchAll(
    /<script\b(?=[^>]*data-sveltekit-fetched)[^>]*>([\s\S]*?)<\/script>/gi,
  );
  for (const match of scripts) {
    try {
      const outer = JSON.parse(decodeHtmlEntities(match[1])) as { body?: unknown };
      if (typeof outer.body !== "string") continue;
      const body = JSON.parse(outer.body) as {
        quoteSummary?: { result?: unknown[] };
      };
      const result = body.quoteSummary?.result?.[0];
      if (result && typeof result === "object") return result as Record<string, unknown>;
    } catch {
      /* Other embedded scripts are unrelated or malformed; keep looking. */
    }
  }
  return null;
}

/**
 * Yahoo's public analysis page embeds the otherwise-authenticated quoteSummary
 * response in data-sveltekit-fetched script tags. Parse that embedded JSON;
 * malformed or missing scripts return null rather than partial guessed data.
 */
export function parseYahooAnalysisHtml(html: string, now = new Date()): EquityExpectations | null {
  const result = quoteSummaryFromHtml(html);
  return result ? expectationsFromQuoteSummary(result, now, "yahoo_analysis") : null;
}

/** Parse the cookie/crumb-backed Yahoo quote-summary endpoint JSON.
    This is the same public quoteSummary payload embedded in Yahoo pages; using
    it as a fallback keeps provenance explicit without guessing missing inputs. */
export function parseYahooQuoteSummaryJson(
  value: unknown,
  now = new Date(),
): EquityExpectations | null {
  const summary = asRecord(value).quoteSummary;
  const rows = asObjects(asRecord(summary).result);
  const first = rows[0];
  return first
    ? expectationsFromQuoteSummary(first, now, "yahoo_quote_summary")
    : null;
}

function escapeRegExp(value: string): string {
  return value.replace(/[.*+?^${}()|[\]\\]/g, "\\$&");
}

function firstRenderedStatistic(html: string, label: string): number | null {
  const pattern = new RegExp(
    `${escapeRegExp(label)}(?:\\s*\\([^)]*\\))?\\s*</td>\\s*<td[^>]*>\\s*(-?\\d+(?:\\.\\d+)?)`,
    "i",
  );
  const match = html.match(pattern);
  return match ? num(Number(match[1])) : null;
}

/** Parse Yahoo's public key-statistics page. It carries book-value inputs the
    analysis page omits, especially for banks and insurers; provenance stays
    explicit. Some responses render the statistic table without the embedded
    quoteSummary payload, so price/book has a narrow labelled-row fallback. */
export function parseYahooKeyStatisticsHtml(
  html: string,
  now = new Date(),
): EquityExpectations | null {
  const result = quoteSummaryFromHtml(html);
  if (result) return expectationsFromQuoteSummary(result, now, "yahoo_key_statistics");
  const priceToBook = firstRenderedStatistic(html, "Price/Book");
  const bookValuePerShare = firstRenderedStatistic(html, "Book Value Per Share");
  if (priceToBook === null && bookValuePerShare === null) return null;
  return expectationsFromQuoteSummary(
    {
      defaultKeyStatistics: {
        priceToBook: priceToBook === null ? undefined : { raw: priceToBook },
        bookValue: bookValuePerShare === null ? undefined : { raw: bookValuePerShare },
      },
    },
    now,
    "yahoo_key_statistics",
  );
}

export function combinedExpectationsSource(
  fragments: Array<EquityExpectations | null>,
): ExpectationsEstimatesSource | null {
  const sources = new Set(
    fragments.filter(Boolean).map((fragment) => fragment!.estimatesSource),
  );
  const hasAnalysis = sources.has("yahoo_analysis") ||
    sources.has("yahoo_analysis_key_statistics") ||
    sources.has("yahoo_analysis_quote_summary") ||
    sources.has("yahoo_analysis_key_statistics_quote_summary");
  const hasKeyStatistics = sources.has("yahoo_key_statistics") ||
    sources.has("yahoo_analysis_key_statistics") ||
    sources.has("yahoo_key_statistics_quote_summary") ||
    sources.has("yahoo_analysis_key_statistics_quote_summary");
  const hasQuoteSummary = sources.has("yahoo_quote_summary") ||
    sources.has("yahoo_analysis_quote_summary") ||
    sources.has("yahoo_key_statistics_quote_summary") ||
    sources.has("yahoo_analysis_key_statistics_quote_summary");
  if (hasAnalysis && hasKeyStatistics && hasQuoteSummary) {
    return "yahoo_analysis_key_statistics_quote_summary";
  }
  if (hasAnalysis && hasKeyStatistics) return "yahoo_analysis_key_statistics";
  if (hasAnalysis && hasQuoteSummary) return "yahoo_analysis_quote_summary";
  if (hasKeyStatistics && hasQuoteSummary) {
    return "yahoo_key_statistics_quote_summary";
  }
  if (hasAnalysis) return "yahoo_analysis";
  if (hasKeyStatistics) return "yahoo_key_statistics";
  if (hasQuoteSummary) return "yahoo_quote_summary";
  return null;
}

/** Merge two same-symbol Yahoo scrape fragments. Non-null primary values win;
    secondary fragments fill gaps rather than overwriting fresher estimate detail. */
export function mergeEquityExpectations(
  analysis: EquityExpectations | null,
  keyStatistics: EquityExpectations | null,
): EquityExpectations | null {
  if (!analysis) return keyStatistics;
  if (!keyStatistics) return analysis;
  const merged = { ...keyStatistics } as Record<string, unknown>;
  for (const [key, value] of Object.entries(analysis)) {
    if (value !== null && value !== undefined) merged[key] = value;
  }
  merged.estimatesSource = combinedExpectationsSource([analysis, keyStatistics]) ??
    keyStatistics.estimatesSource;
  return merged as unknown as EquityExpectations;
}

/** Structured Yahoo asset-profile JSON; missing identity stays null rather than guessed. */
export function parseYahooBusinessProfileJson(value: unknown): BusinessProfileInput | null {
  const result = asRecord(value).quoteSummary;
  const rows = asObjects(asRecord(result).result);
  const first = rows[0];
  if (!first) return null;
  const profile = asRecord(first.assetProfile);
  const price = asRecord(first.price);
  const parsed = {
    quoteType: uppercaseValue(price.quoteType),
    sector: stringValue(profile.sector) ?? stringValue(profile.sectorDisp),
    industry: stringValue(profile.industry) ?? stringValue(profile.industryDisp),
  };
  return parsed.quoteType || parsed.sector || parsed.industry ? parsed : null;
}

/**
 * Conservative model-fit classification. It is not a claim about quality;
 * unsupported only means the owner-cash-flow model is the wrong model family.
 */
export function classifyBusinessShape(input: BusinessProfileInput): BusinessShape {
  const quoteType = uppercaseValue(input.quoteType);
  const sector = stringValue(input.sector)?.toLowerCase() ?? "";
  const industry = stringValue(input.industry)?.toLowerCase() ?? "";
  if (quoteType !== "EQUITY") {
    if (quoteType === "ETF" || quoteType === "INDEX" || quoteType === "MUTUALFUND") {
      return "etf_index";
    }
    return "unknown";
  }
  if (!sector || !industry) return "unknown";
  if (industry.includes("bank")) return "bank";
  if (industry.includes("insurance")) return "insurer";
  if (industry.includes("reit")) return "reit";
  if (sector === "financial services") return "financial_services";
  if (sector === "real estate") return "asset_owner";
  if (industry.includes("biotechnology")) return "milestone_biotech";
  if (
    sector === "energy" ||
    sector === "basic materials" ||
    /(oil|gas|coal|steel|copper|gold|silver|aluminum|mining|chemicals|lumber|paper)/.test(industry)
  ) {
    return "deep_cyclical";
  }
  return "operating_company";
}

/**
 * Replace scrape-owned estimate inputs as one dated snapshot. A field missing
 * from the new scrape becomes absent rather than silently keeping a stale
 * value beside a fresh estimatesAsOf stamp; unrelated fundamentals stay put.
 */
export function mergeExpectationInputs(
  fundamentals: Record<string, unknown>,
  expectations: EquityExpectations,
): Record<string, unknown> {
  const merged = { ...fundamentals };
  for (const key of Object.keys(expectations) as (keyof EquityExpectations)[]) {
    delete merged[key];
    const value = expectations[key];
    if (value !== null) merged[key] = value;
  }
  return merged;
}

const IMPLIED_HORIZON_YEARS = 5 as const;
const IMPLIED_BASE_DISCOUNT_RATE = 0.09 as const;
const IMPLIED_BASE_TERMINAL_GROWTH = 0.025 as const;
const IMPLIED_DISCOUNT_RATES = [0.08, 0.09, 0.11] as const;
const IMPLIED_TERMINAL_GROWTHS = [0.02, 0.025, 0.03] as const;
const IMPLIED_NET_DEBT_MATERIAL_MARKET_CAP_RATIO = 0.2 as const;
const IMPLIED_TOTAL_DEBT_MATERIAL_MARKET_CAP_RATIO = 0.5 as const;

/** Present value as a multiple of year-zero owner cash flow. */
function ownerCashFlowPvRatio(
  growth: number,
  discountRate: number,
  terminalGrowth: number,
): number {
  let pv = 0;
  for (let year = 1; year <= IMPLIED_HORIZON_YEARS; year++) {
    pv += (1 + growth) ** year / (1 + discountRate) ** year;
  }
  pv +=
    ((1 + growth) ** IMPLIED_HORIZON_YEARS * (1 + terminalGrowth)) /
    (discountRate - terminalGrowth) /
    (1 + discountRate) ** IMPLIED_HORIZON_YEARS;
  return pv;
}

/** Bisect the required growth inside a deliberately bounded economic envelope. */
function solveImpliedGrowthRatio(
  marketToCashFlowRatio: number,
  discountRate: number,
  terminalGrowth: number,
): number | null {
  if (!Number.isFinite(marketToCashFlowRatio) || marketToCashFlowRatio <= 0) return null;
  let lo = -0.8;
  let hi = 1.5;
  const loValue = ownerCashFlowPvRatio(lo, discountRate, terminalGrowth);
  const hiValue = ownerCashFlowPvRatio(hi, discountRate, terminalGrowth);
  if (marketToCashFlowRatio < loValue || marketToCashFlowRatio > hiValue) return null;
  for (let i = 0; i < 100; i++) {
    const mid = (lo + hi) / 2;
    if (ownerCashFlowPvRatio(mid, discountRate, terminalGrowth) < marketToCashFlowRatio) lo = mid;
    else hi = mid;
  }
  return (lo + hi) / 2;
}

const growthPct = (ratio: number | null): number | null =>
  ratio === null ? null : round(ratio * 100, 1);

/**
 * Reverse-implied shadow assessment (docs/plans/invest-expectations.md): translate
 * market value into required owner-cash-flow growth. This never produces a
 * fair value, target price, evidence verdict, or call input.
 */
export function assessReverseImplied(
  fundamentals: Record<string, unknown> | null | undefined,
): ReverseImpliedAssessment {
  const marketCap = positive(fundamentals?.marketCap);
  const ownerCashFlow = num(fundamentals?.freeCashflow);
  const totalRevenue = positive(fundamentals?.totalRevenue);
  const totalCash = num(fundamentals?.totalCash);
  const totalDebt = num(fundamentals?.totalDebt);
  const quoteCurrency =
    currencyValue(fundamentals?.currency) ?? currencyValue(fundamentals?.quoteCurrency);
  const financialCurrency = currencyValue(fundamentals?.financialCurrency);
  const quoteType = uppercaseValue(fundamentals?.quoteType);
  const sector = stringValue(fundamentals?.sector);
  const industry = stringValue(fundamentals?.industry);
  const businessShape = classifyBusinessShape({ quoteType, sector, industry });
  const missing: string[] = [];
  const warnings = ["approximate_owner_cash_flow"];
  if (marketCap === null) missing.push("market_cap");
  if (ownerCashFlow === null) missing.push("free_cash_flow");
  if (!quoteCurrency) missing.push("quote_currency");
  if (!financialCurrency) missing.push("financial_currency");
  if (totalRevenue === null) warnings.push("missing_cash_flow_context");
  if (totalCash === null || totalDebt === null) warnings.push("capitalization_inputs_missing");
  if (businessShape === "unknown") {
    missing.push("business_shape");
    warnings.push("business_shape_unclassified");
  } else if (businessShape !== "operating_company") {
    warnings.push("business_shape_unsupported");
  }

  let status: ReverseImpliedStatus = "unknown";
  if (ownerCashFlow !== null && ownerCashFlow <= 0) {
    status = "unsupported";
    warnings.push("nonpositive_owner_cash_flow");
  }
  if (businessShape !== "unknown" && businessShape !== "operating_company") {
    status = "unsupported";
  }
  const currenciesMatch = Boolean(
    quoteCurrency && financialCurrency && quoteCurrency === financialCurrency,
  );
  if (quoteCurrency && financialCurrency && !currenciesMatch) warnings.push("currency_mismatch");

  let required: number | null = null;
  let low: number | null = null;
  let high: number | null = null;
  if (
    businessShape === "operating_company" &&
    marketCap !== null &&
    ownerCashFlow !== null &&
    ownerCashFlow > 0 &&
    currenciesMatch
  ) {
    const ratio = marketCap / ownerCashFlow;
    required = solveImpliedGrowthRatio(
      ratio,
      IMPLIED_BASE_DISCOUNT_RATE,
      IMPLIED_BASE_TERMINAL_GROWTH,
    );
    if (required !== null) {
      status = "cash_generative";
      const sensitivity = IMPLIED_DISCOUNT_RATES.flatMap((discountRate) =>
        IMPLIED_TERMINAL_GROWTHS.map((terminalGrowth) =>
          solveImpliedGrowthRatio(ratio, discountRate, terminalGrowth),
        ),
      ).filter((growth): growth is number => growth !== null);
      if (sensitivity.length) {
        low = Math.min(...sensitivity);
        high = Math.max(...sensitivity);
      }
      if (sensitivity.length < IMPLIED_DISCOUNT_RATES.length * IMPLIED_TERMINAL_GROWTHS.length) {
        warnings.push("incomplete_sensitivity_range");
      }
    } else {
      warnings.push("required_growth_out_of_range");
    }
  }

  const materialCapitalizationEffect =
    currenciesMatch &&
    marketCap !== null &&
    totalCash !== null &&
    totalDebt !== null &&
    (totalDebt - totalCash > marketCap * IMPLIED_NET_DEBT_MATERIAL_MARKET_CAP_RATIO ||
      totalDebt > marketCap * IMPLIED_TOTAL_DEBT_MATERIAL_MARKET_CAP_RATIO);
  if (materialCapitalizationEffect) warnings.push("material_capitalization_effect");
  /* v1 cannot verify normalized multi-year cash flow, so every shadow
     result stays low-confidence even when the arithmetic solves. */
  const confidence: ReverseImpliedConfidence = "low";

  return {
    modelVersion: "reverse_implied_shadow_v1",
    status,
    confidence,
    requiredOwnerCashFlowGrowthPct: growthPct(required),
    requiredOwnerCashFlowGrowthLowPct: growthPct(low),
    requiredOwnerCashFlowGrowthHighPct: growthPct(high),
    horizonYears: IMPLIED_HORIZON_YEARS,
    discountRatePct: 9,
    terminalGrowthPct: 2.5,
    ownerCashFlow,
    marketCap,
    businessShape,
    quoteType,
    sector,
    industry,
    missing,
    warnings,
  };
}

const BANK_BASE_COST_OF_EQUITY = 0.09 as const;
const BANK_BASE_BOOK_COMPOUNDING = 0.025 as const;
const BANK_COST_OF_EQUITY_RANGE = [0.08, 0.09, 0.11] as const;
const BANK_BOOK_COMPOUNDING_RANGE = [0.02, 0.025, 0.03] as const;
const BANK_MIN_PRICE_TO_BOOK = 0.1 as const;
const BANK_MAX_PRICE_TO_BOOK = 10 as const;
const INSURER_BASE_COST_OF_EQUITY = 0.1 as const;
const INSURER_BASE_BOOK_COMPOUNDING = 0.02 as const;
const INSURER_COST_OF_EQUITY_RANGE = [0.09, 0.1, 0.12] as const;
const INSURER_BOOK_COMPOUNDING_RANGE = [0.01, 0.02, 0.03] as const;
const INSURER_MIN_PRICE_TO_BOOK = 0.1 as const;
const INSURER_MAX_PRICE_TO_BOOK = 6 as const;

function requiredResidualIncomeRoeRatio(
  priceToBook: number,
  costOfEquity: number,
  bookCompoundingGrowth: number,
): number {
  /* Constant-growth residual income: P/B = (ROE − g) / (r − g), solved for
     the perpetual ROE the current P/B requires. This is an expectations
     translation, not a fair-value model. */
  return priceToBook * (costOfEquity - bookCompoundingGrowth) + bookCompoundingGrowth;
}

/**
 * Bank-specific shadow assessment. Owner cash flow is the wrong model family
 * for a bank, so this translates price/book into required return on equity
 * under explicit residual-income assumptions. It never produces fair value,
 * a target, evidence, or a call input.
 */
export function assessBankImplied(
  fundamentals: Record<string, unknown> | null | undefined,
): BankImpliedAssessment {
  const quoteType = uppercaseValue(fundamentals?.quoteType);
  const sector = stringValue(fundamentals?.sector);
  const industry = stringValue(fundamentals?.industry);
  const businessShape = classifyBusinessShape({ quoteType, sector, industry });
  const priceToBook = num(fundamentals?.priceToBook);
  const currentRoe = num(fundamentals?.returnOnEquityPct);
  const bookValuePerShare = num(fundamentals?.bookValuePerShare);
  const bookValueCurrency = currencyValue(fundamentals?.quoteCurrency) ??
    currencyValue(fundamentals?.currency);
  const bookValueAsOf = stringValue(fundamentals?.bookValueAsOf);
  const missing: string[] = [];
  const warnings = [
    "approximate_book_value",
    "tangible_book_unverified",
    "payout_and_capital_rules_unmodeled",
  ];
  if (businessShape === "unknown") {
    missing.push("business_shape");
    warnings.push("business_shape_unclassified");
  }
  const bankInputsRelevant = businessShape === "bank" || businessShape === "unknown";
  if (bankInputsRelevant && priceToBook === null) missing.push("price_to_book");
  if (bankInputsRelevant && currentRoe === null) {
    warnings.push("missing_current_return_on_equity");
  }
  if (bankInputsRelevant && bookValuePerShare === null) {
    warnings.push("missing_book_value_per_share");
  }
  if (bankInputsRelevant && bookValuePerShare !== null && !bookValueCurrency) {
    warnings.push("missing_book_value_currency");
  }
  if (bankInputsRelevant && bookValueAsOf === null) {
    warnings.push("missing_book_value_date");
  }

  let status: BankImpliedStatus = "unknown";
  if (businessShape !== "unknown" && businessShape !== "bank") {
    status = "unsupported";
    warnings.push("not_bank_business_shape");
  }
  if (bookValuePerShare !== null && bookValuePerShare <= 0) {
    status = "unsupported";
    warnings.push("nonpositive_book_value");
  }
  if (
    priceToBook !== null &&
    (priceToBook < BANK_MIN_PRICE_TO_BOOK || priceToBook > BANK_MAX_PRICE_TO_BOOK)
  ) {
    status = "unsupported";
    warnings.push("price_to_book_out_of_range");
  }

  let required: number | null = null;
  let low: number | null = null;
  let high: number | null = null;
  if (
    businessShape === "bank" &&
    priceToBook !== null &&
    priceToBook >= BANK_MIN_PRICE_TO_BOOK &&
    priceToBook <= BANK_MAX_PRICE_TO_BOOK &&
    (bookValuePerShare === null || bookValuePerShare > 0)
  ) {
    required = requiredResidualIncomeRoeRatio(
      priceToBook,
      BANK_BASE_COST_OF_EQUITY,
      BANK_BASE_BOOK_COMPOUNDING,
    );
    const sensitivity = BANK_COST_OF_EQUITY_RANGE.flatMap((costOfEquity) =>
      BANK_BOOK_COMPOUNDING_RANGE.map((bookCompoundingGrowth) =>
        requiredResidualIncomeRoeRatio(priceToBook, costOfEquity, bookCompoundingGrowth)
      )
    );
    low = Math.min(...sensitivity);
    high = Math.max(...sensitivity);
    status = "supported";
  }

  return {
    modelVersion: "bank_residual_income_shadow_v1",
    status,
    confidence: "low",
    requiredReturnOnEquityPct: growthPct(required),
    requiredReturnOnEquityLowPct: growthPct(low),
    requiredReturnOnEquityHighPct: growthPct(high),
    costOfEquityPct: 9,
    bookCompoundingGrowthPct: 2.5,
    priceToBook,
    currentReturnOnEquityPct: currentRoe,
    bookValuePerShare,
    bookValueCurrency,
    bookValueAsOf,
    businessShape,
    missing,
    warnings,
  };
}

/**
 * Insurer-specific shadow assessment. Owner cash flow is also the wrong model
 * family for an insurer: underwriting, reserve quality, investment leverage
 * and regulation drive earnings power. This first shadow only translates
 * price/book into required return on equity under explicit insurer residual-
 * income assumptions. It never produces fair value, a target, evidence, or a
 * call input.
 */
export function assessInsurerImplied(
  fundamentals: Record<string, unknown> | null | undefined,
): InsurerImpliedAssessment {
  const quoteType = uppercaseValue(fundamentals?.quoteType);
  const sector = stringValue(fundamentals?.sector);
  const industry = stringValue(fundamentals?.industry);
  const businessShape = classifyBusinessShape({ quoteType, sector, industry });
  const priceToBook = num(fundamentals?.priceToBook);
  const currentRoe = num(fundamentals?.returnOnEquityPct);
  const bookValuePerShare = num(fundamentals?.bookValuePerShare);
  const bookValueCurrency = currencyValue(fundamentals?.quoteCurrency) ??
    currencyValue(fundamentals?.currency);
  const bookValueAsOf = stringValue(fundamentals?.bookValueAsOf);
  const missing: string[] = [];
  const warnings = [
    "approximate_book_value",
    "reserve_quality_unverified",
    "underwriting_profitability_unmodeled",
    "investment_portfolio_risk_unmodeled",
    "payout_and_capital_rules_unmodeled",
  ];
  if (businessShape === "unknown") {
    missing.push("business_shape");
    warnings.push("business_shape_unclassified");
  }
  const insurerInputsRelevant = businessShape === "insurer" || businessShape === "unknown";
  if (insurerInputsRelevant && priceToBook === null) missing.push("price_to_book");
  if (insurerInputsRelevant && currentRoe === null) {
    warnings.push("missing_current_return_on_equity");
  }
  if (insurerInputsRelevant && bookValuePerShare === null) {
    warnings.push("missing_book_value_per_share");
  }
  if (insurerInputsRelevant && bookValuePerShare !== null && !bookValueCurrency) {
    warnings.push("missing_book_value_currency");
  }
  if (insurerInputsRelevant && bookValueAsOf === null) {
    warnings.push("missing_book_value_date");
  }

  let status: InsurerImpliedStatus = "unknown";
  if (businessShape !== "unknown" && businessShape !== "insurer") {
    status = "unsupported";
    warnings.push("not_insurer_business_shape");
  }
  if (bookValuePerShare !== null && bookValuePerShare <= 0) {
    status = "unsupported";
    warnings.push("nonpositive_book_value");
  }
  if (
    priceToBook !== null &&
    (priceToBook < INSURER_MIN_PRICE_TO_BOOK || priceToBook > INSURER_MAX_PRICE_TO_BOOK)
  ) {
    status = "unsupported";
    warnings.push("price_to_book_out_of_range");
  }

  let required: number | null = null;
  let low: number | null = null;
  let high: number | null = null;
  if (
    businessShape === "insurer" &&
    priceToBook !== null &&
    priceToBook >= INSURER_MIN_PRICE_TO_BOOK &&
    priceToBook <= INSURER_MAX_PRICE_TO_BOOK &&
    (bookValuePerShare === null || bookValuePerShare > 0)
  ) {
    required = requiredResidualIncomeRoeRatio(
      priceToBook,
      INSURER_BASE_COST_OF_EQUITY,
      INSURER_BASE_BOOK_COMPOUNDING,
    );
    const sensitivity = INSURER_COST_OF_EQUITY_RANGE.flatMap((costOfEquity) =>
      INSURER_BOOK_COMPOUNDING_RANGE.map((bookCompoundingGrowth) =>
        requiredResidualIncomeRoeRatio(priceToBook, costOfEquity, bookCompoundingGrowth)
      )
    );
    low = Math.min(...sensitivity);
    high = Math.max(...sensitivity);
    status = "supported";
  }

  return {
    modelVersion: "insurer_residual_income_shadow_v1",
    status,
    confidence: "low",
    requiredReturnOnEquityPct: growthPct(required),
    requiredReturnOnEquityLowPct: growthPct(low),
    requiredReturnOnEquityHighPct: growthPct(high),
    costOfEquityPct: 10,
    bookCompoundingGrowthPct: 2,
    priceToBook,
    currentReturnOnEquityPct: currentRoe,
    bookValuePerShare,
    bookValueCurrency,
    bookValueAsOf,
    businessShape,
    missing,
    warnings,
  };
}

const REIT_BASE_COST_OF_EQUITY = 0.08 as const;
const REIT_COST_OF_EQUITY_RANGE = [0.07, 0.08, 0.1] as const;
const REIT_MIN_DISTRIBUTION_YIELD = 0.001 as const;
const REIT_MAX_DISTRIBUTION_YIELD = 0.15 as const;
const CYCLICAL_BASE_COST_OF_EQUITY = 0.09 as const;
const CYCLICAL_COST_OF_EQUITY_RANGE = [0.08, 0.09, 0.11] as const;
const CYCLICAL_MIN_HISTORY_YEARS = 4 as const;
const CYCLICAL_MIN_NORMALIZED_PE = 2 as const;
const CYCLICAL_MAX_NORMALIZED_PE = 100 as const;

/**
 * REIT-specific shadow assessment. Owner cash flow is the wrong model family
 * because FFO/AFFO, payout policy, leverage, asset recycling and maintenance
 * capital drive distribution capacity. This first shadow uses only the visible
 * distribution yield: under a constant-growth cost-of-equity approximation,
 * yield roughly equals r − g, so g = r − yield. It never treats distributions
 * as FFO/AFFO, never produces fair value, a target, evidence, or a call input.
 */
export function assessReitImplied(
  fundamentals: Record<string, unknown> | null | undefined,
): ReitImpliedAssessment {
  const quoteType = uppercaseValue(fundamentals?.quoteType);
  const sector = stringValue(fundamentals?.sector);
  const industry = stringValue(fundamentals?.industry);
  const businessShape = classifyBusinessShape({ quoteType, sector, industry });
  const dividendYieldPct = num(fundamentals?.dividendYield);
  const missing: string[] = [];
  const warnings = [
    "distribution_is_not_ffo_or_affo",
    "payout_ratio_unverified",
    "leverage_and_asset_quality_unmodeled",
    "perpetual_distribution_growth_proxy",
  ];
  if (businessShape === "unknown") {
    missing.push("business_shape");
    warnings.push("business_shape_unclassified");
  }
  const relevant = businessShape === "reit" || businessShape === "unknown";
  if (relevant && dividendYieldPct === null) missing.push("dividend_yield");

  const yieldRatio = dividendYieldPct === null ? null : dividendYieldPct / 100;
  let status: ReitImpliedStatus = "unknown";
  if (businessShape !== "unknown" && businessShape !== "reit") {
    status = "unsupported";
    warnings.push("not_reit_business_shape");
  }
  if (
    yieldRatio !== null &&
    (yieldRatio < REIT_MIN_DISTRIBUTION_YIELD ||
      yieldRatio > REIT_MAX_DISTRIBUTION_YIELD)
  ) {
    status = "unsupported";
    warnings.push("distribution_yield_out_of_range");
  }

  let required: number | null = null;
  let low: number | null = null;
  let high: number | null = null;
  if (
    businessShape === "reit" &&
    yieldRatio !== null &&
    yieldRatio >= REIT_MIN_DISTRIBUTION_YIELD &&
    yieldRatio <= REIT_MAX_DISTRIBUTION_YIELD
  ) {
    required = REIT_BASE_COST_OF_EQUITY - yieldRatio;
    const sensitivity = REIT_COST_OF_EQUITY_RANGE.map((costOfEquity) =>
      costOfEquity - yieldRatio
    );
    low = Math.min(...sensitivity);
    high = Math.max(...sensitivity);
    status = "supported";
  }

  return {
    modelVersion: "reit_distribution_shadow_v1",
    status,
    confidence: "low",
    requiredDistributionGrowthPct: growthPct(required),
    requiredDistributionGrowthLowPct: growthPct(low),
    requiredDistributionGrowthHighPct: growthPct(high),
    costOfEquityPct: 8,
    dividendYieldPct,
    businessShape,
    missing,
    warnings,
  };
}

function cyclicalAnnualRows(
  value: unknown,
): { year: number; earnings: number; currency: string | null }[] {
  if (!Array.isArray(value)) return [];
  const byYear = new Map<
    number,
    { year: number; earnings: number; currency: string | null }
  >();
  for (const raw of value) {
    if (!raw || typeof raw !== "object") continue;
    const row = raw as Record<string, unknown>;
    const year = num(row.year);
    const earnings = num(row.earnings);
    if (
      year === null || !Number.isInteger(year) || year < 1900 || year > 2100
    ) continue;
    if (earnings === null) continue;
    byYear.set(year, {
      year,
      earnings,
      currency: currencyValue(row.currency),
    });
  }
  return [...byYear.values()].sort((a, b) => b.year - a.year).slice(0, 6);
}

function requiredConstantGrowthRatio(
  priceToEarnings: number,
  costOfEquity: number,
): number {
  /* Constant-growth earnings capitalization: P/E = (1 + g) / (r − g), solved
     for the perpetual normalized-earnings growth implied by the current
     market-cap/normalized-earnings multiple. */
  return (priceToEarnings * costOfEquity - 1) / (priceToEarnings + 1);
}

/**
 * Deep-cyclical shadow assessment. A single year of cash flow is especially
 * unstable for commodity and cyclical companies, so this uses average realized
 * accounting earnings over the visible multi-year window as a rough normalized
 * earnings base. It does not prove that the window spans a full cycle, does not
 * normalize commodity prices or share count, and never produces fair value, a
 * target, evidence, or a call input.
 */
export function assessCyclicalImplied(
  fundamentals: Record<string, unknown> | null | undefined,
): CyclicalImpliedAssessment {
  const quoteType = uppercaseValue(fundamentals?.quoteType);
  const sector = stringValue(fundamentals?.sector);
  const industry = stringValue(fundamentals?.industry);
  const businessShape = classifyBusinessShape({ quoteType, sector, industry });
  const marketCap = positive(fundamentals?.marketCap);
  const quoteCurrency = currencyValue(fundamentals?.currency) ??
    currencyValue(fundamentals?.quoteCurrency);
  const financialCurrency = currencyValue(fundamentals?.financialCurrency);
  const rows = cyclicalAnnualRows(fundamentals?.annualFinancials);
  const currencies = new Set(
    rows.map((row) => row.currency ?? financialCurrency).filter(Boolean),
  );
  const normalizedEarningsCurrency = currencies.size === 1
    ? [...currencies][0] ?? null
    : financialCurrency && currencies.size === 0
    ? financialCurrency
    : null;
  const missing: string[] = [];
  const warnings = [
    "normalization_window_not_verified_full_cycle",
    "commodity_price_cycle_unmodeled",
    "share_count_change_unmodeled",
    "normalized_accounting_earnings_not_cash_flow",
  ];
  if (businessShape === "unknown") {
    missing.push("business_shape");
    warnings.push("business_shape_unclassified");
  }
  const relevant = businessShape === "deep_cyclical" ||
    businessShape === "unknown";
  if (relevant && marketCap === null) missing.push("market_cap");
  if (relevant && rows.length < CYCLICAL_MIN_HISTORY_YEARS) {
    missing.push("normalized_earnings_history");
  }
  if (
    relevant && rows.length >= CYCLICAL_MIN_HISTORY_YEARS &&
    normalizedEarningsCurrency === null
  ) {
    missing.push("normalized_earnings_currency");
  }
  if (relevant && !quoteCurrency) missing.push("quote_currency");
  if (rows.some((row) => row.earnings < 0)) {
    warnings.push("negative_cycle_earnings_present");
  }
  if (currencies.size > 1) warnings.push("mixed_earnings_currencies");

  let status: CyclicalImpliedStatus = "unknown";
  if (businessShape !== "unknown" && businessShape !== "deep_cyclical") {
    status = "unsupported";
    warnings.push("not_deep_cyclical_business_shape");
  }

  const normalizedEarnings = rows.length >= CYCLICAL_MIN_HISTORY_YEARS
    ? rows.reduce((sum, row) => sum + row.earnings, 0) / rows.length
    : null;
  if (normalizedEarnings !== null && normalizedEarnings <= 0) {
    status = "unsupported";
    warnings.push("nonpositive_normalized_earnings");
  }

  const currenciesMatch = Boolean(
    quoteCurrency && normalizedEarningsCurrency &&
      quoteCurrency === normalizedEarningsCurrency,
  );
  if (
    relevant && quoteCurrency && normalizedEarningsCurrency && !currenciesMatch
  ) {
    warnings.push("currency_mismatch");
  }

  const normalizedPriceToEarnings =
    marketCap !== null && normalizedEarnings !== null && normalizedEarnings > 0
      ? round(marketCap / normalizedEarnings, 2)
      : null;
  if (
    normalizedPriceToEarnings !== null &&
    (normalizedPriceToEarnings < CYCLICAL_MIN_NORMALIZED_PE ||
      normalizedPriceToEarnings > CYCLICAL_MAX_NORMALIZED_PE)
  ) {
    status = "unsupported";
    warnings.push("normalized_price_to_earnings_out_of_range");
  }

  let required: number | null = null;
  let low: number | null = null;
  let high: number | null = null;
  if (
    businessShape === "deep_cyclical" &&
    normalizedPriceToEarnings !== null &&
    normalizedPriceToEarnings >= CYCLICAL_MIN_NORMALIZED_PE &&
    normalizedPriceToEarnings <= CYCLICAL_MAX_NORMALIZED_PE &&
    currenciesMatch &&
    status !== "unsupported"
  ) {
    required = requiredConstantGrowthRatio(
      normalizedPriceToEarnings,
      CYCLICAL_BASE_COST_OF_EQUITY,
    );
    const sensitivity = CYCLICAL_COST_OF_EQUITY_RANGE.map((costOfEquity) =>
      requiredConstantGrowthRatio(normalizedPriceToEarnings, costOfEquity)
    );
    low = Math.min(...sensitivity);
    high = Math.max(...sensitivity);
    status = "supported";
  }

  return {
    modelVersion: "cyclical_normalized_earnings_shadow_v1",
    status,
    confidence: "low",
    requiredNormalizedEarningsGrowthPct: growthPct(required),
    requiredNormalizedEarningsGrowthLowPct: growthPct(low),
    requiredNormalizedEarningsGrowthHighPct: growthPct(high),
    costOfEquityPct: 9,
    normalizedEarnings,
    normalizedEarningsCurrency,
    normalizedEarningsYearCount: rows.length,
    normalizedPriceToEarnings,
    marketCap,
    businessShape,
    missing,
    warnings,
  };
}

/** Expectation level is valuation pressure alone; evidence is assessed separately. */
export function expectationLevel(forwardPE: number | null): ExpectationLevel {
  if (forwardPE === null || forwardPE <= 0) return "unknown";
  if (forwardPE <= 15) return "low";
  if (forwardPE <= 25) return "moderate";
  if (forwardPE <= 40) return "high";
  return "very_high";
}

function upgrade(support: EvidenceSupport): EvidenceSupport {
  if (support === "weak") return "mixed";
  if (support === "mixed") return "strong";
  return support;
}

function downgrade(support: EvidenceSupport): EvidenceSupport {
  if (support === "strong") return "mixed";
  if (support === "mixed") return "weak";
  return support;
}

/** Classify one snapshot's fundamentals. Missing inputs produce unknown, never zero. */
export function assessExpectations(
  fundamentals: Record<string, unknown> | null | undefined,
): ExpectationAssessment {
  const forwardPE = positive(fundamentals?.forwardPE);
  const epsGrowth = num(fundamentals?.nextYearEpsGrowthPct);
  const revenueGrowth = num(fundamentals?.nextYearRevenueGrowthPct);
  const revision = num(fundamentals?.epsRevision30dPct);
  const analysts = positive(fundamentals?.numberOfAnalystOpinions);
  const missing: string[] = [];
  if (forwardPE === null) missing.push("forward_pe");
  if (epsGrowth === null && revenueGrowth === null) missing.push("growth_estimates");
  if (analysts === null) missing.push("analyst_count");

  const level = expectationLevel(forwardPE);
  let support: EvidenceSupport = "unknown";
  if (analysts !== null && analysts < 3) {
    support = "unknown";
  } else if (epsGrowth !== null) {
    support = epsGrowth < 7 ? "weak" : epsGrowth <= 15 ? "mixed" : "strong";
  } else if (revenueGrowth !== null) {
    /* Revenue alone cannot validate earnings expectations; it caps support at mixed. */
    support = revenueGrowth >= 15 ? "mixed" : "weak";
  }
  if (support !== "unknown" && revision !== null) {
    if (revision >= 2) support = upgrade(support);
    else if (revision <= -2) support = downgrade(support);
  }

  if (level === "unknown" || support === "unknown") {
    return {
      expectationLevel: level,
      evidenceSupport: support,
      expectationGap: "unknown",
      expectationScore: null,
      inputs: {
        forwardPE,
        nextYearEpsGrowthPct: epsGrowth,
        nextYearRevenueGrowthPct: revenueGrowth,
        epsRevision30dPct: revision,
        numberOfAnalystOpinions: analysts,
      },
      missing,
    };
  }

  const pressure = { low: 0, moderate: 35, high: 70, very_high: 100 } as const;
  const evidence = { weak: 0, mixed: 50, strong: 100 } as const;
  const score = evidence[support] - pressure[level];
  const gap: ExpectationGap = score >= 35 ? "favorable" : score <= -35 ? "fragile" : "balanced";
  return {
    expectationLevel: level,
    evidenceSupport: support,
    expectationGap: gap,
    expectationScore: clamp(score, -100, 100),
    inputs: {
      forwardPE,
      nextYearEpsGrowthPct: epsGrowth,
      nextYearRevenueGrowthPct: revenueGrowth,
      epsRevision30dPct: revision,
      numberOfAnalystOpinions: analysts,
    },
    missing,
  };
}

/** Flat scalar payload fields for a research card — the review drawer can show them without decoding JSON. */
export function expectationPayload(
  fundamentals: Record<string, unknown> | null | undefined,
  evidenceSourceId?: string,
): Record<string, unknown> {
  const a = assessExpectations(fundamentals);
  const implied = assessReverseImplied(fundamentals);
  const bankImplied = assessBankImplied(fundamentals);
  const insurerImplied = assessInsurerImplied(fundamentals);
  const reitImplied = assessReitImplied(fundamentals);
  const cyclicalImplied = assessCyclicalImplied(fundamentals);
  const deepGap = assessDeepGap(fundamentals, implied);
  const evidenceAtoms = evidenceSourceId?.trim()
    ? buildExpectationEvidenceAtoms(
        (fundamentals ?? {}) as Partial<EquityExpectations>,
        evidenceSourceId,
      )
    : [];
  const impliedRange =
    implied.requiredOwnerCashFlowGrowthLowPct !== null &&
    implied.requiredOwnerCashFlowGrowthHighPct !== null
      ? `${implied.requiredOwnerCashFlowGrowthLowPct}%–${implied.requiredOwnerCashFlowGrowthHighPct}%`
      : null;
  const bankRange =
    bankImplied.requiredReturnOnEquityLowPct !== null &&
    bankImplied.requiredReturnOnEquityHighPct !== null
      ? `${bankImplied.requiredReturnOnEquityLowPct}%–${bankImplied.requiredReturnOnEquityHighPct}%`
      : null;
  const deepRange =
    deepGap.evidenceOwnerCashFlowGrowthLowPct !== null &&
    deepGap.evidenceOwnerCashFlowGrowthHighPct !== null
      ? `${deepGap.evidenceOwnerCashFlowGrowthLowPct}%–${deepGap.evidenceOwnerCashFlowGrowthHighPct}%`
      : null;
  const insurerRange =
    insurerImplied.requiredReturnOnEquityLowPct !== null &&
    insurerImplied.requiredReturnOnEquityHighPct !== null
      ? `${insurerImplied.requiredReturnOnEquityLowPct}%–${insurerImplied.requiredReturnOnEquityHighPct}%`
      : null;
  const reitRange =
    reitImplied.requiredDistributionGrowthLowPct !== null &&
    reitImplied.requiredDistributionGrowthHighPct !== null
      ? `${reitImplied.requiredDistributionGrowthLowPct}%–${reitImplied.requiredDistributionGrowthHighPct}%`
      : null;
  const cyclicalRange =
    cyclicalImplied.requiredNormalizedEarningsGrowthLowPct !== null &&
    cyclicalImplied.requiredNormalizedEarningsGrowthHighPct !== null
      ? `${cyclicalImplied.requiredNormalizedEarningsGrowthLowPct}%–${cyclicalImplied.requiredNormalizedEarningsGrowthHighPct}%`
      : null;
  const showBankImplied = bankImplied.businessShape === "bank";
  const showInsurerImplied = insurerImplied.businessShape === "insurer";
  const showReitImplied = reitImplied.businessShape === "reit";
  const showCyclicalImplied = cyclicalImplied.businessShape === "deep_cyclical";
  const showDeepGap = implied.businessShape === "operating_company";
  return {
    expectationLevel: a.expectationLevel,
    evidenceSupport: a.evidenceSupport,
    expectationGap: a.expectationGap,
    expectationScore: a.expectationScore,
    forwardPE: a.inputs.forwardPE,
    nextYearEpsGrowthPct: a.inputs.nextYearEpsGrowthPct,
    nextYearRevenueGrowthPct: a.inputs.nextYearRevenueGrowthPct,
    epsRevision30dPct: a.inputs.epsRevision30dPct,
    numberOfAnalystOpinions: a.inputs.numberOfAnalystOpinions,
    estimatesAsOf:
      typeof fundamentals?.estimatesAsOf === "string" ? fundamentals.estimatesAsOf : null,
    expectationsMissing: a.expectationGap === "unknown",
    impliedModelVersion: implied.modelVersion,
    impliedBusinessShape: implied.businessShape,
    impliedStatus: implied.status,
    impliedConfidence: implied.confidence,
    impliedRequiredCashFlowGrowthPct:
      implied.status === "cash_generative" ? implied.requiredOwnerCashFlowGrowthPct : null,
    impliedRequiredCashFlowGrowthRange: implied.status === "cash_generative" ? impliedRange : null,
    impliedRequiredCashFlowGrowthLowPct:
      implied.status === "cash_generative" ? implied.requiredOwnerCashFlowGrowthLowPct : null,
    impliedRequiredCashFlowGrowthHighPct:
      implied.status === "cash_generative" ? implied.requiredOwnerCashFlowGrowthHighPct : null,
    impliedHorizonYears: implied.status === "cash_generative" ? implied.horizonYears : null,
    impliedDiscountRatePct: implied.status === "cash_generative" ? implied.discountRatePct : null,
    impliedTerminalGrowthPct:
      implied.status === "cash_generative" ? implied.terminalGrowthPct : null,
    deepGapModelVersion: showDeepGap ? deepGap.modelVersion : null,
    deepGapStatus: showDeepGap ? deepGap.status : null,
    deepGapConfidence: showDeepGap ? deepGap.confidence : null,
    deepExpectationGap: showDeepGap ? deepGap.expectationGap : null,
    deepEvidenceOwnerCashFlowGrowthPct:
      showDeepGap && deepGap.status === "assessed" ? deepGap.evidenceOwnerCashFlowGrowthPct : null,
    deepEvidenceOwnerCashFlowGrowthRange:
      showDeepGap && deepGap.status === "assessed" ? deepRange : null,
    deepEvidenceOwnerCashFlowGrowthLowPct:
      showDeepGap && deepGap.status === "assessed" ? deepGap.evidenceOwnerCashFlowGrowthLowPct : null,
    deepEvidenceOwnerCashFlowGrowthHighPct:
      showDeepGap && deepGap.status === "assessed" ? deepGap.evidenceOwnerCashFlowGrowthHighPct : null,
    deepRequiredOwnerCashFlowGrowthPct:
      showDeepGap && deepGap.status === "assessed" ? deepGap.requiredOwnerCashFlowGrowthPct : null,
    deepDeltaPct: showDeepGap && deepGap.status === "assessed" ? deepGap.deltaPct : null,
    deepUncertaintyMarginPct:
      showDeepGap && deepGap.status === "assessed" ? deepGap.uncertaintyMarginPct : null,
    deepEvidenceInputCount: showDeepGap ? deepGap.evidenceInputCount : null,
    deepConversionInputCount: showDeepGap ? deepGap.conversionInputCount : null,
    deepConsensusRevenueGrowthPct:
      showDeepGap ? deepGap.evidenceInputs.nextYearConsensusRevenueGrowthPct : null,
    deepTrailingRevenueGrowthPct:
      showDeepGap ? deepGap.evidenceInputs.trailingRevenueGrowthPct : null,
    deepAnnualRevenueGrowthPct:
      showDeepGap ? deepGap.evidenceInputs.latestAnnualRevenueGrowthPct : null,
    deepFreeCashflowMarginPct:
      showDeepGap ? deepGap.evidenceInputs.freeCashflowMarginPct : null,
    deepOperatingMarginPct: showDeepGap ? deepGap.evidenceInputs.operatingMarginPct : null,
    deepProfitMarginPct: showDeepGap ? deepGap.evidenceInputs.profitMarginPct : null,
    deepCashConversionPct: showDeepGap ? deepGap.evidenceInputs.cashConversionPct : null,
    deepMarginDownsideScenarioPct:
      showDeepGap && deepGap.status === "assessed" ? deepGap.marginDownsideScenarioPct : null,
    deepCashConversionDownsideScenarioPct:
      showDeepGap && deepGap.status === "assessed" ? deepGap.cashConversionDownsideScenarioPct : null,
    deepEvidenceAsOf: showDeepGap ? deepGap.evidenceAsOf : null,
    deepGapAssumptions: showDeepGap ? deepGap.assumptions : null,
    bankImpliedModelVersion: showBankImplied ? bankImplied.modelVersion : null,
    bankImpliedStatus: showBankImplied ? bankImplied.status : null,
    bankImpliedConfidence: showBankImplied ? bankImplied.confidence : null,
    bankRequiredReturnOnEquityPct:
      showBankImplied && bankImplied.status === "supported"
        ? bankImplied.requiredReturnOnEquityPct
        : null,
    bankRequiredReturnOnEquityRange:
      showBankImplied && bankImplied.status === "supported" ? bankRange : null,
    bankRequiredReturnOnEquityLowPct:
      showBankImplied && bankImplied.status === "supported"
        ? bankImplied.requiredReturnOnEquityLowPct
        : null,
    bankRequiredReturnOnEquityHighPct:
      showBankImplied && bankImplied.status === "supported"
        ? bankImplied.requiredReturnOnEquityHighPct
        : null,
    bankCostOfEquityPct: showBankImplied ? bankImplied.costOfEquityPct : null,
    bankBookCompoundingGrowthPct: showBankImplied ? bankImplied.bookCompoundingGrowthPct : null,
    bankPriceToBook: showBankImplied ? bankImplied.priceToBook : null,
    bankCurrentReturnOnEquityPct: showBankImplied ? bankImplied.currentReturnOnEquityPct : null,
    bankBookValuePerShare: showBankImplied ? bankImplied.bookValuePerShare : null,
    bankBookValueCurrency: showBankImplied ? bankImplied.bookValueCurrency : null,
    bankBookValueAsOf: showBankImplied ? bankImplied.bookValueAsOf : null,
    insurerImpliedModelVersion: showInsurerImplied ? insurerImplied.modelVersion : null,
    insurerImpliedStatus: showInsurerImplied ? insurerImplied.status : null,
    insurerImpliedConfidence: showInsurerImplied ? insurerImplied.confidence : null,
    insurerRequiredReturnOnEquityPct:
      showInsurerImplied && insurerImplied.status === "supported"
        ? insurerImplied.requiredReturnOnEquityPct
        : null,
    insurerRequiredReturnOnEquityRange:
      showInsurerImplied && insurerImplied.status === "supported" ? insurerRange : null,
    insurerRequiredReturnOnEquityLowPct:
      showInsurerImplied && insurerImplied.status === "supported"
        ? insurerImplied.requiredReturnOnEquityLowPct
        : null,
    insurerRequiredReturnOnEquityHighPct:
      showInsurerImplied && insurerImplied.status === "supported"
        ? insurerImplied.requiredReturnOnEquityHighPct
        : null,
    insurerCostOfEquityPct: showInsurerImplied ? insurerImplied.costOfEquityPct : null,
    insurerBookCompoundingGrowthPct:
      showInsurerImplied ? insurerImplied.bookCompoundingGrowthPct : null,
    insurerPriceToBook: showInsurerImplied ? insurerImplied.priceToBook : null,
    insurerCurrentReturnOnEquityPct:
      showInsurerImplied ? insurerImplied.currentReturnOnEquityPct : null,
    insurerBookValuePerShare: showInsurerImplied ? insurerImplied.bookValuePerShare : null,
    insurerBookValueCurrency: showInsurerImplied ? insurerImplied.bookValueCurrency : null,
    insurerBookValueAsOf: showInsurerImplied ? insurerImplied.bookValueAsOf : null,
    reitImpliedModelVersion: showReitImplied ? reitImplied.modelVersion : null,
    reitImpliedStatus: showReitImplied ? reitImplied.status : null,
    reitImpliedConfidence: showReitImplied ? reitImplied.confidence : null,
    reitRequiredDistributionGrowthPct:
      showReitImplied && reitImplied.status === "supported"
        ? reitImplied.requiredDistributionGrowthPct
        : null,
    reitRequiredDistributionGrowthRange:
      showReitImplied && reitImplied.status === "supported" ? reitRange : null,
    reitRequiredDistributionGrowthLowPct:
      showReitImplied && reitImplied.status === "supported"
        ? reitImplied.requiredDistributionGrowthLowPct
        : null,
    reitRequiredDistributionGrowthHighPct:
      showReitImplied && reitImplied.status === "supported"
        ? reitImplied.requiredDistributionGrowthHighPct
        : null,
    reitCostOfEquityPct: showReitImplied ? reitImplied.costOfEquityPct : null,
    reitDividendYieldPct: showReitImplied ? reitImplied.dividendYieldPct : null,
    cyclicalImpliedModelVersion: showCyclicalImplied ? cyclicalImplied.modelVersion : null,
    cyclicalImpliedStatus: showCyclicalImplied ? cyclicalImplied.status : null,
    cyclicalImpliedConfidence: showCyclicalImplied ? cyclicalImplied.confidence : null,
    cyclicalRequiredNormalizedEarningsGrowthPct:
      showCyclicalImplied && cyclicalImplied.status === "supported"
        ? cyclicalImplied.requiredNormalizedEarningsGrowthPct
        : null,
    cyclicalRequiredNormalizedEarningsGrowthRange:
      showCyclicalImplied && cyclicalImplied.status === "supported" ? cyclicalRange : null,
    cyclicalRequiredNormalizedEarningsGrowthLowPct:
      showCyclicalImplied && cyclicalImplied.status === "supported"
        ? cyclicalImplied.requiredNormalizedEarningsGrowthLowPct
        : null,
    cyclicalRequiredNormalizedEarningsGrowthHighPct:
      showCyclicalImplied && cyclicalImplied.status === "supported"
        ? cyclicalImplied.requiredNormalizedEarningsGrowthHighPct
        : null,
    cyclicalCostOfEquityPct: showCyclicalImplied ? cyclicalImplied.costOfEquityPct : null,
    cyclicalNormalizedEarnings: showCyclicalImplied ? cyclicalImplied.normalizedEarnings : null,
    cyclicalNormalizedEarningsCurrency:
      showCyclicalImplied ? cyclicalImplied.normalizedEarningsCurrency : null,
    cyclicalNormalizedEarningsYearCount:
      showCyclicalImplied ? cyclicalImplied.normalizedEarningsYearCount : null,
    cyclicalNormalizedPriceToEarnings:
      showCyclicalImplied ? cyclicalImplied.normalizedPriceToEarnings : null,
    evidenceAtomsVersion: EVIDENCE_ATOMS_VERSION,
    evidenceAtomCount: evidenceAtoms.length,
    commensurateEvidenceAtomCount: evidenceAtoms.filter(isEvidenceAtomCommensurable).length,
    evidenceAtoms,
  };
}
