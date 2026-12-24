import { assertEquals } from "jsr:@std/assert";
import type { SupabaseClient } from "jsr:@supabase/supabase-js@2";
import { investBotHandler } from "./handler.ts";

type Row = Record<string, unknown>;

function singleQuery(data: Row | null) {
  const query = {
    select: () => query,
    eq: () => query,
    maybeSingle: () => Promise.resolve({ data }),
    insert: () => {
      throw new Error("write reached after an internal-tier refusal");
    },
    update: () => {
      throw new Error("write reached after an internal-tier refusal");
    },
    upsert: () => {
      throw new Error("write reached after an internal-tier refusal");
    },
  };
  return query;
}

function client(emailConfirmedAt: string | null) {
  return {
    auth: {
      getUser: () =>
        Promise.resolve({
          data: {
            user: {
              id: "user-internal-tier",
              email: "staff@dutiva.ca",
              email_confirmed_at: emailConfirmedAt,
            },
          },
          error: null,
        }),
    },
    from: (table: string) => {
      if (table === "invest_access") return singleQuery({ role: "client" });
      if (table === "agent_suggestions") {
        return singleQuery({
          id: "suggestion-idea",
          user_id: "user-internal-tier",
          kind: "idea",
          status: "pending",
          payload: {
            symbol: "VRT",
            assetClass: "equity",
            thesis: "A tailored internal research idea.",
          },
        });
      }
      return singleQuery(null);
    },
  } as unknown as SupabaseClient;
}

function acceptRequest() {
  return new Request("https://functions.example/invest-bot", {
    method: "POST",
    headers: {
      "content-type": "application/json",
      authorization: "Bearer synthetic",
    },
    body: JSON.stringify({
      action: "accept-suggestion",
      suggestionId: "suggestion-idea",
    }),
  });
}

Deno.test("invest-bot accept: an unconfirmed internal-domain email cannot apply an idea", async () => {
  const res = await investBotHandler(acceptRequest(), { client: client(null) });
  assertEquals(res.status, 403);
  assertEquals(await res.json(), { error: "forbidden" });
});
