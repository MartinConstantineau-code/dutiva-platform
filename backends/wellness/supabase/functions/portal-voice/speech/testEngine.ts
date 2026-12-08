/**
 * A deterministic voice engine for vitest only — a quiet sine tone sized
 * to the text, so `format:"parts"` tests exercise the whole pipeline
 * without a model. Nothing in production imports this file: `index.ts`
 * builds its engine from `MIRA_VOICE_*` env alone, so no request can ever
 * select it.
 */
import type { SynthesizeInput, SynthesizeResult, VoiceEngine } from './engine.ts'
import { wordTokens } from './sentences.ts'

export const TEST_SAMPLE_RATE = 16_000

export interface TestEngineOptions {
  /** Also return per-word durations (the track's `timing:"model"` path). */
  withDurations?: boolean
  /** Multiplier on the tone's length, for timeout/abort tests. */
  durationScale?: number
}

/**
 * ~55 ms per character plus 150 ms, at 16 kHz — deterministic for a given
 * text, well under the 60 s part cap for test-sized sentences.
 */
export function testEngine(options: TestEngineOptions = {}): VoiceEngine {
  return {
    async synthesize({ text, signal }: SynthesizeInput): Promise<SynthesizeResult> {
    if (signal.aborted) throw new DOMException('aborted', 'AbortError')
    const ms = Math.min(55_000, (150 + text.length * 55) * (options.durationScale ?? 1))
    const n = Math.round((TEST_SAMPLE_RATE * ms) / 1000)
    const pcm = new Int16Array(n)
    const freq = 220
    for (let i = 0; i < n; i++) {
      // 5 ms raised-cosine edges keep the envelope's voiced span honest.
      const edge = Math.min(1, i / (TEST_SAMPLE_RATE * 0.005), (n - i) / (TEST_SAMPLE_RATE * 0.005))
      pcm[i] = Math.round(3000 * Math.sin((2 * Math.PI * freq * i) / TEST_SAMPLE_RATE) * edge)
    }
    const out: SynthesizeResult = { pcm, sampleRate: TEST_SAMPLE_RATE }
    if (options.withDurations) {
      const tokens = wordTokens(text)
      const each = ms / Math.max(1, tokens.length)
      out.wordDurationsMs = tokens.map((_, i) =>
        i === tokens.length - 1 ? ms - each * (tokens.length - 1) : each,
      )
    }
    return out
    },
  }
}
