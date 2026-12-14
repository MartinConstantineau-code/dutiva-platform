import { assertEquals } from "jsr:@std/assert";
import { finishErasureCleanup, removeStoragePrefix } from "./handler.ts";

function storageClient(entries: Record<string, { id: string | null; name: string }[]>, failRemove = false) {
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
            return Promise.resolve({ error: failRemove ? { message: "down" } : null });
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
  const result = await removeStoragePrefix(harness.client as never, "invest-chat", "chat/u");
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
  const result = await removeStoragePrefix(harness.client as never, "invest-chat", "chat/u");
  assertEquals(result, { ok: true, removed: 1 });
  assertEquals(harness.removed, [["chat/u/nested/file"]]);
});

Deno.test("erasure storage: a remove failure is reported as incomplete", async () => {
  const harness = storageClient({
    "chat/u": [{ id: "object-1", name: "file" }],
  }, true);
  const result = await removeStoragePrefix(harness.client as never, "invest-chat", "chat/u");
  assertEquals(result, { ok: false, removed: 0, error: "storage_remove_failed" });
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
    assertEquals(result, { ok: true });
    assertEquals(operations, [expected]);
  }
});
