/**
 * Call scorekeeping (ADR-0036): measure each stored call at 1, 3, 6 and
 * 12 months. The raw symbol and benchmark returns are always stored; the
 * excess figures exist only for directional calls — a wait or a hold is
 * the doing-nothing path already, so inventing an alpha for it would be
 * worse than no number.
 */
import type { SupabaseClient } from "jsr:@supabase/supabase-js@2";
import type { MarketSnapshot } from "../../../src/data/types.ts";
import { findSnapshot } from "../../../src/data/types.ts";
import { decCmp, decDiv, decMul, decimalText, decSub } from "../../../src/data/fx.ts";

export const SCORE_HORIZONS = [1, 3, 6, 12] as const;
const DAYS: Record<number, number> = { 1: 30, 3: 91, 6: 182, 12: 365 };

interface ScoreCallRow {
  id: string;
  user_id: string;
  symbol: string;
  asset_class: string;
  stance: string;
  reasons?: unknown;
  sleeve: string | null;
  benchmark_symbol: string | null;
  benchmark_mark: number | string | null;
  benchmark_mark_text?: string | null;
  mark: number | string | null;
  mark_text?: string | null;
  issued_at: string;
  size: { sellQuantity?: number | string | null; positionQuantity?: number | string | null } | null;
}

const exactPositive = (x: unknown): string | null => {
  const d = decimalText(x);
  return d !== null && decCmp(d, "0") > 0 ? d : null;
};
const pct = (now: string, then: string) => decMul(decDiv(decSub(now, then), then), "100");
const minDec = (a: string, b: string) => (decCmp(a, b) <= 0 ? a : b);
const reasonCodes = (value: unknown): string[] =>
  Array.isArray(value)
    ? value
        .map((r) => (typeof r === "string" ? r : (r as { code?: unknown })?.code))
        .filter((r): r is string => typeof r === "string" && r.length > 0)
    : [];

export function scoreShape(
  row: ScoreCallRow,
  horizon: number,
  snapshots: Map<string, MarketSnapshot>,
  now: Date,
) {
  const issued = exactPositive(row.mark_text ?? row.mark);
  const benchIssued = exactPositive(row.benchmark_mark_text ?? row.benchmark_mark);
  const snap = findSnapshot(snapshots, row.symbol, row.asset_class);
  const close = exactPositive(snap?.price);
  const benchSnap = row.benchmark_symbol
    ? findSnapshot(snapshots, row.benchmark_symbol, "etf")
    : null;
  const benchClose = exactPositive(benchSnap?.price);
  if (!issued || !close) return null;
  const symbolReturn = pct(close, issued);
  const benchmarkReturn = benchIssued && benchClose ? pct(benchClose, benchIssued) : null;
  let directional: string | null = null;
  if (row.stance === "buy" || row.stance === "add") directional = "1";
  if (row.stance === "exit") directional = "-1";
  if (row.stance === "trim") {
    const sold = exactPositive(row.size?.sellQuantity);
    const held = exactPositive(row.size?.positionQuantity);
    directional = decMul("-1", sold && held ? minDec(decDiv(sold, held), "1") : "0.5");
  }
  const actionReturn = directional === null ? null : decMul(directional, symbolReturn);
  return {
    call_id: row.id,
    user_id: row.user_id,
    horizon_months: horizon,
    symbol: row.symbol,
    asset_class: row.asset_class,
    stance: row.stance,
    reasons: reasonCodes(row.reasons),
    sleeve: row.sleeve,
    benchmark_symbol: row.benchmark_symbol,
    issued_mark: issued,
    closing_mark: close,
    benchmark_issued_mark: benchIssued,
    benchmark_closing_mark: benchClose,
    symbol_return_pct: symbolReturn,
    benchmark_return_pct: benchmarkReturn,
    excess_vs_benchmark_pct:
      actionReturn !== null && benchmarkReturn !== null ? decSub(actionReturn, benchmarkReturn) : null,
    excess_vs_doing_nothing_pct: actionReturn,
    measured_at: now.toISOString(),
  };
}

export async function callScoresPass(
  sb: SupabaseClient,
  userId: string,
  snapshots: Map<string, MarketSnapshot>,
  now: Date,
): Promise<number> {
  const firstDue = new Date(now.getTime() - DAYS[1] * 86_400_000).toISOString();
  const { data, error } = await sb
    .from("invest_calls")
    .select(
      "id,user_id,symbol,asset_class,stance,reasons,sleeve,benchmark_symbol,benchmark_mark,benchmark_mark_text:benchmark_mark::text,mark,mark_text:mark::text,issued_at,size",
    )
    .eq("user_id", userId)
    .lte("issued_at", firstDue)
    .order("issued_at")
    .limit(500);
  if (error) throw new Error(`invest_call_scores_read:${error.message}`);
  const rows = [] as Record<string, unknown>[];
  for (const row of (data ?? []) as unknown as ScoreCallRow[]) {
    const ageDays = (now.getTime() - Date.parse(row.issued_at)) / 86_400_000;
    for (const h of SCORE_HORIZONS) {
      if (ageDays < DAYS[h]) continue;
      const shaped = scoreShape(row, h, snapshots, now);
      if (shaped) rows.push(shaped as unknown as Record<string, unknown>);
    }
  }
  if (!rows.length) return 0;
  const { error: writeErr, data: written } = await sb
    .from("invest_call_scores")
    .upsert(rows, {
      onConflict: "call_id,horizon_months",
      ignoreDuplicates: true,
    })
    .select("id");
  if (writeErr) throw new Error(`invest_call_scores_write:${writeErr.message}`);
  return written?.length ?? 0;
}
