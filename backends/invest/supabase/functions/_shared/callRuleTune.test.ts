import { assertEquals } from "jsr:@std/assert";
import { underperformingCallRules, type CallScoreTuneRow } from "./callRuleTune.ts";

const row = (
  callId: string,
  horizon: number,
  reasons: string[],
  excess: number | string | null,
): CallScoreTuneRow => ({
  call_id: callId,
  horizon_months: horizon,
  reasons,
  excess_vs_doing_nothing_pct: excess,
  measured_at: "2026-12-01T00:00:00Z",
});

Deno.test("rule feedback: repeated losses file one underperforming rule", () => {
  const out = underperformingCallRules([
    row("c1", 1, ["entry_open"], -4),
    row("c2", 1, ["entry_open"], -2),
    row("c3", 1, ["entry_open"], -1),
  ]);
  assertEquals(out, [
    { rule: "entry_open", measuredCalls: 3, negativeCalls: 3, averageExcessPct: "-2.33" },
  ]);
});

Deno.test("rule feedback: mixed results and too few calls stay quiet", () => {
  assertEquals(
    underperformingCallRules([
      row("c1", 1, ["entry_open"], -4),
      row("c2", 1, ["entry_open"], -2),
      row("c3", 1, ["entry_open"], 5),
    ]),
    [],
  );
  assertEquals(
    underperformingCallRules([row("c1", 1, ["entry_open"], -4), row("c2", 1, ["entry_open"], -2)]),
    [],
  );
});

Deno.test("rule feedback: only a call's longest horizon counts", () => {
  const out = underperformingCallRules([
    row("c1", 1, ["entry_open"], -8),
    row("c1", 3, ["entry_open"], 8),
    row("c2", 1, ["entry_open"], -2),
    row("c3", 1, ["entry_open"], -1),
  ]);
  assertEquals(out, []);
});

Deno.test("rule feedback: hold and wait carry no doing-nothing alpha", () => {
  assertEquals(
    underperformingCallRules([
      row("c1", 1, ["entry_open"], null),
      row("c2", 1, ["entry_open"], null),
      row("c3", 1, ["entry_open"], null),
    ]),
    [],
  );
});

Deno.test("rule feedback keeps negative and average tests in exact decimal arithmetic", () => {
  // Exactly this is negative by four 28th decimal digits: the three losing
  // thirds are 0.9999999999999999999999999999 against a positive
  // 0.9999999999999999999999999996. Binary floating point loses the digits
  // and calls the sum zero.
  const third = "-0.3333333333333333333333333333";
  const offset = "0.9999999999999999999999999996";
  const out = underperformingCallRules([
    row("c1", 1, ["entry_open"], third),
    row("c2", 1, ["entry_open"], third),
    row("c3", 1, ["entry_open"], third),
    row("c4", 1, ["entry_open"], offset),
  ]);
  assertEquals(out.length, 1);
  assertEquals(out[0].negativeCalls, 3);
  assertEquals(out[0].averageExcessPct, "0");
});
