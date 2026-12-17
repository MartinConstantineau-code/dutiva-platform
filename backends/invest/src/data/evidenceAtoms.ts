/**
 * Evidence-atom foundation (docs/plans/invest-expectations.md). Atoms are dated,
 * cited inputs for review and later scoring; they are not a deep gap,
 * a probability, or evidence that owner-cash-flow expectations are met.
 */
import type { EquityExpectations } from "./expectations.ts";

export const EVIDENCE_ATOMS_VERSION = "evidence_atoms_v1" as const;

export type EvidenceAtomKind =
  | "consensus"
  | "revision"
  | "history"
  | "guidance"
  | "guidance_vs_consensus"
  | "demand"
  | "risk"
  | "thesis_driver";
export type EvidenceAtomMetric =
  | "revenue_growth"
  | "eps_growth"
  | "owner_cash_flow_growth"
  | "margin"
  | "cash_conversion"
  | "milestone";
export type EvidenceAtomDirection = "supports" | "contradicts" | "neutral";
export type EvidenceAtomIndependence =
  | "market"
  | "company"
  | "realized"
  | "holder"
  | "derived";
export type EvidenceAtomConfidence = "low" | "medium" | "high";

export interface EvidenceAtom {
  kind: EvidenceAtomKind;
  metric: EvidenceAtomMetric;
  horizonYears: number;
  direction: EvidenceAtomDirection;
  value: number | string | null;
  unit: string | null;
  range?: { low: number; base: number; high: number };
  asOf: string;
  sourceIds: string[];
  independence: EvidenceAtomIndependence;
  confidence: EvidenceAtomConfidence;
}

export interface EvidenceAtomValidation {
  valid: boolean;
  errors: string[];
  commensurableWithOwnerCashFlow: boolean;
}

const KINDS = new Set<EvidenceAtomKind>([
  "consensus",
  "revision",
  "history",
  "guidance",
  "guidance_vs_consensus",
  "demand",
  "risk",
  "thesis_driver",
]);
const METRICS = new Set<EvidenceAtomMetric>([
  "revenue_growth",
  "eps_growth",
  "owner_cash_flow_growth",
  "margin",
  "cash_conversion",
  "milestone",
]);
const DIRECTIONS = new Set<EvidenceAtomDirection>([
  "supports",
  "contradicts",
  "neutral",
]);
const INDEPENDENCE = new Set<EvidenceAtomIndependence>([
  "market",
  "company",
  "realized",
  "holder",
  "derived",
]);
const CONFIDENCE = new Set<EvidenceAtomConfidence>(["low", "medium", "high"]);
const PCT_METRICS = new Set<EvidenceAtomMetric>([
  "revenue_growth",
  "eps_growth",
  "owner_cash_flow_growth",
  "margin",
  "cash_conversion",
]);

const isRecord = (v: unknown): v is Record<string, unknown> =>
  v !== null && typeof v === "object" && !Array.isArray(v);
const finite = (v: unknown): v is number =>
  typeof v === "number" && Number.isFinite(v);
const round = (n: number, dp = 2) => Number(n.toFixed(dp));

function numericOutcome(atom: Pick<EvidenceAtom, "value" | "range">): boolean {
  if (finite(atom.value)) return true;
  const r = atom.range;
  return Boolean(r && finite(r.low) && finite(r.base) && finite(r.high));
}

/** Only the same metric, horizon and unit can enter the eventual numeric gap. */
export function isEvidenceAtomCommensurable(
  atom: Pick<
    EvidenceAtom,
    "metric" | "horizonYears" | "unit" | "value" | "range"
  >,
): boolean {
  return (
    atom.metric === "owner_cash_flow_growth" &&
    atom.horizonYears === 5 &&
    atom.unit === "pct" &&
    numericOutcome(atom)
  );
}

/**
 * Deterministic validation for deterministic or future model-proposed atoms.
 * `citedSourceIds` is the closed list of citations available in that turn.
 */
export function validateEvidenceAtom(
  raw: unknown,
  citedSourceIds: readonly string[],
  now = new Date(),
): EvidenceAtomValidation {
  const errors: string[] = [];
  const atom = isRecord(raw) ? (raw as Partial<EvidenceAtom>) : {};
  if (!isRecord(raw)) errors.push("invalid_shape");
  if (!KINDS.has(atom.kind as EvidenceAtomKind)) errors.push("invalid_kind");
  if (!METRICS.has(atom.metric as EvidenceAtomMetric)) {
    errors.push("invalid_metric");
  }
  if (!finite(atom.horizonYears) || atom.horizonYears < 0) {
    errors.push("invalid_horizon");
  }
  if (!DIRECTIONS.has(atom.direction as EvidenceAtomDirection)) {
    errors.push("invalid_direction");
  }
  if (!INDEPENDENCE.has(atom.independence as EvidenceAtomIndependence)) {
    errors.push("invalid_independence");
  }
  if (!CONFIDENCE.has(atom.confidence as EvidenceAtomConfidence)) {
    errors.push("invalid_confidence");
  }
  const independenceRole = atom.kind === "consensus" || atom.kind === "revision"
    ? "market"
    : atom.kind === "guidance"
    ? "company"
    : atom.kind === "guidance_vs_consensus"
    ? "derived"
    : atom.kind === "history"
    ? "realized"
    : atom.kind === "thesis_driver"
    ? "holder"
    : null;
  if (independenceRole && atom.independence !== independenceRole) {
    errors.push("inconsistent_independence");
  }
  if (typeof atom.asOf !== "string" || Number.isNaN(+new Date(atom.asOf))) {
    errors.push("invalid_as_of");
  } else if (+new Date(atom.asOf) > now.getTime() + 5 * 60 * 1000) {
    errors.push("future_as_of");
  }
  const sourceIds = Array.isArray(atom.sourceIds)
    ? atom.sourceIds.filter((id): id is string =>
      typeof id === "string" && id.trim().length > 0
    )
    : [];
  const cited = new Set(citedSourceIds);
  if (!sourceIds.length || sourceIds.some((id) => !cited.has(id))) {
    errors.push("uncited_source");
  }
  const hasStringValue = typeof atom.value === "string" &&
    atom.value.trim().length > 0;
  const range = isRecord(atom.range)
    ? (atom.range as { low?: unknown; base?: unknown; high?: unknown })
    : null;
  const numericRange = Boolean(
    range && finite(range.low) && finite(range.base) && finite(range.high),
  );
  const orderedRange = Boolean(
    numericRange &&
      range &&
      (range.low as number) <= (range.base as number) &&
      (range.base as number) <= (range.high as number),
  );
  if (!finite(atom.value) && !hasStringValue && !orderedRange) {
    errors.push("missing_value");
  }
  if (range && !orderedRange) errors.push("invalid_range");
  if (PCT_METRICS.has(atom.metric as EvidenceAtomMetric) && hasStringValue) {
    errors.push("invalid_value_type");
  }
  if (
    PCT_METRICS.has(atom.metric as EvidenceAtomMetric) &&
    (finite(atom.value) || hasStringValue || orderedRange) &&
    atom.unit !== "pct"
  ) {
    errors.push("invalid_unit");
  }
  const commensurable = isEvidenceAtomCommensurable({
    metric: atom.metric as EvidenceAtomMetric,
    horizonYears: atom.horizonYears as number,
    unit: atom.unit ?? null,
    value: atom.value ?? null,
    range: orderedRange
      ? {
        low: range!.low as number,
        base: range!.base as number,
        high: range!.high as number,
      }
      : undefined,
  });
  return {
    valid: errors.length === 0,
    errors,
    commensurableWithOwnerCashFlow: commensurable,
  };
}

/** Parse persisted atoms for review without trusting malformed payload shapes. */
export function normalizeEvidenceAtoms(raw: unknown): EvidenceAtom[] {
  if (!Array.isArray(raw)) return [];
  return raw.flatMap((item) => {
    if (!isRecord(item)) return [];
    const atom = {
      kind: item.kind,
      metric: item.metric,
      horizonYears: item.horizonYears,
      direction: item.direction,
      value: finite(item.value) || typeof item.value === "string" ||
          item.value === null
        ? (item.value as number | string | null)
        : null,
      unit: typeof item.unit === "string" || item.unit === null
        ? (item.unit as string | null)
        : null,
      range: isRecord(item.range)
        ? {
          low: item.range.low,
          base: item.range.base,
          high: item.range.high,
        }
        : undefined,
      asOf: item.asOf,
      sourceIds: Array.isArray(item.sourceIds)
        ? item.sourceIds.filter((id): id is string => typeof id === "string")
        : [],
      independence: item.independence,
      confidence: item.confidence,
    } as EvidenceAtom;
    const shape = validateEvidenceAtom(
      atom,
      atom.sourceIds,
      new Date("2999-01-01T00:00:00Z"),
    );
    return shape.valid ? [atom] : [];
  });
}

const growthDirection = (n: number): EvidenceAtomDirection =>
  n > 0 ? "supports" : n < 0 ? "contradicts" : "neutral";

const consensusConfidence = (count: unknown): EvidenceAtomConfidence =>
  finite(count) && count >= 5 ? "medium" : "low";

function dated(input: Partial<EquityExpectations>, sourceId: string) {
  const asOf = typeof input.estimatesAsOf === "string"
    ? input.estimatesAsOf
    : "";
  return { asOf, sourceIds: [sourceId] };
}

/**
 * Build the small deterministic atom set available from the existing Yahoo
 * input expansion. Sparse approximate cash/margin/history inputs stay low
 * confidence; no atom is promoted into owner-cash-flow evidence by proxy.
 */
export function buildExpectationEvidenceAtoms(
  input: Partial<EquityExpectations>,
  sourceId: string,
): EvidenceAtom[] {
  if (!sourceId.trim() || typeof input.estimatesAsOf !== "string") return [];
  const atoms: EvidenceAtom[] = [];
  const add = (atom: Omit<EvidenceAtom, "asOf" | "sourceIds">) => {
    atoms.push({ ...atom, ...dated(input, sourceId) });
  };
  if (finite(input.nextYearRevenueGrowthPct)) {
    add({
      kind: "consensus",
      metric: "revenue_growth",
      horizonYears: 1,
      direction: growthDirection(input.nextYearRevenueGrowthPct),
      value: input.nextYearRevenueGrowthPct,
      unit: "pct",
      independence: "market",
      confidence: consensusConfidence(input.nextYearRevenueAnalystCount),
    });
  }
  if (finite(input.nextYearEpsGrowthPct)) {
    add({
      kind: "consensus",
      metric: "eps_growth",
      horizonYears: 1,
      direction: growthDirection(input.nextYearEpsGrowthPct),
      value: input.nextYearEpsGrowthPct,
      unit: "pct",
      independence: "market",
      confidence: consensusConfidence(input.nextYearEpsAnalystCount),
    });
  }
  if (finite(input.epsRevision30dPct)) {
    add({
      kind: "revision",
      metric: "eps_growth",
      horizonYears: 1,
      direction: growthDirection(input.epsRevision30dPct),
      value: input.epsRevision30dPct,
      unit: "pct",
      independence: "market",
      confidence: "low",
    });
  }
  const margin = finite(input.operatingMarginPct)
    ? input.operatingMarginPct
    : finite(input.profitMarginPct)
    ? input.profitMarginPct
    : null;
  if (margin !== null) {
    add({
      kind: "history",
      metric: "margin",
      horizonYears: 1,
      direction: "neutral",
      value: margin,
      unit: "pct",
      independence: "realized",
      confidence: "low",
    });
  }
  if (
    finite(input.freeCashflow) &&
    finite(input.operatingCashflow) &&
    input.operatingCashflow > 0
  ) {
    add({
      kind: "risk",
      metric: "cash_conversion",
      horizonYears: 1,
      direction: "neutral",
      value: round((input.freeCashflow / input.operatingCashflow) * 100),
      unit: "pct",
      independence: "realized",
      confidence: "low",
    });
  }

  const annual = (input.annualFinancials ?? [])
    .filter((row) => finite(row.year))
    .sort((a, b) => (b.year ?? 0) - (a.year ?? 0));
  for (let i = 0; i + 1 < annual.length; i++) {
    const latest = annual[i];
    const previous = annual[i + 1];
    if ((latest.year ?? 0) - (previous.year ?? 0) !== 1) continue;
    if (
      finite(latest.revenue) &&
      finite(previous.revenue) &&
      latest.revenue > 0 &&
      previous.revenue > 0
    ) {
      const growth = round((latest.revenue / previous.revenue - 1) * 100);
      add({
        kind: "history",
        metric: "revenue_growth",
        horizonYears: 1,
        direction: growthDirection(growth),
        value: growth,
        unit: "pct",
        independence: "realized",
        confidence: "low",
      });
    }
    if (
      finite(latest.earnings) &&
      finite(previous.earnings) &&
      latest.earnings > 0 &&
      previous.earnings > 0
    ) {
      const growth = round((latest.earnings / previous.earnings - 1) * 100);
      add({
        kind: "history",
        metric: "eps_growth",
        horizonYears: 1,
        direction: growthDirection(growth),
        value: growth,
        unit: "pct",
        independence: "realized",
        confidence: "low",
      });
    }
    break;
  }
  return atoms.filter((atom) => validateEvidenceAtom(atom, [sourceId]).valid);
}

function numericBase(atom: EvidenceAtom): number | null {
  if (finite(atom.value)) return atom.value;
  const range = atom.range;
  return range && finite(range.low) && finite(range.base) && finite(range.high)
    ? range.base
    : null;
}

function oldestIsoDate(left: string, right: string): string {
  const a = Date.parse(left);
  const b = Date.parse(right);
  if (!Number.isFinite(a)) return right;
  if (!Number.isFinite(b)) return left;
  return new Date(Math.min(a, b)).toISOString();
}

/**
 * Compare model-proposed company guidance with deterministic market consensus
 * only when metric, horizon and unit are the same. The resulting atom is a
 * derived percentage-point difference, not independent evidence and not a
 * thesis verdict: positive means guidance is above consensus, negative means
 * guidance is below it, and a range crossing consensus stays neutral.
 */
export function buildGuidanceConsensusDivergenceAtoms(
  atoms: EvidenceAtom[],
): EvidenceAtom[] {
  const out: EvidenceAtom[] = [];
  const consensusAtoms = atoms.filter((atom) => atom.kind === "consensus");
  for (const guidance of atoms.filter((atom) => atom.kind === "guidance")) {
    if (guidance.unit !== "pct") continue;
    const guidanceBase = numericBase(guidance);
    if (guidanceBase === null) continue;
    for (const consensus of consensusAtoms) {
      if (
        consensus.metric !== guidance.metric ||
        consensus.horizonYears !== guidance.horizonYears ||
        consensus.unit !== guidance.unit ||
        !finite(consensus.value)
      ) {
        continue;
      }
      const base = round(guidanceBase - consensus.value);
      const range = guidance.range
        ? {
          low: round(guidance.range.low - consensus.value),
          base,
          high: round(guidance.range.high - consensus.value),
        }
        : undefined;
      const direction = range && range.low < 0 && range.high > 0
        ? "neutral"
        : base > 0.05
        ? "supports"
        : base < -0.05
        ? "contradicts"
        : "neutral";
      const atom: EvidenceAtom = {
        kind: "guidance_vs_consensus",
        metric: guidance.metric,
        horizonYears: guidance.horizonYears,
        direction,
        value: base,
        unit: "pct",
        range,
        asOf: oldestIsoDate(guidance.asOf, consensus.asOf),
        sourceIds: [
          ...new Set([...guidance.sourceIds, ...consensus.sourceIds]),
        ],
        independence: "derived",
        confidence: "low",
      };
      out.push(atom);
    }
  }
  return out.filter((atom) => validateEvidenceAtom(atom, atom.sourceIds).valid);
}
