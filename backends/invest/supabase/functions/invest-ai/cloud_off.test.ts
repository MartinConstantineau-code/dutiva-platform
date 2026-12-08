import { assertEquals } from "jsr:@std/assert";
import { investAiHandler } from "./handler.ts";

type Row = Record<string, unknown>;

function queryFor(
  table: string,
  state: { denied: Row[] },
): PromiseLike<{ data: unknown; error: null }> & Row {
  const q: Row = {
    select: () => q,
    eq: () => q,
    in: () => q,
    order: () => q,
    limit: () => q,
    not: () => q,
    is: () => q,
    update: (values: Row) => {
      if (table === "ai_usage_claims") state.denied.push(values);
      return q;
    },
    maybeSingle: () => Promise.resolve({ data: single(table), error: null }),
    then: (
      resolve: (v: { data: unknown; error: null }) => unknown,
      reject?: (e: unknown) => unknown,
    ) => Promise.resolve({ data: rows(table), error: null }).then(resolve, reject),
  };
  return q as PromiseLike<{ data: unknown; error: null }> & Row;
}

function single(table: string): unknown {
  if (table === "invest_access") return { role: "client" };
  if (table === "profiles") return { prefs: {} };
  return null;
}

function rows(table: string): unknown {
  // One route remains configured, but no enabled provider row answers. That
  // is the launch state this test pins: the function must not walk anywhere.
  if (table === "ai_model_routes") {
    return [{ rung: 1, provider_id: "provider-off", requires_consent: false }];
  }
  return [];
}

Deno.test(
  "invest-ai: no enabled provider answers cloud_off before any outbound request",
  async () => {
    const state = { denied: [] as Row[] };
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
      from: (table: string) => queryFor(table, state),
      rpc: (name: string) =>
        Promise.resolve({
          data: name === "ai_claim_usage" ? "claim-1" : null,
          error: null,
        }),
    };
    const originalFetch = globalThis.fetch;
    let outbound = 0;
    globalThis.fetch = ((...args: Parameters<typeof fetch>) => {
      outbound += 1;
      return originalFetch(...args);
    }) as typeof fetch;
    try {
      const req = new Request("https://functions.example/invest-ai", {
        method: "POST",
        headers: {
          "content-type": "application/json",
          authorization: "Bearer test",
        },
        body: JSON.stringify({ action: "chat", text: "How is my book doing?" }),
      });
      const res = await investAiHandler(req, sb as never);
      assertEquals(res.status, 503);
      assertEquals(await res.json(), { error: "cloud_off" });
      assertEquals(outbound, 0);
      assertEquals(state.denied, [{ state: "denied" }]);
    } finally {
      globalThis.fetch = originalFetch;
    }
  },
);
