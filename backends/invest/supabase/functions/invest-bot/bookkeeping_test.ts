import { assertEquals } from "jsr:@std/assert";
import { applyFill, applySplit, planFillSettlement } from "../../../src/data/bookkeeping.ts";

Deno.test("fill settlement converts a foreign-currency sale exactly into the account currency", () => {
  const plan = planFillSettlement(
    "sell",
    "2",
    "255.10",
    "USD",
    "CAD",
    "0",
    new Map([["USD:CAD", "1.36"]]),
  );
  assertEquals(plan, { ok: true, kind: "deposit", amount: "693.872" });
});

Deno.test("fill settlement fails closed when the foreign-currency conversion is missing", () => {
  const plan = planFillSettlement(
    "buy",
    "2",
    "255.10",
    "USD",
    "CAD",
    "1000",
    new Map(),
  );
  assertEquals(plan, { ok: false, error: "fx_unavailable", detail: "USD:CAD" });
});

Deno.test("a sale keeps exact cost basis and realized gain in the fill's currency", () => {
  const applied = applyFill(
    { quantity: "10", avgCost: "240.00" },
    "sell",
    "2",
    "255.10",
  );
  assertEquals(applied, {
    ok: true,
    quantity: "8",
    avgCost: "240.00",
    realizedPnl: "30.2",
    avgCostAtFill: "240.00",
  });
});

Deno.test("a buy keeps weighted average cost exactly before a later sale", () => {
  const applied = applyFill(
    { quantity: "2", avgCost: "240.00" },
    "buy",
    "2",
    "255.10",
  );
  assertEquals(applied, {
    ok: true,
    quantity: "4",
    avgCost: "247.55",
    realizedPnl: null,
    avgCostAtFill: "240.00",
  });
});

Deno.test("split ratios stay inside the member-input boundary", () => {
  const accepted = applySplit({ quantity: "10", avgCost: "100" }, "1000000000000");
  assertEquals(accepted, {
    ok: true,
    quantity: "10000000000000",
    avgCost: "0.0000000001",
  });
  for (const ratio of [
    "1000000000000.01",
    "1.00000000000000000000000000001",
    "1.00000000000000000000000000000",
    "1 234,5",
    "0",
    "-2",
  ]) {
    assertEquals(applySplit({ quantity: "10", avgCost: "100" }, ratio), {
      ok: false,
      error: "invalid_ratio",
    });
  }
});
