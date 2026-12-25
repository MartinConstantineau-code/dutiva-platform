import { assertEquals } from "jsr:@std/assert";
import { investBotHandler } from "./handler.ts";

const USER = "11111111-1111-4111-8111-111111111111";
const ORDER = "22222222-2222-4222-8222-222222222222";
const ACCOUNT = "33333333-3333-4333-8333-333333333333";

interface Fixture {
  positionCurrency: string;
  snapshotCurrency: string | null;
  fxRows: Record<string, unknown>[];
  positionQuantity?: string;
  rpcError?: { message: string } | null;
}

class FixtureQuery implements PromiseLike<{ data: unknown; error: unknown }> {
  private filters = new Map<string, unknown>();

  constructor(
    private readonly table: string,
    private readonly fixture: Fixture,
  ) {}

  select(_columns: string) {
    return this;
  }

  eq(column: string, value: unknown) {
    this.filters.set(column, value);
    return this;
  }

  in(column: string, values: unknown[]) {
    this.filters.set(column, values);
    return this;
  }

  or(_filter: string) {
    return this;
  }

  order(_column: string, _options?: unknown) {
    return this;
  }

  limit(_count: number) {
    return this;
  }

  maybeSingle() {
    return Promise.resolve({ data: this.row(), error: null });
  }

  upsert(_row: unknown, _options?: unknown) {
    return Promise.resolve({ data: null, error: null });
  }

  insert(_row: unknown) {
    return Promise.resolve({ data: null, error: null });
  }

  then<TResult1 = { data: unknown; error: unknown }, TResult2 = never>(
    onfulfilled?: ((value: { data: unknown; error: unknown }) => TResult1 | PromiseLike<TResult1>) | null,
    onrejected?: ((reason: unknown) => TResult2 | PromiseLike<TResult2>) | null,
  ): PromiseLike<TResult1 | TResult2> {
    return Promise.resolve({ data: this.rows(), error: null }).then(onfulfilled, onrejected);
  }

  private row(): Record<string, unknown> | null {
    switch (this.table) {
      case "invest_access":
        return { role: "client" };
      case "invest_orders":
        return {
          id: ORDER,
          user_id: USER,
          account_id: ACCOUNT,
          asset_class: "etf",
          symbol: "VTI",
          side: "sell",
          quantity: "2",
          mode: "paper",
          order_type: "market",
          status: "draft",
          requested_price: "255.10",
        };
      case "invest_positions":
        return {
          id: "44444444-4444-4444-8444-444444444444",
          user_id: USER,
          account_id: ACCOUNT,
          asset_class: "etf",
          symbol: "VTI",
          quantity: this.fixture.positionQuantity ?? "10",
          avg_cost: "240.00",
          currency: this.fixture.positionCurrency,
        };
      case "invest_accounts":
        return {
          id: ACCOUNT,
          user_id: USER,
          base_currency: "CAD",
          cash_balance: "0",
        };
      case "invest_market_snapshots":
        return { fundamentals: { currency: this.fixture.snapshotCurrency } };
      default:
        return null;
    }
  }

  private rows(): Record<string, unknown>[] {
    if (this.table === "fx_rates") return this.fixture.fxRows;
    const row = this.row();
    return row === null ? [] : [row];
  }
}

function client(fixture: Fixture, rpcCalls: Record<string, unknown>[]) {
  return {
    auth: {
      getUser: () =>
        Promise.resolve({
          data: {
            user: {
              id: USER,
              email: "member@example.test",
              email_confirmed_at: "2026-01-01T00:00:00Z",
            },
          },
          error: null,
        }),
    },
    from: (table: string) => new FixtureQuery(table, fixture),
    rpc: (name: string, params: Record<string, unknown>) => {
      rpcCalls.push({ name, ...params });
      return Promise.resolve({
        data: fixture.rpcError ? null : [{ balance_after: "693.872" }],
        error: fixture.rpcError ?? null,
      });
    },
  };
}

function request(quantity = "2", price = "255.10") {
  return new Request("https://functions.example/invest-bot", {
    method: "POST",
    headers: {
      "content-type": "application/json",
      authorization: "Bearer fixture",
    },
    body: JSON.stringify({
      action: "import-fill",
      orderId: ORDER,
      price,
      quantity,
      filledAt: "2026-03-01T10:00:00Z",
    }),
  });
}

Deno.test("execute-order settles a foreign-currency sale exactly and keeps cost basis in that currency", async () => {
  const rpcCalls: Record<string, unknown>[] = [];
  const res = await investBotHandler(request(), {
    client: client({
      positionCurrency: "USD",
      snapshotCurrency: "USD",
      fxRows: [{ from_ccy: "USD", to_ccy: "CAD", rate_text: "1.36" }],
    }, rpcCalls) as never,
    fetchQuote: () => Promise.resolve(null),
  });
  assertEquals(res.status, 200);
  assertEquals(rpcCalls.length, 1);
  assertEquals(rpcCalls[0].name, "invest_execute_fill");
  assertEquals(rpcCalls[0].p_cash_amount, "693.872");
  assertEquals(rpcCalls[0].p_avg_cost_at_fill, "240.00");
  assertEquals(rpcCalls[0].p_quote_currency, "USD");
});

Deno.test("execute-order canonicalizes the quote currency before settlement", async () => {
  const rpcCalls: Record<string, unknown>[] = [];
  const res = await investBotHandler(request(), {
    client: client({
      positionCurrency: "USD",
      snapshotCurrency: " usd ",
      fxRows: [{ from_ccy: "USD", to_ccy: "CAD", rate_text: "1.36" }],
    }, rpcCalls) as never,
    fetchQuote: () => Promise.resolve(null),
  });
  assertEquals(res.status, 200);
  assertEquals(rpcCalls[0].p_quote_currency, "USD");
});

Deno.test("execute-order refuses settlement when foreign-currency conversion is unavailable", async () => {
  const rpcCalls: Record<string, unknown>[] = [];
  const res = await investBotHandler(request(), {
    client: client({
      positionCurrency: "ZZZ",
      snapshotCurrency: "ZZZ",
      fxRows: [],
    }, rpcCalls) as never,
    fetchQuote: () => Promise.resolve(null),
  });
  assertEquals(res.status, 400);
  assertEquals((await res.json()).error, "fx_unavailable");
  assertEquals(rpcCalls, []);
});

Deno.test("execute-order refuses an unknown quote currency instead of assuming one", async () => {
  const rpcCalls: Record<string, unknown>[] = [];
  const res = await investBotHandler(request(), {
    client: client({
      positionCurrency: "USD",
      snapshotCurrency: null,
      fxRows: [{ from_ccy: "USD", to_ccy: "CAD", rate_text: "1.36" }],
    }, rpcCalls) as never,
    fetchQuote: () => Promise.resolve(null),
  });
  assertEquals(res.status, 400);
  assertEquals((await res.json()).error, "fill_currency_unknown");
  assertEquals(rpcCalls, []);
});

Deno.test("execute-order refuses a fill whose quote currency no longer matches its cost-basis currency", async () => {
  const rpcCalls: Record<string, unknown>[] = [];
  const res = await investBotHandler(request(), {
    client: client({
      positionCurrency: "CAD",
      snapshotCurrency: "USD",
      fxRows: [
        { from_ccy: "USD", to_ccy: "CAD", rate_text: "1.36" },
        { from_ccy: "CAD", to_ccy: "USD", rate_text: "0.7352941176470588235294117647" },
      ],
    }, rpcCalls) as never,
    fetchQuote: () => Promise.resolve(null),
  });
  assertEquals(res.status, 400);
  assertEquals((await res.json()).error, "fill_currency_mismatch");
  assertEquals(rpcCalls, []);
});

Deno.test("execute-order surfaces a settlement-time currency race with its stable refusal", async () => {
  const rpcCalls: Record<string, unknown>[] = [];
  const res = await investBotHandler(request(), {
    client: client({
      positionCurrency: "USD",
      snapshotCurrency: "USD",
      fxRows: [{ from_ccy: "USD", to_ccy: "CAD", rate_text: "1.36" }],
      rpcError: { message: "fill_currency_mismatch" },
    }, rpcCalls) as never,
    fetchQuote: () => Promise.resolve(null),
  });
  assertEquals(res.status, 400);
  assertEquals((await res.json()).error, "fill_currency_mismatch");
  assertEquals(rpcCalls.length, 1);
});

Deno.test("execute-order accepts the exact member-input magnitude and precision boundaries", async () => {
  const rpcCalls: Record<string, unknown>[] = [];
  const boundaryQuantity = await investBotHandler(
    request("1.0000000000000000000000000001", "255.10"),
    {
      client: client({
        positionCurrency: "USD",
        snapshotCurrency: "USD",
        fxRows: [{ from_ccy: "USD", to_ccy: "CAD", rate_text: "1.36" }],
      }, rpcCalls) as never,
      fetchQuote: () => Promise.resolve(null),
    },
  );
  assertEquals(boundaryQuantity.status, 200);

  rpcCalls.length = 0;
  const boundaryMagnitude = await investBotHandler(
    request("1000000000000", "255.10"),
    {
      client: client({
        positionCurrency: "USD",
        snapshotCurrency: "USD",
        fxRows: [{ from_ccy: "USD", to_ccy: "CAD", rate_text: "1.36" }],
        positionQuantity: "1000000000000",
      }, rpcCalls) as never,
      fetchQuote: () => Promise.resolve(null),
    },
  );
  assertEquals(boundaryMagnitude.status, 200);
  assertEquals(rpcCalls.length, 1);
});

Deno.test("execute-order refuses member numbers outside the fixed input boundary", async () => {
  const cases: [string, string, string][] = [
    ["1000000000000.01", "255.10", "invalid_quantity"],
    ["1.00000000000000000000000000001", "255.10", "invalid_quantity"],
    ["1.00000000000000000000000000000", "255.10", "invalid_quantity"],
    ["1 234,5", "255.10", "invalid_quantity"],
    ["0", "255.10", "invalid_quantity"],
    ["2", "1000000000000.01", "invalid_price"],
    ["2", "1.00000000000000000000000000001", "invalid_price"],
    ["2", "abc", "invalid_price"],
    ["2", "0", "invalid_price"],
  ];
  for (const [quantity, price, error] of cases) {
    const rpcCalls: Record<string, unknown>[] = [];
    const res = await investBotHandler(request(quantity, price), {
      client: client({
        positionCurrency: "USD",
        snapshotCurrency: "USD",
        fxRows: [{ from_ccy: "USD", to_ccy: "CAD", rate_text: "1.36" }],
        positionQuantity: "2000000000000",
      }, rpcCalls) as never,
      fetchQuote: () => Promise.resolve(null),
    });
    assertEquals(res.status, 400, `${quantity}@${price}`);
    assertEquals((await res.json()).error, error, `${quantity}@${price}`);
    assertEquals(rpcCalls, [], `${quantity}@${price}`);
  }
});

Deno.test("execute-order surfaces database numeric-boundary races with stable refusals", async () => {
  for (const error of ["invalid_quantity", "invalid_price"]) {
    const rpcCalls: Record<string, unknown>[] = [];
    const res = await investBotHandler(request(), {
      client: client({
        positionCurrency: "USD",
        snapshotCurrency: "USD",
        fxRows: [{ from_ccy: "USD", to_ccy: "CAD", rate_text: "1.36" }],
        rpcError: { message: error },
      }, rpcCalls) as never,
      fetchQuote: () => Promise.resolve(null),
    });
    assertEquals(res.status, 400);
    assertEquals((await res.json()).error, error);
    assertEquals(rpcCalls.length, 1);
  }
});
