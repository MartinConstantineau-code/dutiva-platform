/**
 * First deep expectation-gap shadow. It compares the reverse-implied
 * owner-cash-flow requirement with a deliberately low-confidence evidence
 * range derived from explicit revenue-growth inputs. Revenue is only a proxy:
 * the conversion assumes stable margin and cash conversion, and the result is
 * research-only — never a verdict, probability, target, or call input.
 */
import type {
  ExpectationGap,
  ReverseImpliedAssessment,
} from "./expectations.ts";

export const DEEP_GAP_VERSION = "deep_gap_shadow_v1" as const;
export const DEEP_GAP_UNCERTAINTY_FLOOR_PCT = 5 as const;
export const DEEP_GAP_MIN_MARGIN_PCT = 3 as const;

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
  evidenceInputs: DeepGapEvidenceInputs;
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

function latestAnnualRevenueGrowthPct(
  rows: unknown,
): number | null {
  if (!Array.isArray(rows)) return null;
  const annual = rows
    .filter((row): row is Record<string, unknown> =>
      row !== null && typeof row === "object"
    )
    .filter((row) => finite(row.year))
    .sort((a, b) => (b.year as number) - (a.year as number));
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

/** Revenue-growth inputs that can be cautiously converted only under the
    visible stable-margin/stable-cash-conversion proxy assumption. */
export function ownerCashFlowProxyGrowthInputs(
  fundamentals: Record<string, unknown> | null | undefined,
): DeepGapEvidenceInputs {
  return {
    nextYearConsensusRevenueGrowthPct: num(
      fundamentals?.nextYearRevenueGrowthPct,
    ),
    trailingRevenueGrowthPct: num(fundamentals?.revenueGrowthTTMPct),
    latestAnnualRevenueGrowthPct: latestAnnualRevenueGrowthPct(
      fundamentals?.annualFinancials,
    ),
  };
}

function proxyInputValues(inputs: DeepGapEvidenceInputs): number[] {
  return [
    inputs.nextYearConsensusRevenueGrowthPct,
    inputs.trailingRevenueGrowthPct,
    inputs.latestAnnualRevenueGrowthPct,
  ].filter((value): value is number =>
    value !== null && Number.isFinite(value)
  );
}

function roundedProxyInputs(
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
  };
}

/**
 * Compare a derived evidence range with the reverse-implied requirement.
 * The conversion is intentionally conservative and explicit: revenue-growth
 * inputs are proxies for owner-cash-flow growth only if margins and cash
 * conversion roughly persist, and one-year evidence is extrapolated over the
 * same five-year horizon. EPS, margin and cash-conversion atoms remain context
 * and never enter this numeric range as substitutes.
 */
export function assessDeepGap(
  fundamentals: Record<string, unknown> | null | undefined,
  implied: ReverseImpliedAssessment,
): DeepGapAssessment {
  const assumptions = [
    "revenue_growth_proxy_for_owner_cash_flow",
    "current_margin_and_cash_conversion_assumed_stable",
    "one_year_growth_extrapolated_to_five_years",
    "minimum_uncertainty_half_width_5pp",
  ];
  const warnings = [
    "derived_range_not_direct_owner_cash_flow_evidence",
    "uncalibrated_conversion_assumptions",
  ];
  const missing: string[] = [];
  const evidenceInputs = ownerCashFlowProxyGrowthInputs(fundamentals);
  const inputs = proxyInputValues(evidenceInputs);
  const roundedInputs = roundedProxyInputs(evidenceInputs);
  if (!inputs.length) missing.push("revenue_growth_evidence");
  if (inputs.length === 1) warnings.push("single_revenue_growth_input");
  if (num(fundamentals?.operatingCashflow) === null) {
    warnings.push("missing_operating_cash_flow");
  }
  if (num(fundamentals?.freeCashflow) === null) {
    warnings.push("missing_free_cash_flow");
  }
  if (!inputs.length || implied.status !== "cash_generative") {
    const status: DeepGapStatus =
      !inputs.length && implied.status === "cash_generative"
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
      evidenceInputs: roundedInputs,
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
  const low = clamp((base ?? 0) - halfWidth, -80, 150);
  const high = clamp((base ?? 0) + halfWidth, -80, 150);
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
    evidenceInputs: roundedInputs,
    evidenceAsOf: typeof fundamentals?.estimatesAsOf === "string"
      ? fundamentals.estimatesAsOf
      : null,
    assumptions,
    missing,
    warnings,
  };
}
