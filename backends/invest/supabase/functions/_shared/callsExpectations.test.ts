import { assertEquals } from "jsr:@std/assert";
import { computeCall, type CallAccount, type CallInput } from "../../../src/data/calls.ts";
import type { InvestThesis, MarketSnapshot } from "../../../src/data/types.ts";

const NOW = new Date("2026-12-01T12:00:00Z");

const snap = (over: Partial<MarketSnapshot> = {}): MarketSnapshot => ({
  assetClass: "equity",
  symbol: "AMD",
  price: "110",
  asOf: "2026-11-30",
  prevClose: "109",
  ma50: "105",
  ma200: "95",
  rsi14: "55",
  return7d: null,
  return30d: null,
  vol30d: null,
  week52High: "120",
  week52Low: "70",
  fundamentals: null,
  closes30d: ["100", "104", "108", "110"],
  source: "yahoo",
  quoteName: null,
  userId: null,
  ...over,
});

const thesis = (): InvestThesis => ({
  id: "t1",
  userId: "u1",
  assetClass: "equity",
  symbol: "AMD",
  thesis: "AI compute share gains",
  intent: "core",
  breakRules: [],
  driftRules: [],
  checks: [],
  archetype: "compounder",
  status: "healthy",
  evalDetail: null,
  lastEvaluatedAt: null,
  swot: null,
  reaffirmedAt: "2026-11-20T00:00:00Z",
  createdAt: "2026-01-01T00:00:00Z",
});

const account: CallAccount = {
  id: "a-tfsa",
  name: "TFSA (Wealthsimple)",
  kind: "paper",
  currency: "CAD",
  cashBase: "10000",
  active: true,
};

const input = (over: Partial<CallInput> = {}): CallInput => ({
  symbol: "AMD",
  assetClass: "equity",
  snap: snap(),
  thesis: thesis(),
  position: null,
  bookValueBase: "100000",
  fxToBase: "1.4",
  accounts: [account],
  charter: null,
  sleeveRoomBase: null,
  waitOpen: false,
  now: NOW,
  ...over,
});

const codes = (c: { reasons: { code: string }[] }) => c.reasons.map((r) => r.code);

Deno.test("fragile expectations block a fresh buy before trend entry", () => {
  const c = computeCall(
    input({
      snap: snap({
        fundamentals: {
          forwardPE: 45,
          nextYearEpsGrowthPct: 4,
          numberOfAnalystOpinions: 8,
        },
      }),
    }),
  );
  assertEquals(c.stance, "wait");
  assertEquals(codes(c), ["expectations_stretched"]);
  assertEquals(c.entry, []);
});

Deno.test("favorable expectations support an entry without overriding other gates", () => {
  const c = computeCall(
    input({
      snap: snap({
        fundamentals: {
          forwardPE: 18,
          nextYearEpsGrowthPct: 18,
          numberOfAnalystOpinions: 8,
        },
      }),
    }),
  );
  assertEquals(c.stance, "buy");
  assertEquals(codes(c), ["uptrend", "expectations_supportive", "entry_open"]);
});

Deno.test("unknown equity expectations are named as missing data", () => {
  const c = computeCall(input());
  assertEquals(c.missing.includes("estimates"), true);
});

Deno.test("shape and deep shadow artifacts never change the shallow call gate", () => {
  const fundamentals = {
    forwardPE: 18,
    nextYearEpsGrowthPct: 18,
    numberOfAnalystOpinions: 8,
  };
  const withoutBank = computeCall(input({ snap: snap({ fundamentals }) }));
  const withBank = computeCall(
    input({
      snap: snap({
        fundamentals: {
          ...fundamentals,
          quoteType: "EQUITY",
          sector: "Financial Services",
          industry: "Banks - Diversified",
          priceToBook: 2,
          returnOnEquityPct: 8,
          bankResidualIncomeShadow: {
            modelVersion: "bank_residual_income_shadow_v1",
            status: "supported",
            requiredReturnOnEquityPct: 15.5,
          },
          insurerResidualIncomeShadow: {
            modelVersion: "insurer_residual_income_shadow_v1",
            status: "supported",
            requiredReturnOnEquityPct: 14,
          },
          reitDistributionShadow: {
            modelVersion: "reit_distribution_shadow_v1",
            status: "supported",
            requiredDistributionGrowthPct: 3,
          },
          cyclicalNormalizedEarningsShadow: {
            modelVersion: "cyclical_normalized_earnings_shadow_v1",
            status: "supported",
            requiredNormalizedEarningsGrowthPct: 3.3,
          },
          deepGapShadow: {
            modelVersion: "deep_gap_shadow_v1",
            status: "assessed",
            expectationGap: "favorable",
          },
        },
      }),
    }),
  );
  assertEquals(withBank.stance, withoutBank.stance);
  assertEquals(codes(withBank), codes(withoutBank));
});
