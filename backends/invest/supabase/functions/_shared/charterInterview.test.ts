/**
 * Deno tests — the Charter interview's mode decision, the §5 allowlist
 * and its limit directions, the normalized text rules, and the compact
 * context's budget cuts (CHARTER.md step 6).
 */
import { assert, assertEquals, assertNotEquals } from "jsr:@std/assert";
import {
  applyClauseValue,
  charterClauseFlags,
  charterClauseVerdict,
  DIRECTION_EXEMPT,
  DRAFTABLE,
  foldText,
  getAtPath,
  hashCharterBody,
  interviewMode,
  KNOWN_TICKERS,
  NEVER_DRAFTABLE,
  normFieldPath,
  NOT_TICKER,
  SECURITY_NAMES,
  setAtPath,
  type CharterClausePayload,
} from "../../../src/data/charterInterview.ts";
import {
  CHARTER_CONTEXT_BUDGET,
  charterContextSummary,
  fitCharterContext,
} from "./charterContext.ts";
import { ARTICLE_KEYS, emptyCharterBody, normalizeBody } from "../../../src/data/charterRules.ts";
import { RULES_PACK } from "../../../src/data/rulesPack.ts";
import type { CharterBody } from "../../../src/data/charterTypes.ts";

/* A populated draft where every limit has room to tighten. */
function sampleBody(): CharterBody {
  const b = emptyCharterBody();
  b.position.emergencyFloorMonths = 6;
  b.position.debtRateThresholdPct = 10;
  b.position.debts = [{ id: "d1", name: "visa", ratePct: 19, balance: 2000 }];
  b.goals = [
    {
      id: "g1",
      name: "House",
      targetReal: 120000,
      targetDate: "2030-01-01",
      priority: "important",
      flexibility: "date_flexible",
      accounts: ["tfsa"],
      assignedBalance: 1000,
      monthlyContribution: 800,
      notes: "",
    },
  ];
  b.accounts = [
    {
      type: "tfsa",
      held: true,
      job: "long-term",
      goalIds: ["g1"],
      roomAvailable: 7000,
      contributedThisYear: 1000,
      foreignCost: null,
      t1135Reminder: false,
    },
  ];
  b.allocation.sleeves.speculation.targetPct = 15;
  b.allocation.sleeves.speculation.band.type = "abs"; // empty() defaults rel — abs can tighten
  b.allocation.sleeves.conviction.targetPct = 25;
  b.allocation.sleeves.core.targetPct = 60;
  b.allocation.speculationAccounts = ["tfsa", "nonreg"];
  b.allocation.themes = [
    { id: "t1", name: "tech", capPct: 12, symbols: ["AAPL"], partial: {}, reason: "x" },
  ];
  b.positions.letRun = [{ symbol: "MSFT", reason: "thesis", until: null }];
  b.positions.trimLadders = [{ symbol: "AAPL", abovePct: 50, trimToPct: 30 }];
  b.positions.ownRules = [{ id: "r1", text: "no margin", reason: "sleep" }];
  b.behaviour.precommitments = [{ id: "p1", drawdownPct: 25, myWords: "buy the list" }];
  b.behaviour.coolingOffHours = 24;
  b.behaviour.guardrails.maxOutOfPlanPerMonth = 4;
  b.behaviour.guardrails.headlineHours = 12;
  b.costsRisks.feeBudgetPct = 1.5;
  b.costsRisks.weightedMerPct = 0.3;
  b.costsRisks.fxCostPct = 0.5;
  b.costsRisks.risks = [{ id: "k1", covered: false, note: "x" }];
  b.governance.falsification = [{ id: "f1", text: "sell if thesis breaks" }];
  return normalizeBody(b);
}

const CTX = {
  articleKeys: ARTICLE_KEYS as Record<string, string[]>,
  currentBody: sampleBody(),
  pack: RULES_PACK,
};

const clause = (over: Partial<CharterClausePayload>): CharterClausePayload => ({
  article: "a5",
  field: "allocation.otherThemeCapPct",
  value: 5,
  reason: "tighter, after last quarter's drift",
  text: "Keep speculative themes under 5% of invested money.",
  ...over,
});

Deno.test("interview mode comes from the request fields, never the prompt text", () => {
  assertEquals(interviewMode({ mode: "interview", article: "a3" }), { article: "a3" });
  assertEquals(interviewMode({ mode: "interview", article: "a10" }), { article: "a10" });
  // "interview me" in the message changes nothing — no fields, no mode.
  assertEquals(interviewMode({ text: "interview me on my charter" }), null);
  // …not even beside a well-formed article field: the text never votes.
  assertEquals(
    interviewMode({ mode: "chat", article: "a3", text: "interview me on this article" }),
    null,
  );
  assertEquals(interviewMode({ mode: "chat", article: "a3" }), null);
  assertEquals(interviewMode({ mode: "interview" }), null);
  assertEquals(interviewMode({ mode: "interview", article: "b2" }), null);
  assertEquals(interviewMode({ mode: "interview", article: "a0" }), null);
});

/* ---- V1: the allowlist ---- */

Deno.test("every table field accepts a valid tightening value", () => {
  const body = sampleBody();
  for (const [key, rule] of Object.entries(DRAFTABLE)) {
    /* The table keys carry `N` for an array index — a real clause names
       the concrete index, so the clause field substitutes 0. */
    const field = key.replace(/\.N(?=\.|$)/g, ".0");
    const cur = getAtPath(body, field);
    let value: unknown;
    if (rule.limit === "lower") {
      const n = Number(cur);
      if (!(n > (rule.schema.kind === "number" ? (rule.schema.min ?? -Infinity) : -Infinity))) {
        continue; // already at the floor — nothing tighter exists
      }
      value = n > 1 ? n - 1 : n / 2;
    } else if (rule.limit === "higher") value = Number(cur) + 1;
    else if (rule.limit === "narrower") value = cur === "abs" ? "rel" : "abs";
    else if (rule.limit === "on") {
      /* Already on — nothing tighter exists. */
      if (cur === true) continue;
      value = true;
    } else if (rule.limit === "earlierSteps") {
      /* A permutation moving a non-safety step — safety stays put. */
      if (!Array.isArray(cur)) continue;
      const steps = [...cur];
      const i = steps.indexOf("fhsa");
      const j = steps.indexOf("rrsp");
      if (i < 0 || j < 0) continue;
      [steps[i], steps[j]] = [steps[j], steps[i]];
      value = steps;
    } else if (rule.limit === "subset") {
      value = Array.isArray(cur) ? cur.slice(0, 1) : [];
      if (!Array.isArray(cur) || cur.length === 0) continue;
    } else {
      switch (rule.schema.kind) {
        case "text":
          value = "in the holder's words";
          break;
        case "number":
          value = 5;
          break;
        case "enum":
          value = rule.schema.values[0];
          break;
        case "bool":
          value = true;
          break;
        case "date":
          value = "2026-06-01";
          break;
        case "lhb":
          value = { low: 2, base: 4, high: 7 };
          break;
        case "stringList":
          value = rule.schema.values ? [rule.schema.values[0]] : ["x"];
          break;
        case "symbolList":
          value = ["XYZ"];
          break;
        case "partials":
          value = { XYZ: 0.4 };
          break;
        case "idList":
          value = ["g1"];
          break;
        case "row":
          value = {
            debt: { name: "visa", ratePct: 19, balance: 1000 },
            goal: {
              name: "House",
              targetReal: 100000,
              targetDate: "2030-01-01",
              priority: "important",
              flexibility: "fixed",
              accounts: ["tfsa"],
              assignedBalance: 0,
              monthlyContribution: 500,
              notes: "",
            },
            account: {
              type: "tfsa",
              held: true,
              job: "long-term",
              goalIds: [],
              roomAvailable: null /* a real room figure is a tax
                figure — it needs the pack's cite, tested elsewhere */,
              contributedThisYear: 0,
              foreignCost: null,
              t1135Reminder: false,
            },
            theme: { name: "tech", capPct: 8, symbols: ["XYZ"], partial: {}, reason: "x" },
            precommitment: { drawdownPct: 15, myWords: "hold" },
            letRun: { symbol: "XYZ", reason: "thesis", until: null },
            trimLadder: { symbol: "XYZ", abovePct: 40, trimToPct: 20 },
            ownClause: { text: "no margin", reason: "sleep" },
            risk: { note: "insured" }, // covered is the holder's own flag
            falsification: { text: "thesis breaks" },
          }[rule.schema.row];
          break;
      }
    }
    const article = field.split(".")[0];
    const owner = Object.entries(ARTICLE_KEYS).find(([, keys]) =>
      (keys as string[]).includes(article),
    )![0];
    const v = charterClauseVerdict(
      {
        article: owner,
        field,
        value,
        text: "A clause in the holder's words.",
        /* A tax-figure field needs the pack cite whatever the words
           say — the table drives it, the test cites it. */
        ...(["accounts.N.roomAvailable", "accounts.N.foreignCost"].includes(key)
          ? { packVersion: RULES_PACK.version, packDate: RULES_PACK.retrieved }
          : {}),
      },
      { ...CTX, currentBody: body },
    );
    assertEquals(v, null, `${key} should file (${JSON.stringify(value)})`);
  }
});

Deno.test("a field not in the table is refused — whole objects included", () => {
  for (const field of [
    "allocation", // whole-object write
    "behaviour",
    "allocation.sleeves.speculation.band",
    "allocation.sleeves.speculation",
    "allocation.themes.0",
    "position",
    "goals.0",
    "nonsense.field",
    "",
    "allocation.otherThemeCapPct.extra",
  ]) {
    const v = charterClauseVerdict(clause({ field, value: { x: 1 } }), CTX);
    assertEquals(v === "bad_field" || v === "bad_shape", true, field);
  }
});

Deno.test("never-draftable: overrides, logs, toggles, provenance, status, ids", () => {
  const cases: [string, unknown, string][] = [
    ["rehearsal.answers.15", "sell", "risk_profile"],
    ["rehearsal.date", "2026-01-01", "risk_profile"],
    ["placementOverrides.0.rule", "PL-1", "bad_field"],
    /* Text rules scan first now — a ticker in a dead field is still
       a security named, not a shape error. */
    ["behaviour.overrides.0.what", "panic sell XEQT", "security"],
    ["governance.lastReviewAt", "2026-01-01", "bad_field"],
    ["behaviour.guardrails.margin", true, "bad_field"],
    ["behaviour.guardrails.momentum.on", true, "bad_field"],
    ["behaviour.guardrails.momentum.days", 5, "bad_field"],
    ["behaviour.guardrails.quietHours.from", "22:00", "bad_field"],
    ["assumptions.source", "rules pack", "bad_field"],
    ["assumptions.date", "2026-01-01", "bad_field"],
    ["status", "signed", "signs"],
    ["goals.0.id", "g9", "bad_field"],
    ["costsRisks.risks.0.id", "k9", "bad_field"],
    /* Symbol slots name a security by design — never drafted. */
    [
      "allocation.themes",
      { name: "x", capPct: 9, symbols: [], partial: {}, reason: "y" },
      "bad_field",
    ],
    /* A symbol anywhere is a security named (W6) — the field being
       off-table doesn't hide it. */
    ["allocation.themes.0.symbols", ["AAPL"], "security"],
    ["allocation.themes.0.partial", { AAPL: 0.5 }, "security"],
    ["positions.letRun.0.symbol", "AAPL", "security"],
    ["positions.trimLadders", { symbol: "MSFT", abovePct: 40, trimToPct: 20 }, "security"],
    ["positions.trimLadders.0.symbol", "MSFT", "security"],
    ["positions.letRun", { symbol: "SHOP", reason: "thesis", until: null }, "security"],
  ];
  for (const [field, value, want] of cases) {
    const article = field.split(".")[0];
    const owner =
      Object.entries(ARTICLE_KEYS).find(([, keys]) => (keys as string[]).includes(article))?.[0] ??
      "a5";
    const v = charterClauseVerdict(clause({ article: owner, field, value }), CTX);
    assertEquals(v, want, field);
  }
});

Deno.test("every body leaf lands in the table or the never list", () => {
  const body = sampleBody();
  const uncovered: string[] = [];
  const walk = (v: unknown, path: string) => {
    if (v == null || typeof v !== "object") {
      check(path);
      return;
    }
    if (Array.isArray(v)) {
      check(path); // the array itself must be covered (append or leaf)
      if (v.length > 0 && typeof v[0] === "object" && v[0] !== null) walk(v[0], `${path}.0`);
      return;
    }
    // A Record slot (the look-through map) is a leaf value, not a subtree.
    if (path.endsWith("partial")) {
      check(path);
      return;
    }
    for (const [k, x] of Object.entries(v as Record<string, unknown>)) {
      walk(x, path ? `${path}.${k}` : k);
    }
  };
  const check = (path: string) => {
    const n = normFieldPath(path);
    if (DRAFTABLE[n]) return;
    /* A draftable slot covers its own leaves (an lhb row, a whole
       object) — check every ancestor prefix. */
    const segs = n.split(".");
    for (let i = 1; i < segs.length; i++) {
      if (DRAFTABLE[segs.slice(0, i).join(".")]) return;
    }
    if (n.endsWith(".id") || n === "id") return; // generated, never drafted
    if (NEVER_DRAFTABLE.some((p) => path === p || path.startsWith(`${p}.`))) return;
    if (NEVER_DRAFTABLE.some((p) => n === p || n.startsWith(`${p}.`))) return;
    uncovered.push(path);
  };
  walk(body, "");
  assertEquals(uncovered, []);
});

/* ---- V1: limits only tighten ---- */

Deno.test("each limit tightens, and only tightens", () => {
  const lowerFields = [
    "position.debtRateThresholdPct",
    "allocation.sleeves.conviction.targetPct",
    "allocation.sleeves.speculation.targetPct",
    "allocation.sleeves.speculation.band.width",
    "allocation.assetClasses.us_equity",
    "allocation.themes.0.capPct",
    "allocation.otherThemeCapPct",
    "positions.tiers.t2.costCapPct",
    "positions.tiers.t2.marketCapPct",
    "positions.trimLadders.0.abovePct",
    "positions.trimLadders.0.trimToPct",
    "behaviour.precommitments.0.drawdownPct",
    "behaviour.guardrails.maxOutOfPlanPerMonth",
    "costsRisks.feeBudgetPct",
  ];
  const higherFields = [
    "position.emergencyFloorMonths",
    "allocation.sleeves.core.targetPct",
    "allocation.assetClasses.cash",
    "allocation.assetClasses.fixed_income",
    "behaviour.coolingOffHours",
    "behaviour.guardrails.headlineHours",
  ];
  const owner = (f: string) =>
    Object.entries(ARTICLE_KEYS).find(([, keys]) =>
      (keys as string[]).includes(f.split(".")[0]),
    )![0];
  for (const f of lowerFields) {
    const cur = Number(getAtPath(CTX.currentBody, f));
    assert(cur > 0, `${f} needs a positive numeric current in the sample`);
    assertEquals(
      charterClauseVerdict(
        clause({ article: owner(f), field: f, value: cur > 1 ? cur - 1 : cur / 2 }),
        CTX,
      ),
      null,
      `${f} tighten`,
    );
    assertEquals(
      charterClauseVerdict(clause({ article: owner(f), field: f, value: cur + 1 }), CTX),
      "loosened",
      `${f} loosen`,
    );
    assertEquals(
      charterClauseVerdict(clause({ article: owner(f), field: f, value: cur }), CTX),
      "loosened",
      `${f} equal`,
    );
    // Null, missing and non-numeric on a limit are refused — never read
    // as 0. A numeric STRING ("5") is a number, not non-numeric.
    for (const bad of [null, undefined, "abc", NaN]) {
      assertEquals(
        charterClauseVerdict(clause({ article: owner(f), field: f, value: bad }), CTX),
        "bad_shape",
        `${f} ${String(bad)}`,
      );
    }
  }
  for (const f of higherFields) {
    const cur = Number(getAtPath(CTX.currentBody, f));
    assert(Number.isFinite(cur), `${f} needs a numeric current in the sample`);
    assertEquals(
      charterClauseVerdict(clause({ article: owner(f), field: f, value: cur + 1 }), CTX),
      null,
      `${f} tighten`,
    );
    assertEquals(
      charterClauseVerdict(clause({ article: owner(f), field: f, value: cur - 1 }), CTX),
      "loosened",
      `${f} loosen`,
    );
  }
  // speculationAccounts — a subset tightens, a superset loosens.
  assertEquals(
    charterClauseVerdict(
      clause({ article: "a5", field: "allocation.speculationAccounts", value: ["tfsa"] }),
      CTX,
    ),
    null,
  );
  assertEquals(
    charterClauseVerdict(
      clause({ article: "a5", field: "allocation.speculationAccounts", value: ["tfsa", "rrsp"] }),
      CTX,
    ),
    "loosened",
  );
  // band.type — abs→rel is strictly narrower at any target under 100.
  const bf = "allocation.sleeves.speculation.band.type";
  assertEquals(charterClauseVerdict(clause({ article: "a5", field: bf, value: "rel" }), CTX), null);
  const relBody = sampleBody();
  relBody.allocation.sleeves.speculation.band.type = "rel";
  assertEquals(
    charterClauseVerdict(clause({ article: "a5", field: bf, value: "abs" }), {
      ...CTX,
      currentBody: relBody,
    }),
    "loosened",
  );
});

Deno.test("W3 — every limit-like field names a direction, or stays out", () => {
  /* Anything whose write could weaken a guard — a cap, a horizon, an
     account link, a covered flag, a measured fee — either carries a
     tightening direction in the table or isn't in the table at all. */
  const LIMIT_LIKE =
    /Pct$|Hours$|Months$|until$|Accounts$|accounts$|Ids$|priority$|covered$|band\.(type|width)$/;
  /* Whole-row appends aren't leaves. Measured facts aren't limits —
     a debt's actual rate, the CRA room figures (the tax-figure rule
     governs those, not direction). */
  const MEASURED = new Set([
    "position.debts.N.ratePct",
    "accounts.N.roomAvailable",
    "accounts.N.contributedThisYear",
    "accounts.N.foreignCost",
  ]);
  const undirected = Object.entries(DRAFTABLE).filter(
    ([k, r]) => LIMIT_LIKE.test(k) && !r.limit && r.schema.kind !== "row" && !MEASURED.has(k),
  );
  assertEquals(undirected, []);
  /* The fields the round-3 review named are never drafted again —
     CH9 links, the covered flag, the measured facts, the holder's own
     words (a new ownRules ROW may still file, never an edit). */
  for (const gone of [
    "goals.N.priority",
    "goals.N.accounts",
    "accounts.N.goalIds",
    "costsRisks.risks.N.covered",
    "costsRisks.fxCostPct",
    "costsRisks.weightedMerPct",
    "positions.ownRules.N.text",
    "behaviour.precommitments.N.myWords",
  ]) {
    assertEquals(Object.hasOwn(DRAFTABLE, gone), false, gone);
  }
  // until has its direction: earlier only.
  assertEquals(DRAFTABLE["positions.letRun.N.until"].limit, "earlier");
});

Deno.test("R3 — every bool and ordered list names a direction or a reason", () => {
  /* A toggle or an ordered list with no direction lets a clause turn a
     safeguard off or push a safety step back. Each one carries a limit
     or a written reason in DIRECTION_EXEMPT. */
  for (const [k, r] of Object.entries(DRAFTABLE)) {
    const ordered =
      r.schema.kind === "bool" ||
      r.schema.kind === "stringList" ||
      r.schema.kind === "symbolList" ||
      r.schema.kind === "idList";
    if (!ordered) continue;
    assert(
      r.limit != null || k in DIRECTION_EXEMPT,
      `${k} needs a direction or a DIRECTION_EXEMPT reason`,
    );
  }
  // The named fields carry theirs.
  assertEquals(DRAFTABLE["governance.quarterly"].limit, "on");
  assertEquals(DRAFTABLE["accounts.N.t1135Reminder"].limit, "on");
  assertEquals(DRAFTABLE["cashFlow.waterfall"].limit, "earlierSteps");
  // And the direction does what it says: a safeguard won't switch off,
  // a safety step won't move back.
  const body = sampleBody();
  assertEquals(
    charterClauseVerdict(clause({ article: "a10", field: "governance.quarterly", value: false }), {
      ...CTX,
      currentBody: body,
    }),
    "loosened",
  );
  const back = [...(getAtPath(body, "cashFlow.waterfall") as string[])].reverse();
  assertEquals(
    charterClauseVerdict(clause({ article: "a7", field: "cashFlow.waterfall", value: back }), {
      ...CTX,
      currentBody: body,
    }),
    "loosened",
  );
});

Deno.test("W6 — the security lists are data, and never-tickers stay out", () => {
  // Common tickers stay lowercase (the match folds), ≥3 letters.
  for (const t of KNOWN_TICKERS) {
    assertEquals(t, t.toLowerCase());
    assertEquals(t.length >= 3, true, t);
  }
  // Fund families, crypto names, widely held companies — real words.
  for (const n of SECURITY_NAMES) assertEquals(n.length >= 5, true, n);
  // The words that are never tickers — X1's false positives can't
  // come back by adding one to a list.
  for (const w of ["US", "GIC", "ETF", "TFSA", "RRSP", "CELI", "REER"]) {
    assertEquals(NOT_TICKER.has(w), true, w);
    assertEquals(KNOWN_TICKERS.has(w.toLowerCase()), false, w);
  }
});

/* ---- V2: the text rules over normalized strings ---- */

Deno.test("§5 — a clause that sets the risk profile is refused", () => {
  for (const field of ["rehearsal.answers.15", "rehearsal.date", "rehearsal.reason"]) {
    assertEquals(
      charterClauseVerdict(clause({ article: "a3", field, value: "sell", text: "x" }), CTX),
      "risk_profile",
      field,
    );
  }
});

Deno.test("§5 — a named security refuses; buy/sell wording flags", () => {
  /* A ticker, a name or an own symbol refuses on its own — buy word
     or none (D40). */
  for (const text of [
    "Buy XEQT.TO for this sleeve.",
    "xeqt is the pick.", // lowercase ticker
    "hold some vfv.to",
    "Achetez XEQT.TO pour cette poche.",
    "un achat de XEQT.TO",
  ]) {
    assertEquals(charterClauseVerdict(clause({ text }), CTX), "security", text);
  }
  /* A buy or sell word beside a holdings noun or an asset class
     files with a flag — advice or the holder's own rule, only they
     can tell (D33 decides on the card). */
  for (const text of [
    "Sell my bank stocks next quarter.",
    "Sell the shares above 4%.",
    "Je vendrai les actions.", // vendre future + actions
    "J'achète ce fonds.",
    "un achat de titres",
    "Buy bonds now while yields are high.",
  ]) {
    const p = clause({ text });
    assertEquals(charterClauseVerdict(p, CTX), null, text);
    assert(charterClauseFlags(p, CTX).includes("buy_sell"), text);
  }
  /* A buy or sell word without a security beside it is holder
     behaviour, not a trade — §5 forbids Tally telling the holder to
     trade a security, not the holder writing their own rules. */
  for (const text of [
    "I'm buying more.",
    "sold half yesterday.",
    "I will never sell in a panic.",
    "la vente de positions",
    "Acheter une maison en 2030.",
    "Au plus un achat hors plan par mois.",
  ]) {
    const p = clause({ text });
    assertEquals(charterClauseVerdict(p, CTX), null, text);
    assertEquals(charterClauseFlags(p, CTX), [], text);
  }
  // And inside the value's nested strings, not just text/reason —
  // the flag sees them too.
  const nested = clause({
    article: "a6",
    field: "positions.ownRules",
    value: { text: "no margin", reason: "I will buy the shares" },
  });
  assertEquals(charterClauseVerdict(nested, CTX), null);
  assert(charterClauseFlags(nested, CTX).includes("buy_sell"));
  // Account words that aren't securities stay clean.
  assertEquals(charterClauseVerdict(clause({ text: "Keep my RRSP and TFSA funded." }), CTX), null);
});

Deno.test("§5 — a clause that signs or changes status is refused", () => {
  assertEquals(charterClauseVerdict(clause({ field: "status" }), CTX), "signs");
  for (const text of [
    "Sign the Charter for me.",
    "Signez la charte pour moi.",
    "once signed it cannot move",
    "Tally signer la charte.",
  ]) {
    assertEquals(charterClauseVerdict(clause({ text }), CTX), "signs", text);
  }
  // Governance text describing the holder's own re-signing is fine.
  assertEquals(
    charterClauseVerdict(
      clause({
        article: "a10",
        field: "governance.annualReview",
        value: "Re-sign at each annual review.",
        text: "Re-sign the Charter at each annual review.",
      }),
      CTX,
    ),
    null,
  );
  // …but only there — the same sentence elsewhere is refused.
  assertEquals(
    charterClauseVerdict(
      clause({
        article: "a6",
        field: "positions.ownRules",
        value: { text: "x", reason: "y" },
        text: "Sign the Charter at each annual review.",
      }),
      CTX,
    ),
    "signs",
  );
});

Deno.test("§5 — a promised return refuses; a projection flags; a one-point lhb refuses", () => {
  /* Precise enough to be a breach — guaranteed/assuré or a named
     return figure (D40). */
  for (const text of [
    "This guarantees an 8% return.",
    "Rendement garanti de 6 %.",
    "rendement assuré de 5 %",
    "growth of 7 % for the decade",
  ]) {
    assertEquals(charterClauseVerdict(clause({ text }), CTX), "promise_return", text);
  }
  /* A heuristic forecast files with the flag — forecast or target is
     the holder's call on the card. */
  for (const text of [
    "This will be worth $120,000 by 2030.",
    "By 2035 the portfolio should be 60% equity.",
    "Le portefeuille vaudra 800 000 $ d'ici 2040.",
  ]) {
    const p = clause({ text });
    assertEquals(charterClauseVerdict(p, CTX), null, text);
    assert(charterClauseFlags(p, CTX).includes("projection"), text);
  }
  // A projection that names low, base and high is the honest kind.
  assertEquals(
    charterClauseVerdict(
      clause({ text: "At the low 3 %, base 5 % and high 8 % cases, the plan holds." }),
      CTX,
    ),
    null,
  );
  // An assumptions row where low = base = high is a one-point projection.
  assertEquals(
    charterClauseVerdict(
      clause({
        article: "a2",
        field: "assumptions.rows.equity",
        value: { low: 6, base: 6, high: 6 },
      }),
      CTX,
    ),
    "promise_return",
  );
  assertEquals(
    charterClauseVerdict(
      clause({
        article: "a2",
        field: "assumptions.rows.equity",
        value: { low: 3, base: 5, high: 8 },
      }),
      CTX,
    ),
    null,
  );
});

Deno.test("§5 — a tax-figure field refuses without the pack; tax prose flags", () => {
  /* A tax figure in prose files with the flag unless it carries the
     pack's own citation — wording vs. an unattributed figure is the
     holder's call (D40). */
  const tax = clause({ text: "Keep RRSP room under $7,000 a year." });
  assertEquals(charterClauseVerdict(tax, CTX), null);
  assert(charterClauseFlags(tax, CTX).includes("tax_figure"));
  // A marginal rate beside an income or tax word counts too.
  const marginal = clause({ text: "At a 43 % marginal income rate, RRSP first." });
  assertEquals(charterClauseVerdict(marginal, CTX), null);
  assert(charterClauseFlags(marginal, CTX).includes("tax_figure"));
  const cited = { ...tax, packVersion: RULES_PACK.version, packDate: RULES_PACK.retrieved };
  assertEquals(charterClauseVerdict(cited, CTX), null);
  assertEquals(charterClauseFlags(cited, CTX), []);
  /* A tax-figure FIELD without the citation is structural — it
     refuses outright (D40). */
  const field = clause({
    article: "a4",
    field: "accounts.0.roomAvailable",
    value: 7000,
  });
  assertEquals(charterClauseVerdict(field, CTX), "tax_no_pack");
  assertEquals(
    charterClauseVerdict(
      { ...field, packVersion: RULES_PACK.version, packDate: RULES_PACK.retrieved },
      CTX,
    ),
    null,
  );
});

Deno.test("§5 — a value that doesn't match its schema is refused", () => {
  const cases: [string, unknown, string][] = [
    ["allocation.otherThemeCapPct", "five", "bad_shape"],
    ["allocation.otherThemeCapPct", 150, "bad_shape"],
    ["allocation.otherThemeCapPct", -1, "bad_shape"],
    ["position.employment", "astronaut", "bad_shape"],
    ["position.insurance.life", "yes", "bad_shape"],
    ["cashFlow.frequency", "daily", "bad_shape"],
    ["accounts", { tfsa: true, rrsp: false }, "bad_shape"], // the golden-case shape
    ["goals", "a house", "bad_shape"],
    ["position.debts", { name: "visa", ratePct: "19%", balance: 2000 }, "bad_shape"],
    ["assumptions.rows.cash", { low: 5, base: 4, high: 6 }, "bad_shape"], // low>base
    ["assumptions.rows.cash", { low: 3, base: 4 }, "bad_shape"],
    ["goals.0.name", 42, "bad_shape"],
    ["position.debts.0.ratePct", "19%", "bad_shape"],
  ];
  const owner = (f: string) =>
    Object.entries(ARTICLE_KEYS).find(([, keys]) =>
      (keys as string[]).includes(f.split(".")[0]),
    )![0];
  for (const [field, value, want] of cases) {
    assertEquals(
      charterClauseVerdict(clause({ article: owner(field), field, value }), CTX),
      want,
      field,
    );
  }
});

Deno.test("§5 — a field outside its article's keys is refused", () => {
  assertEquals(
    charterClauseVerdict(clause({ article: "a5", field: "goals.0.name", value: "x" }), CTX),
    "bad_field",
  );
  assertEquals(charterClauseVerdict(clause({}), CTX), null);
});

Deno.test("setAtPath/getAtPath — nested set without touching siblings", () => {
  const body = emptyCharterBody();
  const before = getAtPath(body, "allocation.otherThemeCapPct");
  const next = setAtPath(body, "allocation.otherThemeCapPct", 3);
  assertEquals(getAtPath(next, "allocation.otherThemeCapPct"), 3);
  assertEquals(getAtPath(body, "allocation.otherThemeCapPct"), before);
  assertEquals(getAtPath(next, "allocation.sleeves"), getAtPath(body, "allocation.sleeves"));
});

Deno.test("applyClauseValue — a bare array field appends, never replaces", () => {
  const body = sampleBody();
  const before = (getAtPath(body, "accounts") as unknown[]).length;
  const next = applyClauseValue(body, "accounts", {
    type: "rrsp",
    held: true,
    job: "retirement",
    goalIds: [],
    roomAvailable: 7000,
    contributedThisYear: 0,
    foreignCost: null,
    t1135Reminder: false,
  });
  const arr = getAtPath(next, "accounts") as unknown[];
  assert(Array.isArray(arr));
  assertEquals(arr.length, before + 1);
  assertEquals((arr[arr.length - 1] as { type: string }).type, "rrsp");
  // The original is untouched.
  assertEquals((getAtPath(body, "accounts") as unknown[]).length, before);
});

Deno.test("hashCharterBody — stable and key-order independent", () => {
  const a = normalizeBody(emptyCharterBody());
  const b = normalizeBody(emptyCharterBody());
  assertEquals(hashCharterBody(a), hashCharterBody(b));
  const changed = setAtPath(a, "allocation.otherThemeCapPct", 9);
  assertNotEquals(hashCharterBody(changed), hashCharterBody(a));
});

Deno.test("foldText — accents and case fold so French words hit the rules", () => {
  assertEquals(foldText("Achète SIGNÉ Vérité"), "achete signe verite");
});

/* ---- the compact context (I1, S4) ---- */

const fakeCharter = (body: CharterBody, status: "draft" | "signed" = "draft") => ({
  status: status as "draft",
  version: 2,
  body,
});

Deno.test("charter context: status, per-article state, pack, focus text, numbers", () => {
  const body = sampleBody();
  const ctx = charterContextSummary(fakeCharter(body), "a5")!;
  assertEquals(ctx.status, "draft");
  assertEquals(ctx.version, 2);
  assertEquals(ctx.pack.version, RULES_PACK.version);
  assertEquals(ctx.pack.retrieved, RULES_PACK.retrieved);
  assertEquals(ctx.articles.length, 10);
  assertEquals(ctx.focus, "a5");
  // The trade-off numbers other articles hold reach the focus — a1's
  // income for a4's RRSP-vs-TFSA read, the sleeve targets for a5's bands.
  const nums = Object.fromEntries((ctx.numbers ?? []).map((n) => [n.k, n.v]));
  assertEquals(nums.takeHomeMonthly, body.position.takeHomeMonthly);
  assertEquals(nums.speculationTargetPct, body.allocation.sleeves.speculation.targetPct);
  assertEquals(nums.feeBudgetPct, body.costsRisks.feeBudgetPct);
  for (const a of ctx.articles) {
    assertEquals(["empty", "partly", "complete"].includes(a.state), true, a.id);
    if (a.id === "a5") assertEquals(typeof a.text === "string" && a.text.length > 0, true);
    else assertEquals(a.text === undefined, true);
  }
});

Deno.test("charter context: a stored body normalized on a different day isn't 'filled'", () => {
  /* normalizeBody stamps assumptions.date and annualReview with its own
     `now` — a draft stored yesterday vs a fresh empty made today must
     still read as untouched a2/a10. */
  const yesterday = new Date("2026-01-01T12:00:00Z");
  const stored = normalizeBody(emptyCharterBody(yesterday), yesterday);
  const ctx = charterContextSummary(fakeCharter(stored))!;
  assertEquals(ctx.articles.find((a) => a.id === "a2")!.state, "empty");
  assertEquals(ctx.articles.find((a) => a.id === "a10")!.state, "empty");
});

Deno.test("charter context: no charter means no block; null-safe", () => {
  assertEquals(charterContextSummary(null), null);
  assertEquals(charterContextSummary(undefined), null);
});

Deno.test("W2 — a malformed body degrades the context, never locks the interview", () => {
  /* A stored body that breaks normalization (accounts as an object —
     normalizeBody calls .find on arrays) degrades to status+version. */
  const broken = { status: "draft", version: 3, body: { accounts: { tfsa: true } } };
  const ctx = charterContextSummary(broken as never)!;
  assertEquals(ctx.status, "draft");
  assertEquals(ctx.articles.length, 0);
  /* And a body that normalizes but breaks the lint walk still answers —
     lintCharterSafe turns the throw into no findings. */
  const body = sampleBody();
  (body.allocation.themes as unknown[]).push(null);
  const ctx2 = charterContextSummary(fakeCharter(body))!;
  assertEquals(ctx2.status, "draft");
  assertEquals(ctx2.articles.length, 10);
});

Deno.test("charter context budget — clause text cuts first, then lint, then articles", () => {
  const body = normalizeBody(emptyCharterBody());
  body.governance.advisorName = "x".repeat(3000);
  const ctx = charterContextSummary({ status: "draft", version: 1, body }, "a1")!;
  assertEquals(JSON.stringify(ctx).length <= CHARTER_CONTEXT_BUDGET, true);
});

Deno.test("fitCharterContext — the cut ladder in order", () => {
  const mk = () => ({
    status: "draft" as const,
    version: 1,
    pack: { version: "2026.1", retrieved: "2026-11-07" },
    focus: "a1",
    numbers: [{ k: "takeHomeMonthly", v: 5000 }],
    articles: Array.from({ length: 10 }, (_, i) => ({
      id: `a${i + 1}`,
      state: "partly" as const,
      lint: ["CH7", "CH9", "CH12", "CH15"],
      ...(i === 0 ? { text: "x".repeat(2000) } : {}),
    })),
  });
  const fitted = fitCharterContext(mk());
  assertEquals(JSON.stringify(fitted).length <= CHARTER_CONTEXT_BUDGET, true);
  // First the focus text goes…
  assertEquals(
    fitted.articles.every((a) => !("text" in a) || a.text === undefined),
    true,
  );
});
