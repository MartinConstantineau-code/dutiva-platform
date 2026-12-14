/**
 * community-moderate — the worker. Cron-invoked (x-community-key shared
 * secret, same wiring as portal-notify). Two jobs, both fail-closed:
 *
 *   1. Judge retry — held posts older than 5 min with no judge event get
 *      another pass (crash/timeout recovery).
 *   2. Expiry sweep — held posts past holdExpireHours resolve 'expired'
 *      with a kind reason. Unreviewed never auto-publishes.
 *   3. Erasure recovery — durable media cleanup receipts are retired
 *      only after the member prefix is empty.
 *
 * Returns run stats; not member-callable.
 */
import { createClient } from 'npm:@supabase/supabase-js@2'
import { mergeThresholds, POLICY_VERSION } from '../_shared/policy.ts'
import { judgeCheckin, judgeNote, judgePost, logEvent, crisisHeld } from '../_shared/moderate.ts'
import { runBotSweep } from '../_shared/botSweep.ts'
import { secretEquals } from '../_shared/secretEqual.ts'
import { processWellnessErasureCleanups } from '../_shared/erasureCleanup.ts'

const SUPABASE_URL = Deno.env.get('SUPABASE_URL')!
const SUPABASE_SERVICE_ROLE_KEY = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!
const COMMUNITY_CRON_KEY = Deno.env.get('COMMUNITY_CRON_KEY') ?? ''

const CORS = {
  'access-control-allow-origin': '*',
  'access-control-allow-headers': 'authorization, x-client-info, apikey, content-type',
}
const json = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), {
    status,
    headers: { ...CORS, 'content-type': 'application/json' },
  })

Deno.serve(async (req) => {
  if (req.method === 'OPTIONS') return new Response('ok', { headers: CORS })
  if (req.method !== 'POST') return json({ error: 'method not allowed' }, 405)
  const key = req.headers.get('x-community-key') ?? ''
  if (!secretEquals(key, COMMUNITY_CRON_KEY)) {
    return json({ error: 'unauthorized' }, 401)
  }

  const db = createClient(SUPABASE_URL, SUPABASE_SERVICE_ROLE_KEY)
  // Erasure receipts are time-sensitive privacy work. Finish any media
  // cleanup the member-facing delete request could not, before the ordinary
  // moderation sweep.
  const erasure = await processWellnessErasureCleanups(db).catch(() => ({
    pending: 0,
    finished: 0,
    failed: 1,
  }))
  const { data: policyRow } = await db
    .from('moderation_policies')
    .select('thresholds')
    .eq('active', true)
    .limit(1)
    .maybeSingle()
  const t = mergeThresholds(policyRow?.thresholds)
  const stats = {
    judgeRetries: 0,
    judgeResolved: 0,
    notesJudged: 0,
    expired: 0,
    queueResolved: 0,
  }

  // ── Judge retry: held posts with no judge event yet ───────────────
  const retryAfter = new Date(Date.now() - 5 * 60 * 1000).toISOString()
  const { data: staleHeld } = await db
    .from('community_posts')
    .select('id, parent_id, body, lang, status')
    .eq('status', 'held')
    .lt('created_at', retryAfter)
    .limit(20)
  for (const post of staleHeld ?? []) {
    const { data: judgeEvents } = await db
      .from('moderation_events')
      .select('id')
      .eq('subject_id', post.id)
      .eq('actor', 'judge')
      .limit(1)
    if ((judgeEvents ?? []).length) continue
    // Crisis holds wait for the founder — the judge never publishes them.
    if (await crisisHeld(db, post.id)) continue
    stats.judgeRetries++
    const result = await judgePost(db, post)
    if (result !== 'judge_unavailable') stats.judgeResolved++
  }

  // Shared check-ins get the same recovery pass as posts; a dark judge
  // at submit time must not turn a transient outage into a permanent
  // staff-only wait.
  const { data: staleCheckins } = await db
    .from('community_checkins')
    .select('id, mood, line, lang, status')
    .eq('status', 'held')
    .lt('created_at', retryAfter)
    .limit(15)
  for (const checkin of staleCheckins ?? []) {
    const { data: judgeEvents } = await db
      .from('moderation_events')
      .select('id')
      .eq('subject_id', checkin.id)
      .eq('actor', 'judge')
      .limit(1)
    if ((judgeEvents ?? []).length) continue
    if (await crisisHeld(db, checkin.id)) continue
    stats.judgeRetries++
    const result = await judgeCheckin(db, checkin)
    if (result !== 'judge_unavailable') stats.judgeResolved++
  }

  // ── Async note judge: published messages not yet judged ───────────
  // Delivered-then-scanned — the sweep is the "can hide after delivery"
  // half of the private-note design. judged_at stays null on failure,
  // so a dark judge just retries next run (fail-closed to the digest).
  const { data: unjudgedNotes } = await db
    .from('community_note_messages')
    .select('id, body, lang, status')
    .eq('status', 'published')
    .is('judged_at', null)
    .limit(15)
  for (const msg of unjudgedNotes ?? []) {
    stats.judgeRetries++
    const result = await judgeNote(db, {
      table: 'community_note_messages',
      subjectType: 'note_message',
      id: msg.id,
      body: msg.body,
      lang: msg.lang,
      status: msg.status,
    })
    if (result !== 'judge_unavailable') {
      stats.judgeResolved++
      stats.notesJudged++
    }
  }

  // ── Held note requests: judge retry, then expiry — same contract ──
  const { data: staleReqs } = await db
    .from('community_note_requests')
    .select('id, body, lang, status')
    .eq('status', 'held')
    .lt('created_at', retryAfter)
    .limit(15)
  for (const r of staleReqs ?? []) {
    const { data: judgeEvents } = await db
      .from('moderation_events')
      .select('id')
      .eq('subject_id', r.id)
      .eq('actor', 'judge')
      .limit(1)
    if ((judgeEvents ?? []).length) continue
    stats.judgeRetries++
    const result = await judgeNote(db, {
      table: 'community_note_requests',
      subjectType: 'note_request',
      id: r.id,
      body: r.body,
      lang: r.lang,
      status: r.status,
    })
    if (result !== 'judge_unavailable') stats.judgeResolved++
  }

  // ── Expiry sweep: unreviewed holds resolve closed ─────────────────
  const expiryCutoff = new Date(Date.now() - t.holdExpireHours * 3600000).toISOString()
  const { data: expired } = await db
    .from('community_posts')
    .select('id, lang')
    .eq('status', 'held')
    .lt('created_at', expiryCutoff)
    .limit(50)
  for (const post of expired ?? []) {
    // A crisis hold never expires into "edit and resubmit" — that copy
    // would invite rewording a crisis post past the rules. It stays held
    // (and its crisis queue item open) until the founder resolves it.
    if (await crisisHeld(db, post.id)) continue
    const reason =
      post.lang === 'fr'
        ? 'Ceci n’a pas pu être révisé à temps — vous pouvez le modifier et le republier.'
        : 'This couldn’t be reviewed in time — you can edit and resubmit it.'
    await db
      .from('community_posts')
      .update({
        status: 'expired',
        status_reason: reason,
        resolved_at: new Date().toISOString(),
        resolved_by: 'expiry',
      })
      .eq('id', post.id)
    await logEvent(db, {
      subjectType: 'post', subjectId: post.id, stage: 'system',
      actor: 'system', action: 'expired',
      rationale: `unreviewed past ${t.holdExpireHours}h — fail-closed`,
    })
    const { data: resolved } = await db
      .from('moderation_queue')
      .update({ state: 'resolved', resolved_at: new Date().toISOString(), resolved_action: 'expired' })
      .eq('subject_id', post.id)
      .eq('state', 'open')
      .neq('kind', 'crisis')
      .select('id')
    stats.queueResolved += (resolved ?? []).length
    stats.expired++
  }

  // Shared check-ins live only for their day. If nobody could review one
  // inside that day it closes as expired — never published — and leaves
  // the digest rather than waiting there forever.
  const checkinExpiryCutoff = new Date(Date.now() - 24 * 3600000).toISOString()
  const { data: expiredCheckins } = await db
    .from('community_checkins')
    .select('id, lang')
    .eq('status', 'held')
    .lt('created_at', checkinExpiryCutoff)
    .limit(50)
  for (const c of expiredCheckins ?? []) {
    if (await crisisHeld(db, c.id)) continue
    const reason =
      c.lang === 'fr'
        ? 'Ceci n’a pas pu être révisé à temps — vous pouvez le partager de nouveau.'
        : 'This couldn’t be reviewed in time — you can share it again.'
    await db
      .from('community_checkins')
      .update({
        status: 'expired',
        status_reason: reason,
        resolved_at: new Date().toISOString(),
        resolved_by: 'expiry',
      })
      .eq('id', c.id)
    await logEvent(db, {
      subjectType: 'checkin', subjectId: c.id, stage: 'system',
      actor: 'system', action: 'expired',
      rationale: "unreviewed past the shared row's day — fail-closed",
    })
    const { data: resolved } = await db
      .from('moderation_queue')
      .update({ state: 'resolved', resolved_at: new Date().toISOString(), resolved_action: 'expired' })
      .eq('subject_id', c.id)
      .eq('state', 'open')
      .neq('kind', 'crisis')
      .select('id')
    stats.queueResolved += (resolved ?? []).length
    stats.expired++
  }

  // Held note requests expire the same way — the sender's copy tells
  // them the request lapsed; the recipient never saw it.
  const { data: expiredReqs } = await db
    .from('community_note_requests')
    .select('id, lang')
    .eq('status', 'held')
    .lt('created_at', expiryCutoff)
    .limit(50)
  for (const r of expiredReqs ?? []) {
    // A crisis disclosure is never swept out of the founder's lane.
    if (await crisisHeld(db, r.id)) continue
    const reason =
      r.lang === 'fr'
        ? 'Ceci n’a pas pu être révisé à temps — vous pouvez le renvoyer.'
        : 'This couldn’t be reviewed in time — you can send it again.'
    await db
      .from('community_note_requests')
      .update({
        status: 'expired',
        status_reason: reason,
        resolved_at: new Date().toISOString(),
        resolved_by: 'expiry',
      })
      .eq('id', r.id)
    await logEvent(db, {
      subjectType: 'note_request', subjectId: r.id, stage: 'system',
      actor: 'system', action: 'expired',
      rationale: `unreviewed past ${t.holdExpireHours}h — fail-closed`,
    })
    const { data: resolved } = await db
      .from('moderation_queue')
      .update({ state: 'resolved', resolved_at: new Date().toISOString(), resolved_action: 'expired' })
      .eq('subject_id', r.id)
      .eq('state', 'open')
      .neq('kind', 'crisis')
      .select('id')
    stats.queueResolved += (resolved ?? []).length
    stats.expired++
  }

  // Held note messages are media awaiting a person. They fail closed too:
  // after the review window the sender can appeal or write again, but an
  // unreviewed image never reaches the peer. Crisis lanes stay with the
  // founder.
  const { data: expiredMsgs } = await db
    .from('community_note_messages')
    .select('id, lang')
    .eq('status', 'held')
    .lt('created_at', expiryCutoff)
    .limit(50)
  for (const m of expiredMsgs ?? []) {
    if (await crisisHeld(db, m.id)) continue
    const reason =
      m.lang === 'fr'
        ? 'Ceci n’a pas pu être révisé à temps — vous pouvez l’envoyer de nouveau.'
        : 'This couldn’t be reviewed in time — you can send it again.'
    await db
      .from('community_note_messages')
      .update({
        status: 'expired',
        status_reason: reason,
        resolved_at: new Date().toISOString(),
        resolved_by: 'expiry',
      })
      .eq('id', m.id)
    await logEvent(db, {
      subjectType: 'note_message', subjectId: m.id, stage: 'system',
      actor: 'system', action: 'expired',
      rationale: `unreviewed past ${t.holdExpireHours}h — fail-closed`,
    })
    const { data: resolved } = await db
      .from('moderation_queue')
      .update({ state: 'resolved', resolved_at: new Date().toISOString(), resolved_action: 'expired' })
      .eq('subject_id', m.id)
      .eq('state', 'open')
      .neq('kind', 'crisis')
      .select('id')
    stats.queueResolved += (resolved ?? []).length
    stats.expired++
  }

  // ── Bot sweep: personas act (welcomes, greetings, listener replies)
  // — same screen+judge pipeline, logged as actor 'bot'.
  const bots = await runBotSweep(db)

  return json({ ok: true, ...stats, erasure, bots, policyVersion: POLICY_VERSION })
})
