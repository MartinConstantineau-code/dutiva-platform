/**
 * Constant-time comparison for the cron workers' shared keys
 * (x-community-key, x-notify-key). `!==` stops at the first mismatched byte;
 * a per-byte XOR over the longer input always does the same work, so the
 * compare never leaks where a guess stopped matching. An unset expected key
 * never matches. The same helper the other Dutiva projects' functions use.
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
