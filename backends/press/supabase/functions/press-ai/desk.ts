/* What press-ai reads of the desk, and the metered model call every op
   goes through. Every read here runs on the member's own client (RLS) and
   filters on the request's org_id too; nothing crosses organizations. */

import type { Member } from '../_shared/auth.ts'
import { claimUsage, limitBody, Metered, type Policy } from '../_shared/aiUsage.ts'
import { resolveRoute } from '../_shared/aiRoute.ts'
import type { Deps } from '../_shared/deps.ts'
import { fail, type Lang } from '../_shared/http.ts'
import type { DeskContext } from './grammar.ts'

const CAP = 15

export interface Named {
  id: string
  name: string
}

export interface Desk {
  ctx: DeskContext
  org: { name: string; website: string }
  campaigns: Named[]
  contacts: (Named & { outletId: string | null; email: string; beat: string; outlet: string })[]
  outlets: Named[]
  content: (Named & { status: string; scheduledFor: string | null })[]
  releases: (Named & { slug: string; titleEn: string; state: string; newsroomState: string })[]
}

type R = Record<string, unknown>
const str = (v: unknown) => (typeof v === 'string' ? v : v == null ? '' : String(v))
const pick = (
  lang: Lang,
  en: unknown,
  fr: unknown,
) => (lang === 'fr' ? str(fr) || str(en) : str(en) || str(fr))

export async function loadOrg(m: Member): Promise<{ name: string; website: string }> {
  const { data } = await m.db.from('press_orgs').select('name, website').eq('id', m.orgId)
    .maybeSingle()
  const row = (data ?? {}) as R
  return { name: str(row.name) || 'the organization', website: str(row.website) }
}

export async function loadDesk(m: Member, lang: Lang): Promise<Desk> {
  const q = (table: string, cols: string, limit = CAP) =>
    m.db.from(table).select(cols).eq('org_id', m.orgId).order('created_at', { ascending: false })
      .limit(limit)
  const [
    org,
    campaigns,
    content,
    releases,
    contacts,
    outlets,
    lists,
    pitches,
    keywords,
    mentions,
    prompts,
    feeds,
    connections,
    memories,
  ] = await Promise.all([
    loadOrg(m),
    q('press_campaigns', 'id, name, status, channel, ends_on', 50),
    q('press_content_items', 'id, title_en, title_fr, status, scheduled_for', 50),
    q('press_releases', 'id, slug, title_en, title_fr, state, newsroom_state', 50),
    q('press_media_contacts', 'id, name, beat, email, outlet_id', 200),
    q('press_outlets', 'id, name, kind, language', 200),
    q('press_lists', 'id, name'),
    q('press_pitches', 'id, subject_en, subject_fr, status, contact_id'),
    q('press_keywords', 'keyword, position'),
    q('press_mentions', 'title, source, sentiment, url'),
    q('press_geo_prompts', 'prompt, result, checked_via'),
    m.db.from('press_feeds').select('id', { count: 'exact', head: true }).eq('org_id', m.orgId),
    m.db.from('press_connections').select('provider, status').eq('org_id', m.orgId),
    m.db.from('press_memories').select('text_en, text_fr').eq('org_id', m.orgId).eq(
      'user_id',
      m.userId,
    )
      .order('created_at', { ascending: false }).limit(20),
  ])
  const rows = (r: { data: unknown }) => ((r.data ?? []) as R[])
  const outletRows = rows(outlets)
  const outletName = new Map(outletRows.map((o) => [str(o.id), str(o.name)]))
  const contactRows = rows(contacts).map((c) => ({
    id: str(c.id),
    name: str(c.name),
    outletId: c.outlet_id ? str(c.outlet_id) : null,
    outlet: c.outlet_id ? outletName.get(str(c.outlet_id)) ?? '' : '',
    email: str(c.email),
    beat: str(c.beat),
  }))
  const contactName = new Map(contactRows.map((c) => [c.id, c.name]))
  const contentRows = rows(content).map((c) => ({
    id: str(c.id),
    name: pick(lang, c.title_en, c.title_fr),
    status: str(c.status),
    scheduledFor: c.scheduled_for ? str(c.scheduled_for) : null,
  }))
  const releaseRows = rows(releases).map((r) => ({
    id: str(r.id),
    name: pick(lang, r.title_en, r.title_fr) || str(r.slug),
    slug: str(r.slug),
    titleEn: str(r.title_en),
    state: str(r.state),
    newsroomState: str(r.newsroom_state),
  }))
  const campaignRows = rows(campaigns)
  const ctx: DeskContext = {
    orgName: org.name,
    campaigns: campaignRows.slice(0, CAP).map((c) => ({
      name: str(c.name),
      status: str(c.status),
      channel: str(c.channel),
      endsOn: c.ends_on ? str(c.ends_on) : null,
    })),
    content: contentRows.slice(0, CAP).map((c) => ({
      title: c.name,
      status: c.status,
      scheduledFor: c.scheduledFor,
    })),
    releases: releaseRows.slice(0, CAP).map((r) => ({ title: r.name, state: r.state })),
    // Emails stay out of the model's context: it never needs them.
    contacts: contactRows.slice(0, CAP).map((c) => ({
      name: c.name,
      outlet: c.outlet,
      beat: c.beat,
    })),
    outlets: outletRows.slice(0, CAP).map((o) => ({
      name: str(o.name),
      kind: str(o.kind),
      language: str(o.language),
    })),
    lists: rows(lists).map((l) => ({ name: str(l.name) })),
    pitches: rows(pitches).map((p) => ({
      subject: pick(lang, p.subject_en, p.subject_fr),
      status: str(p.status),
      contact: p.contact_id ? contactName.get(str(p.contact_id)) ?? '' : '',
    })),
    keywords: rows(keywords).map((k) => ({
      keyword: str(k.keyword),
      position: typeof k.position === 'number' ? k.position : null,
    })),
    mentions: rows(mentions).map((x) => ({
      title: str(x.title),
      source: str(x.source),
      sentiment: str(x.sentiment) || 'neutral',
      url: x.url ? str(x.url) : null,
    })),
    geoPrompts: rows(prompts).map((g) => ({
      prompt: str(g.prompt),
      result: str(g.result) || 'unchecked',
      checkedVia: str(g.checked_via) || 'manual',
    })),
    feeds: (feeds as { count?: number | null }).count ?? 0,
    connections: rows(connections).map((c) => ({
      provider: str(c.provider),
      status: str(c.status),
    })),
    memories: rows(memories).map((x) => pick(lang, x.text_en, x.text_fr)).filter((t) => t !== ''),
  }
  return {
    ctx,
    org,
    campaigns: campaignRows.map((c) => ({ id: str(c.id), name: str(c.name) })),
    contacts: contactRows,
    outlets: outletRows.map((o) => ({ id: str(o.id), name: str(o.name) })),
    content: contentRows,
    releases: releaseRows,
  }
}

/** Resolve the route, claim the slot, run, settle. A Response is a
    refusal to send back as-is. */
export async function withModel<T>(
  deps: Deps,
  m: Member,
  routeKeys: readonly string[],
  operation: string,
  run: (mt: Metered) => Promise<T | Response>,
  policy?: Policy,
): Promise<T | Response> {
  const found = await resolveRoute(deps.admin, routeKeys, deps.env)
  if ('error' in found) return fail(found.error, found.error === 'route_lookup' ? 500 : 503)
  const claim = await claimUsage(deps, {
    userId: m.userId,
    orgId: m.orgId,
    operation,
    routeKey: found.route.routeKey,
    policy,
  })
  if (claim.kind === 'denied') {
    return new Response(JSON.stringify(limitBody(claim)), {
      status: 429,
      headers: { 'Content-Type': 'application/json' },
    })
  }
  if (claim.kind === 'unavailable') return fail('usage_unavailable', 503)
  const mt = new Metered(deps, claim.claimId, found.route, {
    userId: m.userId,
    orgId: m.orgId,
    operation,
  })
  let ok = false
  try {
    const out = await run(mt)
    ok = out instanceof Response ? out.status < 400 : true
    return out
  } catch {
    return fail('upstream', 502)
  } finally {
    await mt.settle(ok)
  }
}

/** One user-prompt completion → its text, or a 502. */
export async function oneShot(
  mt: Metered,
  prompt: string,
  maxTokens: number,
  temperature = 0.4,
): Promise<string | Response> {
  const out = await mt.call({
    messages: [{ role: 'user', content: prompt }],
    maxTokens,
    temperature,
  })
  if (!out.ok) return fail(out.error, 502)
  return out.completion.text
}
