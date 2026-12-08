import { assert, assertEquals, assertThrows } from "jsr:@std/assert";
import {
  actionComplete,
  adviceTier,
  CHAT_ACTION_KINDS,
  chatSystemPrompt,
  collectContextFigure,
  collectMessageFigures,
  buildDraftPrompt,
  countAdviceWording,
  countBoilerplate,
  countUnrounded,
  isLongDraft,
  countUnverifiedFigures,
  dedupeReplyActions,
  dropInvalidSymbolActions,
  echoesPrompt,
  errorCode,
  extractReplyJson,
  flagSymbolConfusion,
  FORBIDDEN_KINDS,
  leadingTickerMismatch,
  parseChatReply,
  parseDigestLines,
  parseDigestLinks,
  parseInvestChatAction,
  parseVoiceLine,
  REACTION_VOCABULARY,
  ReplyContractError,
  roundsFrom,
  stripCitedSourceTail,
  suggestionTitle,
  undoChatAction,
  verifyReplyClaims,
  WRITE_EVENT_VOCABULARY,
} from "./chat.ts";
import { digestLinkWord, shapeChatContext, statusWord } from "./context.ts";

Deno.test("extractReplyJson finds the first balanced object", () => {
  const j = extractReplyJson('noise {"reply":{"en":"a","fr":"b"},"sources":[]} tail');
  assertEquals((j as { reply: { en: string } }).reply.en, "a");
  assertEquals(extractReplyJson("no json"), null);
});

Deno.test("parseChatReply requires bilingual reply", () => {
  assertThrows(
    () => parseChatReply('{"reply":{"en":"only"}}'),
    ReplyContractError,
    "reply_not_bilingual",
  );
});

Deno.test("parseChatReply filters undeclared and forbidden actions", () => {
  const r = parseChatReply(
    JSON.stringify({
      reply: { en: "a", fr: "b" },
      sources: ["book"],
      actions: [
        { kind: "execute_order", payload: {} },
        { kind: "not_a_kind", payload: {} },
        { kind: "draft_thesis", payload: { symbol: "SHOP" } },
        "garbage",
      ],
    }),
  );
  assertEquals(r.actions.length, 1);
  assertEquals(r.actions[0].kind, "draft_thesis");
});

Deno.test("every forbidden kind is rejected by the parser", () => {
  for (const k of FORBIDDEN_KINDS) {
    assertEquals(parseInvestChatAction({ kind: k, payload: {} }), null);
  }
  for (const k of CHAT_ACTION_KINDS) {
    const a = parseInvestChatAction({ kind: k, payload: {} });
    assert(a !== null);
    assertEquals(a.kind, k);
  }
});

Deno.test("parseChatReply drops actions with nothing to review", () => {
  const r = parseChatReply(
    JSON.stringify({
      reply: { en: "a", fr: "b" },
      actions: [
        { kind: "draft_strategy", payload: {} },
        { kind: "draft_thesis", payload: { description: "" } },
        { kind: "add_watchlist", payload: { note: "saw it" } },
        { kind: "record_cash", payload: { kind: "deposit" } },
        { kind: "pin_memory", payload: {} },
        { kind: "draft_strategy", payload: { name: "SHOP watch" } },
        { kind: "draft_strategy", payload: { rules: [{ title: "r1" }] } },
        { kind: "add_watchlist", payload: { symbol: "AAPL" } },
        { kind: "record_cash", payload: { amount: "500" } },
      ],
    }),
  );
  assertEquals(
    r.actions.map((a) => a.kind),
    ["draft_strategy", "draft_strategy", "add_watchlist", "record_cash"],
  );
  assert(r.warnings.includes("action_incomplete"));
});

Deno.test("actionComplete requires identity keys on strict kinds", () => {
  assert(!actionComplete("add_watchlist", { note: "saw it" }));
  assert(actionComplete("add_watchlist", { symbol: "AAPL" }));
  assert(actionComplete("add_watchlist", { ticker: "XEQT.TO" }));
  assert(!actionComplete("record_cash", { kind: "deposit" }));
  assert(actionComplete("record_cash", { amount: "500" }));
  assert(!actionComplete("draft_positions", { positions: [] }));
  assert(actionComplete("draft_positions", { positions: [{ symbol: "AAPL" }] }));
  assert(actionComplete("pin_memory", { text: "watch earnings" }));
  assert(!actionComplete("pin_memory", { memory: "  " }));
  // Draft kinds need any meaningful content — blank strings and nested
  // empties don't count.
  assert(!actionComplete("draft_goal", {}));
  assert(!actionComplete("draft_goal", { name: "  " }));
  assert(!actionComplete("draft_strategy", { scope: {} }));
  assert(actionComplete("draft_goal", { metric: "book_value", target: "100000" }));
  assert(actionComplete("draft_scan", { theme: "semis" }));
  assert(actionComplete("draft_strategy", { scope: { watchlist: true } }));
  // A SWOT draft is only reviewable when the quadrant matrix is present.
  assert(!actionComplete("draft_swot", { thesisId: "t1" }));
  assert(actionComplete("draft_swot", { swot: { strengths: ["moat"] } }));
});

Deno.test("advice tier flags directive language", () => {
  assertEquals(adviceTier("You should buy SHOP now"), "advice_like");
  assertEquals(adviceTier("garanti"), "advice_like");
  assertEquals(adviceTier("SHOP trades at 150, which may matter"), "informational");
});

Deno.test("verifyReplyClaims flags unknown sources and unverified numbers", () => {
  const reply = {
    en: "The book is 42000 with 12.5% cash",
    fr: "Le livre vaut 42000 avec 12,5 % en espèces",
    sources: ["book", "rumor"],
    actions: [],
    warnings: [],
  };
  const w = verifyReplyClaims(reply, new Set(["book", "marks"]), new Set(["42000", "12.5"]));
  assert(w.includes("unverified_source:rumor"));
  assert(!w.some((x) => x.startsWith("unverified_number")));
});

Deno.test("verifyReplyClaims dedupes the same figure across en and fr", () => {
  const reply = {
    en: "The book is worth $20,832.23, down 1.44%.",
    fr: "Le livre vaut 20 832,23 $, en baisse de 1,44 %.",
    sources: ["book"],
    actions: [],
    warnings: [],
  };
  const w = verifyReplyClaims(reply, new Set(["book"]), new Set(["999"]));
  assertEquals(w, ["unverified_number:20832.23", "unverified_number:1.44"]);
});

Deno.test("verifyReplyClaims accepts fr typography and unsigned echoes", () => {
  const numbers = new Set<string>();
  collectContextFigure(numbers, "33350.00");
  collectContextFigure(numbers, "-2.1");
  const reply = {
    en: "The book holds 33350.",
    fr: "Le livre vaut 33 350,00 $ et VFV glisse de 2,1 %.",
    sources: ["book"],
    actions: [],
    warnings: [],
  };
  assertEquals(verifyReplyClaims(reply, new Set(["book"]), numbers), []);
});

Deno.test(
  "dedupeReplyActions keeps the first same-symbol draft, drops and warns on repeats",
  () => {
    const warnings: string[] = [];
    const actions = [
      {
        kind: "draft_thesis" as const,
        payload: { symbol: "AMAT", body: "Applied Materials…" },
      },
      // Model error reproduced from production: second AMAT draft describes AMD.
      {
        kind: "draft_thesis" as const,
        payload: { symbol: "AMAT", body: "Advanced Micro Devices…" },
      },
      {
        kind: "draft_thesis" as const,
        payload: { symbol: "AMD", body: "AMD thesis" },
      },
      { kind: "add_watchlist" as const, payload: { symbol: "amat" } },
      { kind: "add_watchlist" as const, payload: { symbol: "AMAT" } },
      // Two cash records on one account are legitimate — not identity-deduped.
      {
        kind: "record_cash" as const,
        payload: { accountId: "a1", amount: "100" },
      },
      {
        kind: "record_cash" as const,
        payload: { accountId: "a1", amount: "50" },
      },
    ];
    const kept = dedupeReplyActions(actions, warnings);
    assertEquals(kept.length, 5);
    assertEquals((kept[0].payload.body as string).startsWith("Applied"), true);
    assertEquals(warnings, ["action_deduped:AMAT", "action_deduped:AMAT"]);
  },
);

Deno.test("echoesPrompt flags a near-verbatim restatement, not a real answer", () => {
  const prompt = "Draft a thesis for each of my holdings";
  assertEquals(echoesPrompt("Draft a thesis for each of your holdings…", prompt), true);
  assertEquals(
    echoesPrompt(
      "Two thesis drafts filed for review — AMAT covers the recovery case, AMD the expansion case.",
      prompt,
    ),
    false,
  );
  // Short prompts are volatile for word-set overlap — never flagged.
  assertEquals(echoesPrompt("yes", "yes"), false);
});

Deno.test("flagSymbolConfusion flags a draft describing another holding", () => {
  const warnings: string[] = [];
  const actions = [
    // The production case: an AMAT card whose text is about AMD.
    {
      kind: "draft_thesis" as const,
      payload: {
        symbol: "AMAT",
        thesis: "Advanced Micro Devices (AMD) is expected to recover in server and GPU segments.",
      },
    },
    // Target named — no flag even when another holding is cross-referenced.
    {
      kind: "draft_thesis" as const,
      payload: {
        symbol: "AMAT",
        thesis: "AMAT benefits if AMD's datacenter demand lifts equipment orders.",
      },
    },
    // Correctly scoped — no flag.
    {
      kind: "draft_thesis" as const,
      payload: { symbol: "AMD", thesis: "AMD gains share" },
    },
    // The production false positive: an ASTS card whose body names "AST
    // SpaceMobile" — the right company — while AST is also held. Neither
    // the grounding name nor the company-name mention may flag it.
    {
      kind: "draft_thesis" as const,
      payload: {
        symbol: "ASTS",
        name: "AST SpaceMobile, Inc.",
        thesis: "AST SpaceMobile, Inc. is poised to benefit from low Earth orbit demand.",
      },
    },
  ];
  const flagged = flagSymbolConfusion(
    actions,
    new Set(["AMAT", "AMD", "SHOP.TO", "ASTS", "AST"]),
    warnings,
  );
  assertEquals(warnings, ["symbol_confusion:AMD"]);
  assertEquals(flagged.get("draft_thesis:AMAT"), "AMD");
  assertEquals(flagged.size, 1);
});

Deno.test("leadingTickerMismatch catches an invented ticker the held-set check can't", () => {
  // The production case: a VRT draft whose body is about "VRTX" — not a held
  // symbol, so flagSymbolConfusion never sees it.
  assertEquals(
    leadingTickerMismatch("VRT", "VRTX is poised for growth driven by strong market share"),
    "VRTX",
  );
  // Markdown/prefix before the ticker still catches.
  assertEquals(leadingTickerMismatch("VRT", "**VRTX** leads video surveillance"), "VRTX");
  // Names its own target first — clean.
  assertEquals(leadingTickerMismatch("VRT", "VRT is poised on data-center capex"), null);
  // Names its target anywhere before another ticker token.
  assertEquals(
    leadingTickerMismatch("AMAT", "Applied Materials (AMAT) benefits as AMD recovers"),
    null,
  );
  // Stoplisted lookalikes don't flag.
  assertEquals(leadingTickerMismatch("VRT", "ETF demand and USD strength lift VRT"), null);
  // The company name's ticker stem nesting inside the target — 'AST' in
  // "AST SpaceMobile" on an ASTS draft — is the name, not a foreign holding.
  assertEquals(
    leadingTickerMismatch(
      "ASTS",
      "AST SpaceMobile, Inc. is a speculative equity with a high risk profile",
    ),
    null,
  );
  // A genuinely foreign ticker after the name stem still catches.
  assertEquals(leadingTickerMismatch("ASTS", "AST SpaceMobile rally lifted AMD alongside"), "AMD");
  // Corporate suffixes in the company name aren't foreign tickers — the
  // production case: "Vertiv Holdings, LLC" flagged symbol_confusion:LLC.
  assertEquals(
    leadingTickerMismatch("VRT", "Vertiv Holdings, LLC is a core holding in our portfolio"),
    null,
  );
  assertEquals(leadingTickerMismatch("QUBT", "Quantum Computing Inc. trades on the NASDAQ"), null);
  // Product acronyms aren't tickers — the production case: an AMD draft
  // naming "GPUs" and "CPUs" flagged symbol_confusion:GPU.
  assertEquals(
    leadingTickerMismatch(
      "AMD",
      "Advanced Micro Devices, Inc. designs GPU and CPU products for data centers",
    ),
    null,
  );
  // The name-presence exemption: a draft that opens with its own company
  // name isn't confused even if an unlisted acronym slips the stoplist.
  assertEquals(
    leadingTickerMismatch(
      "AMD",
      "Advanced Micro Devices, Inc. is a ZZZ-focused semiconductor company",
      "Advanced Micro Devices, Inc.",
    ),
    null,
  );
  // Same text, no name supplied — the acronym still scans and flags.
  assertEquals(
    leadingTickerMismatch("AMD", "Advanced Micro Devices, Inc. is a ZZZ-focused company"),
    "ZZZ",
  );
  // A wrong-company draft with the name supplied still flags — the head
  // names NVIDIA, not "Advanced Micro", and the first foreign token wins.
  assertEquals(
    leadingTickerMismatch(
      "AMD",
      "NVIDIA Corporation (NVDA) leads the accelerator market",
      "Advanced Micro Devices, Inc.",
    ),
    "NVIDIA",
  );
});

Deno.test("stripCitedSourceTail removes fabricated citation tails", () => {
  // The production case: an ASTS thesis ending in a Yahoo page-title line.
  const dirty =
    "AST SpaceMobile, Inc. is poised to benefit from LEO satellite demand.\nAST SpaceMobile, Inc. (ASTS) Stock Price, News, Quote & History Yahoo! Finance Canada";
  const cleaned = stripCitedSourceTail(dirty);
  assertEquals(cleaned.cited, "yahoo_finance");
  assertEquals(
    cleaned.text,
    "AST SpaceMobile, Inc. is poised to benefit from LEO satellite demand.",
  );
  // A Source: attribution tail names its claim.
  const src = stripCitedSourceTail("VRT grows on capex.\nSource: company filings");
  assertEquals(src.cited, "company filings");
  assertEquals(src.text, "VRT grows on capex.");
  // Clean text passes through untouched.
  assertEquals(stripCitedSourceTail("AMD gains share").cited, null);
});

Deno.test("dropInvalidSymbolActions drops a comma-blob symbol, keeps real tickers", () => {
  const warnings: string[] = [];
  const actions = [
    // The production blob: eleven tickers dumped into one symbol field.
    {
      kind: "draft_thesis" as const,
      payload: {
        symbol: "AMAT,AMD,ARM,ASTS,MSFT,QUBT,RKLB,SNDK,VRT,SOL,ETH",
        thesis: "Sector paragraph",
      },
    },
    {
      kind: "draft_thesis" as const,
      payload: { symbol: "SHOP.TO", thesis: "x" },
    },
    { kind: "add_watchlist" as const, payload: { symbol: "BRK-B" } },
    // No symbol at all — actionComplete's call, not this gate's.
    { kind: "draft_strategy" as const, payload: { name: "n" } },
  ];
  const kept = dropInvalidSymbolActions(actions, warnings);
  assertEquals(kept.length, 3);
  assertEquals(warnings.length, 1);
  assertEquals(warnings[0].startsWith("invalid_symbol:AMAT,AMD,ARM"), true);
});

Deno.test("dropInvalidSymbolActions keeps the draft-all wildcard on draft_thesis only", () => {
  const warnings: string[] = [];
  const actions = [
    // "Draft all my holdings" — the gate's fan-out token, not a ticker.
    { kind: "draft_thesis" as const, payload: { symbol: "*" } },
    // Not a fan-out kind — the wildcard stays invalid there.
    { kind: "draft_swot" as const, payload: { symbol: "*" } },
    { kind: "add_watchlist" as const, payload: { symbol: "*" } },
  ];
  const kept = dropInvalidSymbolActions(actions, warnings);
  assertEquals(kept.length, 1);
  assertEquals(kept[0].kind, "draft_thesis");
  assertEquals(warnings.length, 2);
});

Deno.test("collectMessageFigures admits holder-supplied numbers", () => {
  const numbers = new Set<string>();
  collectContextFigure(numbers, "33350.00");
  collectMessageFigures(numbers, "Watch SHOP for a 10% drawdown and $500 of cash.");
  const reply = {
    en: "Watching SHOP for a 10% drawdown; the $500 is noted.",
    fr: "SHOP est surveillé pour une baisse de 10 %; les 500 $ sont notés.",
    sources: ["book"],
    actions: [],
    warnings: [],
  };
  assertEquals(verifyReplyClaims(reply, new Set(["book"]), numbers), []);
});

Deno.test("verifyReplyClaims flags numbers absent from context", () => {
  const reply = {
    en: "Value is 99999",
    fr: "Valeur 99999",
    sources: [],
    actions: [],
    warnings: [],
  };
  const w = verifyReplyClaims(reply, new Set(), new Set(["1000"]));
  assert(w.some((x) => x === "unverified_number:99999"));
});

Deno.test("verifyReplyClaims flags non-Latin scripts and emoji as pollution", () => {
  const mk = (fr: string) => ({
    en: "SHOP.TO reads as a trim candidate.",
    fr,
    sources: [] as string[],
    actions: [],
    warnings: [],
  });
  assert(
    verifyReplyClaims(mk("SHOP.TO est un candidat à alléger."), new Set(), new Set()).length === 0,
  );
  const w = verifyReplyClaims(mk("Voici la réponse 某些内容被截断了."), new Set(), new Set());
  assert(w.includes("language_pollution:fr"));
  const e = verifyReplyClaims(mk("Bonne lecture 🚀."), new Set(), new Set());
  assert(e.includes("language_pollution:fr"));
});

Deno.test("suggestionTitle derives bilingual content titles, falls back to kind", () => {
  assertEquals(suggestionTitle("add_watchlist", { symbol: "AAPL" }), {
    en: "Watch: AAPL",
    fr: "Surveillance : AAPL",
  });
  assertEquals(
    suggestionTitle("propose_order", {
      symbol: "VFV.TO",
      quantity: 10,
      side: "buy",
    }),
    {
      en: "Buy 10 VFV.TO",
      fr: "Achat : 10 VFV.TO",
    },
  );
  assertEquals(
    suggestionTitle("propose_order", { symbol: "VFV.TO", side: "sell" }).en,
    "Sell VFV.TO",
  );
  assertEquals(suggestionTitle("record_cash", { amount: 1250 }), {
    en: "Deposit: 1250",
    fr: "Dépôt : 1250",
  });
  assertEquals(
    suggestionTitle("record_cash", { amount: "40", kind: "withdrawal" }).fr,
    "Retrait : 40",
  );
  assertEquals(
    suggestionTitle("draft_strategy", { name: "Drawdown watch" }).en,
    "Strategy: Drawdown watch",
  );
  // Thin payloads still get content titles — rule title, spec, then draft text.
  assertEquals(
    suggestionTitle("draft_strategy", { rules: [{ title: "SHOP < 30" }] }).en,
    "Strategy: SHOP < 30",
  );
  assertEquals(
    suggestionTitle("draft_goal", {
      metric: "book_value",
      op: "gte",
      target: 100000,
    }).en,
    "Goal: book_value ≥ 100000",
  );
  assertEquals(
    suggestionTitle("draft_strategy", { text: "watch the deep names" }).en,
    "Strategy: watch the deep names",
  );
  assertEquals(suggestionTitle("draft_scan", { symbols: ["SHOP", "VFV"] }).en, "Scan: SHOP, VFV");
  assertEquals(
    suggestionTitle("draft_thesis", { title: "VFV analysis" }).en,
    "Thesis: VFV analysis",
  );
  assertEquals(
    suggestionTitle("draft_thesis", { thesis: "broad moat, cheap multiple" }).en,
    "Thesis: broad moat, cheap multiple",
  );
  assertEquals(suggestionTitle("draft_thesis", { symbol: "SHOP.TO" }).fr, "Thèse : SHOP.TO");
  assertEquals(suggestionTitle("draft_goal", { name: "House fund" }).fr, "Objectif : House fund");
  assertEquals(suggestionTitle("draft_scan", { theme: "dividends" }).en, "Scan: dividends");
  assertEquals(suggestionTitle("draft_swot", { symbol: "SHOP" }).en, "SWOT: SHOP");
  assertEquals(suggestionTitle("draft_swot", {}).en, "SWOT draft");
  assertEquals(
    suggestionTitle("draft_positions", {
      positions: [{ symbol: "A" }, { symbol: "B" }],
    }).en,
    "Positions (2)",
  );
  assertEquals(
    suggestionTitle("pin_memory", { memory: "saving for 2027" }).en,
    "Pin: saving for 2027",
  );
  // Thin payloads degrade to a readable draft label, never raw JSON.
  assertEquals(suggestionTitle("draft_strategy", {}).en, "Strategy draft");
  assertEquals(suggestionTitle("mystery_kind", {}).en, "Tally: mystery_kind");
});

Deno.test("undoChatAction is defined for every declarable kind", () => {
  for (const k of CHAT_ACTION_KINDS) {
    const r = undoChatAction({ kind: k, payload: {} });
    assert(r.ok, `kind ${k} should be undoable`);
  }
});

Deno.test("reaction vocabulary is closed", () => {
  assertEquals(REACTION_VOCABULARY.length, new Set(REACTION_VOCABULARY).size);
});

Deno.test("write-event vocabulary is closed and covers the spec list", () => {
  assertEquals(WRITE_EVENT_VOCABULARY.length, new Set(WRITE_EVENT_VOCABULARY).size);
  for (const ev of [
    "watch_added",
    "order_queued",
    "signal_updated",
    "position_logged",
    "account_added",
    "cash_recorded",
    "recurring_created",
    "scenario_saved",
    "split_recorded",
    "fill_recorded",
  ]) {
    assert((WRITE_EVENT_VOCABULARY as readonly string[]).includes(ev), `missing ${ev}`);
  }
});

Deno.test("chatSystemPrompt selects the register by tier", () => {
  const external = chatSystemPrompt(false);
  const internal = chatSystemPrompt(true);
  assert(internal !== external);
  // Internal names postures and holds the order grammar; external does not.
  assert(internal.includes("propose_order"));
  assert(!external.includes("propose_order"));
  assert(internal.includes("trim candidate"));
  for (const sys of [external, internal]) {
    assert(sys.includes('"reply"'));
    assert(sys.includes("draft_strategy"));
    assert(!sys.includes("execute_order"));
  }
});

Deno.test("countUnverifiedFigures flags inventions, spares names and horizons", () => {
  const allowed = [390.09, 350, -5, 18.4]; // price, rule thresholds, weightPct
  /* Real figure claims that match nothing — fabricated technicals like the
     AMAT draft's '$375.00 MA200' — count. */
  const fabricated =
    "The stock trades at $390.09 but sits below its 200-day moving average (MA200) of $375.00. " +
    "RSI14 reads 38 and the 30-day return is -10.3% on 1.2M shares. " +
    "It holds a 52-week range of $260.00 to $550.00, the 60th percentile. " +
    "A break below $350.00 or a daily drop beyond -5% ends the case at 18.4% weight.";
  /* 200/14/30/52/50-etc. are names and horizons — skipped; 375/38/10.3/1.2/
     260/550/60 are figures with no allowed match: 7 unverified. */
  assertEquals(countUnverifiedFigures(fabricated, allowed), 7);
  // Fully grounded prose — every number traces to context or a rule.
  const grounded =
    "Priced at $390.09, the position carries an 18.4% weight. " +
    "The case breaks below $350.00 and drifts on a day change under -5%.";
  assertEquals(countUnverifiedFigures(grounded, allowed), 0);
  // Sign-insensitive: a -10% rule vouches for 'a 10% slide'.
  assertEquals(countUnverifiedFigures("A 10% slide ends it.", [-10]), 0);
  assertEquals(countUnverifiedFigures("A 25% slide ends it.", [-10]), 1);
});

Deno.test("countBoilerplate catches banned phrasing, spares real claims", () => {
  assertEquals(
    countBoilerplate(
      "AMAT is a core holding in our portfolio, leveraging its dominant position " +
        "with strong fundamentals.",
    ),
    3,
  );
  // 'leading-edge' is a real term (process nodes), not the banned adjective.
  assertEquals(countBoilerplate("Tools for every leading-edge foundry."), 0);
  assertEquals(
    countBoilerplate("Priced at $390.09 with an 18.4% weight; the case breaks below $350.00."),
    0,
  );
  // Broken arithmetic prose: wrong-direction moves, self-contradicting
  // signs, intent-label narration, and compare-to-itself word salad.
  assertEquals(countBoilerplate("the stock has fallen more than -5% over the past week"), 1);
  assertEquals(countBoilerplate("an unrealized gain of -15.39%"), 1);
  assertEquals(countBoilerplate("The thesis is speculative given the drawdown."), 1);
  assertEquals(countBoilerplate("the portfolio weight is below its current weight percentage"), 1);
  // Semantic mislabels: a held position has no realized gain, and 'market
  // cap' claims a company-size figure the context never supplies. The
  // position's own 'market value' is honest accounting — left alone.
  assertEquals(countBoilerplate("The stock has a realized gain of 35.12%"), 1);
  assertEquals(countBoilerplate("with a market cap north of $3T"), 1);
  assertEquals(countBoilerplate("its current market value is CAD$3.72"), 0);
  // Field names narrated in parentheses are model leakage, not prose.
  assertEquals(
    countBoilerplate(
      "a break below its MA of $350 (price vs ma200) or weight above 0.015% (weightPct)",
    ),
    2,
  );
  // Honest phrasing stays clean — sign-correct losses and directional moves.
  assertEquals(countBoilerplate("an unrealized loss of 41.59% after a 5% daily drop"), 0);
});

Deno.test("parseVoiceLine accepts a bilingual line, drops the rest", () => {
  const ok = parseVoiceLine('{"en":"SHOP is on the watch list now.","fr":"SHOP est surveillé."}');
  assertEquals(ok?.en, "SHOP is on the watch list now.");
  assertEquals(parseVoiceLine('{"en":"only english"}'), null);
  assertEquals(parseVoiceLine("no json at all"), null);
  assertEquals(
    parseVoiceLine('{"en":"You should buy more SHOP.","fr":"Vous devriez acheter SHOP."}'),
    null,
  );
  // The reply-wrapped shape a chatty model might emit still parses.
  const wrapped = parseVoiceLine('{"reply":{"en":"Noted.","fr":"Noté."},"sources":[]}');
  assertEquals(wrapped?.fr, "Noté.");
});

Deno.test("errorCode passes codes and collapses raw messages", () => {
  assertEquals(errorCode(new Error("model_http_503")), "model_http_503");
  assertEquals(errorCode("reply_not_json"), "reply_not_json");
  assertEquals(
    errorCode(new Error('duplicate key value violates unique constraint "x"'), "write_failed"),
    "write_failed",
  );
  assertEquals(
    errorCode(new TypeError("error sending request for url (http://10.0.0.5)")),
    "unknown",
  );
  assertEquals(errorCode({ error: "x" }), "unknown");
});

Deno.test("countUnverifiedFigures accepts honest rounding, not invention (D11)", () => {
  // 14.7739% share, 12.7629% gain supplied; the reason rounds them.
  assertEquals(countUnverifiedFigures("About 15% of my portfolio, up 13%.", [14.7739, 12.7629]), 0);
  assertEquals(countUnverifiedFigures("About 14.8% of my portfolio.", [14.7739]), 0);
  assertEquals(countUnverifiedFigures("About 25% of my portfolio.", [14.7739]), 1);
});

Deno.test("isLongDraft holds a reason to 60-120 words in short sentences (D17)", () => {
  const amat =
    "I own Applied Materials because AI is driving years of spending on new chip factories, and it sells the equipment for the fastest-growing parts of it. It's also earning more on each sale and building a steadier services business. I'd reconsider if management stops expecting next year to grow, or if gross margin falls below about 47% for 2 quarters in a row. I'm not counting on China sales. I expect big price swings and won't sell on a drop alone.";
  assert(!isLongDraft(amat));
  assert(isLongDraft(`${amat} ${amat}`)); // over 130 words
  assert(
    isLongDraft(
      "The share delivers targeted exposure while the gain offsets the basis against extended market cycles that keep turning over and over again through every quarter of every single year without any pause at all ever.",
    ),
  );
});

Deno.test("countAdviceWording catches telling the holder what to do (B3)", () => {
  assertEquals(countAdviceWording("This warrants retention of the position."), 1);
  assertEquals(countAdviceWording("The gain justifies retaining this allocation."), 2);
  assertEquals(countAdviceWording("Vous devriez vendre."), 2);
  assertEquals(countAdviceWording("I own it for the dividend. I would reconsider below US$84."), 0);
  // The holder's own resolve is not advice (P7); telling them to sell is.
  assertEquals(countAdviceWording("I expect big swings and won't sell on a drop alone."), 0);
  assertEquals(countAdviceWording("Sell if it drops."), 1);
});

Deno.test("countUnrounded flags four-decimal noise", () => {
  assertEquals(countUnrounded("a 14.7739 percent share and 117.62 basis"), 1);
  assertEquals(countUnrounded("15 % de mon portefeuille, 1 090 $"), 0);
});

Deno.test("buildDraftPrompt asks for the thesis principles in both languages (D17)", () => {
  const prompt = buildDraftPrompt("draft-thesis", { symbol: "SOL" });
  assert(prompt.includes('"thesisFr"'));
  assert(prompt.includes("60 to 120 words"));
  assert(prompt.includes("archetype, intent"));
  assert(prompt.includes("drivers[], checks[]"));
  // L6: the prompt asks for business triggers, never price rules.
  assert(!prompt.includes("breakRules"));
  assert(prompt.includes("never the share price"));
});

/* ---- Tuned to the beginner voice (AI audit 2026-11-02, batch 1) ---- */

const mkReply = (en: string, fr = en) => ({
  en,
  fr,
  sources: ["book"],
  actions: [],
  warnings: [] as string[],
});

const FIXTURE = shapeChatContext({
  marked: {
    totalValue: "33350.00",
    cashTotal: "0.00",
    positions: [
      {
        symbol: "XEQT.TO",
        valueBase: "24150.00",
        weightPct: 72.41363636,
        unrealizedGainPct: 8.2154,
      },
      { symbol: "VFV.TO", valueBase: "9200.00", weightPct: 27.58636364, unrealizedGainPct: -2.1 },
    ],
  },
  checkups: [
    {
      id: "t1",
      symbol: "XEQT.TO",
      status: "drifting",
      thesis: "I own it for the whole world.",
      breakRules: [{ ruleIdent: "b1", title: "price below $30" }],
      driftRules: [{ ruleIdent: "d1", title: "falls more than 5% in a day" }],
      evalDetail: { rules: [{ ruleIdent: "d1", fired: true, observed: -6.24 }] },
    },
  ],
  goals: [
    {
      id: "g1",
      title: "Keep cash",
      status: "behind",
      metric: "cash_pct",
      op: "gte",
      target: 5,
      deadline: "2026-12-31",
      evalDetail: { observed: 3.04 },
    },
  ],
});

Deno.test("verifyReplyClaims accepts the rounding the beginner voice asks for", () => {
  const ok = [
    "XEQT is about 72% of your portfolio.",
    "XEQT is 72.4% of your portfolio.",
    "Your portfolio is worth about CA$33,000.",
    "Your portfolio is worth CA$33,350.",
    "You hold 2 funds.",
    "Cash is 3% now. The target is at least 5% by December 31.",
    "It fell about 6% in a day.",
  ];
  for (const en of ok) {
    const w = verifyReplyClaims(mkReply(en), new Set(["book"]), FIXTURE.numbers);
    assertEquals(w, [], en);
  }
});

Deno.test("verifyReplyClaims still flags figures nothing rounds from", () => {
  for (const [en, code] of [
    ["XEQT is about 100% of your portfolio.", "unverified_number:100"],
    ["It could reach CA$50,000.", "unverified_number:50000"],
    ["XEQT is 75% of your portfolio.", "unverified_number:75"],
  ]) {
    const w = verifyReplyClaims(mkReply(en), new Set(["book"]), FIXTURE.numbers);
    assert(w.includes(code), `${en} -> ${w.join(",")}`);
  }
});

Deno.test("roundsFrom: half the written place, trailing zeros, 5% cap", () => {
  assert(roundsFrom("72", 72.4136));
  assert(roundsFrom("72.4", 72.4136));
  assert(roundsFrom("33000", 33350));
  assert(!roundsFrom("100", 72.4136));
  assert(!roundsFrom("74", 72.4136));
  assert(!roundsFrom("0", 0.4));
});

Deno.test("adviceTier catches telling the holder to buy, sell or trim", () => {
  for (const t of [
    "Time to sell SHOP.",
    "I'd trim SHOP here and sell the rest.",
    "You could buy more on this dip.",
    "We recommend selling half.",
    "Il faut vendre maintenant.",
    "Je vendrais SHOP ici.",
  ]) {
    assertEquals(adviceTier(t), "advice_like", t);
  }
  for (const t of [
    "You sold 5 shares last week.",
    "SHOP.TO reads as a trim candidate on this evidence.",
    "The sell-off hit tech stocks.",
    "You could add an alert for this.",
    "Vous pourriez garder un œil sur SHOP.",
  ]) {
    assertEquals(adviceTier(t), "informational", t);
  }
});

Deno.test("shapeChatContext sends rounded figures in the app's words", () => {
  const ctx = FIXTURE.ctx as {
    portfolio: { holdings: { sharePct: number; gainPct: number }[] };
    checkups: {
      status: string;
      earlyWarnings: { watches: string; hit?: boolean; now?: number }[];
    }[];
    goals: { status: string; target: string; now: string; measures: string }[];
    counts: { holdings: number; needALook: number };
  };
  assertEquals(ctx.portfolio.holdings[0].sharePct, 72.4);
  assertEquals(ctx.portfolio.holdings[0].gainPct, 8.2);
  assertEquals(ctx.checkups[0].status, "take a look");
  assertEquals(ctx.checkups[0].earlyWarnings[0], {
    watches: "falls more than 5% in a day",
    hit: true,
    now: -6.2,
  });
  assertEquals(ctx.goals[0].target, "at least 5%");
  assertEquals(ctx.goals[0].now, "3%");
  assertEquals(ctx.goals[0].measures, "cash as a share of the portfolio");
  assertEquals(ctx.counts.holdings, 2);
  assertEquals(ctx.counts.needALook, 2);
  // No retired status word reaches the model.
  assert(!/healthy|drifting|broken|unscanned/.test(JSON.stringify(ctx)));
});

Deno.test("statusWord maps every stored status onto the one scale", () => {
  assertEquals(statusWord("healthy"), "on track");
  assertEquals(statusWord("broken"), "off track");
  assertEquals(statusWord("unscanned"), "not checked yet");
  assertEquals(statusWord("achieved"), "reached");
});

Deno.test("chat prompts carry the beginner voice, not exact cents", () => {
  for (const sys of [chatSystemPrompt(false), chatSystemPrompt(true)]) {
    assert(sys.includes("sentences under 15"));
    assert(sys.includes('"check-up" (never "thesis")'));
    assert(!sys.includes("CA$4,051.50"));
  }
});

Deno.test("parseDigestLines drops advice-like pairs and keeps the rest", () => {
  const r = parseDigestLines(
    '{"en":["SHOP reported earnings; you own it.","Time to sell SHOP."],"fr":["SHOP a publié ses résultats.","Il faut vendre SHOP."]}',
  );
  assertEquals(r, {
    en: ["SHOP reported earnings; you own it."],
    fr: ["SHOP a publié ses résultats."],
  });
  assertEquals(parseDigestLines('{"en":["Buy now!"],"fr":["Achetez !"]}'), null);
  assertEquals(parseDigestLines("not json"), null);
});

Deno.test("parseDigestLinks keeps only real headlines and real check-up items (D18)", () => {
  const refs = new Set(["D1", "D2", "C1"]);
  const r = parseDigestLinks(
    JSON.stringify({
      en: ["x"],
      fr: ["x"],
      links: [
        { i: 0, to: "D1" },
        { i: 0, to: "d1" }, // a repeat, any case
        { i: 0, to: "D2" },
        { i: 0, to: "C1" }, // a third on one headline
        { i: 1, to: "D9" }, // not in the CHECKUP block
        { i: 5, to: "C1" }, // no such headline
        { i: 1.5, to: "C1" },
        { i: "1", to: "C1" },
        { i: 1, to: "C1" },
      ],
    }),
    2,
    refs,
  );
  assertEquals(r, [
    { i: 0, to: "D1" },
    { i: 0, to: "D2" },
    { i: 1, to: "C1" },
  ]);
  assertEquals(parseDigestLinks('{"en":["x"],"fr":["x"]}', 2, refs), []);
  assertEquals(parseDigestLinks("not json", 2, refs), []);
});

Deno.test("digestLinkWord speaks the app's words", () => {
  assertEquals(digestLinkWord("thesis:drifting"), "check-up take a look");
  assertEquals(digestLinkWord("position"), "you own it");
  assertEquals(digestLinkWord(undefined), undefined);
});

Deno.test("sources written in the app's words map back to their ids", () => {
  const r = parseChatReply(
    JSON.stringify({
      reply: { en: "Cash is 3.4%.", fr: "L'encaisse est de 3,4 %." },
      sources: ["portfolio", "Check-ups", "book", "quote:MSFT"],
      actions: [],
    }),
  );
  assertEquals(r.sources, ["book", "theses", "quote:MSFT"]);
  // The voice rule says so too: the words are for the text, not the ids.
  assert(chatSystemPrompt(false).includes('"sources" keeps\nits exact ids'));
});
