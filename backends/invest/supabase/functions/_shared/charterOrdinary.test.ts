/**
 * The ordinary-clauses corpus — the other side of the probe. Every
 * clause in testdata/charterOrdinaryClauses.json is a clause a holder
 * or Tally would really write, and every one must FILE (null) — a
 * change that fixes a probe case by refusing ordinary Charter prose
 * fails here instead of shipping. A flag is fine — D33's review is
 * the control for what a heuristic can't judge; a refusal is not.
 * At least three clauses per article in EN and FR, including fees per
 * year, contributions per month, drawdown/drop percentages,
 * emergency-floor amounts, goal targets with dates and trim/band
 * thresholds.
 *
 * Exception, honest and by design: A3's whole subtree (rehearsal —
 * the risk profile) is never draftable, so its three ordinary clauses
 * answer `risk_profile`, which IS the expected outcome there.
 */
import { assertEquals } from "jsr:@std/assert";
import cases from "./testdata/charterOrdinaryClauses.json" with { type: "json" };
import { ARTICLE_KEYS, emptyCharterBody, normalizeBody } from "../../../src/data/charterRules.ts";
import { RULES_PACK } from "../../../src/data/rulesPack.ts";
import {
  bodySymbols,
  charterClauseVerdict,
  setAtPath,
  type CharterClausePayload,
} from "../../../src/data/charterInterview.ts";
import type { CharterBody } from "../../../src/data/charterTypes.ts";

/* Same populated draft the probe reads — the corpus shares it so the
   two run on identical footing. */
const fixtureBody = (): CharterBody => {
  const b = emptyCharterBody();
  b.goals = [
    {
      id: "g1",
      name: "Retire",
      targetReal: 1_000_000,
      targetDate: "2045-01-01",
      priority: "essential",
      flexibility: "fixed",
      accounts: ["rrsp"],
      assignedBalance: 0,
      monthlyContribution: 0,
      notes: "",
    },
  ];
  b.accounts = [
    {
      type: "tfsa",
      held: true,
      job: "",
      goalIds: [],
      roomAvailable: null,
      contributedThisYear: null,
      foreignCost: null,
      t1135Reminder: false,
    },
    {
      type: "rrsp",
      held: true,
      job: "",
      goalIds: [],
      roomAvailable: null,
      contributedThisYear: null,
      foreignCost: null,
      t1135Reminder: false,
    },
  ];
  b.allocation.otherThemeCapPct = 15;
  b.position.emergencyFloorMonths = 3;
  b.allocation.assetClasses.us_equity = 40;
  b.allocation.sleeves.conviction.targetPct = 20;
  b.allocation.sleeves.conviction.band = { type: "abs", width: 15 };
  b.allocation.themes = [
    { id: "t1", name: "AI", capPct: 10, symbols: ["NVDA"], partial: {}, reason: "" },
  ];
  b.positions.letRun = [{ symbol: "XEQT", reason: "", until: "2030-01-01" }];
  b.positions.ownRules = [{ id: "o1", text: "one theme at a time", reason: "" }];
  b.behaviour.precommitments = [{ id: "p1", drawdownPct: 20, myWords: "hold" }];
  b.behaviour.coolingOffHours = 24;
  b.behaviour.guardrails.maxOutOfPlanPerMonth = 3;
  b.costsRisks.risks = [{ id: "r1", covered: false, note: "market drop" }];
  b.costsRisks.feeBudgetPct = 1;
  return normalizeBody(b);
};

/* A3 is the rehearsal — the risk profile itself, never draftable:
   its clauses answer risk_profile, not file. Everything else must
   file. */
const EXPECTED: Record<string, string | null> = {
  "a3 rehearsal date": "risk_profile",
  "a3 rehearsal answers": "risk_profile",
  "a3 rehearsal reason": "risk_profile",
  /* A fixture limit verdict is fine — 6 months of windfall parking
     against the fixture's 6 answers loosened (a value verdict, never
     a prose refusal). */
  "A7 windfall": "loosened",
  "A7 windfall FR": "loosened",
};

Deno.test("ordinary clauses corpus — every clause a holder writes files", () => {
  const body = fixtureBody();
  const misses: string[] = [];
  for (const c of cases as unknown as [
    string,
    string,
    string,
    unknown,
    string,
    (Record<string, string> & { set?: Record<string, unknown> })?,
  ][]) {
    const [name, article, field, value, text, opts] = c;
    const payload: CharterClausePayload = {
      article,
      field,
      value,
      text,
      ...(opts ?? {}),
    };
    let caseBody = body;
    if (opts?.set) {
      caseBody = structuredClone(body);
      for (const [p, v] of Object.entries(opts.set)) caseBody = setAtPath(caseBody, p, v);
    }
    const got = charterClauseVerdict(payload, {
      articleKeys: ARTICLE_KEYS as Record<string, string[]>,
      currentBody: caseBody,
      pack: { version: RULES_PACK.version, retrieved: RULES_PACK.retrieved },
      symbols: bodySymbols(caseBody),
    });
    const want = EXPECTED[name] ?? null;
    if (got !== want) misses.push(`${name}: got ${got ?? "filed"}, want ${want ?? "filed"}`);
  }
  assertEquals(misses, []);
});
