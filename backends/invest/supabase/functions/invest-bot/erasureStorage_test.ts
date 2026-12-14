import { assertEquals } from "jsr:@std/assert";
import {
  finishErasureCleanup,
  investBotHandler,
  processErasureCleanups,
  removeStoragePrefix,
} from "./handler.ts";

function storageClient(
  entries: Record<string, { id: string | null; name: string }[]>,
  failRemove = false,
) {
  const removed: string[][] = [];
  return {
    removed,
    client: {
      storage: {
        from: (_bucket: string) => ({
          list: (prefix: string, opts: { limit: number; offset: number }) => {
            const all = entries[prefix] ?? [];
            return Promise.resolve({
              data: all.slice(opts.offset, opts.offset + opts.limit),
              error: null,
            });
          },
          remove: (keys: string[]) => {
            removed.push(keys);
            return Promise.resolve({
              error: failRemove ? { message: "down" } : null,
            });
          },
        }),
      },
    },
  };
}

Deno.test("erasure storage: removes every object in a paginated user prefix", async () => {
  const entries = {
    "chat/u": Array.from({ length: 1001 }, (_, i) => ({
      id: `object-${i}`,
      name: `f${String(i).padStart(4, "0")}`,
    })),
  };
  const harness = storageClient(entries);
  const result = await removeStoragePrefix(
    harness.client as never,
    "invest-chat",
    "chat/u",
  );
  assertEquals(result, { ok: true, removed: 1001 });
  assertEquals(harness.removed.length, 3);
  assertEquals(Math.max(...harness.removed.map((keys) => keys.length)), 500);
  assertEquals(harness.removed.flat().length, 1001);
  assertEquals(harness.removed[0][0], "chat/u/f0000");
});

Deno.test("erasure storage: walks nested folders before removing keys", async () => {
  const harness = storageClient({
    "chat/u": [{ id: null, name: "nested" }],
    "chat/u/nested": [{ id: "object-1", name: "file" }],
  });
  const result = await removeStoragePrefix(
    harness.client as never,
    "invest-chat",
    "chat/u",
  );
  assertEquals(result, { ok: true, removed: 1 });
  assertEquals(harness.removed, [["chat/u/nested/file"]]);
});

Deno.test("erasure storage: a remove failure is reported as incomplete", async () => {
  const harness = storageClient({
    "chat/u": [{ id: "object-1", name: "file" }],
  }, true);
  const result = await removeStoragePrefix(
    harness.client as never,
    "invest-chat",
    "chat/u",
  );
  assertEquals(result, {
    ok: false,
    removed: 0,
    error: "storage_remove_failed",
  });
});

Deno.test("erasure storage: receipt stays through the token-tail window and retires after it", async () => {
  for (
    const [sweepUntil, expected] of [
      [new Date(Date.now() + 60_000).toISOString(), "update"],
      [new Date(Date.now() - 60_000).toISOString(), "delete"],
    ] as const
  ) {
    const operations: string[] = [];
    const client = {
      storage: {
        from: () => ({
          list: () => Promise.resolve({ data: [], error: null }),
          remove: () => Promise.resolve({ error: null }),
        }),
      },
      from: () => ({
        update: () => ({
          eq: () => {
            operations.push("update");
            return Promise.resolve({ error: null });
          },
        }),
        delete: () => ({
          eq: () => {
            operations.push("delete");
            return Promise.resolve({ error: null });
          },
        }),
      }),
    };
    const result = await finishErasureCleanup(
      client as never,
      "u",
      "chat/u",
      0,
      sweepUntil,
    );
    assertEquals(result, { ok: true, retired: expected === "delete" });
    assertEquals(operations, [expected]);
  }
});

async function lostResponseRetryWrites(sweepUntil: string): Promise<{
  status: number;
  body: unknown;
  writes: string[];
}> {
  const operationId = "7e1700aa-7e17-47e1-87e1-7e1700aa0001";
  const userId = "7e170001-7e17-47e1-87e1-7e1700010001";
  const writes: string[] = [];
  const client = {
    auth: {
      getUser: () =>
        Promise.resolve({
          data: { user: null },
          error: { message: "user deleted" },
        }),
    },
    storage: {
      from: () => ({
        list: () => Promise.resolve({ data: [], error: null }),
        remove: () => Promise.resolve({ error: null }),
      }),
    },
    from: (table: string) => {
      if (table === "invest_erasure_operations") {
        return {
          select: () => ({
            eq: () => ({
              maybeSingle: () =>
                Promise.resolve({
                  data: {
                    operation_id: operationId,
                    erased_user_id: userId,
                    status: "account_deleted",
                  },
                  error: null,
                }),
            }),
          }),
          update: (value: Record<string, unknown>) => ({
            eq: () => ({
              eq: () => {
                writes.push(`operation:${String(value.status)}`);
                return Promise.resolve({ error: null });
              },
            }),
          }),
        };
      }
      if (table === "invest_erasure_cleanups") {
        return {
          select: () => ({
            eq: () => ({
              maybeSingle: () =>
                Promise.resolve({
                  data: { sweep_until: sweepUntil },
                  error: null,
                }),
            }),
          }),
          update: () => ({
            eq: () => {
              writes.push("cleanup:update");
              return Promise.resolve({ error: null });
            },
          }),
          delete: () => ({
            eq: () => {
              writes.push("cleanup:delete");
              return Promise.resolve({ error: null });
            },
          }),
        };
      }
      throw new Error(`unexpected table ${table}`);
    },
  };
  const req = new Request("https://functions.example/invest-bot", {
    method: "POST",
    headers: {
      "content-type": "application/json",
      authorization: "Bearer deleted-token",
    },
    body: JSON.stringify({ action: "delete-account", operationId }),
  });
  const res = await investBotHandler(req, { client: client as never });
  return { status: res.status, body: await res.json(), writes };
}

Deno.test("erasure recovery: a live token-tail sweep stays internally incomplete", async () => {
  const result = await lostResponseRetryWrites(
    new Date(Date.now() + 60_000).toISOString(),
  );
  assertEquals(result.status, 200);
  assertEquals(result.body, { ok: true, replayed: true });
  assertEquals(result.writes, ["cleanup:update"]);
});

Deno.test("erasure recovery: operation completion waits for the closed token-tail window", async () => {
  const result = await lostResponseRetryWrites(
    new Date(Date.now() - 60_000).toISOString(),
  );
  assertEquals(result.status, 200);
  assertEquals(result.body, { ok: true, replayed: true });
  assertEquals(result.writes, ["operation:complete", "cleanup:delete"]);
});

Deno.test("erasure sweep: retirement completes operation receipts before deleting cleanup receipts", async () => {
  const userId = "7e170001-7e17-47e1-87e1-7e1700010001";
  const writes: string[] = [];
  const client = {
    storage: {
      from: () => ({
        list: () => Promise.resolve({ data: [], error: null }),
        remove: () => Promise.resolve({ error: null }),
      }),
    },
    from: (table: string) => {
      if (table === "invest_erasure_cleanups") {
        return {
          select: () => ({
            order: () => ({
              limit: () =>
                Promise.resolve({
                  data: [{
                    erased_user_id: userId,
                    storage_prefix: `chat/${userId}`,
                    attempts: 0,
                    sweep_until: new Date(Date.now() - 60_000).toISOString(),
                  }],
                  error: null,
                }),
            }),
          }),
          update: () => ({
            eq: () => {
              writes.push("cleanup:update");
              return Promise.resolve({ error: null });
            },
          }),
          delete: () => ({
            eq: () => {
              writes.push("cleanup:delete");
              return Promise.resolve({ error: null });
            },
          }),
        };
      }
      if (table === "invest_erasure_operations") {
        return {
          update: (value: Record<string, unknown>) => ({
            eq: () => {
              writes.push(`operation:${String(value.status)}`);
              return Promise.resolve({ error: null });
            },
          }),
        };
      }
      throw new Error(`unexpected table ${table}`);
    },
  };
  const result = await processErasureCleanups(client as never);
  assertEquals(result, { pending: 1, finished: 1, failed: 0 });
  assertEquals(writes, ["operation:complete", "cleanup:delete"]);
});
