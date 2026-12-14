import { assertEquals, assertThrows } from "jsr:@std/assert";
import { decAdd, decDiv, decMul, fromScaled, SCALE, toScaled } from "../../../src/data/fx.ts";

Deno.test("fixed decimals reject precision they cannot represent", () => {
  const exactAtScale = `0.${"1".repeat(SCALE)}`;
  assertEquals(fromScaled(toScaled(exactAtScale)), exactAtScale);
  assertEquals(decAdd("0.123456789012345678", "0.123456789012345678"), "0.246913578024691356");

  const extraPrecision = `0.1${"0".repeat(SCALE - 1)}1`;
  assertThrows(() => toScaled(extraPrecision), Error, "outside fixed precision");
  assertThrows(() => toScaled("1e-29"), Error, "outside fixed precision");

  // Trailing zeroes past the scale can be dropped without changing the value.
  const withZeroes = `0.1${"0".repeat(SCALE + 2)}`;
  assertEquals(fromScaled(toScaled(withZeroes)), "0.1");
});

Deno.test("fixed decimal arithmetic rounds half away instead of truncating", () => {
  assertEquals(decMul("0.0000000001", "0.000000015"), "0.0000000000000000015");
  assertEquals(decMul("-0.0000000001", "0.000000015"), "-0.0000000000000000015");
  assertEquals(decDiv("2", "3"), "0.6666666666666666666666666667");
  assertEquals(decDiv("-2", "3"), "-0.6666666666666666666666666667");
  assertEquals(decMul("0.0000000001", "0.00000001"), "0.000000000000000001");
});
