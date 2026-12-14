/* Executing a chat action, and undoing it — ported from the portal's
   pr-ai/runtime.ts (executeChatAction, undoChatAction) onto Press's
   org-scoped desk. Every write runs on the member's own client, so RLS
   holds it to their organization; every insert also names org_id and
   created_by.

   The direct lane only ever creates drafts, logs and intents: content and
   releases land as `draft` (schedule_content sets `scheduled`, an intent),
   pitches as `drafted`. No action sets sent, published, newsroom or an
   outcome; there is no verb for them. The review lane (remember,
   propose_newsroom) files a pending suggestion and changes nothing else.

   The stored shape on the assistant turn (`press_chat_messages.action`) is
   camelCase: {type, detail, ok, refId?, wrote?, prev?, suggestionId?,
   undone?}. */

import { ceilingAllows, orgAuthority, suggestionActionKind } from '../_shared/agentAuthorization.ts'
import type { Member } from '../_shared/auth.ts'
import type { Deps } from '../_shared/deps.ts'
import { canonicalizeMentionUrl, unwrapGoogleRedirect } from '../_shared/feeds.ts'
import { fileSuggestion, textDedupeKey } from '../_shared/suggestions.ts'
import type { Desk } from './desk.ts'
import { type ChatAction, resolveNameRef, rowMatchesWrote } from './grammar.ts'

export interface Executed {
  type: string
  detail: string
  ok: boolean
  refId?: string
  wrote?: Record<string, unknown>
  prev?: Record<string, unknown>
  suggestionId?: string
  undone?: boolean
  error?: string
}

export const ACTION_TABLE: Record<string, string> = {
  add_campaign: 'press_campaigns',
  add_content_item: 'press_content_items',
  schedule_content: 'press_content_items',
  draft_release: 'press_releases',
  draft_pitch: 'press_pitches',
  add_contact: 'press_media_contacts',
  add_outlet: 'press_outlets',
  add_mention: 'press_mentions',
  add_keyword: 'press_keywords',
  add_geo_prompt: 'press_geo_prompts',
}

export function slugify(s: string): string {
  const folded = s.normalize('NFD').replace(/[̀-ͯ]/g, '').toLowerCase()
  return folded.replace(/[^a-z0-9]+/g, '-').replace(/^-+|-+$/g, '').slice(0, 60).replace(
    /-+$/,
    '',
  ) || 'release'
}

async function insertRow(
  m: Member,
  table: string,
  wrote: Record<string, unknown>,
  withCreator = true,
): Promise<{ id?: string; code?: string; error: boolean }> {
  const { data, error } = await m.db
    .from(table)
    .insert({ org_id: m.orgId, ...(withCreator ? { created_by: m.userId } : {}), ...wrote })
    .select('id')
    .single()
  return {
    id: (data as { id?: string } | null)?.id,
    code: (error as { code?: string } | null)?.code,
    error: !!error,
  }
}

function done(
  type: string,
  detail: string,
  r: { id?: string; error: boolean },
  wrote: Record<string, unknown>,
): Executed {
  return { type, detail, ok: !r.error, ...(r.id ? { refId: r.id, wrote } : {}) }
}

export async function executeAction(
  deps: Deps,
  m: Member,
  desk: Desk,
  action: ChatAction,
): Promise<Executed> {
  const detailOf = () => {
    const row = action as unknown as Record<string, unknown>
    return String(
      row.name ?? row.title ?? row.titleEn ?? row.prompt ?? row.keyword ?? row.release ??
        row.contact ??
        row.content ?? row.textEn ?? action.type,
    )
  }
  const proposalAction = action.type === 'remember' || action.type === 'propose_newsroom'
  const kind = action.type === 'remember'
    ? suggestionActionKind('memory')
    : action.type === 'propose_newsroom'
    ? suggestionActionKind('newsroom_publish')
    : 'record' as const
  const authority = await orgAuthority(m)
  if (
    !authority ||
    !ceilingAllows(authority.ceiling, kind, proposalAction ? 'proposal' : 'requested_draft')
  ) {
    return {
      type: action.type,
      detail: detailOf(),
      ok: false,
      error: authority ? 'org_ceiling' : 'authority_unavailable',
    }
  }
  switch (action.type) {
    case 'add_campaign': {
      const wrote = {
        name: action.name,
        channel: action.channel ?? 'mixed',
        status: 'draft',
        objective: action.objective ?? '',
      }
      return done(action.type, action.name, await insertRow(m, 'press_campaigns', wrote), wrote)
    }
    case 'add_content_item': {
      const detail = action.titleEn ?? action.titleFr ?? ''
      const campaign = action.campaign ? resolveNameRef(action.campaign, desk.campaigns) : null
      if (action.campaign && !campaign) return { type: action.type, detail, ok: false }
      const wrote = {
        campaign_id: campaign?.id ?? null,
        kind: action.kind ?? 'post',
        title_en: action.titleEn ?? '',
        title_fr: action.titleFr ?? '',
        body_en: action.bodyEn ?? '',
        body_fr: action.bodyFr ?? '',
        channel: action.channel ?? '',
        status: 'draft',
      }
      return done(action.type, detail, await insertRow(m, 'press_content_items', wrote), wrote)
    }
    case 'schedule_content': {
      const item = resolveNameRef(action.content, desk.content)
      if (!item || (item.status !== 'draft' && item.status !== 'scheduled')) {
        return { type: action.type, detail: action.content, ok: false }
      }
      const prev = { status: item.status, scheduled_for: item.scheduledFor }
      const wrote = { status: 'scheduled', scheduled_for: action.scheduledFor }
      const { error } = await m.db.from('press_content_items').update(wrote).eq('id', item.id).eq(
        'org_id',
        m.orgId,
      )
        .in('status', ['draft', 'scheduled'])
      return { type: action.type, detail: item.name, ok: !error, refId: item.id, wrote, prev }
    }
    case 'draft_release': {
      const title = action.titleEn ?? action.titleFr ?? ''
      const campaign = action.campaign ? resolveNameRef(action.campaign, desk.campaigns) : null
      if (action.campaign && !campaign) return { type: action.type, detail: title, ok: false }
      const taken = new Set(desk.releases.map((r) => r.slug))
      const base = slugify(title)
      let slug = base
      for (let n = 2; taken.has(slug); n++) slug = `${base}-${n}`
      const wrote = {
        campaign_id: campaign?.id ?? null,
        slug,
        title_en: action.titleEn ?? '',
        title_fr: action.titleFr ?? '',
        body_en: action.bodyEn ?? '',
        body_fr: action.bodyFr ?? '',
        state: 'draft',
        newsroom_state: 'internal',
      }
      return done(action.type, title, await insertRow(m, 'press_releases', wrote), wrote)
    }
    case 'draft_pitch': {
      const contact = resolveNameRef(action.contact, desk.contacts)
      if (!contact) return { type: action.type, detail: action.contact, ok: false }
      const campaign = action.campaign ? resolveNameRef(action.campaign, desk.campaigns) : null
      const wrote = {
        contact_id: contact.id,
        outlet_id: contact.outletId,
        campaign_id: campaign?.id ?? null,
        subject_en: action.subjectEn ?? '',
        subject_fr: action.subjectFr ?? '',
        body_en: action.bodyEn ?? '',
        body_fr: action.bodyFr ?? '',
        status: 'drafted',
      }
      return done(action.type, contact.name, await insertRow(m, 'press_pitches', wrote), wrote)
    }
    case 'add_contact': {
      const outlet = action.outlet ? resolveNameRef(action.outlet, desk.outlets) : null
      const wrote = {
        name: action.name,
        outlet_id: outlet?.id ?? null,
        beat: action.beat ?? '',
        email: action.email ?? '',
        note: action.note ?? '',
      }
      return done(
        action.type,
        action.name,
        await insertRow(m, 'press_media_contacts', wrote),
        wrote,
      )
    }
    case 'add_outlet': {
      const wrote = {
        name: action.name,
        kind: action.kind ?? 'online',
        market: action.market ?? 'national',
        language: action.language ?? 'en',
        website: action.website ?? '',
      }
      return done(action.type, action.name, await insertRow(m, 'press_outlets', wrote), wrote)
    }
    case 'add_mention': {
      /* The URL is the identity (DESK.md): a mention already logged at that
         URL satisfies the ask, with no refId — undo must never delete a row
         this action didn't make. The tone came from the model, so it lands
         as the machine suggestion, never as the human mark. */
      const url = action.url ? canonicalizeMentionUrl(unwrapGoogleRedirect(action.url)) : ''
      if (url !== '') {
        const { data } = await m.db.from('press_mentions').select('id').eq('org_id', m.orgId).eq(
          'url',
          url,
        ).limit(1)
        if ((data as unknown[] | null)?.length) {
          return { type: action.type, detail: action.title, ok: true }
        }
      }
      const outlet = action.outlet ? resolveNameRef(action.outlet, desk.outlets) : null
      const wrote = {
        title: action.title,
        source: action.source ?? '',
        url,
        outlet_id: outlet?.id ?? null,
        sentiment: 'neutral',
        sentiment_auto: action.sentiment ?? null,
      }
      const r = await insertRow(m, 'press_mentions', {
        ...wrote,
        published_at: new Date().toISOString(),
      })
      if (r.code === '23505') return { type: action.type, detail: action.title, ok: true }
      return done(action.type, action.title, r, wrote)
    }
    case 'add_keyword': {
      const escaped = action.keyword.replace(/[\\%_]/g, (c) => `\\${c}`)
      const { data } = await m.db.from('press_keywords').select('id').eq('org_id', m.orgId).ilike(
        'keyword',
        escaped,
      ).limit(1)
      if ((data as unknown[] | null)?.length) {
        return { type: action.type, detail: action.keyword, ok: true }
      }
      const wrote = { keyword: action.keyword, target_url: action.targetUrl ?? '' }
      const r = await insertRow(m, 'press_keywords', wrote)
      if (r.code === '23505') return { type: action.type, detail: action.keyword, ok: true }
      return done(action.type, action.keyword, r, wrote)
    }
    case 'add_geo_prompt': {
      const escaped = action.prompt.replace(/[\\%_]/g, (c) => `\\${c}`)
      const { data } = await m.db.from('press_geo_prompts').select('id').eq('org_id', m.orgId)
        .ilike('prompt', escaped).limit(1)
      if ((data as unknown[] | null)?.length) {
        return { type: action.type, detail: action.prompt, ok: true }
      }
      const wrote = { prompt: action.prompt, engine: action.engine ?? 'chatgpt' }
      const r = await insertRow(m, 'press_geo_prompts', wrote)
      if (r.code === '23505') return { type: action.type, detail: action.prompt, ok: true }
      return done(action.type, action.prompt, r, wrote)
    }
    case 'remember': {
      const textEn = action.textEn ?? ''
      const textFr = action.textFr ?? ''
      const filed = await fileSuggestion(deps.admin, {
        orgId: m.orgId,
        kind: 'memory',
        titleEn: textEn || textFr,
        titleFr: textFr || textEn,
        payload: { userId: m.userId, kind: 'note', textEn, textFr },
        dedupeKey: `memory:${m.userId}:${textDedupeKey(textEn || textFr)}`,
      }, m)
      return {
        type: action.type,
        detail: textEn || textFr,
        ok: !!filed,
        ...(filed ? { suggestionId: filed.id } : {}),
      }
    }
    case 'propose_newsroom': {
      const release = resolveNameRef(action.release, desk.releases)
      if (!release || release.newsroomState === 'published') {
        return { type: action.type, detail: action.release, ok: false }
      }
      const filed = await fileSuggestion(deps.admin, {
        orgId: m.orgId,
        kind: 'newsroom_publish',
        titleEn: `Publish to the newsroom: ${release.name}`,
        titleFr: `Publier dans la salle de presse : ${release.name}`,
        payload: { releaseId: release.id, slug: release.slug },
        dedupeKey: `release:${release.id}`,
      }, m)
      return {
        type: action.type,
        detail: release.name,
        ok: !!filed,
        ...(filed ? { suggestionId: filed.id } : {}),
      }
    }
  }
}

/** Reverse one executed action: a created row is deleted, a scheduling is
    put back, a filed suggestion is withdrawn — and only while the live row
    is still exactly what the action wrote (an edit since is the person's,
    not the action's to destroy). */
export async function undoAction(m: Member, action: Executed): Promise<boolean> {
  if (action.type === 'remember' || action.type === 'propose_newsroom') {
    if (!action.suggestionId) return false
    // The resolve columns are the members' to write (0002's grant).
    const { data, error } = await m.db
      .from('press_suggestions')
      .update({
        status: 'dismissed',
        resolved_at: new Date().toISOString(),
        resolved_by: m.userId,
        resolved_action: 'undone',
      })
      .eq('id', action.suggestionId)
      .eq('org_id', m.orgId)
      .eq('status', 'pending')
      .select('id')
    return !error && ((data as unknown[] | null)?.length ?? 0) > 0
  }
  const table = ACTION_TABLE[action.type]
  if (!table || !action.refId || !action.wrote) return false
  const { data: row, error } = await m.db.from(table).select('*').eq('id', action.refId).eq(
    'org_id',
    m.orgId,
  ).maybeSingle()
  if (error) return false
  if (action.type === 'schedule_content') {
    if (!row || !action.prev || !rowMatchesWrote(row as Record<string, unknown>, action.wrote)) {
      return false
    }
    const { error: e } = await m.db.from(table).update(action.prev).eq('id', action.refId).eq(
      'org_id',
      m.orgId,
    )
      .eq('status', 'scheduled')
    return !e
  }
  if (!row) return true
  const live = row as Record<string, unknown>
  if (!rowMatchesWrote(live, action.wrote)) return false
  // A check since (keyword position, GEO result) is the desk's record now.
  if (table === 'press_keywords' && (live.position != null || live.checked_at != null)) return false
  if (
    table === 'press_geo_prompts' &&
    ((live.result ?? 'unchecked') !== 'unchecked' || live.checked_at != null)
  ) return false
  // A row another desk row now points at is the desk's record too: deleting
  // it would silently null that reference.
  const references: Record<string, [string, string][]> = {
    press_campaigns: [
      ['press_content_items', 'campaign_id'],
      ['press_releases', 'campaign_id'],
      ['press_pitches', 'campaign_id'],
      ['press_mentions', 'campaign_id'],
    ],
    press_media_contacts: [
      ['press_pitches', 'contact_id'],
      ['press_list_members', 'contact_id'],
    ],
    press_outlets: [
      ['press_media_contacts', 'outlet_id'],
      ['press_pitches', 'outlet_id'],
      ['press_mentions', 'outlet_id'],
    ],
  }
  for (const [refTable, column] of references[table] ?? []) {
    const { data: used } = await m.db.from(refTable).select('id').eq('org_id', m.orgId).eq(
      column,
      action.refId,
    ).limit(1)
    if (((used as unknown[] | null)?.length ?? 0) > 0) return false
  }
  const { error: e } = await m.db.from(table).delete().eq('id', action.refId).eq('org_id', m.orgId)
  return !e
}
