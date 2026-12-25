import { assertEquals, assertNotEquals } from "jsr:@std/assert";
import { investBotHandler } from "./handler.ts";

const USER = "11111111-1111-4111-8111-111111111111";
const ACCOUNT = "aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa";

function client(
  rpcCalls: Record<string, unknown>[],
  rpcResult: { data?: unknown; error?: unknown } = {},
) {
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
      return Promise.resolve({
        data: rpcResult.data ??
          [{
            split_quantity: "30",
            split_avg_cost: "33.3333333333333333333333333333",
            replayed: false,
          }],
        error: rpcResult.error ?? null,
      });
    },
  } as never;
}

function splitRequest(ratio: string, opId?: string) {
  return new Request("https://functions.example/invest-bot", {
    method: "POST",
    headers: {
      "content-type": "application/json",
      authorization: "Bearer token",
    },
    body: JSON.stringify({
      action: "record-split",
      accountId: ACCOUNT,
      symbol: "xeqt.to",
      ratio,
      ...(opId ? { opId } : {}),
    }),
  });
}

Deno.test("record-split validates the member ratio before calling the ledger RPC", async () => {
  for (
    const ratio of [
      "0",
      "-1",
      "1000000000000.01",
      "1.00000000000000000000000000001",
      "1e2",
      "1,5",
    ]
  ) {
    const rpcCalls: Record<string, unknown>[] = [];
    const res = await investBotHandler(splitRequest(ratio), {
      client: client(rpcCalls),
    });
    assertEquals(res.status, 400, ratio);
    assertEquals((await res.json()).error, "invalid_ratio", ratio);
    assertEquals(rpcCalls, [], ratio);
  }
});

Deno.test("record-split canonicalizes ratio text and derives one semantic retry key", async () => {
  const firstRpc: Record<string, unknown>[] = [];
  const secondRpc: Record<string, unknown>[] = [];
  const first = await investBotHandler(splitRequest("2"), {
    client: client(firstRpc),
  });
  const second = await investBotHandler(splitRequest("2.0"), {
    client: client(secondRpc),
  });
  assertEquals(first.status, 200);
  assertEquals(second.status, 200);
  assertEquals(firstRpc.length, 1);
  assertEquals(secondRpc.length, 1);
  assertEquals(firstRpc[0].name, "invest_apply_split");
  assertEquals(firstRpc[0].p_ratio, "2");
  assertEquals(secondRpc[0].p_ratio, "2");
  assertEquals(firstRpc[0].p_symbol, "XEQT.TO");
  assertEquals(firstRpc[0].p_asset_class, null);
  assertEquals(firstRpc[0].p_op, secondRpc[0].p_op);
  assertNotEquals(firstRpc[0].p_op, "");
});

Deno.test("record-split returns exact database arithmetic and replay evidence", async () => {
  const rpcCalls: Record<string, unknown>[] = [];
  const res = await investBotHandler(splitRequest("3"), {
    client: client(rpcCalls, {
      data: [{
        split_quantity: "30",
        split_avg_cost: "33.3333333333333333333333333333",
        replayed: true,
      }],
    }),
  });
  assertEquals(res.status, 200);
  assertEquals(await res.json(), {
    ok: true,
    quantity: "30",
    avgCost: "33.3333333333333333333333333333",
    replayed: true,
  });
});

Deno.test("record-split maps stable database refusals without collapsing them", async () => {
  for (
    const [message, status, error] of [
      ["invalid_ratio", 400, "invalid_ratio"],
      ["invalid_op_id", 400, "invalid_op_id"],
      ["position_not_found", 404, "position_not_found"],
      ["account_not_found", 404, "account_not_found"],
      ["invalid_settlement", 400, "invalid_settlement"],
    ] as const
  ) {
    const rpcCalls: Record<string, unknown>[] = [];
    const res = await investBotHandler(splitRequest("2"), {
      client: client(rpcCalls, { data: null, error: { message } }),
    });
    assertEquals(res.status, status, message);
    assertEquals((await res.json()).error, error, message);
  }
});

Deno.test("record-split rejects a malformed caller operation key before the RPC", async () => {
  const rpcCalls: Record<string, unknown>[] = [];
  const res = await investBotHandler(splitRequest("2", "not-a-uuid"), {
    client: client(rpcCalls),
  });
  assertEquals(res.status, 400);
  assertEquals((await res.json()).error, "invalid_op_id");
  assertEquals(rpcCalls, []);
});
