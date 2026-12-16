/** Minimal Vitest-shaped assertions for deterministic domain tests ported
    from the legacy Invest repo. New backend tests should prefer std/assert. */
import { assert, assertEquals } from "jsr:@std/assert";

const ARRAY_CONTAINING = Symbol("arrayContaining");

type ArrayContaining = { [ARRAY_CONTAINING]: unknown[] };

function isArrayContaining(value: unknown): value is ArrayContaining {
  return typeof value === "object" && value !== null && ARRAY_CONTAINING in value;
}

function assertMatchObject(actual: unknown, expected: unknown, path = "value") {
  if (
    typeof expected === "object" &&
    expected !== null &&
    !Array.isArray(expected) &&
    typeof actual === "object" &&
    actual !== null &&
    !Array.isArray(actual)
  ) {
    for (const [key, value] of Object.entries(expected)) {
      assertMatchObject(
        (actual as Record<string, unknown>)[key],
        value,
        `${path}.${key}`,
      );
    }
    return;
  }
  assertEquals(actual, expected, path);
}

function stripUndefinedProperties(value: unknown): unknown {
  if (Array.isArray(value)) return value.map(stripUndefinedProperties);
  if (typeof value !== "object" || value === null) return value;
  return Object.fromEntries(
    Object.entries(value)
      .filter(([, item]) => item !== undefined)
      .map(([key, item]) => [key, stripUndefinedProperties(item)]),
  );
}

function includes(actual: unknown, expected: unknown): boolean {
  if (typeof actual === "string" && typeof expected === "string") return actual.includes(expected);
  if (Array.isArray(actual)) return actual.includes(expected);
  return false;
}

function expectFn(actual: unknown) {
  return {
    toBe(expected: unknown) {
      assertEquals(actual, expected);
    },
    toEqual(expected: unknown) {
      if (isArrayContaining(expected)) {
        assert(Array.isArray(actual), "expected an array");
        for (const item of expected[ARRAY_CONTAINING]) {
          assert(actual.includes(item), `expected array to contain ${String(item)}`);
        }
        return;
      }
      assertEquals(stripUndefinedProperties(actual), stripUndefinedProperties(expected));
    },
    toMatchObject(expected: unknown) {
      assertMatchObject(actual, expected);
    },
    toBeNull() {
      assertEquals(actual, null);
    },
    toContain(expected: unknown) {
      assert(includes(actual, expected), `expected ${String(actual)} to contain ${String(expected)}`);
    },
    not: {
      toBeNull() {
        assert(actual !== null, "expected value not to be null");
      },
      toContain(expected: unknown) {
        assert(!includes(actual, expected), `expected ${String(actual)} not to contain ${String(expected)}`);
      },
    },
  };
}

export const expect = Object.assign(expectFn, {
  arrayContaining(items: unknown[]): ArrayContaining {
    return { [ARRAY_CONTAINING]: items };
  },
});

export function describe(_name: string, body: () => void) {
  body();
}

export function it(name: string, body: () => void) {
  Deno.test(name, body);
}
