/**
 * The `application/x-ndjson` lines of `format:"parts"` — one JSON object
 * per line, flushed as each sentence is ready. Key order matches the
 * core's fixtures (`speech_stream.ndjson`): a part is
 * `v, index, voice, track, wav`; the end is `v, end, parts`; an error is
 * `v, error`. The core ignores unknown keys and refuses `v` other than 1.
 */
import type { SpeechTrack } from './track.ts'
import { trackJson } from './track.ts'
import { base64Encode } from './b64.ts'

/** One finished sentence: its track (v, text, dur, … order) and WAV bytes. */
export interface SpeechPart {
  index: number
  voice: string
  track: SpeechTrack
  wav: Uint8Array
}

function line(obj: Record<string, unknown>): string {
  return JSON.stringify(obj) + '\n'
}

/** `{"v":1,"index":N,"voice":"…","track":{…},"wav":"<base64>"}` */
export function partLine(part: SpeechPart): string {
  return line({
    v: 1,
    index: part.index,
    voice: part.voice,
    track: trackJson(part.track),
    wav: base64Encode(part.wav),
  })
}

/** `{"v":1,"end":true,"parts":N}` — sent once, last; without it the
    client treats the stream as cut short. */
export function endLine(parts: number): string {
  return line({ v: 1, end: true, parts })
}

/** `{"v":1,"error":"<code>"}` — a stable lower-case code; parts already
    sent still play. */
export function errorLine(code: string): string {
  return line({ v: 1, error: code })
}
