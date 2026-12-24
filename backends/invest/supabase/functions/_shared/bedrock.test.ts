/**
 * bedrock.test.ts — the Canada-only contract for the `bedrock` provider
 * kind, and the cost/ceiling arithmetic in aiCost.ts. Everything here is
 * pure or faked — no AWS call, no credential.
 */
import { assertEquals, assert, assertStringIncludes } from "jsr:@std/assert";
import {
  BEDROCK_TEXT_RESPONSE_LIMIT,
  bedrockCanadaModelOk,
  bedrockConverse,
  bedrockConverseImage,
  bedrockCreds,
  bedrockModelSees,
  bedrockRegion,
  bedrockRouteError,
  type BedrockWire,
} from "./bedrock.ts";
import {
  aiSpendReport,
  budgetVerdict,
  type CeilingDeps,
  estimateCost,
  monthSpend,
  allRungsSkippedByCeiling,
  rungSkippedByCeiling,
  type AiBudget,
  type AiPrice,
  type SpendGate,
  torontoMonthKey,
} from "./aiCost.ts";

const PROVIDER = {
  id: "bedrock_ca",
  kind: "bedrock",
  endpoint: "bedrock-runtime.ca-central-1.amazonaws.com",
  model: "ca.anthropic.claude-haiku-5-5",
  apiKeyEnv: "BEDROCK_CA",
};

// ---------- Canada-only validation ----------

Deno.test("bedrock region: parses the endpoint's region", () => {
  assertEquals(bedrockRegion("bedrock-runtime.ca-central-1.amazonaws.com"), "ca-central-1");
  assertEquals(bedrockRegion("https://bedrock-runtime.ca-west-1.amazonaws.com/"), "ca-west-1");
  assertEquals(bedrockRegion("ca-central-1"), "ca-central-1");
  assertEquals(bedrockRegion(""), null);
  assertEquals(bedrockRegion("not-a-region"), null);
});

Deno.test("bedrock region: only the two Canadian Regions validate", () => {
  assertEquals(
    bedrockRouteError(
      { ...PROVIDER, endpoint: "bedrock-runtime.ca-west-1.amazonaws.com" },
      "invest_ai",
    ),
    null,
  );
  assertEquals(
    bedrockRouteError(
      { ...PROVIDER, endpoint: "bedrock-runtime.us-east-1.amazonaws.com" },
      "invest_ai",
    ),
    "bedrock_region",
  );
  assertEquals(
    bedrockRouteError({ ...PROVIDER, endpoint: "example.com" }, "invest_ai"),
    "bedrock_region",
  );
});

Deno.test(
  "bedrock model scope: allowlist — ca profile and known bare ids pass, all else refused",
  () => {
    assert(bedrockCanadaModelOk("ca.anthropic.claude-haiku-5-5"));
    // Bare in-region ids from the documented Bedrock vendors.
    for (const id of [
      "anthropic.claude-haiku-5-5",
      "amazon.nova-lite-v1:0",
      "cohere.command-r-v1:0",
      "meta.llama4-scout-17b",
      "mistral.mistral-large-3",
    ]) {
      assert(bedrockCanadaModelOk(id), `${id} should pass`);
    }
    // US, global, and any other geo scope — including one AWS adds later.
    for (const id of [
      "us.anthropic.claude-haiku-5-5",
      "global.anthropic.claude-haiku-5-5",
      "eu.anthropic.claude-haiku-5-5",
      "apac.anthropic.claude-haiku-5-5",
      "xx.anthropic.claude-haiku-5-5",
      "sa.amazon.nova-lite-v1:0",
      "unknownvendor.some-model-1",
    ]) {
      assert(!bedrockCanadaModelOk(id), `${id} should be refused`);
    }
    assertEquals(
      bedrockRouteError({ ...PROVIDER, model: "us.anthropic.claude-haiku-5-5" }, "invest_ai"),
      "bedrock_model_scope",
    );
    assertEquals(
      bedrockRouteError({ ...PROVIDER, model: "xx.anthropic.claude-haiku-5-5" }, "invest_ai"),
      "bedrock_model_scope",
    );
    assertEquals(bedrockRouteError(PROVIDER, "invest_ai"), null);
  },
);

Deno.test("bedrock vision: a text-only model is refused for the vision route at load", () => {
  assert(bedrockModelSees("ca.anthropic.claude-haiku-5-5"));
  assert(!bedrockModelSees("amazon.titan-text-express"));
  assertEquals(
    bedrockRouteError({ ...PROVIDER, model: "amazon.titan-text-express" }, "invest_ai_vision"),
    "bedrock_no_vision",
  );
  // A text-only id still validates for text routes — the refusal is per route.
  assertEquals(
    bedrockRouteError({ ...PROVIDER, model: "amazon.titan-text-express" }, "invest_ai"),
    null,
  );
  assertEquals(bedrockRouteError(PROVIDER, "invest_ai_vision"), null);
});

// ---------- credentials ----------

Deno.test("bedrock creds: named edge secrets only — missing or blank names yield null", () => {
  const env = {
    get: (n: string) =>
      (
        ({
          BEDROCK_CA_ACCESS_KEY_ID: "AKIAFAKE",
          BEDROCK_CA_SECRET_ACCESS_KEY: "secret",
          BEDROCK_CA_SESSION_TOKEN: "tok",
        }) as Record<string, string>
      )[n],
  };
  const c = bedrockCreds("BEDROCK_CA", env);
  assertEquals(c, {
    accessKeyId: "AKIAFAKE",
    secretAccessKey: "secret",
    sessionToken: "tok",
  });
  assertEquals(bedrockCreds("MISSING", env), null);
  assertEquals(bedrockCreds(null, env), null);
});

// ---------- converse via the wire seam ----------

function fakeWire(events: Record<string, unknown>[]): BedrockWire {
  return {
    streamText: async function* () {
      for (const e of events) yield e;
    },
    streamImage: async function* () {
      yield { contentBlockDelta: { delta: { text: '{"positions":[{"symbol":"XEQT.TO","quantity":"10"}]}' } } };
      yield { metadata: { usage: { inputTokens: 120, outputTokens: 30 } } };
    },
  };
}

Deno.test("bedrock converse: deltas join into the reply, usage and TTFT recorded", async () => {
  const r = await bedrockConverse(
    PROVIDER,
    "sys",
    "hello",
    700,
    5000,
    fakeWire([
      { contentBlockDelta: { delta: { text: '{"en":"Hello.' } } },
      { contentBlockDelta: { delta: { text: '","fr":"Bonjour."}' } } },
      { metadata: { usage: { inputTokens: 500, outputTokens: 12 } } },
    ]),
  );
  assertEquals(r.text, '{"en":"Hello.","fr":"Bonjour."}');
  assertEquals(r.promptTokens, 500);
  assertEquals(r.completionTokens, 12);
  assert(r.ttftMs !== null && r.ttftMs >= 0);
});

Deno.test("bedrock converse: over-limit model text fails closed", async () => {
  const over = "x".repeat(BEDROCK_TEXT_RESPONSE_LIMIT + 1);
  let err = "";
  try {
    await bedrockConverse(
      PROVIDER,
      "sys",
      "hello",
      700,
      5000,
      fakeWire([{ contentBlockDelta: { delta: { text: over } } }]),
    );
  } catch (e) {
    err = e instanceof Error ? e.message : "";
  }
  assertEquals(err, "model_response_too_large");
});

Deno.test("bedrock converse: the exact model-text ceiling remains accepted", async () => {
  const exact = "x".repeat(BEDROCK_TEXT_RESPONSE_LIMIT);
  const r = await bedrockConverse(
    PROVIDER,
    "sys",
    "hello",
    700,
    5000,
    fakeWire([{ contentBlockDelta: { delta: { text: exact } } }]),
  );
  assertEquals(r.text.length, BEDROCK_TEXT_RESPONSE_LIMIT);
});

Deno.test("bedrock vision: over-limit streamed model text fails closed", async () => {
  const over = "x".repeat(BEDROCK_TEXT_RESPONSE_LIMIT + 1);
  const wire: BedrockWire = {
    streamText: async function* () {},
    streamImage: async function* () {
      yield { contentBlockDelta: { delta: { text: over } } };
    },
  };
  let err = "";
  try {
    await bedrockConverseImage(
      PROVIDER,
      "extract",
      "data:image/png;base64,iVBORw0KGgo=",
      800,
      5000,
      wire,
    );
  } catch (e) {
    err = e instanceof Error ? e.message : "";
  }
  assertEquals(err, "model_response_too_large");
});

Deno.test("bedrock converse: an empty stream is model_empty, like every rung", async () => {
  let err = "";
  try {
    await bedrockConverse(PROVIDER, "sys", "hello", 700, 5000, fakeWire([]));
  } catch (e) {
    err = e instanceof Error ? e.message : "";
  }
  assertEquals(err, "model_empty");
});

Deno.test("bedrock vision: image block goes in, JSON text comes out", async () => {
  const dataUrl = "data:image/png;base64,iVBORw0KGgo=";
  let seen: Parameters<BedrockWire["streamImage"]>[0] | null = null;
  const base = fakeWire([]);
  const wire: BedrockWire = {
    streamText: base.streamText,
    streamImage: async function* (args) {
      seen = args;
      yield { contentBlockDelta: { delta: { text: '{"positions":[{"symbol":"XEQT.TO","quantity":"10"}]}' } } };
      yield { metadata: { usage: { inputTokens: 120, outputTokens: 30 } } };
    },
  };
  const r = await bedrockConverseImage(PROVIDER, "extract", dataUrl, 800, 5000, wire);
  assertStringIncludes(r.text, "XEQT.TO");
  assertEquals(r.promptTokens, 120);
  const sent = seen as Parameters<BedrockWire["streamImage"]>[0] | null;
  assertEquals(sent?.inferenceConfig, { maxTokens: 800, temperature: 0.1 });
  assertEquals(sent?.messages[0].content[0], { text: "extract" });
  const image = sent?.messages[0].content[1].image as
    | { format?: string; source?: { bytes?: Uint8Array } }
    | undefined;
  assertEquals(image?.format, "png");
  assertEquals(image?.source?.bytes?.length, 8);
  let err = "";
  try {
    await bedrockConverseImage(
      PROVIDER,
      "extract",
      "https://evil.example/x.png",
      800,
      5000,
      fakeWire([]),
    );
  } catch (e) {
    err = e instanceof Error ? e.message : "";
  }
  assertEquals(err, "bedrock_image_format");
});

// ---------- cost arithmetic ----------

const HAIKU_PRICE: AiPrice = {
  providerId: "bedrock_ca",
  inputPerMtok: 0.11,
  outputPerMtok: 0.55,
  ccy: "USD",
  checkedOn: "2026-11-14",
  sourceUrl: "https://aws.amazon.com/bedrock/pricing/",
};

Deno.test("cost: input and output price per million tokens", () => {
  // 1M in + 1M out = 0.11 + 0.55 = 0.66 USD (AWS list price sanity check).
  assertEquals(estimateCost(HAIKU_PRICE, 1_000_000, 1_000_000), {
    cost: 0.66,
    ccy: "USD",
    state: "ok",
  });
  // A typical turn: 5k in, 600 out → 0.00055 + 0.00033 = 0.00088.
  assertEquals(estimateCost(HAIKU_PRICE, 5_000, 600), {
    cost: 0.00088,
    ccy: "USD",
    state: "ok",
  });
  // An honestly-zero call costs zero, and says so.
  assertEquals(estimateCost(HAIKU_PRICE, 0, 0), { cost: 0, ccy: "USD", state: "ok" });
});

Deno.test("cost: no price row logs NULL 'unpriced' — never a guess", () => {
  assertEquals(estimateCost(null, 5_000, 600), { cost: null, ccy: null, state: "unpriced" });
  assertEquals(estimateCost(undefined, 5_000, 600), {
    cost: null,
    ccy: null,
    state: "unpriced",
  });
});

Deno.test("cost: unreported usage is NULL 'unknown' — never a free call that wasn't", () => {
  // A stream cut before its metadata event reports no usage; logging
  // zero would understate spend, the thing the column's rule forbids.
  assertEquals(estimateCost(HAIKU_PRICE, null, 600), {
    cost: null,
    ccy: "USD",
    state: "unknown",
  });
  assertEquals(estimateCost(HAIKU_PRICE, 500, null), {
    cost: null,
    ccy: "USD",
    state: "unknown",
  });
  assertEquals(estimateCost(HAIKU_PRICE, null, null), {
    cost: null,
    ccy: "USD",
    state: "unknown",
  });
});

// ---------- the monthly ceiling ----------

const BUDGET: AiBudget = { providerId: "bedrock_ca", ceiling: 25, ccy: "USD", near: 0.9 };

Deno.test("ceiling: uncapped providers always serve", () => {
  assertEquals(budgetVerdict(1_000_000, null), "uncapped");
});

Deno.test("ceiling: under, near, and reached", () => {
  assertEquals(budgetVerdict(10, BUDGET), "ok");
  assertEquals(budgetVerdict(22.5, BUDGET), "near"); // 90% of 25
  assertEquals(budgetVerdict(25, BUDGET), "reached");
  assertEquals(budgetVerdict(30, BUDGET), "reached");
});

// ---------- the shared ceiling gate (one helper, every walk) ----------

function fakeCeilingDeps(spend: number | null) {
  const telemetry: Record<string, unknown>[] = [];
  const notices: { key: string; kind: string }[] = [];
  const deps: CeilingDeps = {
    spend: () => Promise.resolve(spend),
    telemetry: (ev) => {
      telemetry.push(ev);
      return Promise.resolve();
    },
    notice: (key, kind) => {
      notices.push({ key, kind });
      return Promise.resolve();
    },
  };
  return { deps, telemetry, notices };
}

function gateWith(spend: number | null = 0): SpendGate {
  return {
    prices: new Map(),
    budgets: new Map([[BUDGET.providerId, BUDGET]]),
    spends: new Map([["bedrock_ca", spend]]),
    monthKey: torontoMonthKey(),
  };
}

Deno.test("gate: every route skips a capped rung and the next rung serves", async () => {
  /* The same helper each walk calls before its provider call. Simulating
     the walk: a reached-ceiling rung is skipped, so rung two serves. */
  const routes = ["invest_ai", "invest_ai_ambient", "invest_ai_vision"];
  for (const route of routes) {
    const { deps, telemetry, notices } = fakeCeilingDeps(30);
    const gate = gateWith(30);
    const capped = { id: "bedrock_ca", rung: 1 };
    const fallback = { id: "self_hosted", rung: 2 };
    let served: string | null = null;
    for (const p of [capped, fallback]) {
      if (await rungSkippedByCeiling(deps, gate, p, route)) continue;
      served = p.id;
      break;
    }
    assertEquals(served, "self_hosted", `${route}: capped rung must yield to the next`);
    const skip = telemetry.find((t) => t.outcome === "skipped_ceiling");
    assertEquals(skip?.route, route);
    assertEquals(skip?.provider_id, "bedrock_ca");
    assert(
      notices.some((n) => n.kind === "spend_reached"),
      `${route}: founder notice`,
    );
  }
});

Deno.test("gate: when every rung is capped, the provider stub is never called", async () => {
  const { deps, telemetry } = fakeCeilingDeps(30);
  const budgets = new Map([
    ["bedrock_ca", BUDGET],
    ["second_cloud", { ...BUDGET, providerId: "second_cloud" }],
  ]);
  const gate: SpendGate = {
    prices: new Map(),
    budgets,
    spends: new Map([
      ["bedrock_ca", 30],
      ["second_cloud", 30],
    ]),
    monthKey: torontoMonthKey(),
  };
  const providers = [
    { id: "bedrock_ca", rung: 1 },
    { id: "second_cloud", rung: 2 },
  ];
  let providerCalls = 0;
  let skipped = 0;
  for (const p of providers) {
    if (await rungSkippedByCeiling(deps, gate, p, "invest_ai")) {
      skipped++;
      continue;
    }
    providerCalls++;
  }
  assertEquals(allRungsSkippedByCeiling(skipped, providers.length), true);
  assertEquals(providerCalls, 0);
  assertEquals(telemetry.filter((t) => t.outcome === "skipped_ceiling").length, 2);
});

Deno.test("gate: near-ceiling still serves but warns once; under serves quietly", async () => {
  const near = fakeCeilingDeps(23); // 23/25 = 92% → near
  assertEquals(
    await rungSkippedByCeiling(near.deps, gateWith(23), { id: "bedrock_ca", rung: 1 }, "invest_ai"),
    false,
  );
  assert(near.notices.some((n) => n.kind === "spend_near"));
  assertEquals(near.telemetry.length, 0); // a warning is not a skipped call

  const ok = fakeCeilingDeps(1);
  assertEquals(
    await rungSkippedByCeiling(ok.deps, gateWith(1), { id: "bedrock_ca", rung: 1 }, "invest_ai"),
    false,
  );
  assertEquals(ok.notices.length, 0);

  // No budget row → uncapped, never checked.
  const uncapped = fakeCeilingDeps(0);
  const gate: SpendGate = {
    prices: new Map(),
    budgets: new Map(),
    spends: new Map(),
    monthKey: "2026-11",
  };
  assertEquals(
    await rungSkippedByCeiling(uncapped.deps, gate, { id: "x", rung: 1 }, "invest_ai"),
    false,
  );
});

Deno.test("gate: month keys are Toronto months", () => {
  // 2026-12-01 02:30 UTC is still November 30 in Toronto (EST, UTC-5).
  assertEquals(torontoMonthKey(new Date("2026-12-01T02:30:00Z")), "2026-11");
  assertEquals(torontoMonthKey(new Date("2026-12-01T06:30:00Z")), "2026-12");
});

Deno.test("gate: an unreadable spend skips a budgeted rung — fail closed", async () => {
  /* The ceiling's sum fails (bad deploy, missing grant): spend is null,
     never 0 — the rung is skipped, telemetry says why, the founder hears
     once a Toronto month, and the next rung serves. */
  const { deps, telemetry, notices } = fakeCeilingDeps(null);
  const gate = gateWith(null);
  let served: string | null = null;
  for (const p of [
    { id: "bedrock_ca", rung: 1 },
    { id: "self_hosted", rung: 2 },
  ]) {
    if (await rungSkippedByCeiling(deps, gate, p, "invest_ai")) continue;
    served = p.id;
    break;
  }
  assertEquals(served, "self_hosted");
  const skip = telemetry.find((t) => t.outcome === "skipped_ceiling");
  assertEquals((skip?.detail as { reason?: string })?.reason, "spend_unreadable");
  assert(notices.some((n) => n.kind === "spend_unreadable"));
  assert(notices[0].key.startsWith("spend_unreadable:bedrock_ca:"));
});

Deno.test("gate: unreadable spend leaves an unbudgeted rung alone", async () => {
  const { deps } = fakeCeilingDeps(null);
  const gate: SpendGate = {
    prices: new Map(),
    budgets: new Map(), // no ceiling → nothing to misread
    spends: new Map(),
    monthKey: "2026-11",
  };
  assertEquals(
    await rungSkippedByCeiling(deps, gate, { id: "self_hosted", rung: 1 }, "invest_ai"),
    false,
  );
});

// ---------- SQL-backed sums (C4) ----------

function fakeRpcSb(respond: (fn: string, args?: unknown) => unknown, fail?: string[]) {
  const calls: { fn: string; args?: unknown }[] = [];
  return {
    calls,
    sb: {
      rpc: (fn: string, args?: unknown) => {
        calls.push({ fn, args });
        if (fail?.includes(fn)) {
          return Promise.resolve({ data: null, error: { message: "boom" } });
        }
        return Promise.resolve({ data: respond(fn, args), error: null });
      },
      from: (t: string) => ({
        select: () => {
          const p = Promise.resolve({
            data:
              t === "ai_monthly_budget"
                ? [{ provider_id: "bedrock_ca", ceiling: 25, ccy: "USD", near: 0.9 }]
                : [],
          });
          return Object.assign(p, { order: () => ({ limit: () => p }) });
        },
      }),
    } as never,
  };
}

Deno.test("spend sums run in SQL — never row-by-row over the API cap", async () => {
  const { calls, sb } = fakeRpcSb((fn) =>
    fn === "ai_cost_month_provider_spend"
      ? [{ provider_id: "bedrock_ca", spend: 7.5, unknown_calls: 2, unpriced_calls: 0 }]
      : [],
  );
  assertEquals(await monthSpend(sb, "bedrock_ca"), 7.5);
  assertEquals(calls[0].fn, "ai_cost_month_provider_spend");

  const { calls: rCalls, sb: rSb } = fakeRpcSb((fn) =>
    fn === "ai_cost_daily"
      ? [
          {
            day: "2026-11-14",
            route: "invest_ai",
            cost_ccy: "USD",
            cost: 1.2,
            unknown_calls: 3,
            unpriced_calls: 1,
          },
        ]
      : fn === "ai_cost_month_provider_spend"
        ? [{ provider_id: "bedrock_ca", spend: 7.5, unknown_calls: 3, unpriced_calls: 1 }]
        : [],
  );
  const report = await aiSpendReport(rSb);
  assert(rCalls.some((c) => c.fn === "ai_cost_daily"));
  assert(rCalls.some((c) => c.fn === "ai_cost_month_provider_spend"));
  assertEquals(report.daily[0].unknownCalls, 3); // the unknowns surface beside spend
  assertEquals(report.month[0].unknownCalls, 3);
  assertEquals(report.month[0].spend, 7.5);
  assert(report.monthKey === torontoMonthKey());
});

Deno.test("a failed spend RPC is unreadable — never read as 0", async () => {
  const { sb } = fakeRpcSb(() => [], ["ai_cost_month_provider_spend"]);
  assertEquals(await monthSpend(sb, "bedrock_ca"), null); // null, not 0

  const { sb: rSb } = fakeRpcSb(() => [], ["ai_cost_month_provider_spend"]);
  const report = await aiSpendReport(rSb);
  const row = report.month.find((m) => m.providerId === "bedrock_ca");
  assert(row, "the budgeted provider still lists");
  assertEquals(row?.spend, null);
  assertEquals(row?.unreadable, true);
  assertEquals(row?.verdict, "unreadable");
});

// ---------- stalled stream timeout (C5) ----------

Deno.test("bedrock converse: 300 deltas leave no pending timers", async () => {
  /* Each read used to build a fresh setTimeout + abort listener and drop
     both when it.next() won — a long reply kept hundreds live until the
     deadline. Now one timeout is built once and cleared in finally. */
  const deltas: Record<string, unknown>[] = Array.from({ length: 300 }, (_, i) => ({
    contentBlockDelta: { delta: { text: `d${i}` } },
  }));
  deltas.push({ metadata: { usage: { inputTokens: 1, outputTokens: 300 } } });
  const origSet = globalThis.setTimeout;
  const origClear = globalThis.clearTimeout;
  let live = 0;
  globalThis.setTimeout = ((fn: Parameters<typeof setTimeout>[0], ms?: number) => {
    live++;
    return origSet(fn, ms);
  }) as typeof setTimeout;
  globalThis.clearTimeout = ((id) => {
    live--;
    return origClear(id);
  }) as typeof clearTimeout;
  try {
    await bedrockConverse(PROVIDER, "sys", "hello", 700, 5000, fakeWire(deltas));
  } finally {
    globalThis.setTimeout = origSet;
    globalThis.clearTimeout = origClear;
  }
  // At most our one deadline timer may remain until its own fire time —
  // never one-per-read (that's 300+).
  assert(live <= 1, `leaked timers: ${live}`);
});

Deno.test("bedrock converse: a timed-out stream is closed via return()", async () => {
  /* A custom iterable (not a generator — a suspended generator queues
     return() behind its pending await): yields one delta, stalls on the
     second read, and its return() proves the stream was closed. */
  let returned = false;
  const iterable = {
    [Symbol.asyncIterator]() {
      let n = 0;
      return {
        next: () =>
          n++ === 0
            ? Promise.resolve({
                done: false,
                value: { contentBlockDelta: { delta: { text: "x" } } },
              })
            : new Promise<never>(() => {}), // a silent upstream
        return: () => {
          returned = true;
          return Promise.resolve({
            done: true,
            value: undefined,
          } as IteratorResult<Record<string, unknown>>);
        },
      };
    },
  };
  const wire: BedrockWire = {
    streamText: () => iterable,
    streamImage: async function* () {},
  };
  try {
    await bedrockConverse(PROVIDER, "sys", "hello", 700, 60, wire);
  } catch {
    // model_timeout — expected
  }
  assertEquals(returned, true);
});

Deno.test("bedrock converse: a stalled stream is model_timeout inside the budget", async () => {
  /* One delta arrives, then the stream goes silent. Without the read
     racing the deadline this hangs until the edge wall clock; with it,
     it dies as model_timeout near the given timeout so the walk moves on.
     The watchdog makes a mutation that drops the race fail, not hang. */
  const stalled: BedrockWire = {
    streamText: async function* () {
      yield { contentBlockDelta: { delta: { text: '{"en":"Hi' } } };
      await new Promise(() => {}); // never resolves — a silent upstream
    },
    streamImage: async function* () {},
  };
  const t0 = Date.now();
  const outcome = await Promise.race([
    bedrockConverse(PROVIDER, "sys", "hello", 700, 60, stalled)
      .then(() => "served")
      .catch((e) => (e instanceof Error ? e.message : "err")),
    new Promise<string>((res) => setTimeout(() => res("hung"), 3000)),
  ]);
  const elapsed = Date.now() - t0;
  assertEquals(outcome, "model_timeout");
  assert(elapsed < 3000, `timed out in ${elapsed}ms — the read must race the deadline`);
});
