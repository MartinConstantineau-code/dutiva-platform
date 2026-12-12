/**
 * invest-sweep-health — the sweep's dead-man's switch, public on purpose.
 * The daily cron sweep writes `run-all` rows to invest_bot_runs; a sweep
 * that never runs writes nothing, and silence is the failure worth knowing
 * about. Manual syncs, manual runs and unrelated action audits share the
 * table, so they must not count as evidence that the cron is alive. This
 * answers only timestamps and counts — never a symbol, a user id or a word
 * of what ran — so it can be read without a session: the app, a monitor,
 * or a curl. `ok` means the newest sweep run is fresh (the sweep is daily;
 * 30 hours leaves room for a slow morning) and no sweep run in the last two
 * days failed outright.
 */
import { json, serviceClient } from "../_shared/db.ts";

const FRESH_MS = 30 * 3_600_000;
const WINDOW_MS = 48 * 3_600_000;

export interface SweepRunRow {
  created_at: string;
  status: string;
  summary: string;
}

export function isSweepRunSummary(summary: string): boolean {
  return summary === "run-all failed" || summary.startsWith("run-all:");
}

export function sweepHealthFrom(rows: SweepRunRow[], now: Date) {
  const sweeps = rows.filter((r) => isSweepRunSummary(r.summary));
  const latestRunAt = sweeps[0]?.created_at ?? null;
  const failed = sweeps.filter((r) => r.status === "failed").length;
  const fresh = latestRunAt !== null && now.getTime() - new Date(latestRunAt).getTime() < FRESH_MS;
  return {
    ok: fresh && failed === 0,
    latestRunAt,
    fresh,
    failedLast48h: failed,
    runsLast48h: sweeps.length,
  };
}

export async function sweepHealthHandler(
  sb: ReturnType<typeof serviceClient>,
  now = new Date(),
): Promise<Response> {
  const since = new Date(now.getTime() - WINDOW_MS).toISOString();
  const { data, error } = await sb
    .from("invest_bot_runs")
    .select("created_at,status,summary")
    .gte("created_at", since)
    .like("summary", "run-all%")
    .order("created_at", { ascending: false })
    .limit(500);
  if (error) return json({ ok: false, error: "read_failed" }, 200);
  return json(sweepHealthFrom((data ?? []) as SweepRunRow[], now), 200);
}
