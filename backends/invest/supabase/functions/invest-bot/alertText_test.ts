import { assertEquals } from "jsr:@std/assert";
import type { PlannedSignal } from "../../../src/data/planRun.ts";
import { alertText } from "./handler.ts";

const sig = (over: Partial<PlannedSignal> = {}): PlannedSignal => ({
  kind: "alert",
  symbol: "SHOP.TO",
  assetClass: "equity",
  ruleIdent: "r1",
  ruleTitle: "Price floor",
  observed: "81.23456",
  score: 1,
  dedupeKey: "d1",
  inFeed: true,
  evalDetail: {
    ruleIdent: "r1",
    title: "Price floor",
    metric: "price",
    op: "lt",
    value: 100,
    observed: "81.23456",
    symbol: "SHOP.TO",
  },
  ...over,
});

Deno.test("alertText writes the condition and today's number in both languages", () => {
  assertEquals(alertText(sig()), {
    en: "SHOP.TO — The price is below 100. Today it's 81.23.",
    fr: "SHOP.TO — Le cours est sous 100. Aujourd'hui : 81,23.",
  });
});

Deno.test("alertText folds a vacuous percent floor away", () => {
  const text = alertText(sig({
    evalDetail: {
      ruleIdent: "r1",
      title: "Drop",
      metric: "day_change_pct",
      op: "between",
      value: -9999,
      value2: -5,
      observed: "-26.770307793345008",
      symbol: "SHOP.TO",
    },
    observed: "-26.770307793345008",
  }));
  assertEquals(text.en, "SHOP.TO — Today's change is below -5.0%. Today it's -26.8%.");
});
