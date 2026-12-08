/* Money as fixed-precision decimal strings (AGENTS.md 10): PostgREST hands
   `numeric(20,2)` back as text (`committed::text`), and a sum is taken in
   integer cents, never in floating point. */

const MONEY_RE = /^(-)?(\d{1,18})(?:\.(\d{1,2}))?$/

/** "1234.5" → 123450n; null for anything that isn't a money string. */
export function toCents(v: unknown): bigint | null {
  const m = typeof v === 'string' ? MONEY_RE.exec(v.trim()) : null
  if (!m) return null
  const cents = BigInt(m[2]) * 100n + BigInt((m[3] ?? '').padEnd(2, '0') || '0')
  return m[1] ? -cents : cents
}

/** 123450n → "1234.50". */
export function fromCents(c: bigint): string {
  const neg = c < 0n
  const a = neg ? -c : c
  return `${neg ? '-' : ''}${a / 100n}.${String(a % 100n).padStart(2, '0')}`
}

/** Sums money strings per currency: {CAD: "1234.50"}. Rows that don't
    parse are counted in `skipped`, never guessed. */
export function sumByCurrency(
  rows: Record<string, unknown>[],
  col: string,
): { totals: Record<string, string>; skipped: number } {
  const acc = new Map<string, bigint>()
  let skipped = 0
  for (const r of rows) {
    const c = toCents(r[col])
    const cur = typeof r.currency === 'string' && /^[A-Z]{3}$/.test(r.currency) ? r.currency : null
    if (c === null || cur === null) {
      skipped++
      continue
    }
    acc.set(cur, (acc.get(cur) ?? 0n) + c)
  }
  const totals: Record<string, string> = {}
  for (const [cur, c] of [...acc.entries()].sort(([a], [b]) => a.localeCompare(b))) {
    totals[cur] = fromCents(c)
  }
  return { totals, skipped }
}
