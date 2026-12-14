import { assertEquals } from "jsr:@std/assert";
import { exactSelect, mapGoal } from "../../../src/data/api.ts";
import { evaluateGoal } from "../../../src/data/evaluateGoals.ts";
import { compareOp, observeMetric } from "../../../src/data/rules.ts";
import type {
  InvestGoal,
  MarketSnapshot,
  StrategyRule,
} from "../../../src/data/types.ts";

const precise = "150.1234567890123456789012345678";

Deno.test("exact goal targets ride the PostgREST text aliases", () => {
  assertEquals(
    exactSelect("invest_goals").includes("target_text:target::text"),
    true,
  );
  assertEquals(
    exactSelect("invest_goals").includes("baseline_text:baseline::text"),
    true,
  );
  assertEquals(
    exactSelect("invest_positions").includes(
      "target_weight_pct_text:target_weight_pct::text",
    ),
    true,
  );

  const goal = mapGoal({
    id: "g",
    user_id: "u",
    title: "Exact target",
    metric: "book_value",
    op: "gte",
    target: 150.12345678901235, // what a bare numeric JSON read can retain
    target_text: precise,
    baseline: 100,
    baseline_text: "100.000000000000000001",
    deadline: null,
    status: "on_track",
    eval_detail: null,
    last_evaluated_at: null,
    created_at: "2026-01-01T00:00:00Z",
  });
  assertEquals(goal.target, precise);
  assertEquals(goal.baseline, "100.000000000000000001");
});

Deno.test("rule thresholds compare decimal digits double precision cannot see", () => {
  // Every value is representable at the fixed scale, but the final digit is
  // far below binary floating-point resolution at this magnitude.
  assertEquals(
    Number("150.1234567890123456789012345677") === Number("150.1234567890123456789012345678"),
    true,
  );
  assertEquals(compareOp("150.1234567890123456789012345677", "lt", precise), true);
  assertEquals(compareOp("150.1234567890123456789012345678", "lt", precise), false);
  assertEquals(compareOp("150.1234567890123456789012345679", "gt", precise), true);
  assertEquals(
    compareOp(
      "150.1234567890123456789012345678",
      "between",
      precise,
      "150.1234567890123456789012345679",
    ),
    true,
  );
});

Deno.test("observed prices remain exact decimal text through rule evaluation", () => {
  const rule: StrategyRule = {
    metric: "price",
    op: "gt",
    value: precise,
    title: "exact price",
    type: "signal",
    severity: "alert",
  };
  const snapshot: MarketSnapshot = {
    assetClass: "equity",
    symbol: "EXACT",
    price: precise,
    asOf: "2026-01-01T00:00:00Z",
    prevClose: null,
    ma50: null,
    ma200: null,
    rsi14: null,
    return7d: null,
    return30d: null,
    vol30d: null,
    week52High: null,
    week52Low: null,
    fundamentals: null,
    closes30d: [],
    source: "test",
    quoteName: null,
    userId: null,
  };
  assertEquals(
    observeMetric(rule, {
      snapshot,
      position: null,
      markedBookValue: null,
      bookCash: null,
      baseCurrency: "CAD",
      fxRates: new Map(),
    }),
    precise,
  );
});

Deno.test("goal achievement does not collapse distinct fixed-decimal values", () => {
  const target = "100.000000000000000001";
  const below = "100.000000000000000000";
  assertEquals(Number(target) === Number(below), true);
  const base = {
    id: "g",
    userId: "u",
    title: "Exact target",
    metric: "book_value" as const,
    op: "gte" as const,
    target,
    baseline: null,
    deadline: null,
    status: "on_track" as const,
    evalDetail: null,
    lastEvaluatedAt: null,
    createdAt: "2026-01-01T00:00:00Z",
  };
  const unmet: InvestGoal = { ...base };
  assertEquals(
    evaluateGoal(unmet, below, new Date("2026-01-02T00:00:00Z")).status,
    "on_track",
  );
  assertEquals(
    evaluateGoal(unmet, target, new Date("2026-01-02T00:00:00Z")).status,
    "achieved",
  );
});

Deno.test("goal pace warnings do not collapse precise progress to zero", () => {
  const baseline = "1000000000000000";
  const target = "1000000000000000.000000000000000001";
  assertEquals(Number(target) === Number(baseline), true);
  const goal: InvestGoal = {
    id: "g-pace",
    userId: "u",
    title: "Precise pace",
    metric: "book_value",
    op: "gte",
    target,
    baseline,
    deadline: "2026-05-01T00:00:00Z",
    status: "on_track",
    evalDetail: null,
    lastEvaluatedAt: "2026-01-01T12:00:00Z",
    createdAt: "2026-01-01T00:00:00Z",
  };
  assertEquals(
    evaluateGoal(goal, baseline, new Date("2026-01-31T00:00:00Z")).status,
    "behind",
  );
});
