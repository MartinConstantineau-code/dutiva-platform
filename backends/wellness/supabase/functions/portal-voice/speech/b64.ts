/**
 * Standard base64 with padding — a port of the core's codec
 * (`dutiva-core/src/speech.rs`), so a part's `wav` is byte-identical to
 * what the fixtures hold. Decoding tolerates missing padding, as the
 * core's does; anything outside the alphabet throws `base64`.
 */

const B64 = 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/'
const B64_REV = new Map<number, number>()
for (let i = 0; i < 64; i++) B64_REV.set(B64.charCodeAt(i), i)

export function base64Encode(bytes: Uint8Array): string {
  let out = ''
  for (let i = 0; i < bytes.length; i += 3) {
    const b0 = bytes[i]
    const b1 = i + 1 < bytes.length ? bytes[i + 1] : 0
    const b2 = i + 2 < bytes.length ? bytes[i + 2] : 0
    const n = (b0 << 16) | (b1 << 8) | b2
    const have = Math.min(3, bytes.length - i)
    for (let k = 0; k < 4; k++) out += k <= have ? B64[(n >> (18 - 6 * k)) & 63] : '='
  }
  return out
}

export function base64Decode(text: string): Uint8Array {
  const input = text
  const body = input.endsWith('==') ? input.slice(0, -2) : input.endsWith('=') ? input.slice(0, -1) : input
  if (input.length !== body.length && input.length % 4 !== 0) throw new Error('base64')
  if (body.length % 4 === 1) throw new Error('base64')
  const out = new Uint8Array(Math.floor((body.length / 4) * 3) + 2)
  let o = 0
  for (let i = 0; i < body.length; i += 4) {
    const chunk = Math.min(4, body.length - i)
    let bits = 0
    for (let place = 0; place < chunk; place++) {
      const v = B64_REV.get(body.charCodeAt(i + place))
      if (v === undefined) throw new Error('base64')
      bits |= v << (18 - 6 * place)
    }
    out[o++] = (bits >> 16) & 0xff
    if (chunk > 2) out[o++] = (bits >> 8) & 0xff
    if (chunk > 3) out[o++] = bits & 0xff
  }
  return out.subarray(0, o)
}
