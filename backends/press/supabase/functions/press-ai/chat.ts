/* The conversation contract (ASSISTANT.md) — ported from the portal's
   pr-ai index.ts/runtime.ts chat layer: threads, history, feedback, clear,
   undo, regenerate, reactions, and the chat turn itself. Answers are one
   JSON payload (no SSE: the native client reads one answer).

   Chat rows are the member's own (`user_id` and `org_id` both scoped) and
   written with the member's own client. A crisis turn is answered before
   anything else — no model, no route, no usage claim, nothing persisted. */

import type { Member } from '../_shared/auth.ts'
import { crisisReply, crisisSignal } from '../_shared/crisis.ts'
import type { Deps } from '../_shared/deps.ts'
import { clip, fail, isUuid, json, type Lang } from '../_shared/http.ts'
import { ROUTES } from '../_shared/aiRoute.ts'
import {
  type Attachment,
  parseAttachments,
  persistedUserContent,
  routeHasImage,
  type UpstreamMessage,
  userMessageContent,
} from '../_shared/modelUpstream.ts'
import {
  formatWebResultsBlock,
  mergeSources,
  type WebResult,
  webSearch,
  webSources,
} from '../_shared/webSearch.ts'
import { executeAction, type Executed, undoAction } from './actions.ts'
import { loadDesk, withModel } from './desk.ts'
import {
  chatPrompt,
  type ChatReply,
  chatSources,
  detectFlags,
  FALLBACK,
  findRegenPair,
  parseChatReply,
  parseReactEvent,
  REACT_FALLBACK,
  reactPrompt,
  repairNote,
} from './grammar.ts'

const HISTORY = 20
const MAX_MESSAGE = 2000
const MAX_REPLY = 12_000
type Body = Record<string, unknown>

const turns = (m: Member) => m.db.from('press_chat_messages')

/** A supplied thread_id must be the caller's, in this org. undefined = the
    default conversation (thread_id null). */
async function threadOf(m: Member, body: Body): Promise<string | null | Response> {
  const raw = body.thread_id
  if (raw === undefined || raw === null) return null
  if (!isUuid(raw)) return fail('bad_thread_id', 400)
  const { data } = await m.db.from('press_chat_threads').select('id').eq('id', raw).eq(
    'user_id',
    m.userId,
  )
    .eq('org_id', m.orgId).maybeSingle()
  return data ? raw : fail('unknown_thread', 404)
}

// The Supabase builder's own types are too deep to name here.
const inThread = (
  // deno-lint-ignore no-explicit-any
  q: any,
  threadId: string | null,
) => (threadId === null ? q.is('thread_id', null) : q.eq('thread_id', threadId))

export async function chatThreads(m: Member): Promise<Response> {
  const { data, error } = await m.db.from('press_chat_threads').select('id, title, created_at').eq(
    'user_id',
    m.userId,
  )
    .eq('org_id', m.orgId).order('created_at', { ascending: true })
  return error ? fail('read_failed', 500) : json({ threads: data ?? [] })
}

export async function chatThreadNew(m: Member): Promise<Response> {
  const { data, error } = await m.db.from('press_chat_threads').insert({
    user_id: m.userId,
    org_id: m.orgId,
    title: null,
  })
    .select('id, title, created_at').single()
  return error ? fail('write_failed', 500) : json({ thread: data })
}

export async function chatThreadRename(m: Member, body: Body): Promise<Response> {
  const t = await threadOf(m, body)
  if (t instanceof Response) return t
  if (!t) return fail('thread_id_required', 400)
  const title = clip(body.title, 80)
  const { error } = await m.db.from('press_chat_threads').update({ title: title || null }).eq(
    'id',
    t,
  ).eq('user_id', m.userId)
  return error ? fail('write_failed', 500) : json({ ok: true })
}

export async function chatThreadDelete(m: Member, body: Body): Promise<Response> {
  const t = await threadOf(m, body)
  if (t instanceof Response) return t
  if (!t) return fail('thread_id_required', 400)
  const { error: e1 } = await turns(m).delete().eq('user_id', m.userId).eq('thread_id', t)
  if (e1) return fail('write_failed', 500)
  const { error } = await m.db.from('press_chat_threads').delete().eq('id', t).eq(
    'user_id',
    m.userId,
  )
  return error ? fail('write_failed', 500) : json({ deleted: true })
}

export async function chatHistory(m: Member, body: Body): Promise<Response> {
  const t = await threadOf(m, body)
  if (t instanceof Response) return t
  const limit = typeof body.limit === 'number' && Number.isInteger(body.limit)
    ? Math.min(Math.max(body.limit, 1), 120)
    : 60
  const before = typeof body.before === 'string' && body.before ? body.before : null
  const beforeId = typeof body.before_id === 'string' && isUuid(body.before_id)
    ? body.before_id
    : null
  const scoped = () => {
    let q = turns(m).select(
      'id, role, content, action, sources, reasoning, feedback, feedback_reason, created_at',
    )
      .eq('user_id', m.userId).eq('org_id', m.orgId)
    return inThread(q, t)
  }
  const ordered = (q: ReturnType<typeof scoped>) =>
    q.order('created_at', { ascending: false }).order('id', { ascending: false }).limit(limit)
  let rows: unknown[]
  if (before && beforeId) {
    // Keyset pagination over (created_at, id). Two turns of one pair can
    // share a timestamp; created_at alone either repeats a page or drops the
    // rows after its boundary when a whole page shares it.
    const tied = await ordered(scoped().eq('created_at', before).lt('id', beforeId))
    if (tied.error) return fail('read_failed', 500)
    const older = await ordered(scoped().lt('created_at', before))
    if (older.error) return fail('read_failed', 500)
    rows = [...(tied.data ?? []), ...(older.data ?? [])].slice(0, limit)
  } else {
    let q = ordered(scoped())
    // A client before this keyset extension still pages, as it did. lte kept
    // a shared-timestamp boundary visible rather than silently dropping it.
    if (before) q = ordered(scoped().lte('created_at', before))
    const { data, error } = await q
    if (error) return fail('read_failed', 500)
    rows = data ?? []
  }
  return json({ turns: rows.reverse() })
}

export async function chatClear(m: Member, body: Body): Promise<Response> {
  const t = await threadOf(m, body)
  if (t instanceof Response) return t
  const { error } = await inThread(
    turns(m).delete().eq('user_id', m.userId).eq('org_id', m.orgId),
    t,
  )
  return error ? fail('write_failed', 500) : json({ cleared: true })
}

export async function chatFeedback(m: Member, body: Body): Promise<Response> {
  const rating = body.rating
  if (
    !isUuid(body.message_id) || (rating !== 1 && rating !== -1 && rating !== 0 && rating !== null)
  ) {
    return fail('bad_feedback', 400)
  }
  const reason = clip(body.reason, 80)
  const { error } = await turns(m)
    .update({
      feedback: rating === 0 || rating === null ? null : rating,
      feedback_reason: rating === -1 ? reason || null : null,
    })
    .eq('id', body.message_id).eq('user_id', m.userId).eq('org_id', m.orgId).eq('role', 'assistant')
  return error ? fail('write_failed', 500) : json({ ok: true })
}

export async function chatUndo(m: Member, body: Body): Promise<Response> {
  if (!isUuid(body.message_id)) return fail('message_id_required', 400)
  const { data: msg, error } = await turns(m).select('id, action').eq('id', body.message_id).eq(
    'user_id',
    m.userId,
  )
    .eq('org_id', m.orgId).eq('role', 'assistant').maybeSingle()
  if (error) return fail('read_failed', 500)
  const action = ((msg as { action?: Executed } | null)?.action ?? null) as Executed | null
  if (!action || !action.ok || action.undone === true || (!action.refId && !action.suggestionId)) {
    return fail('not_undoable', 409)
  }
  if (!(await undoAction(m, action))) return fail('not_undoable', 409)
  const { error: markError } = await turns(m).update({ action: { ...action, undone: true } }).eq(
    'id',
    body.message_id,
  )
    .eq('user_id', m.userId)
  return markError ? fail('write_failed', 500) : json({ ok: true })
}

/* ── the chat turn ─────────────────────────────────────────────────────── */

interface TurnOpts {
  excludeIds?: string[]
  afterPersist?: () => Promise<void>
}

export async function chatTurn(deps: Deps, m: Member, body: Body, lang: Lang): Promise<Response> {
  const parsed = parseAttachments(body.attachments)
  if ('error' in parsed) return fail(`attachment_${parsed.error}`, 400)
  const message = clip(body.message, MAX_MESSAGE)
  if (!message && parsed.attachments.length === 0) return fail('message_required', 400)
  const thread = await threadOf(m, body)
  if (thread instanceof Response) return thread
  return await answer(deps, m, message, parsed.attachments, lang, thread)
}

export async function chatRegenerate(
  deps: Deps,
  m: Member,
  body: Body,
  lang: Lang,
): Promise<Response> {
  const thread = await threadOf(m, body)
  if (thread instanceof Response) return thread
  const { data, error } = await inThread(
    turns(m).select('id, role, content').eq('user_id', m.userId).eq('org_id', m.orgId),
    thread,
  )
    .order('created_at', { ascending: false }).limit(10)
  if (error) return fail('read_failed', 500)
  const pair = findRegenPair((data ?? []) as { id: string; role: string; content: string }[])
  if (!pair) return fail('nothing_to_regenerate', 409)
  // Attachment bytes are never persisted. Regenerating a file-backed turn
  // without them would silently answer a different question, so refuse rather
  // than degrade it.
  if (/^\[Attached (image|document): .+\]$/m.test(pair.user.content)) {
    return fail('attachments_not_kept', 409)
  }
  // The stale pair leaves only after the fresh one lands.
  return await answer(deps, m, pair.user.content, [], lang, thread, {
    excludeIds: [pair.user.id, pair.reply.id],
    afterPersist: async () => {
      await turns(m).delete().in('id', [pair.user.id, pair.reply.id]).eq('user_id', m.userId)
    },
  })
}

async function answer(
  deps: Deps,
  m: Member,
  message: string,
  attachments: Attachment[],
  lang: Lang,
  threadId: string | null,
  opts: TurnOpts = {},
): Promise<Response> {
  /* A crisis turn reaches no model (ADR-0022, decision 5): the fixed reply,
     before any route, claim, desk read or write. */
  const signal = crisisSignal(message)
  if (signal.self_harm || signal.others) {
    return json({
      reply: crisisReply(signal, lang),
      crisis: true,
      signal: signal.self_harm ? 'self_harm' : 'others',
      action: null,
      sources: [],
      suggests: [],
      reasoning: null,
      message_id: null,
      user_message_id: null,
      thread_id: threadId,
    })
  }

  const vision = attachments.some((a) => a.kind === 'image')
  return await withModel(deps, m, vision ? ROUTES.vision : ROUTES.ai, 'chat', async (mt) => {
    if (vision && mt.route.routeKey !== 'press_ai_vision' && !routeHasImage(mt.route.config)) {
      return fail('image_not_supported', 400)
    }
    let hq = inThread(
      turns(m).select('role, content').eq('user_id', m.userId).eq('org_id', m.orgId),
      threadId,
    )
    if (opts.excludeIds?.length) hq = hq.not('id', 'in', `(${opts.excludeIds.join(',')})`)
    const [desk, hist] = await Promise.all([
      loadDesk(m, lang),
      hq.order('created_at', { ascending: false }).limit(HISTORY),
    ])
    if (hist.error) return fail('read_failed', 500)
    const history: UpstreamMessage[] = ((hist.data ?? []) as { role: string; content: string }[])
      .reverse().map((r) => ({
        role: r.role === 'assistant' ? 'assistant' : 'user',
        content: r.content.slice(0, 1500),
      }))
    const base: UpstreamMessage[] = [chatPrompt(desk.ctx, lang), ...history, {
      role: 'user',
      content: userMessageContent(message, attachments),
    }]
    const maxTokens =
      typeof (mt.route.config as Record<string, unknown> | null)?.max_tokens === 'number'
        ? (mt.route.config as { max_tokens: number }).max_tokens
        : 3000

    const round = async (
      extra: UpstreamMessage[],
    ): Promise<{ parsed: ChatReply | null; reasoning: string } | Response> => {
      const out = await mt.call({ messages: [...base, ...extra], maxTokens })
      if (!out.ok) return fail(out.error, 502)
      return { parsed: parseChatReply(out.completion.text), reasoning: out.completion.reasoning }
    }

    let web: WebResult[] = []
    let r = await round([])
    if (r instanceof Response) return r
    let { parsed, reasoning } = r
    if (parsed && parsed.reply === '' && parsed.search) {
      const query = parsed.search
      web = await webSearch(query, {
        fetchImpl: deps.fetch,
        braveKey: deps.env('BRAVE_SEARCH_API_KEY'),
      })
      const block = web.length > 0
        ? formatWebResultsBlock(query, web, lang)
        : lang === 'fr'
        ? `La recherche web pour « ${query} » n'a rien retourné — dis-le plutôt que d'inventer.`
        : `The web search for "${query}" returned nothing — say so rather than invent.`
      r = await round([{ role: 'system', content: block }])
      if (r instanceof Response) return r
      parsed = r.parsed
      if (r.reasoning) reasoning += `\n\n${r.reasoning}`
    }
    if (!parsed || parsed.reply === '') return fail('unparseable', 502)
    parsed.reply = [...parsed.reply].slice(0, MAX_REPLY).join('')

    // The boundary screen: one repair round, then the fixed fallback (and
    // the action and chips drop with a drifted reply).
    const flags = detectFlags(parsed.reply, lang)
    if (flags.length > 0) {
      const draft = parsed
      const fixed = await round([
        {
          role: 'assistant',
          content: JSON.stringify({ reply: draft.reply, suggests: draft.suggests }),
        },
        { role: 'user', content: repairNote(flags) },
      ])
      const clean = !(fixed instanceof Response) && fixed.parsed && fixed.parsed.reply !== '' &&
        detectFlags(fixed.parsed.reply, lang).length === 0
      if (!(fixed instanceof Response) && fixed.reasoning) reasoning += `\n\n${fixed.reasoning}`
      parsed = clean && !(fixed instanceof Response) && fixed.parsed
        ? fixed.parsed
        : { ...draft, reply: FALLBACK[lang], suggests: [], action: null, actionError: undefined }
    }
    parsed.reply = [...parsed.reply].slice(0, MAX_REPLY).join('')
    reasoning = [...reasoning].slice(0, 20_000).join('')

    const executed: Executed | null = parsed.action
      ? await executeAction(deps, m, desk, parsed.action)
      : parsed.actionError
      ? { type: parsed.actionError.type, detail: parsed.actionError.detail, ok: false }
      : null
    const sources = mergeSources(chatSources(desk.ctx, parsed.reply), webSources(web))
    const ids = await persistPair(
      m,
      persistedUserContent(message, attachments),
      parsed.reply,
      executed,
      threadId,
      reasoning,
      sources,
    )
    if (!ids.assistant) return fail('write_failed', 500)
    if (opts.afterPersist) {
      try {
        await opts.afterPersist()
      } catch { /* the fresh pair stands */ }
    }
    return json({
      reply: parsed.reply,
      crisis: false,
      action: executed,
      sources,
      suggests: parsed.suggests,
      reasoning: reasoning || null,
      message_id: ids.assistant,
      user_message_id: ids.user,
      thread_id: threadId,
    })
  })
}

/** Both turns, or neither: a half pair would orphan the question. */
async function persistPair(
  m: Member,
  message: string,
  reply: string,
  executed: Executed | null,
  threadId: string | null,
  reasoning: string,
  sources: { label: string; url?: string }[],
): Promise<{ user: string | null; assistant: string | null }> {
  const now = Date.now()
  const { data: u, error: ue } = await turns(m).insert({
    user_id: m.userId,
    org_id: m.orgId,
    role: 'user',
    content: message,
    thread_id: threadId,
    created_at: new Date(now).toISOString(),
  }).select('id').single()
  if (ue || !u) return { user: null, assistant: null }
  const userId = (u as { id: string }).id
  const { data: a, error: ae } = await turns(m).insert({
    user_id: m.userId,
    org_id: m.orgId,
    role: 'assistant',
    content: reply,
    action: executed,
    thread_id: threadId,
    reasoning: reasoning || null,
    sources: sources.length > 0 ? sources : null,
    created_at: new Date(now + 1).toISOString(),
  }).select('id').single()
  if (ae || !a) {
    await turns(m).delete().eq('id', userId).eq('user_id', m.userId)
    return { user: null, assistant: null }
  }
  if (threadId) {
    await m.db.from('press_chat_threads').update({ title: message.slice(0, 80) }).eq('id', threadId)
      .eq('user_id', m.userId).is('title', null)
  }
  return { user: userId, assistant: (a as { id: string }).id }
}

/* ── react ─────────────────────────────────────────────────────────────── */

/** One ambient line, at most one per 90 s (the claim's own burst window);
    throttled, refused or failed resolves `{reply: null}` with a 200 so a
    reaction never blocks the write it answers. */
export async function react(deps: Deps, m: Member, body: Body, lang: Lang): Promise<Response> {
  const event = parseReactEvent(body.event)
  if (!event) return fail('bad_event', 400)
  const quiet = json({ reply: null, message_id: null })
  const out = await withModel(deps, m, ROUTES.ai, 'react', async (mt) => {
    const desk = await loadDesk(m, lang)
    const r = await mt.call({
      messages: [{ role: 'user', content: reactPrompt(event, desk.ctx, lang) }],
      maxTokens: 160,
      temperature: 0.5,
    })
    if (!r.ok) return fail('upstream', 502)
    const draft = r.completion.text.trim()
    if (!draft) return fail('empty', 502)
    const reply = detectFlags(draft, lang).length > 0 ? REACT_FALLBACK[lang] : draft
    const { data } = await turns(m).insert({
      user_id: m.userId,
      org_id: m.orgId,
      role: 'assistant',
      content: reply,
    })
      .select('id').single()
    return json({ reply, message_id: (data as { id?: string } | null)?.id ?? null })
  }, { burstWindowSeconds: 90, burstLimit: 1 })
  return out instanceof Response && out.status === 200 ? out : quiet
}
