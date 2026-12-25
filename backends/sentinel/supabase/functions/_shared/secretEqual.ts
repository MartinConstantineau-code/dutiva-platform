/**
 * Constant-time comparison for internal shared secrets. `===` stops at the
 * first mismatched byte; a per-byte XOR over the longer input always does
 * the same work, so the compare never leaks where a guess stopped matching.
 * An unset expected secret never matches. Ported as-is from the portal.
 */
export function secretEquals(presented: string, expected: string): boolean {
  if (expected === '') return false
  const a = new TextEncoder().encode(presented)
  const b = new TextEncoder().encode(expected)
  let diff = a.length === b.length ? 0 : 1
  for (let i = 0; i < Math.max(a.length, b.length); i++) {
    diff |= (a[i] ?? 0) ^ (b[i] ?? 0)
  }
  return diff === 0
}

/** The active internal secret plus one optional previous secret during a
    rotation overlap. The active secret is mandatory; a previous secret can
    never become the primary configuration by itself. */
export function rotatingSecrets(active: string | undefined, previous?: string): string[] | null {
  if (!active) return null
  return previous ? [active, previous] : [active]
}

/** Constant-time membership for a small fixed rotation list. Every candidate
    is evaluated so acceptance does not reveal which configured secret matched. */
export function secretEqualsAny(presented: string, expected: readonly string[]): boolean {
  let matches = false
  for (const candidate of expected) {
    matches = secretEquals(presented, candidate) || matches
  }
  return matches
}
