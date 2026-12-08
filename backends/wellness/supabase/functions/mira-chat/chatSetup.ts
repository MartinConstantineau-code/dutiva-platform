/**
 * The crisis wiring of a chat turn — everything between "the member's
 * words" and "what the stream marks", extracted from index.ts so
 * vitest can drive it with a fake database: the deterministic signal,
 * the member row's `meta.crisis`, the history read and the mark's
 * resolution. index.ts only connects this to Deno and Supabase.
 *
 * Pure of Deno — vitest covers it.
 */
import type { SupabaseClient } from 'npm:@supabase/supabase-js@2'
import { detectCrisis, memberMessageMeta, resolveMarkCrisis } from './safety.ts'
import type { CrisisSignal } from './safety.ts'

export interface HistoryRow {
  role: string
  content: string
  meta: unknown
}

export interface PreparedTurn {
  /** The member's own `detectCrisis` signal. */
  signal: CrisisSignal
  /** The model/guard path's crisis — the member's own signal only.
      An inherited mark must never widen this: the prompt and the
      fallback stay the member's own. */
  crisis: CrisisSignal | null
  /** The inserted member row's id (for the retry pull-back). */
  memberRowId?: string
  /** Newest-first thread rows — the transcript and the mark's window. */
  history: HistoryRow[]
  /** Spread into `runChatTurn` — `crisis` and `markCrisis` travel as
      one pair so the wire can't pass one where the other belongs
      (chatSetup.test asserts they diverge on an inherited turn). */
  turn: { crisis: CrisisSignal | null; markCrisis: CrisisSignal | null }
}

/**
 * Order matters: `detectCrisis` runs before the member insert so the
 * row carries `meta.crisis: true` — the boolean only — even when no
 * reply is ever saved (every provider down). The history read powers
 * the transcript and the mark's window; its error is not swallowed —
 * `resolveMarkCrisis` marks the turn on a failed read, the safe
 * default (a false mark only costs the platform voice).
 */
export async function prepareTurnSafety(
  db: SupabaseClient,
  input: { threadId: string; userId: string; message: string; imageCount: number },
): Promise<PreparedTurn> {
  const signal: CrisisSignal = detectCrisis(input.message)
  const crisis = signal.self || signal.others ? signal : null

  const { data: memberRow } = await db
    .from('portal_chat_messages')
    .insert({
      thread_id: input.threadId,
      user_id: input.userId,
      role: 'member',
      content: input.message,
      meta: memberMessageMeta(signal, input.imageCount),
    })
    .select('id')
    .single()

  const { data: history, error: historyErr } = await db
    .from('portal_chat_messages')
    .select('role, content, meta')
    .eq('thread_id', input.threadId)
    .order('created_at', { ascending: false })
    .limit(12)

  const markCrisis: CrisisSignal | null = resolveMarkCrisis({
    crisis,
    metas: (history ?? []).map((m: HistoryRow) => m.meta),
    historyFailed: Boolean(historyErr),
  })

  return {
    signal,
    crisis,
    memberRowId: memberRow?.id,
    history: (history ?? []) as HistoryRow[],
    turn: { crisis, markCrisis },
  }
}
