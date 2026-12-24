/**
 * Deep expectation-gap shadow. It compares the reverse-implied
 * owner-cash-flow requirement with a deliberately low-confidence evidence
 * range derived from revenue growth translated through explicit margin and
 * cash-conversion scenarios. The result is research-only — never a verdict,
 * probability, target, or call input.
 */
import type {
  ExpectationGap,
  ReverseImpliedAssessment,
} from "./expectations.ts";

export const DEEP_GAP_VERSION = "deep_gap_shadow_v2" as const;
export const DEEP_GAP_UNCERTAINTY_FLOOR_PCT = 5 as const;
export const DEEP_GAP_MIN_MARGIN_PCT = 3 as const;
export const DEEP_GAP_MAX_CASH_CONVERSION_PCT = 150 as const;

export type DeepGapStatus =
  | "assessed"
  | "insufficient_evidence"
  | "unsupported"
  | "unknown";
export type DeepGapConfidence = "low" | "medium" | "high";

export interface DeepGapEvidenceInputs {
  nextYearConsensusRevenueGrowthPct: number | null;
  trailingRevenueGrowthPct: number | null;
  latestAnnualRevenueGrowthPct: number | null;
  freeCashflowMarginPct: number | null;
  operatingMarginPct: number | null;
  profitMarginPct: number | null;
  latestAnnualProfitMarginPct: number | null;
  profitMarginVolatilityPct: number | null;
  cashConversionPct: number | null;
}

export interface DeepGapAssessment {
  modelVersion: typeof DEEP_GAP_VERSION;
  status: DeepGapStatus;
  confidence: DeepGapConfidence;
  expectationGap: ExpectationGap;
  /** Derived annual owner-cash-flow-growth evidence range over five years, percent. */
  evidenceOwnerCashFlowGrowthPct: number | null;
  evidenceOwnerCashFlowGrowthLowPct: number | null;
  evidenceOwnerCashFlowGrowthHighPct: number | null;
  requiredOwnerCashFlowGrowthPct: number | null;
  deltaPct: number | null;
  uncertaintyMarginPct: number | null;
  horizonYears: 5;
  evidenceInputCount: number;
  conversionInputCount: number;
  evidenceInputs: DeepGapEvidenceInputs;
  marginDownsideScenarioPct: number | null;
  cashConversionDownsideScenarioPct: number | null;
  evidenceAsOf: string | null;
  assumptions: string[];
  missing: string[];
  warnings: string[];
}

const finite = (v: unknown): v is number =>
  typeof v === "number" && Number.isFinite(v);
const num = (v: unknown): number | null => {
  const n = typeof v === "number" ? v : typeof v === "string" ? Number(v) : NaN;
  return Number.isFinite(n) ? n : null;
};
const round = (n: number, dp = 2) =>
  Number((n + Math.sign(n) * 1e-9).toFixed(dp));
const clamp = (n: number, lo: number, hi: number) =>
  Math.min(hi, Math.max(lo, n));

function median(values: number[]): number | null {
  if (!values.length) return null;
  const sorted = [...values].sort((a, b) => a - b);
  const middle = Math.floor(sorted.length / 2);
  return sorted.length % 2 === 1
    ? sorted[middle]
    : (sorted[middle - 1] + sorted[middle]) / 2;
}

function annualRows(rows: unknown): Record<string, unknown>[] {
  if (!Array.isArray(rows)) return [];
  return rows
    .filter((row): row is Record<string, unknown> =>
      row !== null && typeof row === "object"
    )
    .filter((row) => finite(row.year))
    .sort((a, b) => (b.year as number) - (a.year as number));
}

function latestAnnualRevenueGrowthPct(
  rows: unknown,
): number | null {
  const annual = annualRows(rows);
  for (let i = 0; i + 1 < annual.length; i++) {
    const latest = annual[i];
    const previous = annual[i + 1];
    if ((latest.year as number) - (previous.year as number) !== 1) continue;
    const latestRevenue = num(latest.revenue);
    const previousRevenue = num(previous.revenue);
    if (
      latestRevenue !== null && previousRevenue !== null && latestRevenue > 0 &&
      previousRevenue > 0
    ) {
      return round((latestRevenue / previousRevenue - 1) * 100);
    }
    break;
  }
  return null;
}

function annualProfitMarginInputs(rows: unknown): {
  latestAnnualProfitMarginPct: number | null;
  profitMarginVolatilityPct: number | null;
} {
  const margins = annualRows(rows)
    .map((row) => num(row.profitMarginPct))
    .filter((value): value is number => value !== null)
    .slice(0, 4);
  if (!margins.length) {
    return {
      latestAnnualProfitMarginPct: null,
      profitMarginVolatilityPct: null,
    };
  }
  return {
    latestAnnualProfitMarginPct: margins[0],
    profitMarginVolatilityPct: margins.length >= 2
      ? round(Math.max(...margins) - Math.min(...margins))
      : null,
  };
}

/** Dated public inputs for translating revenue growth into an explicit,
    still-un-calibrated owner-cash-flow scenario range. */
export function ownerCashFlowEvidenceInputs(
  fundamentals: Record<string, unknown> | null | undefined,
): DeepGapEvidenceInputs {
  const annualMargins = annualProfitMarginInputs(
    fundamentals?.annualFinancials,
  );
  const freeCashflow = num(fundamentals?.freeCashflow);
  const operatingCashflow = num(fundamentals?.operatingCashflow);
  const totalRevenue = num(fundamentals?.totalRevenue);
  const directFreeCashflowMargin = num(fundamentals?.freeCashflowMarginPct);
  const freeCashflowMarginPct = directFreeCashflowMargin ??
    (freeCashflow !== null && totalRevenue !== null && totalRevenue > 0
      ? round((freeCashflow / totalRevenue) * 100)
      : null);
  const cashConversionPct =
    freeCashflow !== null && operatingCashflow !== null &&
      freeCashflow > 0 && operatingCashflow > 0
      ? round((freeCashflow / operatingCashflow) * 100)
      : null;
  return {
    nextYearConsensusRevenueGrowthPct: num(
      fundamentals?.nextYearRevenueGrowthPct,
    ),
    trailingRevenueGrowthPct: num(fundamentals?.revenueGrowthTTMPct),
    latestAnnualRevenueGrowthPct: latestAnnualRevenueGrowthPct(
      fundamentals?.annualFinancials,
    ),
    freeCashflowMarginPct,
    operatingMarginPct: num(fundamentals?.operatingMarginPct),
    profitMarginPct: num(fundamentals?.profitMarginPct),
    latestAnnualProfitMarginPct: annualMargins.latestAnnualProfitMarginPct,
    profitMarginVolatilityPct: annualMargins.profitMarginVolatilityPct,
    cashConversionPct,
  };
}

function revenueInputValues(inputs: DeepGapEvidenceInputs): number[] {
  return [
    inputs.nextYearConsensusRevenueGrowthPct,
    inputs.trailingRevenueGrowthPct,
    inputs.latestAnnualRevenueGrowthPct,
  ].filter((value): value is number =>
    value !== null && Number.isFinite(value)
  );
}

function roundedEvidenceInputs(
  inputs: DeepGapEvidenceInputs,
): DeepGapEvidenceInputs {
  const roundInput = (value: number | null) =>
    value === null ? null : round(value, 1);
  return {
    nextYearConsensusRevenueGrowthPct: roundInput(
      inputs.nextYearConsensusRevenueGrowthPct,
    ),
    trailingRevenueGrowthPct: roundInput(inputs.trailingRevenueGrowthPct),
    latestAnnualRevenueGrowthPct: roundInput(
      inputs.latestAnnualRevenueGrowthPct,
    ),
    freeCashflowMarginPct: roundInput(inputs.freeCashflowMarginPct),
    operatingMarginPct: roundInput(inputs.operatingMarginPct),
    profitMarginPct: roundInput(inputs.profitMarginPct),
    latestAnnualProfitMarginPct: roundInput(inputs.latestAnnualProfitMarginPct),
    profitMarginVolatilityPct: roundInput(inputs.profitMarginVolatilityPct),
    cashConversionPct: roundInput(inputs.cashConversionPct),
  };
}

function marginEvidencePct(inputs: DeepGapEvidenceInputs): number | null {
  return inputs.profitMarginPct ?? inputs.operatingMarginPct ??
    inputs.latestAnnualProfitMarginPct;
}

function conversionInputValues(inputs: DeepGapEvidenceInputs): number[] {
  return [
    inputs.freeCashflowMarginPct,
    marginEvidencePct(inputs),
    inputs.cashConversionPct,
  ].filter((value): value is number => value !== null);
}

function validCashConversion(inputs: DeepGapEvidenceInputs): boolean {
  return inputs.cashConversionPct !== null &&
    inputs.cashConversionPct > 0 &&
    inputs.cashConversionPct <= DEEP_GAP_MAX_CASH_CONVERSION_PCT;
}

function marginDownsideScenarioPct(inputs: DeepGapEvidenceInputs): number {
  const margin = marginEvidencePct(inputs);
  const volatility = inputs.profitMarginVolatilityPct;
  const base = volatility === null ? 15 : clamp(8 + volatility / 2, 8, 20);
  return round(margin !== null && margin <= 0 ? Math.max(base, 15) : base, 1);
}

function cashConversionDownsideScenarioPct(
  inputs: DeepGapEvidenceInputs,
): number {
  const conversion = inputs.cashConversionPct;
  if (conversion === null) return 15;
  if (conversion >= 80) return 5;
  if (conversion >= 50) return 10;
  return 15;
}

/** Convert one-year revenue growth into annual owner-cash-flow growth when a
    cumulative five-year margin/conversion ratio changes linearly in scenario
    terms. A ratio of 1 means stable economics, not improvement. */
function convertRevenueGrowthScenario(
  revenueGrowthPct: number,
  marginRatio: number,
  cashConversionRatio: number,
): number {
  const ratio = marginRatio * cashConversionRatio;
  return ((1 + revenueGrowthPct / 100) * ratio ** (1 / 5) - 1) * 100;
}

/**
 * Compare a derived evidence range with the reverse-implied requirement.
 * Revenue remains indirect evidence, but v2 makes the conversion economics
 * explicit: the base/strong case assumes stable margins and cash conversion,
 * while the cautious case applies bounded compression over five years. EPS,
 * margin and cash-conversion atoms never enter as direct owner-cash-flow
 * substitutes; margin and conversion only determine scenario uncertainty.
 */
export function assessDeepGap(
  fundamentals: Record<string, unknown> | null | undefined,
  implied: ReverseImpliedAssessment,
): DeepGapAssessment {
  const assumptions = [
    "revenue_growth_translated_through_margin_and_cash_conversion_scenarios",
    "base_margin_and_cash_conversion_assumed_stable",
    "cautious_margin_and_conversion_compression_over_five_years",
    "one_year_growth_extrapolated_to_five_years",
    "minimum_uncertainty_half_width_5pp",
  ];
  const warnings = [
    "scenario_range_not_direct_owner_cash_flow_evidence",
    "uncalibrated_margin_and_conversion_stress_assumptions",
  ];
  const missing: string[] = [];
  const evidenceInputs = ownerCashFlowEvidenceInputs(fundamentals);
  const inputs = revenueInputValues(evidenceInputs);
  const roundedInputs = roundedEvidenceInputs(evidenceInputs);
  const conversionInputs = conversionInputValues(evidenceInputs);
  const marginEvidence = marginEvidencePct(evidenceInputs);
  if (!inputs.length) missing.push("revenue_growth_evidence");
  if (marginEvidence === null) missing.push("margin_evidence");
  if (!validCashConversion(roundedInputs)) {
    missing.push("cash_conversion_evidence");
  }
  if (inputs.length === 1) warnings.push("single_revenue_growth_input");
  if (evidenceInputs.profitMarginVolatilityPct === null) {
    warnings.push("margin_history_missing");
  }
  if (
    roundedInputs.cashConversionPct !== null &&
    roundedInputs.cashConversionPct < 50
  ) {
    warnings.push("low_cash_conversion");
  }
  if (
    roundedInputs.cashConversionPct !== null &&
    roundedInputs.cashConversionPct > DEEP_GAP_MAX_CASH_CONVERSION_PCT
  ) {
    warnings.push("cash_conversion_outside_sanity_envelope");
  }
  if (num(fundamentals?.operatingCashflow) === null) {
    warnings.push("missing_operating_cash_flow");
  }
  if (num(fundamentals?.freeCashflow) === null) {
    warnings.push("missing_free_cash_flow");
  }

  const downsideMargin = marginDownsideScenarioPct(roundedInputs);
  const downsideConversion = cashConversionDownsideScenarioPct(roundedInputs);
  if (
    !inputs.length || marginEvidence === null ||
    !validCashConversion(roundedInputs) || implied.status !== "cash_generative"
  ) {
    const status: DeepGapStatus = (!inputs.length || marginEvidence === null ||
        !validCashConversion(roundedInputs)) &&
        implied.status === "cash_generative"
      ? "insufficient_evidence"
      : implied.status === "unsupported"
      ? "unsupported"
      : "unknown";
    return {
      modelVersion: DEEP_GAP_VERSION,
      status,
      confidence: "low",
      expectationGap: "unknown",
      evidenceOwnerCashFlowGrowthPct: null,
      evidenceOwnerCashFlowGrowthLowPct: null,
      evidenceOwnerCashFlowGrowthHighPct: null,
      requiredOwnerCashFlowGrowthPct: implied.requiredOwnerCashFlowGrowthPct,
      deltaPct: null,
      uncertaintyMarginPct: null,
      horizonYears: 5,
      evidenceInputCount: inputs.length,
      conversionInputCount: conversionInputs.length,
      evidenceInputs: roundedInputs,
      marginDownsideScenarioPct: downsideMargin,
      cashConversionDownsideScenarioPct: downsideConversion,
      evidenceAsOf: typeof fundamentals?.estimatesAsOf === "string"
        ? fundamentals.estimatesAsOf
        : null,
      assumptions,
      missing,
      warnings,
    };
  }

  const base = median(inputs);
  const spread = Math.max(...inputs) - Math.min(...inputs);
  const halfWidth = Math.max(DEEP_GAP_UNCERTAINTY_FLOOR_PCT, spread / 2);
  const revenueLow = clamp((base ?? 0) - halfWidth, -80, 150);
  const revenueHigh = clamp((base ?? 0) + halfWidth, -80, 150);
  const marginLowRatio = Math.max(0.5, 1 - downsideMargin / 100);
  const conversionLowRatio = Math.max(0.5, 1 - downsideConversion / 100);
  const low = clamp(
    convertRevenueGrowthScenario(
      revenueLow,
      marginLowRatio,
      conversionLowRatio,
    ),
    -80,
    150,
  );
  const high = clamp(convertRevenueGrowthScenario(revenueHigh, 1, 1), -80, 150);
  const required = implied.requiredOwnerCashFlowGrowthPct;
  const requiredLow = implied.requiredOwnerCashFlowGrowthLowPct;
  const requiredHigh = implied.requiredOwnerCashFlowGrowthHighPct;
  const impliedWidth = requiredLow !== null && requiredHigh !== null
    ? round(requiredHigh - requiredLow, 1)
    : 0;
  const evidenceWidth = round(high - low, 1);
  const uncertaintyMargin = Math.max(
    DEEP_GAP_MIN_MARGIN_PCT,
    (impliedWidth + evidenceWidth) / 2,
  );
  const delta = base !== null && required !== null ? base - required : null;
  const expectationGap: ExpectationGap = delta === null
    ? "unknown"
    : delta >= uncertaintyMargin
    ? "favorable"
    : delta <= -uncertaintyMargin
    ? "fragile"
    : "balanced";

  return {
    modelVersion: DEEP_GAP_VERSION,
    status: "assessed",
    confidence: "low",
    expectationGap,
    evidenceOwnerCashFlowGrowthPct: base === null ? null : round(base, 1),
    evidenceOwnerCashFlowGrowthLowPct: round(low, 1),
    evidenceOwnerCashFlowGrowthHighPct: round(high, 1),
    requiredOwnerCashFlowGrowthPct: required,
    deltaPct: delta === null ? null : round(delta, 1),
    uncertaintyMarginPct: round(uncertaintyMargin, 1),
    horizonYears: 5,
    evidenceInputCount: inputs.length,
    conversionInputCount: conversionInputs.length,
    evidenceInputs: roundedInputs,
    marginDownsideScenarioPct: downsideMargin,
    cashConversionDownsideScenarioPct: downsideConversion,
    evidenceAsOf: typeof fundamentals?.estimatesAsOf === "string"
      ? fundamentals.estimatesAsOf
      : null,
    assumptions,
    missing,
    warnings,
  };
}
