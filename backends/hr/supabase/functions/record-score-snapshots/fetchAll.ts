import type { SupabaseClient } from 'npm:@supabase/supabase-js@2'

const PAGE = 1000

/** PostgREST/Postgres codes for a relation that does not exist (yet). */
export function isMissingTable(error: { code?: string } | null): boolean {
  return error?.code === 'PGRST205' || error?.code === '42P01'
}

/**
 * Fetch ALL rows of a select, page by page — never trust one un-ranged
 * read. `optionalTable` treats a missing relation as zero rows: the
 * function can be deployed ahead of the migration that creates a table
 * (hr_obligations, 0069), and one missing optional table must degrade
 * that component to null — not fail every org in the sweep.
 */
export async function fetchAll<T>(
  supabase: SupabaseClient,
  table: string,
  columns: string,
  organizationId: string | null,
  { optionalTable = false } = {},
): Promise<T[]> {
  const rows: T[] = []
  /* Keyset, not offsets: a row deleted after its page was read shifts every
     later row backwards, so an offset scan can silently skip live rows — and
     a month-close snapshot frozen from that slice would stay wrong. The id
     ordering is immutable, so the watermark follows it instead. */
  let after: string | null = null
  for (;;) {
    let query = supabase
      .from(table)
      .select(columns)
      .order('id')
      .limit(PAGE)
    if (after !== null) query = query.gt('id', after)
    if (organizationId !== null) query = query.eq('organization_id', organizationId)
    const { data, error } = await query
    if (error) {
      if (optionalTable && isMissingTable(error)) return rows
      throw error
    }
    rows.push(...((data ?? []) as T[]))
    if ((data ?? []).length < PAGE) return rows
    const last = (data ?? [])[(data ?? []).length - 1] as { id?: unknown } | undefined
    if (typeof last?.id !== 'string' || last.id === '') {
      throw new Error(`read_failed:${table}`)
    }
    after = last.id
  }
}
