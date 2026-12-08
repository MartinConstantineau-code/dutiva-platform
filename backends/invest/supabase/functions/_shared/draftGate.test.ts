import { assertEquals } from "jsr:@std/assert";
import { countBareCurrency, countPortfolioBreaks, countProseRuleMismatch } from "./chat.ts";
import { draftFlags } from "./draftGate.ts";

/* The AMAT draft from review: prose says 7% and $445, the rules hold 8%
   and a 52-week-low level, and one deal-breaker watches portfolio weight. */
const AMAT = {
  thesis:
    "I own Applied Materials because chip factories depend on its machines to expand output. I would reconsider if shares trade below $445 for several months. I watch daily moves that fall more than 7%.",
  thesisFr: "Je détiens Applied Materials parce que les usines de puces dépendent de ses machines.",
  symbol: "AMAT",
  assetClass: "equity",
  intent: "growth",
  breakRules: [
    {
      title: "share price falls below the fifty two week low",
      metric: "price",
      op: "lt",
      value: 398,
    },
    {
      title: "portfolio weight drops more than two percent",
      metric: "weight_pct",
      op: "lt",
      value: 2,
    },
  ],
  driftRules: [
    {
      title: "daily move falls more than eight percent",
      metric: "day_change_pct",
      op: "lt",
      value: -8,
    },
  ],
};

Deno.test("countBareCurrency: '$445' counts, 'US$445' and 'CA$1,090' don't", () => {
  assertEquals(countBareCurrency("below $445 and US$445 or CA$1,090"), 1);
});

Deno.test("countProseRuleMismatch: a threshold the rules don't hold", () => {
  assertEquals(countProseRuleMismatch(AMAT.thesis, [398, 2, -8]), 2); // $445 and 7%
  assertEquals(countProseRuleMismatch("I watch days that fall more than 8%.", [-8]), 0);
  // A figure in a sentence with no threshold words is a description, not a level.
  assertEquals(countProseRuleMismatch("It makes up 12% of my portfolio.", [-8]), 0);
});

Deno.test("countPortfolioBreaks: weight and cash aren't deal-breakers", () => {
  assertEquals(countPortfolioBreaks(AMAT.breakRules), 1);
  assertEquals(countPortfolioBreaks(AMAT.driftRules), 0);
});

Deno.test("draftFlags: the AMAT draft earns every new flag", () => {
  const { flags } = draftFlags(
    { kind: "draft-thesis", input: { symbol: "AMAT" } },
    JSON.stringify({ text: AMAT.thesis, fields: AMAT }),
  );
  for (const f of ["rules_disagree:2", "portfolio_deal_breaker:1", "bare_currency:1"]) {
    assertEquals(flags.includes(f), true, `${f} in ${flags.join(" ")}`);
  }
});

Deno.test("checks: a draft with only business checks is evaluable; wording is flagged", () => {
  const fields = {
    ...AMAT,
    breakRules: [],
    driftRules: [],
    checks: [
      { bucket: "break", question: "Do its managers still expect next year to grow?" },
      { bucket: "drift", question: "The share price stays above US$300" },
    ],
  };
  const { flags } = draftFlags(
    { kind: "draft-thesis", input: { symbol: "AMAT" } },
    JSON.stringify({ text: AMAT.thesis, fields }),
  );
  assertEquals(flags.includes("no_evaluable_rules"), false);
  assertEquals(flags.includes("check_wording:1"), true, flags.join(" "));
});

Deno.test(
  "D17: a draft's price rules are flagged for Alerts, and missing parts as not ready",
  () => {
    const { flags } = draftFlags(
      { kind: "draft-thesis", input: { symbol: "AMAT" } },
      JSON.stringify({ text: AMAT.thesis, fields: AMAT }),
    );
    // AMAT's fixture carries number rules and no drivers or triggers.
    assertEquals(
      flags.some((f) => f.startsWith("price_rules_moved:")),
      true,
      flags.join(" "),
    );
    const notReady = flags.find((f) => f.startsWith("not_ready:"));
    assertEquals(notReady?.includes("L3") && notReady?.includes("L6"), true, notReady);
  },
);

Deno.test("D17: the holder's own levels in the prose are not invented figures", () => {
  const fields = {
    thesis:
      "I own it for the long run. I'd reconsider if gross margin falls below 47% for two quarters. I expect drops of 30% to 50% and won't sell on a drop alone.",
    thesisFr: "Je le détiens pour longtemps.",
    checks: [{ bucket: "break", question: "Is gross margin at or above 47%?", threshold: 47 }],
    expectedDrawdown: { minPct: 30, maxPct: 50 },
  };
  const { flags } = draftFlags(
    { kind: "draft-thesis", input: { symbol: "AMAT", context: { price: 180 } } },
    JSON.stringify({ text: fields.thesis, fields }),
  );
  for (const bad of ["unverified_figures", "rules_disagree", "advice_wording", "check_wording"]) {
    assertEquals(
      flags.some((f) => f.startsWith(bad)),
      false,
      `${bad} in ${flags.join(" ")}`,
    );
  }
});
