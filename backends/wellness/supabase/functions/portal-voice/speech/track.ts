/**
 * Speech tracks, version 1 — what `portal-voice` puts on the wire for the
 * native core. `trackProblems` is a port of the core's `track_problems`
 * (`lipsync.rs`): the checks a player logs before it plays a part. The
 * builder makes a track without a phonetic aligner: word times come from
 * the engine's `word_durations_ms` when it gives them (`timing:"model"`),
 * else the words are spread over the voiced span weighted by length
 * (`est:true`, no phones — phones are never invented).
 */
import { utf16Len } from './u16.ts'
import { spokenWordToCaption, type Rep } from './pronounce.ts'
import { wordTokens } from './sentences.ts'

export interface TrackWord {
  c0: number
  c1: number
  t0: number
  t1: number
}
export interface TrackPhone {
  sym: string
  t0: number
  t1: number
  stress: number
}
export interface TrackAccent {
  t: number
  strength: number
}
export interface TrackEnv {
  hop: number
  /** Loudness levels 0–15 as hex digits, one per hop. */
  levels: string
}

/** A version-1 speech track, as `trackJson` serializes it (fixture key
    order: v, text, dur, voice, timing, words, phones, accents, env,
    onset, est). */
export interface SpeechTrack {
  text: string
  dur: number
  voice?: string
  timing?: 'model' | 'listened'
  words: TrackWord[]
  phones?: TrackPhone[]
  accents?: TrackAccent[]
  env?: TrackEnv
  /** `[ms]` or the studio's `[ms, level]` — serialized verbatim. */
  onset?: number[]
  est?: boolean
}

/** The envelope hop the builder writes, in ms. */
export const ENV_HOP_MS = 10
/** A hop counts as voiced at this level or louder (-45.6 dB): speech
    sits well above it, room tone below. */
export const VOICED_LEVEL = 4

function envLevelsHex(levels: number[]): string {
  let s = ''
  for (const l of levels) s += Math.min(15, l).toString(16)
  return s
}

function envLevelsFromHex(hex: string): number[] {
  return Array.from({ length: hex.length }, (_, i) => parseInt(hex[i], 16))
}

/** The core's `track_problems`, in its words; empty when sound. */
export function trackProblems(t: {
  text: string
  dur: number
  words: TrackWord[]
  phones?: TrackPhone[]
  env?: { hop: number; levels: string }
}): string[] {
  const bad: string[] = []
  const dur = t.dur
  let lt = 0
  ;(t.phones ?? []).forEach((p, i) => {
    if (!(0 <= p.t0 && p.t0 <= p.t1 && p.t1 <= dur + 1)) bad.push(`phone ${i} out of range`)
    if (p.t0 < lt - 1) bad.push(`phone ${i} overlaps the one before`)
    if (p.t1 - p.t0 < 15) bad.push(`phone ${i} shorter than 15 ms`)
    lt = p.t1
  })
  const len = utf16Len(t.text)
  let lc = 0
  let lw = 0
  t.words.forEach((w, i) => {
    if (!(w.c0 < w.c1 && w.c1 <= len)) bad.push(`word ${i} caption range`)
    if (w.c0 < lc) bad.push(`word ${i} caption order`)
    if (w.t0 < lw - 1 || w.t1 < w.t0) bad.push(`word ${i} time order`)
    lc = w.c0
    lw = w.t0
  })
  if (t.words.length === 0) bad.push('no words')
  if (t.env) {
    const hop = t.env.hop === 0 ? 10 : t.env.hop
    if (Math.abs(t.env.levels.length * hop - dur) > 15) bad.push('envelope length')
  }
  return bad
}

/** A track as a JSON object in the fixtures' key order. */
export function trackJson(t: SpeechTrack): Record<string, unknown> {
  const o: Record<string, unknown> = { v: 1, text: t.text, dur: t.dur }
  if (t.voice !== undefined) o.voice = t.voice
  if (t.timing !== undefined) o.timing = t.timing
  if (t.words.length) o.words = t.words.map((w) => [w.c0, w.c1, w.t0, w.t1])
  if (t.phones?.length) o.phones = t.phones.map((p) => [p.sym, p.t0, p.t1, p.stress])
  if (t.accents?.length) o.accents = t.accents.map((a) => [a.t, a.strength])
  if (t.env) o.env = { hop: t.env.hop, levels: t.env.levels }
  if (t.onset) o.onset = t.onset
  if (t.est) o.est = true
  return o
}

/** Loudness envelope from PCM: RMS per 10 ms hop, `-60 + 3.6 * level`
    dB below full scale, clamped to 0–15 (the fixtures' encoding). */
export function envelopeFromPcm(pcm: Int16Array, sampleRate: number, durMs: number): TrackEnv {
  const hops = Math.max(1, Math.ceil(durMs / ENV_HOP_MS))
  const levels = Array.from({ length: hops }, () => 0)
  const hopSamples = (sampleRate * ENV_HOP_MS) / 1000
  for (let h = 0; h < hops; h++) {
    const a = Math.round(h * hopSamples)
    const b = Math.min(pcm.length, Math.round((h + 1) * hopSamples))
    if (b <= a) continue
    let sum = 0
    for (let i = a; i < b; i++) {
      const x = pcm[i] / 32768
      sum += x * x
    }
    const rms = Math.sqrt(sum / (b - a))
    if (rms <= 0) continue
    const db = 20 * Math.log10(rms)
    levels[h] = Math.max(0, Math.min(15, Math.round((db + 60) / 3.6)))
  }
  return { hop: ENV_HOP_MS, levels: envLevelsHex(levels) }
}

/** Where the waveform first reaches a quarter of its peak, in ms — the
    track's `onset` ([ms]; the studio's second element is not kept). */
export function onsetFromPcm(pcm: Int16Array, sampleRate: number): number[] | undefined {
  let peak = 0
  for (let i = 0; i < pcm.length; i++) {
    const a = Math.abs(pcm[i])
    if (a > peak) peak = a
  }
  if (peak <= 0) return undefined
  const thr = peak * 0.25
  for (let i = 0; i < pcm.length; i++) {
    if (Math.abs(pcm[i]) >= thr) return [Math.round((i * 1000) / sampleRate * 10) / 10]
  }
  return undefined
}

/** The voiced span `[startMs, endMs)` from the envelope: first to last
    hop at `VOICED_LEVEL` or louder; the whole clip when nothing voiced. */
export function voicedSpan(env: TrackEnv, durMs: number): [number, number] {
  const levels = envLevelsFromHex(env.levels)
  let first = -1
  let last = -1
  for (let i = 0; i < levels.length; i++) {
    if (levels[i] >= VOICED_LEVEL) {
      if (first < 0) first = i
      last = i
    }
  }
  if (first < 0) return [0, durMs]
  const hop = env.hop === 0 ? ENV_HOP_MS : env.hop
  return [first * hop, Math.min((last + 1) * hop, durMs)]
}

export interface BuildTrackInput {
  /** The sentence, as `spoken_text` gave it — `track.text`. */
  sentence: string
  /** What the engine was given (say-as and respellings applied). */
  spokenText: string
  /** `spokenForm`'s replacements, for spoken-word → caption mapping. */
  reps: Rep[]
  pcm: Int16Array
  sampleRate: number
  voice: string
  /** The engine's per-word durations of `spokenText`'s words, if any. */
  wordDurationsMs?: number[]
}

interface TimedWord {
  c0: number
  c1: number
  t0: number
  t1: number
}

/** Places `count` words over `[start, end)` proportional to `weights`. */
function spread(count: number, weights: number[], start: number, end: number): [number, number][] {
  const total = weights.reduce((a, b) => a + b, 0) || count
  const span = Math.max(0, end - start)
  const out: [number, number][] = []
  let at = start
  for (let i = 0; i < count; i++) {
    const d = (span * (weights[i] || 1)) / total
    out.push([at, at + d])
    at += d
  }
  return out
}

/**
 * One sentence's track: `dur` from the PCM, `env`/`onset` measured from
 * it, `voice` the part's voice. Word times: the engine's durations
 * (`timing:"model"`, caption ranges mapped back through `reps`) when it
 * returns one per spoken word; else the written words spread over the
 * voiced span weighted by caption length (`est:true`).
 */
export function buildTrack(input: BuildTrackInput): SpeechTrack {
  const { sentence, spokenText, reps, pcm, sampleRate, voice } = input
  const dur = (pcm.length * 1000) / sampleRate
  const env = envelopeFromPcm(pcm, sampleRate, dur)
  const onset = onsetFromPcm(pcm, sampleRate)
  const [vs, ve] = voicedSpan(env, dur)

  const spokenTokens = wordTokens(spokenText)
  const durations = input.wordDurationsMs
  const modelTimed =
    Array.isArray(durations) &&
    durations.length === spokenTokens.length &&
    spokenTokens.length > 0 &&
    durations.every((d) => Number.isFinite(d) && d >= 0) &&
    durations.reduce((a, b) => a + b, 0) > 0

  let words: TimedWord[]
  let timing: 'model' | undefined
  let est: boolean | undefined
  if (modelTimed) {
    const scale = (ve - vs) / (durations as number[]).reduce((a, b) => a + b, 0)
    const times = spread(
      spokenTokens.length,
      (durations as number[]).map((d) => d * scale),
      vs,
      ve,
    )
    words = spokenTokens.map((tok, i) => {
      const [c0, c1] = spokenWordToCaption(tok.c0, tok.c1, reps)
      return { c0, c1, t0: times[i][0], t1: times[i][1] }
    })
    timing = 'model'
  } else {
    const tokens = wordTokens(sentence)
    // A sentence of only invisible characters (e.g. a U+FEFF run —
    // jsSpace skips them) still owes a playable part: one word covers
    // it whole, so the track never reports "no words".
    const timed = tokens.length ? tokens : [{ c0: 0, c1: utf16Len(sentence) }]
    const times = spread(
      timed.length,
      timed.map((t) => t.c1 - t.c0),
      vs,
      ve,
    )
    words = timed.map((t, i) => ({ c0: t.c0, c1: t.c1, t0: times[i][0], t1: times[i][1] }))
    est = true
  }

  const track: SpeechTrack = { text: sentence, dur, voice, words, env }
  if (timing) track.timing = timing
  if (est) track.est = true
  if (onset) track.onset = onset
  return track
}


