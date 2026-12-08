/**
 * UTF-16 code-unit helpers — the speech track counts caption positions in
 * UTF-16 units, and JS strings already are one. These mirror the Rust
 * core's `utf16` / `from_utf16_lossy` and its two whitespace predicates
 * (`js_space` is JS `\s`; `next_sentence` uses Rust `char::is_whitespace`,
 * the Unicode White_Space property — they differ on U+0085 and U+FEFF).
 */

export function utf16(s: string): number[] {
  return Array.from({ length: s.length }, (_, i) => s.charCodeAt(i))
}

export function utf16Len(s: string): number {
  return s.length
}

/** Rust `String::from_utf16_lossy`: unpaired surrogates become U+FFFD. */
export function fromUtf16(units: number[]): string {
  let out = ''
  for (let i = 0; i < units.length; i++) {
    const u = units[i]
    if (u >= 0xd800 && u <= 0xdbff) {
      const v = units[i + 1]
      if (v !== undefined && v >= 0xdc00 && v <= 0xdfff) {
        out += String.fromCharCode(u, v)
        i++
      } else {
        out += '�'
      }
    } else if (u >= 0xdc00 && u <= 0xdfff) {
      out += '�'
    } else {
      out += String.fromCharCode(u)
    }
  }
  return out
}

/** JS `\s` over UTF-16 units (the core's `js_space`): TAB–CR, space,
    NBSP, the Zs spaces, U+2028/2029 and U+FEFF — not U+0085. */
export function jsSpace(u: number): boolean {
  return (
    (u >= 0x09 && u <= 0x0d) ||
    u === 0x20 ||
    u === 0xa0 ||
    u === 0x1680 ||
    (u >= 0x2000 && u <= 0x200a) ||
    u === 0x2028 ||
    u === 0x2029 ||
    u === 0x202f ||
    u === 0x205f ||
    u === 0x3000 ||
    u === 0xfeff
  )
}

/** Rust `char::is_whitespace` (White_Space property) as a unit check —
    every White_Space character is in the BMP, and no surrogate is one. */
export function rustSpace(u: number): boolean {
  return (
    (u >= 0x09 && u <= 0x0d) ||
    u === 0x20 ||
    u === 0x85 ||
    u === 0xa0 ||
    u === 0x1680 ||
    (u >= 0x2000 && u <= 0x200a) ||
    u === 0x2028 ||
    u === 0x2029 ||
    u === 0x202f ||
    u === 0x205f ||
    u === 0x3000
  )
}
