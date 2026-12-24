/**
 * Shared upstream dispatch for OpenAI-compatible model providers.
 *
 * Every dutiva-* function that completes against `ai_model_routes` /
 * `ai_model_providers` calls `{base_url}/chat/completions`. Until now each
 * function carried its own copy of that call — and each copy required a
 * bearer secret, which ruled out keyless providers the route table already
 * allows (`provider_type` 'local' / 'custom': tenant-controlled
 * OpenAI-compatible endpoints in the docs/LOCAL_INFERENCE.md §7 shape (a),
 * "completion-only local": RAG, prompts and metering stay server-side,
 * only this POST goes to the tenant endpoint). The endpoint still must be
 * valid HTTPS outside loopback-only disposable validation.
 *
 * Kept dependency-free (no npm:/jsr: imports, no Deno globals) so the pure
 * parts are unit-testable under Vitest — the functions inject `Deno.env.get`.
 */

import { readJsonAtMost, readTextAtMost } from './httpBody.ts'

/* ── Types ─────────────────────────────────────────────────────────────── */

export interface UpstreamProvider {
  base_url: string | null
  /** Env var NAME holding the API key — null/empty means the endpoint takes
   *  no credentials (typical for local servers). */
  secret_ref: string | null
}

/** OpenAI multimodal content part. Text is still sent as a plain string when
 *  there are no attachments — not every local server accepts parts arrays. */
export type UpstreamContentPart =
  { type: 'text'; text: string } | { type: 'image_url'; image_url: { url: string } }

export interface UpstreamMessage {
  role: 'system' | 'user' | 'assistant'
  content: string | UpstreamContentPart[]
}

export type AttachmentKind = 'image' | 'document'

/** Wire shape the client sends (`sendAdvisorMessage` → `attachments`). */
export interface AdvisorAttachment {
  kind: AttachmentKind
  name: string
  /** `data:<mime>;base64,<…>` for images. */
  data_url?: string
  /** Client-extracted text for documents (PDF/DOCX/XLSX/plain-text). */
  text?: string
}

export type Modality = 'text' | 'image' | 'document'

/* ── Limits ────────────────────────────────────────────────────────────── */

export const MAX_ATTACHMENTS = 4
/** ~5 MB decoded → ~6.7 MB of base64; enough for a phone photo of a posting
 *  without letting a single turn dwarf the context window. */
export const MAX_IMAGE_DATA_URL_CHARS = 7_000_000
export const MAX_IMAGE_BYTES = 5 * 1024 * 1024
/** Extracted document text is inlined as prompt text — cap per file and in
 *  total so a 200-page PDF cannot buy an unbounded input bill. */
export const MAX_DOCUMENT_TEXT_CHARS = 20_000
export const MAX_TOTAL_DOCUMENT_CHARS = 40_000
const MAX_ATTACHMENT_NAME_CHARS = 120

/** Data-URL images the vision pipeline accepts. SVG is excluded on purpose —
 *  it is markup, not a raster, and an HTML-bearing payload has no business
 *  being inlined into a prompt. */
export const IMAGE_MIME_ALLOWLIST = new Set(['image/png', 'image/jpeg', 'image/webp', 'image/gif'])

/* ── Provider plumbing ─────────────────────────────────────────────────── */

function loopbackHostname(hostname: string): boolean {
  const host = hostname.toLowerCase().replace(/\.$/, '')
  if (host === 'localhost' || host === '[::1]' || host === '::1') return true
  const parts = host.split('.')
  return parts.length === 4 && parts.every((part) => /^\d+$/.test(part)) &&
    Number(parts[0]) === 127 && parts.every((part) => Number(part) <= 255)
}

/** A provider base URL that may receive member content or a bearer. HTTPS
 *  outside loopback-only validation; no userinfo, query, fragment or
 *  surrounding whitespace may smuggle another authority into the row. */
export function modelProviderBaseUrl(raw: string | null | undefined): string | null {
  const url = raw ?? ''
  if (!url || url.trim() !== url) return null
  let parsed: URL
  try {
    parsed = new URL(url)
  } catch {
    return null
  }
  const authority = /^[A-Za-z][A-Za-z0-9+.-]*:\/\/([^/?#]+)/.exec(url)?.[1]
  if (!authority || authority.includes('@')) return null
  if (parsed.username || parsed.password || parsed.search || parsed.hash) return null
  if (parsed.protocol === 'https:') return url.replace(/\/+$/, '')
  if (parsed.protocol !== 'http:' || !loopbackHostname(parsed.hostname)) return null
  return url.replace(/\/+$/, '')
}

/** `{base}/chat/completions` — tolerates a configured trailing slash and a
 *  `/v1`-style root, which is what every local server exposes. */
export function chatCompletionsUrl(baseUrl: string): string {
  return `${baseUrl.replace(/\/+$/, '')}/chat/completions`
}

export type ApiKeyResult = { apiKey: string | null } | { missingSecret: string }

/**
 * Resolve the provider credential. Three honest states:
 * - `secret_ref` unset → keyless local endpoint, no Authorization header.
 * - `secret_ref` set and the env var resolves → bearer token.
 * - `secret_ref` set but the env var is absent → config error, fail loudly
 *   (a typo'd ref must not silently downgrade to an unauthenticated call).
 */
export function resolveApiKey(
  secretRef: string | null | undefined,
  envGet: (name: string) => string | undefined,
): ApiKeyResult {
  const ref = (secretRef ?? '').trim()
  if (!ref) return { apiKey: null }
  const key = envGet(ref)
  if (!key) return { missingSecret: ref }
  return { apiKey: key }
}

export function upstreamHeaders(apiKey: string | null): Record<string, string> {
  const headers: Record<string, string> = { 'Content-Type': 'application/json' }
  if (apiKey) headers['Authorization'] = `Bearer ${apiKey}`
  return headers
}

export const DEFAULT_UPSTREAM_TIMEOUT_MS = 120_000

/* Hard outer transport bound for one completion response, plain or SSE.
   Current routed replies are orders of magnitude smaller; this is an edge
   memory/cost ceiling for a malformed, compromised or hostile upstream, not
   output-length policy. */
export const MODEL_UPSTREAM_RESPONSE_LIMIT = 1024 * 1024
/* Error details are only logged/metered as a short prefix. This bounds the
   body read while preserving that diagnostic. */
export const MODEL_UPSTREAM_ERROR_LIMIT = 16 * 1024

/** Provider params a route's `config.params` may forward verbatim into the
 *  chat/completions body — model behaviour knobs only (reasoning effort,
 *  thinking toggles, sampling penalties). Whitelisted so a stray config key
 *  can never overwrite `messages`, `model`, or `stream`. */
const ROUTE_PARAM_KEYS = new Set([
  'reasoning_effort',
  'thinking',
  'chat_template_kwargs',
  'top_p',
  'presence_penalty',
  'frequency_penalty',
  'stop',
])

export function routeBodyExtras(config: unknown): Record<string, unknown> {
  const params = (config as Record<string, unknown> | null)?.params
  if (!params || typeof params !== 'object' || Array.isArray(params)) return {}
  const out: Record<string, unknown> = {}
  for (const [k, v] of Object.entries(params as Record<string, unknown>)) {
    if (ROUTE_PARAM_KEYS.has(k)) out[k] = v
  }
  return out
}

/** Route-set `max_tokens` ceiling — a positive finite number wins, anything
    else falls back to the caller's default so a malformed config can't zero
    a reply budget. */
export function routeMaxTokens(config: unknown, fallback: number): number {
  const raw = (config as Record<string, unknown> | null)?.max_tokens
  return typeof raw === 'number' && Number.isFinite(raw) && raw > 0 ? raw : fallback
}

/**
 * One POST to the provider. Throws on network failure / timeout — callers
 * map that to their own 502 path. `AbortSignal.timeout` is supported on the
 * edge runtime; a slow local model must not pin the function open forever.
 */
export async function postChatCompletion(
  provider: UpstreamProvider,
  apiKey: string | null,
  body: Record<string, unknown>,
  timeoutMs: number = DEFAULT_UPSTREAM_TIMEOUT_MS,
): Promise<Response> {
  if (!(provider.base_url ?? '').trim()) throw new Error('provider has no base_url')
  const base = modelProviderBaseUrl(provider.base_url)
  if (!base) throw new Error('provider_endpoint_invalid')
  return await fetch(chatCompletionsUrl(base), {
    method: 'POST',
    headers: upstreamHeaders(apiKey),
    body: JSON.stringify(body),
    // A provider answer must come from the configured authority itself. A
    // redirected POST could otherwise carry member prompt content — and a
    // bearer key where one is configured — to a host no route selected.
    redirect: 'error',
    signal: AbortSignal.timeout(timeoutMs),
  })
}

/* ── Streaming ───────────────────────────────────────────────────────────
   When a request goes out with `stream: true`, the provider answers with
   `text/event-stream`: `data: {…}` lines whose `choices[].delta.content`
   carry the text piece by piece, ended by `data: [DONE]`. These helpers
   parse that wire shape; callers decide which pieces reach the client. */

/**
 * Incremental parser for upstream SSE. Feed decoded chunks; it fires
 * `onDelta` per content piece and `onReasoning` per reasoning piece
 * (reasoning-capable models stream `delta.reasoning_content` before the
 * reply), accumulating both texts. `data:` lines split across chunks are
 * buffered until their newline arrives; anything that is not a `data:`
 * JSON object (keepalives, comments, `[DONE]`) is skipped.
 */
export function createSseDeltaParser(
  onDelta: (text: string) => void,
  onReasoning?: (text: string) => void,
): {
  push: (chunk: string) => void
  readonly text: string
  readonly reasoning: string
} {
  let buffer = ''
  let full = ''
  let thinking = ''
  return {
    push(chunk) {
      buffer += chunk
      let idx: number
      while ((idx = buffer.indexOf('\n')) >= 0) {
        const line = buffer.slice(0, idx).trim()
        buffer = buffer.slice(idx + 1)
        if (!line.startsWith('data:')) continue
        const data = line.slice(5).trim()
        if (data === '[DONE]') continue
        try {
          const obj = JSON.parse(data) as {
            choices?: { delta?: { content?: unknown; reasoning_content?: unknown } }[]
          }
          const delta = obj.choices?.[0]?.delta
          const thought = delta?.reasoning_content
          if (typeof thought === 'string' && thought !== '') {
            thinking += thought
            onReasoning?.(thought)
          }
          const piece = delta?.content
          if (typeof piece === 'string' && piece !== '') {
            full += piece
            onDelta(piece)
          }
        } catch {
          /* partial or non-JSON keepalive line — skip */
        }
      }
    },
    get text() {
      return full
    },
    get reasoning() {
      return thinking
    },
  }
}

/** Reads a bounded upstream error body for diagnostics. An oversized body is
    itself the diagnostic; it is never buffered whole for a slice. */
export async function readUpstreamErrorText(upstream: Response): Promise<string> {
  const text = await readTextAtMost(upstream, MODEL_UPSTREAM_ERROR_LIMIT)
  return text ?? '[upstream error body exceeded its byte ceiling]'
}

/** Reads one non-streamed completion JSON body within the outer transport
    ceiling. Malformed, oversized and unreadable bodies all throw so callers
    keep their existing upstream-failure path. */
export async function readUpstreamJson(upstream: Response): Promise<unknown> {
  const read = await readJsonAtMost(upstream, MODEL_UPSTREAM_RESPONSE_LIMIT)
  if (read.kind === 'too_large') throw new Error('upstream response exceeded its byte ceiling')
  if (read.kind === 'bad_json') throw new Error('upstream response was not valid JSON')
  return read.value
}

/**
 * Read an upstream response to completion — streamed or plain JSON —
 * forwarding each reply piece to `onDelta` and each reasoning piece to
 * `onReasoning`, resolving with both full texts. Reasoning arrives only
 * when the routed model produces it (`reasoning_effort` et al.); a plain
 * text model resolves `reasoning: ''`. The JSON fallback reads
 * `message.reasoning_content`, the non-streamed shape.
 */
export async function readUpstreamCompletion(
  upstream: Response,
  onDelta: (text: string) => void,
  onReasoning?: (text: string) => void,
): Promise<{ text: string; reasoning: string }> {
  const contentType = upstream.headers.get('content-type') ?? ''
  if (!contentType.includes('text/event-stream') || !upstream.body) {
    const payload = (await readUpstreamJson(upstream)) as {
      choices?: { message?: { content?: string; reasoning_content?: string } }[]
    }
    const message = payload.choices?.[0]?.message ?? {}
    const text = message.content ?? ''
    const reasoning = message.reasoning_content ?? ''
    if (reasoning) onReasoning?.(reasoning)
    if (text) onDelta(text)
    return { text, reasoning }
  }
  const parser = createSseDeltaParser(onDelta, onReasoning)
  const reader = upstream.body.getReader()
  const decoder = new TextDecoder()
  let received = 0
  for (;;) {
    const { done, value } = await reader.read()
    if (done) break
    received += value.byteLength
    if (received > MODEL_UPSTREAM_RESPONSE_LIMIT) {
      await reader.cancel().catch(() => {})
      throw new Error('upstream stream exceeded its byte ceiling')
    }
    parser.push(decoder.decode(value, { stream: true }))
  }
  parser.push(decoder.decode())
  return { text: parser.text, reasoning: parser.reasoning }
}

/**
 * Same read, text only — for callers whose surface has no thinking
 * display (reactions, batch jobs). Reasoning pieces are captured and
 * discarded.
 */
export async function readUpstreamText(
  upstream: Response,
  onDelta: (text: string) => void,
): Promise<string> {
  return (await readUpstreamCompletion(upstream, onDelta)).text
}

/* ── Attachments ───────────────────────────────────────────────────────── */

export type AttachmentError =
  'too_many' | 'bad_shape' | 'bad_image_mime' | 'image_too_large' | 'document_too_large' | 'empty'

export type AttachmentsResult = { attachments: AdvisorAttachment[] } | { error: AttachmentError }

const DATA_URL_HEADER_RE = /^data:([a-z0-9.+-]+\/[a-z0-9.+-]+);base64$/i
/* Body charset must NOT be an anchored `…$` match — regex engines
   backtrack the whole payload on that shape and a multi-MB image can
   overflow the call stack. The negated class finds the first bad char
   linearly instead. */
const DATA_URL_BODY_BAD_CHAR = /[^a-z0-9+/=\s]/i

function sanitizeName(raw: unknown): string | null {
  if (typeof raw !== 'string') return null
  const name = raw.trim().slice(0, MAX_ATTACHMENT_NAME_CHARS)
  return name || 'attachment'
}

/**
 * Validate the client-sent `attachments` array. Documents arrive already
 * extracted to text (parsing happens in the browser); images arrive as data
 * URLs. Anything else is rejected before it can reach the prompt.
 */
export function parseAttachments(raw: unknown): AttachmentsResult {
  if (raw === undefined || raw === null) return { attachments: [] }
  if (!Array.isArray(raw)) return { error: 'bad_shape' }
  if (raw.length > MAX_ATTACHMENTS) return { error: 'too_many' }

  const out: AdvisorAttachment[] = []
  let totalDocChars = 0
  for (const item of raw) {
    if (item === null || typeof item !== 'object' || Array.isArray(item)) {
      return { error: 'bad_shape' }
    }
    const a = item as Record<string, unknown>
    const kind = a.kind
    const name = sanitizeName(a.name)
    if (!name) return { error: 'bad_shape' }

    if (kind === 'image') {
      const dataUrl = typeof a.data_url === 'string' ? a.data_url : ''
      const comma = dataUrl.indexOf(',')
      const mime =
        comma < 0
          ? ''
          : (DATA_URL_HEADER_RE.exec(dataUrl.slice(0, comma))?.[1] ?? '').toLowerCase()
      if (!IMAGE_MIME_ALLOWLIST.has(mime)) return { error: 'bad_image_mime' }
      if (dataUrl.length > MAX_IMAGE_DATA_URL_CHARS) return { error: 'image_too_large' }
      if (comma === dataUrl.length - 1) return { error: 'bad_image_mime' }
      if (DATA_URL_BODY_BAD_CHAR.test(dataUrl.slice(comma + 1))) return { error: 'bad_image_mime' }
      out.push({ kind: 'image', name, data_url: dataUrl })
      continue
    }

    if (kind === 'document') {
      const text = typeof a.text === 'string' ? a.text.trim() : ''
      if (!text) return { error: 'empty' }
      if (text.length > MAX_DOCUMENT_TEXT_CHARS) return { error: 'document_too_large' }
      totalDocChars += text.length
      if (totalDocChars > MAX_TOTAL_DOCUMENT_CHARS) return { error: 'document_too_large' }
      out.push({ kind: 'document', name, text })
      continue
    }

    return { error: 'bad_shape' }
  }
  return { attachments: out }
}

/**
 * Modalities declared by the active route — `config.modalities`, e.g.
 * `["text","image","document"]`. Absent/malformed → text-only, the safe
 * default for every route that predates attachments.
 */
export function routeModalities(config: unknown): Set<Modality> {
  const raw = (config as Record<string, unknown> | null)?.modalities
  const out = new Set<Modality>(['text'])
  if (Array.isArray(raw)) {
    for (const m of raw) {
      if (m === 'image' || m === 'document') out.add(m)
    }
  }
  return out
}

/**
 * The first modality the attachments need that the route does not declare —
 * currently only 'image' (documents inline to text, so every model accepts
 * them). Returns null when nothing is missing.
 */
export function missingModality(
  attachments: AdvisorAttachment[],
  modalities: Set<Modality>,
): Modality | null {
  if (attachments.some((a) => a.kind === 'image') && !modalities.has('image')) {
    return 'image'
  }
  return null
}

/**
 * The user message as upstream content: plain string when there is nothing
 * attached, OpenAI content parts when there is. Document text is inlined as
 * labelled text parts so text-only models still see it.
 */
export function userMessageContent(
  message: string,
  attachments: AdvisorAttachment[],
): string | UpstreamContentPart[] {
  if (attachments.length === 0) return message
  const parts: UpstreamContentPart[] = [{ type: 'text', text: message }]
  for (const a of attachments) {
    if (a.kind === 'document' && a.text) {
      parts.push({
        type: 'text',
        text: `Attached document "${a.name}":\n---\n${a.text}\n---`,
      })
    } else if (a.kind === 'image' && a.data_url) {
      parts.push({ type: 'image_url', image_url: { url: a.data_url } })
    }
  }
  return parts
}

/**
 * What persists in `conversations.messages`: the text plus a one-line
 * attachment manifest. Raw data URLs never touch the table (a 6 MB base64
 * column per turn would swamp it), but the model still knows on follow-ups
 * that an image/document was attached.
 */
export function persistedUserContent(message: string, attachments: AdvisorAttachment[]): string {
  if (attachments.length === 0) return message
  const manifest = attachments.map((a) => `[Attached ${a.kind}: ${a.name}]`).join('\n')
  return `${manifest}\n${message}`
}
