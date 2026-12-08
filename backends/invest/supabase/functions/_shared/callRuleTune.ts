/**
 * Call-rule feedback (ADR-0036): once a directional call rule keeps
 * losing to doing nothing across several measured calls, file one
 * rule_tune review card. The card carries the evidence; it never edits a
 * Charter or the engine by itself.
 */
import type { SupabaseClient } from "jsr:@supabase/supabase-js@2";

export const RULE_TUNE_MIN_CALLS = 3;
export const RULE_TUNE_NEGATIVE_RATIO = 0.75;

export interface CallScoreTuneRow {
  call_id: string;
  horizon_months: number;
  reasons?: unknown;
  excess_vs_doing_nothing_pct?: number | string | null;
  measured_at: string;
}

export interface RulePerformance {
  rule: string;
  measuredCalls: number;
  negativeCalls: number;
  averageExcessPct: number;
}

const num = (x: unknown): number | null => {
  const n = Number(x);
  return Number.isFinite(n) ? n : null;
};
const reasonCodes = (value: unknown): string[] =>
  Array.isArray(value)
    ? value.filter((r): r is string => typeof r === "string" && r.length > 0)
    : [];

/** Latest horizon per call, then the rules whose measured calls keep losing. */
export function underperformingCallRules(rows: CallScoreTuneRow[]): RulePerformance[] {
  const latest = new Map<string, CallScoreTuneRow>();
  for (const row of rows) {
    const prev = latest.get(row.call_id);
    if (
      !prev ||
      row.horizon_months > prev.horizon_months ||
      (row.horizon_months === prev.horizon_months && row.measured_at > prev.measured_at)
    ) {
      latest.set(row.call_id, row);
    }
  }
  const byRule = new Map<string, { calls: Map<string, number> }>();
  for (const row of latest.values()) {
    const excess = num(row.excess_vs_doing_nothing_pct);
    if (excess === null) continue;
    for (const rule of new Set(reasonCodes(row.reasons))) {
      const bucket = byRule.get(rule) ?? { calls: new Map<string, number>() };
      // A call counts once per rule even if duplicate score rows arrive.
      bucket.calls.set(row.call_id, excess);
      byRule.set(rule, bucket);
    }
  }
  const out: RulePerformance[] = [];
  for (const [rule, bucket] of byRule) {
    const values = [...bucket.calls.values()];
    if (values.length < RULE_TUNE_MIN_CALLS) continue;
    const negative = values.filter((v) => v < 0).length;
    if (negative / values.length < RULE_TUNE_NEGATIVE_RATIO) continue;
    const average = values.reduce((a, b) => a + b, 0) / values.length;
    if (average >= 0) continue;
    out.push({
      rule,
      measuredCalls: values.length,
      negativeCalls: negative,
      averageExcessPct: Number(average.toFixed(2)),
    });
  }
  return out.sort((a, b) => a.averageExcessPct - b.averageExcessPct);
}

const RULE_NAMES: Record<string, { en: string; fr: string }> = {
  entry_open: { en: "entry rule", fr: "règle d’entrée" },
  below_trailing_line: { en: "trailing-line rule", fr: "règle de la ligne de suivi" },
  over_market_cap: { en: "market-cap trim rule", fr: "règle de réduction par capitalisation" },
  trim_ladder: { en: "trim ladder", fr: "échelle de réduction" },
  trend_break: { en: "trend-break rule", fr: "règle de cassure de tendance" },
  thesis_broken: { en: "broken-check-up exit rule", fr: "règle de sortie pour bilan rompu" },
};

function ruleName(rule: string): { en: string; fr: string } {
  return (
    RULE_NAMES[rule] ?? {
      en: `${rule.replaceAll("_", " ")} rule`,
      fr: `règle ${rule.replaceAll("_", " ")}`,
    }
  );
}

/** Files at most one review card per underperforming call rule, ever. */
export async function callRuleTunePass(sb: SupabaseClient, userId: string): Promise<number> {
  const { data, error } = await sb
    .from("invest_call_scores")
    .select("call_id,horizon_months,reasons,excess_vs_doing_nothing_pct::text,measured_at")
    .eq("user_id", userId)
    .order("measured_at", { ascending: false })
    .limit(1000);
  if (error) throw new Error(`invest_call_scores_tune_read:${error.message}`);
  const candidates = underperformingCallRules((data ?? []) as unknown as CallScoreTuneRow[]);
  let written = 0;
  for (const candidate of candidates) {
    const dedupeKey = `rule_tune:calls:${candidate.rule}:calls_underperform`;
    const { data: existing } = await sb
      .from("agent_suggestions")
      .select("id")
      .eq("user_id", userId)
      .eq("dedupe_key", dedupeKey)
      .limit(1);
    if (existing?.length) continue;
    const name = ruleName(candidate.rule);
    const payload = {
      callRule: candidate.rule,
      reason: "calls_underperform",
      measuredCalls: candidate.measuredCalls,
      negativeCalls: candidate.negativeCalls,
      averageExcessVsDoingNothingPct: candidate.averageExcessPct,
      minimumCalls: RULE_TUNE_MIN_CALLS,
      negativeRatio: RULE_TUNE_NEGATIVE_RATIO,
    };
    const { error: insertErr } = await sb.from("agent_suggestions").insert({
      user_id: userId,
      kind: "rule_tune",
      status: "pending",
      title:
        `The ${name.en} keeps losing to doing nothing ` +
        `(${candidate.measuredCalls} measured calls)`,
      title_fr:
        `La ${name.fr} perd face à l’inaction ` + `(${candidate.measuredCalls} appels mesurés)`,
      payload,
      dedupe_key: dedupeKey,
    });
    if (!insertErr) written++;
  }
  return written;
}
