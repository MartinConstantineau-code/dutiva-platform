/**
 * Deno tests — the §5 what-if from the server side (D41): the gate's
 * param shapes, the executor over the holder's body, every lever's
 * direction, bounds, the unknown answers, results traced back to
 * charterMath, and the figure check on replies — an off-card number is
 * a projection the model computed itself.
 */
import { assert, assertEquals } from "jsr:@std/assert";
import { gateToolCall, runToolRound, toolPromptBlock } from "./tools.ts";
import { readToolRegistry } from "./toolExec.ts";
import { whatIfExecutor, whatIfLevers, whatIfResults } from "./whatIf.ts";
import { verifyWhatIfFigures } from "./chat.ts";
import { runWhatIf, type WhatIfResult } from "../../../src/data/charterWhatIf.ts";
import {
  blendedReturnExact,
  fundedRatioExact,
  futureValueExact,
  goalMix,
  riskRead,
  yearsUntilExact,
} from "../../../src/data/charterMath.ts";
import { decAdd, decDiv, decMul, decSub, decimalText } from "../../../src/data/fx.ts";
import { emptyCharterBody } from "../../../src/data/charterRules.ts";
import type { CharterBody, CharterGoal } from "../../../src/data/charterTypes.ts";

const NOW = new Date("2026-11-15T12:00:00Z");
const REG = readToolRegistry({ webSearch: false, whatIf: true });

const GOAL: CharterGoal = {
  id: "g-home",
  name: "Home down payment",
  targetReal: 80_000,
  targetDate: "2032-06-30",
  priority: "essential",
  flexibility: "fixed",
  accounts: [],
  assignedBalance: 20_000,
  monthlyContribution: 500,
  notes: "",
};

function body(over: (b: CharterBody) => void = () => {}): CharterBody {
  const b = emptyCharterBody();
  b.goals = [{ ...GOAL }];
  b.costsRisks.weightedMerPct = 0.25;
  b.costsRisks.fxCostPct = 0.05;
  over(b);
  return b;
}

const run = (
  ask: { goalId: unknown; lever: unknown; value: unknown },
  b: CharterBody = body(),
): WhatIfResult => runWhatIf(ask, { body: b, investable: 60_000, now: NOW });

const ok = (r: WhatIfResult) => {
  assert(r.kind === "ok", JSON.stringify(r));
  return r as Extract<WhatIfResult, { kind: "ok" }>;
};

Deno.test("the gate admits what_if's own param shapes only", () => {
  const good = gateToolCall(
    {
      tool: "what_if",
      args: { goalId: "g-home", lever: "monthlyContribution", value: { change: -200 } },
    },
    REG,
  );
  assert(good.ok);
  if (good.ok) {
    assertEquals(good.args.lever, "monthlyContribution");
    assertEquals(good.args.value, { change: -200 });
  }
  for (const [args, reason] of [
    [{ lever: "targetReal", value: 60_000 }, "missing_param:goalId"],
    [{ goalId: "g-home", value: 60_000 }, "missing_param:lever"],
    [{ goalId: "g-home", lever: "targetReal" }, "missing_param:value"],
    [{ goalId: "g-home", lever: "riskProfile", value: 1 }, "bad_param:lever"],
    [{ goalId: "g-home", lever: "targetReal", value: 1, extra: 1 }, "undeclared_param:extra"],
    [{ goalId: "home\nhack", lever: "targetReal", value: 1 }, "bad_param:goalId"],
  ] as const) {
    const g = gateToolCall({ tool: "what_if", args: args as Record<string, unknown> }, REG);
    assert(!g.ok, JSON.stringify(args));
    if (!g.ok) assertEquals(g.reason, reason);
  }
});

Deno.test("the executor projects over the holder's body and names its lever", async () => {
  const b = body();
  const exec = whatIfExecutor({ body: b, investable: 60_000, currency: "CAD" });
  const results = await runToolRound(
    [{ tool: "what_if", args: { goalId: "home", lever: "targetDate", value: "2034-01-01" } }],
    REG,
    { what_if: exec },
  );
  assertEquals(results.length, 1);
  const r = results[0];
  assert(r.ok);
  assertEquals(r.id, "whatif:g-home");
  const data = r.data as Extract<WhatIfResult, { kind: "ok" }>;
  assertEquals(data.kind, "ok");
  assertEquals(data.currency, "CAD");
  assertEquals(whatIfLevers(whatIfResults(results)), ["targetDate"]);
  /* Its figures are citable — the card's whole figure space. */
  assert((r.figures ?? []).includes(data.after.cases[1].projected));
  /* The tool registers only with the Charter — a no-Charter registry
     refuses the call, never guesses. */
  const noCharter = gateToolCall(
    { tool: "what_if", args: { goalId: "x", lever: "targetReal", value: 1 } },
    readToolRegistry({ webSearch: false }),
  );
  assert(!noCharter.ok);
  assert(toolPromptBlock(REG).includes("what_if("));
});

Deno.test("every lever moves its own field in its own direction", () => {
  assert(
    ok(run({ goalId: "g-home", lever: "monthlyContribution", value: 300 })).after.cases[1]
      .projected <
      ok(run({ goalId: "g-home", lever: "monthlyContribution", value: 500 })).after.cases[1]
        .projected,
  );
  assert(
    ok(run({ goalId: "g-home", lever: "targetDate", value: "2036-01-01" })).after.cases[1]
      .projected >
      ok(run({ goalId: "g-home", lever: "monthlyContribution", value: 500 })).before.cases[1]
        .projected,
  );
  assert(
    ok(run({ goalId: "g-home", lever: "targetReal", value: 60_000 })).after.cases[1].gap <
      ok(run({ goalId: "g-home", lever: "targetReal", value: 80_000 })).after.cases[1].gap,
  );
  assert(
    ok(run({ goalId: "g-home", lever: "assignedBalance", value: 30_000 })).after.cases[1]
      .projected >
      ok(run({ goalId: "g-home", lever: "assignedBalance", value: 20_000 })).after.cases[1]
        .projected,
  );
  const fee = ok(run({ goalId: "g-home", lever: "feePct", value: 1.2 }));
  assert(fee.after.cases.every((c, i) => c.projected < fee.before.cases[i].projected));
});

Deno.test("bounds come from the field's own schema — an out-of-schema value refuses", () => {
  for (const [lever, value] of [
    ["monthlyContribution", -1],
    ["targetReal", -50],
    ["assignedBalance", 200_000_000],
    ["feePct", 11],
    ["targetDate", "soon"],
  ] as const) {
    const r = run({ goalId: "g-home", lever, value });
    assertEquals(r.kind, "refused", `${lever}=${JSON.stringify(value)}`);
    if (r.kind === "refused") assertEquals(r.reason, "out_of_bounds");
  }
});

Deno.test("a missing input is unknown, naming what's missing — never a default", () => {
  assertEquals(run({ goalId: "cottage", lever: "targetReal", value: 1 }).kind, "unknown");
  const noDate = run(
    { goalId: "g-home", lever: "targetReal", value: 70_000 },
    body((b) => {
      b.goals[0].targetDate = null;
    }),
  );
  assert(noDate.kind === "unknown");
  if (noDate.kind === "unknown") assert(noDate.missing.includes("goals.N.targetDate"));
  const noFee = run(
    { goalId: "g-home", lever: "feePct", value: 1 },
    body((b) => {
      b.costsRisks.weightedMerPct = null;
    }),
  );
  assert(noFee.kind === "unknown");
  /* A null measure never reads as zero — the whole answer is unknown. */
  if (noFee.kind === "unknown") assert(noFee.missing.includes("costsRisks.weightedMerPct"));
});

Deno.test("every result is charterMath's — same functions, same inputs, same numbers", () => {
  const b = body();
  const r = ok(run({ goalId: "g-home", lever: "feePct", value: 1.5 }, b));
  const after = { ...GOAL }; // feePct moves no goal field — the drag does
  const profile = riskRead(b, 60_000, NOW).profile ?? "balanced";
  const mix = goalMix(after, profile, NOW);
  const n = yearsUntilExact(after.targetDate, NOW) ?? "0";
  const cases = ["low", "base", "high"] as const;
  /* The after side moves by the fee change alone — the new 1.5 less
     the measured 0.25 + 0.05; the before side is the Charter's own. */
  const measured = decAdd(
    decimalText(b.costsRisks.weightedMerPct) ?? "0",
    decimalText(b.costsRisks.fxCostPct) ?? "0",
  );
  for (const [i, sc] of cases.entries()) {
    const plain = blendedReturnExact(mix, b.assumptions, sc);
    assert(plain !== null);
    const before = r.before.cases[i];
    assertEquals(before.returnPct, Number(plain));
    assertEquals(before.fundedRatio, Number(fundedRatioExact(after, plain, NOW)));
    const ret = decSub(plain, decSub("1.5", measured));
    const c = r.after.cases[i];
    assertEquals(c.returnPct, Number(ret));
    const projected = futureValueExact(
      after.assignedBalance,
      decMul(decimalText(after.monthlyContribution) ?? "0", "12"),
      decDiv(ret, "100"),
      n,
    );
    assert(projected !== null);
    assertEquals(c.projected, Number(projected));
    assertEquals(c.fundedRatio, Number(fundedRatioExact(after, ret, NOW)));
  }
});

Deno.test(
  "the figure check: card and holder figures pass, an off-card one flags projection",
  () => {
    const b = body();
    const r = ok(
      run({ goalId: "g-home", lever: "monthlyContribution", value: { change: -200 } }, b),
    );
    const allowed = new Set<number>(r.figures);
    for (const f of [500, -200]) allowed.add(f); // the holder's own input
    const reply = { en: "", fr: "", sources: [], actions: [], warnings: [] };
    assertEquals(
      verifyWhatIfFigures(
        { ...reply, en: "The low case stays a case.", fr: "Le cas bas reste un cas." },
        allowed,
      ),
      [],
    );
    const clean = verifyWhatIfFigures(
      {
        ...reply,
        en: `At the base case it projects to about CA$${Math.round(r.after.cases[1].projected)}.`,
        fr: `Selon le scénario de base, environ ${Math.round(r.after.cases[1].projected)} $ CA.`,
      },
      allowed,
    );
    assertEquals(clean, []);
    /* A figure the card doesn't carry — the model computed it, and the
     turn says so (D40's flag, on the reply). */
    const flagged = verifyWhatIfFigures(
      { ...reply, en: "You'd have CA$123,456.", fr: "Vous auriez 123 456 $ CA." },
      allowed,
    );
    assertEquals(flagged, ["projection:123456"]);
  },
);
