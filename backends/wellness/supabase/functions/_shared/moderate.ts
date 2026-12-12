/**
 * moderate — the shared verdict-application path used by community-submit
 * (inline) and community-moderate (sweep/retry). One place where a judge
 * verdict becomes a status change + ledger row + queue entry.
 */
import type { SupabaseClient } from 'npm:@supabase/supabase-js@2'
import { judgeText } from './judge.ts'
import { verdictAction, POLICY_VERSION } from './policy.ts'
import type { Category, Severity } from './communityRules.ts'

export type SubjectType = 'post' | 'handle' | 'note_request' | 'note_message' | 'checkin'

export async function logEvent(
  db: SupabaseClient,
  e: {
    subjectType: SubjectType
    subjectId: string
    stage: string
    actor: string
    action: string
    category?: string
    severity?: string
    confidence?: number
    rationale?: string
    model?: string
  },
) {
  await db.from('moderation_events').insert({
    subject_type: e.subjectType,
    subject_id: e.subjectId,
    stage: e.stage,
    actor: e.actor,
    action: e.action,
    category: e.category ?? null,
    severity: e.severity ?? null,
    confidence: e.confidence ?? null,
    rationale: e.rationale ?? null,
    model: e.model ?? null,
    policy_version: POLICY_VERSION,
  })
}

export async function enqueue(
  db: SupabaseClient,
  item: {
    subjectId: string
    kind: 'held' | 'report' | 'appeal' | 'crisis' | 'flag' | 'audit'
    severity: string
    subjectType?: SubjectType
  },
) {
  // mq_open_dedupe partial unique — repeat opens fold silently (23505).
  await db.from('moderation_queue').insert({
    subject_type: item.subjectType ?? 'post',
    subject_id: item.subjectId,
    kind: item.kind,
    severity: item.severity,
  })
}

/** Member-facing reason (post lang) per category — plain language,
 *  never accusatory. The judge's rationale overrides when present. */
export function reasonText(category: string, lang: 'en' | 'fr'): string {
  const en = lang !== 'fr'
  switch (category) {
    case 'illegal':
      return en
        ? 'This can’t be posted here. If this was a mistake, you can appeal — a person will look.'
        : 'Ceci ne peut pas être publié ici. Si c’est une erreur, vous pouvez la contester — une personne regardera.'
    case 'crisis':
      return en
        ? 'This was held so support could reach you instead.'
        : 'Ceci a été retenu pour que du soutien vous rejoigne plutôt.'
    case 'unsafe_health_directive':
      return en
        ? 'Sharing what helped you is welcome — telling others to start, stop, or change treatment isn’t.'
        : 'Raconter ce qui vous a aidé·e est bienvenu — dire aux autres de commencer, d’arrêter ou de changer un traitement ne l’est pas.'
    case 'abuse':
      return en
        ? 'This doesn’t meet the community rules on respect.'
        : 'Ceci ne respecte pas les règles de la communauté.'
    case 'privacy':
      return en
        ? 'This looks like it contains personal details — handles and stories, not identifiers.'
        : 'Ceci semble contenir des informations personnelles — des pseudos et des récits, pas d’identifiants.'
    case 'integrity':
      return en
        ? 'Links, selling, and recruiting aren’t part of this space.'
        : 'Les liens, la vente et la sollicitation n’ont pas leur place ici.'
    default:
      return en
        ? 'This didn’t fit this space.'
        : 'Ceci ne convient pas à cet espace.'
  }
}

/** A post routed to the crisis lane (by rules or the judge) is the
 *  founder's to resolve — never auto-published by the judge, the retry
 *  sweep, an edit, or expiry. */
export async function crisisHeld(db: SupabaseClient, subjectId: string): Promise<boolean> {
  const [events, queue] = await Promise.all([
    db.from('moderation_events').select('id').eq('subject_id', subjectId).eq('action', 'crisis_route').limit(1),
    db
      .from('moderation_queue')
      .select('id')
      .eq('subject_id', subjectId)
      .eq('kind', 'crisis')
      .eq('state', 'open')
      .limit(1),
  ])
  return (events.data ?? []).length > 0 || (queue.data ?? []).length > 0
}

/** Run the judge on a held/flagged post and apply the verdict band.
 *  Returns the action taken. Judge unavailable → stays held + queued
 *  (fail-closed to the founder). */
export async function judgePost(
  db: SupabaseClient,
  post: { id: string; parent_id: string | null; body: string; lang: string; status: string },
): Promise<'published' | 'removed' | 'held' | 'judge_unavailable'> {
  if (await crisisHeld(db, post.id)) return 'held'
  let context = ''
  if (post.parent_id) {
    const { data: parent } = await db
      .from('community_posts')
      .select('body')
      .eq('id', post.parent_id)
      .maybeSingle()
    context = parent?.body ?? ''
  }

  const { data: topicRows } = await db.from('community_topics').select('key').eq('active', true)
  const topicKeys = (topicRows ?? []).map((t: { key: string }) => t.key)
  const verdict = await judgeText(db, post.body, context, topicKeys)
  if (!verdict) {
    await enqueue(db, { subjectId: post.id, kind: 'held', severity: 's2' })
    await logEvent(db, {
      // actor 'system', not 'judge' — the retry sweep keys on judge
      // events, and an outage must be retried, not treated as judged.
      subjectType: 'post', subjectId: post.id, stage: 'judge', actor: 'system',
      action: 'hold', rationale: 'judge unavailable — fail-closed to queue',
    })
    return 'judge_unavailable'
  }

  const lang = post.lang === 'fr' ? 'fr' : 'en'
  // The judge saw a crisis the rules missed — same lane as the rules:
  // unpublish, crisis queue item, gentle reason. Never a flag that
  // leaves the post up.
  if (verdict.category === 'crisis') {
    await db
      .from('community_posts')
      .update({ category: 'crisis', severity: 's1', confidence: verdict.confidence, status: 'held', status_reason: reasonText('crisis', lang), topics: verdict.topics, hard_topic: true })
      .eq('id', post.id)
    await logEvent(db, {
      subjectType: 'post', subjectId: post.id, stage: 'judge', actor: 'judge',
      action: 'crisis_route', category: 'crisis', severity: 's1',
      confidence: verdict.confidence, rationale: verdict.rationale, model: verdict.model,
    })
    await enqueue(db, { subjectId: post.id, kind: 'crisis', severity: 's1' })
    return 'held'
  }

  const action = verdictAction(verdict)
  const base = {
    subjectType: 'post' as const,
    subjectId: post.id,
    stage: 'judge',
    actor: 'judge',
    category: verdict.category === 'clean' ? undefined : verdict.category,
    severity: verdict.category === 'clean' ? undefined : verdict.severity,
    confidence: verdict.confidence,
    rationale: verdict.rationale,
    model: verdict.model,
  }
  const patch = {
    category: verdict.category === 'clean' ? null : verdict.category,
    severity: verdict.category === 'clean' ? null : verdict.severity,
    confidence: verdict.confidence,
    topics: verdict.topics,
  }

  if (action === 'publish') {
    await db
      .from('community_posts')
      .update({ ...patch, status: 'published', published_at: new Date().toISOString(), resolved_at: new Date().toISOString(), resolved_by: 'judge', status_reason: null })
      .eq('id', post.id)
    await logEvent(db, { ...base, action: 'publish' })
    return 'published'
  }
  if (action === 'remove') {
    await db
      .from('community_posts')
      .update({ ...patch, status: 'removed', resolved_at: new Date().toISOString(), resolved_by: 'judge', status_reason: reasonText(verdict.category as Category, lang) })
      .eq('id', post.id)
    await logEvent(db, { ...base, action: 'remove' })
    await enqueue(db, { subjectId: post.id, kind: 'audit', severity: 's4' })
    return 'removed'
  }
  // keep_held — a held post stays held; a published post keeps its
  // status but lands in the digest as a flag, not a hold.
  await db
    .from('community_posts')
    .update({ ...patch, status_reason: reasonText(verdict.category as Category, lang) })
    .eq('id', post.id)
  await logEvent(db, { ...base, action: 'hold' })
  await enqueue(db, {
    subjectId: post.id,
    kind: post.status === 'published' ? 'flag' : 'held',
    severity: verdict.severity,
  })
  return 'held'
}

/** Judge a shared check-in and apply the same bands as a post, without
 * topics: the row carries only its own mood and line, and no topic labels. */
export async function judgeCheckin(
  db: SupabaseClient,
  checkin: { id: string; mood: string; line: string | null; lang: string; status: string },
): Promise<'published' | 'removed' | 'held' | 'judge_unavailable'> {
  const text = [checkin.mood, checkin.line ?? ''].filter(Boolean).join('\n')
  const verdict = await judgeText(db, text, '')
  const lang = checkin.lang === 'fr' ? 'fr' : 'en'
  const base = {
    subjectType: 'checkin' as const,
    subjectId: checkin.id,
    stage: 'judge',
    actor: 'judge',
  }
  if (!verdict) {
    await enqueue(db, {
      subjectId: checkin.id, kind: 'held', severity: 's2', subjectType: 'checkin',
    })
    await logEvent(db, {
      ...base, actor: 'system', action: 'hold',
      rationale: 'judge unavailable — fail-closed to queue',
    })
    return 'judge_unavailable'
  }
  const evt = {
    ...base,
    category: verdict.category === 'clean' ? undefined : verdict.category,
    severity: verdict.category === 'clean' ? undefined : verdict.severity,
    confidence: verdict.confidence,
    rationale: verdict.rationale,
    model: verdict.model,
  }
  const patch = {
    category: verdict.category === 'clean' ? null : verdict.category,
    severity: verdict.category === 'clean' ? null : verdict.severity,
    confidence: verdict.confidence,
  }
  if (verdict.category === 'crisis') {
    await db
      .from('community_checkins')
      .update({ ...patch, status: 'held', status_reason: reasonText('crisis', lang) })
      .eq('id', checkin.id)
    await logEvent(db, { ...evt, action: 'crisis_route' })
    await enqueue(db, {
      subjectId: checkin.id, kind: 'crisis', severity: 's1', subjectType: 'checkin',
    })
    return 'held'
  }
  const action = verdictAction(verdict)
  if (action === 'publish') {
    const now = new Date().toISOString()
    await db
      .from('community_checkins')
      .update({
        ...patch, status: 'published', published_at: now,
        resolved_at: now, resolved_by: 'judge', status_reason: null,
      })
      .eq('id', checkin.id)
    await logEvent(db, { ...evt, action: 'publish' })
    return 'published'
  }
  if (action === 'remove') {
    await db
      .from('community_checkins')
      .update({
        ...patch, status: 'removed', resolved_at: new Date().toISOString(),
        resolved_by: 'judge', status_reason: reasonText(verdict.category as Category, lang),
      })
      .eq('id', checkin.id)
    await logEvent(db, { ...evt, action: 'remove' })
    await enqueue(db, {
      subjectId: checkin.id, kind: 'audit', severity: 's4', subjectType: 'checkin',
    })
    return 'removed'
  }
  await db
    .from('community_checkins')
    .update({ ...patch, status_reason: reasonText(verdict.category as Category, lang) })
    .eq('id', checkin.id)
  await logEvent(db, { ...evt, action: 'hold' })
  await enqueue(db, {
    subjectId: checkin.id,
    kind: checkin.status === 'published' ? 'flag' : 'held',
    severity: verdict.severity,
    subjectType: 'checkin',
  })
  return 'held'
}

/** Judge a private-note subject — the same verdict bands as judgePost
 *  applied to note tables. 'publish' maps to 'pending' for requests
 *  (delivered to the recipient) and 'published' for messages; the
 *  judged_at marker exists on messages only (requests are always
 *  judged inline at send time). */
export async function judgeNote(
  db: SupabaseClient,
  subject: {
    table: 'community_note_requests' | 'community_note_messages'
    subjectType: 'note_request' | 'note_message'
    id: string
    body: string
    lang: string
    status: string
  },
): Promise<'published' | 'removed' | 'held' | 'judge_unavailable'> {
  const verdict = await judgeText(db, subject.body, '')
  const patch = {
    category: verdict ? (verdict.category === 'clean' ? null : verdict.category) : null,
    severity: verdict ? (verdict.category === 'clean' ? null : verdict.severity) : null,
    confidence: verdict ? verdict.confidence : null,
    ...(subject.subjectType === 'note_message' ? { judged_at: new Date().toISOString() } : {}),
  }
  const base = {
    subjectType: subject.subjectType,
    subjectId: subject.id,
    stage: 'judge',
    actor: 'judge',
  }

  if (!verdict) {
    // Cold contact is judged before delivery. When the judge is dark a
    // request that passed the rules must close toward staff, not land on
    // the recipient's card simply because it began as pending.
    if (subject.subjectType === 'note_request' && subject.status === 'pending') {
      await db
        .from(subject.table)
        .update({ status: 'held' })
        .eq('id', subject.id)
    }
    await enqueue(db, {
      subjectId: subject.id, kind: 'held', severity: 's2',
      subjectType: subject.subjectType,
    })
    await logEvent(db, {
      ...base, actor: 'system', action: 'hold',
      rationale: 'judge unavailable — fail-closed to queue',
    })
    return 'judge_unavailable'
  }

  const evt = {
    ...base,
    category: verdict.category === 'clean' ? undefined : verdict.category,
    severity: verdict.category === 'clean' ? undefined : verdict.severity,
    confidence: verdict.confidence,
    rationale: verdict.rationale,
    model: verdict.model,
  }
  const reason =
    verdict.rationale || reasonText(verdict.category as Category, subject.lang === 'fr' ? 'fr' : 'en')
  // A judge-found crisis in a private note takes the same lane as a
  // rules-found one: a delivered message stays with its peer, a held
  // request or image stays held, and either way the founder's crisis
  // queue — never the expiry sweep — owns what happens next.
  if (verdict.category === 'crisis') {
    const status = subject.subjectType === 'note_message' && subject.status === 'published'
      ? 'published'
      : 'held'
    await db
      .from(subject.table)
      .update({ ...patch, status, status_reason: reason })
      .eq('id', subject.id)
    await logEvent(db, { ...evt, action: 'crisis_route' })
    await enqueue(db, {
      subjectId: subject.id, kind: 'crisis', severity: 's1',
      subjectType: subject.subjectType,
    })
    return 'held'
  }

  const action = verdictAction(verdict)
  const publishStatus = subject.subjectType === 'note_request' ? 'pending' : 'published'
  const removeStatus = subject.subjectType === 'note_request' ? 'rejected' : 'removed'

  if (action === 'publish') {
    await db
      .from(subject.table)
      .update({
        ...patch, status: publishStatus, status_reason: null,
        resolved_at: new Date().toISOString(), resolved_by: 'judge',
      })
      .eq('id', subject.id)
    await logEvent(db, { ...evt, action: 'publish' })
    return 'published'
  }
  if (action === 'remove') {
    await db
      .from(subject.table)
      .update({
        ...patch, status: removeStatus, status_reason: reason,
        resolved_at: new Date().toISOString(), resolved_by: 'judge',
      })
      .eq('id', subject.id)
    await logEvent(db, { ...evt, action: 'remove' })
    await enqueue(db, {
      subjectId: subject.id, kind: 'audit', severity: 's4',
      subjectType: subject.subjectType,
    })
    return 'removed'
  }
  // keep_held — a held request stays invisible to the recipient; a
  // delivered message keeps its status but lands in the digest as a
  // flag, not a hold.
  await db
    .from(subject.table)
    .update({ ...patch, status_reason: reason })
    .eq('id', subject.id)
  await logEvent(db, { ...evt, action: 'hold' })
  await enqueue(db, {
    subjectId: subject.id,
    kind: subject.status === 'published' ? 'flag' : 'held',
    severity: verdict.severity,
    subjectType: subject.subjectType,
  })
  return 'held'
}

export type { Category, Severity }
