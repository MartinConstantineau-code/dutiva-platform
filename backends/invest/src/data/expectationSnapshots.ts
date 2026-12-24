/**
 * Versioned expectation snapshots and research-only calibration outcomes.
 * The rows are shared market research data: no holder thesis, position,
 * account, or note may be added here. Snapshot writes are append-only by
 * (asset class, symbol, estimate date, model version); calibration measures
 * later prices against those frozen inputs and never changes a call gate.
 */
import {
  assessBankImplied,
  assessCyclicalImplied,
  assessExpectations,
  assessInsurerImplied,
  assessReitImplied,
  assessReverseImplied,
  type EquityExpectations,
} from "./expectations.ts";
import { assessDeepGap } from "./deepGap.ts";
import {
  buildExpectationEvidenceAtoms,
  EVIDENCE_ATOMS_VERSION,
  isEvidenceAtomCommensurable,
} from "./evidenceAtoms.ts";

export const EXPECTATION_SNAPSHOT_VERSION = "expectation_research_v1" as const;
export const EXPECTATION_CALIBRATION_BENCHMARK = "XEQT.TO" as const;
export const EXPECTATION_CALIBRATION_CURRENCY = "CAD" as const;
export const EXPECTATION_OUTCOME_HORIZONS = [1, 3, 6, 12] as const;

const HORIZON_DAYS: Record<number, number> = { 1: 30, 3: 91, 6: 182, 12: 365 };

const positive = (v: unknown): number | null => {
  const n = typeof v === "number" ? v : typeof v === "string" ? Number(v) : NaN;
  return Number.isFinite(n) && n > 0 ? n : null;
};

const pct = (now: number, then: number) => ((now - then) / then) * 100;

function jsonCopy<T>(value: T): T {
  return JSON.parse(JSON.stringify(value)) as T;
}

/* The snapshot input object is a whitelist, not a copy of the whole
   fundamentals JSONB blob. Feed rows can inherit arbitrary prior keys when a
   manual row exists for the same symbol; only scrape-owned market inputs may
   enter this shared research table. */
const FUNDAMENTAL_INPUT_KEYS = [
  "forwardPE",
  "trailingPE",
  "dividendYield",
  "marketCap",
  "currency",
  "quoteCurrency",
  "quoteType",
  "sector",
  "industry",
  "targetMeanPrice",
  "numberOfAnalystOpinions",
  "nextYearEpsGrowthPct",
  "nextYearRevenueGrowthPct",
  "epsRevision30dPct",
  "nextYearEpsAvg",
  "nextYearEpsLow",
  "nextYearEpsHigh",
  "nextYearEpsAnalystCount",
  "nextYearRevenueAvg",
  "nextYearRevenueLow",
  "nextYearRevenueHigh",
  "nextYearRevenueAnalystCount",
  "epsRevision60dPct",
  "epsRevision90dPct",
  "epsRevisionUp7dCount",
  "epsRevisionDown7dCount",
  "epsRevisionUp30dCount",
  "epsRevisionDown30dCount",
  "epsRevisionDown90dCount",
  "earningsCurrency",
  "revenueCurrency",
  "freeCashflow",
  "operatingCashflow",
  "totalCash",
  "totalDebt",
  "totalRevenue",
  "ebitda",
  "grossMarginPct",
  "operatingMarginPct",
  "profitMarginPct",
  "returnOnAssetsPct",
  "returnOnEquityPct",
  "revenueGrowthTTMPct",
  "earningsGrowthTTMPct",
  "freeCashflowMarginPct",
  "bookValuePerShare",
  "priceToBook",
  "bookValueAsOf",
  "financialCurrency",
  "annualFinancials",
  "quarterlyEarningsSurprises",
  "expectationsInputVersion",
  "estimatesAsOf",
  "estimatesSource",
] as const;

function expectationInputs(
  fundamentals: Record<string, unknown>,
): Record<string, unknown> {
  const out: Record<string, unknown> = {};
  for (const key of FUNDAMENTAL_INPUT_KEYS) {
    if (fundamentals[key] !== undefined) out[key] = jsonCopy(fundamentals[key]);
  }
  return out;
}

export interface ExpectationSnapshotDbRow {
  asset_class: string;
  symbol: string;
  as_of: string;
  model_version: string;
  inputs: Record<string, unknown>;
  implied: Record<string, unknown>;
  evidence: Record<string, unknown>;
  assessment: Record<string, unknown>;
}

/** Shape one reproducible research snapshot, or null when the dated input
    snapshot is absent or too malformed to interpret later. */
export function expectationSnapshotRow(args: {
  assetClass: string;
  symbol: string;
  quotePrice: unknown;
  quotePriceAsOf: string;
  fundamentals: Record<string, unknown> | null | undefined;
  now?: Date;
}): ExpectationSnapshotDbRow | null {
  const now = args.now ?? new Date();
  const symbol = args.symbol.trim().toUpperCase();
  const price = positive(args.quotePrice);
  const fundamentals = args.fundamentals;
  if (
    args.assetClass !== "equity" ||
    !symbol ||
    price === null ||
    !fundamentals ||
    typeof fundamentals !== "object" ||
    fundamentals.expectationsInputVersion !== "deep_inputs_v2" ||
    typeof fundamentals.estimatesAsOf !== "string"
  ) {
    return null;
  }
  const estimateMs = Date.parse(fundamentals.estimatesAsOf);
  if (!Number.isFinite(estimateMs) || estimateMs > now.getTime() + 5 * 60_000) {
    return null;
  }
  const asOf = new Date(estimateMs).toISOString().slice(0, 10);
  const shallow = assessExpectations(fundamentals);
  const implied = assessReverseImplied(fundamentals);
  const bankImplied = assessBankImplied(fundamentals);
  const insurerImplied = assessInsurerImplied(fundamentals);
  const reitImplied = assessReitImplied(fundamentals);
  const cyclicalImplied = assessCyclicalImplied(fundamentals);
  const deepGap = assessDeepGap(fundamentals, implied);
  const sourceId = `expectations:${symbol}`;
  const atoms = buildExpectationEvidenceAtoms(
    fundamentals as Partial<EquityExpectations>,
    sourceId,
  );
  const inputs = {
    ...expectationInputs(fundamentals),
    quotePrice: price,
    quotePriceAsOf: args.quotePriceAsOf,
    calibrationBenchmark: EXPECTATION_CALIBRATION_BENCHMARK,
  };
  return {
    asset_class: args.assetClass,
    symbol,
    as_of: asOf,
    model_version: EXPECTATION_SNAPSHOT_VERSION,
    inputs,
    implied: {
      ...(jsonCopy(implied) as unknown as Record<string, unknown>),
      bankResidualIncome: jsonCopy(bankImplied),
      insurerResidualIncome: jsonCopy(insurerImplied),
      reitDistribution: jsonCopy(reitImplied),
      cyclicalNormalizedEarnings: jsonCopy(cyclicalImplied),
    },
    evidence: {
      version: EVIDENCE_ATOMS_VERSION,
      sourceIds: [sourceId],
      atoms: jsonCopy(atoms),
      commensurateCount: atoms.filter(isEvidenceAtomCommensurable).length,
    },
    assessment: {
      snapshotVersion: EXPECTATION_SNAPSHOT_VERSION,
      shallow: jsonCopy(shallow),
      deepGap: jsonCopy(deepGap),
      confidence: implied.confidence,
      calibration: {
        benchmarkSymbol: EXPECTATION_CALIBRATION_BENCHMARK,
        horizonsMonths: [...EXPECTATION_OUTCOME_HORIZONS],
        activation: "research_only",
      },
    },
  };
}

export function expectationHorizonDue(
  asOf: string,
  horizonMonths: number,
  now = new Date(),
) {
  const start = Date.parse(`${asOf}T00:00:00Z`);
  const days = HORIZON_DAYS[horizonMonths];
  return Number.isFinite(start) && typeof days === "number"
    ? now.getTime() - start >= days * 86_400_000
    : false;
}

export interface ExpectationOutcomeDbRow {
  asset_class: string;
  symbol: string;
  as_of: string;
  model_version: string;
  horizon_months: number;
  expectation_gap: string;
  implied_status: string;
  confidence: string;
  benchmark_symbol: string;
  issued_mark: number;
  closing_mark: number;
  benchmark_issued_mark: number | null;
  benchmark_closing_mark: number | null;
  symbol_currency: string | null;
  benchmark_currency: string | null;
  fx_issued_rate: number | null;
  fx_closing_rate: number | null;
  symbol_return_pct: number | null;
  benchmark_return_pct: number | null;
  excess_vs_benchmark_pct: number | null;
  fx_adjusted_symbol_return_pct: number | null;
  fx_adjusted_excess_vs_benchmark_pct: number | null;
  measured_at: string;
}

/** Measure raw and CAD-normalized symbol returns plus benchmark returns from
    a frozen snapshot. The gap is a bucket label, not a directional trade:
    favorable and fragile outcomes keep the same return units so calibration
    can test monotonicity. Missing dated FX inputs leave normalized fields
    empty; a current spot rate is never substituted for history. */
export function expectationOutcomeRow(args: {
  snapshot: Pick<
    ExpectationSnapshotDbRow,
    | "asset_class"
    | "symbol"
    | "as_of"
    | "model_version"
    | "inputs"
    | "implied"
    | "assessment"
  >;
  horizonMonths: number;
  closingMark: unknown;
  benchmarkIssuedMark: unknown;
  benchmarkClosingMark: unknown;
  fxIssuedRate?: unknown;
  fxClosingRate?: unknown;
  now?: Date;
}): ExpectationOutcomeDbRow | null {
  if (
    !EXPECTATION_OUTCOME_HORIZONS.includes(args.horizonMonths as 1 | 3 | 6 | 12)
  ) return null;
  const issued = positive(args.snapshot.inputs.quotePrice);
  const closing = positive(args.closingMark);
  if (issued === null || closing === null) return null;
  const benchmarkIssued = positive(args.benchmarkIssuedMark);
  const benchmarkClosing = positive(args.benchmarkClosingMark);
  const symbolReturn = pct(closing, issued);
  const benchmarkReturn = benchmarkIssued !== null && benchmarkClosing !== null
    ? pct(benchmarkClosing, benchmarkIssued)
    : null;
  const rawCurrency = args.snapshot.inputs.quoteCurrency ??
    args.snapshot.inputs.currency;
  const currencyText = typeof rawCurrency === "string"
    ? rawCurrency.trim().toUpperCase()
    : "";
  const symbolCurrency = /^[A-Z]{3}$/.test(currencyText) ? currencyText : null;
  const fxIssued = positive(args.fxIssuedRate);
  const fxClosing = positive(args.fxClosingRate);
  const fxAdjustedSymbolReturn = symbolCurrency === null
    ? null
    : symbolCurrency === EXPECTATION_CALIBRATION_CURRENCY
    ? symbolReturn
    : fxIssued !== null && fxClosing !== null
    ? pct(closing * fxClosing, issued * fxIssued)
    : null;
  const shallow = args.snapshot.assessment.shallow &&
      typeof args.snapshot.assessment.shallow === "object"
    ? (args.snapshot.assessment.shallow as Record<string, unknown>)
    : {};
  const gap = typeof shallow.expectationGap === "string"
    ? shallow.expectationGap
    : "unknown";
  const status = typeof args.snapshot.implied.status === "string"
    ? String(args.snapshot.implied.status)
    : "unknown";
  const confidence = typeof args.snapshot.implied.confidence === "string"
    ? String(args.snapshot.implied.confidence)
    : "low";
  if (
    !["favorable", "balanced", "fragile", "unknown"].includes(gap) ||
    !["cash_generative", "unsupported", "unknown"].includes(status) ||
    !["low", "medium", "high"].includes(confidence)
  ) {
    return null;
  }
  return {
    asset_class: args.snapshot.asset_class,
    symbol: args.snapshot.symbol,
    as_of: args.snapshot.as_of,
    model_version: args.snapshot.model_version,
    horizon_months: args.horizonMonths,
    expectation_gap: gap,
    implied_status: status,
    confidence,
    benchmark_symbol: EXPECTATION_CALIBRATION_BENCHMARK,
    issued_mark: issued,
    closing_mark: closing,
    benchmark_issued_mark: benchmarkIssued,
    benchmark_closing_mark: benchmarkClosing,
    symbol_currency: symbolCurrency,
    benchmark_currency: EXPECTATION_CALIBRATION_CURRENCY,
    fx_issued_rate: symbolCurrency === EXPECTATION_CALIBRATION_CURRENCY
      ? 1
      : fxIssued,
    fx_closing_rate: symbolCurrency === EXPECTATION_CALIBRATION_CURRENCY
      ? 1
      : fxClosing,
    symbol_return_pct: symbolReturn,
    benchmark_return_pct: benchmarkReturn,
    excess_vs_benchmark_pct: benchmarkReturn === null
      ? null
      : symbolReturn - benchmarkReturn,
    fx_adjusted_symbol_return_pct: fxAdjustedSymbolReturn,
    fx_adjusted_excess_vs_benchmark_pct:
      benchmarkReturn === null || fxAdjustedSymbolReturn === null
        ? null
        : fxAdjustedSymbolReturn - benchmarkReturn,
    measured_at: (args.now ?? new Date()).toISOString(),
  };
}

export interface ExpectationCalibrationBucket {
  horizonMonths: number;
  expectationGap: string;
  confidence: string;
  count: number;
  benchmarkedCount: number;
  meanSymbolReturnPct: number | null;
  meanBenchmarkReturnPct: number | null;
  meanExcessVsBenchmarkPct: number | null;
  fxAdjustedCount: number;
  meanFxAdjustedSymbolReturnPct: number | null;
  meanFxAdjustedExcessVsBenchmarkPct: number | null;
}

const meanOrNull = (xs: number[]): number | null =>
  xs.length
    ? Number((xs.reduce((a, b) => a + b, 0) / xs.length).toFixed(2))
    : null;

/** Aggregate research-only outcomes into deterministic calibration buckets.
    This is a measurement report, not an activation rule: low-count or
    low-confidence buckets must not tighten gates. */
export function summarizeExpectationOutcomes(
  rows: Pick<
    ExpectationOutcomeDbRow,
    | "horizon_months"
    | "expectation_gap"
    | "confidence"
    | "symbol_return_pct"
    | "benchmark_return_pct"
    | "excess_vs_benchmark_pct"
    | "fx_adjusted_symbol_return_pct"
    | "fx_adjusted_excess_vs_benchmark_pct"
  >[],
): ExpectationCalibrationBucket[] {
  const groups = new Map<string, typeof rows>();
  for (const row of rows) {
    const key =
      `${row.horizon_months}:${row.expectation_gap}:${row.confidence}`;
    groups.set(key, [...(groups.get(key) ?? []), row]);
  }
  return [...groups.entries()].map(([key, group]) => {
    const [horizon, gap, confidence] = key.split(":");
    const benchmarked = group.filter((row) =>
      row.excess_vs_benchmark_pct !== null
    );
    const fxAdjusted = group.filter((row) =>
      row.fx_adjusted_excess_vs_benchmark_pct !== null
    );
    return {
      horizonMonths: Number(horizon),
      expectationGap: gap,
      confidence,
      count: group.length,
      benchmarkedCount: benchmarked.length,
      meanSymbolReturnPct: meanOrNull(
        group.flatMap((row) =>
          typeof row.symbol_return_pct === "number"
            ? [row.symbol_return_pct]
            : []
        ),
      ),
      meanBenchmarkReturnPct: meanOrNull(
        benchmarked.flatMap((row) =>
          typeof row.benchmark_return_pct === "number"
            ? [row.benchmark_return_pct]
            : []
        ),
      ),
      meanExcessVsBenchmarkPct: meanOrNull(
        benchmarked.flatMap((row) =>
          typeof row.excess_vs_benchmark_pct === "number"
            ? [row.excess_vs_benchmark_pct]
            : []
        ),
      ),
      fxAdjustedCount: fxAdjusted.length,
      meanFxAdjustedSymbolReturnPct: meanOrNull(
        fxAdjusted.flatMap((row) =>
          typeof row.fx_adjusted_symbol_return_pct === "number"
            ? [row.fx_adjusted_symbol_return_pct]
            : []
        ),
      ),
      meanFxAdjustedExcessVsBenchmarkPct: meanOrNull(
        fxAdjusted.flatMap((row) =>
          typeof row.fx_adjusted_excess_vs_benchmark_pct === "number"
            ? [row.fx_adjusted_excess_vs_benchmark_pct]
            : []
        ),
      ),
    };
  }).sort((a, b) =>
    a.horizonMonths - b.horizonMonths ||
    a.expectationGap.localeCompare(b.expectationGap) ||
    a.confidence.localeCompare(b.confidence)
  );
}
