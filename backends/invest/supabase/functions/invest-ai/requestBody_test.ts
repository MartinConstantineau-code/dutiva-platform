import { assert, assertEquals } from "jsr:@std/assert";
import { INVEST_AI_REQUEST_LIMIT, investAiHandler } from "./handler.ts";

type Row = Record<string, unknown>;

function queryFor(table: string): PromiseLike<{ data: unknown; error: null }> & Row {
  const q: Row = {
    select: () => q,
    eq: () => q,
    in: () => q,
    order: () => q,
    limit: () => q,
    update: () => q,
    maybeSingle: () =>
      Promise.resolve({
        data: table === "invest_access" ? { role: "client" } : table === "profiles" ? { prefs: {} } : null,
        error: null,
      }),
    then: (
      resolve: (v: { data: unknown; error: null }) => unknown,
      reject?: (e: unknown) => unknown,
    ) =>
      Promise.resolve({
        data: table === "ai_model_routes"
          ? [{ rung: 1, provider_id: "provider-off", requires_consent: false }]
          : [],
        error: null,
      }).then(resolve, reject),
  };
  return q as PromiseLike<{ data: unknown; error: null }> & Row;
}

function harness() {
  const counts = { usageClaims: 0 };
  const sb = {
    auth: {
      getUser: () =>
        Promise.resolve({
          data: {
            user: {
              id: "00000000-0000-4000-8000-000000000001",
              email: "holder@example.ca",
            },
          },
          error: null,
        }),
    },
    from: (table: string) => queryFor(table),
    rpc: (name: string) => {
      if (name === "ai_claim_usage") counts.usageClaims += 1;
      return Promise.resolve({ data: name === "ai_claim_usage" ? "claim-1" : null, error: null });
    },
  };
  return { counts, sb };
}

function request(body: string, headers: Record<string, string> = {}) {
  return new Request("https://functions.example/invest-ai", {
    method: "POST",
    headers: {
      "content-type": "application/json",
      authorization: "Bearer test",
      ...headers,
    },
    body,
  });
}

function exactEnvelope(): string {
  const base = JSON.stringify({ action: "chat", text: "How is my book doing?", pad: "" });
  const pad = "x".repeat(INVEST_AI_REQUEST_LIMIT - base.length);
  return base.replace('"pad":""', `"pad":"${pad}"`);
}

Deno.test("invest-ai: a declared over-limit request envelope is refused before a usage claim", async () => {
  const h = harness();
  const res = await investAiHandler(
    request("{}", { "content-length": String(INVEST_AI_REQUEST_LIMIT + 1) }),
    h.sb as never,
  );
  assertEquals(res.status, 413);
  assertEquals(await res.json(), { error: "request_too_large" });
  assertEquals(h.counts.usageClaims, 0);
});

Deno.test("invest-ai: a valid envelope exactly at the transport ceiling still runs", async () => {
  const body = exactEnvelope();
  assertEquals(body.length, INVEST_AI_REQUEST_LIMIT);
  const h = harness();
  const res = await investAiHandler(request(body), h.sb as never);
  assertEquals(res.status, 503);
  assertEquals(await res.json(), { error: "cloud_off" });
  assert(h.counts.usageClaims > 0);
});

Deno.test("invest-ai: a false small length cannot stream past the request ceiling", async () => {
  const h = harness();
  const res = await investAiHandler(
    request(`${exactEnvelope()} `, { "content-length": "4" }),
    h.sb as never,
  );
  assertEquals(res.status, 413);
  assertEquals(await res.json(), { error: "request_too_large" });
  assertEquals(h.counts.usageClaims, 0);
});

Deno.test("invest-ai: malformed and non-object JSON stay on ordinary validation", async () => {
  for (const body of ["not json", "null", "[]"]) {
    const h = harness();
    const res = await investAiHandler(request(body), h.sb as never);
    assertEquals(res.status, 400);
    assertEquals(await res.json(), { error: "empty_message" });
  }
});
