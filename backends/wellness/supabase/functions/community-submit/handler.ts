/**
 * community-submit — every member write that enters the moderation
 * pipeline. Auth: member bearer.
 *
 * Actions:
 *   create_handle { handle, adult }       — screened; active or rejected
 *   post { spaceId, parentId?, body, lang? } — the stage-1 screen +
 *     tier gate + inline judge; returns final status + member reason
 *   edit_post { postId, body }          — own post; re-screened through
 *     the same pipeline
 *   share_checkin { mood, line?, lang? } — today's row; same crisis
 *     check, judge and fail-closed status machine as a post
 *   appeal { postId, note? }            — own rejected/removed/hidden
 *     post → appeal queue item
 *
 * Status machine lives here, never in the client. Member reads (spaces,
 * memberships, posts, reports) go through RLS directly.
 */
import { readJsonObjectAtMost } from '../_shared/httpBody.ts'
import { createClient, type SupabaseClient } from 'npm:@supabase/supabase-js@2'
import {
  LIMITS, screen, screenHandle, detectLang,
  type Tier,
} from '../_shared/communityRules.ts'
import { mergeThresholds, POLICY_VERSION, verdictAction } from '../_shared/policy.ts'
import { judgeText } from '../_shared/judge.ts'
import { enqueue, judgeCheckin, judgeNote, judgePost, logEvent, reasonText, crisisHeld } from '../_shared/moderate.ts'

const ADULT_DECLARATION_VERSION = '2026-12-10'

const SUPABASE_URL = Deno.env.get('SUPABASE_URL')!
const SUPABASE_ANON_KEY = Deno.env.get('SUPABASE_ANON_KEY')!
const SUPABASE_SERVICE_ROLE_KEY = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!

const CORS = {
  'access-control-allow-origin': '*',
  'access-control-allow-headers': 'authorization, x-client-info, apikey, content-type',
}
const json = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), {
    status,
    headers: { ...CORS, 'content-type': 'application/json' },
  })

type Db = SupabaseClient

/** Trust-tier helpers — a missing row means 'new'. */
async function getStanding(db: Db, userId: string) {
  const { data } = await db
    .from('member_standing')
    .select('tier, suspended, muted_until, published_count')
    .eq('user_id', userId)
    .maybeSingle()
  if (data) return data
  await db.from('member_standing').insert({ user_id: userId })
  return { tier: 'new' as Tier, suspended: false, muted_until: null, published_count: 0 }
}

/** Auto-promote: enough published posts + enough tenure → established. */
async function maybePromote(
  db: Db,
  userId: string,
  standing: { tier: string; published_count: number },
  memberSince: string,
  t: { promoteAfterCount: number; promoteAfterDays: number },
) {
  if (standing.tier !== 'new') return
  const days = (Date.now() - new Date(memberSince).getTime()) / 86400000
  if (standing.published_count >= t.promoteAfterCount && days >= t.promoteAfterDays) {
    await db
      .from('member_standing')
      .update({ tier: 'established', updated_at: new Date().toISOString() })
      .eq('user_id', userId)
  }
}

async function sha256(text: string): Promise<string> {
  const buf = await crypto.subtle.digest('SHA-256', new TextEncoder().encode(text))
  return [...new Uint8Array(buf)].map((b) => b.toString(16).padStart(2, '0')).join('')
}

/** Hard outer transport bound for one community moderation request. Legitimate
    bodies carry short member/staff text, ids and small routing fields; media
    bytes use storage, not this JSON envelope. This is an edge-memory
    ceiling, not an input policy. */
export const COMMUNITY_SUBMIT_REQUEST_LIMIT = 64 * 1024

export async function communitySubmitHandler(req: Request): Promise<Response> {
  if (req.method === 'OPTIONS') return new Response('ok', { headers: CORS })
  if (req.method !== 'POST') return json({ error: 'method not allowed' }, 405)

  const body = await readJsonObjectAtMost(req, COMMUNITY_SUBMIT_REQUEST_LIMIT)
  if (body === null) return json({ error: 'request_too_large' }, 413)

  const authHeader = req.headers.get('authorization')
  if (!authHeader) return json({ error: 'unauthorized' }, 401)
  // Explicit JWT — the global-headers authorization override breaks
  // GoTrue validation under current supabase-js@2 (verified live).
  const anon = createClient(SUPABASE_URL, SUPABASE_ANON_KEY)
  const { data: userData } = await anon.auth.getUser(
    authHeader.replace(/^Bearer\s+/i, ''),
  )
  const user = userData.user
  if (!user) return json({ error: 'unauthorized' }, 401)

  const db = createClient(SUPABASE_URL, SUPABASE_SERVICE_ROLE_KEY)
  const { data: member } = await db
    .from('portal_members')
    .select('user_id, created_at')
    .eq('user_id', user.id)
    .maybeSingle()
  if (!member) return json({ error: 'not a member' }, 403)

  const action = String(body.action ?? '')

  const { data: policyRow } = await db
    .from('moderation_policies')
    .select('version, thresholds')
    .eq('active', true)
    .order('version', { ascending: false })
    .limit(1)
    .maybeSingle()
  const thresholds = mergeThresholds(policyRow?.thresholds)
  const policyVersion = policyRow?.version ?? POLICY_VERSION

  /* ── create_handle ─────────────────────────────────────────────── */
  if (action === 'create_handle') {
    if (body.adult !== true) return json({ error: 'adult_required' }, 403)
    const handle = String(body.handle ?? '').trim()
    const verdict = screenHandle(handle)
    if (!verdict.ok) return json({ error: 'handle_invalid', reason: verdict.reason }, 422)

    const { data: existing } = await db
      .from('community_handles')
      .select('id, handle, status, accepted_adult_declaration')
      .eq('user_id', user.id)
      .maybeSingle()
    if (existing) {
      // The first adult gate predates some beta handles. Such a handle is
      // read back as adult_required; entering the same name again here is
      // the member's declaration, not a new identity. A different name is
      // not a rename path.
      if (
        existing.status !== 'active' ||
        String(existing.handle).toLowerCase() !== handle.toLowerCase()
      ) {
        return json({ error: 'handle_taken' }, 409)
      }
      // Once written the declaration is evidence; entering the same
      // handle again must not move its time. Only a beta handle that
      // predates the gate takes the declaration here.
      if (existing.accepted_adult_declaration) return json({ ok: true, handle: existing.handle })
      const { error: updateError } = await db
        .from('community_handles')
        .update({
          accepted_policy: policyVersion,
          accepted_adult_declaration: true,
          adult_declaration_at: new Date().toISOString(),
          adult_declaration_version: ADULT_DECLARATION_VERSION,
        })
        .eq('id', existing.id)
      if (updateError) return json({ error: 'handle_failed', message: updateError.message }, 500)
      return json({ ok: true, handle: existing.handle })
    }

    const { error } = await db.from('community_handles').insert({
      user_id: user.id,
      handle,
      status: 'active',
      accepted_policy: policyVersion,
      accepted_adult_declaration: true,
      adult_declaration_at: new Date().toISOString(),
      adult_declaration_version: ADULT_DECLARATION_VERSION,
    })
    if (error) {
      if (error.code === '23505') return json({ error: 'handle_taken' }, 409)
      return json({ error: 'handle_failed', message: error.message }, 500)
    }
    await logEvent(db, {
      subjectType: 'handle', subjectId: user.id, stage: 'submit',
      actor: 'rule', action: 'publish', rationale: 'handle created',
    })
    return json({ ok: true, handle })
  }

  const { data: handleRow } = await db
    .from('community_handles')
    .select('id, handle, status, accepted_adult_declaration')
    .eq('user_id', user.id)
    .maybeSingle()
  if (!handleRow || handleRow.status !== 'active') {
    return json({ error: 'no_handle' }, 403)
  }
  if (handleRow.accepted_adult_declaration !== true) {
    return json({ error: 'adult_required' }, 403)
  }

  /* ── set_about — the profile's one line, moderated like a post. ── */
  if (action === 'set_about') {
    const about = String(body.about ?? '').trim()
    if (about.length > 140) return json({ error: 'bad_length' }, 422)

    // Clearing the line is the member's own edit, not submitted words.
    if (!about) {
      const { error } = await db
        .from('community_handles')
        .update({ about: '', about_status: 'none' })
        .eq('user_id', user.id)
      if (error) return json({ error: 'about_failed', message: error.message }, 500)
      return json({ status: 'published' })
    }

    const first = screen(about, { tier: 'new' })
    const lang = detectLang(about)
    const firstReason = first.category ? reasonText(first.category, lang) : null
    if (first.action === 'crisis' || first.harmOthers) {
      const { error } = await db
        .from('community_handles')
        .update({ about, about_status: 'held' })
        .eq('user_id', user.id)
      if (error) return json({ error: 'about_failed', message: error.message }, 500)
      await logEvent(db, {
        subjectType: 'handle', subjectId: user.id, stage: 'submit', actor: 'rule',
        action: 'crisis_route', category: first.category, severity: first.severity,
      })
      await enqueue(db, { subjectId: user.id, kind: 'crisis', severity: 's1', subjectType: 'handle' })
      return json({ status: 'held', crisis: true, reason: firstReason })
    }
    if (first.action === 'reject') {
      const { error } = await db
        .from('community_handles')
        .update({ about, about_status: 'rejected' })
        .eq('user_id', user.id)
      if (error) return json({ error: 'about_failed', message: error.message }, 500)
      await logEvent(db, {
        subjectType: 'handle', subjectId: user.id, stage: 'submit', actor: 'rule',
        action: 'reject', category: first.category, severity: first.severity,
      })
      return json({ status: 'rejected', reason: firstReason })
    }

    const verdict = await judgeText(db, about, '')
    let status: 'held' | 'published' | 'rejected'
    let reason: string | null = null
    let crisis = false
    if (!verdict) {
      status = 'held'
      await logEvent(db, {
        subjectType: 'handle', subjectId: user.id, stage: 'judge', actor: 'system',
        action: 'hold', rationale: 'judge unavailable — fail-closed to queue',
      })
    } else if (verdict.category === 'crisis') {
      status = 'held'
      crisis = true
      reason = reasonText('crisis', lang)
      await logEvent(db, {
        subjectType: 'handle', subjectId: user.id, stage: 'judge', actor: 'judge',
        action: 'crisis_route', category: 'crisis', severity: 's1',
        confidence: verdict.confidence, rationale: verdict.rationale, model: verdict.model,
      })
    } else {
      const actioned = verdictAction(verdict)
      status = actioned === 'publish' ? 'published' : actioned === 'remove' ? 'rejected' : 'held'
      reason = verdict.category === 'clean' ? null : reasonText(verdict.category, lang)
      await logEvent(db, {
        subjectType: 'handle', subjectId: user.id, stage: 'judge', actor: 'judge',
        action: status === 'published' ? 'publish' : status === 'held' ? 'hold' : 'reject',
        category: verdict.category === 'clean' ? undefined : verdict.category,
        severity: verdict.category === 'clean' ? undefined : verdict.severity,
        confidence: verdict.confidence, rationale: verdict.rationale, model: verdict.model,
      })
    }

    const { error } = await db
      .from('community_handles')
      .update({ about, about_status: status })
      .eq('user_id', user.id)
    if (error) return json({ error: 'about_failed', message: error.message }, 500)
    if (status === 'held') {
      await enqueue(db, {
        subjectId: user.id,
        kind: crisis ? 'crisis' : 'held',
        severity: crisis ? 's1' : 's2',
        subjectType: 'handle',
      })
    }
    return json({ status, crisis, reason })
  }

  /* ── media — an attached image must be the member's own upload in
   *  member/<uid>/. Any content carrying it lands held regardless of
   *  the text verdict: the judge reads words; a person looks at
   *  pictures (DECISIONS B4 — founder pre-review, always). ── */
  const mediaPath = String(body.mediaPath ?? '')
  let media: string | null = null
  if (mediaPath) {
    const parts = mediaPath.split('/')
    if (
      parts.length !== 3 || parts[0] !== 'member' || parts[1] !== user.id ||
      parts[2].includes('..')
    ) {
      return json({ error: 'bad_media' }, 422)
    }
    const { data: objs } = await db.storage
      .from('community-media')
      .list(`member/${user.id}`, { search: parts[2], limit: 1 })
    if (!(objs ?? []).some((o) => o.name === parts[2])) {
      return json({ error: 'bad_media' }, 422)
    }
    media = mediaPath
  }
  const mediaReason = (lang: 'en' | 'fr') =>
    lang === 'fr'
      ? 'Retenu — une personne regarde l’image d’abord.'
      : 'Held — a person looks at the image first.'

  /* ── share_checkin — today's row, through the same safety lane ───── */
  if (action === 'share_checkin') {
    const mood = String(body.mood ?? '').trim()
    const line = String(body.line ?? '').trim()
    if (mood.length < 1 || mood.length > 40 || line.length > 280) {
      return json({ error: 'bad_length' }, 422)
    }
    const standing = await getStanding(db, user.id)
    if (standing.suspended) return json({ error: 'suspended' }, 403)
    if (standing.muted_until && new Date(standing.muted_until) > new Date()) {
      return json({ error: 'muted', until: standing.muted_until }, 403)
    }
    const text = [mood, line].filter(Boolean).join('\n')
    const verdict = screen(text, { tier: standing.tier as Tier })
    const lang = body.lang === 'fr' ? 'fr' : detectLang(text)
    const reason = verdict.category ? reasonText(verdict.category, lang) : null
    const base = {
      user_id: user.id,
      handle_text: handleRow.handle,
      mood,
      line: line || null,
      lang,
    }

    if (verdict.action === 'crisis' || verdict.harmOthers) {
      const { data: checkin } = await db
        .from('community_checkins')
        .insert({ ...base, status: 'held', status_reason: reason })
        .select('id')
        .single()
      await logEvent(db, {
        subjectType: 'checkin', subjectId: checkin!.id, stage: 'submit',
        actor: 'rule', action: 'crisis_route', category: 'crisis', severity: 's1',
      })
      await enqueue(db, { subjectId: checkin!.id, kind: 'crisis', severity: 's1', subjectType: 'checkin' })
      return json({ status: 'held', checkinId: checkin!.id, crisis: verdict.action === 'crisis' })
    }
    if (verdict.action === 'reject') {
      const { data: checkin } = await db
        .from('community_checkins')
        .insert({ ...base, status: 'rejected', status_reason: reason })
        .select('id')
        .single()
      await logEvent(db, {
        subjectType: 'checkin', subjectId: checkin!.id, stage: 'submit',
        actor: 'rule', action: 'reject', category: verdict.category, severity: verdict.severity,
      })
      return json({ status: 'rejected', checkinId: checkin!.id, reason })
    }

    const needsJudge = verdict.action === 'hold' || standing.tier !== 'established'
    const { data: checkin } = await db
      .from('community_checkins')
      .insert({
        ...base,
        status: needsJudge ? 'held' : 'published',
        status_reason: verdict.action === 'hold' ? reason : null,
        ...(needsJudge ? {} : { published_at: new Date().toISOString() }),
      })
      .select('id, mood, line, lang, status')
      .single()
    await logEvent(db, {
      subjectType: 'checkin', subjectId: checkin!.id, stage: 'submit',
      actor: 'rule', action: needsJudge ? 'hold' : 'publish',
      category: verdict.category, severity: verdict.severity,
    })
    await judgeCheckin(db, checkin!)
    const { data: fresh } = await db
      .from('community_checkins')
      .select('status, status_reason')
      .eq('id', checkin!.id)
      .single()
    return json({ status: fresh?.status ?? 'held', checkinId: checkin!.id, reason: fresh?.status_reason })
  }

  /* ── post ──────────────────────────────────────────────────────── */
  if (action === 'post' || action === 'edit_post') {
    const text = String(body.body ?? '').trim()
    if (text.length > LIMITS.bodyMax || (!media && text.length < LIMITS.bodyMin)) {
      return json({ error: 'bad_length' }, 422)
    }
    const standing = await getStanding(db, user.id)
    if (standing.suspended) return json({ error: 'suspended' }, 403)
    if (standing.muted_until && new Date(standing.muted_until) > new Date()) {
      return json({ error: 'muted', until: standing.muted_until }, 403)
    }
    await maybePromote(db, user.id, standing, member.created_at, thresholds)

    let spaceId = ''
    let parentId: string | null = null
    let parentAudience = 'square'
    let audienceOwnerId = user.id
    let editing: { id: string; space_id: string; status: string } | null = null
    const since = new Date(Date.now() - 86400000).toISOString()

    if (action === 'edit_post') {
      const postId = String(body.postId ?? '')
      const { data: post } = await db
        .from('community_posts')
        .select('id, space_id, status')
        .eq('id', postId)
        .eq('author_id', user.id)
        .maybeSingle()
      if (!post) return json({ error: 'not_found' }, 404)
      // A live published post is edited; an expired hold may be edited
      // and resubmitted, as its own copy says. A verdict or a post still
      // waiting goes through appeal; a crisis hold is the founder's to
      // resolve, never reopened by an edit.
      if (!['published', 'expired'].includes(post.status) || (await crisisHeld(db, post.id))) {
        return json({ error: 'not_editable' }, 409)
      }
      editing = post
      spaceId = post.space_id
    } else {
      spaceId = String(body.spaceId ?? '')
      parentId = body.parentId ? String(body.parentId) : null
      const { data: space } = await db
        .from('community_spaces')
        .select('id, is_public')
        .eq('id', spaceId)
        .eq('active', true)
        .maybeSingle()
      if (!space) return json({ error: 'no_space' }, 404)
      // Public spaces are open to every member — no join step.
      if (!space.is_public) {
        const { data: membership } = await db
          .from('community_space_members')
          .select('space_id')
          .eq('space_id', spaceId)
          .eq('member_id', user.id)
          .maybeSingle()
        if (!membership) return json({ error: 'not_joined' }, 403)
      }

      if (parentId) {
        const { data: parent } = await db
          .from('community_posts')
          .select('id, space_id, parent_id, status, audience, author_id')
          .eq('id', parentId)
          .maybeSingle()
        // Flat threads only — replies attach to top-level posts.
        if (!parent || parent.space_id !== spaceId || parent.parent_id !== null || parent.status !== 'published') {
          return json({ error: 'bad_parent' }, 422)
        }
        // The write side of the same boundary as post RLS: a member may
        // not reply into a thread their reads cannot reach. Service-role
        // access means nothing here is filtered implicitly.
        const { data: blocks } = await db
          .from('community_note_blocks')
          .select('id')
          .or(
            `and(blocker_id.eq.${user.id},blocked_id.eq.${parent.author_id}),` +
              `and(blocker_id.eq.${parent.author_id},blocked_id.eq.${user.id})`,
          )
          .limit(1)
        if ((blocks ?? []).length > 0) return json({ error: 'bad_parent' }, 422)
        if (parent.audience === 'followers' && parent.author_id !== user.id) {
          const { data: follow } = await db
            .from('community_follows')
            .select('id')
            .eq('follower_id', user.id)
            .eq('target_kind', 'member')
            .eq('target_user', parent.author_id)
            .maybeSingle()
          if (!follow) return json({ error: 'bad_parent' }, 422)
        }
        // A reply inherits its thread socially: the root author's audience,
        // not a fresh audience chosen by the reply's author.
        parentAudience = parent.audience === 'followers' ? 'followers' : 'square'
        audienceOwnerId = parent.author_id
      }

      // Rate limit — rolling 24h, tier-banded.
      const { count } = await db
        .from('community_posts')
        .select('id', { count: 'exact', head: true })
        .eq('author_id', user.id)
        .is('parent_id', null)
        .gte('created_at', since)
      if ((count ?? 0) >= thresholds.postsPerDay[standing.tier as Tier]) {
        return json({ error: 'rate_limited' }, 429)
      }
    }

    // The stage-1 screen — identical rules to the client lint.
    const verdict = screen(text, { tier: standing.tier as Tier })
    const lang = detectLang(text)
    const hash = await sha256(text.toLowerCase().replace(/\s+/g, ' ').trim())
    const reason = verdict.category ? reasonText(verdict.category, lang) : null

    // Exact-repost check — same body recently → integrity hold.
    const { data: dupes } = await db
      .from('community_posts')
      .select('id')
      .eq('author_id', user.id)
      .eq('content_hash', hash)
      .gte('created_at', since)
      .neq('status', 'rejected')
      // An edit is not a repost of the post being edited; excluding it is
      // what lets an expired hold be resubmitted unchanged, as its copy says.
      .neq('id', editing?.id ?? '00000000-0000-0000-0000-000000000000')
      .limit(1)
    const isDupe = (dupes ?? []).length > 0

    const audience = parentId
      ? parentAudience
      : action === 'post' && String(body.audience ?? '') === 'followers'
        ? 'followers'
        : 'square'
    const milestoneOn = String(body.milestoneOn ?? '').trim()
    const requestedKind = String(body.kind ?? '')
    const milestone = action === 'post' && requestedKind === 'milestone' && !parentId
    if (requestedKind && requestedKind !== 'milestone') {
      return json({ error: 'bad_kind' }, 422)
    }
    if (requestedKind === 'milestone' && (!milestone || !/^\d{4}-\d{2}-\d{2}$/.test(milestoneOn))) {
      return json({ error: 'bad_milestone' }, 422)
    }

    const basePost = {
      space_id: spaceId,
      audience,
      audience_owner_id: audienceOwnerId,
      author_id: user.id,
      handle_text: handleRow.handle,
      body: text,
      lang,
      content_hash: hash,
      policy_version: policyVersion,
      // Provenance hint for the founder's digest — record-share posts only.
      ...(parentId === null && body.source === 'record_share'
        ? { source: 'record_share' }
        : {}),
      ...(media ? { media_path: media } : {}),
      ...(milestone ? { kind: 'milestone', milestone_on: milestoneOn } : {}),
    }

    if (action === 'edit_post' && editing) {
      // An edit is a new submission of the same post: same crisis lane,
      // same judge, same tier timing. It used to publish on a clean regex
      // pass alone — a removed post reworded slightly went live unjudged.
      const now = new Date().toISOString()
      const patchBody = { body: text, lang, content_hash: hash, edited_at: now }
      if (verdict.action === 'crisis' || verdict.harmOthers) {
        await db
          .from('community_posts')
          .update({ ...patchBody, status: 'held', status_reason: reason })
          .eq('id', editing.id)
        await logEvent(db, {
          subjectType: 'post', subjectId: editing.id, stage: 'submit',
          actor: 'rule', action: 'crisis_route',
          category: 'crisis', severity: 's1',
        })
        await enqueue(db, { subjectId: editing.id, kind: 'crisis', severity: 's1' })
        return json({ status: 'held', postId: editing.id, crisis: verdict.action === 'crisis' })
      }
      if (verdict.action === 'reject') {
        await db
          .from('community_posts')
          .update({ ...patchBody, status: 'rejected', status_reason: reason, resolved_by: 'rule', resolved_at: now })
          .eq('id', editing.id)
        await logEvent(db, {
          subjectType: 'post', subjectId: editing.id, stage: 'submit',
          actor: 'rule', action: 'reject', category: verdict.category, severity: verdict.severity,
        })
        return json({ status: 'rejected', postId: editing.id, reason })
      }
      const needsJudge = verdict.action === 'hold' || standing.tier !== 'established'
      const next = needsJudge ? 'held' : 'published'
      await db
        .from('community_posts')
        .update({
          ...patchBody,
          status: next,
          status_reason: verdict.action === 'hold' ? reason : null,
          ...(next === 'published' ? { published_at: now } : {}),
        })
        .eq('id', editing.id)
      await logEvent(db, {
        subjectType: 'post', subjectId: editing.id, stage: 'submit',
        actor: 'rule', action: needsJudge ? 'hold' : 'publish',
        category: verdict.category, severity: verdict.severity,
      })
      const { data: p } = await db
        .from('community_posts')
        .select('id, parent_id, body, lang, status')
        .eq('id', editing.id)
        .single()
      await judgePost(db, p!)
      const { data: fresh } = await db
        .from('community_posts')
        .select('status, status_reason')
        .eq('id', editing.id)
        .single()
      return json({ status: fresh?.status ?? 'held', postId: editing.id, reason: fresh?.status_reason })
    }

    // ── New post path ──
    if (verdict.action === 'crisis' || verdict.harmOthers) {
      const { data: post } = await db
        .from('community_posts')
        .insert({ ...basePost, parent_id: parentId, status: 'held', status_reason: reason })
        .select('id')
        .single()
      await logEvent(db, {
        subjectType: 'post', subjectId: post!.id, stage: 'submit',
        actor: 'rule', action: 'crisis_route',
        category: 'crisis', severity: 's1',
      })
      await enqueue(db, { subjectId: post!.id, kind: 'crisis', severity: 's1' })
      // harmOthers → held + urgent queue but NO supportive-card flag.
      return json({ status: 'held', postId: post!.id, crisis: verdict.action === 'crisis' })
    }

    if (verdict.action === 'reject' || isDupe) {
      const cat = isDupe ? 'integrity' : verdict.category
      const rsn = reasonText(cat ?? 'integrity', lang)
      const { data: post } = await db
        .from('community_posts')
        .insert({ ...basePost, parent_id: parentId, status: 'rejected', status_reason: rsn, resolved_by: 'rule', resolved_at: new Date().toISOString() })
        .select('id')
        .single()
      await logEvent(db, {
        subjectType: 'post', subjectId: post!.id, stage: 'submit',
        actor: 'rule', action: 'reject', category: cat, severity: 's3',
      })
      return json({ status: 'rejected', postId: post!.id, reason: rsn })
    }

    // publish-or-hold: the tier decides the timing, not the net.
    const needsJudge =
      verdict.action === 'hold' || standing.tier !== 'established'
    const initial = needsJudge ? 'held' : 'published'
    const { data: post } = await db
      .from('community_posts')
      .insert({
        ...basePost,
        parent_id: parentId,
        status: initial,
        status_reason: verdict.action === 'hold' ? reason : null,
        ...(initial === 'published'
          ? { published_at: new Date().toISOString() }
          : {}),
      })
      .select('id, parent_id, body, lang, status')
      .single()
    await logEvent(db, {
      subjectType: 'post', subjectId: post!.id, stage: 'submit',
      actor: 'rule', action: needsJudge ? 'hold' : 'publish',
      category: verdict.category, severity: verdict.severity,
    })

    const judged = await judgePost(db, post!)
    if (judged === 'published') {
      await db
        .from('member_standing')
        .update({ published_count: standing.published_count + 1, updated_at: new Date().toISOString() })
        .eq('user_id', user.id)
    }
    const { data: fresh } = await db
      .from('community_posts')
      .select('status, status_reason')
      .eq('id', post!.id)
      .single()
    // Media overrides the text verdict — publish or hold, the image
    // waits for a person either way. Rejected/crisis stayed earlier.
    if (media && (fresh?.status === 'published' || fresh?.status === 'held')) {
      if (fresh.status === 'published') {
        await db
          .from('community_posts')
          .update({ status: 'held', status_reason: mediaReason(lang) })
          .eq('id', post!.id)
      }
      await enqueue(db, { subjectId: post!.id, kind: 'held', severity: 's2' })
      await logEvent(db, {
        subjectType: 'post', subjectId: post!.id, stage: 'submit',
        actor: 'rule', action: 'media_hold',
        rationale: 'media attached — founder review before publish',
      })
      return json({ status: 'held', postId: post!.id, reason: mediaReason(lang) })
    }
    return json({ status: fresh?.status ?? 'held', postId: post!.id, reason: fresh?.status_reason })
  }

  /* ── note_request — screened cold contact, consent-gated ────────── */
  if (action === 'note_request') {
    let recipientId = String(body.recipientId ?? '')
    const recipientHandle = String(body.recipientHandle ?? '').trim()
    const text = String(body.body ?? '').trim()
    if (!recipientId && recipientHandle) {
      const { data: named } = await db
        .from('community_handles')
        .select('user_id')
        .ilike('handle', recipientHandle.replace(/[%_\\]/g, (m) => '\\' + m))
        .eq('status', 'active')
        .maybeSingle()
      recipientId = String(named?.user_id ?? '')
    }
    if (!recipientId) return json({ error: 'no_recipient' }, 404)
    if (recipientId === user.id) return json({ error: 'self_note' }, 422)
    if (text.length > LIMITS.bodyMax || (!media && text.length < LIMITS.bodyMin)) {
      return json({ error: 'bad_length' }, 422)
    }
    const standing = await getStanding(db, user.id)
    if (standing.suspended) return json({ error: 'suspended' }, 403)
    if (standing.muted_until && new Date(standing.muted_until) > new Date()) {
      return json({ error: 'muted' }, 403)
    }
    // Sender tier gate — only established members initiate cold contact.
    if (standing.tier !== 'established') return json({ error: 'tier_gate' }, 403)

    const { data: recip } = await db
      .from('community_handles')
      .select('user_id')
      .eq('user_id', recipientId)
      .eq('status', 'active')
      .maybeSingle()
    if (!recip) return json({ error: 'no_recipient' }, 404)

    // Blocks run both directions — quietly indistinguishable.
    const pairOr = `and(blocker_id.eq.${user.id},blocked_id.eq.${recipientId}),and(blocker_id.eq.${recipientId},blocked_id.eq.${user.id})`
    const { data: blocks } = await db
      .from('community_note_blocks')
      .select('blocker_id')
      .or(pairOr)
    if ((blocks ?? []).length) return json({ error: 'unavailable' }, 403)

    // One thread per pair ever; one open request per pair at a time.
    const [a, b] = [user.id, recipientId].sort()
    const { data: existingThread } = await db
      .from('community_note_threads')
      .select('id')
      .eq('member_a', a)
      .eq('member_b', b)
      .maybeSingle()
    if (existingThread) return json({ error: 'thread_exists', threadId: existingThread.id }, 409)
    const { data: openReq } = await db
      .from('community_note_requests')
      .select('id')
      .or(`and(sender_id.eq.${user.id},recipient_id.eq.${recipientId}),and(sender_id.eq.${recipientId},recipient_id.eq.${user.id})`)
      .in('status', ['pending', 'held'])
      .limit(1)
    if ((openReq ?? []).length) return json({ error: 'request_pending' }, 409)

    // Cold contact is rare by design — 3 requests/day.
    const since = new Date(Date.now() - 86400000).toISOString()
    const { count } = await db
      .from('community_note_requests')
      .select('id', { count: 'exact', head: true })
      .eq('sender_id', user.id)
      .gte('created_at', since)
    if ((count ?? 0) >= 3) return json({ error: 'rate_limited' }, 429)

    const verdict = screen(text, { tier: 'established' })
    const lang = detectLang(text)
    const reason = verdict.category ? reasonText(verdict.category, lang) : null
    const hash = await sha256(text.toLowerCase().replace(/\s+/g, ' ').trim())
    const baseReq = {
      sender_id: user.id,
      recipient_id: recipientId,
      sender_handle: handleRow.handle,
      body: text,
      lang,
      content_hash: hash,
      policy_version: policyVersion,
      ...(media ? { media_path: media } : {}),
    }

    if (verdict.action === 'crisis' || verdict.harmOthers) {
      const { data: reqRow, error: requestError } = await db
        .from('community_note_requests')
        .insert({ ...baseReq, status: 'held', status_reason: reason })
        .select('id')
        .single()
      if (requestError?.code === '23505') return json({ error: 'request_pending' }, 409)
      if (requestError || !reqRow) return json({ error: 'request_failed' }, 500)
      await logEvent(db, {
        subjectType: 'note_request', subjectId: reqRow!.id, stage: 'submit',
        actor: 'rule', action: 'crisis_route', category: 'crisis', severity: 's1',
      })
      await enqueue(db, {
        subjectId: reqRow!.id, kind: 'crisis', severity: 's1', subjectType: 'note_request',
      })
      return json({ status: 'held', requestId: reqRow!.id, crisis: verdict.action === 'crisis' })
    }

    if (verdict.action === 'reject') {
      const { data: reqRow } = await db
        .from('community_note_requests')
        .insert({
          ...baseReq, status: 'rejected', status_reason: reason,
          resolved_by: 'rule', resolved_at: new Date().toISOString(),
        })
        .select('id')
        .single()
      await logEvent(db, {
        subjectType: 'note_request', subjectId: reqRow!.id, stage: 'submit',
        actor: 'rule', action: 'reject', category: verdict.category, severity: 's3',
      })
      return json({ status: 'rejected', requestId: reqRow!.id, reason })
    }

    // Every first note gets the inline judge — cold contact is the
    // highest-risk moment in the product, so requests are judged
    // strictly even when the rules pass clean. Held stays invisible
    // to the recipient; pending lands as their accept-card.
    const initial = verdict.action === 'hold' ? 'held' : 'pending'
    const { data: reqRow, error: requestError } = await db
      .from('community_note_requests')
      .insert({ ...baseReq, status: initial, status_reason: verdict.action === 'hold' ? reason : null })
      .select('id, body, lang, status')
      .single()
    if (requestError?.code === '23505') return json({ error: 'request_pending' }, 409)
    if (requestError || !reqRow) return json({ error: 'request_failed' }, 500)
    await logEvent(db, {
      subjectType: 'note_request', subjectId: reqRow!.id, stage: 'submit',
      actor: 'rule', action: initial === 'held' ? 'hold' : 'publish',
      category: verdict.category, severity: verdict.severity,
    })
    await judgeNote(db, {
      table: 'community_note_requests', subjectType: 'note_request',
      id: reqRow!.id, body: reqRow!.body, lang: reqRow!.lang, status: initial,
    })
    const { data: fresh } = await db
      .from('community_note_requests')
      .select('status, status_reason')
      .eq('id', reqRow!.id)
      .single()
    // Same rule as posts: media waits for a person — 'pending' would
    // otherwise land the image on the recipient's card unseen.
    if (media && (fresh?.status === 'pending' || fresh?.status === 'held')) {
      if (fresh.status === 'pending') {
        await db
          .from('community_note_requests')
          .update({ status: 'held', status_reason: mediaReason(lang) })
          .eq('id', reqRow!.id)
      }
      await enqueue(db, {
        subjectId: reqRow!.id, kind: 'held', severity: 's2', subjectType: 'note_request',
      })
      await logEvent(db, {
        subjectType: 'note_request', subjectId: reqRow!.id, stage: 'submit',
        actor: 'rule', action: 'media_hold',
        rationale: 'media attached — founder review before delivery',
      })
      return json({ status: 'held', requestId: reqRow!.id, reason: mediaReason(lang) })
    }
    return json({ status: fresh?.status ?? 'held', requestId: reqRow!.id, reason: fresh?.status_reason })
  }

  /* ── note_respond — recipient consents (or quietly doesn't) ─────── */
  if (action === 'note_respond') {
    const requestId = String(body.requestId ?? '')
    const accept = body.accept === true
    const { data: reqRow } = await db
      .from('community_note_requests')
      .select('id, sender_id, recipient_id, sender_handle, body, lang, status, media_path')
      .eq('id', requestId)
      .eq('recipient_id', user.id)
      .maybeSingle()
    if (!reqRow || reqRow.status !== 'pending') return json({ error: 'not_found' }, 404)

    const [a, b] = [reqRow.sender_id, reqRow.recipient_id].sort()
    const handleA = a === reqRow.sender_id ? reqRow.sender_handle : handleRow.handle
    const handleB = b === reqRow.sender_id ? reqRow.sender_handle : handleRow.handle

    if (!accept) {
      await db
        .from('community_note_requests')
        .update({ status: 'declined', resolved_at: new Date().toISOString() })
        .eq('id', reqRow.id)
      await logEvent(db, {
        subjectType: 'note_request', subjectId: reqRow.id, stage: 'member',
        actor: 'member', action: 'declined', rationale: 'recipient declined',
      })
      return json({ ok: true, status: 'declined' })
    }

    // Re-check blocks at accept time — a block can land after the request.
    const { data: blocks } = await db
      .from('community_note_blocks')
      .select('blocker_id')
      .or(`and(blocker_id.eq.${a},blocked_id.eq.${b}),and(blocker_id.eq.${b},blocked_id.eq.${a})`)
    if ((blocks ?? []).length) return json({ error: 'unavailable' }, 403)

    const { data: thread, error: tErr } = await db
      .from('community_note_threads')
      .insert({ member_a: a, member_b: b, handle_a: handleA, handle_b: handleB })
      .select('id')
      .single()
    if (tErr) {
      if (tErr.code === '23505') {
        const { data: t } = await db
          .from('community_note_threads')
          .select('id')
          .eq('member_a', a)
          .eq('member_b', b)
          .single()
        await db
          .from('community_note_requests')
          .update({ status: 'accepted', thread_id: t!.id, resolved_at: new Date().toISOString() })
          .eq('id', reqRow.id)
        return json({ ok: true, status: 'accepted', threadId: t!.id })
      }
      return json({ error: 'thread_failed', message: tErr.message }, 500)
    }
    await db
      .from('community_note_requests')
      .update({ status: 'accepted', thread_id: thread.id, resolved_at: new Date().toISOString() })
      .eq('id', reqRow.id)
    // The screened first note becomes the thread's first message —
    // judged already at request time, so judged_at is set.
    await db.from('community_note_messages').insert({
      thread_id: thread.id,
      author_id: reqRow.sender_id,
      handle_text: reqRow.sender_handle,
      body: reqRow.body,
      lang: reqRow.lang,
      media_path: reqRow.media_path,
      status: 'published',
      judged_at: new Date().toISOString(),
      policy_version: policyVersion,
    })
    await logEvent(db, {
      subjectType: 'note_request', subjectId: reqRow.id, stage: 'member',
      actor: 'member', action: 'accepted', rationale: 'thread opened',
    })
    return json({ ok: true, status: 'accepted', threadId: thread.id })
  }

  /* ── note_send — a message inside an accepted thread ────────────── */
  if (action === 'note_send') {
    const threadId = String(body.threadId ?? '')
    const text = String(body.body ?? '').trim()
    if (text.length > LIMITS.bodyMax || (!media && text.length < LIMITS.bodyMin)) {
      return json({ error: 'bad_length' }, 422)
    }
    const standing = await getStanding(db, user.id)
    if (standing.suspended) return json({ error: 'suspended' }, 403)
    if (standing.muted_until && new Date(standing.muted_until) > new Date()) {
      return json({ error: 'muted' }, 403)
    }

    const { data: thread } = await db
      .from('community_note_threads')
      .select('id, member_a, member_b')
      .eq('id', threadId)
      .maybeSingle()
    if (!thread || (thread.member_a !== user.id && thread.member_b !== user.id)) {
      return json({ error: 'not_found' }, 404)
    }
    const other = thread.member_a === user.id ? thread.member_b : thread.member_a
    const { data: blocks } = await db
      .from('community_note_blocks')
      .select('blocker_id')
      .or(`and(blocker_id.eq.${user.id},blocked_id.eq.${other}),and(blocker_id.eq.${other},blocked_id.eq.${user.id})`)
    if ((blocks ?? []).length) return json({ error: 'unavailable' }, 403)

    // Same rolling-24h tier bands as posts.
    const since = new Date(Date.now() - 86400000).toISOString()
    const { count } = await db
      .from('community_note_messages')
      .select('id', { count: 'exact', head: true })
      .eq('author_id', user.id)
      .gte('created_at', since)
    if ((count ?? 0) >= thresholds.postsPerDay[standing.tier as Tier]) {
      return json({ error: 'rate_limited' }, 429)
    }

    const verdict = screen(text, { tier: standing.tier as Tier })
    const lang = detectLang(text)
    const reason = verdict.category ? reasonText(verdict.category, lang) : null

    if (verdict.action === 'crisis' || verdict.harmOthers) {
      // Delivered — the peer isn't left holding it alone: the crisis
      // flag lands in the founder's digest and the author gets the
      // support card. Diverges from posts deliberately (which hold
      // pre-publish) — a disclosure to a peer is a relationship, not
      // a broadcast.
      const { data: msg } = await db
        .from('community_note_messages')
        .insert({
          thread_id: threadId, author_id: user.id, handle_text: handleRow.handle,
          body: text, lang, status: media ? 'held' : 'published',
          status_reason: media ? mediaReason(lang) : reason,
          ...(media ? { media_path: media } : {}),
          policy_version: policyVersion,
        })
        .select('id')
        .single()
      await logEvent(db, {
        subjectType: 'note_message', subjectId: msg!.id, stage: 'submit',
        actor: 'rule', action: 'crisis_route', category: 'crisis', severity: 's1',
      })
      await enqueue(db, {
        subjectId: msg!.id, kind: 'crisis', severity: 's1', subjectType: 'note_message',
      })
      if (media) {
        await enqueue(db, {
          subjectId: msg!.id, kind: 'held', severity: 's2', subjectType: 'note_message',
        })
        await logEvent(db, {
          subjectType: 'note_message', subjectId: msg!.id, stage: 'submit',
          actor: 'rule', action: 'media_hold',
          rationale: 'media attached — founder review before delivery',
        })
      }
      return json({ status: media ? 'held' : 'published', messageId: msg!.id, crisis: verdict.action === 'crisis' })
    }

    if (verdict.action === 'reject') {
      const { data: msg } = await db
        .from('community_note_messages')
        .insert({
          thread_id: threadId, author_id: user.id, handle_text: handleRow.handle,
          body: text, lang, status: 'rejected', status_reason: reason,
          resolved_by: 'rule', resolved_at: new Date().toISOString(),
          policy_version: policyVersion,
        })
        .select('id')
        .single()
      await logEvent(db, {
        subjectType: 'note_message', subjectId: msg!.id, stage: 'submit',
        actor: 'rule', action: 'reject', category: verdict.category, severity: 's3',
      })
      return json({ status: 'rejected', messageId: msg!.id, reason })
    }

    // Deliver on rules-pass — the async judge sweep reviews published
    // messages and can remove or flag after delivery. Media waits for
    // a person instead: held until the founder's eyes.
    const { data: msg } = await db
      .from('community_note_messages')
      .insert({
        thread_id: threadId, author_id: user.id, handle_text: handleRow.handle,
        body: text, lang, status: media ? 'held' : 'published',
        status_reason: media ? mediaReason(lang) : null,
        ...(media ? { media_path: media } : {}),
        policy_version: policyVersion,
      })
      .select('id')
      .single()
    if (media) {
      await enqueue(db, {
        subjectId: msg!.id, kind: 'held', severity: 's2', subjectType: 'note_message',
      })
      await logEvent(db, {
        subjectType: 'note_message', subjectId: msg!.id, stage: 'submit',
        actor: 'rule', action: 'media_hold',
        rationale: 'media attached — founder review before delivery',
      })
    }
    await logEvent(db, {
      subjectType: 'note_message', subjectId: msg!.id, stage: 'submit',
      actor: 'rule', action: media ? 'hold' : 'publish',
      category: verdict.category, severity: verdict.severity,
    })
    if (verdict.action === 'hold') {
      await db
        .from('community_note_messages')
        .update({ status_reason: media ? mediaReason(lang) : reason })
        .eq('id', msg!.id)
      await enqueue(db, {
        subjectId: msg!.id, kind: 'flag', severity: verdict.severity ?? 's2',
        subjectType: 'note_message',
      })
    }
    return json({ status: media ? 'held' : 'published', messageId: msg!.id })
  }

  /* ── appeal ────────────────────────────────────────────────────── */
  if (action === 'appeal') {
    const postId = String(body.postId ?? '')
    const noteMessageId = String(body.noteMessageId ?? '')
    const noteRequestId = String(body.noteRequestId ?? '')
    const note = String(body.note ?? '').slice(0, LIMITS.appealNoteMax)
    const supplied = [postId, noteMessageId, noteRequestId].filter(Boolean)
    if (supplied.length !== 1) return json({ error: 'bad_subject' }, 422)

    // One shape per subject: own row only, terminal adverse status only.
    // 'declined' is missing deliberately — a recipient's quiet no is not
    // a moderation outcome and must never look like one. An appeal is
    // once per subject; the client remembers only for this session, so
    // the server holds the rule.
    const alreadyAppealed = async (subjectType: string, subjectId: string) => {
      const { data } = await db
        .from('moderation_events')
        .select('id')
        .eq('subject_type', subjectType)
        .eq('subject_id', subjectId)
        .eq('stage', 'appeal')
        .limit(1)
      return (data ?? []).length > 0
    }
    if (postId) {
      const { data: post } = await db
        .from('community_posts')
        .select('id, status')
        .eq('id', postId)
        .eq('author_id', user.id)
        .maybeSingle()
      if (!post) return json({ error: 'not_found' }, 404)
      if (!['rejected', 'removed', 'hidden', 'expired'].includes(post.status)) {
        return json({ error: 'not_appealable' }, 422)
      }
      if (await alreadyAppealed('post', postId)) return json({ error: 'already_appealed' }, 409)
      await enqueue(db, { subjectId: postId, kind: 'appeal', severity: 's3' })
      await logEvent(db, {
        subjectType: 'post', subjectId: postId, stage: 'appeal',
        actor: 'member', action: 'note', rationale: note || 'appeal requested',
      })
      return json({ ok: true })
    }

    if (noteMessageId) {
      const { data: msg } = await db
        .from('community_note_messages')
        .select('id, status')
        .eq('id', noteMessageId)
        .eq('author_id', user.id)
        .maybeSingle()
      if (!msg) return json({ error: 'not_found' }, 404)
      if (!['rejected', 'removed', 'hidden', 'expired'].includes(msg.status)) {
        return json({ error: 'not_appealable' }, 422)
      }
      if (await alreadyAppealed('note_message', noteMessageId)) {
        return json({ error: 'already_appealed' }, 409)
      }
      await enqueue(db, {
        subjectId: noteMessageId, kind: 'appeal', severity: 's3',
        subjectType: 'note_message',
      })
      await logEvent(db, {
        subjectType: 'note_message', subjectId: noteMessageId, stage: 'appeal',
        actor: 'member', action: 'note', rationale: note || 'appeal requested',
      })
      return json({ ok: true })
    }

    const { data: req } = await db
      .from('community_note_requests')
      .select('id, status')
      .eq('id', noteRequestId)
      .eq('sender_id', user.id)
      .maybeSingle()
    if (!req) return json({ error: 'not_found' }, 404)
    if (!['rejected', 'expired'].includes(req.status)) {
      return json({ error: 'not_appealable' }, 422)
    }
    if (await alreadyAppealed('note_request', noteRequestId)) {
      return json({ error: 'already_appealed' }, 409)
    }
    await enqueue(db, {
      subjectId: noteRequestId, kind: 'appeal', severity: 's3',
      subjectType: 'note_request',
    })
    await logEvent(db, {
      subjectType: 'note_request', subjectId: noteRequestId, stage: 'appeal',
      actor: 'member', action: 'note', rationale: note || 'appeal requested',
    })
    return json({ ok: true })
  }

  return json({ error: 'unknown_action' }, 400)
}
