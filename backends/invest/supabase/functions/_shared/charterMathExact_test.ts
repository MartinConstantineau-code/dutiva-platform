import { assertEquals } from "jsr:@std/assert";
import {
  fundedRatio,
  fundedRatioExact,
  monthlyContributionsExact,
  futureValueExact,
  requiredReturn,
  requiredReturnExact,
} from "../../../src/data/charterMath.ts";
import { decPow } from "../../../src/data/fx.ts";
import type { CharterGoal } from "../../../src/data/charterTypes.ts";

const NOW = new Date("2026-01-01T00:00:00.000Z");
const ONE_AVERAGE_YEAR = "2027-01-01T06:00:00.000Z";

function goal(balance: number, target: number): CharterGoal {
  return {
    id: "g1",
    name: "exactly funded",
    targetReal: target,
    targetDate: ONE_AVERAGE_YEAR,
    priority: "essential",
    flexibility: "fixed",
    accounts: [],
    assignedBalance: balance,
    monthlyContribution: 0,
    notes: "",
  };
}

Deno.test("required return solves an exact one-year rate without binary error", () => {
  assertEquals(requiredReturn(goal(100, 107), NOW), { kind: "rate", pct: 7 });
});

Deno.test("funded ratio is exactly one at an exact one-year boundary", () => {
  assertEquals(fundedRatio(goal(1000, 1070), 7, NOW), 1);
});

Deno.test("fixed-decimal powers and fractional projection values keep their decimal representation", () => {
  assertEquals(decPow("2", "0.5"), "1.4142135623730950488016887242");
  assertEquals(decPow("-2", "3"), "-8");
  assertEquals(decPow("100", "0.5"), "10");
  assertEquals(decPow("0.01", "0.5"), "0.1");
  assertEquals(
    futureValueExact(100, 0, "0.07", "0.5"),
    "103.44080432788600469738599443",
  );
  assertEquals(requiredReturnExact(goal(100, 107), NOW), { kind: "rate", pct: "7" });
  assertEquals(fundedRatioExact(goal(1000, 1070), 7, NOW), "1");
});

Deno.test("weekly contributions annualize in one fixed-decimal calculation", () => {
  assertEquals(
    monthlyContributionsExact({
      amount: 523645.45941423584,
      frequency: "weekly",
      source: "pay",
      waterfall: [],
      deployment: "split",
      windfallMonths: 0,
      broker: "",
      orderTypeRule: "",
    }),
    "2269130.3241283553066666666666666667",
  );
});
