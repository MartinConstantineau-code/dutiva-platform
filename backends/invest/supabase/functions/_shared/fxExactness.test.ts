import { assertEquals, assertThrows } from "jsr:@std/assert";
import { decAdd, decDiv, decMul, fromScaled, SCALE, toScaled } from "../../../src/data/fx.ts";

Deno.test("fixed decimals reject precision they cannot represent", () => {
  const exact18 = "0.123456789012345678";
  assertEquals(fromScaled(toScaled(exact18)), exact18);
  assertEquals(decAdd(exact18, exact18), "0.246913578024691356");

  const extraPrecision = "0.1234567890123456789";
  assertThrows(() => toScaled(extraPrecision), Error, "outside fixed precision");
  assertThrows(() => toScaled("1e-19"), Error, "outside fixed precision");

  // Trailing zeroes past the scale can be dropped without changing the value.
  const withZeroes = `0.1${"0".repeat(SCALE + 2)}`;
  assertEquals(fromScaled(toScaled(withZeroes)), "0.1");
});

Deno.test("fixed decimal arithmetic rounds half away instead of truncating", () => {
  assertEquals(decMul("0.0000000001", "0.000000015"), "0.000000000000000002");
  assertEquals(decMul("-0.0000000001", "0.000000015"), "-0.000000000000000002");
  assertEquals(decDiv("2", "3"), "0.666666666666666667");
  assertEquals(decDiv("-2", "3"), "-0.666666666666666667");
  assertEquals(decMul("0.0000000001", "0.00000001"), "0.000000000000000001");
});
