/**
 * Deterministic research-only calibration reports. They aggregate frozen
 * expectation snapshots and later outcomes so humans can judge whether the
 * shallow and deep expectation measurements separate outcomes. The report is
 * measurement evidence only: it never activates, tightens, or writes a call gate.
 */

export const EXPECTATION_CALIBRATION_REPORT_VERSION =
  "expectation_calibration_report_v1" as const;
export const SHALLOW_EXPECTATION_MODEL_VERSION =
  "shallow_expectation_v1" as const;

type JsonRecord = Record<string, unknown>;

export interface CalibrationSnapshotLike {
  asset_class: string;
  symbol: string;
  as_of: string;
  model_version: string;
  implied: JsonRecord;
  evidence?: JsonRecord;
  assessment: JsonRecord;
}

export interface CalibrationOutcomeLike {
  asset_class: string;
  symbol: string;
  as_of: string;
  model_version: string;
  horizon_months: number;
  expectation_gap: string;
  confidence: string;
  symbol_return_pct: number | null;
  benchmark_return_pct: number | null;
  excess_vs_benchmark_pct: number | null;
  fx_adjusted_symbol_return_pct: number | null;
  fx_adjusted_excess_vs_benchmark_pct: number | null;
}

export interface ExpectationCoverageRow {
  model:
    | "shallow"
    | "reverse_implied"
    | "deep_gap"
    | "bank_residual_income"
    | "insurer_residual_income"
    | "reit_distribution"
    | "cyclical_normalized_earnings";
  modelVersion: string;
  snapshotCount: number;
  assessedCount: number;
  coveragePct: number | null;
  unassessedCount: number;
}

export interface ExpectationCalibrationReportBucket {
  model: "shallow" | "deep_gap";
  modelVersion: string;
  horizonMonths: number;
  expectationGap: string;
  confidence: string;
  count: number;
  uniqueSymbolCount: number;
  benchmarkedCount: number;
  meanSymbolReturnPct: number | null;
  meanBenchmarkReturnPct: number | null;
  meanExcessVsBenchmarkPct: number | null;
  fxAdjustedCount: number;
  meanFxAdjustedSymbolReturnPct: number | null;
  meanFxAdjustedExcessVsBenchmarkPct: number | null;
}

export interface ExpectationCalibrationReport {
  reportVersion: typeof EXPECTATION_CALIBRATION_REPORT_VERSION;
  generatedAt: string;
  activation: "research_only";
  snapshotCount: number;
  outcomeCount: number;
  matchedOutcomeCount: number;
  unmatchedOutcomeCount: number;
  coverage: ExpectationCoverageRow[];
  buckets: ExpectationCalibrationReportBucket[];
  limitations: string[];
}

export interface ExpectationCalibrationReportDbRow {
  as_of: string;
  report_version: string;
  generated_at: string;
  report: unknown;
}

function finiteNumberOrNull(value: unknown): boolean {
  return value === null ||
    (typeof value === "number" && Number.isFinite(value));
}

function nonNegativeInteger(value: unknown): boolean {
  return typeof value === "number" && Number.isInteger(value) && value >= 0;
}

function validCalibrationCoverageRow(value: unknown): boolean {
  const row = asRecord(value);
  return text(row.model) !== null &&
    text(row.modelVersion) !== null &&
    nonNegativeInteger(row.snapshotCount) &&
    nonNegativeInteger(row.assessedCount) &&
    nonNegativeInteger(row.unassessedCount) &&
    finiteNumberOrNull(row.coveragePct);
}

function validCalibrationBucket(value: unknown): boolean {
  const row = asRecord(value);
  const confidence = text(row.confidence);
  const gap = text(row.expectationGap);
  return text(row.model) !== null &&
    text(row.modelVersion) !== null &&
    typeof row.horizonMonths === "number" &&
    Number.isInteger(row.horizonMonths) &&
    row.horizonMonths > 0 &&
    gap !== null && VALID_GAPS.has(gap) &&
    confidence !== null &&
    (VALID_CONFIDENCE.has(confidence) || confidence === "unscored") &&
    nonNegativeInteger(row.count) &&
    nonNegativeInteger(row.uniqueSymbolCount) &&
    nonNegativeInteger(row.benchmarkedCount) &&
    nonNegativeInteger(row.fxAdjustedCount) &&
    finiteNumberOrNull(row.meanSymbolReturnPct) &&
    finiteNumberOrNull(row.meanBenchmarkReturnPct) &&
    finiteNumberOrNull(row.meanExcessVsBenchmarkPct) &&
    finiteNumberOrNull(row.meanFxAdjustedSymbolReturnPct) &&
    finiteNumberOrNull(row.meanFxAdjustedExcessVsBenchmarkPct);
}

/** The report crosses process and storage boundaries as measurement evidence.
    It is valid only as the complete deterministic shape; partial rows are not
    rendered as if they were weaker-but-valid measurements. */
function validExpectationCalibrationReport(report: JsonRecord): boolean {
  return report.reportVersion === EXPECTATION_CALIBRATION_REPORT_VERSION &&
    report.activation === "research_only" &&
    text(report.generatedAt) !== null &&
    nonNegativeInteger(report.snapshotCount) &&
    nonNegativeInteger(report.outcomeCount) &&
    nonNegativeInteger(report.matchedOutcomeCount) &&
    nonNegativeInteger(report.unmatchedOutcomeCount) &&
    Array.isArray(report.coverage) &&
    report.coverage.every(validCalibrationCoverageRow) &&
    Array.isArray(report.buckets) &&
    report.buckets.every(validCalibrationBucket) &&
    Array.isArray(report.limitations) &&
    report.limitations.every((key) => text(key) !== null);
}

/** Wire envelope for the internal inspection surface. The report is shared,
    server-written measurement evidence; malformed rows fail closed and a read
    failure is explicit instead of looking like an absent report. */
export function expectationCalibrationReportEnvelope(
  row: ExpectationCalibrationReportDbRow | null | undefined,
  readFailed = false,
): Record<string, unknown> | null {
  if (readFailed) return { error: "read_failed" };
  if (!row) return null;
  const report = asRecord(row.report);
  if (
    row.report_version !== EXPECTATION_CALIBRATION_REPORT_VERSION ||
    !validExpectationCalibrationReport(report) ||
    !text(row.as_of) ||
    !text(row.generated_at)
  ) {
    return { error: "invalid_report" };
  }
  return {
    asOf: row.as_of,
    reportVersion: row.report_version,
    generatedAt: row.generated_at,
    report,
  };
}

const VALID_GAPS = new Set(["favorable", "balanced", "fragile", "unknown"]);
const VALID_CONFIDENCE = new Set(["low", "medium", "high"]);
const REPORT_LIMITATIONS = [
  "research_only_not_activation",
  "low_counts_are_not_statistically_significant",
  "survivorship_corporate_actions_and_costs_unmodeled",
  "fx_adjusted_returns_missing_when_dated_fx_missing",
  "deep_gap_uses_uncalibrated_cash_flow_conversion",
  "shallow_gap_confidence_is_unscored",
  "shape_models_have_no_gap_bucket",
] as const;

const round = (n: number) => Number(n.toFixed(2));
const meanOrNull = (xs: number[]): number | null =>
  xs.length ? round(xs.reduce((a, b) => a + b, 0) / xs.length) : null;
const asRecord = (v: unknown): JsonRecord =>
  v && typeof v === "object" && !Array.isArray(v) ? v as JsonRecord : {};
const text = (v: unknown): string | null =>
  typeof v === "string" && v.trim() ? v.trim() : null;

function snapshotKey(
  row: Pick<
    CalibrationSnapshotLike,
    "asset_class" | "symbol" | "as_of" | "model_version"
  >,
) {
  return `${row.asset_class}:${row.symbol}:${row.as_of}:${row.model_version}`;
}

function outcomeKey(row: CalibrationOutcomeLike) {
  return `${snapshotKey(row)}:${row.horizon_months}`;
}

function validGap(value: unknown): string | null {
  const gap = text(value);
  return gap !== null && VALID_GAPS.has(gap) ? gap : null;
}

function validConfidence(value: unknown): string | null {
  const confidence = text(value);
  return confidence !== null && VALID_CONFIDENCE.has(confidence)
    ? confidence
    : null;
}

function dedupeBy<T>(rows: T[], key: (row: T) => string): T[] {
  const seen = new Set<string>();
  const out: T[] = [];
  for (const row of rows) {
    const k = key(row);
    if (seen.has(k)) continue;
    seen.add(k);
    out.push(row);
  }
  return out;
}

function coverageRows(args: {
  model: ExpectationCoverageRow["model"];
  snapshots: CalibrationSnapshotLike[];
  versionOf: (snapshot: CalibrationSnapshotLike) => string | null;
  assessed: (snapshot: CalibrationSnapshotLike) => boolean;
}): ExpectationCoverageRow[] {
  const groups = new Map<string, CalibrationSnapshotLike[]>();
  for (const snapshot of args.snapshots) {
    const version = args.versionOf(snapshot) ?? "missing";
    groups.set(version, [...(groups.get(version) ?? []), snapshot]);
  }
  return [...groups.entries()].map(([modelVersion, rows]) => {
    const count = rows.filter(args.assessed).length;
    return {
      model: args.model,
      modelVersion,
      snapshotCount: rows.length,
      assessedCount: count,
      coveragePct: rows.length ? round((count / rows.length) * 100) : null,
      unassessedCount: rows.length - count,
    };
  }).sort((a, b) => a.modelVersion.localeCompare(b.modelVersion));
}

function bucketMetrics(
  rows: CalibrationOutcomeLike[],
  key: Omit<
    ExpectationCalibrationReportBucket,
    | "count"
    | "uniqueSymbolCount"
    | "benchmarkedCount"
    | "meanSymbolReturnPct"
    | "meanBenchmarkReturnPct"
    | "meanExcessVsBenchmarkPct"
    | "fxAdjustedCount"
    | "meanFxAdjustedSymbolReturnPct"
    | "meanFxAdjustedExcessVsBenchmarkPct"
  >,
): ExpectationCalibrationReportBucket {
  const benchmarked = rows.filter((row) =>
    row.excess_vs_benchmark_pct !== null
  );
  const fxAdjusted = rows.filter((row) =>
    row.fx_adjusted_excess_vs_benchmark_pct !== null
  );
  return {
    ...key,
    count: rows.length,
    uniqueSymbolCount: new Set(rows.map((row) => row.symbol)).size,
    benchmarkedCount: benchmarked.length,
    meanSymbolReturnPct: meanOrNull(
      rows.flatMap((row) =>
        typeof row.symbol_return_pct === "number" ? [row.symbol_return_pct] : []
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
}

/** Build a deterministic aggregate report from frozen snapshots and outcomes.
    Input order does not matter: duplicate identities keep the first sorted row
    and output rows are sorted by model, horizon, gap and confidence. */
export function buildExpectationCalibrationReport(args: {
  snapshots: CalibrationSnapshotLike[];
  outcomes: CalibrationOutcomeLike[];
  now?: Date;
}): ExpectationCalibrationReport {
  const snapshots = dedupeBy(
    [...args.snapshots].sort((a, b) =>
      snapshotKey(a).localeCompare(snapshotKey(b))
    ),
    snapshotKey,
  );
  const outcomes = dedupeBy(
    [...args.outcomes].sort((a, b) =>
      outcomeKey(a).localeCompare(outcomeKey(b))
    ),
    outcomeKey,
  );
  const snapshotByKey = new Map(
    snapshots.map((row) => [snapshotKey(row), row]),
  );
  const coverage: ExpectationCoverageRow[] = [
    ...coverageRows({
      model: "shallow",
      snapshots,
      versionOf: () => SHALLOW_EXPECTATION_MODEL_VERSION,
      assessed: (snapshot) => {
        const gap = validGap(
          asRecord(snapshot.assessment.shallow).expectationGap,
        );
        return gap !== null && gap !== "unknown";
      },
    }),
    ...coverageRows({
      model: "reverse_implied",
      snapshots,
      versionOf: (snapshot) => text(snapshot.implied.modelVersion),
      assessed: (snapshot) => snapshot.implied.status === "cash_generative",
    }),
    ...coverageRows({
      model: "deep_gap",
      snapshots,
      versionOf: (snapshot) =>
        text(asRecord(snapshot.assessment.deepGap).modelVersion),
      assessed: (snapshot) =>
        asRecord(snapshot.assessment.deepGap).status === "assessed",
    }),
    ...coverageRows({
      model: "bank_residual_income",
      snapshots,
      versionOf: (snapshot) =>
        text(asRecord(snapshot.implied.bankResidualIncome).modelVersion),
      assessed: (snapshot) =>
        asRecord(snapshot.implied.bankResidualIncome).status === "supported",
    }),
    ...coverageRows({
      model: "insurer_residual_income",
      snapshots,
      versionOf: (snapshot) =>
        text(asRecord(snapshot.implied.insurerResidualIncome).modelVersion),
      assessed: (snapshot) =>
        asRecord(snapshot.implied.insurerResidualIncome).status === "supported",
    }),
    ...coverageRows({
      model: "reit_distribution",
      snapshots,
      versionOf: (snapshot) =>
        text(asRecord(snapshot.implied.reitDistribution).modelVersion),
      assessed: (snapshot) =>
        asRecord(snapshot.implied.reitDistribution).status === "supported",
    }),
    ...coverageRows({
      model: "cyclical_normalized_earnings",
      snapshots,
      versionOf: (snapshot) =>
        text(
          asRecord(snapshot.implied.cyclicalNormalizedEarnings).modelVersion,
        ),
      assessed: (snapshot) =>
        asRecord(snapshot.implied.cyclicalNormalizedEarnings).status ===
          "supported",
    }),
  ];

  const groups = new Map<
    string,
    {
      key: Omit<
        ExpectationCalibrationReportBucket,
        | "count"
        | "uniqueSymbolCount"
        | "benchmarkedCount"
        | "meanSymbolReturnPct"
        | "meanBenchmarkReturnPct"
        | "meanExcessVsBenchmarkPct"
        | "fxAdjustedCount"
        | "meanFxAdjustedSymbolReturnPct"
        | "meanFxAdjustedExcessVsBenchmarkPct"
      >;
      rows: CalibrationOutcomeLike[];
    }
  >();
  let matchedOutcomeCount = 0;
  const add = (
    model: "shallow" | "deep_gap",
    modelVersion: string,
    outcome: CalibrationOutcomeLike,
    expectationGap: string,
    confidence: string,
  ) => {
    const key = {
      model,
      modelVersion,
      horizonMonths: outcome.horizon_months,
      expectationGap,
      confidence,
    };
    const groupKey = JSON.stringify(key);
    const existing = groups.get(groupKey) ?? { key, rows: [] };
    existing.rows.push(outcome);
    groups.set(groupKey, existing);
  };

  for (const outcome of outcomes) {
    const snapshot = snapshotByKey.get(snapshotKey(outcome));
    if (!snapshot) continue;
    matchedOutcomeCount++;
    const shallowGap = validGap(outcome.expectation_gap);
    if (shallowGap !== null) {
      /* The shallow heuristic has no calibrated confidence dimension. The
         outcome row's confidence belongs to the reverse-implied input fit, so
         copying it here would falsely imply a shallow confidence score. */
      add(
        "shallow",
        SHALLOW_EXPECTATION_MODEL_VERSION,
        outcome,
        shallowGap,
        "unscored",
      );
    }
    const deep = asRecord(snapshot.assessment.deepGap);
    const deepGap = validGap(deep.expectationGap);
    const deepConfidence = validConfidence(deep.confidence);
    const deepVersion = text(deep.modelVersion);
    if (
      deep.status === "assessed" && deepGap !== null &&
      deepConfidence !== null && deepVersion !== null
    ) {
      add("deep_gap", deepVersion, outcome, deepGap, deepConfidence);
    }
  }

  const buckets = [...groups.values()]
    .map((group) => bucketMetrics(group.rows, group.key))
    .sort((a, b) =>
      a.model.localeCompare(b.model) ||
      a.modelVersion.localeCompare(b.modelVersion) ||
      a.horizonMonths - b.horizonMonths ||
      a.expectationGap.localeCompare(b.expectationGap) ||
      a.confidence.localeCompare(b.confidence)
    );

  return {
    reportVersion: EXPECTATION_CALIBRATION_REPORT_VERSION,
    generatedAt: (args.now ?? new Date()).toISOString(),
    activation: "research_only",
    snapshotCount: snapshots.length,
    outcomeCount: outcomes.length,
    matchedOutcomeCount,
    unmatchedOutcomeCount: outcomes.length - matchedOutcomeCount,
    coverage,
    buckets,
    limitations: [...REPORT_LIMITATIONS],
  };
}
