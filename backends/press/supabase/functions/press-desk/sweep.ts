/* The sweep's two passes for one organization (DESK.md), ported from the
   portal's pr-mentions-feed (pass 0) and pr-geo-check (pass 1):

   pass 0, syncFeeds: poll the org's feeds — 10 s timeout, 1 MB body, 5
     redirects, ≤25 items a feed, public http(s) only on every hop — dedupe
     by unwrapped URL against the org's mentions and log the new ones. One
     model call per feed batch suggests a tone (`sentiment_auto`); a missing
     route, refused claim or flaky reply leaves it null and never blocks the
     insert. A failing feed warns on the run and leaves the feed row alone.

   pass 1, checkPrompts: ask the press_geo route each tracked prompt (the
     least recently checked first), classify the answer against the
     organization's name and site, write result + checked_at +
     checked_via='auto'. The machine excerpt refreshes the note only when
     the note is not a person's own (`note_source='manual'` with text); a
     failed check warns and writes nothing — never a made-up result.

   `db` is the caller's own client on the manual path (RLS holds it to the
   one organization) and the service role on the cron path. Dropped from
   the port: the coverage digest and negative-coverage emails (Press sends
   nothing). */

import { claimUsage, Metered } from '../_shared/aiUsage.ts'
import { type ResolvedRoute, resolveRoute, ROUTES } from '../_shared/aiRoute.ts'
import type { Db, Deps } from '../_shared/deps.ts'
import { dedupeFeedItems, parseFeedItems } from '../_shared/feeds.ts'
import { answerExcerpt, brandFootprint, classifyGeoAnswer } from '../_shared/geo.ts'
import { fetchPublic } from '../_shared/publicUrl.ts'
import { parseToneList, tonePrompt } from '../press-ai/prompts.ts'

export const FEED_TIMEOUT_MS = 10_000
export const FEED_MAX_BYTES = 1024 * 1024
export const MAX_ITEMS_PER_FEED = 25
export const MAX_PROMPTS_PER_SWEEP = 100
export const MAX_PROMPTS_MANUAL = 25
/* The lease and the cron request wait five minutes. Work stops early enough
   that one in-flight feed or answer cannot carry the sweep past them; what
   is left waits for the next sweep, oldest first. */
export const SWEEP_TIME_BUDGET_MS = 220_000

type R = Record<string, unknown>
const str = (v: unknown) => (typeof v === 'string' ? v : v == null ? '' : String(v))
const clipChars = (v: string, max: number) => [...v].slice(0, max).join('')

export interface Scope {
  db: Db
  orgId: string
  org: { name: string; website: string }
  /** Whose usage the pass's model calls are claimed against: the caller,
      or on the cron path the organization's first owner. */
  meterUser: string | null
  /** created_by on logged mentions: the caller, or null for the cron. */
  actor: string | null
  /** Epoch milliseconds after which no further unit of work starts. */
  deadlineMs?: number
}

export interface Warning {
  pass: 'feeds' | 'prompts'
  id?: string
  error: string
}

/** The route for a pass's model calls; null when it or its key isn't there
    (the pass then degrades, it doesn't stop). */
async function routeFor(
  deps: Deps,
  keys: readonly string[],
  warnings: Warning[],
  pass: Warning['pass'],
): Promise<ResolvedRoute | null> {
  const found = await resolveRoute(deps.admin, keys, deps.env)
  if ('error' in found) {
    warnings.push({ pass, error: found.error })
    return null
  }
  return found.route as ResolvedRoute
}

/** One claim for one model call. A pass never opens a second upstream call
    under the first call's slot: request ceilings would otherwise count a
    hundred-answer sweep as one call. */
async function claimMeter(
  deps: Deps,
  s: Scope,
  route: ResolvedRoute,
  operation: string,
  warnings: Warning[],
  pass: Warning['pass'],
): Promise<Metered | null> {
  if (!s.meterUser) {
    warnings.push({ pass, error: 'no_owner' })
    return null
  }
  const claim = await claimUsage(deps, {
    userId: s.meterUser,
    orgId: s.orgId,
    operation,
    routeKey: route.routeKey,
  })
  if (claim.kind !== 'allowed') {
    warnings.push({ pass, error: claim.kind === 'denied' ? 'usage_limited' : 'usage_unavailable' })
    return null
  }
  return new Metered(deps, claim.claimId, route, {
    userId: s.meterUser,
    orgId: s.orgId,
    operation,
  })
}

export interface FeedPass {
  feedsPolled: number
  itemsAdded: number
  warnings: Warning[]
}

export async function syncFeeds(deps: Deps, s: Scope, feedId?: string): Promise<FeedPass> {
  const warnings: Warning[] = []
  let q = s.db.from('press_feeds').select('id, url, label').eq('org_id', s.orgId)
  if (feedId) q = q.eq('id', feedId)
  else q = q.order('last_synced_at', { ascending: true, nullsFirst: true })
  const { data: feeds, error } = await q
  if (error) {
    return { feedsPolled: 0, itemsAdded: 0, warnings: [{ pass: 'feeds', error: 'read_failed' }] }
  }
  const list = (feeds ?? []) as R[]
  if (list.length === 0) return { feedsPolled: 0, itemsAdded: 0, warnings }

  const { data: existing } = await s.db.from('press_mentions').select('url, title').eq(
    'org_id',
    s.orgId,
  )
  const urls = new Set<string>()
  const linklessTitles = new Set<string>()
  for (const r of (existing ?? []) as R[]) {
    if (str(r.url) !== '') urls.add(str(r.url))
    else linklessTitles.add(str(r.title).trim().toLowerCase())
  }

  let classifyRoute: ResolvedRoute | null | undefined
  let classifyOpen = true
  let polled = 0
  let added = 0
  for (const feed of list) {
    if (s.deadlineMs !== undefined && Date.now() >= s.deadlineMs) {
      warnings.push({ pass: 'feeds', error: 'time_budget' })
      break
    }
    const got = await fetchPublic(str(feed.url), {
      timeoutMs: FEED_TIMEOUT_MS,
      maxBytes: FEED_MAX_BYTES,
      maxRedirects: 5,
      overflow: 'fail',
      accept:
        'application/rss+xml, application/atom+xml, application/xml, text/xml;q=0.9, */*;q=0.5',
      userAgent: 'DutivaPressBot/1.0 (+https://press.dutiva.ca)',
      fetchImpl: deps.fetch,
    })
    polled++
    if (!got.ok) {
      warnings.push({ pass: 'feeds', id: str(feed.id), error: got.error })
      continue
    }
    const items = parseFeedItems(got.text).slice(0, MAX_ITEMS_PER_FEED).map((item) => ({
      ...item,
      title: clipChars(item.title, 500),
      source: clipChars(item.source, 200),
    }))
    const fresh = dedupeFeedItems(items, { urls, linklessTitles })
    let tones: (string | null)[] | null = null
    if (fresh.length > 0 && classifyOpen) {
      if (classifyRoute === undefined) {
        classifyRoute = await routeFor(deps, ROUTES.ai, warnings, 'feeds')
      }
      if (!classifyRoute) {
        classifyOpen = false
      } else {
        const meter = await claimMeter(deps, s, classifyRoute, 'classify', warnings, 'feeds')
        if (!meter) {
          classifyOpen = false
        } else {
          const titles = fresh.map((i) => clipChars(i.title || i.link, 500))
          let callOk = false
          try {
            const out = await meter.call({
              messages: [{ role: 'user', content: tonePrompt(s.org.name, titles) }],
              maxTokens: Math.max(24, titles.length * 8),
              temperature: 0.2,
              timeoutMs: 30_000,
            })
            if (out.ok) {
              callOk = true
              tones = parseToneList(out.completion.text, titles.length)
            }
          } finally {
            await meter.settle(callOk)
          }
        }
      }
    }
    let landed = 0
    let failed = false
    for (const [i, item] of fresh.entries()) {
      const { error: e } = await s.db.from('press_mentions').insert({
        org_id: s.orgId,
        created_by: s.actor,
        source: clipChars(item.source || str(feed.label) || 'Feed', 200),
        title: clipChars(item.title || item.link, 500),
        url: item.link,
        sentiment: 'neutral',
        sentiment_auto: tones?.[i] ?? null,
        published_at: item.publishedAt ?? new Date().toISOString(),
      })
      if (e) {
        // A racing sync landed the same URL after the dedupe read.
        if ((e as { code?: string }).code === '23505') continue
        warnings.push({ pass: 'feeds', id: str(feed.id), error: 'insert_failed' })
        failed = true
        break
      }
      if (item.link) urls.add(item.link)
      else linklessTitles.add(item.title.trim().toLowerCase())
      landed++
    }
    added += landed
    if (!failed) {
      await s.db.from('press_feeds').update({
        last_synced_at: new Date().toISOString(),
        last_item_count: landed,
      })
        .eq('id', str(feed.id)).eq('org_id', s.orgId)
    }
  }
  return { feedsPolled: polled, itemsAdded: added, warnings }
}

export interface PromptPass {
  promptsChecked: number
  results: ({ prompt_id: string; result: string } | { prompt_id: string; error: string })[]
  warnings: Warning[]
  model: string | null
}

export async function checkPrompts(
  deps: Deps,
  s: Scope,
  limit: number,
  promptId?: string,
): Promise<PromptPass> {
  const warnings: Warning[] = []
  if (limit <= 0) return { promptsChecked: 0, results: [], warnings, model: null }
  let q = s.db.from('press_geo_prompts').select('id, prompt, note, note_source').eq(
    'org_id',
    s.orgId,
  )
  if (promptId) q = q.eq('id', promptId)
  const { data, error } = await q.order('checked_at', { ascending: true, nullsFirst: true }).limit(
    limit,
  )
  if (error) {
    return {
      promptsChecked: 0,
      results: [],
      warnings: [{ pass: 'prompts', error: 'read_failed' }],
      model: null,
    }
  }
  const prompts = (data ?? []) as R[]
  if (prompts.length === 0) return { promptsChecked: 0, results: [], warnings, model: null }

  const route = await routeFor(deps, ROUTES.geo, warnings, 'prompts')
  if (!route) return { promptsChecked: 0, results: [], warnings, model: null }
  const footprint = brandFootprint(s.org)
  const results: PromptPass['results'] = []
  let checked = 0
  for (const p of prompts) {
    if (s.deadlineMs !== undefined && Date.now() >= s.deadlineMs) {
      warnings.push({ pass: 'prompts', error: 'time_budget' })
      break
    }
    const id = str(p.id)
    const meter = await claimMeter(deps, s, route, 'classify', warnings, 'prompts')
    if (!meter) break
    // The tracked prompt goes in raw: the answer a person asking it would get.
    let callOk = false
    let out: Awaited<ReturnType<typeof meter.call>> | undefined
    try {
      out = await meter.call({
        messages: [{ role: 'user', content: str(p.prompt) }],
        maxTokens: 700,
        temperature: 0.3,
        timeoutMs: 45_000,
      })
      callOk = out.ok
    } finally {
      await meter.settle(callOk)
    }
    if (!out) {
      warnings.push({ pass: 'prompts', id, error: 'upstream' })
      results.push({ prompt_id: id, error: 'upstream' })
      continue
    }
    if (!out.ok || out.completion.text.trim() === '') {
      const err = out.ok ? 'empty_answer' : out.error
      warnings.push({ pass: 'prompts', id, error: err })
      results.push({ prompt_id: id, error: err })
      continue
    }
    const answer = out.completion.text
    const result = classifyGeoAnswer(answer, footprint)
    const check = { result, checked_at: new Date().toISOString(), checked_via: 'auto' }
    const personsNote = str(p.note_source) === 'manual' && str(p.note).trim() !== ''
    let ok = false
    if (!personsNote) {
      // Only over the note as read: a person's note written meanwhile stays.
      const { data: upd, error: e } = await s.db.from('press_geo_prompts')
        .update({ ...check, note: answerExcerpt(answer), note_source: 'auto' })
        .eq('id', id).eq('org_id', s.orgId).eq('note', str(p.note)).eq(
          'note_source',
          str(p.note_source),
        ).select('id')
      ok = !e && ((upd as unknown[] | null)?.length ?? 0) > 0
    }
    if (!ok) {
      const { error: e } = await s.db.from('press_geo_prompts').update(check).eq('id', id).eq(
        'org_id',
        s.orgId,
      )
      ok = !e
    }
    if (ok) {
      checked++
      results.push({ prompt_id: id, result })
    } else {
      warnings.push({ pass: 'prompts', id, error: 'write_failed' })
      results.push({ prompt_id: id, error: 'write_failed' })
    }
  }
  return { promptsChecked: checked, results, warnings, model: route.modelName }
}

/** One press_desk_runs row, written by the server (members can't). */
export async function recordRun(
  admin: Db,
  run: {
    orgId: string
    kind: 'feeds' | 'prompts' | 'daily'
    feedsPolled: number
    itemsAdded: number
    promptsChecked: number
    warnings: Warning[]
    startedAt: number
    attempted: number
    succeeded: number
  },
): Promise<{ id: string | null; status: 'ok' | 'partial' | 'failed' }> {
  const status = run.warnings.length === 0
    ? 'ok'
    : run.attempted > 0 && run.succeeded === 0
    ? 'failed'
    : 'partial'
  const { data } = await admin.from('press_desk_runs').insert({
    org_id: run.orgId,
    kind: run.kind,
    feeds_polled: run.feedsPolled,
    items_added: run.itemsAdded,
    prompts_checked: run.promptsChecked,
    warnings: run.warnings,
    duration_ms: Date.now() - run.startedAt,
    status,
  }).select('id').single()
  return { id: (data as { id?: string } | null)?.id ?? null, status }
}
