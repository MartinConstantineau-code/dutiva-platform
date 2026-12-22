import { assertEquals } from "jsr:@std/assert";
import { positiveCashAmountText } from "../../../src/data/fx.ts";
import { investBotHandler } from "./handler.ts";

const USER = "11111111-1111-4111-8111-111111111111";

Deno.test("member cash amounts accept exact boundaries and refuse broader numerics", () => {
  assertEquals(positiveCashAmountText("1000000000"), "1000000000");
  assertEquals(positiveCashAmountText("0.01"), "0.01");
  assertEquals(positiveCashAmountText("1000000000.00"), "1000000000");
  for (
    const amount of [
      "1000000000.01",
      "1.001",
      "1.230",
      "0",
      "0.00",
      "-1",
      "+1",
      "1e5",
      "1 234,5",
      "abc",
    ]
  ) {
    assertEquals(positiveCashAmountText(amount), null, amount);
  }
});

function client(rpcCalls: Record<string, unknown>[]) {
  return {
    auth: {
      getUser: () =>
        Promise.resolve({
          data: { user: { id: USER, email: "member@test.dev" } },
          error: null,
        }),
    },
    from: (table: string) => {
      assertEquals(table, "invest_access");
      return {
        select: () => ({
          eq: () => ({
            maybeSingle: () =>
              Promise.resolve({ data: { role: "client" }, error: null }),
          }),
        }),
      };
    },
    rpc: (name: string, args: Record<string, unknown>) => {
      rpcCalls.push({ name, ...args });
      return Promise.resolve({ data: "1", error: null });
    },
  } as never;
}

function cashRequest(amount: string, opId?: string) {
  return new Request("https://functions.example/invest-bot", {
    method: "POST",
    headers: {
      "content-type": "application/json",
      authorization: "Bearer token",
    },
    body: JSON.stringify({
      action: "record-cash",
      accountId: "aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa",
      kind: "deposit",
      amount,
      ...(opId ? { opId } : {}),
    }),
  });
}

Deno.test("record-cash validates the member boundary before ledger arithmetic", async () => {
  for (const amount of ["1000000000.01", "1.001", "1.230", "1e5", "1 234,5"]) {
    const rpcCalls: Record<string, unknown>[] = [];
    const res = await investBotHandler(cashRequest(amount), {
      client: client(rpcCalls),
    });
    assertEquals(res.status, 400, amount);
    assertEquals((await res.json()).error, "invalid_amount", amount);
    assertEquals(rpcCalls, [], amount);
  }
});

Deno.test("record-cash exact retry validates before using its operation key", async () => {
  const rpcCalls: Record<string, unknown>[] = [];
  const res = await investBotHandler(
    cashRequest("1.001", "abababab-abab-4bab-8bab-abababababab"),
    { client: client(rpcCalls) },
  );
  assertEquals(res.status, 400);
  assertEquals((await res.json()).error, "invalid_amount");
  assertEquals(rpcCalls, []);
});

Deno.test("record-cash accepts the exact cash ceiling", async () => {
  const rpcCalls: Record<string, unknown>[] = [];
  const res = await investBotHandler(cashRequest("1000000000.00"), {
    client: client(rpcCalls),
  });
  assertEquals(res.status, 200);
  assertEquals((await res.json()).ok, true);
  assertEquals(rpcCalls.length, 1);
  assertEquals(rpcCalls[0].name, "invest_post_cash_exact");
  assertEquals(rpcCalls[0].p_amount, "1000000000");
});

function suggestionClient(inserts: Record<string, unknown>[]) {
  const suggestion = {
    id: "55555555-5555-4555-8555-555555555555",
    user_id: USER,
    kind: "recurring",
    status: "pending",
    payload: {
      accountId: "aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa",
      amount: "1.001",
      cadence: "monthly",
      nextRunOn: "2026-12-22",
    },
  };
  return {
    auth: {
      getUser: () =>
        Promise.resolve({
          data: { user: { id: USER, email: "member@test.dev" } },
          error: null,
        }),
    },
    from: (table: string) => {
      if (table === "invest_access") {
        return {
          select: () => ({
            eq: () => ({
              maybeSingle: () =>
                Promise.resolve({ data: { role: "client" }, error: null }),
            }),
          }),
        };
      }
      if (table === "invest_accounts") {
        const query = {
          select: () => query,
          eq: () => query,
          maybeSingle: () =>
            Promise.resolve({
              data: { id: suggestion.payload.accountId },
              error: null,
            }),
        };
        return query;
      }
      if (table === "agent_suggestions") {
        const query = {
          select: () => query,
          eq: () => query,
          maybeSingle: () => Promise.resolve({ data: suggestion, error: null }),
          update: () => ({ eq: () => Promise.resolve({ error: null }) }),
        };
        return query;
      }
      if (table === "invest_recurring_contributions") {
        return {
          insert: (row: Record<string, unknown>) => {
            inserts.push(row);
            return Promise.resolve({ error: null });
          },
        };
      }
      throw new Error(`unexpected table ${table}`);
    },
    rpc: () => Promise.resolve({ data: null, error: null }),
  } as never;
}

function acceptRecurringRequest() {
  return new Request("https://functions.example/invest-bot", {
    method: "POST",
    headers: {
      "content-type": "application/json",
      authorization: "Bearer token",
    },
    body: JSON.stringify({
      action: "accept-suggestion",
      suggestionId: "55555555-5555-4555-8555-555555555555",
    }),
  });
}

Deno.test("assistant-created recurring contributions validate before row insertion", async () => {
  const inserts: Record<string, unknown>[] = [];
  const res = await investBotHandler(acceptRecurringRequest(), {
    client: suggestionClient(inserts),
  });
  assertEquals(res.status, 400);
  assertEquals((await res.json()).error, "invalid_amount");
  assertEquals(inserts, []);
});
