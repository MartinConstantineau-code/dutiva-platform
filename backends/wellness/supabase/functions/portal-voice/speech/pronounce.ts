/**
 * How June says words — the server half of the core's pronunciation data.
 * `_shared/pronunciation.json` is a verbatim copy of
 * `dutiva-platform/core/dutiva-core/export/pronunciation.json` (generated
 * by `tool/gen_pronunciation.dart` from the core's `src/data/
 * pronunciation.json`; the `generated` note in the file says do not edit —
 * re-copy it when the core's data changes).
 *
 * `spokenForm` ports the core's `lipsync::spoken_form`: every written form
 * (`say_as`, e.g. `9-8-8`) and respelling (`respell`, e.g. `Mira` → `Meera`)
 * for the language is replaced by its said form, and the replacements are
 * returned as `reps` so caption positions map back. Captions and
 * `track.text` keep the written sentence; only the engine's input changes.
 * `say_as` entries match as substrings, as the core does; `respell`
 * entries are words and match only at word boundaries.
 */
import data from '../_shared/pronunciation.json' with { type: 'json' }
import { fromUtf16, utf16 } from './u16.ts'

export interface Rep {
  /** Where the replacement starts in the caption (UTF-16 units). */
  d: number
  /** Its written length. */
  dl: number
  /** Its spoken length. */
  sl: number
}

export interface SpokenForm {
  /** The text to give the engine. */
  text: string
  /** The replacements, in caption order. */
  reps: Rep[]
}

type Pairs = [string, string][]

interface LangData {
  say_as: Pairs
  respell: Pairs
  lexicon: Pairs
}

const DATA = data as unknown as { v: number; en: LangData; fr: LangData }

/** The data's version (the test asserts it stays 1). */
export function pronunciationVersion(): number {
  return DATA.v
}

/** `fr` or `fr-…` is French; anything else English (the core's rule). */
export function isFrench(lang: string): boolean {
  const l = lang.toLowerCase()
  return l.length >= 2 && l.startsWith('fr') && (l.length === 2 || l[2] === '-' || l[2] === '_')
}

function langData(lang: string): LangData {
  return isFrench(lang) ? DATA.fr : DATA.en
}

// The whole-word respell matching rule (wordUnit + findAll's boundary
// check) follows the core's `word_unit`/`respell_full` (its docs are the
// definition): ASCII fold, \p{Alphabetic} word units, longest at one
// position, earlier match wins on overlap, matching resumes after it.
/** A word character for respell boundaries — the core's `word_unit`:
    ASCII letters, digits and `_`, combining marks U+0300–U+036F, a
    surrogate half, or any Unicode *alphabetic* or *number* character.
    `\p{Alphabetic}`, not `\p{L}`: `Other_Alphabetic` marks (Hebrew
    points, Arabic vowels) also bound a word. Never an apostrophe or
    hyphen, so `Mira's` respells and `Mirage` does not. */
function wordUnit(u: number): boolean {
  if (u < 0x80) {
    const c = String.fromCharCode(u)
    return /[0-9A-Za-z_]/.test(c)
  }
  if (u >= 0xd800 && u <= 0xdfff) return true // a surrogate half: part of some character
  if (u >= 0x300 && u <= 0x36f) return true // combining mark
  return /[\p{Alphabetic}\p{N}]/u.test(String.fromCharCode(u))
}

/** The core's `folded`: ASCII letters lower-cased, nothing else moves —
    `Mira` finds `mira` and `MIRA`. Boundary checks still read the raw
    units: case never changes whether a unit is a word. */
function folded(units: number[]): number[] {
  return units.map((u) => (u >= 0x41 && u <= 0x5a ? u + 0x20 : u))
}

function findAll(
  hay: number[],
  needle: number[],
  from: number,
  wholeWord: boolean,
  fold: boolean,
): number[] {
  const out: number[] = []
  if (needle.length === 0 || needle.length > hay.length) return out
  const h = fold ? folded(hay) : hay
  const n = fold ? folded(needle) : needle
  for (let i = from; i + n.length <= h.length; i++) {
    let ok = true
    for (let j = 0; j < n.length; j++) {
      if (h[i + j] !== n[j]) {
        ok = false
        break
      }
    }
    if (!ok) continue
    if (wholeWord) {
      const before = i > 0 ? hay[i - 1] : -1
      const after = i + n.length < hay.length ? hay[i + n.length] : -1
      if ((before >= 0 && wordUnit(before)) || (after >= 0 && wordUnit(after))) continue
    }
    out.push(i)
    i += n.length - 1 // the core's find resumes after the match
  }
  return out
}

/**
 * The caption with each written form and respelling replaced by how it is
 * said (`spoken_form`). Overlapping matches: the earlier one wins.
 */
export function spokenForm(caption: string, lang: string): SpokenForm {
  const d = langData(lang)
  return spokenFormOf(caption, d.say_as, d.respell)
}

/**
 * `spokenForm` against a given pair set — the seam the tests use to pin
 * the ordering rules (longest at one position, earlier on overlap) with
 * pairs the shipped data does not contain.
 */
export function spokenFormOf(caption: string, sayAs: Pairs, respell: Pairs): SpokenForm {
  const text = utf16(caption)
  const found: { d: number; dl: number; said: number[] }[] = []
  const collect = (pairs: Pairs, wholeWord: boolean, fold: boolean) => {
    for (const [written, said] of pairs) {
      const w = utf16(written)
      if (w.length === 0) continue
      const s = utf16(said)
      for (const i of findAll(text, w, 0, wholeWord, fold)) {
        found.push({ d: i, dl: w.length, said: s })
      }
    }
  }
  // The core's two passes (say_as exact, respell case-blind whole-word)
  // merge here: say_as forms are numerals and respell words letters, so
  // their spans never share a position and one pass is faithful.
  collect(sayAs, false, false)
  collect(respell, true, true)
  // Earlier position wins; at one position the longest match (the
  // core's `sort_by_key((d, Reverse(dl)))`).
  found.sort((a, b) => a.d - b.d || b.dl - a.dl)
  const kept: typeof found = []
  for (const r of found) {
    const last = kept[kept.length - 1]
    if (!last || r.d >= last.d + last.dl) kept.push(r)
  }
  // Splice from the end so earlier positions stay valid.
  const out = text.slice()
  for (let i = kept.length - 1; i >= 0; i--) {
    const r = kept[i]
    out.splice(r.d, r.dl, ...r.said)
  }
  return {
    text: fromUtf16(out),
    reps: kept.map((r) => ({ d: r.d, dl: r.dl, sl: r.said.length })),
  }
}

/**
 * The caption `[start, end)` span (UTF-16 units) that a spoken-text
 * character came from — inside a replacement, the whole written form;
 * `to_caption`'s range version, for mapping a spoken word back.
 */
export function spokenToCaption(si: number, reps: Rep[]): [number, number] {
  let shift = 0
  for (const r of reps) {
    const st = r.d + shift
    if (si < st) break
    if (si < st + r.sl) return [r.d, r.d + r.dl]
    shift += r.sl - r.dl
  }
  const c = Math.max(0, si - shift)
  return [c, c + 1]
}

/** A spoken-text word `[s0, s1)` as a caption range in the written
    sentence: from its first character's source to its last's. */
export function spokenWordToCaption(s0: number, s1: number, reps: Rep[]): [number, number] {
  const [c0] = spokenToCaption(s0, reps)
  const [, c1] = spokenToCaption(s1 - 1, reps)
  return [c0, c1]
}
