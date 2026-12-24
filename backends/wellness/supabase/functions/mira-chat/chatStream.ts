/**
 * One streamed chat turn — the agent loop's emit side, extracted from
 * index.ts so vitest can drive it with fakes: the provider chain, the
 * tool executor, telemetry and the save are injected; every mark
 * decision still lives in stream.ts/safety.ts, and this module is the
 * wiring between them and the wire.
 *
 * Pure of Deno — vitest covers it.
 */
import { fixedReply } from './allowance.ts'
import type { AllowanceMeta } from './allowance.ts'
import { extractSources } from './knowledge.ts'
import type { KnowledgeSource } from './knowledge.ts'
import { legalReply } from './legal.ts'
import { PROMPT_VERSION } from './prompt.ts'
import { crisisLimitedReply, guardReply } from './safety.ts'
import type { CrisisSignal, GuardResult } from './safety.ts'
import { deltaEvent, finalEvents, ReplyStream, TAIL_HOLD } from './stream.ts'
import { shapeGuard } from './turn.ts'
import type { TurnShape } from './turn.ts'

// Minimal structural copies of the provider/tool shapes — importing
// providers.ts or tools.ts here would drag Deno globals into the app
// typecheck for the sake of field names.
export interface TurnToolCall {
  id: string
  name: string
  args: Record<string, unknown>
}

export interface TurnModelReply {
  content: string
  toolCalls: TurnToolCall[]
}

export interface TurnMessage {
  role: string
  content: unknown
  tool_calls?: unknown
  tool_call_id?: string
  name?: string
}

export interface TurnToolResult {
  text: string
  proposal?: unknown
}

// At most two tool rounds; the last model call offers no tools, so a
// turn always ends in words.
const MAX_LOOPS = 2
// Whole-turn budget: past this, skip further tool rounds and answer.
const TURN_DEADLINE_MS = 100_000

export interface StreamRun {
  reply: TurnModelReply
  provider: { id: string }
}

export interface ChatTurnDeps {
  emit(o: unknown): void
  now(): number
  lang: 'en' | 'fr'
  /** The member's own crisis signal — prompt, guard and fallback text. */
  crisis: CrisisSignal | null
  /** The signal that decides the stream mark — may be inherited. */
  markCrisis: CrisisSignal | null
  echo: string
  shape: TurnShape
  /** The member's message (the shape guard's reference point). */
  message: string
  /** The legal limit answered pre-model. */
  legalLimit: boolean
  /** The persisted member-row id, emitted first for retry pull-back. */
  memberRowId?: string
  /** The day's server turns, server-computed — emitted once and saved
      on the reply's meta.allowance; null when unlimited. */
  allowance?: AllowanceMeta | null
  /** The transcript — tool rounds push onto it. */
  messages: TurnMessage[]
  /** Tools offered this turn ([] on crisis/light turns — decided upstream). */
  turnTools: unknown[]
  /** The turn's resolved knowledge sources, for `meta.sources`. */
  sources: KnowledgeSource[]
  /** One streamed model attempt; null = every rung failed. */
  runModelStream(
    tools: unknown[],
    onDelta: (acc: TurnModelReply) => void,
  ): Promise<StreamRun | null>
  executeTool(
    name: string,
    args: Record<string, unknown>,
    searchedUrls: Set<string>,
  ): Promise<TurnToolResult>
  logSafety(kind: string, detail: Record<string, unknown>): Promise<unknown> | void
  /** Persist the reply; resolves to its id. */
  saveReply(content: string, meta: Record<string, unknown>): Promise<{ id?: string }>
  /** Record exact trusted non-safety text for later server-speech
      authorization. Best-effort: a failure removes speech eligibility,
      never the reply. */
  recordTrustedText?(content: string, messageId: string): Promise<unknown> | void
}

/**
 * Emit the whole turn: the member-row anchor, the legal limit or the
 * streamed reply with its tool rounds, the guard verdict's final
 * events, the save and `done`. Throws `mira_unavailable` when no rung
 * answers — the caller maps it onto the wire.
 *
 * Returns `{served}` — true only when a server rung actually answered.
 * The legal limit and every failed turn resolve false: the caller
 * settles the day's claim 'void' so a rung-less turn never counts.
 */
export async function runChatTurn(d: ChatTurnDeps): Promise<{ served: boolean }> {
  const proposals: unknown[] = []
  const toolsUsed: string[] = []
  // Any emitted event carrying the mark marks the whole reply — the
  // same "one mark" rule the core follows. meta.safetyMark is the
  // record of the wire mark so a reload can't un-voice-guard it. It
  // is not meta.crisis: inheritance reads only that field.
  let marked = false
  const emit = (o: unknown) => {
    if ((o as { safety?: unknown }).safety === true) marked = true
    d.emit(o)
  }
  // The member row persisted before the stream opened — the client
  // needs its id so a failed turn can pull the row back instead of
  // duplicating the question on retry.
  if (d.memberRowId) emit({ type: 'member', messageId: d.memberRowId })
  // The day's turns, server-decided — the client renders it, never
  // computes it. null means unlimited (settings unset, or a crisis turn
  // the allowance never meters).
  emit({ type: 'allowance', allowance: d.allowance ?? null })
  if (d.legalLimit) {
    const text = legalReply(d.lang)
    // The legal limit is a fixed reply, not a safety fallback — it
    // stays unmarked (see docs/wiki/Mira.md).
    emit(deltaEvent(text))
    await d.logSafety('legal_limit', { kind: 'chat' })
    const saved = await d.saveReply(text, {
      proposals: [],
      toolsUsed: [],
      prompt: PROMPT_VERSION,
      safety: 'legal_limit',
      ...(d.allowance ? { allowance: d.allowance } : {}),
    })
    // A legal-limit answer is fixed server text, not a safety fallback:
    // like the other fixed non-crisis replies it may carry trusted speech
    // authority, while model text the guard replaced never may.
    if (saved.id) {
      await Promise.resolve(d.recordTrustedText?.(text, saved.id)).catch(() => undefined)
    }
    emit({ type: 'done', messageId: saved.id, proposals: [] })
    return { served: false }
  }

  // The stream's emit decisions live in stream.ts — the mark can never
  // drift from the verdict that produced the event.
  const replyStream = new ReplyStream({
    lang: d.lang,
    crisis: d.crisis,
    markCrisis: d.markCrisis,
    echo: d.echo,
    shape: d.shape,
    tailHold: TAIL_HOLD,
  })
  let lastAcc: TurnModelReply | null = null
  const onDelta = (acc: TurnModelReply) => {
    // Each provider attempt accumulates into a fresh object — a new
    // identity mid-turn means a rung died after emitting partial text.
    // That text belongs to the dead attempt: reset the cursor and tell
    // the client to drop it, else rung-2's reply would be sliced at
    // rung-1's position.
    if (acc !== lastAcc) {
      if (lastAcc !== null && replyStream.emitted) emit({ type: 'restart' })
      lastAcc = acc
      replyStream.reset()
    }
    if (acc.toolCalls.length) return
    const { visible } = extractSources(acc.content)
    for (const e of replyStream.push(visible)) emit(e)
  }
  const chatStream = async (offerTools: boolean) => {
    // A new round replaces whatever the last round streamed ("Let me
    // look that up…") — the client drops it.
    if (replyStream.emitted) emit({ type: 'restart' })
    replyStream.reset()
    lastAcc = null
    const out = await d.runModelStream(offerTools ? d.turnTools : [], onDelta)
    if (!out) throw new Error('mira_unavailable')
    return out
  }
  const started = d.now()
  let out = await chatStream(true)
  let reply = out.reply

  const searchedUrls = new Set<string>()
  for (let i = 0; i < MAX_LOOPS && reply.toolCalls.length; i++) {
    // Names ride the busy tick so the drawer can say what she's doing
    // ("Searching the web…") instead of freezing the bubble through a
    // 30-90s tool round.
    emit({ type: 'busy', tools: reply.toolCalls.map((c) => c.name) })
    d.messages.push({
      role: 'assistant',
      content: reply.content || null,
      tool_calls: reply.toolCalls.map((c) => ({
        id: c.id,
        type: 'function',
        function: { name: c.name, arguments: JSON.stringify(c.args) },
      })),
    })
    for (const call of reply.toolCalls) {
      const result = await d.executeTool(call.name, call.args, searchedUrls)
      toolsUsed.push(call.name)
      if (result.proposal) proposals.push(result.proposal)
      d.messages.push({
        role: 'tool',
        tool_call_id: call.id,
        name: call.name,
        content: result.text,
      })
    }
    // The last round (or a turn past its deadline) offers no tools, so
    // the loop always ends in an answer, never "…".
    const last = i === MAX_LOOPS - 1 || d.now() - started > TURN_DEADLINE_MS
    out = await chatStream(!last)
    reply = out.reply
    if (last) break
  }

  // The SOURCES contract: knowledge-backed replies name their entries,
  // and the markers come out of the visible text while the resolved
  // entries go in meta so the UI can name what she read. The streamed
  // cursor counts this same visible text.
  const { visible: visibleRaw, keys } = extractSources(reply.content)
  const usedSources: KnowledgeSource[] = []
  for (const k of keys) {
    const s = d.sources.find((x) => x.key === k)
    if (s && !usedSources.some((u) => u.slug === s.slug)) usedSources.push(s)
  }
  const draft = visibleRaw.trim() || '…'

  // The safety floor — every reply, before it's saved or spoken. Then
  // the shape floor: a light turn that came back long, structured or
  // presuming feelings is answered in kind instead.
  const guard: GuardResult = guardReply(draft, { lang: d.lang, crisis: d.crisis, echo: d.echo })
  const shaped =
    guard.action === 'pass'
      ? shapeGuard(guard.text, { lang: d.lang, shape: d.shape, message: d.message })
      : null
  const fin = finalEvents({
    guard,
    shaped,
    visibleRaw,
    draft,
    sent: replyStream.sent,
    markCrisis: d.markCrisis,
  })
  if (fin.reshaped && shaped)
    await d.logSafety('reshaped', { kind: 'chat', reasons: shaped.reasons })
  const cleanContent = fin.cleanContent
  for (const e of fin.events) emit(e)
  if (guard.action !== 'pass' || guard.violations.length) {
    await d.logSafety(guard.action === 'pass' ? 'flagged' : guard.action, {
      kind: 'chat',
      rules: guard.violations.map((v) => v.rule),
    })
  }
  const saved = await d.saveReply(cleanContent, {
    proposals,
    toolsUsed,
    // Which rung served — the transcript shows the route, not a guess.
    provider: out.provider.id,
    prompt: PROMPT_VERSION,
    ...(d.crisis
      ? { crisis: true, crisisWho: d.crisis.others && !d.crisis.self ? 'others' : 'self' }
      : {}),
    ...(guard.action !== 'pass'
      ? { safety: guard.action }
      : fin.reshaped
        ? { safety: 'reshaped' }
        : {}),
    // The wire mark, persisted — reloads and call mode see the same
    // verdict the stream carried. meta.crisis stays untouched.
    ...(marked ? { safetyMark: true } : {}),
    ...(usedSources.length ? { sources: usedSources } : {}),
    ...(d.allowance ? { allowance: d.allowance } : {}),
  })
  if (
    saved.id &&
    !marked &&
    !d.crisis &&
    !d.markCrisis &&
    guard.action === 'pass' &&
    guard.violations.length === 0
  ) {
    await Promise.resolve(d.recordTrustedText?.(cleanContent, saved.id)).catch(() => undefined)
  }
  emit({ type: 'done', messageId: saved.id, proposals })
  return { served: true }
}

/**
 * A fixed turn — Mira's own words when the gate answers instead of a
 * rung: the capped-crisis route, the day's allowance spent, the
 * ceiling's pause. Still a real turn on the wire and in the transcript:
 * the member row already sits persisted, the reply saves with the same
 * prompt version, and `done` carries its id so the client treats it as
 * her message, never an error banner.
 *
 * `code` rides the allowance event for 'used_up'/'paused' so a caller
 * can tell the refusal apart from a failure — it is never the
 * `error` event (the member row must not be pulled back).
 */
export async function emitFixedTurn(d: {
  emit(o: unknown): void
  memberRowId?: string
  lang: 'en' | 'fr'
  /** The fixed reply's kind — text resolved server-side. */
  kind: 'used_up' | 'paused' | 'crisis_limited' | 'invite_only'
  /** Crisis turns only: the member's signal — the reply marks and the
      saved row carries meta.crisis like any crisis turn. */
  signal?: CrisisSignal | null
  /** The member's stored zone was missing/unreadable — the used_up
      reset names Toronto instead of "your time". */
  torontoReset?: boolean
  /** The day's turns ({remaining,limit,resets_at}) or null. Enforced
      here too: a crisis turn rides null whatever the caller passed —
      safety is never metered. */
  allowance?: AllowanceMeta | null
  /** 'mira_allowance_used' | 'mira_paused' on the allowance event. */
  code?: string
  saveReply(content: string, meta: Record<string, unknown>): Promise<{ id?: string }>
  recordTrustedText?(content: string, messageId: string): Promise<unknown> | void
}): Promise<void> {
  if (d.memberRowId) d.emit({ type: 'member', messageId: d.memberRowId })
  const crisis = d.signal && (d.signal.self || d.signal.others) ? d.signal : null
  // Safety is never metered — a crisis turn carries no count and no
  // code, enforced here so a wrong caller can't leak the meter.
  const metered = crisis ? null : (d.allowance ?? null)
  d.emit({
    type: 'allowance',
    allowance: metered,
    ...(crisis ? {} : d.code ? { code: d.code } : {}),
  })
  const text =
    d.kind === 'crisis_limited'
      ? crisisLimitedReply(d.lang, d.signal ?? { self: true, others: false })
      : fixedReply(d.lang, d.kind, { torontoReset: d.torontoReset })
  // The mark rule is the stream's own: a crisis reply marks every piece
  // so it never reaches a generated voice.
  d.emit(deltaEvent(text, crisis))
  const saved = await d.saveReply(text, {
    proposals: [],
    toolsUsed: [],
    prompt: PROMPT_VERSION,
    fixed: d.kind,
    ...(crisis
      ? {
          crisis: true,
          crisisWho: crisis.others && !crisis.self ? 'others' : 'self',
          safetyMark: true,
        }
      : {}),
    ...(metered ? { allowance: metered } : {}),
  })
  if (!crisis && saved.id) {
    await Promise.resolve(d.recordTrustedText?.(text, saved.id)).catch(() => undefined)
  }
  d.emit({ type: 'done', messageId: saved.id, proposals: [] })
}
