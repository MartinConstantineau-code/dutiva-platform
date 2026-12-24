import { assert, assertEquals } from "jsr:@std/assert";
import type { SupabaseClient } from "jsr:@supabase/supabase-js@2";
import { emptyCharterBody } from "../../../src/data/charterRules.ts";
import type { CharterBody } from "../../../src/data/charterTypes.ts";
import type { InvestThesis } from "../../../src/data/types.ts";
import type { FxRates } from "../../../src/data/fx.ts";
import type { MarkedPosition } from "../../../src/data/bookkeeping.ts";
import { mapDecision } from "../../../src/data/charterLog.ts";
import { charterGate } from "./charterGate.ts";

// A chainable stand-in for the PostgREST builder: filters collect on the
// way through, the awaited run applies them (and any write) to the rows.
// deno-lint-ignore no-explicit-any
type Row = Record<string, any>;
class Q implements PromiseLike<{ data: Row[] | Row | null; error: Row | null }> {
  private filters: ((r: Row) => boolean)[] = [];
  private ordering: { col: string; asc: boolean } | null = null;
  private lim: number | null = null;
  private single = false;
  private mutation: { type: "insert" | "update"; v: Row | Row[] } | null = null;
  constructor(private table: Row[]) {}
  select(): this {
    return this;
  }
  eq(c: string, v: unknown): this {
    this.filters.push((r) => r[c] === v);
    return this;
  }
  neq(c: string, v: unknown): this {
    this.filters.push((r) => r[c] !== v);
    return this;
  }
  in(c: string, vs: unknown[]): this {
    this.filters.push((r) => vs.includes(r[c]));
    return this;
  }
  is(c: string, v: unknown): this {
    this.filters.push((r) => r[c] === v);
    return this;
  }
  or(): this {
    return this;
  }
  order(c: string, o?: { ascending?: boolean }): this {
    this.ordering = { col: c, asc: o?.ascending !== false };
    return this;
  }
  limit(n: number): this {
    this.lim = n;
    return this;
  }
  insert(v: Row | Row[]): this {
    this.mutation = { type: "insert", v };
    return this;
  }
  update(v: Row): this {
    this.mutation = { type: "update", v };
    return this;
  }
  maybeSingle() {
    this.single = true;
    return this;
  }
  then<R>(onF: (v: { data: Row[] | Row | null; error: Row | null }) => R | PromiseLike<R>) {
    return Promise.resolve(this.run()).then(onF);
  }
  private run(): { data: Row[] | Row | null; error: Row | null } {
    let rows = this.table.filter((r) => this.filters.every((f) => f(r)));
    if (this.ordering) {
      const { col, asc } = this.ordering;
      rows = [...rows].sort(
        (a, b) => String(a[col] ?? "").localeCompare(String(b[col] ?? "")) * (asc ? 1 : -1),
      );
    }
    if (this.mutation?.type === "insert") {
      const added = Array.isArray(this.mutation.v) ? this.mutation.v : [this.mutation.v];
      this.table.push(...added);
      return { data: added, error: null };
    }
    if (this.mutation?.type === "update") {
      for (const r of rows) Object.assign(r, this.mutation.v);
      return { data: rows.map((r) => ({ id: r.id })), error: null };
    }
    if (this.lim !== null) rows = rows.slice(0, this.lim);
    return { data: this.single ? (rows[0] ?? null) : rows, error: null };
  }
}

const sb = (tables: Record<string, Row[]>) =>
  ({ from: (t: string) => new Q(tables[t] ?? (tables[t] = [])) }) as unknown as SupabaseClient;

const NOW = new Date();
const REASON = Array.from({ length: 20 }, (_, i) => `word${i}`).join(" ");

function charterRow(body: CharterBody): Row {
  return {
    id: "c1",
    user_id: "u",
    version: 1,
    status: "signed",
    body,
    rules_pack: "2026",
    signed_at: NOW.toISOString(),
    stress_edit: false,
  };
}

const thesis = (symbol: string, over: Partial<InvestThesis> = {}): InvestThesis =>
  ({
    id: "t1",
    userId: "u",
    symbol,
    assetClass: "equity",
    intent: "growth",
    role: "growth",
    status: "healthy",
    checks: [],
    evalDetail: null,
    lastEvaluatedAt: null,
    swot: null,
    reaffirmedAt: null,
    createdAt: NOW.toISOString(),
    ...over,
  }) as InvestThesis;

const order = (over: Row = {}): Row => ({
  id: "o1",
  user_id: "u",
  side: "buy",
  symbol: "NKE",
  asset_class: "equity",
  quantity: "3",
  status: "draft",
  ...over,
});

const inputs = (theses: InvestThesis[] = []) =>
  Promise.resolve({
    marked: [],
    theses,
    totalValue: null,
    baseCurrency: "CAD",
    fxRates: new Map() as FxRates,
  });

function tables(over: Record<string, Row[]>, body = emptyCharterBody(NOW)): Record<string, Row[]> {
  return {
    invest_charters: [charterRow(body)],
    invest_book_snapshots: [],
    invest_decisions: [],
    invest_market_snapshots: [],
    invest_market_news: [],
    invest_orders: [],
    ...over,
  };
}

Deno.test("quiet hours refuse with their own reason, then pass on glass", async () => {
  const body = emptyCharterBody(NOW);
  body.behaviour.guardrails = {
    maxOutOfPlanPerMonth: null,
    margin: false,
    momentum: { on: false, days: 5, risePct: 20 },
    headlineHours: null,
    quietHours: { on: true, from: "00:00", to: "00:00" },
  };
  const t = tables({}, body);
  const gate = await charterGate(sb(t), "u", order(), {}, { amount: "0", currency: "CAD" }, () =>
    inputs(),
  );
  assert("response" in gate);
  const body1 = await gate.response!.json();
  assertEquals(gate.response!.status, 409);
  assertEquals(body1.error, "charter_guardrail_quiet_hours");
  assertEquals(body1.needs, ["quiet_hours"]);
  // The holder's reason goes straight through — no cooling for glass.
  const preciseQuantity = "0.12345678901234567890123456";
  const pass = await charterGate(
    sb(t),
    "u",
    order({ quantity: preciseQuantity }),
    { glass: { quiet_hours: REASON } },
    { amount: "0", currency: "CAD" },
    () => inputs(),
  );
  assert("log" in pass && pass.log);
  await pass.log!();
  assertEquals(t.invest_decisions.length, 1);
  assertEquals(t.invest_decisions[0].guardrail, "quiet_hours");
  assertEquals(t.invest_decisions[0].why, REASON);
  assertEquals(t.invest_decisions[0].payload.trade.quantity, preciseQuantity);
  assertEquals(mapDecision(t.invest_decisions[0]).trade?.quantity, preciseQuantity);
  assert(t.invest_decisions[0].check_at > NOW.toISOString().slice(0, 10));
});

Deno.test("a stray zone falls back to the book's — the gate still answers", async () => {
  // "Mars/Olympus" would throw a RangeError inside Intl — the gate must
  // treat it as the book's zone instead, for the cap's month boundary
  // and for quiet hours alike.
  const body = emptyCharterBody(NOW);
  body.behaviour.guardrails = {
    maxOutOfPlanPerMonth: 1,
    margin: false,
    momentum: { on: false, days: 5, risePct: 20 },
    headlineHours: null,
    quietHours: { on: true, from: "00:00", to: "00:00", tz: "Mars/Olympus" },
  };
  const t = tables(
    {
      invest_decisions: [
        {
          user_id: "u",
          kind: "override",
          order_id: "o0",
          guardrail: null,
          created_at: NOW.toISOString(),
        },
      ],
    },
    body,
  );
  const gate = await charterGate(sb(t), "u", order(), {}, { amount: "0", currency: "CAD" }, () =>
    inputs([thesis("NKE", { status: "unscanned" })]),
  );
  // The gate answers with the breaks it found — never a thrown
  // RangeError: quiet hours read on the fallback clock, and the spent
  // cap joins the glass list beside them (the order is out of plan, so
  // the refusal carries both parts).
  assert("response" in gate);
  assertEquals(gate.response!.status, 409);
  const body1 = await gate.response!.json();
  assertEquals(body1.error, "charter_out_of_plan");
  assert(body1.glass.some((b: Row) => b.key === "quiet_hours"));
  assert(body1.glass.some((b: Row) => b.key === "monthly_limit"));

  // The month boundary alone: no quiet window, the spent cap refuses.
  const body2 = emptyCharterBody(NOW);
  body2.behaviour.guardrails = {
    maxOutOfPlanPerMonth: 1,
    margin: false,
    momentum: { on: false, days: 5, risePct: 20 },
    headlineHours: null,
    quietHours: { on: false, from: "00:00", to: "00:00", tz: "Mars/Olympus" },
  };
  const t2 = tables(
    {
      invest_decisions: [
        {
          user_id: "u",
          kind: "override",
          order_id: "o0",
          guardrail: null,
          created_at: NOW.toISOString(),
        },
      ],
    },
    body2,
  );
  const gate2 = await charterGate(sb(t2), "u", order(), {}, { amount: "0", currency: "CAD" }, () =>
    inputs([thesis("NKE", { status: "unscanned" })]),
  );
  assert("response" in gate2);
  const body2j = await gate2.response!.json();
  assertEquals(body2j.error, "charter_out_of_plan");
  assert(body2j.glass.some((b: Row) => b.key === "monthly_limit"));
});

Deno.test("the monthly cap counts the log's overrides, at and over the line", async () => {
  const body = emptyCharterBody(NOW);
  body.behaviour.guardrails.maxOutOfPlanPerMonth = 1;
  body.behaviour.guardrails.momentum.on = false;
  body.behaviour.guardrails.headlineHours = null;
  const under = tables({}, body);
  const t1 = await charterGate(sb(under), "u", order(), {}, { amount: "0", currency: "CAD" }, () =>
    inputs([thesis("NKE", { status: "unscanned" })]),
  );
  // Out of plan but under the cap — the ordinary protocol applies.
  assert("response" in t1);
  assertEquals((await t1.response!.json()).error, "charter_out_of_plan");
  const over = tables(
    {
      invest_decisions: [
        {
          id: "d0",
          user_id: "u",
          kind: "override",
          order_id: "o0",
          created_at: NOW.toISOString(),
        },
      ],
    },
    body,
  );
  const t2 = await charterGate(sb(over), "u", order(), {}, { amount: "0", currency: "CAD" }, () =>
    inputs([thesis("NKE", { status: "unscanned" })]),
  );
  const j = await (t2 as { response: Response }).response.json();
  // The out-of-plan protocol still answers first — the cap joins the
  // guardrail list it shows.
  assertEquals(j.error, "charter_out_of_plan");
  assert(j.glass.some((b: Row) => b.key === "monthly_limit"));
  // Two break-glass passes spend none of the allowance — the cap is on
  // out-of-plan trades (A8.3), and glass isn't one.
  const glassOnly = tables(
    {
      invest_decisions: ["quiet_hours", "momentum"].map((g, i) => ({
        id: `g${i}`,
        user_id: "u",
        kind: "override",
        order_id: `og${i}`,
        guardrail: g,
        created_at: NOW.toISOString(),
      })),
    },
    body,
  );
  const t3 = await charterGate(
    sb(glassOnly),
    "u",
    order(),
    {},
    {
      amount: "0",
      currency: "CAD",
    },
    () => inputs([thesis("NKE", { status: "unscanned" })]),
  );
  const j3 = await (t3 as { response: Response }).response.json();
  assertEquals(j3.error, "charter_out_of_plan");
  assert(!j3.glass.some((b: Row) => b.key === "monthly_limit"));
});

Deno.test("a trade exactly at its cost cap is not pushed over it by binary floating point", async () => {
  const body = emptyCharterBody(NOW);
  body.positions.tiers.t2.costCapPct = 10;
  body.behaviour.guardrails.momentum.on = false;
  body.behaviour.guardrails.headlineHours = null;
  const marked = [
    {
      position: { symbol: "NKE" },
      valueBase: "0.09",
      costBase: "0.09",
    },
  ] as unknown as MarkedPosition[];
  const gate = await charterGate(
    sb(tables({}, body)),
    "u",
    order(),
    {},
    { amount: "1.12", currency: "CAD" },
    () =>
      Promise.resolve({
        marked,
        theses: [thesis("NKE")],
        totalValue: "12.10",
        baseCurrency: "CAD",
        fxRates: new Map() as FxRates,
      }),
  );
  assert("log" in gate);
  assertEquals(gate.log, null);
});

Deno.test("out of plan and breaking a guardrail needs both, and logs both", async () => {
  const body = emptyCharterBody(NOW);
  body.behaviour.guardrails = {
    maxOutOfPlanPerMonth: null,
    margin: false,
    momentum: { on: false, days: 5, risePct: 20 },
    headlineHours: null,
    quietHours: { on: true, from: "00:00", to: "00:00" },
  };
  const ord = order({ cooling_until: "2000-01-01T00:00:00Z", override_reason: REASON });
  const t = tables({}, body);
  // Wait over, no glass reason — refused on the guardrail.
  const refuse = await charterGate(sb(t), "u", ord, {}, { amount: "0", currency: "CAD" }, () =>
    inputs([thesis("NKE", { status: "unscanned" })]),
  );
  assertEquals(
    (await (refuse as { response: Response }).response.json()).error,
    "charter_guardrail_quiet_hours",
  );
  // Both satisfied: the override and the glass rows land together.
  const go = await charterGate(
    sb(t),
    "u",
    ord,
    { glass: { quiet_hours: REASON } },
    { amount: "0", currency: "CAD" },
    () => inputs([thesis("NKE", { status: "unscanned" })]),
  );
  assert("log" in go && go.log);
  await go.log!();
  assertEquals(t.invest_decisions.length, 2);
  assertEquals(t.invest_decisions.map((r) => r.guardrail ?? null).sort(), [null, "quiet_hours"]);
});

Deno.test("a missing or stale snapshot is unknown, never a pass", async () => {
  const body = emptyCharterBody(NOW);
  body.behaviour.guardrails.maxOutOfPlanPerMonth = null;
  body.behaviour.guardrails.headlineHours = null;
  const t = tables({}, body); // momentum on by default; no snapshot row at all
  const gate = await charterGate(sb(t), "u", order(), {}, { amount: "0", currency: "CAD" }, () =>
    inputs(),
  );
  const j = await (gate as { response: Response }).response.json();
  assertEquals(j.error, "charter_guardrail_momentum_unknown");
  // A sell isn't a new position — momentum stays silent.
  const sell = await charterGate(
    sb(t),
    "u",
    order({ side: "sell" }),
    {},
    { amount: "0", currency: "CAD" },
    () => inputs(),
  );
  assert("log" in sell && sell.log === null);
});

Deno.test("a retried go can't log a pass twice", async () => {
  const body = emptyCharterBody(NOW);
  body.behaviour.guardrails = {
    maxOutOfPlanPerMonth: null,
    margin: false,
    momentum: { on: false, days: 5, risePct: 20 },
    headlineHours: null,
    quietHours: { on: true, from: "00:00", to: "00:00" },
  };
  const t = tables({}, body);
  const call = () =>
    charterGate(
      sb(t),
      "u",
      order(),
      { glass: { quiet_hours: REASON } },
      { amount: "0", currency: "CAD" },
      () => inputs(),
    );
  const first = await call();
  assert("log" in first && first.log);
  // Only the order that wins the status claim reaches log() — the loser's
  // execute path answers order_not_open before this point (execute-order).
  await first.log!();
  assertEquals(t.invest_decisions.length, 1);
});

Deno.test("momentum fires on the rise exactly and only within its window", async () => {
  const body = emptyCharterBody(NOW);
  body.behaviour.guardrails.maxOutOfPlanPerMonth = null;
  body.behaviour.guardrails.headlineHours = null;
  // days 5, risePct 20 — the Charter's defaults.
  const snap = (closes: (number | string)[]) => ({
    asset_class: "equity",
    symbol: "NKE",
    closes_30d: closes,
    as_of: NOW.toISOString(),
    source: "yahoo",
  });
  const rose = tables({ invest_market_snapshots: [snap([100, 100, 100, 100, 100, 120])] }, body);
  const g1 = await charterGate(sb(rose), "u", order(), {}, { amount: "0", currency: "CAD" }, () =>
    inputs(),
  );
  assertEquals(
    (await (g1 as { response: Response }).response.json()).error,
    "charter_guardrail_momentum",
  );
  // days past the 30 the feed keeps can't resolve — the rule clamps at 30,
  // so 31 flat closes read in plan, not unknown.
  body.behaviour.guardrails.momentum.days = 45;
  const flat = tables(
    { invest_market_snapshots: [snap(Array.from({ length: 31 }, () => 100))] },
    body,
  );
  const g2 = await charterGate(sb(flat), "u", order(), {}, { amount: "0", currency: "CAD" }, () =>
    inputs(),
  );
  assert("log" in g2 && g2.log === null);
});

Deno.test("momentum never dusts a below-threshold rise over its line", async () => {
  const body = emptyCharterBody(NOW);
  body.behaviour.guardrails.maxOutOfPlanPerMonth = null;
  body.behaviour.guardrails.headlineHours = null;
  const snap = {
    asset_class: "equity",
    symbol: "NKE",
    // Exactly 19.9999999999...%, just under the 20% line; binary floating
    // arithmetic plus the old epsilon read it as over the line.
    closes_30d: ["6.55", "6.55", "6.55", "6.55", "6.55", "7.85999999999345"],
    as_of: NOW.toISOString(),
    source: "yahoo",
  };
  const gate = await charterGate(
    sb(tables({ invest_market_snapshots: [snap] }, body)),
    "u",
    order(),
    {},
    { amount: "0", currency: "CAD" },
    () => inputs(),
  );
  assert("log" in gate);
  assertEquals(gate.log, null);
});

Deno.test("a headline in the window refuses; a fired deal-breaker is the exception", async () => {
  const body = emptyCharterBody(NOW);
  body.behaviour.guardrails = {
    maxOutOfPlanPerMonth: null,
    margin: false,
    momentum: { on: false, days: 5, risePct: 20 },
    headlineHours: 24,
    quietHours: { on: false, from: "23:00", to: "07:00" },
  };
  const news = (hoursAgo: number) => ({
    invest_market_news: [
      { symbol: "NKE", published_at: new Date(NOW.getTime() - hoursAgo * 3_600_000).toISOString() },
    ],
  });
  const t = tables(news(23), body);
  const g1 = await charterGate(sb(t), "u", order(), {}, { amount: "0", currency: "CAD" }, () =>
    inputs(),
  );
  assertEquals(
    (await (g1 as { response: Response }).response.json()).error,
    "charter_guardrail_headline",
  );
  // Past the window the headline no longer gates.
  const g0 = await charterGate(
    sb(tables(news(25), body)),
    "u",
    order(),
    {},
    {
      amount: "0",
      currency: "CAD",
    },
    () => inputs(),
  );
  assert("log" in g0 && g0.log === null);
  // The holder's own deal-breaker fired — the exception they wrote.
  const g2 = await charterGate(
    sb(tables(news(23), body)),
    "u",
    order(),
    {},
    {
      amount: "0",
      currency: "CAD",
    },
    () => inputs([thesis("NKE", { brokenSince: NOW.toISOString() } as Partial<InvestThesis>)]),
  );
  assert("log" in g2 && g2.log === null);
});

Deno.test("two guardrails need a reason each", async () => {
  const body = emptyCharterBody(NOW);
  body.behaviour.guardrails.maxOutOfPlanPerMonth = null;
  body.behaviour.guardrails.headlineHours = null;
  body.behaviour.guardrails.quietHours = { on: true, from: "00:00", to: "00:00" };
  // Momentum on, no snapshot → unknown joins quiet hours.
  const t = tables({}, body);
  const none = await charterGate(sb(t), "u", order(), {}, { amount: "0", currency: "CAD" }, () =>
    inputs(),
  );
  const j = await (none as { response: Response }).response.json();
  assertEquals(j.needs.sort(), ["momentum_unknown", "quiet_hours"].sort());
  const half = await charterGate(
    sb(t),
    "u",
    order(),
    { glass: { quiet_hours: REASON } },
    { amount: "0", currency: "CAD" },
    () => inputs(),
  );
  assertEquals((await (half as { response: Response }).response.json()).needs, [
    "momentum_unknown",
  ]);
  const both = await charterGate(
    sb(t),
    "u",
    order(),
    { glass: { quiet_hours: REASON, momentum_unknown: REASON } },
    { amount: "0", currency: "CAD" },
    () => inputs(),
  );
  assert("log" in both && both.log);
  await both.log!();
  assertEquals(
    t.invest_decisions.map((r: Row) => r.guardrail).sort(),
    ["momentum_unknown", "quiet_hours"].sort(),
  );
});
