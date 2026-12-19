/**
 * mira-chat — the agent loop. Auth: member bearer token. Context is
 * consent-scoped (see context.ts). Tools are declared (see tools.ts).
 * Replies persist as chat messages with proposals in meta.
 *
 * POST { kind: 'chat', threadId, message, lang, timeZone? }
 * POST { kind: 'greeting', lang, timeZone? }  — arrival check-in line
 * POST { kind: 'letter', lang, timeZone? }    — the weekly letter
 * POST { kind: 'checkin_reflection', lang, mood, energy, sensoryLoad, note, timeZone? }
 *                                            — her line beside a saved
 *                                              check-in; nothing stored
 */
import { createClient } from 'npm:@supabase/supabase-js@2'
import type { SupabaseClient } from 'npm:@supabase/supabase-js@2'
import { buildContext } from './context.ts'
import { resolveProviders, runModel, runModelStream } from './providers.ts'
import type { ChatMessage } from './providers.ts'
import { PROMPT_VERSION, systemPrompt } from './prompt.ts'
import {
  CRISIS_MARK_WINDOW,
  crisisPromptBlock,
  dataBlock,
  detectCrisis,
  guardReply,
  inheritedCrisis,
} from './safety.ts'
import { isLegalQuestion } from './legal.ts'
import {
  admitChat,
  allowanceMeta,
  claimSettler,
  decideTurn,
  memberDay,
  memberTz,
  parseAllowanceConfig,
  validTz,
} from './allowance.ts'
import type { AllowanceMeta, Plan, SpendVerdict } from './allowance.ts'
import { prepareTurnSafety } from './chatSetup.ts'
import { emitFixedTurn, runChatTurn } from './chatStream.ts'
import { turnNote, turnRoutes } from './turn.ts'
import { checkinReflectionAsk, checkinReflectionBody } from './reflection.ts'
import type { ReflectionCheckin } from './reflection.ts'
import { executeTool, OUTSIDE_CANADA_TOOLS, TOOL_DEFS } from './tools.ts'
import { readJsonObjectAtMost } from '../_shared/httpBody.ts'
import { allow, LIMITS, RATE_LIMITED } from '../_shared/rateLimit.ts'
import {
  legacyProviderConfig,
  partsProviderConfig,
  validPermitId,
  voiceProviderRevision,
} from '../_shared/voicePermits.ts'
import {
  maxSentences,
  providerBaseUrl,
  sentenceTimeoutMs,
  totalTimeoutMs,
  voiceConfig,
} from '../portal-voice/speech/engine.ts'

const SUPABASE_URL = Deno.env.get('SUPABASE_URL')!
const SUPABASE_ANON_KEY = Deno.env.get('SUPABASE_ANON_KEY')!
const SUPABASE_SERVICE_ROLE_KEY = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!
// Covers the 120 s multipart speech budget with a small dispatch margin.
const VOICE_PERMIT_TTL_SECONDS = 150

const CORS = {
  'access-control-allow-origin': '*',
  'access-control-allow-headers': 'authorization, x-client-info, apikey, content-type',
}

const json = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), {
    status,
    headers: { ...CORS, 'content-type': 'application/json' },
  })

// The self-hosted rung decodes ~6 tok/s and prefills ~80 tok/s — each
// loop round re-sends the transcript. The loop's own bounds (tool
// rounds, the turn deadline, the tail hold) live in chatStream.ts.
// History budget — long pasted messages don't crowd out the record.
const HISTORY_MSG_CHARS = 1500
// Client-built context (glance numbers, device record) — data, capped.
const CLIENT_CTX_CHARS = 4000

/** Hard outer transport bound for one Mira request envelope. The useful
    payload is at most three data-URL images just under 4 MB each plus
    bounded text/context/routing fields; this is an edge-memory ceiling,
    not a message-length policy. */
export const MIRA_CHAT_REQUEST_LIMIT = 16 * 1024 * 1024

/** Safety telemetry — rule names and actions only, never message text. */
async function logSafety(
  db: SupabaseClient,
  userId: string,
  kind: string,
  detail: Record<string, unknown>,
) {
  await db
    .from('portal_ai_telemetry')
    .insert({
      user_id: userId,
      route: 'mira_safety',
      outcome: kind,
      detail: { ...detail, prompt: PROMPT_VERSION },
    })
    .then(
      () => undefined,
      () => undefined,
    )
}

/** Record the exact final non-safety text as speech authority. The RPC
    stores only its digest; a failure fails closed by simply producing no
    trusted speech identity. */
async function recordTrustedGenerated(
  db: SupabaseClient,
  userId: string,
  text: string,
  trustedTextId?: string,
  sourceMessageId?: string,
): Promise<string | undefined> {
  const { data, error } = await db.rpc('portal_voice_record_trusted_text', {
    p_user_id: userId,
    p_text: text,
    p_trusted_text_id: trustedTextId ?? null,
    p_source_message_id: sourceMessageId ?? null,
  })
  if (error) {
    console.error('portal_voice_record_trusted_text failed', error.message)
    return undefined
  }
  return typeof data === 'string' ? data : undefined
}

type VoiceIssueConfig =
  { error: Response } | { voice: string; providerConfig: Record<string, unknown> }

function voiceIssueConfig(route: unknown, lang: 'en' | 'fr'): VoiceIssueConfig {
  if (route === 'parts') {
    const config = voiceConfig(Deno.env)
    if (!config) return { error: json({ error: 'cloud_off' }, 503) }
    if (!config.langs.includes(lang)) return { error: json({ error: 'voice_not_configured' }, 503) }
    return {
      voice: config.id,
      providerConfig: partsProviderConfig({
        url: config.url,
        voice: config.id,
        langs: config.langs,
        maxSentences: maxSentences(Deno.env),
        sentenceTimeoutMs: sentenceTimeoutMs(Deno.env),
        totalTimeoutMs: totalTimeoutMs(Deno.env),
      }),
    }
  }
  if (route === 'legacy') {
    const url = providerBaseUrl(Deno.env.get('MIRA_TTS_URL'))
    const key = Deno.env.get('MIRA_TTS_KEY')
    if (!url || !key) return { error: json({ error: 'cloud_off' }, 503) }
    const voice = Deno.env.get('MIRA_TTS_VOICE') ?? 'alloy'
    return {
      voice,
      providerConfig: legacyProviderConfig({
        url,
        model: Deno.env.get('MIRA_TTS_MODEL') ?? 'tts-1',
        voice,
        format: Deno.env.get('MIRA_TTS_FORMAT') ?? 'mp3',
        timeoutMs: 60_000,
      }),
    }
  }
  return { error: json({ error: 'unknown voice route' }, 400) }
}

/** One SSE wire for a gate-decided turn — the member row, the fixed
    reply as her own message (never an error event), `done`. The same
    disconnect-tolerant emit the streamed path uses. */
function fixedTurnResponse(turn: {
  memberRowId?: string
  lang: 'en' | 'fr'
  kind: 'used_up' | 'paused' | 'crisis_limited' | 'invite_only'
  signal?: { self: boolean; others: boolean } | null
  torontoReset?: boolean
  allowance?: AllowanceMeta | null
  code?: string
  saveReply(content: string, meta: Record<string, unknown>): Promise<{ id?: string }>
  recordTrustedText?(content: string, messageId: string): Promise<unknown> | void
}): Response {
  const enc = new TextEncoder()
  const stream = new ReadableStream<Uint8Array>({
    async start(ctrl) {
      let open = true
      const emit = (o: unknown) => {
        if (!open) return
        try {
          ctrl.enqueue(enc.encode(`data: ${JSON.stringify(o)}\n\n`))
        } catch {
          open = false
        }
      }
      try {
        await emitFixedTurn({ emit, ...turn })
      } catch {
        emit({ type: 'error', error: 'mira_failed' })
      } finally {
        try {
          ctrl.close()
        } catch {
          /* client disconnected mid-stream */
        }
      }
    },
  })
  return new Response(stream, {
    headers: {
      ...CORS,
      'content-type': 'text/event-stream',
      'cache-control': 'no-cache',
      'access-control-expose-headers': 'x-mira-member-id',
      ...(turn.memberRowId ? { 'x-mira-member-id': turn.memberRowId } : {}),
    },
  })
}

export async function miraChatHandler(
  req: Request,
  makeClient: typeof createClient = createClient,
): Promise<Response> {
  if (req.method === 'OPTIONS') return new Response('ok', { headers: CORS })
  if (req.method !== 'POST') return json({ error: 'method not allowed' }, 405)

  const authHeader = req.headers.get('authorization')
  if (!authHeader) return json({ error: 'unauthorized' }, 401)

  // Who is calling — member auth via their token, then service client
  // for RLS-bypassed context assembly (consent scoping is ours, not RLS).
  // Explicit JWT — the global-headers authorization override breaks
  // GoTrue validation under current supabase-js@2 (verified live).
  const anon = makeClient(SUPABASE_URL, SUPABASE_ANON_KEY)
  const { data: userData } = await anon.auth.getUser(authHeader.replace(/^Bearer\s+/i, ''))
  const user = userData.user
  if (!user) return json({ error: 'unauthorized' }, 401)

  const db = makeClient(SUPABASE_URL, SUPABASE_SERVICE_ROLE_KEY)
  const { data: member } = await db
    .from('portal_members')
    .select('user_id, cloud_ai_consent_at, timezone')
    .eq('user_id', user.id)
    .maybeSingle()
  if (!member) return json({ error: 'not a member' }, 403)

  /* Sign-up is open; the cloud AI is invite-only (ADR-0011). Asked once,
     server side; an unreadable answer is "no" — the turn then gets
     Mira's fixed words, never a model. Safety never depends on it: a
     crisis turn without access still gets the fixed crisis reply. */
  const { data: aiData, error: aiErr } = await db.rpc('mira_ai_access', {
    uid: user.id,
  })
  const aiAccess = !aiErr && aiData === true

  const body = await readJsonObjectAtMost(req, MIRA_CHAT_REQUEST_LIMIT)
  if (body === null) return json({ error: 'request_too_large' }, 413)
  const kind = body.kind ?? 'chat'
  const lang = body.lang === 'fr' ? 'fr' : 'en'
  // The device carries its current IANA calendar zone for date interpretation.
  // A stored profile zone is only the fallback: travel must not rewrite the
  // member's today. The value is validated before any provider or context call.
  const requestTimeZone = body.timeZone === undefined || body.timeZone === null
    ? null
    : typeof body.timeZone === 'string'
      ? body.timeZone
      : ''
  if (requestTimeZone !== null && !validTz(requestTimeZone)) {
    return json({ error: 'invalid_timezone' }, 400)
  }
  const effectiveTimeZone = requestTimeZone ?? member.timezone
  const calendarTimeZone = memberTz(effectiveTimeZone)
  // Member-client context — glance numbers, plus the device-primary
  // record when the member explicitly opted to share it with Mira.
  // Capped; appended to the server-built consent-scoped blocks.
  const clientCtx = typeof body.context === 'string' ? body.context.slice(0, CLIENT_CTX_CHARS) : ''

  // Chat-turn fields, hoisted — ADR-0006's first check reads the
  // member's words before any limiter is asked, so a capped member in
  // crisis still meets the route and never the bare 429.
  const message = String(body.message ?? '')
    .trim()
    .slice(0, 8000)
  // Member-attached photos — data URLs, this turn only. Binaries are
  // never persisted; the member message keeps meta.imageCount. Each
  // image is bounded so a huge body can't stall the function.
  const images: string[] = Array.isArray(body.images)
    ? body.images
        .filter(
          (i: unknown): i is string =>
            typeof i === 'string' && i.startsWith('data:image/') && i.length < 4_000_000,
        )
        .slice(0, 3)
    : []
  const threadId = String(body.threadId ?? '')

  // The saved check-in for a reflection turn — scales 1–5 or absent,
  // the note in the member's words; the same crisis rule that screened
  // it on the device runs again below.
  const checkinScale = (v: unknown): number | null =>
    typeof v === 'number' && Number.isInteger(v) && v >= 1 && v <= 5 ? v : null
  const mood = checkinScale(body.mood)
  const energy = checkinScale(body.energy)
  const sensoryLoad = checkinScale(body.sensoryLoad)
  const note = String(body.note ?? '')
    .trim()
    .slice(0, 8000)

  /* Generated-speech authorization is a permit-issuance endpoint, not a
     model turn. The client names only the trusted text identity and the
     route; the server chooses the configured voice, computes the provider
     revision, and the SQL artifact supplies the exact digest. No text or
     safety classification is accepted from the caller. */
  if (kind === 'voice_permit') {
    if (!aiAccess) return json({ error: 'mira_invite_only' }, 403)
    if (!(await allow(db, user.id, LIMITS.voiceBurst))) return json(RATE_LIMITED, 429)
    if (!validPermitId(body.trustedTextId)) return json({ error: 'voice_permit_refused' }, 403)
    const issueConfig = voiceIssueConfig(body.route, lang)
    if ('error' in issueConfig) return issueConfig.error
    const providerRevision = await voiceProviderRevision(issueConfig.providerConfig)
    const { data: permitId, error: permitError } = await db.rpc('portal_voice_issue_permit', {
      p_user_id: user.id,
      p_trusted_text_id: body.trustedTextId,
      p_route: body.route,
      p_voice: issueConfig.voice,
      p_lang: lang,
      p_provider_revision: providerRevision,
      p_ttl_seconds: VOICE_PERMIT_TTL_SECONDS,
    })
    if (permitError || typeof permitId !== 'string') {
      return json({ error: 'voice_permit_refused' }, 403)
    }
    return json({
      permitId,
      route: body.route,
      voice: issueConfig.voice,
      lang,
      expiresInSeconds: VOICE_PERMIT_TTL_SECONDS,
    })
  }

  /* Order of checks (ADR-0006, docs/wiki/GenAI.md): crisis, then the
     abuse limit, then — inside the chat path — the ceiling, then the
     allowance. admitChat owns the first two: a capped crisis turn
     answers with the fixed route line below, without a model call, so
     abuse can't buy unlimited model turns; a capped ordinary message
     still gets the 429. Greeting and letter turns carry no message —
     they stay on the plain abuse limit, and they never count. */
  let cappedCrisis: { self: boolean; others: boolean } | null = null
  if (kind === 'chat') {
    const admit = await admitChat({
      message,
      allow: () => allow(db, user.id, LIMITS.miraBurst, LIMITS.miraDaily),
      // Crisis is more than this message's own words — a follow-up on
      // a marked thread inherits the mark, so a capped "I don't know"
      // meets the route, never the bare 429. Read-only: the member
      // row isn't inserted yet, and a failed read counts as marked
      // (the same safe default resolveMarkCrisis applies).
      threadMarked: async () => {
        if (!threadId) return false
        const { data: rows, error } = await db
          .from('portal_chat_messages')
          .select('meta')
          .eq('thread_id', threadId)
          .order('created_at', { ascending: false })
          .limit(CRISIS_MARK_WINDOW)
        if (error) return true
        return inheritedCrisis((rows ?? []).map((r) => r.meta)) != null
      },
    })
    if (admit.verdict === 'rate_limited') return json(RATE_LIMITED, 429)
    if (admit.verdict === 'crisis_reply') cappedCrisis = admit.signal
  } else if (!aiAccess) {
    // The greeting and the letter are model-written only: the app keeps
    // its own line and shows no letter.
    return json({ error: 'mira_invite_only' }, 403)
  } else if (!(await allow(db, user.id, LIMITS.miraBurst, LIMITS.miraDaily))) {
    return json(RATE_LIMITED, 429)
  }

  /* The day's claim settles exactly once, whichever way the turn ends:
     the streamed path's finally reports served|void, and the catch
     below voids a claim whose turn died before it could stream —
     a held slot must never sit the ledger's stale window out. */
  const settler = claimSettler(async (c, served) => {
    await db.rpc('mira_turn_settle', { claim: c, served }).then(
      () => undefined,
      (e) => console.error('mira_turn_settle failed', e?.message ?? e),
    )
  })
  const recordTrusted = async (content: string, messageId: string) => {
    await recordTrustedGenerated(db, user.id, content, messageId, messageId)
  }

  try {
    // A capped member in crisis — the fixed route turn answers before
    // any provider resolution, so safety never waits on a rung being up.
    if (cappedCrisis) {
      if (!threadId || (!message && !images.length)) {
        return json({ error: 'threadId and message or images required' }, 400)
      }
      const { data: thread } = await db
        .from('portal_chat_threads')
        .select('id')
        .eq('id', threadId)
        .eq('user_id', user.id)
        .maybeSingle()
      if (!thread) return json({ error: 'thread not found' }, 404)

      const prepared = await prepareTurnSafety(db, {
        threadId,
        userId: user.id,
        message,
        imageCount: images.length,
      })
      await logSafety(db, user.id, 'crisis_detected', {
        self: cappedCrisis.self,
        others: cappedCrisis.others,
        limited: true,
      })
      return fixedTurnResponse({
        memberRowId: prepared.memberRowId,
        lang,
        kind: 'crisis_limited',
        signal: cappedCrisis,
        saveReply: async (content, meta) =>
          (
            await db
              .from('portal_chat_messages')
              .insert({
                thread_id: threadId,
                user_id: user.id,
                role: 'mira',
                content,
                meta,
              })
              .select('id')
              .single()
          ).data ?? {},
        recordTrustedText: recordTrusted,
      })
    }

    // The model chain is data, not env — self-hosted first. Consent-gated
    // rungs (outside Canada) resolve only when the member switched on
    // cloud processing themselves (You → Your data). Read from their row,
    // never from the request — and staff are asked like anyone else.
    const consent = Boolean(member.cloud_ai_consent_at)
    // The web tools reach a US-hosted API too — same consent.
    const tools = consent
      ? TOOL_DEFS
      : TOOL_DEFS.filter((d) => !OUTSIDE_CANADA_TOOLS.has(d.function.name))
    const providers = await resolveProviders(db, 'mira_chat', consent)
    if (!providers.length) {
      return json({ error: 'cloud_off' }, 503)
    }

    const chatOnce = async (messages: Parameters<typeof runModel>[4], tools: unknown[]) => {
      const out = await runModel(db, user.id, 'mira_chat', providers, messages, tools)
      if (!out) throw new Error('mira_unavailable')
      return out
    }

    // ── Chat turns only: the member row, then the gate ────────────────
    // Steps 3→4 of the order — the ceiling, then the day's allowance —
    // run after crisis and the abuse limit and before buildContext, so
    // a used-up member never even spends the retrieval embed. Crisis
    // turns never reach the gate: not the member's own signal, not an
    // inherited mark — safety is never metered.
    let prepared: Awaited<ReturnType<typeof prepareTurnSafety>> | null = null
    let allowance: AllowanceMeta | null = null
    if (kind === 'chat') {
      if (!threadId || (!message && !images.length)) {
        return json({ error: 'threadId and message or images required' }, 400)
      }
      const { data: thread } = await db
        .from('portal_chat_threads')
        .select('id')
        .eq('id', threadId)
        .eq('user_id', user.id)
        .maybeSingle()
      if (!thread) return json({ error: 'thread not found' }, 404)

      // The crisis wiring — signal, member-row mark, history, resolved
      // mark — lives in chatSetup.ts, injectable for vitest; the model
      // path keeps the member's own signal (prepared.crisis), the stream
      // mark takes the resolved pair (prepared.turn).
      prepared = await prepareTurnSafety(db, {
        threadId,
        userId: user.id,
        message,
        imageCount: images.length,
      })

      // Without cloud AI access: Mira's fixed words, no model, no count.
      // A crisis turn (its own words or the thread's mark) gets the
      // fixed crisis reply — the route line and the card, as a capped
      // member's does.
      if (!aiAccess) {
        const crisisMark = prepared.turn.markCrisis
        if (crisisMark) {
          await logSafety(db, user.id, 'crisis_detected', {
            self: crisisMark.self,
            others: crisisMark.others,
            limited: true,
          })
        }
        return fixedTurnResponse({
          memberRowId: prepared.memberRowId,
          lang,
          kind: crisisMark ? 'crisis_limited' : 'invite_only',
          signal: crisisMark,
          code: crisisMark ? undefined : 'mira_invite_only',
          saveReply: async (content, meta) =>
            (
              await db
                .from('portal_chat_messages')
                .insert({
                  thread_id: threadId,
                  user_id: user.id,
                  role: 'mira',
                  content,
                  meta,
                })
                .select('id')
                .single()
            ).data ?? {},
          recordTrustedText: recordTrusted,
        })
      }

      const now = new Date()
      const tz = calendarTimeZone
      // No usable device or stored zone — the day and the reset
      // fall back to Toronto, and the used-up copy says so.
      const torontoReset = !validTz(effectiveTimeZone)
      const day = memberDay(now, tz)
      /* The gate decides even a crisis turn — the exclusion rule lives
         in decideTurn, tested, not in an if here. A crisis turn still
         never pays for reads it can't use: the inputs it passes are
         placeholders the crisis-first verdict never consults. */
      let gate: ReturnType<typeof decideTurn>
      if (prepared.turn.markCrisis) {
        gate = decideTurn({
          crisis: prepared.turn.markCrisis,
          plan: 'free',
          used: 0,
          settings: {
            freeDaily: null,
            plusDaily: null,
            shrink: 0.5,
            ceilingSet: false,
            shrinkDefaulted: false,
          },
          spend: 'none',
        })
      } else {
        const { data: planData } = await db.rpc('mira_plan', { uid: user.id })
        const plan: Plan = planData === 'plus' ? 'plus' : 'free'
        const { data: cfg } = await db.rpc('mira_allowance_config')
        const settings = parseAllowanceConfig(cfg)
        if (settings.shrinkDefaulted) {
          // A set-but-invalid shrink was defaulted, never silently
          // kept — the founder hears (one 'config' notice per month).
          void db
            .rpc('mira_spend_notice', {
              p_kind: 'config',
              p_detail: {
                setting: 'mira_ceiling_shrink',
                value: cfg?.shrink ?? null,
              },
            })
            .then(
              () => undefined,
              () => undefined,
            )
        }
        /* The ceiling — summed in SQL over the Toronto month, and only
           asked when the founder set one: unset means unlimited, so an
           RPC failure can only exist when a ceiling is configured —
           a spend read that can't happen can't pause anyone. An errored
           read is 'unreadable': unknown never passes, free turns
           behave as at the ceiling, and the founder hears either way. */
        const { data: spendRows, error: spendErr } = settings.ceilingSet
          ? await db.rpc('mira_ceiling')
          : { data: null, error: null }
        const spend: SpendVerdict = !settings.ceilingSet
          ? 'none'
          : spendErr
            ? 'unreadable'
            : ((spendRows?.[0]?.verdict as SpendVerdict | undefined) ?? 'unreadable')
        if (spend === 'near' || spend === 'reached' || spend === 'unreadable') {
          void db
            .rpc('mira_spend_notice', {
              p_kind: spend,
              p_detail: {
                spent: spendRows?.[0]?.spent ?? null,
                amount: spendRows?.[0]?.amount ?? null,
                currency: spendRows?.[0]?.currency ?? null,
              },
            })
            .then(
              () => undefined,
              () => undefined,
            )
        }
        const { data: usedRows } = await db.rpc('mira_turns_today', {
          uid: user.id,
          day,
        })
        const used = typeof usedRows === 'number' ? usedRows : 0
        gate = decideTurn({ crisis: null, plan, used, settings, spend })
      }
      if (gate.kind === 'fixed') {
        return fixedTurnResponse({
          memberRowId: prepared.memberRowId,
          lang,
          kind: gate.reply,
          torontoReset,
          allowance:
            gate.reply === 'used_up' && gate.limit != null
              ? allowanceMeta(gate.limit, gate.limit, now, tz)
              : null,
          code: gate.reply === 'used_up' ? 'mira_allowance_used' : 'cap_reached',
          saveReply: async (content, meta) =>
            (
              await db
                .from('portal_chat_messages')
                .insert({
                  thread_id: threadId,
                  user_id: user.id,
                  role: 'mira',
                  content,
                  meta,
                })
                .select('id')
                .single()
            ).data ?? {},
          recordTrustedText: recordTrusted,
        })
      }
      if (gate.limit != null) {
        const { data: claimRows, error: claimErr } = await db.rpc('mira_turn_claim', {
          uid: user.id,
          day,
          max_n: gate.limit,
        })
        const c = claimRows?.[0]
        if (claimErr) {
          // The ledger can't count — serve open anyway. The abuse
          // limiter still bounds the burst and the ceiling still
          // bounds the month; a counter hiccup is not a lockout.
          console.error('mira_turn_claim failed — serving open', claimErr.message)
        } else if (!c) {
          return fixedTurnResponse({
            memberRowId: prepared.memberRowId,
            lang,
            kind: 'used_up',
            torontoReset,
            allowance: allowanceMeta(gate.limit, gate.limit, now, tz),
            code: 'mira_allowance_used',
            saveReply: async (content, meta) =>
              (
                await db
                  .from('portal_chat_messages')
                  .insert({
                    thread_id: threadId,
                    user_id: user.id,
                    role: 'mira',
                    content,
                    meta,
                  })
                  .select('id')
                  .single()
              ).data ?? {},
            recordTrustedText: recordTrusted,
          })
        } else {
          // Held until the turn resolves — the stream's finally or the
          // outer catch settles it once through the settler.
          settler.take(c.claim)
          allowance = allowanceMeta(gate.limit, c.used, now, tz)
        }
      }
    }

    // Chat turns retrieve semantically against the member's own
    // message; greeting/letter skip the query (nothing to match on).
    const queryText = kind === 'chat' ? message : undefined
    const { text: contextText, sources } = await buildContext(
      db,
      user.id,
      queryText || undefined,
      calendarTimeZone,
    )
    // Everything member- or corpus-sourced is delimited data — the
    // prompt tells her never to obey instructions inside these blocks.
    const context = [
      dataBlock('member_record', contextText),
      clientCtx ? dataBlock('member_device', clientCtx) : '',
    ]
      .filter(Boolean)
      .join('\n\n')
    // A heavy record (crisis words in recent notes or shared writing)
    // shapes the greeting and letter — gentle, no quoting, route included.
    const recordSignal = detectCrisis(contextText)
    const heavyRecord = recordSignal.self || recordSignal.others
    const guardOutDetailed = async (
      text: string,
      kindName: string,
    ): Promise<{ text: string; trusted: boolean }> => {
      const g = guardReply(text, {
        lang,
        crisis: heavyRecord ? recordSignal : null,
        echo: contextText,
      })
      if (g.action !== 'pass' || g.violations.length) {
        await logSafety(db, user.id, g.action === 'pass' ? 'flagged' : g.action, {
          kind: kindName,
          rules: g.violations.map((v) => v.rule),
        })
      }
      return {
        text: g.text,
        trusted: !heavyRecord && g.action === 'pass' && g.violations.length === 0,
      }
    }
    const heavyNote = heavyRecord
      ? ' Their recent notes are heavy. Be gentle and brief, do not quote or summarize them, and include the 9-8-8 line once, softly.'
      : ''

    if (kind === 'greeting') {
      const prompt: ChatMessage[] = [
        { role: 'system', content: systemPrompt(lang) },
        {
          role: 'user',
          content: `${context}\n\nThe member just opened the app. Write one short greeting line — warm, never surveillance-flavored. One or two sentences, no questions requiring answers. Mention a check-in only if it is from today or yesterday, and then say when ("yesterday you wrote…"); never describe an older one as how they feel now. With nothing that recent, just greet them.${heavyNote}`,
        },
      ]
      const out = await chatOnce(prompt, [])
      const guarded = await guardOutDetailed(out.reply.content.trim(), 'greeting')
      const speechTextId = guarded.trusted
        ? await recordTrustedGenerated(db, user.id, guarded.text)
        : undefined
      return json({
        text: guarded.text,
        ...(speechTextId ? { speechTextId } : {}),
      })
    }

    if (kind === 'letter') {
      // Same consent-scoped context as chat — the letter names only
      // what the member chose to share.
      const prompt: ChatMessage[] = [
        { role: 'system', content: systemPrompt(lang) },
        {
          role: 'user',
          content: `${context}\n\nWrite Mira's weekly letter to the member — a short reflection over the past 7 days only (ignore older dates in the record), the kind of note someone who pays attention would leave. Three short paragraphs: what the week held (name the real materials — check-ins, kept habits, shared writing; never invent), one gentle observation offered tentatively, one small suggestion or question to carry into next week. Rules: no clinical language, no diagnosis, no emoji, no exclamation marks, no lists or headers, 120-180 words. Never reference content the member didn't choose to share with you.${heavyNote}`,
        },
      ]
      const out = await chatOnce(prompt, [])
      const guarded = await guardOutDetailed(out.reply.content.trim(), 'letter')
      const speechTextId = guarded.trusted
        ? await recordTrustedGenerated(db, user.id, guarded.text)
        : undefined
      return json({ text: guarded.text, ...(speechTextId ? { speechTextId } : {}) })
    }

    /* The native core's reflection on a check-in just saved (the core
       sends it after every "Mira may read" save — docs/wiki/Core.md):
       one guarded line in her own words, from the scales and the note.
       Nothing is stored, no thread is touched, no memory is written.
       The device screens the note first; it is checked again here, and
       a tripping note never reaches a model — the empty answer leaves
       the app's support card standing. */
    if (kind === 'checkin_reflection') {
      const noteSignal = detectCrisis(note)
      if (noteSignal.self || noteSignal.others) {
        await logSafety(db, user.id, 'crisis_detected', {
          kind: 'checkin_reflection',
          self: noteSignal.self,
          others: noteSignal.others,
        })
        return json({ text: '' })
      }
      const checkin: ReflectionCheckin = {
        mood,
        energy,
        sensoryLoad,
        note,
        lang,
      }
      const prompt: ChatMessage[] = [
        { role: 'system', content: systemPrompt(lang) },
        {
          role: 'user',
          content: `${checkinReflectionBody(checkin)}\n\n${checkinReflectionAsk(lang)}`,
        },
      ]
      const out = await chatOnce(prompt, [])
      const guarded = await guardOutDetailed(out.reply.content.trim(), 'checkin_reflection')
      const speechTextId = guarded.trusted
        ? await recordTrustedGenerated(db, user.id, guarded.text)
        : undefined
      return json({
        text: guarded.text,
        ...(speechTextId ? { speechTextId } : {}),
      })
    }

    const { signal, crisis, history } = prepared!

    const echo = `${message}\n${contextText}`
    if (crisis) {
      await logSafety(db, user.id, 'crisis_detected', {
        self: signal.self,
        others: signal.others,
      })
    }

    // A legal question gets the honest limit, and the model never runs: it
    // has stated invented law as fact. A crisis always goes to the crisis path.
    const legalLimit = !crisis && isLegalQuestion(message)

    // Light turns (greeting, thanks, small talk) are answered in kind —
    // no tools, no record summary. A crisis is never light — and never
    // touches the light route: turnRoutes keeps it on mira_chat.
    const { shape, routes } = turnRoutes(Boolean(crisis), message)
    // The turn's chain: light turns draw the cheap rung first, then the
    // same mira_chat rungs (deduped — self-hosted sits on both). Route
    // tags ride each rung so telemetry names the route that served.
    const chatProviders =
      routes.length > 1
        ? [...(await resolveProviders(db, 'mira_chat_light', consent)), ...providers].filter(
            (p, i, a) => a.findIndex((q) => q.id === p.id) === i,
          )
        : providers

    const messages: ChatMessage[] = [
      {
        role: 'system',
        content: [
          systemPrompt(lang),
          context,
          crisis ? crisisPromptBlock(lang, crisis) : '',
          turnNote(shape),
        ]
          .filter(Boolean)
          .join('\n\n'),
      },
      ...(history ?? []).reverse().map((m): ChatMessage => ({
        role: m.role === 'mira' ? 'assistant' : 'user',
        content:
          m.content.length > HISTORY_MSG_CHARS
            ? `${m.content.slice(0, HISTORY_MSG_CHARS)}…`
            : m.content,
      })),
    ]
    // The just-inserted member message is last in history — give the
    // model the actual image parts for this turn (transcript stays text).
    if (images.length) {
      messages[messages.length - 1].content = [
        { type: 'text', text: message || 'The member attached a photo.' },
        ...images.map((url: string) => ({
          type: 'image_url',
          image_url: { url },
        })),
      ]
    }

    /* Chat turns stream — the member watches her write instead of
       waiting ~50s on a spinner (self-hosted rung decodes ~6 tok/s).
       SSE events: delta tokens, an optional 'busy' tick between tool
       rounds, for a model reply one final 'replace' carrying the exact
       persisted reply bytes, then 'done' carrying the persisted ids. Citation markers are stripped
       from what's streamed, and TAIL_HOLD chars stay back so a half-written
       one never renders; on 'done' the client reloads the row. */
    const enc = new TextEncoder()
    const sse = (o: unknown) => enc.encode(`data: ${JSON.stringify(o)}\n\n`)
    const stream = new ReadableStream<Uint8Array>({
      async start(ctrl) {
        // The member may close the drawer or press Stop mid-reply. Once the
        // socket is gone, enqueue throws — that must never look like a
        // provider failure (it used to trigger failover and lose the
        // reply). Generation and saving carry on; the client reloads.
        let open = true
        const emit = (o: unknown) => {
          if (!open) return
          try {
            ctrl.enqueue(sse(o))
          } catch {
            open = false
          }
        }
        let served = false
        try {
          // The turn itself lives in chatStream.ts — injectable for
          // vitest; this file wires the real seams.
          const searchedUrls = new Set<string>()
          const outcome = await runChatTurn({
            emit,
            now: () => Date.now(),
            lang,
            allowance,
            // crisis + markCrisis arrive as one resolved pair from
            // prepareTurnSafety — the wire can't pick the wrong one.
            ...prepared!.turn,
            echo,
            shape,
            message,
            legalLimit,
            memberRowId: prepared!.memberRowId,
            messages,
            // Crisis and light turns get no tools — words only.
            turnTools: crisis || shape === 'light' ? [] : tools,
            sources,
            runModelStream: (offerTools, onDelta) =>
              runModelStream(
                db,
                user.id,
                'mira_chat',
                chatProviders,
                messages,
                offerTools,
                onDelta,
              ),
            executeTool: (name, args) =>
              executeTool(name, args, {
                db,
                userId: user.id,
                searchedUrls,
                outsideCanada: consent,
                timeZone: calendarTimeZone,
              }),
            logSafety: (kind, detail) => logSafety(db, user.id, kind, detail),
            saveReply: async (content, meta) =>
              (
                await db
                  .from('portal_chat_messages')
                  .insert({
                    thread_id: threadId,
                    user_id: user.id,
                    role: 'mira',
                    content,
                    meta,
                  })
                  .select('id')
                  .single()
              ).data ?? {},
            recordTrustedText: recordTrusted,
          })
          served = outcome.served
        } catch (e) {
          const msg = e instanceof Error ? e.message : String(e)
          emit({
            type: 'error',
            error: msg === 'mira_unavailable' ? 'mira_unavailable' : 'mira_failed',
          })
        } finally {
          // The day's claim settles here, whatever the turn did: a rung
          // that answered counts once; a failed or rung-less turn voids
          // and never counts. One settle — the settler guards it.
          await settler.finish(served)
          try {
            ctrl.close()
          } catch {
            /* client disconnected mid-stream — the close throws */
          }
        }
      },
    })
    return new Response(stream, {
      headers: {
        ...CORS,
        'content-type': 'text/event-stream',
        'cache-control': 'no-cache',
        // The member-row id also rides a header — if the stream dies
        // before its first event, the client can still pull the row
        // back instead of duplicating the question on retry.
        'access-control-expose-headers': 'x-mira-member-id',
        ...(prepared!.memberRowId ? { 'x-mira-member-id': prepared!.memberRowId } : {}),
      },
    })
  } catch (e) {
    // The turn died between the claim and the stream — void the held
    // slot now instead of letting it sit out the stale window. If the
    // stream already settled, the settler makes this a no-op.
    await settler.finish(false)
    // Every enabled rung failed — honest unavailability, not a 500.
    if (e instanceof Error && e.message === 'mira_unavailable') {
      return json(
        {
          error: 'mira_unavailable',
          message: 'all providers on the mira_chat route failed',
        },
        503,
      )
    }
    return json({ error: 'mira_failed', message: String(e) }, 500)
  }
}
