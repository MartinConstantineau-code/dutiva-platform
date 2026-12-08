import { assertEquals } from "jsr:@std/assert";
import { parseOpId } from "./opId.ts";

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
