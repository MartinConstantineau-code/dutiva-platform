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
import {
  handleVoiceRequest,
  SPEAK_REQUEST_LIMIT,
  TTS_AUDIO_RESPONSE_LIMIT,
  TRANSCRIPTION_AUDIO_LIMIT,
  TRANSCRIPTION_RESPONSE_LIMIT,
} from './handler.ts'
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

async function withUpstream<T>(
  run: () => Promise<T>,
  upstreamResponse: () => Response = () => new Response(JSON.stringify({ text: 'x' }), { status: 200 }),
): Promise<{ result: T; upstream: number; urls: string[] }> {
  const original = globalThis.fetch
  let upstream = 0
  const urls: string[] = []
  globalThis.fetch = ((input: RequestInfo | URL, _init?: RequestInit) => {
    upstream += 1
    urls.push(String(input))
    return Promise.resolve(upstreamResponse())
  }) as typeof fetch
  try {
    return { result: await run(), upstream, urls }
  } finally {
    globalThis.fetch = original
  }
}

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
      { ...BASE_ENV, MIRA_VOICE_URL: 'https://user:pass@voice.example' },
      { ...BASE_ENV, MIRA_VOICE_URL: 'https://voice.example/?x=1' },
      { ...BASE_ENV, MIRA_VOICE_URL: ' https://voice.example' },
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

describe('transcription input is bounded before the upstream', () => {
  const transcribeDeps = (sttUrl = 'https://stt.example') =>
    deps({}, { MIRA_STT_URL: sttUrl, MIRA_STT_KEY: 'k' })

  const transcribe = (body: BodyInit | ReadableStream<Uint8Array>, headers: Record<string, string> = {}) =>
    new Request('https://fn.local/?action=transcribe&lang=en', {
      method: 'POST',
      headers: {
        authorization: 'Bearer good',
        'content-type': 'audio/webm',
        ...headers,
      },
      body,
      duplex: 'half',
    } as RequestInit)

  it('a declared over-limit body is refused before any upstream call', async () => {
    const { result: res, upstream } = await withUpstream(() =>
      handleVoiceRequest(
        transcribe('tiny', { 'content-length': String(TRANSCRIPTION_AUDIO_LIMIT + 1) }),
        transcribeDeps(),
      )
    )
    expect(res.status).toBe(413)
    expect(await res.json()).toEqual({ error: 'audio_too_large' })
    expect(upstream).toBe(0)
  })

  const mibStream = (count: number) => {
    const mib = new Uint8Array(1024 * 1024)
    return new ReadableStream<Uint8Array>({
      start(controller) {
        for (let i = 0; i < count; i++) controller.enqueue(mib)
        controller.close()
      },
    })
  }

  it('the declared ceiling is not rejected early', async () => {
    const { result: res, upstream } = await withUpstream(() =>
      handleVoiceRequest(
        transcribe('tiny', { 'content-length': String(TRANSCRIPTION_AUDIO_LIMIT) }),
        transcribeDeps(),
      )
    )
    expect(res.status).toBe(200)
    expect(upstream).toBe(1)
  })

  it('an actual body at the ceiling can still transcribe', async () => {
    const { result: res, upstream } = await withUpstream(() =>
      handleVoiceRequest(transcribe(mibStream(25)), transcribeDeps())
    )
    expect(res.status).toBe(200)
    expect(upstream).toBe(1)
  })

  it('a lying or absent length cannot stream past the same cap', async () => {
    const lengths: Record<string, string>[] = [{}, { 'content-length': '4' }]
    for (const headers of lengths) {
      const { result: res, upstream } = await withUpstream(() =>
        handleVoiceRequest(transcribe(mibStream(26), headers), transcribeDeps())
      )
      expect(res.status).toBe(413)
      expect(await res.json()).toEqual({ error: 'audio_too_large' })
      expect(upstream).toBe(0)
    }
  })

  it('a real loopback HTTP request over the cap never reaches the upstream', async () => {
    let upstreamHits = 0
    const upstreamServer = Deno.serve({ hostname: '127.0.0.1', port: 0 }, () => {
      upstreamHits += 1
      return Response.json({ text: 'x' })
    })
    const upstreamPort = upstreamServer.addr.transport === 'tcp' ? upstreamServer.addr.port : 0
    const voiceServer = Deno.serve(
      { hostname: '127.0.0.1', port: 0 },
      (request) => handleVoiceRequest(request, transcribeDeps(`http://127.0.0.1:${upstreamPort}`)),
    )
    const voicePort = voiceServer.addr.transport === 'tcp' ? voiceServer.addr.port : 0
    try {
      const res = await fetch(`http://127.0.0.1:${voicePort}/?action=transcribe&lang=en`, {
        method: 'POST',
        headers: { authorization: 'Bearer good', 'content-type': 'audio/webm' },
        body: mibStream(26),
        duplex: 'half',
      } as RequestInit)
      expect(res.status).toBe(413)
      expect(await res.json()).toEqual({ error: 'audio_too_large' })
      expect(upstreamHits).toBe(0)
    } finally {
      await voiceServer.shutdown()
      await upstreamServer.shutdown()
    }
  })

  it('a declared over-limit transcription response is an upstream failure', async () => {
    const { result: res, upstream } = await withUpstream(
      () => handleVoiceRequest(transcribe('abc'), transcribeDeps()),
      () =>
        new Response('x', {
          status: 200,
          headers: { 'content-length': String(TRANSCRIPTION_RESPONSE_LIMIT + 1) },
        }),
    )
    expect(res.status).toBe(502)
    expect(await res.json()).toEqual({ error: 'stt upstream too large' })
    expect(upstream).toBe(1)
  })

  it('a false small length cannot stream an over-limit transcription response', async () => {
    const { result: res } = await withUpstream(
      () => handleVoiceRequest(transcribe('abc'), transcribeDeps()),
      () =>
        new Response('x'.repeat(TRANSCRIPTION_RESPONSE_LIMIT + 1), {
          status: 200,
          headers: { 'content-length': '4' },
        }),
    )
    expect(res.status).toBe(502)
    expect(await res.json()).toEqual({ error: 'stt upstream too large' })
  })

  it('malformed transcription JSON is an upstream failure, not an edge exception', async () => {
    const { result: res } = await withUpstream(
      () => handleVoiceRequest(transcribe('abc'), transcribeDeps()),
      () => new Response('not json', { status: 200 }),
    )
    expect(res.status).toBe(502)
    expect(await res.json()).toEqual({ error: 'stt upstream invalid' })
  })
})

describe('generated-speech request JSON is bounded', () => {
  const speakTtsDeps = () => deps({}, { MIRA_TTS_URL: 'https://tts.example', MIRA_TTS_KEY: 'k' })

  const speakRequest = (body: BodyInit, headers: Record<string, string> = {}) =>
    new Request('https://fn.local/?action=speak', {
      method: 'POST',
      headers: { authorization: 'Bearer good', 'content-type': 'application/json', ...headers },
      body,
    })

  const exactSpeakBody = () => {
    const base = JSON.stringify({ text: 'Hi.', permitId: PERMIT_ID, pad: '' })
    const pad = 'x'.repeat(SPEAK_REQUEST_LIMIT - base.length)
    return base.replace('"pad":""', `"pad":"${pad}"`)
  }

  it('a declared over-limit JSON body is refused before any upstream call', async () => {
    const { result: res, upstream } = await withUpstream(() =>
      handleVoiceRequest(
        speakRequest('{}', { 'content-length': String(SPEAK_REQUEST_LIMIT + 1) }),
        speakTtsDeps(),
      )
    )
    expect(res.status).toBe(413)
    expect(await res.json()).toEqual({ error: 'request_too_large' })
    expect(upstream).toBe(0)
  })

  it('a valid envelope exactly at the request ceiling can still speak', async () => {
    const body = exactSpeakBody()
    expect(body.length).toBe(SPEAK_REQUEST_LIMIT)
    const { result: res, upstream } = await withUpstream(() =>
      handleVoiceRequest(speakRequest(body), speakTtsDeps())
    )
    expect(res.status).toBe(200)
    expect(upstream).toBe(1)
  })

  it('a false small length cannot stream past the JSON ceiling', async () => {
    const body = `${exactSpeakBody()} `
    const { result: res, upstream } = await withUpstream(() =>
      handleVoiceRequest(
        speakRequest(body, { 'content-length': '4' }),
        speakTtsDeps(),
      )
    )
    expect(res.status).toBe(413)
    expect(await res.json()).toEqual({ error: 'request_too_large' })
    expect(upstream).toBe(0)
  })
})


describe('generated-speech upstream audio is bounded', () => {
  const ttsDeps = () => deps({}, { MIRA_TTS_URL: 'https://tts.example', MIRA_TTS_KEY: 'k' })
  const mibStream = (count: number) => {
    const mib = new Uint8Array(1024 * 1024)
    return new ReadableStream<Uint8Array>({
      start(controller) {
        for (let i = 0; i < count; i++) controller.enqueue(mib)
        controller.close()
      },
    })
  }
  const speakRequest = () => req({ text: 'Hi.', permitId: PERMIT_ID })

  it('accepts generated audio exactly at the transport ceiling', async () => {
    const { result: res } = await withUpstream(
      () => handleVoiceRequest(speakRequest(), ttsDeps()),
      () => new Response(mibStream(TTS_AUDIO_RESPONSE_LIMIT / (1024 * 1024)), {
        status: 200,
        headers: { 'content-type': 'audio/mpeg' },
      }),
    )
    expect(res.status).toBe(200)
    const bytes = new Uint8Array(await res.arrayBuffer())
    expect(bytes.byteLength).toBe(TTS_AUDIO_RESPONSE_LIMIT)
  })

  it('refuses a declared over-ceiling generated-audio body before streaming it', async () => {
    const { result: res } = await withUpstream(
      () => handleVoiceRequest(speakRequest(), ttsDeps()),
      () => new Response('small', {
        status: 200,
        headers: { 'content-length': String(TTS_AUDIO_RESPONSE_LIMIT + 1) },
      }),
    )
    expect(res.status).toBe(502)
    expect(await res.json()).toEqual({ error: 'tts upstream too large' })
  })

  it('a false small length cannot stream unbounded generated audio', async () => {
    const { result: res } = await withUpstream(
      () => handleVoiceRequest(speakRequest(), ttsDeps()),
      () => new Response(mibStream(TTS_AUDIO_RESPONSE_LIMIT / (1024 * 1024) + 1), {
        status: 200,
        headers: { 'content-length': '4', 'content-type': 'audio/mpeg' },
      }),
    )
    expect(res.status).toBe(200)
    let bytes = 0
    let failed = false
    try {
      const reader = res.body!.getReader()
      for (;;) {
        const step = await reader.read()
        if (step.done) break
        bytes += step.value.byteLength
      }
    } catch {
      failed = true
    }
    expect(failed).toBe(true)
    expect(bytes).toBe(TTS_AUDIO_RESPONSE_LIMIT)
  })
})

describe('legacy speech provider transport fails closed', () => {
  const ttsDeps = (ttsUrl = 'https://tts.example') =>
    deps({}, { MIRA_TTS_URL: ttsUrl, MIRA_TTS_KEY: 'k' })

  it('plaintext non-loopback STT and TTS URLs are unconfigured before any upstream call', async () => {
    for (const action of ['transcribe', 'speak']) {
      const request = action === 'transcribe'
        ? new Request('https://fn.local/?action=transcribe&lang=en', {
          method: 'POST',
          headers: { authorization: 'Bearer good', 'content-type': 'audio/webm' },
          body: 'abc',
        })
        : req({ text: 'Hi.', permitId: PERMIT_ID })
      const env: Record<string, string> = action === 'transcribe'
        ? { MIRA_STT_URL: 'http://stt.example', MIRA_STT_KEY: 'k' }
        : { MIRA_TTS_URL: 'http://tts.example', MIRA_TTS_KEY: 'k' }
      const { result: res, upstream } = await withUpstream(() =>
        handleVoiceRequest(request, deps({}, env))
      )
      expect(res.status).toBe(503)
      expect(await res.json()).toEqual({ error: 'cloud_off' })
      expect(upstream).toBe(0)
    }
  })

  it('credentials, query, fragment, malformed and whitespace-padded provider URLs refuse', async () => {
    for (const url of [
      'https://user:pass@tts.example',
      'https://@tts.example',
      'https://tts.example/?x=1',
      'https://tts.example/#fragment',
      ' https://tts.example',
      'not-a-url',
    ]) {
      const { result: res, upstream } = await withUpstream(() =>
        speak({ text: 'Hi.' }, ttsDeps(url))
      )
      expect(res.status).toBe(503)
      expect(upstream).toBe(0)
    }
  })

  it('status does not advertise a provider whose key is missing', async () => {
    const res = await handleVoiceRequest(
      req(null, 'status'),
      deps({}, { MIRA_STT_URL: 'https://stt.example', MIRA_TTS_URL: 'https://tts.example' }),
    )
    expect(await res.json()).toEqual({ stt: false, tts: false, voices: {} })
  })

  it('status does not advertise an invalid provider as configured', async () => {
    const res = await handleVoiceRequest(
      req(null, 'status'),
      deps({}, {
        MIRA_STT_URL: 'http://stt.example',
        MIRA_STT_KEY: 'k',
        MIRA_TTS_URL: 'https://tts.example/?x=1',
        MIRA_TTS_KEY: 'k',
      }),
    )
    expect(await res.json()).toEqual({ stt: false, tts: false, voices: {} })
  })

  it('a valid HTTPS base path is normalized without losing its prefix', async () => {
    const { result: res, upstream, urls } = await withUpstream(() =>
      speak({ text: 'Hi.' }, ttsDeps('https://tts.example/base/'))
    )
    expect(res.status).toBe(200)
    expect(upstream).toBe(1)
    expect(urls).toEqual(['https://tts.example/base/audio/speech'])
  })
})

describe('the plain audio path remains honestly unconfigured', () => {
  it('mp3 speak without TTS env is cloud_off', async () => {
    const res = await speak({ text: 'Hi.' })
    expect(res.status).toBe(503)
    expect(await res.json()).toEqual({ error: 'cloud_off' })
  })
})
