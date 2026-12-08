import {
  ceilingAllows,
  orgAuthority,
  suggestionActionKind,
  suggestionDigest,
} from './agentAuthorization.ts'
import type { Member } from './auth.ts'
import type { Db } from './deps.ts'

/**
 * The review queue's one write path (`press_suggestions`) — ported from the
 * portal's `_shared/agentQueue.ts` onto the org-scoped table. Members can't
 * file rows (RLS grants them select and the resolve columns only), so the
 * server files with the service role, always for the caller's own,
 * already-checked organization.
 *
 * Dedupe: one pending row per (org, kind, dedupe_key). 'dedupe' returns the
 * pending twin as-is; 'supersede' dismisses it (resolved_action
 * 'superseded') and files the new version — a re-drafted artifact where
 * only the latest is worth reviewing. A race on the unique index reads back
 * the winner. Best-effort: a queue failure returns null and the op still
 * answers with what it drafted.
 */

export interface FiledSuggestion {
  id: string
  fresh: boolean
}

export interface SuggestionInput {
  orgId: string
  kind: string
  titleEn: string
  titleFr: string
  payload: Record<string, unknown>
  dedupeKey: string
  mode?: 'dedupe' | 'supersede'
  source?: 'model' | 'cron' | 'rule'
}

export async function fileSuggestion(
  admin: Db,
  s: SuggestionInput,
  m: Member,
): Promise<FiledSuggestion | null> {
  try {
    if (s.orgId !== m.orgId) return null
    const actionKind = suggestionActionKind(s.kind)
    const authority = await orgAuthority(m)
    if (!authority || !ceilingAllows(authority.ceiling, actionKind, 'proposal')) return null
    const payloadDigest = await suggestionDigest({
      orgId: s.orgId,
      requestedByUserId: m.userId,
      kind: s.kind,
      actionKind,
      payload: s.payload,
    })
    const pending = async () => {
      const { data } = await admin
        .from('press_suggestions')
        .select('id')
        .eq('org_id', s.orgId)
        .eq('kind', s.kind)
        .eq('dedupe_key', s.dedupeKey)
        .eq('status', 'pending')
      return (data ?? []) as { id: string }[]
    }
    const rows = await pending()
    if (rows.length > 0) {
      if (s.mode !== 'supersede') return { id: rows[0].id, fresh: false }
      await admin
        .from('press_suggestions')
        .update({
          status: 'dismissed',
          resolved_at: new Date().toISOString(),
          resolved_action: 'superseded',
        })
        .in('id', rows.map((r) => r.id))
        .eq('status', 'pending')
    }
    const { data, error } = await admin
      .from('press_suggestions')
      .insert({
        org_id: s.orgId,
        kind: s.kind,
        title_en: s.titleEn.slice(0, 200),
        title_fr: s.titleFr.slice(0, 200),
        payload: s.payload,
        source: s.source ?? 'model',
        dedupe_key: s.dedupeKey,
        requested_by_user_id: m.userId,
        action_kind: actionKind,
        payload_digest: payloadDigest,
        authorization_revision: authority.revision,
        expires_at: new Date(Date.now() + 7 * 24 * 60 * 60 * 1000).toISOString(),
      })
      .select('id')
      .single()
    if (error?.code === '23505') {
      const again = await pending()
      return again[0] ? { id: again[0].id, fresh: false } : null
    }
    if (error || !data) return null
    return { id: (data as { id: string }).id, fresh: true }
  } catch {
    return null
  }
}

/** Lowercase, whitespace collapsed — the key for text-shaped proposals. */
export function textDedupeKey(s: string): string {
  return s.trim().toLowerCase().replace(/\s+/g, ' ').slice(0, 300)
}
