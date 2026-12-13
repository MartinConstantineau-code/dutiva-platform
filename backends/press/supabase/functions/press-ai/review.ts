/* The review queue's resolve side — accept-suggestion and dismiss-suggestion —
   plus forgetting a memory an accept materialized (ARCHITECTURE.md; the hybrid
   write model). A member resolves a pending
   row of their own organization; accepting materializes the payload into
   its domain table on the member's own client (RLS), dismissing is one
   update. The resolved row is the audit trail.

   Materialization by kind:
     geo_prompt        → press_geo_prompts (an existing twin = already tracked)
     brief             → press_briefs (interview_prep | crisis)
     pitch             → press_pitches, status `drafted` (+ a mailto for the
                         human's own send)
     media_list        → press_lists (when new) + press_list_members
     memory            → press_memories, the accepting member's own; only
                         the member it was proposed for may accept it
     newsroom_publish  → nothing changes: the answer hands the client to
                         the release's own publish confirmation, because
                         the newsroom move is a human act (no op sets
                         newsroom, sent, published or an outcome)

   The row is claimed first (pending → accepted, conditional), so two
   accepts can't both materialize; a materialization failure puts it back
   to pending. */

import {
  ceilingAllows,
  orgAuthority,
  parseActionKind,
  suggestionDigest,
} from '../_shared/agentAuthorization.ts'
import type { Member } from '../_shared/auth.ts'
import type { Deps } from '../_shared/deps.ts'
import { fail, isUuid, json, type Lang } from '../_shared/http.ts'
import { mailtoLink } from './prompts.ts'

type Body = Record<string, unknown>
type R = Record<string, unknown>
const str = (v: unknown) => (typeof v === 'string' ? v : '')
const idOrNull = (v: unknown) => (isUuid(v) ? v : null)

export const MATERIALIZED_KINDS = [
  'geo_prompt',
  'brief',
  'pitch',
  'media_list',
  'memory',
  'newsroom_publish',
] as const

async function pendingRow(m: Member, body: Body): Promise<R | Response> {
  if (!isUuid(body.suggestion_id)) return fail('suggestion_id_required', 400)
  const { data, error } = await m.db.from('press_suggestions').select(
    'id, kind, payload, status, requested_by_user_id, action_kind, payload_digest, expires_at',
  )
    .eq('id', body.suggestion_id).eq('org_id', m.orgId).maybeSingle()
  if (error) return fail('read_failed', 500)
  if (!data) return fail('not_found', 404)
  if ((data as R).status !== 'pending') return fail('not_pending', 409)
  return data as R
}

async function resolve(
  m: Member,
  id: string,
  status: 'accepted' | 'dismissed' | 'pending',
  action: string | null,
): Promise<boolean> {
  const now = new Date().toISOString()
  const { data, error } = await m.db.from('press_suggestions')
    .update(
      status === 'pending'
        ? { status, resolved_at: null, resolved_by: null, resolved_action: null }
        : { status, resolved_at: now, resolved_by: m.userId, resolved_action: action },
    )
    .eq('id', id).eq('org_id', m.orgId).eq('status', status === 'pending' ? 'accepted' : 'pending')
    .select('id')
  return !error && ((data as unknown[] | null)?.length ?? 0) > 0
}

/* Forgetting one memory the member kept. RLS already limits the row to its
   owner in an organization they belong to; the user and organization filters
   are kept explicit so the answer is a plain not_found rather than a silent
   no-op. */
export async function forgetMemory(m: Member, body: Body): Promise<Response> {
  if (!isUuid(body.memory_id)) return fail('memory_id_required', 400)
  const { data, error } = await m.db.from('press_memories').delete()
    .eq('id', body.memory_id).eq('org_id', m.orgId).eq('user_id', m.userId).select('id')
  if (error) return fail('forget_failed', 500)
  return ((data as unknown[] | null)?.length ?? 0) > 0
    ? json({ forgotten: true })
    : fail('not_found', 404)
}

export async function dismissSuggestion(m: Member, body: Body): Promise<Response> {
  const row = await pendingRow(m, body)
  if (row instanceof Response) return row
  return (await resolve(m, str(row.id), 'dismissed', 'dismissed'))
    ? json({ dismissed: true })
    : fail('not_pending', 409)
}

export async function acceptSuggestion(
  _deps: Deps,
  m: Member,
  body: Body,
  lang: Lang,
): Promise<Response> {
  const row = await pendingRow(m, body)
  if (row instanceof Response) return row
  const kind = str(row.kind)
  const p = (row.payload ?? {}) as R
  if (!(MATERIALIZED_KINDS as readonly string[]).includes(kind)) return fail('unknown_kind', 422)
  if (kind === 'memory' && p.userId !== m.userId) return fail('not_yours', 403)
  const id = str(row.id)
  const actionKind = parseActionKind(row.action_kind)
  if (!actionKind) return fail('payload_mismatch', 409)
  const authority = await orgAuthority(m)
  if (!authority || !ceilingAllows(authority.ceiling, actionKind, 'approved_execution')) {
    return fail(authority ? 'org_ceiling' : 'authority_unavailable', authority ? 403 : 503)
  }
  const expiresAt = str(row.expires_at)
  if (
    !expiresAt || Number.isNaN(new Date(expiresAt).getTime()) ||
    new Date(expiresAt).getTime() <= Date.now()
  ) {
    return fail('stale_authority', 409)
  }
  const digest = await suggestionDigest({
    orgId: m.orgId,
    requestedByUserId: typeof row.requested_by_user_id === 'string'
      ? row.requested_by_user_id
      : null,
    kind,
    actionKind,
    payload: row.payload ?? {},
  })
  if (str(row.payload_digest) !== digest) return fail('payload_mismatch', 409)
  if (!(await resolve(m, id, 'accepted', 'accepted'))) return fail('not_pending', 409)
  const result = await materialize(m, kind, p, lang)
  if (result === null) {
    await resolve(m, id, 'pending', null)
    return fail('materialize_failed', 500)
  }
  return json({ accepted: true, kind, result })
}

const insertOne = async (
  m: Member,
  table: string,
  row: R,
): Promise<{ id: string | null; code?: string }> => {
  const { data, error } = await m.db.from(table).insert(row).select('id').single()
  if (error) return { id: null, code: (error as { code?: string }).code ?? 'error' }
  return { id: str((data as R).id) }
}

async function materialize(m: Member, kind: string, p: R, lang: Lang): Promise<R | null> {
  switch (kind) {
    case 'geo_prompt': {
      const prompt = str(p.prompt).trim()
      if (prompt.length < 1) return null
      const r = await insertOne(m, 'press_geo_prompts', {
        org_id: m.orgId,
        created_by: m.userId,
        prompt,
        engine: ['chatgpt', 'perplexity', 'gemini', 'copilot', 'other'].includes(str(p.engine))
          ? str(p.engine)
          : 'chatgpt',
      })
      if (r.code === '23505') return { already_tracked: true }
      return r.id ? { prompt_id: r.id } : null
    }
    case 'brief': {
      const briefKind = str(p.kind) === 'crisis' ? 'crisis' : 'interview_prep'
      const r = await insertOne(m, 'press_briefs', {
        org_id: m.orgId,
        created_by: m.userId,
        kind: briefKind,
        title_en: str(p.titleEn),
        title_fr: str(p.titleFr),
        body_en: str(p.bodyEn),
        body_fr: str(p.bodyFr),
        related: (p.related && typeof p.related === 'object') ? p.related : {},
      })
      return r.id ? { brief_id: r.id } : null
    }
    case 'pitch': {
      const contactId = idOrNull(p.contactId)
      const r = await insertOne(m, 'press_pitches', {
        org_id: m.orgId,
        created_by: m.userId,
        contact_id: contactId,
        outlet_id: idOrNull(p.outletId),
        campaign_id: idOrNull(p.campaignId),
        subject_en: str(p.subjectEn),
        subject_fr: str(p.subjectFr),
        body_en: str(p.bodyEn),
        body_fr: str(p.bodyFr),
        status: 'drafted',
      })
      if (!r.id) return null
      let mailto: string | null = null
      if (contactId) {
        const { data } = await m.db.from('press_media_contacts').select('email').eq('id', contactId)
          .eq('org_id', m.orgId).maybeSingle()
        mailto = mailtoLink(
          str((data as R | null)?.email),
          lang === 'fr' ? str(p.subjectFr) : str(p.subjectEn),
          lang === 'fr' ? str(p.bodyFr) : str(p.bodyEn),
        )
      }
      return { pitch_id: r.id, mailto }
    }
    case 'media_list': {
      let listId = idOrNull(p.listId)
      let madeList = false
      if (listId) {
        const { data } = await m.db.from('press_lists').select('id').eq('id', listId).eq(
          'org_id',
          m.orgId,
        ).maybeSingle()
        if (!data) return null
      } else {
        const r = await insertOne(m, 'press_lists', {
          org_id: m.orgId,
          created_by: m.userId,
          name: str(p.listName).slice(0, 200) || 'Media list',
          note: str(p.story).slice(0, 500),
        })
        if (!r.id) return null
        listId = r.id
        madeList = true
      }
      const members = (Array.isArray(p.members) ? p.members : []) as R[]
      // Only contacts still in this organization's book join the list.
      const ids = [
        ...new Set(
          members.map((x) => idOrNull(x.contactId)).filter((x): x is string => x !== null),
        ),
      ]
      const { data: live } = ids.length > 0
        ? await m.db.from('press_media_contacts').select('id').eq('org_id', m.orgId).in('id', ids)
        : { data: [] }
      let added = 0
      const addedIds: string[] = []
      for (const c of (live ?? []) as R[]) {
        const r = await insertOne(m, 'press_list_members', {
          org_id: m.orgId,
          list_id: listId,
          contact_id: str(c.id),
        })
        if (r.id) {
          added++
          addedIds.push(r.id)
        } else if (r.code !== '23505') {
          // The resolve is put back to pending by the caller, so the rows
          // already made must not half-materialize the proposal for retry.
          if (addedIds.length > 0) {
            await m.db.from('press_list_members').delete().in('id', addedIds).eq('org_id', m.orgId)
          }
          if (madeList) {
            await m.db.from('press_lists').delete().eq('id', listId).eq('org_id', m.orgId)
          }
          return null
        }
      }
      return { list_id: listId, added }
    }
    case 'memory': {
      const r = await insertOne(m, 'press_memories', {
        user_id: m.userId,
        org_id: m.orgId,
        kind: str(p.kind) || 'note',
        text_en: str(p.textEn),
        text_fr: str(p.textFr),
        source: 'model',
      })
      return r.id ? { memory_id: r.id } : null
    }
    case 'newsroom_publish': {
      const releaseId = idOrNull(p.releaseId)
      if (!releaseId) return null
      const { data } = await m.db.from('press_releases').select('id').eq('id', releaseId).eq(
        'org_id',
        m.orgId,
      ).maybeSingle()
      return data ? { release_id: releaseId, handoff: 'confirm_publish' } : null
    }
  }
  return null
}
