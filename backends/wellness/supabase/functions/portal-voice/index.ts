/**
 * portal-voice — the provider path for members whose browsers lack the
 * Web Speech API (Firefox, Safari). Auth: member bearer token, same as
 * mira-chat. Both directions proxy an OpenAI-compatible audio endpoint:
 *
 *   POST { action: 'status' }                    → { stt, tts, voices }
 *   POST { action: 'transcribe', lang } + audio body → { text }
 *   POST { action: 'speak', text, lang, permitId }   → audio/mpeg stream
 *   POST { action: 'speak', text, lang, format: 'parts', permitId, voice? }
 *                                               → application/x-ndjson
 *                                                 speech parts (below)
 *
 * Secrets (unset = honest 503, client falls back to Web Speech):
 *   MIRA_STT_URL / MIRA_STT_KEY / MIRA_STT_MODEL  — e.g. OpenAI whisper
 *   MIRA_TTS_URL / MIRA_TTS_KEY / MIRA_TTS_MODEL / MIRA_TTS_VOICE /
 *   MIRA_TTS_FORMAT (default mp3 — 'wav' for Ollama's speech endpoint).
 *     Provider base URLs must be https outside loopback, with no
 *     credentials, query string or fragment; plaintext http is loopback-only.
 *   MIRA_VOICE_URL / MIRA_VOICE_KEY / MIRA_VOICE_ID / MIRA_VOICE_LANGS
 *     — the exact-speech engine for format:"parts" (docs/wiki/Voice.md);
 *     unset = 503 cloud_off on parts only, stt/tts unchanged.
 *     MIRA_VOICE_URL follows the same provider base-URL rule;
 *     LANGS defaults to `en` — June ships English only, and a `lang`
 *     outside the configured set gets the same 503 before the stream.
 *   MIRA_VOICE_TIMEOUT_MS — per-sentence deadline, default 20000
 *   MIRA_VOICE_TOTAL_TIMEOUT_MS — whole-request budget, default 120000,
 *     safely under the Supabase wall clock (150 s free / 400 s paid)
 * Audio is proxied, never stored. Transcription input is capped at 25 MiB
 * before any upstream call; generated-speech JSON is capped at 16 KiB; a
 * transcription response is capped at 1 MiB and must parse. Generated speech
 * requires the one-use permit issued by mira-chat; permits carry digests and
 * routing metadata, never text.
 *
 * format:"parts" streams one JSON object per line
 * (application/x-ndjson), a part per sentence as the core's
 * next_sentence splits them: {"v":1,"index":N,"voice":"…","track":{…},
 * "wav":"<base64>"}, then {"v":1,"end":true,"parts":N}; a failure sends
 * {"v":1,"error":"voice_timeout"|"voice_upstream"|"voice_mismatch"|
 * "voice_permit_refused"}.
 * One synthesis at a time; no text or audio is stored or logged.
 *
 * The request flow lives in handler.ts, dependency-injected for vitest;
 * this file wires the real env, Supabase clients and HTTP engine.
 */
import { createClient } from 'npm:@supabase/supabase-js@2'
import { allow, LIMITS } from '../_shared/rateLimit.ts'
import { handleVoiceRequest } from './handler.ts'
import type { VoiceDeps } from './handler.ts'
import type { VoicePermitState } from '../_shared/voicePermits.ts'
import { httpVoiceEngine } from './speech/engine.ts'

const SUPABASE_URL = Deno.env.get('SUPABASE_URL')!
const SUPABASE_ANON_KEY = Deno.env.get('SUPABASE_ANON_KEY')!
const SUPABASE_SERVICE_ROLE_KEY = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!

const PERMIT_STATES = new Set<VoicePermitState>([
  'ok',
  'not_found',
  'replayed',
  'not_consumed',
  'expired',
  'mismatch',
  'not_entitled',
  'stale_consent',
])

function permitState(value: unknown): VoicePermitState {
  return typeof value === 'string' && PERMIT_STATES.has(value as VoicePermitState)
    ? (value as VoicePermitState)
    : 'not_found'
}

Deno.serve((req) => {
  // Explicit JWT — the global-headers authorization override breaks
  // GoTrue validation under current supabase-js@2 (verified live).
  const anon = createClient(SUPABASE_URL, SUPABASE_ANON_KEY)
  // Service client for the membership read and the rate limit — RLS
  // scoping is ours, not the client's.
  const db = createClient(SUPABASE_URL, SUPABASE_SERVICE_ROLE_KEY)
  const deps: VoiceDeps = {
    env: Deno.env,
    getUser: async (token) => (await anon.auth.getUser(token)).data.user,
    // The server voice costs per use: a member with cloud AI access
    // (ADR-0011). Anyone else gets the 403, and their app speaks and
    // listens with the device's own voice instead.
    isMember: async (userId) => {
      const { data, error } = await db.rpc('mira_ai_access', { uid: userId })
      return !error && data === true
    },
    allow: (userId) => allow(db, userId, LIMITS.voiceBurst),
    engineFor: (config, timeoutMs) => httpVoiceEngine(config, timeoutMs),
    consumePermit: async (call) => {
      const { data, error } = await db.rpc('portal_voice_consume_permit', {
        p_user_id: call.userId,
        p_permit_id: call.permitId,
        p_route: call.route,
        p_voice: call.voice,
        p_lang: call.lang,
        p_text_digest: call.textDigest,
        p_provider_revision: call.providerRevision,
      })
      return !error ? permitState(data) : 'not_found'
    },
    checkPermit: async (call) => {
      const { data, error } = await db.rpc('portal_voice_check_permit', {
        p_user_id: call.userId,
        p_permit_id: call.permitId,
        p_route: call.route,
        p_voice: call.voice,
        p_lang: call.lang,
        p_text_digest: call.textDigest,
        p_provider_revision: call.providerRevision,
      })
      return !error ? permitState(data) : 'not_found'
    },
  }
  return handleVoiceRequest(req, deps)
})
