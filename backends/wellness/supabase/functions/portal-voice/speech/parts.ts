/**
 * `format:"parts"` orchestration: split the text exactly as the core's
 * `next_sentence` does, give the engine each sentence's spoken form
 * (say-as and respellings applied; captions keep the written sentence),
 * and yield the NDJSON lines — a part per sentence, flushed as each is
 * ready, then the end line. One synthesis at a time. On a per-sentence
 * timeout or the whole-request budget the stream gets
 * `{"v":1,"error":"voice_timeout"}`; an engine failure `voice_upstream`;
 * a client abort just stops — parts already sent still play, and nothing
 * is stored or logged.
 */
import { spokenForm } from './pronounce.ts'
import { splitSentences, wordTokens } from './sentences.ts'
import { buildTrack } from './track.ts'
import { encodeWav } from './wav.ts'
import { endLine, errorLine, partLine } from './lines.ts'
import type { SynthesizeResult, VoiceEngine } from './engine.ts'

export interface SpeakPartsOptions {
  text: string
  lang: string
  /** The configured voice id (`name@version`). */
  voice: string
  engine: VoiceEngine
  /** The request's abort signal — a client disconnect stops synthesis. */
  signal: AbortSignal
  /** Per-sentence deadline in ms. */
  timeoutMs: number
  /** Whole-request budget in ms, shared across sentences — past it the
      platform would kill the stream silently (Supabase's wall clock),
      so the stream ends itself as `voice_timeout` first. Optional; unset
      means no overall cap. */
  totalMs?: number
  /** Trusted-authorization freshness check before each sentence. Returning
      false stops the stream before that sentence reaches the provider. */
  beforeSentence?: (index: number) => Promise<boolean>
}

const TIMED_OUT = Symbol('timed_out')
const CLIENT_ABORTED = Symbol('client_aborted')

/** Spoken in place of a sentence with no words — long enough to read as
    a pause, at 16 kHz (inside the 8–48 kHz wire range). */
const SILENCE_MS = 250
const SILENCE_RATE = 16_000

/**
 * The stream's lines, one per yield. Ends after the end line, an error
 * line, or silently on client abort.
 */
export async function* speakParts(options: SpeakPartsOptions): AsyncGenerator<string> {
  const sentences = splitSentences(options.text)
  const started = Date.now()
  let sent = 0
  for (let i = 0; i < sentences.length; i++) {
    if (options.signal.aborted) return
    const remaining =
      options.totalMs === undefined
        ? Number.POSITIVE_INFINITY
        : options.totalMs - (Date.now() - started)
    if (remaining <= 0) {
      yield errorLine('voice_timeout')
      return
    }
    const sentence = sentences[i]
    if (options.beforeSentence && !(await options.beforeSentence(i))) {
      yield errorLine('voice_permit_refused')
      return
    }
    const spoken = spokenForm(sentence, options.lang)

    let result: SynthesizeResult
    // A sentence of only invisible characters (e.g. a U+FEFF run) has no
    // words the engine could say — the index still owes the client a
    // part (it counts the client's sentences), so a short silence is
    // built locally and nothing invisible goes upstream.
    if (wordTokens(spoken.text).length === 0) {
      result = {
        pcm: new Int16Array(Math.round((SILENCE_RATE * SILENCE_MS) / 1000)),
        sampleRate: SILENCE_RATE,
      }
    } else {
      // One signal for the engine: client abort or this sentence's slice
      // of the remaining budget.
      const ctl = new AbortController()
      let resolveGone!: (v: typeof CLIENT_ABORTED) => void
      const clientGone = new Promise<typeof CLIENT_ABORTED>((res) => {
        resolveGone = res
      })
      const onGone = () => {
        ctl.abort()
        resolveGone(CLIENT_ABORTED)
      }
      options.signal.addEventListener('abort', onGone, { once: true })
      if (options.signal.aborted) onGone()
      const enginePromise = options.engine
        .synthesize({
          text: spoken.text,
          lang: options.lang,
          voice: options.voice,
          signal: ctl.signal,
        })
        .then(
          (r) => ({ ok: true as const, r }),
          (e) => ({ ok: false as const, e }),
        )

      let deadlineTimer: ReturnType<typeof setTimeout> | undefined
      const deadline = new Promise<typeof TIMED_OUT>((res) => {
        deadlineTimer = setTimeout(
          () => {
            ctl.abort()
            res(TIMED_OUT)
          },
          Math.min(options.timeoutMs, remaining),
        )
      })
      const outcome = await Promise.race([enginePromise, deadline, clientGone])
      clearTimeout(deadlineTimer)
      options.signal.removeEventListener('abort', onGone)

      if (outcome === CLIENT_ABORTED || options.signal.aborted) return
      if (outcome === TIMED_OUT) {
        yield errorLine('voice_timeout')
        return
      }
      if (!outcome.ok) {
        // The HTTP engine reports its own deadline as voice_timeout; any
        // other failure is upstream.
        const code =
          outcome.e instanceof Error && outcome.e.message === 'voice_timeout'
            ? 'voice_timeout'
            : 'voice_upstream'
        yield errorLine(code)
        return
      }
      // The engine answered but its signal already fired — the deadline won.
      if (ctl.signal.aborted && !options.signal.aborted) {
        yield errorLine('voice_timeout')
        return
      }
      result = outcome.r
      // The wire contract: 16-bit mono PCM WAV, 8–48 kHz, at most 60 s —
      // an engine answer outside it is an upstream failure, not a part.
      if (
        result.pcm.length === 0 ||
        result.sampleRate < 8_000 ||
        result.sampleRate > 48_000 ||
        (result.pcm.length * 1000) / result.sampleRate > 60_000
      ) {
        yield errorLine('voice_upstream')
        return
      }
    }
    const track = buildTrack({
      sentence,
      spokenText: spoken.text,
      reps: spoken.reps,
      pcm: result.pcm,
      sampleRate: result.sampleRate,
      voice: options.voice,
      wordDurationsMs: result.wordDurationsMs,
    })
    const wav = encodeWav(result.pcm, result.sampleRate)
    yield partLine({ index: i, voice: options.voice, track, wav })
    sent++
  }
  yield endLine(sent)
}
