/**
 * The `format:"parts"` contract, end to end through the DI'd handler:
 * member auth and the voice rate limit first, then the one-voice rule,
 * the language gate and the honest refusals — and the NDJSON stream
 * itself, one part per sentence then the end line. `testEngine` runs
 * the real pipeline (sentences → track → WAV) on a deterministic tone;
 * no model, no network, nothing stored.
 */
import { describe, it } from 'jsr:@std/testing/bdd'
import { expect } from 'jsr:@std/expect'
import { handleVoiceRequest } from './handler.ts'
import type { VoiceDeps } from './handler.ts'
import type { VoiceEngine } from './speech/engine.ts'
import { testEngine } from './speech/testEngine.ts'

const PERMIT_ID = '11111111-1111-4111-8111-111111111111'

const BASE_ENV: Record<string, string> = {
  MIRA_VOICE_URL: 'https://voice.dutiva.ca',
  MIRA_VOICE_KEY: 'k',
  MIRA_VOICE_ID: 'june@1',
  MIRA_VOICE_LANGS: 'en',
}

const deps = (
  over: Partial<VoiceDeps> = {},
  env: Record<string, string> = BASE_ENV,
): VoiceDeps => ({
  env: { get: (k) => env[k] },
  getUser: async (token) => (token === 'good' ? { id: 'u1' } : null),
  isMember: async () => true,
  allow: async () => true,
  engineFor: () => testEngine(),
  consumePermit: () => Promise.resolve('ok' as const),
  checkPermit: () => Promise.resolve('ok' as const),
  ...over,
})

const req = (body: unknown, action = 'speak', token = 'good') =>
  new Request(`https://fn.local/?action=${action}`, {
    method: 'POST',
    headers: { authorization: `Bearer ${token}`, 'content-type': 'application/json' },
    body: JSON.stringify(body),
  })

const speak = (body: unknown, d = deps()) =>
  handleVoiceRequest(req({ permitId: PERMIT_ID, ...(body as object) }), d)

const lines = async (res: Response) =>
  (await res.text())
    .trim()
    .split('\n')
    .map((l) => JSON.parse(l) as Record<string, unknown>)

describe('auth and the gates before any voice', () => {
  it('no bearer → 401; a stranger → 403; over the limit → 429', async () => {
    expect((await speak({ text: 'Hi.', format: 'parts' }, deps({}, {}))).status).not.toBe(401)
    const noAuth = new Request('https://fn.local/?action=speak', { method: 'POST' })
    expect((await handleVoiceRequest(noAuth, deps())).status).toBe(401)
    expect((await handleVoiceRequest(req({ text: 'x' }, 'speak', 'bad'), deps())).status).toBe(401)
    expect(
      (await speak({ text: 'Hi.', format: 'parts' }, deps({ isMember: async () => false }))).status,
    ).toBe(403)
    expect(
      (await speak({ text: 'Hi.', format: 'parts' }, deps({ allow: async () => false }))).status,
    ).toBe(429)
  })

  it('status reports the configured halves and the voice, un-throttled', async () => {
    const res = await handleVoiceRequest(req(null, 'status'), deps({ allow: async () => false }))
    expect(res.status).toBe(200)
    expect(await res.json()).toEqual({ stt: false, tts: false, voices: { en: 'june@1' } })
  })
})

describe('the one voice, its languages only', () => {
  it('a named voice that is not the configured one is refused on the wire', async () => {
    // The core names `own@1` while the member's provider speaks a call
    // (ADR-0014): June must refuse, never stand in for another voice.
    const res = await speak({ text: 'Hi.', lang: 'en', format: 'parts', voice: 'own@1' })
    expect(res.headers.get('content-type')).toBe('application/x-ndjson')
    expect(await lines(res)).toEqual([{ v: 1, error: 'voice_mismatch' }])
  })

  it('accepts the configured id, and no id at all', async () => {
    for (const voice of ['june@1', undefined]) {
      const res = await speak({ text: 'Hi.', format: 'parts', voice })
      expect(res.status).toBe(200)
      const out = await lines(res)
      expect(out.at(-1)).toMatchObject({ v: 1, end: true })
      expect((out[0] as { voice: string }).voice).toBe('june@1')
    }
  })

  it('a language the engine does not speak is a configured-voice refusal', async () => {
    const res = await speak({ text: 'Bonjour.', lang: 'fr', format: 'parts' })
    expect(res.status).toBe(503)
    expect(await res.json()).toEqual({ error: 'voice_not_configured' })
    // … and configured with fr, French streams.
    const fr = await speak(
      { text: 'Bonjour.', lang: 'fr', format: 'parts' },
      deps({}, { ...BASE_ENV, MIRA_VOICE_LANGS: 'en,fr' }),
    )
    expect((await lines(fr)).at(-1)).toMatchObject({ end: true })
  })

  it('unset env, a bad voice id or a non-https url all refuse before the stream', async () => {
    const { MIRA_VOICE_URL: _u, ...noUrl } = BASE_ENV
    for (const e of [
      noUrl,
      { ...BASE_ENV, MIRA_VOICE_ID: 'June' },
      { ...BASE_ENV, MIRA_VOICE_URL: 'http://voice.example' },
    ]) {
      const res = await speak({ text: 'Hi.', format: 'parts' }, deps({}, e))
      expect(res.status).toBe(503)
    }
  })
})

describe('the stream itself', () => {
  it('one part per sentence, indexed in order, then the end line', async () => {
    const res = await speak({ text: 'Hello there. Take your time.', format: 'parts' })
    const out = await lines(res)
    expect(out).toHaveLength(3)
    expect(out[0]).toMatchObject({ v: 1, index: 0, voice: 'june@1' })
    expect(out[1]).toMatchObject({ v: 1, index: 1 })
    for (const part of out.slice(0, 2)) {
      expect((part as { wav: string }).wav.length).toBeGreaterThan(0)
      expect((part as { track: { v: number } }).track.v).toBe(1)
    }
    expect(out[2]).toEqual({ v: 1, end: true, parts: 2 })
  })

  it('refuses empty text, and an over-cap request whole — never truncated', async () => {
    expect((await speak({ text: '', format: 'parts' })).status).toBe(400)
    expect((await speak({ format: 'parts' })).status).toBe(400)
    const res = await speak(
      { text: 'Ok. '.repeat(60), format: 'parts' },
      deps({}, { ...BASE_ENV, MIRA_VOICE_MAX_SENTENCES: '20' }),
    )
    expect(await lines(res)).toEqual([{ v: 1, error: 'voice_too_long' }])
  })

  it('an engine failure ends the stream as voice_upstream, not a cut', async () => {
    const broken: VoiceEngine = { synthesize: async () => Promise.reject(new Error('boom')) }
    const out = await lines(
      await speak({ text: 'Hi.', format: 'parts' }, deps({ engineFor: () => broken })),
    )
    expect(out.at(-1)).toEqual({ v: 1, error: 'voice_upstream' })
  })

  it('the engine sees the spoken text only — no member, no ids', async () => {
    const seen: string[] = []
    const spy: VoiceEngine = {
      synthesize: async (input) => {
        seen.push(input.text)
        return testEngine().synthesize(input)
      },
    }
    await lines(await speak({ text: 'One. Two.', format: 'parts' }, deps({ engineFor: () => spy })))
    expect(seen).toEqual(['One.', 'Two.'])
  })
})

describe('the plain audio path remains honestly unconfigured', () => {
  it('mp3 speak without TTS env is cloud_off', async () => {
    const res = await speak({ text: 'Hi.' })
    expect(res.status).toBe(503)
    expect(await res.json()).toEqual({ error: 'cloud_off' })
  })
})
