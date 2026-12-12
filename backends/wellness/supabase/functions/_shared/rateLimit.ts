/**
 * Per-member rate limits — thin wrapper over rate_take() (migration
 * 20261102000004). Each limit is "at most N calls per window", checked
 * in order; a passing check records the call in that window.
 *
 * Fails open on a database error: a limiter outage must not take Mira
 * down with it — the limits exist to stop runaway loops, not to gate
 * normal use.
 */
import type { SupabaseClient } from 'npm:@supabase/supabase-js@2'

export interface Limit {
  bucket: string
  max: number
  windowSeconds: number
}

/** Calibrated for a person, not a script: generous for a real conversation. */
export const LIMITS = {
  miraBurst: { bucket: 'mira', max: 20, windowSeconds: 10 * 60 },
  miraDaily: { bucket: 'mira_day', max: 300, windowSeconds: 24 * 60 * 60 },
  voiceBurst: { bucket: 'voice', max: 60, windowSeconds: 10 * 60 },
  embedIndex: { bucket: 'embed_index', max: 60, windowSeconds: 10 * 60 },
  backfill: { bucket: 'embed_backfill', max: 3, windowSeconds: 60 * 60 },
  knowledgeIndex: { bucket: 'knowledge_index', max: 30, windowSeconds: 60 * 60 },
} satisfies Record<string, Limit>

export async function allow(
  db: SupabaseClient,
  userId: string,
  ...limits: Limit[]
): Promise<boolean> {
  for (const l of limits) {
    const { data, error } = await db.rpc('rate_take', {
      uid: userId,
      bucket: l.bucket,
      max_n: l.max,
      window_s: l.windowSeconds,
    })
    if (error) {
      console.error('rate_take failed — allowing', l.bucket, error.message)
      continue
    }
    if (data === false) return false
  }
  return true
}

export const RATE_LIMITED = {
  error: 'rate_limited',
  message: 'Too many requests — try again in a few minutes.',
}
