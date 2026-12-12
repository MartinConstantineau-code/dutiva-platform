import { assertEquals } from "jsr:@std/assert";
import { isSweepRunSummary, sweepHealthFrom } from "./health.ts";

const NOW = new Date("2026-12-09T20:00:00Z");
const ago = (hours: number) => new Date(NOW.getTime() - hours * 3_600_000).toISOString();
const row = (hours: number, status: string, summary = "run-all: 0 signals, 0 drafts") => ({
  created_at: ago(hours),
  status,
  summary,
});

Deno.test("sweep health: a fresh ok run is ok", () => {
  const h = sweepHealthFrom([row(13, "ok")], NOW);
  assertEquals(h.ok, true);
  assertEquals(h.fresh, true);
  assertEquals(h.failedLast48h, 0);
});

Deno.test("sweep health: silence over 30 hours is not ok", () => {
  const h = sweepHealthFrom([row(31, "ok")], NOW);
  assertEquals(h.ok, false);
  assertEquals(h.fresh, false);
});

Deno.test("sweep health: no rows at all is not ok", () => {
  const h = sweepHealthFrom([], NOW);
  assertEquals(h.ok, false);
  assertEquals(h.latestRunAt, null);
});

Deno.test("sweep health: one failed sweep in the window is not ok, however fresh", () => {
  const h = sweepHealthFrom(
    [row(2, "ok"), row(5, "failed", "run-all failed")],
    NOW,
  );
  assertEquals(h.ok, false);
  assertEquals(h.failedLast48h, 1);
});

Deno.test("sweep health: partial runs do not fail the switch", () => {
  const h = sweepHealthFrom([row(1, "partial"), row(2, "ok")], NOW);
  assertEquals(h.ok, true);
  assertEquals(h.runsLast48h, 2);
});

Deno.test("sweep health: manual and unrelated audit rows are not sweep evidence", () => {
  const h = sweepHealthFrom(
    [
      row(1, "ok", "sync: 4 marks re-quoted"),
      row(2, "failed", "sync failed"),
      row(3, "ok", "run: 1 signals, 0 drafts, 0 suggestions"),
      row(31, "ok"),
    ],
    NOW,
  );
  assertEquals(h.latestRunAt, ago(31));
  assertEquals(h.fresh, false);
  assertEquals(h.failedLast48h, 0);
  assertEquals(h.runsLast48h, 1);
  assertEquals(h.ok, false);
});

Deno.test("sweep health: only run-all summaries count as cron sweeps", () => {
  assertEquals(isSweepRunSummary("run-all: 0 signals, 0 drafts"), true);
  assertEquals(isSweepRunSummary("run-all failed"), true);
  assertEquals(isSweepRunSummary("run: 0 signals, 0 drafts, 0 suggestions"), false);
  assertEquals(isSweepRunSummary("sync: 1 marks re-quoted"), false);
  assertEquals(isSweepRunSummary("accept-suggestion thesis eval failed"), false);
});
