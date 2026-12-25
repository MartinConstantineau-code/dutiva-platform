import { assert, assertEquals } from "jsr:@std/assert";
import { numericValue } from "../../../src/data/charterDraft.ts";
import { compileClause } from "../../../src/data/charterRules.ts";

Deno.test("charter draft numeric text rejects precision binary JSON cannot preserve", () => {
  assert(Number.isNaN(numericValue("150.12345678901234567890123456")));
  assertEquals(numericValue("150.123456789012"), 150.123456789012);
});

Deno.test("charter clause compilation rejects precision binary JSON cannot preserve", () => {
  assertEquals(compileClause("No single holding above 12.5%"), {
    kind: "rule",
    subject: "position",
    limit: "max",
    value: 12.5,
    unit: "pct",
  });
  assertEquals(compileClause("No single holding above 12.12345678901234567890123456%").kind, "none");
});
