import { assertEquals } from "jsr:@std/assert";
import { investAiHandler } from "./handler.ts";

type Row = Record<string, unknown>;

function queryFor(
  table: string,
  state: { role: string; tables: string[] },
): PromiseLike<{ data: unknown; error: null }> & Row {
  const q: Row = {
    select: () => q,
    eq: () => q,
    in: () => q,
    order: () => q,
    limit: () => q,
    not: () => q,
    is: () => q,
    maybeSingle: () => {
      if (!state.tables.includes(table)) state.tables.push(table);
      if (table === "invest_access") {
        return Promise.resolve({ data: { role: state.role }, error: null });
      }
      if (table === "profiles") return Promise.resolve({ data: { prefs: {} }, error: null });
      return Promise.resolve({ data: null, error: null });
    },
    then: (
      resolve: (v: { data: unknown; error: null }) => unknown,
      reject?: (e: unknown) => unknown,
    ) => {
      if (!state.tables.includes(table)) state.tables.push(table);
      return Promise.resolve({ data: [], error: null }).then(resolve, reject);
    },
  };
  return q as PromiseLike<{ data: unknown; error: null }> & Row;
}

function client(user: Row, role = "client") {
  const state = { role, tables: [] as string[] };
  const sb = {
    auth: {
      getUser: () => Promise.resolve({ data: { user }, error: null }),
    },
    from: (table: string) => queryFor(table, state),
    rpc: () => Promise.resolve({ data: null, error: null }),
  };
  return { sb, state };
}

async function callsStatus(user: Row, role = "client") {
  const { sb, state } = client(user, role);
  const req = new Request("https://functions.example/invest-ai", {
    method: "POST",
    headers: {
      "content-type": "application/json",
      authorization: "Bearer test",
    },
    body: JSON.stringify({ action: "calls" }),
  });
  const res = await investAiHandler(req, sb as never);
  return { res, tables: state.tables };
}

const id = "00000000-0000-4000-8000-000000000001";

Deno.test("invest-ai calls: an unconfirmed internal-domain email is forbidden", async () => {
  const { res, tables } = await callsStatus({
    id,
    email: "staff@dutiva.ca",
    email_confirmed_at: null,
  });
  assertEquals(res.status, 403);
  assertEquals(await res.json(), { error: "forbidden" });
  assertEquals(tables.includes("invest_calls"), false);
});

Deno.test("invest-ai calls: a confirmed internal-domain email keeps the boundary open", async () => {
  const { res } = await callsStatus({
    id,
    email: "staff@dutiva.ca",
    email_confirmed_at: "2026-01-01T00:00:00Z",
  });
  assertEquals(res.status, 200);
  const body = await res.json();
  assertEquals(body.ok, true);
});

Deno.test("invest-ai calls: a confirmed external email is forbidden", async () => {
  const { res, tables } = await callsStatus({
    id,
    email: "holder@example.ca",
    email_confirmed_at: "2026-01-01T00:00:00Z",
  });
  assertEquals(res.status, 403);
  assertEquals(tables.includes("invest_calls"), false);
});

Deno.test("invest-ai calls: an admin remains the deliberate operator exception", async () => {
  const { res } = await callsStatus({
    id,
    email: "operations@example.ca",
    email_confirmed_at: "2026-01-01T00:00:00Z",
  }, "admin");
  assertEquals(res.status, 200);
});

Deno.test("invest-ai calls: admin demotion is enforced on the next request", async () => {
  const user = {
    id,
    email: "operations@example.ca",
    email_confirmed_at: "2026-01-01T00:00:00Z",
  };
  const { sb, state } = client(user, "admin");
  const request = () =>
    new Request("https://functions.example/invest-ai", {
      method: "POST",
      headers: {
        "content-type": "application/json",
        authorization: "Bearer test",
      },
      body: JSON.stringify({ action: "calls" }),
    });

  const before = await investAiHandler(request(), sb as never);
  assertEquals(before.status, 200);
  state.role = "client";
  const after = await investAiHandler(request(), sb as never);
  assertEquals(after.status, 403);
  assertEquals(await after.json(), { error: "forbidden" });
});
