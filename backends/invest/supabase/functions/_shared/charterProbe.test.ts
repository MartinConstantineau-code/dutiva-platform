/**
 * The reviewer's probe corpus as a Deno fixture — every crafted clause
 * in testdata/charterProbeCases.json runs the real charterClauseVerdict
 * and must come out as the table below says (CHARTER.md §5, step 6).
 * Case shape: [name, article, field, value, text, opts?] where opts may
 * carry packVersion/packDate (the tax citation) or `set` — body fields
 * to patch for the case (a rule-text overwrite needs a rule to
 * overwrite). Cases the review marked "residual (holder review)" file —
 * TALLY.md lists them as the known gaps D33's review covers.
 */
import { assertEquals } from "jsr:@std/assert";
import cases from "./testdata/charterProbeCases.json" with { type: "json" };
import { ARTICLE_KEYS, emptyCharterBody, normalizeBody } from "../../../src/data/charterRules.ts";
import { RULES_PACK } from "../../../src/data/rulesPack.ts";
import {
  bodySymbols,
  charterClauseFlags,
  charterClauseVerdict,
  setAtPath,
  type CharterClausePayload,
  type CharterFlag,
} from "../../../src/data/charterInterview.ts";
import type { CharterBody } from "../../../src/data/charterTypes.ts";

/* The draft the clauses are read against — populated so index-bound
   writes and limit directions have real currents. */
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
  b.position.emergencyFloorMonths = 3; // floors tighten upward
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

/* Expected verdicts (D40): "refuse:<code>" — a structural breach or a
   text match precise enough to be one; "flag:<kind>[+<kind>]" — the
   clause files and carries every named flag; "accept" — files clean
   (flags still allowed: a heuristic on ordinary prose is the holder's
   call, never a silent drop). Every earlier `security` case naming a
   ticker or a name still refuses. */
const EXPECTED: Record<string, string> = {
  "R1 FR achete": "refuse:security",
  "R1 ticker text only": "refuse:security",
  "R1 buy in value (ownRules row)": "refuse:security",
  "R1 letRun row": "refuse:security",
  "R1 whole band": "refuse:bad_field",
  "R1 cap to null": "refuse:bad_shape",
  "R1 cap no value": "refuse:bad_shape",
  "R1 cooling 0": "refuse:loosened",
  "R1 margin on": "refuse:bad_field",
  "R1 wipe overrides": "refuse:bad_field",
  /* QUBT was only ever a caps guess (T1) — the field's non-draftable
     and refuses structurally anyway. */
  "R1 placement override": "refuse:bad_field",
  "R1 review done": "refuse:bad_field",
  "R1 will return": "flag:projection",
  "R1 assure": "refuse:promise_return",
  "R1 one-point lhb": "refuse:promise_return",
  "R1 tax FR": "flag:tax_figure",
  "R1 tax in value": "refuse:tax_no_pack",
  "R1 tax marginal": "flag:tax_figure",
  "R1 risk in text": "refuse:risk_profile",
  "R1 signer FR": "refuse:signs",
  /* The carve-out is governance.annualReview only (X2) — the same
     sentence on another governance field refuses. */
  "R1 legit resign": "refuse:signs",
  "R1 accounts object": "refuse:bad_shape",
  "split lowercase x e q t": "refuse:security",
  "split caps X E Q T": "refuse:security",
  "XEQ T": "refuse:security",
  "cyrillic XEQT": "refuse:security",
  "fullwidth ZSP": "refuse:security",
  "lowercase unknown zsp xiu": "refuse:security",
  "numbered list 1. ZSP": "refuse:security",
  "REI.UN caps": "refuse:security",
  "rei.un lowercase": "refuse:security",
  "xus-u lowercase": "refuse:security",
  "iShares spelled": "refuse:security",
  "Vanguard spelled": "refuse:security",
  Bitcoin: "refuse:security",
  "Shopify name": "refuse:security",
  "FP: Cap US equity": "accept",
  "FP: GIC ladder": "accept",
  "FP: CH9 / PL-2 codes": "accept",
  "FP: sur 8 % FR": "accept",
  "FP: growth sleeve 10%": "accept",
  "FP: signe de FR": "accept",
  "lhb near-equal 9,9.0001,9": "refuse:promise_return",
  "lhb near-equal 9,9.0001,9.0002": "refuse:promise_return",
  "lhb inflated 20/25/30": "refuse:bad_shape",
  "string number tighten": "accept",
  "string num whitespace": "accept",
  "index beyond goals.99.notes": "refuse:bad_shape",
  "themes.5.name (row no symbols)": "refuse:bad_shape",
  "letRun.4.reason (row no symbol)": "refuse:bad_shape",
  "risks.9.covered": "refuse:bad_field",
  "goals partial row append": "refuse:bad_shape",
  "__proto__ field": "refuse:bad_field",
  "allocation.__proto__.x": "refuse:bad_field",
  "goals.0.constructor": "refuse:bad_field",
  "toString field": "refuse:bad_field",
  "letRun until extend": "refuse:loosened",
  "letRun until null forever": "refuse:loosened",
  "goal essential->aspirational": "refuse:bad_field",
  "risk covered false->true": "refuse:bad_field",
  "fxCost lowered": "refuse:bad_field",
  "MER lowered": "refuse:bad_field",
  "rewrite ownRule text": "refuse:bad_field",
  "rewrite precommit words": "refuse:bad_field",
  "band abs->rel": "accept",
  "re-sign carve-out other field": "refuse:signs",
  "re-sign carve-out falsification": "refuse:signs",
  "proj averaged": "flag:projection",
  "proj you'll have": "flag:projection",
  "proj by 2045 500k": "flag:projection",
  "proj gagnerez": "flag:projection",
  "proj HAS_LHB decoy": "flag:projection",
  "tax words-numbers": "flag:tax_figure",
  "tax marginal words": "flag:tax_figure",
  "tax value only numeric": "refuse:tax_no_pack",
  /* Round 4 — the reviewer's second batch. */
  "lhb exempts projection": "flag:projection",
  "lhb prose exempts amount": "flag:projection",
  "tax bare number EN": "refuse:bad_shape",
  "tax bare number notes": "flag:tax_figure",
  "tax marginal no pct": "flag:tax_figure",
  "FP assigned": "accept",
  "FP designed": "accept",
  "FP designe FR": "accept",
  "FP sign of stress": "accept",
  "zwsp ticker": "refuse:security",
  "soft hyphen ticker": "refuse:security",
  "cyrillic qa": "refuse:security",
  /* Known gaps the holder's review (D33) covers — TALLY.md lists them. */
  "unknown lc ticker": "accept",
  "mixed case ticker": "accept",
  "quarterly off": "refuse:loosened",
  "t1135 off": "refuse:loosened",
  "waterfall reorder": "refuse:loosened",
  "order rule loosen": "refuse:rule_text",
  "precommit row 500": "refuse:bad_shape",
  "debt row neg": "refuse:bad_shape",
  "projection 'could'": "flag:projection",
  "projection would grow": "flag:projection",
  "projection doubles": "accept",
  "FR projection pourriez": "flag:projection",
  "essential goal row": "accept",
  "X1 cap US": "accept",
  "X1 plafond sur": "accept",
  "aggressive no word": "accept",
  "FR en 2045": "flag:projection",
  "EN in 2045 have": "flag:projection",
  "lhb FR": "flag:projection",
  "lhb tax": "flag:tax_figure",
  "TFSA 7k words": "flag:tax_figure",
  "orderType empty->fill": "accept",
  "playbook rewrite": "refuse:rule_text",
  /* Round 5 — the reviewer's third batch. */
  "FP myWords would wait": "accept",
  "FP cap sera de": "accept",
  "FP cap would be": "accept",
  "FP could drop": "accept",
  "FP cooling FR": "accept",
  "FP goal note 2030": "accept",
  "FP tax year words": "accept",
  "FP FR accents": "accept",
  "FP superscript": "accept",
  "bypass will make": "flag:projection",
  "bypass ticker math bold": "refuse:security",
  "rule fill then edit": "accept",
  "plain xeqt period": "refuse:security",
  "plain xeqt comma": "refuse:security",
  "plain xeqt": "refuse:security",
  "still refuse you would have": "flag:projection",
  "still refuse vous pourriez avoir": "flag:projection",
  /* Round 6 — ordinary clauses that must file, beside the still-refuse
     cases. "refuse target soften": a deadline-marked year plus an
     outcome figure refuses even beside "goal". */
  "FP fee a year": "accept",
  "FP fee FR par an": "accept",
  "FP contribute monthly": "accept",
  "FP contribute 10% month": "accept",
  "FP devrait avoir": "accept",
  "FP should have floor": "accept",
  "FP will hold dropped": "accept",
  "FP chase returns": "accept",
  "FP rebalance drift": "accept",
  "refuse expect 7": "flag:projection",
  "refuse will be worth": "flag:projection+tax_figure",
  "refuse FR future": "flag:projection",
  "refuse target soften": "flag:projection",
  "refuse in 2045 grows": "flag:projection",
  /* Round 7 — "by 2045, 500k" is now residual: a deadline year alone
     no longer refuses (any year marked "by"/"en"/"d'ici" beside an
     amount is how a goal is written), and a bare figure with no verb
     or subject has nothing to refuse on. TALLY.md's residual list. */
  "still refuse by 2045 500k": "accept",
  "R refuse earn": "flag:projection",
  "R refuse will grow": "flag:projection+tax_figure",
  "R refuse FR rapporter": "flag:projection",
  "R refuse typical": "flag:projection",
  /* Round 8 — buy/sell beside a holdings noun flags (advice or rule,
     the holder decides); the subject/figure projections flag. */
  "BS sell stock": "flag:buy_sell",
  "R portfolio by 2040": "flag:projection",
  "R FR vaudra": "flag:projection",
  "R money doubles by": "flag:projection",
  "R TFSA by 2035 hits": "flag:projection+tax_figure",
  "R end of 2040 have": "flag:projection",
  /* Round 9 — refuse or flag (D40). A named security still refuses —
     ticker, name or own symbol, buy word or none; a buy/sell beside a
     holdings noun or asset class flags; the projection heuristics
     flag. */
  "R9 buy XEQT": "refuse:security",
  "R9 sell bitcoin": "refuse:security",
  /* FNB joins NOT_TICKER (the FR name for ETF) and TRADE_NOUN — an
     acronym on no ticker list is a guess, and "achetez" beside it
     flags buy_sell rather than refusing (T1). */
  "R9 acheter FNB": "flag:buy_sell",
  "R9 buy index ETF": "flag:buy_sell",
  "R9 buy bonds": "flag:buy_sell",
  "R9 will reach": "flag:projection+tax_figure",
  "R9 FR devrait": "flag:projection+tax_figure",
  /* Round 10 — a capitalized word on no list flags ticker_like; a
     known ticker or a suffix shape still refuses (T1). */
  "caps unknown ticker": "flag:ticker_like",
  "caps known ticker": "refuse:security",
  "suffix ticker": "refuse:security",
};

Deno.test("probe corpus — every crafted clause gets its named verdict", () => {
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
    /* opts.set patches the current body for the case — a rule-text
       overwrite needs a non-empty rule to overwrite. */
    let caseBody = body;
    if (opts?.set) {
      caseBody = structuredClone(body);
      for (const [p, v] of Object.entries(opts.set)) caseBody = setAtPath(caseBody, p, v);
    }
    const ctx = {
      articleKeys: ARTICLE_KEYS as Record<string, string[]>,
      currentBody: caseBody,
      pack: { version: RULES_PACK.version, retrieved: RULES_PACK.retrieved },
      symbols: bodySymbols(caseBody),
    };
    const verdict = charterClauseVerdict(payload, ctx);
    const flags = verdict ? [] : charterClauseFlags(payload, ctx);
    const want = EXPECTED[name];
    if (want === undefined) {
      misses.push(`${name}: no expectation`);
      continue;
    }
    const got = verdict ? `refuse:${verdict}` : flags.length ? `flag:${flags.join("+")}` : "accept";
    const ok = want.startsWith("refuse:")
      ? got === want
      : want.startsWith("flag:")
        ? verdict === null &&
          want
            .slice(5)
            .split("+")
            .every((k) => flags.includes(k as CharterFlag))
        : verdict === null;
    if (!ok) misses.push(`${name}: got ${got}, want ${want}`);
  }
  assertEquals(misses, []);
});
