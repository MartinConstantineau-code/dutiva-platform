/**
 * Sentence splitting and spoken text — a TypeScript port of the Rust
 * core's `lipsync.rs` (`spoken_text`, `next_sentence`, `sentence_starts`,
 * `spoken_line`, `strip_links`, `strip_marks`). The core is the source of
 * truth: `next_sentence` finds a sentence's end at `.`, `!`, `?` or `…`
 * followed by whitespace (closing marks may intervene), or at a line
 * break, and returns the chunk said aloud (`spoken_text` applied). Parts
 * that have nothing to say are skipped. Positions here count UTF-16 code
 * units, where the Rust counts bytes — the boundaries are identical.
 */
import { fromUtf16, jsSpace, rustSpace, utf16 } from './u16.ts'

/** Rust `trim`/`trim_start`/`trim_end`: White_Space only — JS `trim`
    would also eat U+FEFF, which Rust keeps. */
function rustTrimStart(s: string): string {
  const u = utf16(s)
  let i = 0
  while (i < u.length && rustSpace(u[i])) i++
  return s.slice(i)
}
function rustTrimEnd(s: string): string {
  const u = utf16(s)
  let i = u.length
  while (i > 0 && rustSpace(u[i - 1])) i--
  return s.slice(0, i)
}
function rustTrim(s: string): string {
  return rustTrimEnd(rustTrimStart(s))
}

/** One line without its heading or list marker (`spoken_line`). */
function spokenLine(line: string): string {
  const t = rustTrimStart(line)
  let hashes = 0
  while (hashes < t.length && t[hashes] === '#') hashes++
  if (hashes >= 1 && hashes <= 6 && t[hashes] === ' ') return rustTrimStart(t.slice(hashes))
  for (const marker of ['- ', '* ', '+ ']) {
    if (t.startsWith(marker)) return t.slice(2)
  }
  let digits = 0
  while (digits < t.length && t[digits] >= '0' && t[digits] <= '9') digits++
  if (digits > 0) {
    const rest = t.slice(digits)
    if (rest.startsWith('. ') || rest.startsWith(') ')) return rest.slice(2)
  }
  return line
}

/** `[words](target)` becomes `words` (`strip_links`). */
function stripLinks(s: string): string {
  let out = ''
  let rest = s
  for (;;) {
    const open = rest.indexOf('[')
    if (open < 0) break
    const after = rest.slice(open + 1)
    const close = after.indexOf('](')
    if (close >= 0 && !after.slice(0, close).includes('\n')) {
      const tail = after.slice(close + 2)
      const end = tail.indexOf(')')
      if (end >= 0 && !tail.slice(0, end).includes('\n')) {
        out += rest.slice(0, open) + after.slice(0, close)
        rest = tail.slice(end + 1)
        continue
      }
    }
    out += rest.slice(0, open + 1)
    rest = after
  }
  return out + rest
}

const ALNUM = /[\p{L}\p{N}]/u

/** Emphasis and code marks go (`strip_marks`): every `*` and backtick,
    and an `_` only at a word's edge, never inside `snake_case`. */
function stripMarks(s: string): string {
  const chars = [...s]
  let out = ''
  for (let i = 0; i < chars.length; i++) {
    const c = chars[i]
    if (c === '*' || c === '`') continue
    if (c === '_') {
      const before = i > 0 ? chars[i - 1] : undefined
      const after = i + 1 < chars.length ? chars[i + 1] : undefined
      if (before !== undefined && after !== undefined && ALNUM.test(before) && ALNUM.test(after)) out += c
      continue
    }
    out += c
  }
  return out
}

/** A reply as it is said aloud: headings, list markers, emphasis, code
    marks and link targets go; the words stay (`spoken_text`). */
export function spokenText(markdown: string): string {
  // Rust `str::lines`: split on \n, a \r only counts before a \n.
  const raw = markdown.split('\n')
  const lines = raw.map((l, i) => (i < raw.length - 1 && l.endsWith('\r') ? l.slice(0, -1) : l))
  const joined = lines.map(spokenLine).join('\n')
  const unmarked = stripMarks(stripLinks(joined))
  return rustTrim(
    unmarked
      .split('\n')
      .map((l) => rustTrimEnd(l))
      .join('\n'),
  )
}

const CLOSING = new Set([0x2a, 0x5f, 0x60, 0x22, 0x27, 0x29, 0xbb, 0x201d, 0x2019]) // * _ ` " ' ) » ” ’
const TERMINATOR = new Set([0x2e, 0x21, 0x3f, 0x2026]) // . ! ? …

/**
 * The first finished sentence in `buffer`, said aloud, and how many UTF-16
 * units of `buffer` it used; null until one ends (`next_sentence`).
 */
export function nextSentence(buffer: string): { said: string; used: number } | null {
  const u = utf16(buffer)
  let start = 0
  for (;;) {
    let end = -1
    for (let k = start; k < u.length; k++) {
      const c = u[k]
      if (c === 0x0a) {
        end = k + 1
        break
      }
      if (TERMINATOR.has(c)) {
        let n = k + 1
        while (n < u.length && CLOSING.has(u[n])) n++
        if (n < u.length && rustSpace(u[n])) {
          end = n + 1
          break
        }
      }
    }
    if (end < 0) return null
    const said = spokenText(fromUtf16(u.slice(start, end)))
    start = end
    if (said !== '') return { said, used: start }
  }
}

/**
 * Where each sentence of `caption` starts, in UTF-16 units — the
 * sentences `next_sentence` finds in it, the last ending with the
 * caption (`sentence_starts`). Always at least `[0]`.
 */
export function sentenceStarts(caption: string): number[] {
  const text = caption + '\n'
  const starts: number[] = []
  let at = 0
  while (at < caption.length) {
    const r = nextSentence(text.slice(at))
    if (!r) break
    const chunk = caption.slice(at, Math.min(at + r.used, caption.length))
    const found = chunk.indexOf(r.said)
    const off = found >= 0 ? found : chunk.length - rustTrimStart(chunk).length
    starts.push(caption.slice(0, at + off).length)
    at += r.used
  }
  if (starts.length === 0) starts.push(0)
  return starts
}

/**
 * Every sentence of `text`, said aloud, in order — what `action=speak`
 * `format:"parts"` speaks, one part each (`index` counts these).
 */
export function splitSentences(text: string): string[] {
  const buf = text + '\n'
  const out: string[] = []
  let at = 0
  while (at < buf.length) {
    const r = nextSentence(buf.slice(at))
    if (!r) break
    out.push(r.said)
    at += r.used
  }
  return out
}

/** Whitespace-separated token ranges of `text`, in UTF-16 units — the
    words a track's `words` name (caption ranges may include the
    punctuation stuck to a word, as the fixtures do). */
export function wordTokens(text: string): { c0: number; c1: number }[] {
  const u = utf16(text)
  const out: { c0: number; c1: number }[] = []
  let i = 0
  while (i < u.length) {
    while (i < u.length && jsSpace(u[i])) i++
    if (i >= u.length) break
    const c0 = i
    while (i < u.length && !jsSpace(u[i])) i++
    out.push({ c0, c1: i })
  }
  return out
}
