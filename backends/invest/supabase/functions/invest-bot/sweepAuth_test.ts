import { assertEquals } from "jsr:@std/assert";
import { investBotHandler, runAllWarningDetails } from "./handler.ts";

const SECRET = "test-sweep-secret";
Deno.env.set("INVEST_SWEEP_SECRET", SECRET);

function request(action: string, sweepHeader?: string) {
  return new Request("https://functions.example/invest-bot", {
    method: "POST",
    headers: {
      "content-type": "application/json",
      authorization: "Bearer invalid",
      ...(sweepHeader ? { "x-invest-sweep": sweepHeader } : {}),
    },
    body: JSON.stringify({ action }),
  });
}

function unauthorizedClient() {
  return {
    auth: {
      getUser: () => Promise.resolve({ data: { user: null }, error: null }),
    },
  };
}

Deno.test("invest-bot cron: the right x-invest-sweep runs run-all", async () => {
  let sweeps = 0;
  const res = await investBotHandler(request("run-all", SECRET), {
    client: unauthorizedClient() as never,
    sweepAll: (() => {
      sweeps += 1;
      return Promise.resolve({ users: 1, signalsWritten: 0, draftsWritten: 0 });
    }) as never,
  });
  assertEquals(res.status, 200);
  assertEquals((await res.json()).users, 1);
  assertEquals(sweeps, 1);
});

Deno.test("invest-bot cron: edge waitUntil acknowledges dispatch before the sweep finishes", async () => {
  let sweeps = 0;
  let queued: Promise<unknown> | null = null;
  const res = await investBotHandler(request("run-all", SECRET), {
    client: unauthorizedClient() as never,
    sweepAll: (() => {
      sweeps += 1;
      return new Promise(() => {});
    }) as never,
    waitUntil: (promise) => {
      queued = promise;
    },
  });
  assertEquals(res.status, 202);
  assertEquals(await res.json(), { ok: true, queued: true });
  assertEquals(sweeps, 1);
  assertEquals(queued !== null, true);
});

Deno.test("invest-bot cron: a wrong or missing sweep secret falls through to 401", async () => {
  for (const header of ["wrong", undefined]) {
    let sweeps = 0;
    const res = await investBotHandler(request("run-all", header), {
      client: unauthorizedClient() as never,
      sweepAll: (() => {
        sweeps += 1;
        return Promise.resolve({ users: 1 });
      }) as never,
    });
    assertEquals(res.status, 401);
    assertEquals(await res.json(), { error: "unauthorized" });
    assertEquals(sweeps, 0);
  }
});

Deno.test("invest-bot cron: the sweep header is never read for another action", async () => {
  const subtle = crypto.subtle;
  const original = subtle.digest;
  let digests = 0;
  subtle.digest = ((...args: Parameters<SubtleCrypto["digest"]>) => {
    digests += 1;
    return original.apply(subtle, args);
  }) as SubtleCrypto["digest"];
  try {
    let sweeps = 0;
    const res = await investBotHandler(request("sync", SECRET), {
      client: unauthorizedClient() as never,
      sweepAll: (() => {
        sweeps += 1;
        return Promise.resolve({ users: 1 });
      }) as never,
    });
    assertEquals(res.status, 401);
    assertEquals(digests, 0);
    assertEquals(sweeps, 0);
  } finally {
    subtle.digest = original;
  }
});

Deno.test("invest-bot cron: run-all audits sync warning codes without symbols", () => {
  assertEquals(runAllWarningDetails(["mark_unavailable:EXPOSED"], [{ code: "sweep" }]), [
    { code: "mark_unavailable" },
    { code: "sweep" },
  ]);
});
