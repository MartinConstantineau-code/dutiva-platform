/* The one-shot ops (ASSISTANT.md, Operations). Drafts come back for a form
   and never save themselves; consequential artifacts (pitch, media-list,
   prep-brief, crisis-draft, prompts) are filed to the review queue with a
   stable dedupe key, and accepting them is a separate, human act
   (review.ts). Nothing here sends, posts or publishes. */

import type { Member } from '../_shared/auth.ts'
import { ROUTES } from '../_shared/aiRoute.ts'
import type { Deps } from '../_shared/deps.ts'
import { clip, clipList, fail, isUuid, json, type Lang } from '../_shared/http.ts'
import { canonicalizeMentionUrl, unwrapGoogleRedirect } from '../_shared/feeds.ts'
import { fetchPublic } from '../_shared/publicUrl.ts'
import { fileSuggestion, textDedupeKey } from '../_shared/suggestions.ts'
import { loadDesk, loadOrg, oneShot, withModel } from './desk.ts'
import {
  BRIEF_FIELDS,
  cleanDraft,
  type ClusterItem,
  clustersPrompt,
  crisisDraftPrompt,
  DRAFT_FIELDS,
  draftPrompt,
  extractPageMeta,
  mailtoLink,
  mediaListPrompt,
  parseClusters,
  parseMediaList,
  parsePairs,
  parsePromptList,
  parseTone,
  PITCH_FIELDS,
  pitchPrompt,
  prepBriefPrompt,
  promptsPrompt,
  RELEASE_FIELDS,
  releasePrompt,
  singleTonePrompt,
  summaryPrompt,
} from './prompts.ts'

type Body = Record<string, unknown>
type R = Record<string, unknown>
const str = (v: unknown) => (typeof v === 'string' ? v : '')

export async function tone(deps: Deps, m: Member, body: Body): Promise<Response> {
  const title = clip(body.title, 500)
  if (!title) return fail('title_required', 400)
  const mentionId = body.mention_id
  if (mentionId !== undefined && !isUuid(mentionId)) return fail('bad_mention_id', 400)
  const org = await loadOrg(m)
  return await withModel(deps, m, ROUTES.ai, 'tone', async (mt) => {
    const text = await oneShot(
      mt,
      singleTonePrompt(org.name, title, clip(body.source, 200)),
      16,
      0.2,
    )
    if (text instanceof Response) return text
    const sentiment = parseTone(text)
    if (!sentiment) return fail('unparseable', 502)
    let stored = false
    if (isUuid(mentionId)) {
      // The machine suggestion only — `sentiment` (the human mark) is never touched.
      const { data } = await m.db.from('press_mentions').update({ sentiment_auto: sentiment }).eq(
        'id',
        mentionId,
      )
        .eq('org_id', m.orgId).select('id')
      stored = ((data as unknown[] | null)?.length ?? 0) > 0
    }
    return json({ sentiment, stored })
  })
}

export async function draft(deps: Deps, m: Member, body: Body): Promise<Response> {
  const itemKind = ['post', 'ad', 'article', 'brief'].includes(str(body.item_kind))
    ? str(body.item_kind)
    : 'post'
  const input = {
    itemKind,
    channel: clip(body.channel, 60),
    title: clip(body.title, 500),
    notes: clip(body.notes, 2000),
  }
  if (!input.title && !input.notes) return fail('title_or_notes_required', 400)
  const org = await loadOrg(m)
  return await withModel(deps, m, ROUTES.ai, 'draft', async (mt) => {
    const text = await oneShot(mt, draftPrompt(org.name, input), 1400)
    if (text instanceof Response) return text
    const pair = parsePairs(text, DRAFT_FIELDS, ['body'])
    return pair ? json({ draft: pair }) : fail('unparseable', 502)
  })
}

export async function writeRelease(deps: Deps, m: Member, body: Body): Promise<Response> {
  const angle = clip(body.angle, 1000)
  if (!angle) return fail('angle_required', 400)
  const org = await loadOrg(m)
  // The organization's own boilerplate, when it has one on file, verbatim.
  const { data: assets } = await m.db.from('press_assets').select('body_en, body_fr').eq(
    'org_id',
    m.orgId,
  )
    .eq('kind', 'boilerplate').order('updated_at', { ascending: false }).limit(1)
  const boiler = ((assets ?? []) as R[])[0] ?? {}
  const input = {
    angle,
    facts: clip(body.facts, 4000),
    dateline: clip(body.dateline, 120),
    boilerplateEn: str(boiler.body_en).slice(0, 1500),
    boilerplateFr: str(boiler.body_fr).slice(0, 1500),
  }
  return await withModel(deps, m, ROUTES.ai, 'draft', async (mt) => {
    const text = await oneShot(mt, releasePrompt(org.name, input), 3000)
    if (text instanceof Response) return text
    const release = parsePairs(text, RELEASE_FIELDS, ['headline', 'body'])
    if (!release) return fail('unparseable', 502)
    if (input.boilerplateEn) release.boilerplate_en = input.boilerplateEn
    if (input.boilerplateFr) release.boilerplate_fr = input.boilerplateFr
    return json({ release })
  })
}

export async function pitch(deps: Deps, m: Member, body: Body, lang: Lang): Promise<Response> {
  if (!isUuid(body.contact_id)) return fail('contact_id_required', 400)
  const desk = await loadDesk(m, lang)
  const contact = desk.contacts.find((c) => c.id === body.contact_id)
  if (!contact) return fail('unknown_contact', 404)
  const campaignIds = new Set(clipList(body.campaign_ids, 10, 60))
  const campaigns = desk.campaigns.filter((c) => campaignIds.has(c.id))
  const { data: noteRow } = await m.db.from('press_media_contacts').select('note').eq(
    'id',
    contact.id,
  ).eq('org_id', m.orgId).maybeSingle()
  const input = {
    name: contact.name,
    outlet: contact.outlet,
    beat: contact.beat,
    note: str((noteRow as R | null)?.note).slice(0, 300),
    campaigns: campaigns.map((c) => c.name),
    angle: clip(body.angle, 600),
  }
  return await withModel(deps, m, ROUTES.ai, 'draft', async (mt) => {
    const text = await oneShot(mt, pitchPrompt(desk.org.name, input), 1200)
    if (text instanceof Response) return text
    const p = parsePairs(text, PITCH_FIELDS, ['subject', 'body'], 4000)
    if (!p) return fail('unparseable', 502)
    const filed = await fileSuggestion(deps.admin, {
      orgId: m.orgId,
      kind: 'pitch',
      titleEn: `Pitch — ${contact.name}${contact.outlet ? ` (${contact.outlet})` : ''}`,
      titleFr: `Pitch — ${contact.name}${contact.outlet ? ` (${contact.outlet})` : ''}`,
      payload: {
        contactId: contact.id,
        outletId: contact.outletId,
        campaignId: campaigns[0]?.id ?? null,
        subjectEn: p.subject_en,
        subjectFr: p.subject_fr,
        bodyEn: p.body_en,
        bodyFr: p.body_fr,
      },
      dedupeKey: `contact:${contact.id}`,
      mode: 'supersede',
    }, m)
    return json({
      pitch: p,
      mailto: mailtoLink(
        contact.email,
        lang === 'fr' ? p.subject_fr : p.subject_en,
        lang === 'fr' ? p.body_fr : p.body_en,
      ),
      suggestion_id: filed?.id ?? null,
    })
  })
}

export async function mediaList(deps: Deps, m: Member, body: Body, lang: Lang): Promise<Response> {
  const story = clip(body.story, 1500)
  if (!story) return fail('story_required', 400)
  const listId = body.list_id
  if (listId !== undefined && listId !== null && !isUuid(listId)) return fail('bad_list_id', 400)
  let listName = clip(body.list_name, 200)
  if (isUuid(listId)) {
    const { data } = await m.db.from('press_lists').select('id, name').eq('id', listId).eq(
      'org_id',
      m.orgId,
    ).maybeSingle()
    if (!data) return fail('unknown_list', 404)
    listName = str((data as R).name)
  }
  const desk = await loadDesk(m, lang)
  const book = desk.contacts.slice(0, 120)
  if (book.length === 0) return fail('no_contacts', 409)
  const { data: outletLang } = await m.db.from('press_outlets').select('id, language').eq(
    'org_id',
    m.orgId,
  )
  const langOf = new Map(((outletLang ?? []) as R[]).map((o) => [str(o.id), str(o.language)]))
  return await withModel(deps, m, ROUTES.ai, 'recommend', async (mt) => {
    const text = await oneShot(
      mt,
      mediaListPrompt(
        desk.org.name,
        story,
        book.map((c) => ({
          name: c.name,
          outlet: c.outlet,
          beat: c.beat,
          language: c.outletId ? langOf.get(c.outletId) ?? '' : '',
        })),
        lang,
      ),
      700,
      0.3,
    )
    if (text instanceof Response) return text
    const picks = parseMediaList(text, book.length)
    if (picks.length === 0) return fail('empty', 502)
    const members = picks.map((p) => ({
      contactId: book[p.index].id,
      name: book[p.index].name,
      outlet: book[p.index].outlet,
      why: p.why,
    }))
    const name = listName || story.slice(0, 80)
    const filed = await fileSuggestion(deps.admin, {
      orgId: m.orgId,
      kind: 'media_list',
      titleEn: `Media list — ${name}`,
      titleFr: `Liste de médias — ${name}`,
      payload: { listId: isUuid(listId) ? listId : null, listName: name, story, members },
      dedupeKey: isUuid(listId) ? `list:${listId}` : `new:${textDedupeKey(name)}`,
      mode: 'supersede',
    }, m)
    return json({
      members: members.map((x) => ({
        contact_id: x.contactId,
        name: x.name,
        outlet: x.outlet,
        why: x.why,
      })),
      suggestion_id: filed?.id ?? null,
    })
  })
}

export async function prepBrief(deps: Deps, m: Member, body: Body, lang: Lang): Promise<Response> {
  const subject = clip(body.subject, 1000)
  if (!subject) return fail('subject_required', 400)
  for (const k of ['contact_id', 'outlet_id']) {
    if (body[k] !== undefined && body[k] !== null && !isUuid(body[k])) return fail(`bad_${k}`, 400)
  }
  const desk = await loadDesk(m, lang)
  const contact = isUuid(body.contact_id)
    ? desk.contacts.find((c) => c.id === body.contact_id)
    : undefined
  if (isUuid(body.contact_id) && !contact) return fail('unknown_contact', 404)
  const outletId = isUuid(body.outlet_id) ? body.outlet_id : contact?.outletId ?? null
  const outlet = outletId ? desk.outlets.find((o) => o.id === outletId) : undefined
  if (isUuid(body.outlet_id) && !outlet) return fail('unknown_outlet', 404)
  return await withModel(deps, m, ROUTES.ai, 'draft', async (mt) => {
    const text = await oneShot(
      mt,
      prepBriefPrompt(desk.org.name, {
        subject,
        contact: contact?.name ?? '',
        outlet: outlet?.name ?? '',
        beat: contact?.beat ?? '',
        recent: desk.ctx.mentions.slice(0, 5).map((x) => x.title),
      }),
      2000,
    )
    if (text instanceof Response) return text
    const brief = parsePairs(text, BRIEF_FIELDS, ['title', 'body'])
    if (!brief) return fail('unparseable', 502)
    const filed = await fileSuggestion(deps.admin, {
      orgId: m.orgId,
      kind: 'brief',
      titleEn: brief.title_en,
      titleFr: brief.title_fr,
      payload: {
        kind: 'interview_prep',
        titleEn: brief.title_en,
        titleFr: brief.title_fr,
        bodyEn: brief.body_en,
        bodyFr: brief.body_fr,
        related: { contactId: contact?.id ?? null, outletId: outlet?.id ?? null, subject },
      },
      dedupeKey: `prep:${contact?.id ?? outlet?.id ?? '-'}:${textDedupeKey(subject)}`,
      mode: 'supersede',
    }, m)
    return json({ brief, suggestion_id: filed?.id ?? null })
  })
}

export async function crisisDraft(deps: Deps, m: Member, body: Body): Promise<Response> {
  const situation = clip(body.situation, 2000)
  if (!situation) return fail('situation_required', 400)
  const org = await loadOrg(m)
  return await withModel(deps, m, ROUTES.ai, 'draft', async (mt) => {
    const text = await oneShot(mt, crisisDraftPrompt(org.name, situation), 1400, 0.3)
    if (text instanceof Response) return text
    const statement = parsePairs(text, BRIEF_FIELDS, ['title', 'body'])
    if (!statement) return fail('unparseable', 502)
    const filed = await fileSuggestion(deps.admin, {
      orgId: m.orgId,
      kind: 'brief',
      titleEn: statement.title_en,
      titleFr: statement.title_fr,
      payload: {
        kind: 'crisis',
        titleEn: statement.title_en,
        titleFr: statement.title_fr,
        bodyEn: statement.body_en,
        bodyFr: statement.body_fr,
        related: { situation },
      },
      dedupeKey: `crisis:${textDedupeKey(situation)}`,
      mode: 'supersede',
    }, m)
    return json({ statement, suggestion_id: filed?.id ?? null })
  })
}

export async function summary(deps: Deps, m: Member, body: Body, lang: Lang): Promise<Response> {
  const month = clip(body.month, 40)
  if (!month) return fail('month_required', 400)
  const stats = JSON.stringify(body.stats ?? {}).slice(0, 4000)
  return await withModel(deps, m, ROUTES.ai, 'summarize', async (mt) => {
    const text = await oneShot(mt, summaryPrompt(stats, month, lang), 260)
    if (text instanceof Response) return text
    const intro = cleanDraft(text)
    return intro ? json({ intro }) : fail('empty', 502)
  })
}

export async function clusters(deps: Deps, m: Member, body: Body, lang: Lang): Promise<Response> {
  const items: ClusterItem[] = (Array.isArray(body.items) ? body.items : []).slice(0, 24)
    .map((it) => ({ title: clip((it as R)?.title, 500), source: clip((it as R)?.source, 200) }))
    .filter((it) => it.title !== '')
  if (items.length < 3) return fail('too_few_items', 400)
  return await withModel(deps, m, ROUTES.ai, 'classify', async (mt) => {
    const text = await oneShot(mt, clustersPrompt(items, lang), 240, 0.3)
    if (text instanceof Response) return text
    const out = parseClusters(text, items.length)
    return out.length > 0 ? json({ clusters: out }) : fail('unparseable', 502)
  })
}

export async function prompts(deps: Deps, m: Member, lang: Lang): Promise<Response> {
  const desk = await loadDesk(m, lang)
  const { data: tracked } = await m.db.from('press_geo_prompts').select('prompt').eq(
    'org_id',
    m.orgId,
  ).limit(200)
  const existing = ((tracked ?? []) as R[]).map((r) => str(r.prompt))
  return await withModel(deps, m, ROUTES.ai, 'recommend', async (mt) => {
    const text = await oneShot(
      mt,
      promptsPrompt(
        desk.org.name,
        desk.ctx.campaigns.map((c) => c.name).slice(0, 10),
        existing.slice(0, 30),
        lang,
      ),
      300,
    )
    if (text instanceof Response) return text
    const list = parsePromptList(text, existing)
    if (list.length === 0) return fail('empty', 502)
    const filed = await Promise.all(list.map(async (prompt) => {
      const s = await fileSuggestion(deps.admin, {
        orgId: m.orgId,
        kind: 'geo_prompt',
        titleEn: prompt,
        titleFr: prompt,
        payload: { prompt, engine: 'chatgpt', lang },
        dedupeKey: textDedupeKey(prompt),
      }, m)
      return { text: prompt, suggestion_id: s?.id ?? null }
    }))
    return json({ prompts: filed })
  })
}

/** Paste-a-link: 8 s, 512 KB (truncated, enough for <head>), 5 redirects,
    public hosts only (DESK.md, feed intake). No model, no write. */
export async function fetchMeta(deps: Deps, body: Body): Promise<Response> {
  const url = unwrapGoogleRedirect(clip(body.url, 2000))
  if (!url) return fail('invalid_url', 400)
  const got = await fetchPublic(url, {
    timeoutMs: 8_000,
    maxBytes: 512 * 1024,
    maxRedirects: 5,
    overflow: 'truncate',
    accept: 'text/html,application/xhtml+xml',
    userAgent: 'Mozilla/5.0 (compatible; DutivaPress/1.0; +https://press.dutiva.ca)',
    fetchImpl: deps.fetch,
  })
  if (!got.ok) {
    return fail(
      got.error === 'too_large' ? 'fetch_failed' : got.error,
      400,
      got.status ? { status: got.status } : {},
    )
  }
  if (got.contentType && !/text\/html|application\/xhtml/i.test(got.contentType)) {
    return fail('not_html', 400)
  }
  const meta = extractPageMeta(got.text, got.finalUrl)
  return json({
    title: meta.title,
    source: meta.source,
    published_at: meta.publishedAt,
    url: canonicalizeMentionUrl(got.finalUrl) || got.finalUrl,
  })
}
