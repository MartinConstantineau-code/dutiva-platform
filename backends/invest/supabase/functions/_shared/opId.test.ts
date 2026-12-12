import { assertEquals } from "jsr:@std/assert";
import { parseOpId, semanticOpId } from "./opId.ts";

Deno.test("parseOpId: accepts a v4 UUID in either case", () => {
  assertEquals(
    parseOpId("3F2504E0-4F89-41D3-9A0C-0305E82C3301"),
    "3f2504e0-4f89-41d3-9a0c-0305e82c3301",
  );
});

Deno.test("parseOpId: refuses anything that is not a UUID", () => {
  for (const bad of [
    undefined,
    null,
    42,
    "",
    "not-a-uuid",
    "3f2504e0-4f89-41d3-9a0c",
    "3f2504e0-4f89-01d3-9a0c-0305e82c3301",
  ]) {
    assertEquals(parseOpId(bad), null);
  }
});

Deno.test("semanticOpId: stable for one entry, different for another or another day", async () => {
  const at = new Date("2026-12-11T12:00:00Z");
  const a = await semanticOpId("invest-split", ["acc", "XEQT", "2"], at);
  assertEquals(await semanticOpId("invest-split", ["acc", "XEQT", "2"], at), a);
  assertEquals(parseOpId(a), a);
  const changed = await semanticOpId("invest-split", ["acc", "XEQT", "3"], at);
  if (changed === a) throw new Error("ratio did not change the key");
  const later = await semanticOpId("invest-split", ["acc", "XEQT", "2"], new Date("2026-12-12T12:00:00Z"));
  if (later === a) throw new Error("day did not change the key");
});
