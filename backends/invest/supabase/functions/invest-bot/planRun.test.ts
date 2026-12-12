import { assertEquals } from "jsr:@std/assert";
import { planRun } from "../../../src/data/planRun.ts";
import type { InvestAccount, InvestStrategy, StrategyRule } from "../../../src/data/types.ts";

function account(cashBalance: string): InvestAccount {
  return {
    id: "a1",
    userId: "u1",
    name: "Paper",
    kind: "paper",
    baseCurrency: "CAD",
    cashBalance,
    status: "active",
    createdAt: "2026-01-01T00:00:00Z",
  };
}

function strategy(rule: StrategyRule): InvestStrategy {
  return {
    id: "s1",
    userId: "u1",
    name: "Cash watch",
    description: "",
    rules: [rule],
    enabled: true,
    cadence: "daily",
    scope: { watchlist: false, symbols: [] },
    notify: { inApp: true },
    multiMatch: "each",
    template: "",
    lastEvaluatedAt: null,
    createdAt: "2026-01-01T00:00:00Z",
  };
}

function run(rule: StrategyRule) {
  return planRun({
    strategy: strategy(rule),
    positions: [],
    watchSymbols: new Map(),
    snapshots: new Map(),
    accounts: [account("1500")],
    fxRates: new Map(),
    baseCurrency: "CAD",
    suppressedSignalKeys: new Set(),
    openDraftKeys: new Set(),
    now: new Date("2026-12-01T12:00:00Z"),
  });
}

Deno.test("an insight-severity rule writes the overnight insight kind", () => {
  const plan = run({
    id: "r1",
    type: "signal",
    severity: "insight",
    metric: "cash_above",
    op: "gt",
    value: 1000,
    title: "Cash above 1000",
  });
  assertEquals(plan.signals.map((s) => s.kind), ["insight"]);
});

Deno.test("an alert-severity rule stays an alert", () => {
  const plan = run({
    id: "r1",
    type: "signal",
    severity: "alert",
    metric: "cash_above",
    op: "gt",
    value: 1000,
    title: "Cash above 1000",
  });
  assertEquals(plan.signals.map((s) => s.kind), ["alert"]);
});
