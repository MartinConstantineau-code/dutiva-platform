import { assertEquals } from "jsr:@std/assert";
import { INVEST_BOT_REQUEST_LIMIT, investBotHandler } from "./handler.ts";

const SECRET = "test-sweep-secret";
Deno.env.set("INVEST_SWEEP_SECRET", SECRET);

function unauthorizedClient() {
  return {
    auth: {
      getUser: () => Promise.resolve({ data: { user: null }, error: null }),
    },
  };
}

function deps() {
  const counts = { sweeps: 0 };
  return {
    counts,
    deps: {
      client: unauthorizedClient() as never,
      sweepAll: (() => {
        counts.sweeps += 1;
        return Promise.resolve({ users: 1, signalsWritten: 0, draftsWritten: 0 });
      }) as never,
    },
  };
}

function request(body: string, headers: Record<string, string> = {}) {
  return new Request("https://functions.example/invest-bot", {
    method: "POST",
    headers: {
      "content-type": "application/json",
      authorization: "Bearer invalid",
      "x-invest-sweep": SECRET,
      ...headers,
    },
    body,
  });
}

function exactEnvelope(): string {
  const base = JSON.stringify({ action: "run-all", pad: "" });
  const pad = "x".repeat(INVEST_BOT_REQUEST_LIMIT - base.length);
  return base.replace('"pad":""', `"pad":"${pad}"`);
}

Deno.test("invest-bot: a declared over-limit request envelope is refused before sweep dispatch", async () => {
  const h = deps();
  const res = await investBotHandler(
    request("{}", { "content-length": String(INVEST_BOT_REQUEST_LIMIT + 1) }),
    h.deps,
  );
  assertEquals(res.status, 413);
  assertEquals(await res.json(), { error: "request_too_large" });
  assertEquals(h.counts.sweeps, 0);
});

Deno.test("invest-bot: a valid envelope exactly at the transport ceiling still runs", async () => {
  const body = exactEnvelope();
  assertEquals(body.length, INVEST_BOT_REQUEST_LIMIT);
  const h = deps();
  const res = await investBotHandler(request(body), h.deps);
  assertEquals(res.status, 200);
  assertEquals((await res.json()).users, 1);
  assertEquals(h.counts.sweeps, 1);
});

Deno.test("invest-bot: a false small length cannot stream past the request ceiling", async () => {
  const h = deps();
  const res = await investBotHandler(
    request(`${exactEnvelope()} `, { "content-length": "4" }),
    h.deps,
  );
  assertEquals(res.status, 413);
  assertEquals(await res.json(), { error: "request_too_large" });
  assertEquals(h.counts.sweeps, 0);
});

Deno.test("invest-bot: malformed and non-object JSON stay on ordinary authorization validation", async () => {
  for (const body of ["not json", "null", "[]"]) {
    const h = deps();
    const res = await investBotHandler(request(body), h.deps);
    assertEquals(res.status, 401);
    assertEquals(await res.json(), { error: "unauthorized" });
    assertEquals(h.counts.sweeps, 0);
  }
});
