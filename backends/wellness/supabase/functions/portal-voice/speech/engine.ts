/**
 * The voice-engine adapter for `format:"parts"`. The model is not chosen
 * yet: the only production implementation is the HTTP voice server below,
 * configured entirely by env. Its request/response is the contract a
 * future voice server implements (docs/wiki/Voice.md):
 *
 *   POST {MIRA_VOICE_URL}/synthesize
 *   Authorization: Bearer {MIRA_VOICE_KEY}
 *   {"text": "<spoken text>", "lang": "en"|"fr", "voice": "name@version"}
 *   → 200 {"wav": "<base64 WAV>", "word_durations_ms": [..]?}
 *
 * `word_durations_ms`, when present, is one non-negative duration per
 * whitespace-separated word of `text`, and selects the track's
 * `timing:"model"` path. The engine sees only the spoken text —
 * say-as/respellings already applied; captions keep the written sentence.
 * Nothing is stored or logged: counts, durations and error codes only.
 */
import { base64Decode } from './b64.ts'
import { wordTokens } from './sentences.ts'
import { decodeWav } from './wav.ts'

export interface SynthesizeInput {
  /** The spoken text (pronunciation substitutions already applied). */
  text: string
  lang: string
  /** The configured voice id, `name@version`. */
  voice: string
  signal: AbortSignal
}

export interface SynthesizeResult {
  pcm: Int16Array
  sampleRate: number
  /** Per-word durations of `text`'s words, when the engine aligns. */
  wordDurationsMs?: number[]
}

/** The engine adapter: one sentence in, its PCM out. */
export interface VoiceEngine {
  synthesize(input: SynthesizeInput): Promise<SynthesizeResult>
}

export interface VoiceConfig {
  url: string
  key: string
  /** The voice id this engine speaks, `name@version`. */
  id: string
  /** Languages it speaks (`MIRA_VOICE_LANGS`, default `['en']`). */
  langs: string[]
}

/** Per-sentence synthesis deadline; `MIRA_VOICE_TIMEOUT_MS`, default 20 s. */
export const DEFAULT_SENTENCE_TIMEOUT_MS = 20_000

export function sentenceTimeoutMs(env: { get(k: string): string | undefined }): number {
  const raw = env.get('MIRA_VOICE_TIMEOUT_MS')
  if (raw === undefined) return DEFAULT_SENTENCE_TIMEOUT_MS
  const n = Number(raw)
  return Number.isFinite(n) && n > 0 ? n : DEFAULT_SENTENCE_TIMEOUT_MS
}

/** Whole-request speech budget; `MIRA_VOICE_TOTAL_TIMEOUT_MS`, default
    120 s — safely under the Supabase edge-function wall clock (150 s on
    the free plan, 400 s on paid, per docs/guides/functions/limits): past
    it the platform kills the stream silently, which the core would read
    as truncated rather than `voice_timeout`. */
export const DEFAULT_TOTAL_TIMEOUT_MS = 120_000

export function totalTimeoutMs(env: { get(k: string): string | undefined }): number {
  const raw = env.get('MIRA_VOICE_TOTAL_TIMEOUT_MS')
  if (raw === undefined) return DEFAULT_TOTAL_TIMEOUT_MS
  const n = Number(raw)
  return Number.isFinite(n) && n > 0 ? n : DEFAULT_TOTAL_TIMEOUT_MS
}

/** Bound on sentences per `format:"parts"` request — each one is an
    upstream synthesis, and a capped 2,000-char text can still hold
    hundreds ("Ok. " × 500). `MIRA_VOICE_MAX_SENTENCES`, default 100:
    far above a real reply (a full cap is ~25–30 sentences) and under
    what the 120 s budget could drive. */
export const DEFAULT_MAX_SENTENCES = 100

export function maxSentences(env: { get(k: string): string | undefined }): number {
  const raw = env.get('MIRA_VOICE_MAX_SENTENCES')
  if (raw === undefined) return DEFAULT_MAX_SENTENCES
  const n = Number(raw)
  return Number.isFinite(n) && n > 0 ? Math.floor(n) : DEFAULT_MAX_SENTENCES
}

/** The core's `VoiceId::parse`: `name@version`, name 1–32 chars starting
    lowercase ASCII then lowercase/digit/`-`, version 1–9 digits without a
    leading zero. A misconfigured id would make every part `voice`. */
export function voiceIdOk(id: string): boolean {
  const at = id.indexOf('@')
  if (at <= 0) return false
  const name = id.slice(0, at)
  const version = id.slice(at + 1)
  const nameOk =
    name.length >= 1 &&
    name.length <= 32 &&
    /^[a-z]/.test(name) &&
    /^[a-z0-9-]+$/.test(name)
  const versionOk =
    version.length >= 1 &&
    version.length <= 9 &&
    /^[1-9][0-9]*$/.test(version)
  return nameOk && versionOk && id.indexOf('@', at + 1) === -1
}

function loopbackHostname(hostname: string): boolean {
  const host = hostname.toLowerCase().replace(/\.$/, '')
  if (host === 'localhost' || host === '[::1]' || host === '::1') return true
  const parts = host.split('.')
  return parts.length === 4 && parts.every((part) => /^\d+$/.test(part)) &&
    Number(parts[0]) === 127 && parts.every((part) => Number(part) <= 255)
}

/** A provider base URL is HTTPS everywhere except a plaintext loopback
    development/disposable-validation host. Credentials, query strings,
    fragments and surrounding whitespace are configuration errors: fail
    closed rather than silently sending member audio or text there. */
export function providerBaseUrlOk(url: string): boolean {
  if (!url || url.trim() !== url) return false
  let u: URL
  try {
    u = new URL(url)
  } catch {
    return false
  }
  if (u.username || u.password || u.search || u.hash) return false
  if (u.protocol === 'https:') return true
  return u.protocol === 'http:' && loopbackHostname(u.hostname)
}

/** The validated provider base in the exact shape endpoint paths are
    appended to: no trailing slash, or null when it is not trustworthy. */
export function providerBaseUrl(raw: string | undefined): string | null {
  if (!raw || !providerBaseUrlOk(raw)) return null
  return raw.replace(/\/+$/, '')
}

/** The voice server is always `https:` — `http:` only for local
    development on loopback. Anything else is treated as unconfigured
    (503 `cloud_off`), never fetched. */
export function voiceUrlOk(url: string): boolean {
  return providerBaseUrlOk(url)
}

/**
 * The configured voice engine, or null when `MIRA_VOICE_URL`,
 * `MIRA_VOICE_KEY` or `MIRA_VOICE_ID` is unset, the id fails
 * `voiceIdOk`, or the url fails `voiceUrlOk` — `format:"parts"` then
 * answers 503 `cloud_off`. `MIRA_VOICE_LANGS`
 * (comma-separated, default `en` — June ships English only; a `lang`
 * outside it gets `voice_not_configured`) says which languages it speaks;
 * `action=status` reports it as `voices`.
 */
export function voiceConfig(env: { get(k: string): string | undefined }): VoiceConfig | null {
  const url = env.get('MIRA_VOICE_URL')
  const key = env.get('MIRA_VOICE_KEY')?.trim()
  const id = env.get('MIRA_VOICE_ID')?.trim()
  if (!url || !key || !id || !voiceIdOk(id) || !voiceUrlOk(url)) return null
  const langsRaw = env.get('MIRA_VOICE_LANGS')?.trim()
  const langs = langsRaw
    ? langsRaw.split(',').map((l) => l.trim().toLowerCase()).filter(Boolean)
    : ['en']
  return { url: url.replace(/\/+$/, ''), key, id, langs }
}

/** `action=status`'s `voices`: each configured language → the voice id,
    or an empty object when no engine is configured. */
export function statusVoices(config: VoiceConfig | null): Record<string, string> {
  const out: Record<string, string> = {}
  if (!config) return out
  for (const lang of config.langs) out[lang] = config.id
  return out
}

/** Bound on the upstream response body — a part is at most 60 s of
    16-bit mono at ≤48 kHz (~5.8 MB of WAV) plus JSON overhead. A body
    that declares or grows past it is an upstream failure, read capped
    rather than trusted. */
export const MAX_BODY_BYTES = 8 * 1024 * 1024

async function readCapped(res: Response, max: number): Promise<Uint8Array> {
  const declared = Number(res.headers.get('content-length'))
  if (Number.isFinite(declared) && declared > max) throw new Error('voice_upstream')
  if (!res.body) return new Uint8Array(0)
  const reader = res.body.getReader()
  const chunks: Uint8Array[] = []
  let total = 0
  for (;;) {
    const { done, value } = await reader.read()
    if (done) break
    chunks.push(value)
    total += value.byteLength
    if (total > max) {
      await reader.cancel().catch(() => {})
      throw new Error('voice_upstream')
    }
  }
  const out = new Uint8Array(total)
  let at = 0
  for (const c of chunks) {
    out.set(c, at)
    at += c.byteLength
  }
  return out
}

/** The `format:"parts"` engine for a configured voice server. */
export function httpVoiceEngine(config: VoiceConfig, timeoutMs: number): VoiceEngine {
  return {
    async synthesize({ text, lang, voice, signal }) {
    const deadline = AbortSignal.timeout(timeoutMs)
    const combined = AbortSignal.any([signal, deadline])
    let res: Response
    try {
      res = await fetch(`${config.url}/synthesize`, {
        method: 'POST',
        headers: {
          'content-type': 'application/json',
          authorization: `Bearer ${config.key}`,
        },
        body: JSON.stringify({ text, lang, voice }),
        redirect: 'error',
        signal: combined,
      })
    } catch (e) {
      if (deadline.aborted && !signal.aborted) throw new Error('voice_timeout')
      throw e
    }
    if (!res.ok) throw new Error('voice_upstream')
    let body: { wav?: unknown; word_durations_ms?: unknown }
    try {
      body = JSON.parse(new TextDecoder().decode(await readCapped(res, MAX_BODY_BYTES)))
    } catch {
      throw new Error('voice_upstream')
    }
    if (typeof body.wav !== 'string') throw new Error('voice_upstream')
    let wavBytes: Uint8Array
    try {
      wavBytes = base64Decode(body.wav)
    } catch {
      throw new Error('voice_upstream')
    }
    let pcm: Int16Array
    let sampleRate: number
    try {
      ;({ pcm, sampleRate } = decodeWav(wavBytes))
    } catch {
      throw new Error('voice_upstream')
    }
    const durations = body.word_durations_ms
    // All or nothing: a partial or mis-sized array misaligns a
    // timing:"model" track, so it falls back to the estimate entirely.
    const wordDurationsMs =
      Array.isArray(durations) &&
      durations.length === wordTokens(text).length &&
      durations.every((d) => typeof d === 'number' && Number.isFinite(d) && d >= 0)
        ? durations
        : undefined
    return { pcm, sampleRate, wordDurationsMs }
    },
  }
}

