import { assertEquals } from "jsr:@std/assert";
import { suggestionKeyPart } from "./handler.ts";

Deno.test("an extraction card keys to the attachment it came from", () => {
  assertEquals(
    suggestionKeyPart({ attachmentId: "att-1", accountId: "acct-1", positions: [] }),
    "att-1",
  );
});
