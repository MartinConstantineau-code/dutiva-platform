import 'jsr:@supabase/functions-js/edge-runtime.d.ts'
import { readJsonObjectAtMost } from '../_shared/httpBody.ts'
import { createClient } from 'npm:@supabase/supabase-js@2'
import type { SupabaseClient as SbClient } from 'npm:@supabase/supabase-js@2'
import type { Database } from '../_shared/database.types.ts'
import {
  postChatCompletion,
  readUpstreamCompletion,
  readUpstreamErrorText,
  readUpstreamJson,
  resolveApiKey,
  routeBodyExtras,
  routeMaxTokens,
} from '../_shared/modelUpstream.ts'
import { createReplyDeltaExtractor } from '../_shared/replyDelta.ts'
import { isInternalDutivaAccount } from '../_shared/adminAccess.ts'
import {
  systemPrompt,
  buildCandidateRepairNote,
  buildUserMessage,
  CANDIDATE_FALLBACK_EN,
  CANDIDATE_FALLBACK_FR,
  candidateChatPrompt,
  candidateChatSources,
  detectCandidateFlags,
  parseCandidateChatReply,
  parseModelResponse,
  validateAuthHeader,
  validateFeature,
  validatePayload,
  type AiFeature,
  type CandidateChatContext,
} from './handlers.ts'
import { findCandidateModelRoute } from './modelRoute.ts'
import { makeCorsHeaders, withCors } from '../_shared/cors.ts'
import { CRISIS_WINDOW } from '../_shared/crisis.ts'
import { claireCrisis } from './crisis.ts'
import {
  formatWebResultsBlock,
  mergeSources,
  webSearch,
  webSources,
  type WebResult,
} from '../_shared/webSearch.ts'

/**
 * Candidate-ai edge function — optional AI features for the candidate portal
 * (resume tailoring, cover letter generation, match scoring, interview prep)
 * plus the conversational surface (kind 'chat') — Claire, the search coach.
 *
 *   { kind: 'chat', message, lang? }        → { reply, assistantId }
 *     (a crisis turn: HR's fixed reply with 988, `crisis: true`, no model)
 *   { kind: 'chat_history', limit?, before?, threadId? } → { turns }
 *   { kind: 'chat_threads' }              → { threads } — named conversations
 *   { kind: 'chat_thread_new' }           → { thread } — starts a named one
 *   { kind: 'chat_regenerate', threadId? } → same payload as 'chat'
 *                                             — re-runs the thread's last
 *                                             user turn after deleting the
 *                                             old pair (costs a daily call).
 *   { kind: 'chat_clear', threadId? }     → { cleared: true }
 *   { kind: 'chat_feedback', messageId, rating, reason? } → { ok }
 *                                             — rating -1 may carry a short
 *                                             `reason` so a downvote says why.
 *
 * `stream: true` on chat switches the response to text/event-stream — same
 * contract as the other portal functions: delta events carry reply text,
 * one done event carries the parsed payload + persisted row id.
 *
 * Unlike advisor-chat this is a free B2C surface: no retrieval/grounding, no
 * memory extraction, no commercial metering — but it still calls a paid model,
 * so each user gets a fixed number of calls per UTC day via
 * claim_candidate_ai_call (migration 0165). Auth follows the same bearer-JWT
 * pattern as the other dutiva-* functions. The model route is looked up in
 * ai_model_routes (route_key `candidate_ai`), falling back to `advisor_chat`
 * when the dedicated route is not configured.
 */

const corsHeaders = makeCorsHeaders()

function json(body: unknown, status = 200, extraHeaders: Record<string, string> = {}) {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...corsHeaders(), 'Content-Type': 'application/json', ...extraHeaders },
  })
}

type SupabaseClient = SbClient<Database>

interface ServerConfig {
  supabaseUrl: string
  anonKey: string
  serviceRoleKey: string
}

interface ModelProvider {
  id: string
  provider_key: string
  base_url: string
  secret_ref: string | null
  status: string
}

interface ModelRoute {
  model_name: string
  config: { max_tokens?: number; temperature?: number } | null
}

interface ActiveModelRoute {
  route: ModelRoute
  provider: ModelProvider
}

interface Completion {
  choices?: { message?: { content?: string } }[]
  usage?: { prompt_tokens?: number; completion_tokens?: number; total_tokens?: number }
}

function serverConfig(): ServerConfig | Response {
  const supabaseUrl = Deno.env.get('SUPABASE_URL')
  const anonKey = Deno.env.get('SUPABASE_ANON_KEY')
  const serviceRoleKey = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')
  if (!supabaseUrl || !anonKey || !serviceRoleKey) {
    return json({ error: 'Server configuration missing' }, 500)
  }
  return { supabaseUrl, anonKey, serviceRoleKey }
}

async function authenticateRequest(
  req: Request,
  config: ServerConfig,
): Promise<{ user: { id: string; email: string | null }; adminClient: SupabaseClient } | Response> {
  const authCheck = validateAuthHeader(req.headers.get('Authorization'))
  if (!authCheck.ok) return json({ error: authCheck.error }, 401)

  const userClient = createClient<Database>(config.supabaseUrl, config.anonKey, {
    global: { headers: { Authorization: `Bearer ${authCheck.value}` } },
  })
  const { data: userData, error: userError } = await userClient.auth.getUser(authCheck.value)
  const user = userData?.user
  if (userError || !user) return json({ error: 'Invalid user token' }, 401)

  return {
    user: { id: user.id, email: user.email ?? null },
    adminClient: createClient<Database>(config.supabaseUrl, config.serviceRoleKey),
  }
}

async function activeModelRoute(adminClient: SupabaseClient): Promise<ActiveModelRoute | Response> {
  const found = await findCandidateModelRoute(adminClient)
  if ('error' in found) {
    return json({ error: found.error }, found.error === 'cloud_off' ? 503 : 500)
  }
  return found
}

async function callModel(
  route: ModelRoute,
  provider: ModelProvider,
  systemPrompt: string,
  userMessage: string,
): Promise<{ completion: Completion } | Response> {
  const keyResult = resolveApiKey(provider.secret_ref, (name) => Deno.env.get(name))
  if ('missingSecret' in keyResult) {
    return json({ error: `Missing secret ${keyResult.missingSecret}` }, 500)
  }

  try {
    const upstream = await postChatCompletion(provider, keyResult.apiKey, {
      model: route.model_name,
      messages: [
        { role: 'system', content: systemPrompt },
        { role: 'user', content: userMessage },
      ],
      max_tokens: route.config?.max_tokens ?? 1024,
      ...(typeof route.config?.temperature === 'number'
        ? { temperature: route.config.temperature }
        : {}),
      ...routeBodyExtras(route.config),
    })
    if (!upstream.ok) {
      const errText = await readUpstreamErrorText(upstream)
      console.error('candidate-ai: upstream error', upstream.status, errText.slice(0, 500))
      return json({ error: 'The AI service is temporarily unavailable.' }, 502)
    }
    return { completion: (await readUpstreamJson(upstream)) as Completion }
  } catch (error) {
    console.error('candidate-ai: model call failed', error)
    return json({ error: 'The AI service is temporarily unavailable.' }, 502)
  }
}

/** One Server-Sent-Events channel: send() emits `data: {…}` events, close()
    ends the stream. The pump runs after the Response is already returned —
    same helper the other portal functions carry locally. */
function sseChannel() {
  const ts = new TransformStream<Uint8Array, Uint8Array>()
  const writer = ts.writable.getWriter()
  const encoder = new TextEncoder()
  return {
    response: new Response(ts.readable, {
      headers: {
        'Content-Type': 'text/event-stream; charset=utf-8',
        'Cache-Control': 'no-cache',
      },
    }),
    send: (event: Record<string, unknown>) => {
      void writer.write(encoder.encode(`data: ${JSON.stringify(event)}\n\n`))
    },
    close: () => {
      void writer.close()
    },
  }
}

/* ── kind 'chat' ──────────────────────────────────────────────────────────
   Claire, the search coach — answers over the caller's own portal rows plus
   the last CHAT_HISTORY turns, and writes nothing: applying stays on the
   apply page, profile edits on the profile page, agent settings on the
   agent card. Both turns persist to candidate_chat_messages. */

const CHAT_HISTORY = 20
/* Reasoning streams live while the call runs — a fuller coaching answer
   legitimately needs more than 45s. */
const UPSTREAM_TIMEOUT_MS = 120_000

/** The candidate's own rows, flattened to the shape the prompt builder
    wants. Applications join their posting title/org through
    public_job_postings — the same two-step the client API does, since the
    FK there points at the internal table and the view is the public face. */
async function loadChatContext(
  adminClient: SupabaseClient,
  userId: string,
): Promise<CandidateChatContext> {
  const { data: profile } = await adminClient
    .from('candidate_profiles')
    .select(
      'id, name, headline, current_role, summary, location, years_experience, work_authorization, resume_text',
    )
    .eq('user_id', userId)
    .maybeSingle()

  const [appsRes, jobsRes, agentRes] = await Promise.all([
    profile
      ? adminClient
          .from('candidate_applications')
          .select('job_posting_id, status, ai_match_score, applied_at')
          .eq('candidate_id', profile.id)
          .order('applied_at', { ascending: false })
          .limit(15)
      : Promise.resolve({ data: [] }),
    profile
      ? adminClient
          .from('candidate_discovered_jobs')
          .select('title, company, location, match_score, status, url, apply_url')
          .eq('candidate_id', profile.id)
          .order('discovered_at', { ascending: false })
          .limit(15)
      : Promise.resolve({ data: [] }),
    adminClient
      .from('candidate_agent_settings')
      .select('enabled, autonomy, keywords, locations')
      .eq('user_id', userId)
      .maybeSingle(),
  ])

  const appRows = appsRes.data ?? []
  const postingIds = [...new Set(appRows.map((r) => r.job_posting_id))]
  const postings = new Map<string, { title: string | null; organization_name: string | null; location: string | null }>()
  if (postingIds.length > 0) {
    const { data: postingRows } = await adminClient
      .from('public_job_postings')
      .select('id, title, organization_name, location')
      .in('id', postingIds)
    for (const p of postingRows ?? []) {
      if (p.id) {
        postings.set(p.id, {
          title: p.title,
          organization_name: p.organization_name,
          location: p.location,
        })
      }
    }
  }

  return {
    profile: profile
      ? {
          name: profile.name,
          headline: profile.headline,
          current_role: profile.current_role,
          summary: profile.summary,
          location: profile.location,
          years_experience: profile.years_experience,
          work_authorization: profile.work_authorization,
          resume_text: profile.resume_text,
        }
      : null,
    applications: appRows.map((r) => ({
      postingId: r.job_posting_id,
      title: postings.get(r.job_posting_id)?.title ?? null,
      organization: postings.get(r.job_posting_id)?.organization_name ?? null,
      location: postings.get(r.job_posting_id)?.location ?? null,
      status: r.status,
      match_score: r.ai_match_score,
      applied_at: r.applied_at,
    })),
    discoveredJobs: (jobsRes.data ?? []).map((j) => ({
      title: j.title,
      company: j.company,
      location: j.location,
      match_score: j.match_score,
      status: j.status,
      url: j.url ?? '',
      apply_url: j.apply_url ?? null,
    })),
    agent: agentRes.data
      ? {
          enabled: agentRes.data.enabled === true,
          autonomy: agentRes.data.autonomy,
          keywords: agentRes.data.keywords,
          locations: agentRes.data.locations,
        }
      : null,
  }
}

/* Persist both turns — history is server-side so the next device/session
   sees the same conversation. The assistant id goes back so the client can
   attach feedback to it. */
async function persistChatTurns(
  adminClient: SupabaseClient,
  userId: string,
  message: string,
  reply: string,
  threadId: string | null,
  reasoning: string,
  sources: { label: string; url?: string }[],
): Promise<{ assistantId: string | null }> {
  const nowIso = new Date().toISOString()
  await adminClient
    .from('candidate_chat_messages')
    .insert({
      user_id: userId,
      role: 'user',
      content: message,
      thread_id: threadId,
      created_at: nowIso,
    })
  const { data: assistantRow } = await adminClient
    .from('candidate_chat_messages')
    .insert({
      user_id: userId,
      role: 'assistant',
      content: reply,
      thread_id: threadId,
      reasoning: reasoning || null,
      sources: sources.length > 0 ? sources : null,
      created_at: new Date(Date.parse(nowIso) + 1).toISOString(),
    })
    .select('id')
    .single()
  /* A named thread takes its title from the first user message — set only
     while the title is still null, so a later turn never renames it. */
  if (threadId) {
    await adminClient
      .from('candidate_chat_threads')
      .update({ title: message.slice(0, 80) })
      .eq('id', threadId)
      .eq('user_id', userId)
      .is('title', null)
  }
  return { assistantId: assistantRow?.id ?? null }
}

/* ── a crisis turn ────────────────────────────────────────────────────────
   Checked before the daily rail and before any model (dutiva-platform
   ADR-0022, decision 8): the candidate's words this turn and their last
   few turns in the thread. A crisis turn gets HR's fixed reply with 988
   and no model runs; both turns persist like any other, so the thread
   reads the same everywhere and a "yes" on the next turn is still read
   against it. Returns null for an ordinary turn. */
async function answerIfCrisis(
  adminClient: SupabaseClient,
  userId: string,
  message: string,
  lang: 'en' | 'fr',
  stream: boolean,
  threadId: string | null,
  opts?: { excludeIds?: string[]; afterPersist?: () => Promise<void> },
): Promise<Response | null> {
  let q = adminClient
    .from('candidate_chat_messages')
    .select('content')
    .eq('user_id', userId)
    .eq('role', 'user')
  q = threadId === null ? q.is('thread_id', null) : q.eq('thread_id', threadId)
  if (opts?.excludeIds?.length) q = q.not('id', 'in', `(${opts.excludeIds.join(',')})`)
  const { data, error } = await q
    .order('created_at', { ascending: false })
    .limit(Math.max(1, CRISIS_WINDOW - 1))
  /* Fail closed: an unreadable thread reads this turn alone, never "no
     crisis" for the turn itself. */
  const earlier = error ? [] : (data ?? []).map((r) => String(r.content ?? ''))
  const crisis = claireCrisis(message, earlier, lang)
  if (!crisis) return null
  const { assistantId } = await persistChatTurns(
    adminClient,
    userId,
    message,
    crisis.reply,
    threadId,
    '',
    [],
  )
  if (opts?.afterPersist) {
    try {
      await opts.afterPersist()
    } catch (e) {
      console.warn('afterPersist cleanup failed', e)
    }
  }
  const done = {
    reply: crisis.reply,
    assistantId,
    suggests: [],
    reasoning: null,
    sources: [],
    crisis: true,
    others: crisis.others,
  }
  if (!stream) return json(done)
  const sse = sseChannel()
  sse.send({ type: 'delta', text: crisis.reply })
  sse.send({ type: 'done', ...done })
  sse.close()
  return sse.response
}

/** One conversational turn. The reply contract is the portal-standard
    {"reply":"…"} JSON object so createReplyDeltaExtractor can stream the
    text without the envelope. */
async function runChat(
  adminClient: SupabaseClient,
  userId: string,
  message: string,
  lang: 'en' | 'fr',
  stream: boolean,
  advice: boolean,
  threadId: string | null = null,
  opts?: {
    /** Message-row ids this reply supersedes — excluded from the history
        window so a stale answer can't anchor a re-ask. */
    excludeIds?: string[]
    /** Cleanup that may only run once the fresh pair persists — a
        regenerate's stale-pair delete lives here so a failed call loses
        nothing. */
    afterPersist?: () => Promise<void>
  },
): Promise<Response> {
  const activeRoute = await activeModelRoute(adminClient)
  if (activeRoute instanceof Response) return activeRoute

  /* Context history scopes to the same thread — a named conversation must
     not leak turns from the default one into the model window. */
  let histQuery = adminClient
    .from('candidate_chat_messages')
    .select('role, content')
    .eq('user_id', userId)
  histQuery = threadId === null
    ? histQuery.is('thread_id', null)
    : histQuery.eq('thread_id', threadId)
  if (opts?.excludeIds?.length) {
    histQuery = histQuery.not('id', 'in', `(${opts.excludeIds.join(',')})`)
  }
  const runAfterPersist = async () => {
    if (!opts?.afterPersist) return
    try {
      await opts.afterPersist()
    } catch (e) {
      console.warn('afterPersist cleanup failed', e)
    }
  }
  const [ctx, { data: historyRows, error: histError }] = await Promise.all([
    loadChatContext(adminClient, userId),
    histQuery.order('created_at', { ascending: false }).limit(CHAT_HISTORY),
  ])
  if (histError) return json({ error: histError.message }, 500)

  const history = ((historyRows ?? []) as { role: string; content: string }[])
    .reverse()
    .map((r) => ({
      role: r.role === 'assistant' ? ('assistant' as const) : ('user' as const),
      content: r.content.slice(0, 1500),
    }))

  const keyResult = resolveApiKey(activeRoute.provider.secret_ref, (name) => Deno.env.get(name))
  if ('missingSecret' in keyResult) {
    return json({ error: `Missing secret ${keyResult.missingSecret}` }, 500)
  }

  const baseMessages = [
    candidateChatPrompt(ctx, lang, { advice }),
    ...history,
    { role: 'user' as const, content: message },
  ]
  const extras = routeBodyExtras(activeRoute.route.config)

  /* One upstream call, repeatable — round two carries the live search
     results the model asked for, injected as clearly-marked untrusted
     context; the boundary repair round appends the flagged draft and the
     correction note. */
  const callUpstream = (
    web: { query: string; results: WebResult[] } | null,
    streamIt: boolean,
    extra: typeof baseMessages = [],
  ) => {
    const messages: typeof baseMessages = [...baseMessages]
    if (web) {
      messages.push({
        role: 'system',
        content: web.results.length > 0
          ? formatWebResultsBlock(web.query, web.results, lang)
          : lang === 'fr'
            ? `La recherche web pour « ${web.query} » n'a rien retourné — dis-le plutôt que d'inventer.`
            : `The web search for "${web.query}" returned nothing — say so rather than invent.`,
      })
    }
    messages.push(...extra)
    return postChatCompletion(
      activeRoute.provider,
      keyResult.apiKey,
      {
        model: activeRoute.route.model_name,
        messages,
        /* Reasoning params from the route share this budget — headroom so a
           thinking pass can't starve the reply. */
        max_tokens: routeMaxTokens(activeRoute.route.config, 3000),
        temperature: 0.4,
        stream: streamIt,
        ...extras,
      },
      UPSTREAM_TIMEOUT_MS,
    )
  }

  /* One round → parsed reply + reasoning. The streamed read emits reply
     deltas through a fresh per-round extractor and reasoning live. */
  const readRound = async (
    upstream: Response,
    onDelta?: (piece: string) => void,
    onReasoning?: (piece: string) => void,
  ): Promise<{
    parsed: { reply: string; suggests: string[]; search: string | null } | null
    reasoning: string
  }> => {
    if (onDelta || onReasoning) {
      const extractor = createReplyDeltaExtractor()
      const { text, reasoning } = await readUpstreamCompletion(
        upstream,
        (piece) => {
          const visible = extractor.push(piece)
          if (visible) onDelta?.(visible)
        },
        (piece) => onReasoning?.(piece),
      )
      return { parsed: parseCandidateChatReply(text), reasoning }
    }
    const completion = (await readUpstreamJson(upstream)) as {
      choices?: { message?: { content?: string; reasoning_content?: string } }[]
    }
    const msg = completion?.choices?.[0]?.message ?? {}
    return {
      parsed: parseCandidateChatReply(typeof msg.content === 'string' ? msg.content : null),
      reasoning: typeof msg.reasoning_content === 'string' ? msg.reasoning_content : '',
    }
  }

  /* Post-generation boundary — runs on every reply, either tier.
     Promised outcomes and talking-someone-out-of-applying are never in
     scope; the personal verdict on their chances or materials is
     external-only. Flag → one non-streamed repair round → still flagged
     → fixed fallback; suggests drop with the drifted payload. */
  const screenReply = async (draft: {
    reply: string
    suggests: string[]
    search: string | null
  }): Promise<{ reply: { reply: string; suggests: string[]; search: string | null }; reasoning: string }> => {
    const flags = detectCandidateFlags(draft.reply, lang, advice)
    if (flags.length === 0) return { reply: draft, reasoning: '' }
    console.warn('candidate-ai reply crossed a coach line', JSON.stringify(flags))
    try {
      const res = await callUpstream(null, false, [
        {
          role: 'assistant',
          content: JSON.stringify({ reply: draft.reply, suggests: draft.suggests ?? [] }),
        },
        { role: 'user', content: buildCandidateRepairNote(flags, advice) },
      ])
      if (res.ok) {
        const round = await readRound(res)
        if (
          round.parsed &&
          round.parsed.reply !== '' &&
          detectCandidateFlags(round.parsed.reply, lang, advice).length === 0
        ) {
          return { reply: round.parsed, reasoning: round.reasoning }
        }
      }
    } catch (e) {
      console.warn('candidate-ai repair call failed; suppressing flagged reply', e)
    }
    console.warn('candidate-ai boundary-flagged reply suppressed', JSON.stringify(flags))
    return {
      reply: {
        ...draft,
        reply: lang === 'fr' ? CANDIDATE_FALLBACK_FR : CANDIDATE_FALLBACK_EN,
        suggests: [],
        search: null,
      },
      reasoning: '',
    }
  }

  if (stream) {
    /* SSE out, SSE in — only the reply text streams through; the JSON
       envelope never reaches the bubble. The done event carries the reply
       + the persisted assistant row id. */
    const sse = sseChannel()
    void (async () => {
      try {
        let reasoning = ''
        let webResults: WebResult[] = []
        const res1 = await callUpstream(null, true)
        if (!res1.ok) {
          const errText = await readUpstreamErrorText(res1)
          console.error('candidate-ai chat: upstream error', res1.status, errText.slice(0, 500))
          sse.send({ type: 'error', error: 'The AI service is temporarily unavailable.', code: 'upstream' })
          return
        }
        /* Reply text no longer streams mid-flight: each round buffers so
           the boundary screen sees the whole reply before a word reaches
           the bubble, then the screened reply leaves as one delta.
           Reasoning still streams live to the thinking panel. */
        let round = await readRound(
          res1,
          undefined,
          (piece) => sse.send({ type: 'reasoning', text: piece }),
        )
        reasoning = round.reasoning
        let parsed = round.parsed
        /* Search hop — the model may hold its answer for one live-web
           query; round two must reply for real. */
        if (parsed && parsed.reply === '' && parsed.search) {
          sse.send({ type: 'status', code: 'web_search' })
          webResults = await webSearch(parsed.search)
          const res2 = await callUpstream({ query: parsed.search, results: webResults }, true)
          if (!res2.ok) {
            sse.send({ type: 'error', error: 'The AI service is temporarily unavailable.', code: 'upstream' })
            return
          }
          round = await readRound(
            res2,
            undefined,
            (piece) => sse.send({ type: 'reasoning', text: piece }),
          )
          if (round.reasoning) reasoning += `\n\n${round.reasoning}`
          parsed = round.parsed
        }
        if (!parsed || parsed.reply === '') {
          sse.send({ type: 'error', error: 'Model returned no usable reply', code: 'unparseable' })
          return
        }
        const screened = await screenReply(parsed)
        parsed = screened.reply
        if (screened.reasoning) reasoning += `\n\n${screened.reasoning}`
        sse.send({ type: 'delta', text: parsed.reply })
        const sources = mergeSources(candidateChatSources(ctx, parsed.reply), webSources(webResults))
        const { assistantId } = await persistChatTurns(
          adminClient,
          userId,
          message,
          parsed.reply,
          threadId,
          reasoning,
          sources,
        )
        await runAfterPersist()
        sse.send({
          type: 'done',
          reply: parsed.reply,
          assistantId,
          suggests: parsed.suggests,
          reasoning: reasoning || null,
          sources,
        })
      } catch (e) {
        sse.send({ type: 'error', error: e instanceof Error ? e.message : 'stream failed' })
      } finally {
        sse.close()
      }
    })()
    return sse.response
  }

  let reasoning = ''
  let webResults: WebResult[] = []
  let res1: Response
  try {
    res1 = await callUpstream(null, false)
  } catch (error) {
    console.error('candidate-ai chat: model call failed', error)
    return json({ error: 'The AI service is temporarily unavailable.' }, 502)
  }
  if (!res1.ok) {
    const errText = await readUpstreamErrorText(res1)
    console.error('candidate-ai chat: upstream error', res1.status, errText.slice(0, 500))
    return json({ error: 'The AI service is temporarily unavailable.' }, 502)
  }
  let round = await readRound(res1)
  reasoning = round.reasoning
  let parsed = round.parsed
  if (parsed && parsed.reply === '' && parsed.search) {
    webResults = await webSearch(parsed.search)
    let res2: Response
    try {
      res2 = await callUpstream({ query: parsed.search, results: webResults }, false)
    } catch (error) {
      console.error('candidate-ai chat: model call failed', error)
      return json({ error: 'The AI service is temporarily unavailable.' }, 502)
    }
    if (!res2.ok) return json({ error: 'The AI service is temporarily unavailable.' }, 502)
    round = await readRound(res2)
    if (round.reasoning) reasoning += `\n\n${round.reasoning}`
    parsed = round.parsed
  }
  if (!parsed || parsed.reply === '') {
    return json({ error: 'Model returned no usable reply', code: 'unparseable' }, 502)
  }
  const screened = await screenReply(parsed)
  parsed = screened.reply
  if (screened.reasoning) reasoning += `\n\n${screened.reasoning}`
  const sources = mergeSources(candidateChatSources(ctx, parsed.reply), webSources(webResults))
  const { assistantId } = await persistChatTurns(
    adminClient,
    userId,
    message,
    parsed.reply,
    threadId,
    reasoning,
    sources,
  )
  await runAfterPersist()
  return json({
    reply: parsed.reply,
    assistantId,
    suggests: parsed.suggests,
    reasoning: reasoning || null,
    sources,
  })
}

/* Daily rail — one atomic counter row per user per day, claimed before the
   model call so a timed-out call still counts. A refusal is a wait, not a
   paywall: the client maps the 429 to a localized "try again tomorrow".
   Internal @dutiva.ca accounts skip it, same as every other staff surface
   (see _shared/adminAccess.ts). Returns a Response on failure, null on a
   successful claim or an uncapped internal caller. */
async function claimDailyCall(
  adminClient: SupabaseClient,
  userId: string,
  internal: boolean,
): Promise<Response | null> {
  if (internal) return null
  const { data: underLimit, error: claimError } = await adminClient.rpc('claim_candidate_ai_call', {
    p_user_id: userId,
  })
  if (claimError) {
    console.error('candidate-ai: usage claim failed', claimError)
    return json({ error: 'Usage check failed' }, 500)
  }
  if (!underLimit) {
    return json({ error: 'Daily AI limit reached', code: 'daily_limit' }, 429)
  }
  return null
}

/* Hard outer transport bound for this endpoint's JSON envelope. Legitimate
   fields are bounded by the endpoint's own validation; this is an
   edge-memory ceiling, not input policy. */
export const CANDIDATE_AI_REQUEST_LIMIT = 64 * 1024

const handler = async (req: Request) => {
  if (req.method === 'OPTIONS') return new Response('ok', { headers: corsHeaders(req) })
  if (req.method !== 'POST') return json({ error: 'Method not allowed' }, 405)

  const config = serverConfig()
  if (config instanceof Response) return config

  const authenticated = await authenticateRequest(req, config)
  if (authenticated instanceof Response) return authenticated

  /* Internal-staff tier — a verified @dutiva.ca sign-in loosens the chat
     register from generic coaching to direct advice, and skips the daily
     rail. It changes what the model may say and how often, never what rows
     it may write — Claire has no write surface at all. */
  const internal = isInternalDutivaAccount(authenticated.user.email)

  /* Parse request body */
  const body = await readJsonObjectAtMost(req, CANDIDATE_AI_REQUEST_LIMIT)
  if (body === null) return json({ error: 'request_too_large' }, 413)
  const lang = body['lang'] === 'fr' ? 'fr' : 'en'
  const stream = body['stream'] === true
  const kind = typeof body['kind'] === 'string' ? body['kind'] : ''

  /* Named conversations — threadId scopes chat/history/clear/regenerate.
     NULL is the default conversation: existing rows carry thread_id NULL
     and stay visible with no backfill. A supplied threadId must be a uuid
     the caller owns. */
  const rawThread = body['threadId']
  let threadId: string | null = null
  if (rawThread !== undefined && rawThread !== null) {
    if (
      typeof rawThread !== 'string' ||
      !/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(rawThread)
    ) {
      return json({ error: 'threadId must be a uuid' }, 400)
    }
    const { data: owned } = await authenticated.adminClient
      .from('candidate_chat_threads')
      .select('id')
      .eq('id', rawThread)
      .eq('user_id', authenticated.user.id)
      .maybeSingle()
    if (!owned) return json({ error: 'Unknown thread' }, 404)
    threadId = rawThread
  }

  if (kind === 'chat_threads') {
    const { data, error } = await authenticated.adminClient
      .from('candidate_chat_threads')
      .select('id, title, created_at')
      .eq('user_id', authenticated.user.id)
      .order('created_at', { ascending: true })
    if (error) return json({ error: error.message }, 500)
    return json({ threads: data ?? [] })
  }
  if (kind === 'chat_thread_new') {
    const { count, error: countError } = await authenticated.adminClient
      .from('candidate_chat_threads')
      .select('id', { count: 'exact', head: true })
      .eq('user_id', authenticated.user.id)
    if (countError) return json({ error: countError.message }, 500)
    if ((count ?? 0) >= 200) return json({ error: 'thread_limit', code: 'thread_limit' }, 429)
    const { data, error } = await authenticated.adminClient
      .from('candidate_chat_threads')
      .insert({ user_id: authenticated.user.id, title: null })
      .select('id, title, created_at')
      .single()
    if (error) return json({ error: error.message }, 500)
    return json({ thread: data })
  }

  /* History read/clear/feedback need no model and cost no rail — they run
     through this function so the table's only writer is this code path; RLS
     leaves the client read-only (migration 0271). */
  if (kind === 'chat_history') {
    const limit =
      typeof body['limit'] === 'number' && Number.isInteger(body['limit'])
        ? Math.min(Math.max(body['limit'], 1), 120)
        : 60
    /* `before` pages older turns — the client passes the oldest loaded
       turn's created_at; without it the newest `limit` rows come back. */
    const before = typeof body['before'] === 'string' && body['before'] ? body['before'] : null
    let q = authenticated.adminClient
      .from('candidate_chat_messages')
      .select('id, role, content, reasoning, sources, feedback, feedback_reason, created_at')
      .eq('user_id', authenticated.user.id)
    q = threadId === null ? q.is('thread_id', null) : q.eq('thread_id', threadId)
    if (before) q = q.lt('created_at', before)
    const { data, error } = await q.order('created_at', { ascending: false }).limit(limit)
    if (error) return json({ error: error.message }, 500)
    return json({ turns: (data ?? []).reverse() })
  }
  if (kind === 'chat_clear') {
    let q = authenticated.adminClient
      .from('candidate_chat_messages')
      .delete()
      .eq('user_id', authenticated.user.id)
    q = threadId === null ? q.is('thread_id', null) : q.eq('thread_id', threadId)
    const { error } = await q
    if (error) return json({ error: error.message }, 500)
    return json({ cleared: true })
  }
  if (kind === 'chat_feedback') {
    const messageId = typeof body['messageId'] === 'string' ? body['messageId'] : ''
    const rating = body['rating']
    if (
      !/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(messageId) ||
      (rating !== 1 && rating !== -1 && rating !== 0 && rating !== null)
    ) {
      return json({ error: 'messageId (uuid) and rating (-1|0|1) required' }, 400)
    }
    /* A downvote may carry a one-tap reason; anything else clears it. */
    const reason =
      typeof body['reason'] === 'string' ? body['reason'].trim().slice(0, 80) : ''
    const { error } = await authenticated.adminClient
      .from('candidate_chat_messages')
      .update({
        feedback: rating === 0 || rating === null ? null : rating,
        feedback_reason: rating === -1 ? (reason || null) : null,
      })
      .eq('id', messageId)
      .eq('user_id', authenticated.user.id)
      .eq('role', 'assistant')
    if (error) return json({ error: error.message }, 500)
    return json({ ok: true })
  }
  if (kind === 'chat') {
    const message =
      typeof body['message'] === 'string' ? body['message'].trim().slice(0, 1200) : ''
    if (!message) return json({ error: 'message is required' }, 400)
    const crisisTurn = await answerIfCrisis(
      authenticated.adminClient,
      authenticated.user.id,
      message,
      lang,
      stream,
      threadId,
    )
    if (crisisTurn) return crisisTurn
    const railRefusal = await claimDailyCall(
      authenticated.adminClient,
      authenticated.user.id,
      internal,
    )
    if (railRefusal) return railRefusal
    return await runChat(
      authenticated.adminClient,
      authenticated.user.id,
      message,
      lang,
      stream,
      internal,
      threadId,
    )
  }
  if (kind === 'chat_regenerate') {
    /* Re-ask the thread's last user turn — the stale pair leaves the
       history window but only deletes on success. A real model call, so
       the daily rail claims the same way, after the crisis check. */
    let q = authenticated.adminClient
      .from('candidate_chat_messages')
      .select('id, role, content')
      .eq('user_id', authenticated.user.id)
    q = threadId === null ? q.is('thread_id', null) : q.eq('thread_id', threadId)
    const { data: lastTwo, error } = await q
      .order('created_at', { ascending: false })
      .limit(2)
    if (error) return json({ error: error.message }, 500)
    const latest = lastTwo?.[0]
    const prev = lastTwo?.[1]
    if (!latest || latest.role !== 'assistant' || !prev || prev.role !== 'user') {
      return json({ error: 'Nothing to regenerate' }, 409)
    }
    const deleteStale = async () => {
      await authenticated.adminClient
        .from('candidate_chat_messages')
        .delete()
        .in('id', [latest.id, prev.id])
        .eq('user_id', authenticated.user.id)
    }
    const crisisAgain = await answerIfCrisis(
      authenticated.adminClient,
      authenticated.user.id,
      prev.content,
      lang,
      stream,
      threadId,
      { excludeIds: [latest.id, prev.id], afterPersist: deleteStale },
    )
    if (crisisAgain) return crisisAgain
    const regenRefusal = await claimDailyCall(
      authenticated.adminClient,
      authenticated.user.id,
      internal,
    )
    if (regenRefusal) return regenRefusal
    /* The stale pair is only EXCLUDED from the history window — the
       actual delete waits in afterPersist, after the fresh pair lands,
       so a failed call loses nothing. */
    return await runChat(
      authenticated.adminClient,
      authenticated.user.id,
      prev.content,
      lang,
      stream,
      internal,
      threadId,
      {
        excludeIds: [latest.id, prev.id],
        afterPersist: deleteStale,
      },
    )
  }

  const featureCheck = validateFeature(body['feature'])
  if (!featureCheck.ok) return json({ error: featureCheck.error }, 400)
  const feature: AiFeature = featureCheck.value

  const payloadCheck = validatePayload(feature, body['payload'])
  if (!payloadCheck.ok) return json({ error: payloadCheck.error }, 400)

  const railRefusal = await claimDailyCall(
    authenticated.adminClient,
    authenticated.user.id,
    internal,
  )
  if (railRefusal) return railRefusal

  /* Look up model route */
  const activeRoute = await activeModelRoute(authenticated.adminClient)
  if (activeRoute instanceof Response) return activeRoute

  /* Build prompt and call model */
  const language = payloadCheck.value.language
  const prompt = systemPrompt(feature, language)
  const userMessage = buildUserMessage(feature, payloadCheck.value)

  const modelResult = await callModel(
    activeRoute.route,
    activeRoute.provider,
    prompt,
    userMessage,
  )
  if (modelResult instanceof Response) return modelResult

  const content = modelResult.completion.choices?.[0]?.message?.content ?? ''
  if (!content) return json({ error: 'Empty response from model' }, 502)

  /* Parse the model response into the feature-specific shape */
  const parsed = parseModelResponse(feature, content)
  if (!parsed.ok) return json({ error: parsed.error }, 502)

  return json(parsed.value)
}

Deno.serve(async (req) => withCors(req, await handler(req)))