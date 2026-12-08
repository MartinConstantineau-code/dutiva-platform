/**
 * WAV of 16-bit little-endian mono PCM — `encodeWav` writes the exact
 * shape the core's `voice::wav` writes (a 44-byte RIFF header, `fmt ` and
 * `data` chunks only), and `decodeWav` is a port of the core's `read_wav`
 * checks: PCM mono 16-bit at 8–48 kHz, at most 60 s of audio.
 */

export const MAX_PART_SECONDS = 60
export const MIN_SAMPLE_RATE = 8_000
export const MAX_SAMPLE_RATE = 48_000

function u16le(v: number): [number, number] {
  return [v & 0xff, (v >> 8) & 0xff]
}
function u32le(v: number): [number, number, number, number] {
  return [v & 0xff, (v >> 8) & 0xff, (v >> 16) & 0xff, (v >> 24) & 0xff]
}

export function encodeWav(pcm: Int16Array, sampleRate: number): Uint8Array {
  const dataBytes = pcm.length * 2
  const out = new Uint8Array(44 + dataBytes)
  const put = (s: string, at: number) => {
    for (let i = 0; i < s.length; i++) out[at + i] = s.charCodeAt(i)
  }
  put('RIFF', 0)
  out.set(u32le(36 + dataBytes), 4)
  put('WAVE', 8)
  put('fmt ', 12)
  out.set(u32le(16), 16)
  out.set(u16le(1), 20) // PCM
  out.set(u16le(1), 22) // mono
  out.set(u32le(sampleRate), 24)
  out.set(u32le(sampleRate * 2), 28) // bytes per second
  out.set(u16le(2), 32) // block align
  out.set(u16le(16), 34) // bits per sample
  put('data', 36)
  out.set(u32le(dataBytes), 40)
  for (let i = 0; i < pcm.length; i++) {
    const v = pcm[i]
    out[44 + i * 2] = v & 0xff
    out[45 + i * 2] = (v >> 8) & 0xff
  }
  return out
}

export interface DecodedWav {
  pcm: Int16Array
  sampleRate: number
}

function u16at(b: Uint8Array, i: number): number {
  return b[i] | (b[i + 1] << 8)
}
function u32at(b: Uint8Array, i: number): number {
  return (b[i] | (b[i + 1] << 8) | (b[i + 2] << 16) | (b[i + 3] << 24)) >>> 0
}

/** Throws the core's `read_wav` code. */
function wavFail(code: string): never {
  throw new Error(code)
}

/** Throws `wav`, `encoding` or `rate` — the core's `read_wav` codes. */
export function decodeWav(bytes: Uint8Array): DecodedWav {
  if (bytes.length < 12 || String.fromCharCode(...bytes.subarray(0, 4)) !== 'RIFF' || String.fromCharCode(...bytes.subarray(8, 12)) !== 'WAVE') {
    wavFail('wav')
  }
  let at = 12
  let fmt: { tag: number; channels: number; rate: number; bits: number } | null = null
  while (at + 8 <= bytes.length) {
    const id = String.fromCharCode(...bytes.subarray(at, at + 4))
    const size = u32at(bytes, at + 4)
    const body = at + 8
    const end = body + size
    if (end > bytes.length) wavFail('wav')
    const chunk = bytes.subarray(body, end)
    if (id === 'fmt ') {
      if (chunk.length < 16) wavFail('wav')
      let tag = u16at(chunk, 0)
      if (tag === 0xfffe) {
        if (chunk.length < 26) wavFail('wav')
        tag = u16at(chunk, 24)
      }
      fmt = { tag, channels: u16at(chunk, 2), rate: u32at(chunk, 4), bits: u16at(chunk, 14) }
    } else if (id === 'data') {
      if (!fmt) wavFail('wav')
      if (fmt.tag !== 1 || fmt.channels !== 1 || fmt.bits !== 16) wavFail('encoding')
      if (fmt.rate < MIN_SAMPLE_RATE || fmt.rate > MAX_SAMPLE_RATE) wavFail('rate')
      const most = fmt.rate * MAX_PART_SECONDS * 2
      if (chunk.length === 0 || chunk.length % 2 !== 0 || chunk.length > most) wavFail('wav')
      const pcm = new Int16Array(chunk.length / 2)
      for (let i = 0; i < pcm.length; i++) {
        pcm[i] = (chunk[i * 2] | (chunk[i * 2 + 1] << 8)) << 16 >> 16
      }
      return { pcm, sampleRate: fmt.rate }
    }
    at = end + (size & 1)
  }
  wavFail('wav')
}
