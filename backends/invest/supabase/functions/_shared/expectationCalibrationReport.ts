/**
 * Service-role persistence for derived calibration reports. Reports aggregate
 * shared market snapshots/outcomes only and must never block price sync, calls,
 * research generation, or outcome measurement.
 */
import type { SupabaseClient } from "jsr:@supabase/supabase-js@2";
import {
  buildExpectationCalibrationReport,
  type CalibrationOutcomeLike,
  type CalibrationSnapshotLike,
  EXPECTATION_CALIBRATION_REPORT_VERSION,
} from "../../../src/data/expectationCalibration.ts";

const SNAPSHOT_LIMIT = 1_000;
const OUTCOME_LIMIT = 5_000;

/** Recompute the current daily report from bounded, deterministically ordered
    frozen rows. Same-day writes replace the prior derived aggregate; source
    snapshots and outcomes themselves remain immutable research evidence. */
export async function writeExpectationCalibrationReport(
  sb: SupabaseClient,
  now = new Date(),
): Promise<{ written: boolean; warnings: string[] }> {
  const warnings: string[] = [];
  const { data: snapshots, error: snapshotsError } = await sb
    .from("invest_expectation_snapshots")
    .select(
      "asset_class,symbol,as_of,model_version,implied,evidence,assessment",
    )
    .order("as_of", { ascending: true })
    .order("asset_class", { ascending: true })
    .order("symbol", { ascending: true })
    .order("model_version", { ascending: true })
    .limit(SNAPSHOT_LIMIT);
  if (snapshotsError) {
    return {
      written: false,
      warnings: ["expectation_calibration_snapshots_read_failed"],
    };
  }
  const { data: outcomes, error: outcomesError } = await sb
    .from("invest_expectation_outcomes")
    .select(
      "asset_class,symbol,as_of,model_version,horizon_months,expectation_gap,confidence,symbol_return_pct,benchmark_return_pct,excess_vs_benchmark_pct,fx_adjusted_symbol_return_pct,fx_adjusted_excess_vs_benchmark_pct",
    )
    .order("as_of", { ascending: true })
    .order("asset_class", { ascending: true })
    .order("symbol", { ascending: true })
    .order("model_version", { ascending: true })
    .order("horizon_months", { ascending: true })
    .limit(OUTCOME_LIMIT);
  if (outcomesError) {
    return {
      written: false,
      warnings: ["expectation_calibration_outcomes_read_failed"],
    };
  }
  if ((snapshots ?? []).length >= SNAPSHOT_LIMIT) {
    warnings.push("expectation_calibration_snapshot_limit_reached");
  }
  if ((outcomes ?? []).length >= OUTCOME_LIMIT) {
    warnings.push("expectation_calibration_outcome_limit_reached");
  }

  const report = buildExpectationCalibrationReport({
    snapshots: (snapshots ?? []) as CalibrationSnapshotLike[],
    outcomes: (outcomes ?? []) as CalibrationOutcomeLike[],
    now,
  });
  const row = {
    as_of: now.toISOString().slice(0, 10),
    report_version: EXPECTATION_CALIBRATION_REPORT_VERSION,
    report,
    generated_at: now.toISOString(),
  };
  const { error } = await sb
    .from("invest_expectation_calibration_reports")
    .upsert(row, { onConflict: "as_of,report_version" });
  if (error) {
    return {
      written: false,
      warnings: [...warnings, "expectation_calibration_report_write_failed"],
    };
  }
  return { written: true, warnings };
}
