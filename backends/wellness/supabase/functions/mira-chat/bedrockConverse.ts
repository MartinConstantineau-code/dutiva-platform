/**
 * Bedrock wire — the pure half. Everything the `bedrock` provider kind
 * needs that does not touch the AWS SDK, Deno or the network: the
 * Canada-only rule, the OpenAI→Converse request mapping, the
 * ConverseStream event reducer, and the Cohere InvokeModel
 * request/response shapes. bedrock.ts wraps this in the official AWS
 * SDK calls; providers.ts dispatches on `kind === 'bedrock'`.
 *
 * Pure — Deno regression coverage exercises it without AWS or the network.
 */
import type { ChatMessage, ModelReply, ToolCall } from './providers.ts'

export interface BedrockProviderRef {
  /** The region — a bedrock row's `endpoint` column carries it. */
  endpoint: string
  /** Model id or inference-profile id. */
  model: string
}

/* Canada only: the row must point at a Canadian region AND name a
   Canada-only model id. This is an ALLOWLIST, not a denylist — a
   foreign prefix AWS adds tomorrow must fail closed, not slip through
   as "Canada". Valid iff the id:
     - starts with `ca.` (the Canada cross-Region geo profile, which
       AWS documents as routing only between ca-central-1 and
       ca-west-1), or
     - is a bare in-region id whose first segment is a documented
       provider namespace (an in-region invoke can't leave the region
       by construction).
   Everything else — `us.*`, `global.*`, any other geo prefix, and
   unnamespaced ids like 'TO-CONFIRM' — is refused at load. */
export const CA_REGIONS = new Set(['ca-central-1', 'ca-west-1'])

/** Provider namespaces in AWS's Bedrock model catalog today (the
    pricing page's provider list, checked 2026-11-14). A bare id whose
    first segment is one of these is an in-region model id; anything
    else is a geo profile or junk and falls to the refusal. Add a new
    namespace deliberately — that is the point of the allowlist. */
export const BEDROCK_PROVIDERS = new Set([
  'ai21',
  'amazon',
  'anthropic',
  'cohere',
  'deepseek',
  'google',
  'luma',
  'meta',
  'minimax',
  'mistral',
  'moonshotai',
  'nvidia',
  'openai',
  'qwen',
  'stability',
  'twelvelabs',
  'writer',
  'xai',
  'zai',
])

/** '' when the row is Canada-valid, else the refusal reason. */
export function bedrockCanadaError(p: BedrockProviderRef): string {
  if (!CA_REGIONS.has(p.endpoint)) return 'bedrock_region_not_canada'
  const first = p.model.split('.', 1)[0]
  if (!p.model.startsWith('ca.') && !BEDROCK_PROVIDERS.has(first)) return 'bedrock_model_not_canada'
  return ''
}

/** Chat models Converse can tool-call; embedding ids cannot. A rung
    that can't do tools is refused for routes that need them — it
    throws here, not after streaming a half-answer. */
export function bedrockChatCapable(model: string): boolean {
  return !/embed/i.test(model)
}

export interface ConverseBlock {
  text?: string
  image?: { format: string; source: { bytes: Uint8Array } }
  toolUse?: { toolUseId: string; name: string; input: unknown }
  toolResult?: { toolUseId: string; content: { text: string }[]; status: string }
}

export interface ConverseMessage {
  role: 'user' | 'assistant'
  content: ConverseBlock[]
}

/** data:image/…;base64,… → {format, bytes} for a Converse image block. */
function imageBlock(url: string): ConverseBlock | null {
  const m = /^data:image\/(png|jpe?g|gif|webp);base64,(.+)$/i.exec(url)
  if (!m) return null
  const bytes = Uint8Array.from(atob(m[2]), (c) => c.charCodeAt(0))
  return { image: { format: m[1].toLowerCase().replace('jpg', 'jpeg'), source: { bytes } } }
}

function contentBlocks(content: unknown): ConverseBlock[] {
  if (typeof content === 'string') return content ? [{ text: content }] : []
  if (!Array.isArray(content)) return []
  const out: ConverseBlock[] = []
  for (const part of content as { type?: string; text?: string; image_url?: { url?: string } }[]) {
    if (part?.type === 'text' && part.text) out.push({ text: String(part.text) })
    else if (part?.type === 'image_url' && part.image_url?.url) {
      const b = imageBlock(part.image_url.url)
      if (b) out.push(b)
    }
  }
  return out
}

/**
 * The chat transcript in Converse form. System turns collect into the
 * `system` array; tool results become `toolResult` blocks inside a
 * `user` message (Converse folds the tool role into the user turn —
 * consecutive tool replies merge into one user message so roles still
 * alternate).
 */
export function toConverse(messages: ChatMessage[]): {
  system: { text: string }[]
  messages: ConverseMessage[]
} {
  const system: { text: string }[] = []
  const out: ConverseMessage[] = []
  for (const m of messages) {
    if (m.role === 'system') {
      const text = typeof m.content === 'string' ? m.content : contentBlocks(m.content).map((b) => b.text ?? '').join('')
      if (text) system.push({ text })
      continue
    }
    if (m.role === 'tool') {
      const block: ConverseBlock = {
        toolResult: {
          toolUseId: String(m.tool_call_id ?? ''),
          content: [{ text: typeof m.content === 'string' ? m.content : JSON.stringify(m.content ?? '') }],
          status: 'success',
        },
      }
      const last = out[out.length - 1]
      if (last?.role === 'user') last.content.push(block)
      else out.push({ role: 'user', content: [block] })
      continue
    }
    const role = m.role === 'assistant' ? 'assistant' : 'user'
    const content = contentBlocks(m.content)
    if (Array.isArray(m.tool_calls)) {
      for (const c of m.tool_calls as { id?: string; function?: { name?: string; arguments?: string } }[]) {
        let input: unknown = {}
        try {
          input = JSON.parse(c?.function?.arguments || '{}')
        } catch {
          input = {}
        }
        content.push({ toolUse: { toolUseId: String(c.id ?? ''), name: String(c?.function?.name ?? ''), input } })
      }
    }
    if (!content.length) content.push({ text: '' })
    out.push({ role, content })
  }
  return { system, messages: out }
}

/** OpenAI tool defs → Converse toolConfig (same JSON schema rides along). */
export function toToolConfig(tools: unknown[]): { tools: unknown[] } | undefined {
  if (!tools.length) return undefined
  return {
    tools: tools.map((t) => {
      const f = (t as { function?: { name?: string; description?: string; parameters?: unknown } }).function ?? {}
      return { toolSpec: { name: f.name, description: f.description, inputSchema: { json: f.parameters ?? {} } } }
    }),
  }
}

/** The largest decoded model output the accumulator accepts across all
    text and tool-argument blocks. This is edge-memory headroom for a
    malformed or hostile upstream event stream, not output policy. */
export const BEDROCK_STREAM_RESPONSE_LIMIT = 1024 * 1024

const utf8 = new TextEncoder()

/* ConverseStream → ModelReply. The SDK's `stream` is an async iterable
   of events; this reducer is what bedrock.ts feeds them through —
   and what vitest feeds canned AWS-shaped events. Mirrors the SSE
   accumulator in providers.ts: text appends and fires onDelta,
   toolUse args collect as partial JSON until the block stops. */
export class ConverseAccumulator {
  readonly acc: ModelReply = { content: '', toolCalls: [] }
  private partial = new Map<number, { id: string; name: string; args: string }>()
  private lastParsedArgs: Record<string, unknown> = {}
  private outputBytes = 0

  private chargeOutput(text: string): void {
    const bytes = utf8.encode(text).byteLength
    if (this.outputBytes + bytes > BEDROCK_STREAM_RESPONSE_LIMIT) {
      throw new Error('model_response_too_large')
    }
    this.outputBytes += bytes
  }

  push(event: Record<string, unknown>, onDelta: ((acc: ModelReply) => void) | null): void {
    const err = event.internalServerException ?? event.modelStreamErrorException ??
      event.modelTimeoutException ?? event.serviceUnavailableException ??
      event.throttlingException ?? event.validationException
    if (err) {
      const msg = (err as { message?: string }).message ?? 'stream_error'
      const name = event.throttlingException ? 'model_http_429' : `bedrock_stream_${msg}`.slice(0, 80)
      throw new Error(name)
    }

    const start = event.contentBlockStart as
      | { contentBlockIndex?: number; start?: { toolUse?: { toolUseId?: string; name?: string } } }
      | undefined
    if (start) {
      const i = start.contentBlockIndex ?? this.partial.size
      const tu = start.start?.toolUse
      if (tu) {
        this.partial.set(i, { id: tu.toolUseId ?? '', name: tu.name ?? '', args: '' })
        this.syncToolCalls()
      }
      return
    }

    const delta = event.contentBlockDelta as
      | { contentBlockIndex?: number; delta?: { text?: string; toolUse?: { input?: string } } }
      | undefined
    if (delta) {
      const d = delta.delta ?? {}
      if (typeof d.text === 'string' && d.text) {
        this.chargeOutput(d.text)
        this.acc.content += d.text
        onDelta?.(this.acc)
      }
      if (typeof d.toolUse?.input === 'string') {
        this.chargeOutput(d.toolUse.input)
        const i = delta.contentBlockIndex ?? 0
        const cur = this.partial.get(i) ?? { id: '', name: '', args: '' }
        cur.args += d.toolUse.input
        this.partial.set(i, cur)
        this.syncToolCalls()
      }
      return
    }

    const stop = event.contentBlockStop as { contentBlockIndex?: number } | undefined
    if (stop) {
      const i = stop.contentBlockIndex ?? 0
      const cur = this.partial.get(i)
      if (cur) {
        try {
          this.lastParsedArgs[i] = JSON.parse(cur.args || '{}')
        } catch {
          this.lastParsedArgs[i] = {}
        }
        this.syncToolCalls()
      }
      return
    }

    const meta = event.metadata as
      | { usage?: { inputTokens?: number; outputTokens?: number } }
      | undefined
    if (meta?.usage) {
      this.acc.usage = {
        prompt_tokens: meta.usage.inputTokens ?? undefined,
        completion_tokens: meta.usage.outputTokens ?? undefined,
      }
    }
  }

  /** Live tool-call view — args stay unparsed until the block stops,
      same contract as the SSE loop (mid-stream callers see names). */
  private syncToolCalls() {
    this.acc.toolCalls = [...this.partial.entries()]
      .sort((a, b) => a[0] - b[0])
      .map(([i, v], n) => ({
        id: v.id || `call_${n}`,
        name: v.name,
        args: this.lastParsedArgs[i] ?? {},
      })) as ToolCall[]
  }
}

/** Cohere Embed on InvokeModel — the request body. `inputType` is the
    Cohere routing hint: documents when indexing, queries when matching. */
export type EmbedInputType = 'search_document' | 'search_query'

export function cohereEmbedBody(text: string, inputType: EmbedInputType): Record<string, unknown> {
  return {
    texts: [text],
    input_type: inputType,
    truncate: 'END',
    embedding_types: ['float'],
  }
}

/** Cohere's reply — `embeddings.float[0]` when embedding_types was sent,
    plain `embeddings[0]` when it wasn't; `input_text_tokens` when the
    model reports it (the header count is the primary source — the
    caller merges it in). */
export function readCohereEmbed(body: unknown): { vector: number[]; inputTokens?: number } | null {
  const b = body as { embeddings?: { float?: number[][] } | number[][]; input_text_tokens?: number }
  const e = b?.embeddings
  const vector = Array.isArray(e) ? e[0] : e?.float?.[0]
  if (!Array.isArray(vector)) return null
  const inputTokens = typeof b?.input_text_tokens === 'number' ? b.input_text_tokens : undefined
  return { vector, inputTokens }
}
