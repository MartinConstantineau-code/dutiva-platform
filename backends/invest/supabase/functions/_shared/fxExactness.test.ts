import { assertEquals, assertThrows } from "jsr:@std/assert";
import {
  decAdd,
  decDiv,
  decDivFloor,
  decFloor,
  decMul,
  decRound,
  decRoundSignificant,
  decSqrt,
  fromScaled,
  SCALE,
  toScaled,
} from "../../../src/data/fx.ts";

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

Deno.test("fixed decimal places round and floor without binary floating point", () => {
  assertEquals(decRound("1.005", 2), "1.01");
  assertEquals(decRound("-1.005", 2), "-1.01");
  assertThrows(() => decRound("0.00000000000000000000000000004", 28), Error, "outside fixed precision");
  assertEquals(decFloor("1.23456789", 6), "1.234567");
  assertEquals(decFloor("-1.23456789", 6), "-1.234568");
  assertEquals(decDivFloor("10", "3", 2), "3.33");
  assertEquals(decDivFloor("-10", "3", 2), "-3.34");
  assertEquals(decDivFloor("1", "2000000", 6), "0");
});

Deno.test("significant-figure and square-root rounding stay decimal exact", () => {
  assertEquals(decRoundSignificant("133614.69665"), "133614.6967");
  assertEquals(decRoundSignificant("-133614.69665"), "-133614.6967");
  assertEquals(decRoundSignificant("0.0000123456789"), "0.000012345679");
  assertEquals(decSqrt("4"), "2");
  assertEquals(decSqrt("0.01"), "0.1");
  assertEquals(decSqrt("2"), "1.4142135623730950488016887242");
  assertThrows(() => decSqrt("-1"), Error, "negative");
});
