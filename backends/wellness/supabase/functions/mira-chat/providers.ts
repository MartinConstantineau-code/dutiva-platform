/**
 * Mira's model callers — the chain core (resolveProviders, headers,
 * telemetry, Puter wire detection) lives in _shared/providerChain.ts;
 * this file holds the Mira-specific shapes on top: tool calls, SSE
 * streaming, embeddings.
 *
 * Routes today: 'mira_chat' (agent loop) and 'mira_embed' (retrieval).
 * Self-hosted first by seed; a cloud rung later needs requires_consent
 * true plus a real consent read in index.ts — not just a row.
 */
import type { SupabaseClient } from 'npm:@supabase/supabase-js@2'
import {
  EMBED_TIMEOUT_MS,
  isPuter,
  MODEL_TIMEOUT_MS,
  providerHeaders,
  providerHttpEndpoint,
  providerRoute,
  puterUsage,
  routingPrefs,
  recordTelemetry,
  resolveProviders,
  type Provider,
} from '../_shared/providerChain.ts'
import { readJsonResponseAtMost } from '../_shared/httpBody.ts'
import { bedrockCredentials, bedrockEmbed, converseStream } from './bedrock.ts'
import { bedrockCanadaError, type EmbedInputType } from './bedrockConverse.ts'

export { resolveProviders }
export type { Provider }

/* Outer transport ceiling for one model-provider response. Routed Mira
   replies request at most 450 tokens and embeddings are small numeric
   arrays; 1 MiB is generous edge-memory headroom, not output policy. */
export const MIRA_MODEL_RESPONSE_LIMIT = 1024 * 1024

async function readProviderJson(res: Response): Promise<unknown> {
  const read = await readJsonResponseAtMost(res, MIRA_MODEL_RESPONSE_LIMIT)
  if (read.kind === 'too_large') throw new Error('model_response_too_large')
  if (read.kind === 'bad_json') throw new Error('model_response_bad_json')
  return read.value
}

export interface ToolCall {
  id: string
  name: string
  args: Record<string, unknown>
}

export interface ModelReply {
  content: string
  toolCalls: ToolCall[]
  usage?: { prompt_tokens?: number; completion_tokens?: number }
}

export interface ChatMessage {
  role: 'system' | 'user' | 'assistant' | 'tool'
  content: unknown
  tool_calls?: unknown
  tool_call_id?: string
  name?: string
}

/** Tool-call args arrive as a JSON string — at max_tokens it can
    truncate mid-object. Unparseable args degrade to {} so the tool
    reports a missing-field error the model can correct, rather than
    the whole rung dying on a JSON throw. */
const parseArgs = (raw: string | undefined): Record<string, unknown> => {
  try {
    return JSON.parse(raw || '{}')
  } catch {
    return {}
  }
}

/** The Deno env — one indirection so eval/vitest can feed the same
    credential lookup without a Deno global. */
const env = (name: string) => Deno.env.get(name)

/** kind='bedrock' — Canada-only validation at load, then ConverseStream.
    No streaming variant exists to fake with a request/response call:
    Bedrock's answer IS the stream, so both call paths share it. */
async function callBedrock(
  p: Provider,
  messages: ChatMessage[],
  tools: unknown[],
  onDelta: ((acc: ModelReply) => void) | null,
): Promise<ModelReply> {
  const err = bedrockCanadaError(p)
  if (err) throw new Error(err)
  const creds = bedrockCredentials(p, env)
  return await converseStream(p, creds, messages, tools, onDelta)
}

async function callModel(p: Provider, messages: ChatMessage[], tools: unknown[]): Promise<ModelReply> {
  if (p.kind === 'bedrock') return callBedrock(p, messages, tools, null)
  const endpoint = providerHttpEndpoint(p)
  if (!endpoint) throw new Error('provider_endpoint_invalid')
  if (isPuter(endpoint)) {
    const res = await fetch(`${endpoint}/drivers/call`, {
      method: 'POST',
      headers: providerHeaders(p),
      redirect: 'error',
      signal: AbortSignal.timeout(MODEL_TIMEOUT_MS),
      body: JSON.stringify({
        interface: 'puter-chat-completion',
        method: 'complete',
        args: {
          model: p.model,
          messages,
          tools: tools.length ? tools : undefined,
          max_tokens: 450,
        },
      }),
    })
    if (!res.ok) throw new Error(`model_http_${res.status}`)
    const body = (await readProviderJson(res)) as {
      result?: {
        message?: {
          content?: unknown
          tool_calls?: { id: string; function: { name: string; arguments: string } }[]
        }
        usage?: Record<string, unknown>
      }
    }
    const msg = body?.result?.message ?? {}
    const toolCalls: ToolCall[] = (msg.tool_calls ?? []).map(
      (c: { id: string; function: { name: string; arguments: string } }) => ({
        id: c.id,
        name: c.function.name,
        args: parseArgs(c.function.arguments),
      }),
    )
    return {
      content: typeof msg.content === 'string' ? msg.content : '',
      toolCalls,
      usage: puterUsage(body?.result?.usage),
    }
  }
  const res = await fetch(`${endpoint}/v1/chat/completions`, {
    method: 'POST',
    headers: providerHeaders(p),
    redirect: 'error',
    // max_tokens bounds the decode side — uncapped, a long generation
    // at ~6 tok/s eats the entire call budget before the abort lands.
    body: JSON.stringify({
      model: p.model,
      messages,
      tools: tools.length ? tools : undefined,
      max_tokens: 450,
      ...routingPrefs(endpoint),
    }),
    signal: AbortSignal.timeout(MODEL_TIMEOUT_MS),
  })
  if (!res.ok) throw new Error(`model_http_${res.status}`)
  const body = (await readProviderJson(res)) as {
    choices?: {
      message?: {
        content?: unknown
        tool_calls?: { id: string; function: { name: string; arguments: string } }[]
      }
    }[]
    usage?: { prompt_tokens?: number; completion_tokens?: number }
  }
  const choice = body.choices?.[0]?.message ?? {}
  const toolCalls: ToolCall[] = (choice.tool_calls ?? []).map(
    (c: { id: string; function: { name: string; arguments: string } }) => ({
      id: c.id,
      name: c.function.name,
      args: parseArgs(c.function.arguments),
    }),
  )
  return {
    content: typeof choice.content === 'string' ? choice.content : '',
    toolCalls,
    usage: body.usage ?? undefined,
  }
}

/** Streaming variant — reads the provider's SSE feed, accumulating
    content + tool_calls into `acc`, and reports each delta through
    `onDelta(acc)` so the caller can forward text to the member. The
    abort covers stalls between chunks, not just the initial connect. */
async function callModelStream(
  p: Provider,
  messages: ChatMessage[],
  tools: unknown[],
  onDelta: ((acc: ModelReply) => void) | null,
): Promise<ModelReply> {
  if (p.kind === 'bedrock') return callBedrock(p, messages, tools, onDelta)
  const endpoint = providerHttpEndpoint(p)
  if (!endpoint) throw new Error('provider_endpoint_invalid')
  /* The driver wire is request/response — no SSE to forward. One call,
     one delta: the reply arrives whole rather than typing out. */
  if (isPuter(endpoint)) {
    const reply = await callModel(p, messages, tools)
    onDelta?.(reply)
    return reply
  }
  // A stall timer, not a total deadline: the first token gets the full
  // model budget (prefill on a long prompt is slow), then every chunk
  // resets a shorter idle window. A healthy 450-token reply at ~4 tok/s
  // used to be killed at 90s mid-sentence.
  const stall = stallTimer(MODEL_TIMEOUT_MS, STREAM_IDLE_MS)
  const res = await fetch(`${endpoint}/v1/chat/completions`, {
    method: 'POST',
    headers: providerHeaders(p),
    redirect: 'error',
    body: JSON.stringify({
      model: p.model,
      messages,
      tools: tools.length ? tools : undefined,
      max_tokens: 450,
      stream: true,
      // Ollama omits the usage chunk on streams unless asked — without
      // it telemetry loses prompt/completion counts for every call.
      stream_options: { include_usage: true },
      ...routingPrefs(endpoint),
    }),
    signal: stall.signal,
  })
  if (!res.ok || !res.body) {
    stall.done()
    throw new Error(`model_http_${res.status}`)
  }
  const acc: ModelReply = { content: '', toolCalls: [] }
  const partial = new Map<number, { id: string; name: string; args: string }>()
  const reader = res.body.getReader()
  const dec = new TextDecoder()
  let buf = ''
  let received = 0
  for (;;) {
    let step: ReadableStreamReadResult<Uint8Array>
    try {
      step = await reader.read()
    } catch (e) {
      stall.done()
      throw e
    }
    const { done, value } = step
    if (done) break
    stall.bump()
    received += value.byteLength
    if (received > MIRA_MODEL_RESPONSE_LIMIT) {
      stall.done()
      await reader.cancel().catch(() => {})
      throw new Error('model_response_too_large')
    }
    buf += dec.decode(value, { stream: true })
    let cut: number
    while ((cut = buf.indexOf('\n\n')) >= 0) {
      const block = buf.slice(0, cut)
      buf = buf.slice(cut + 2)
      for (const line of block.split('\n')) {
        if (!line.startsWith('data:')) continue
        const data = line.slice(5).trim()
        if (!data || data === '[DONE]') continue
        let chunk: {
          choices?: { delta?: { content?: string; tool_calls?: { index?: number; id?: string; function?: { name?: string; arguments?: string } }[] } }[]
          usage?: { prompt_tokens?: number; completion_tokens?: number }
        }
        try {
          chunk = JSON.parse(data)
        } catch {
          continue
        }
        const delta = chunk.choices?.[0]?.delta ?? {}
        if (typeof delta.content === 'string' && delta.content) {
          acc.content += delta.content
          onDelta?.(acc)
        }
        if (Array.isArray(delta.tool_calls)) {
          for (const tc of delta.tool_calls) {
            const i = tc.index ?? partial.size
            const cur = partial.get(i) ?? { id: '', name: '', args: '' }
            cur.id = tc.id ?? cur.id
            cur.name = tc.function?.name ?? cur.name
            cur.args += tc.function?.arguments ?? ''
            partial.set(i, cur)
          }
          // Live count for onDelta — args stay unparsed mid-stream.
          acc.toolCalls = [...partial.entries()]
            .sort((a, b) => a[0] - b[0])
            .map(([, v], i) => ({ id: v.id || `call_${i}`, name: v.name, args: {} }))
        }
        if (chunk.usage) acc.usage = chunk.usage
      }
    }
  }
  stall.done()
  acc.toolCalls = [...partial.entries()]
    .sort((a, b) => a[0] - b[0])
    .map(([, v], i) => ({ id: v.id || `call_${i}`, name: v.name, args: parseArgs(v.args) }))
  return acc
}

/** Idle window between stream chunks once tokens are flowing. */
const STREAM_IDLE_MS = 30_000

function stallTimer(firstMs: number, idleMs: number) {
  const ctrl = new AbortController()
  let timer = setTimeout(() => ctrl.abort(new Error('model_stalled')), firstMs)
  return {
    signal: ctrl.signal,
    bump() {
      clearTimeout(timer)
      timer = setTimeout(() => ctrl.abort(new Error('model_stalled')), idleMs)
    },
    done() {
      clearTimeout(timer)
    },
  }
}

/** runModel with streaming — same chain/telemetry contract, plus
    `onDelta(acc)` during generation. Falls back to the next rung on a
    failed stream (a mid-stream failure sends partial text upstream —
    callers treat any emitted text for that call as discardable). */
export async function runModelStream(
  db: SupabaseClient,
  userId: string,
  route: string,
  providers: Provider[],
  messages: ChatMessage[],
  tools: unknown[],
  onDelta: ((acc: ModelReply) => void) | null,
): Promise<{ reply: ModelReply; provider: Provider } | null> {
  for (const p of providers) {
    const started = Date.now()
    try {
      const reply = await callModelStream(p, messages, tools, onDelta)
      await recordTelemetry(db, userId, {
        route: providerRoute(p, route),
        provider_id: p.id,
        rung: p.rung,
        latency_ms: Date.now() - started,
        prompt_tokens: reply.usage?.prompt_tokens ?? null,
        completion_tokens: reply.usage?.completion_tokens ?? null,
        outcome: 'ok',
      })
      return { reply, provider: p }
    } catch (e) {
      const err = e instanceof Error ? e.message : String(e)
      await recordTelemetry(db, userId, {
        route: providerRoute(p, route),
        provider_id: p.id,
        rung: p.rung,
        latency_ms: Date.now() - started,
        outcome: err === 'model_http_429' ? 'throttled' : 'error',
        detail: { err },
      })
    }
  }
  return null
}

/**
 * One generation over the chain — first rung that answers wins, each
 * attempt logged. Null when every enabled rung failed.
 */
export async function runModel(
  db: SupabaseClient,
  userId: string,
  route: string,
  providers: Provider[],
  messages: ChatMessage[],
  tools: unknown[],
): Promise<{ reply: ModelReply; provider: Provider } | null> {
  for (const p of providers) {
    const started = Date.now()
    try {
      const reply = await callModel(p, messages, tools)
      await recordTelemetry(db, userId, {
        route: providerRoute(p, route),
        provider_id: p.id,
        rung: p.rung,
        latency_ms: Date.now() - started,
        prompt_tokens: reply.usage?.prompt_tokens ?? null,
        completion_tokens: reply.usage?.completion_tokens ?? null,
        outcome: 'ok',
      })
      return { reply, provider: p }
    } catch (e) {
      const err = e instanceof Error ? e.message : String(e)
      await recordTelemetry(db, userId, {
        route: providerRoute(p, route),
        provider_id: p.id,
        rung: p.rung,
        latency_ms: Date.now() - started,
        outcome: err === 'model_http_429' ? 'throttled' : 'error',
        detail: { err },
      })
    }
  }
  return null
}

/** One provider's embedding attempt — the OpenAI wire or, for
    kind='bedrock', Cohere InvokeModel. `inputType` only exists on the
    bedrock path (Cohere's document/query routing hint). */
async function embedAttempt(
  p: Provider,
  text: string,
  inputType: EmbedInputType,
): Promise<{ vector: number[]; inputTokens?: number }> {
  if (p.kind === 'bedrock') {
    const err = bedrockCanadaError(p)
    if (err) throw new Error(err)
    const creds = bedrockCredentials(p, env)
    return await bedrockEmbed(p, creds, text, inputType, AbortSignal.timeout(EMBED_TIMEOUT_MS))
  }
  const endpoint = providerHttpEndpoint(p)
  if (!endpoint) throw new Error('provider_endpoint_invalid')
  const res = await fetch(`${endpoint}/v1/embeddings`, {
    method: 'POST',
    headers: providerHeaders(p),
    redirect: 'error',
    body: JSON.stringify({ model: p.model, input: text }),
    signal: AbortSignal.timeout(EMBED_TIMEOUT_MS),
  })
  if (!res.ok) throw new Error(`embed_http_${res.status}`)
  const body = (await readProviderJson(res)) as { data?: { embedding?: unknown }[] }
  const vector = body.data?.[0]?.embedding
  if (!Array.isArray(vector)) throw new Error('embed_empty')
  return { vector: vector as number[] }
}

/** Embeddings over the 'mira_embed' route — null when no rung answers.
    Query-side callers leave `inputType` at search_query; indexers pass
    search_document. `dims` asserts the vector size a caller is writing
    (a 1024 backfill must never bank a 768 answer). */
export async function embed(
  db: SupabaseClient,
  userId: string,
  text: string,
  inputType: EmbedInputType = 'search_query',
  dims?: number,
): Promise<{ vector: number[]; model: string; provider_id: string } | null> {
  const providers = await resolveProviders(db, 'mira_embed', false)
  for (const p of providers) {
    const started = Date.now()
    try {
      const out = await embedAttempt(p, text, inputType)
      if (dims != null && out.vector.length !== dims) throw new Error('embed_dims')
      await recordTelemetry(db, userId, {
        route: 'mira_embed',
        provider_id: p.id,
        rung: p.rung,
        latency_ms: Date.now() - started,
        prompt_tokens: out.inputTokens ?? null,
        outcome: 'ok',
      })
      return { vector: out.vector, model: p.model, provider_id: p.id }
    } catch (e) {
      const err = e instanceof Error ? e.message : String(e)
      await recordTelemetry(db, userId, {
        route: 'mira_embed',
        provider_id: p.id,
        rung: p.rung,
        latency_ms: Date.now() - started,
        outcome: err === 'embed_http_429' ? 'throttled' : 'error',
        detail: { err },
      })
    }
  }
  return null
}
