/**
 * portal-voice's request handling, dependency-injected so vitest can
 * drive it with fakes (auth, membership, the rate limit and the parts
 * engine) — `index.ts` wires the real ones from env and Supabase
 * clients. No Deno or npm imports here on purpose.
 */
import { declaredOver, readJsonObjectAtMost, readStreamAtMost } from '../_shared/httpBody.ts'
import { RATE_LIMITED } from '../_shared/rateLimit.ts'
import {
  sha256Hex,
  textWithinCap,
  legacyProviderConfig,
  partsProviderConfig,
  validPermitId,
  voiceProviderRevision,
  type VoicePermitCall,
  type VoicePermitState,
} from '../_shared/voicePermits.ts'
import {
  maxSentences,
  providerBaseUrl,
  sentenceTimeoutMs,
  statusVoices,
  totalTimeoutMs,
  voiceConfig,
} from './speech/engine.ts'
import type { VoiceConfig, VoiceEngine } from './speech/engine.ts'
import { errorLine } from './speech/lines.ts'
import { speakParts } from './speech/parts.ts'
import { splitSentences } from './speech/sentences.ts'

export interface VoiceDeps {
  env: { get(k: string): string | undefined }
  /** The user behind the bearer token, or null. */
  getUser(token: string): Promise<{ id: string } | null>
  /** Whether the user is a portal member. */
  isMember(userId: string): Promise<boolean>
  /** The voice rate limit — false when the member is over it. */
  allow(userId: string): Promise<boolean>
  /** The `format:"parts"` engine — `httpVoiceEngine` in production. */
  engineFor(config: VoiceConfig, timeoutMs: number): VoiceEngine
  /** Atomic first use of the server-issued one-use generated-speech permit. */
  consumePermit(call: VoicePermitCall): Promise<VoicePermitState>
  /** Current-validity recheck before each multipart sentence. */
  checkPermit(call: VoicePermitCall): Promise<VoicePermitState>
}

const CORS = {
  'access-control-allow-origin': '*',
  'access-control-allow-headers': 'authorization, x-client-info, apikey, content-type',
}

const json = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), {
    status,
    headers: { ...CORS, 'content-type': 'application/json' },
  })

/** Counted in characters, not UTF-16 units: an astral char is one here
    and two there. Generated speech never truncates member text — over-cap
    input is refused because truncation could alter the authorized digest
    back into previously approved wording. */
export function overTextCap(text: string, chars = 2000): boolean {
  return !textWithinCap(text, chars)
}

/** Hard outer transport bound for one dictated phrase. It is not the
    product's recording-length policy; it keeps a member-controlled body
    bounded before the edge function copies it into memory. At 48 kHz,
    16-bit mono it still covers more than four minutes of audio. */
export const TRANSCRIPTION_AUDIO_LIMIT = 25 * 1024 * 1024

/** A generated-speech JSON envelope needs room for the 2,000-character
    text cap in UTF-8 plus its small permit/language/voice fields. */
export const SPEAK_REQUEST_LIMIT = 16 * 1024

/** Generated audio for at most 2,000 characters should remain far below
    8 MiB. This is an outer transport cost ceiling for provider-controlled
    audio, not a speech-length policy. */
export const TTS_AUDIO_RESPONSE_LIMIT = 8 * 1024 * 1024

/** Pass provider audio through while counting bytes. Bytes already sent
    cannot be withdrawn when a lying stream crosses the ceiling, but the
    invocation and client never accept an unbounded stream. */
export function capStreamAtMost(body: ReadableStream<Uint8Array>, max: number) {
  const reader = body.getReader()
  let total = 0
  return new ReadableStream<Uint8Array>({
    async pull(controller) {
      try {
        const { done, value } = await reader.read()
        if (done) {
          controller.close()
          return
        }
        total += value.byteLength
        if (total > max) {
          await reader.cancel().catch(() => {})
          controller.error(new Error('response_too_large'))
          return
        }
        controller.enqueue(value)
      } catch (error) {
        controller.error(error)
      }
    },
    cancel(reason) {
      return reader.cancel(reason)
    },
  })
}

/** Transcription JSON is text-only metadata; one MiB is a generous outer
    memory bound for a response whose useful payload is one transcript. */
export const TRANSCRIPTION_RESPONSE_LIMIT = 1024 * 1024

function audioTooLarge() {
  return json({ error: 'audio_too_large' }, 413)
}

function requestTooLarge() {
  return json({ error: 'request_too_large' }, 413)
}

function permitRefusal() {
  return json({ error: 'voice_permit_refused' }, 403)
}

async function permitCall(
  userId: string,
  body: { permitId?: unknown },
  route: 'parts' | 'legacy',
  voice: string,
  lang: 'en' | 'fr',
  text: string,
  providerConfig: Record<string, unknown>,
): Promise<VoicePermitCall | null> {
  if (!validPermitId(body.permitId) || overTextCap(text)) return null
  const [textDigest, providerRevision] = await Promise.all([
    sha256Hex(text),
    voiceProviderRevision(providerConfig),
  ])
  return {
    userId,
    permitId: body.permitId,
    route,
    voice,
    lang,
    textDigest,
    providerRevision,
  }
}

export async function handleVoiceRequest(req: Request, deps: VoiceDeps): Promise<Response> {
  if (req.method === 'OPTIONS') return new Response('ok', { headers: CORS })
  if (req.method !== 'POST') return json({ error: 'method not allowed' }, 405)

  const authHeader = req.headers.get('authorization')
  if (!authHeader) return json({ error: 'unauthorized' }, 401)

  const user = await deps.getUser(authHeader.replace(/^Bearer\s+/i, ''))
  if (!user) return json({ error: 'unauthorized' }, 401)

  if (!(await deps.isMember(user.id))) return json({ error: 'not a member' }, 403)

  const url = new URL(req.url)
  const action = url.searchParams.get('action') ?? 'status'
  const STT_URL = providerBaseUrl(deps.env.get('MIRA_STT_URL'))
  const TTS_URL = providerBaseUrl(deps.env.get('MIRA_TTS_URL'))
  const STT_KEY = deps.env.get('MIRA_STT_KEY')
  const TTS_KEY = deps.env.get('MIRA_TTS_KEY')

  if (action === 'status') {
    return json({
      stt: !!(STT_URL && STT_KEY),
      tts: !!(TTS_URL && TTS_KEY),
      voices: statusVoices(voiceConfig(deps.env)),
    })
  }
  if (!(await deps.allow(user.id))) return json(RATE_LIMITED, 429)

  const STT_MODEL = deps.env.get('MIRA_STT_MODEL') ?? 'whisper-1'
  const TTS_MODEL = deps.env.get('MIRA_TTS_MODEL') ?? 'tts-1'
  const TTS_VOICE = deps.env.get('MIRA_TTS_VOICE') ?? 'alloy'
  // Ollama's speech endpoint emits WAV; OpenAI-compatible hosts take mp3.
  const TTS_FORMAT = deps.env.get('MIRA_TTS_FORMAT') ?? 'mp3'

  if (action === 'transcribe') {
    if (!STT_URL || !STT_KEY) return json({ error: 'cloud_off' }, 503)
    const lang = url.searchParams.get('lang') === 'fr' ? 'fr' : 'en'
    if (declaredOver(req.headers, TRANSCRIPTION_AUDIO_LIMIT)) return audioTooLarge()
    const bytes = await readStreamAtMost(req.body, TRANSCRIPTION_AUDIO_LIMIT)
    if (bytes === null) return audioTooLarge()
    if (!bytes.byteLength) return json({ error: 'empty audio' }, 400)
    const ct = req.headers.get('content-type') ?? ''
    const ext = ct.includes('wav') ? 'wav' : ct.includes('mp4') ? 'mp4' : 'webm'
    const form = new FormData()
    form.set('file', new File([bytes], `clip.${ext}`, { type: ct || undefined }))
    form.set('model', STT_MODEL)
    form.set('language', lang)
    const res = await fetch(`${STT_URL}/audio/transcriptions`, {
      method: 'POST',
      headers: { authorization: `Bearer ${STT_KEY}` },
      redirect: 'error',
      body: form,
      // Bounded — a hung upstream must 502, not wall-clock-kill the fn.
      signal: AbortSignal.timeout(90_000),
    })
    if (!res.ok) return json({ error: `stt upstream ${res.status}` }, 502)
    if (declaredOver(res.headers, TRANSCRIPTION_RESPONSE_LIMIT)) {
      await res.body?.cancel().catch(() => {})
      return json({ error: 'stt upstream too large' }, 502)
    }
    const responseBytes = await readStreamAtMost(res.body, TRANSCRIPTION_RESPONSE_LIMIT)
    if (responseBytes === null) return json({ error: 'stt upstream too large' }, 502)
    let payload: { text?: string }
    try {
      payload = JSON.parse(new TextDecoder().decode(responseBytes)) as { text?: string }
    } catch {
      return json({ error: 'stt upstream invalid' }, 502)
    }
    return json({ text: payload.text ?? '' })
  }

  if (action === 'speak') {
    const parsed = await readJsonObjectAtMost(req, SPEAK_REQUEST_LIMIT)
    if (parsed === null) return requestTooLarge()
    const body = parsed as {
      text?: string
      lang?: string
      format?: string
      voice?: string
      permitId?: unknown
    }
    if (body.format === 'parts') {
      const config = voiceConfig(deps.env)
      if (!config) return json({ error: 'cloud_off' }, 503)
      const lang = body.lang === 'fr' ? 'fr' : 'en'
      // June speaks only the configured languages — a lang outside the
      // engine's set is the same honest refusal as an unset engine.
      if (!config.langs.includes(lang)) return json({ error: 'voice_not_configured' }, 503)
      if (typeof body.voice === 'string' && body.voice !== '' && body.voice !== config.id) {
        return new Response(errorLine('voice_mismatch'), {
          headers: { ...CORS, 'content-type': 'application/x-ndjson' },
        })
      }
      const text = String(body.text ?? '')
      if (!text) return json({ error: 'empty text' }, 400)
      // Each sentence is an upstream synthesis — the count and characters
      // are bounded, not just the clock. Truncating could make altered
      // text collapse back into authorized wording, so over-cap requests
      // are refused whole rather than capped.
      if (overTextCap(text) || splitSentences(text).length > maxSentences(deps.env)) {
        // Its own stable code — the core treats any server error the
        // same (platform-voice fallback), so this is for the logs:
        // a length refusal must not read as a voice-id mismatch.
        return new Response(errorLine('voice_too_long'), {
          headers: { ...CORS, 'content-type': 'application/x-ndjson' },
        })
      }
      const timeoutMs = sentenceTimeoutMs(deps.env)
      const totalMs = totalTimeoutMs(deps.env)
      const call = await permitCall(
        user.id,
        body,
        'parts',
        config.id,
        lang,
        text,
        partsProviderConfig({
          url: config.url,
          voice: config.id,
          langs: config.langs,
          maxSentences: maxSentences(deps.env),
          sentenceTimeoutMs: timeoutMs,
          totalTimeoutMs: totalMs,
        }),
      )
      if (!call) return permitRefusal()
      if ((await deps.consumePermit(call)) !== 'ok') return permitRefusal()
      const parts = speakParts({
        text,
        lang,
        voice: config.id,
        engine: deps.engineFor(config, timeoutMs),
        signal: req.signal,
        timeoutMs,
        totalMs,
        beforeSentence: async () => {
          try {
            return (await deps.checkPermit(call)) === 'ok'
          } catch {
            return false
          }
        },
      })
      const encoder = new TextEncoder()
      const stream = new ReadableStream<Uint8Array>({
        async pull(controller) {
          try {
            const { value, done } = await parts.next()
            if (done) {
              controller.close()
              return
            }
            controller.enqueue(encoder.encode(value))
          } catch {
            // A failure inside the pipeline is an upstream failure to the
            // client — say so rather than looking cut short.
            try {
              controller.enqueue(encoder.encode(errorLine('voice_upstream')))
            } finally {
              controller.close()
            }
          }
        },
        async cancel() {
          await parts.return(undefined).catch(() => {})
        },
      })
      return new Response(stream, {
        headers: { ...CORS, 'content-type': 'application/x-ndjson' },
      })
    }
    if (!TTS_URL || !TTS_KEY) return json({ error: 'cloud_off' }, 503)
    const text = String(body.text ?? '')
    if (!text) return json({ error: 'empty text' }, 400)
    if (overTextCap(text)) return json({ error: 'voice_too_long' }, 400)
    const lang = body.lang === 'fr' ? 'fr' : 'en'
    const call = await permitCall(
      user.id,
      body,
      'legacy',
      TTS_VOICE,
      lang,
      text,
      legacyProviderConfig({
        url: TTS_URL,
        model: TTS_MODEL,
        voice: TTS_VOICE,
        format: TTS_FORMAT,
        timeoutMs: 60_000,
      }),
    )
    if (!call) return permitRefusal()
    if ((await deps.consumePermit(call)) !== 'ok') return permitRefusal()
    const res = await fetch(`${TTS_URL}/audio/speech`, {
      method: 'POST',
      headers: { authorization: `Bearer ${TTS_KEY}`, 'content-type': 'application/json' },
      redirect: 'error',
      body: JSON.stringify({
        model: TTS_MODEL,
        voice: TTS_VOICE,
        input: text,
        response_format: TTS_FORMAT,
      }),
      signal: AbortSignal.timeout(60_000),
    })
    if (!res.ok || !res.body) return json({ error: `tts upstream ${res.status}` }, 502)
    if (declaredOver(res.headers, TTS_AUDIO_RESPONSE_LIMIT)) {
      await res.body.cancel().catch(() => {})
      return json({ error: 'tts upstream too large' }, 502)
    }
    return new Response(capStreamAtMost(res.body, TTS_AUDIO_RESPONSE_LIMIT), {
      headers: {
        ...CORS,
        'content-type': res.headers.get('content-type') ?? 'audio/mpeg',
      },
    })
  }

  return json({ error: 'unknown action' }, 400)
}
