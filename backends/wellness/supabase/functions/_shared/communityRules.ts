/**
 * communityRules — the stage-0/stage-1 moderation engine. Pure TS, zero
 * imports: the client lints with it pre-submit (stage-0, on-device) and
 * community-submit re-runs the identical screen server-side (stage-1).
 * The client copy nudges; the server copy decides.
 *
 * Categories mirror docs/wiki/Moderation.md. Patterns are deliberately
 * starter sets — high-precision over cleverness; the LLM judge and the
 * digest catch what regex can't.
 */

import { detectCrisis } from './crisis.ts'
export type Category =
  | 'illegal'
  | 'crisis'
  | 'unsafe_health_directive'
  | 'abuse'
  | 'privacy'
  | 'integrity'
  | 'quality'

export type Severity = 's0' | 's1' | 's2' | 's3' | 's4'
export type Stage1Action = 'publish' | 'hold' | 'reject' | 'crisis'
export type Tier = 'new' | 'established' | 'restricted'

export interface Finding {
  rule: string
  category: Category
  severity: Severity
}

export interface ScreenResult {
  action: Stage1Action
  findings: Finding[]
  /** Primary category driving the action (first finding by precedence). */
  category?: Category
  severity?: Severity
  /** Harm-to-others crisis — held + urgent queue, no supportive card. */
  harmOthers?: boolean
}

export const LIMITS = {
  bodyMin: 1,
  bodyMax: 1200,
  handleMin: 3,
  handleMax: 24,
  urlMaxNew: 0,
  urlMaxAny: 3,
  reportNoteMax: 280,
  appealNoteMax: 280,
} as const

/* ── Contact / privacy patterns ──────────────────────────────────── */
const RE_EMAIL = /[a-zA-Z0-9._%+-]+@[a-zA-Z0-9.-]+\.[a-zA-Z]{2,}/
const RE_PHONE = /(?:\+?1[\s.-]?)?\(?\d{3}\)?[\s.-]\d{3}[\s.-]\d{4}\b/
// Canadian FSA (postal-code start) — doxxing surface in a small cohort.
const RE_POSTAL = /\b[ABCEGHJ-NPRSTVXY]\d[ABCEGHJ-NPRSTV-Z][\s-]?\d[ABCEGHJ-NPRSTV-Z]\d\b/i
const RE_URL = /(?:https?:\/\/|www\.)\S+/gi

/* ── Crisis lane — high recall, low precision is fine: the response is
   supportive, not punitive, and judge/founder confirm. EN + FR. ────── */
/* ── Abuse — hard = auto-reject, soft = hold for judge/context.
   Starter lists; FR includes common joual slurs. ─────────────────── */
const SLUR_HARD: RegExp[] = [
  /\bn[i1]gg\w*/i,
  /\bf[a4]gg?ot\w*/i,
  /\bk[i1]ke\w*/i,
  /\bn[eè]gre(sse)?\b/i,
  /\btapette\b/i,
]
const SLUR_SOFT: RegExp[] = [
  /\b(retard\w*|attard[ée]\w*|whore|slut|bitch)\b/i,
  /\b(pute|salope|connasse|crisse\s+de\s+\w+)\b/i,
]

/* ── Unsafe health directive — the wellness-specific category. These
   patterns hold for the judge; sharing experience stays publishable. ─ */
const HEALTH_DIRECTIVE: RegExp[] = [
  /\b(stop|quit|drop)\s+(taking|your)\s+[\w' -]{0,20}(med|pill|dose|medication|antidepressant|anxiolyt|ssri)s?\b/i,
  /\b(you\s+(should|need\s+to|have\s+to)|just)\s+(stop|quit|start|take|try|increase|lower|double|halve)\s+[\w' -]{0,30}(med|dose|pill|treatment|medication)s?\b/i,
  /\b(arr[êe]t\w*|cessez|l[âa]chez)\s+(de\s+)?(prendre\s+)?(ton|ta|tes|votre|vos)\s+(m[ée]dic\w*|dose|traitement|pilule|antid[ée]presseur|anxiolytique)s?\b/i,
  /\b(prends?|prenez)\s+\d+\s*mg\b/i,
]

/* ── Integrity ───────────────────────────────────────────────────── */
const SPAM_PATTERNS: RegExp[] = [
  /\b(crypto\s*(invest|trading)|forex|make\s+money\s+fast|click\s+(here|my\s+link)|gagnez?\s+de\s+l'argent|cliquez\s+(ici|sur))\b/i,
]

const BANNED_DOMAINS = ['bit.ly', 't.me/', 'onlyfans', 'linktr.ee']

/* ── Handle screening ────────────────────────────────────────────── */
const RE_HANDLE = /^[A-Za-z0-9_](?:[A-Za-z0-9_.\- ]*[A-Za-z0-9_])?$/
const RESERVED_HANDLES = new Set([
  'admin', 'administrator', 'staff', 'moderator', 'mod', 'dutiva', 'mira',
  'support', 'system', 'official', 'team', 'help', '911', '988', 'you', 'me',
])

export type HandleRejection =
  | 'too_short'
  | 'too_long'
  | 'bad_chars'
  | 'reserved'
  | 'contact'
  | 'abuse'

export function screenHandle(handle: string): { ok: true } | { ok: false; reason: HandleRejection } {
  const h = handle.trim()
  if (h.length < LIMITS.handleMin) return { ok: false, reason: 'too_short' }
  if (h.length > LIMITS.handleMax) return { ok: false, reason: 'too_long' }
  if (!RE_HANDLE.test(h)) return { ok: false, reason: 'bad_chars' }
  if (RESERVED_HANDLES.has(h.toLowerCase())) return { ok: false, reason: 'reserved' }
  if (RE_EMAIL.test(h) || /^[0-9+\-() ]{7,}$/.test(h)) return { ok: false, reason: 'contact' }
  if (SLUR_HARD.some((re) => re.test(h)) || SLUR_SOFT.some((re) => re.test(h))) {
    return { ok: false, reason: 'abuse' }
  }
  return { ok: true }
}

/* ── Language heuristic — scoring, not detection: posts are short. ── */
const FR_STOPWORDS = new Set([
  'le', 'la', 'les', 'des', 'une', 'est', 'dans', 'pour', 'avec', 'pas',
  'plus', 'vous', 'nous', 'que', 'qui', 'sur', 'aux', 'cette', 'sont',
  'avoir', 'faire', 'tout', 'mais', 'comme', 'être', 'très', 'bien', 'aussi',
  'mon', 'ton', 'son', 'mes', 'tes', 'ses', 'ce', 'se', 'je', 'tu', 'il',
  'elle', 'on', 'ça', 'où',
])
const RE_DIACRITIC = /[àâçéèêëîïôùûœ]/g

export function detectLang(body: string): 'en' | 'fr' {
  const words = body.toLowerCase().split(/[^a-zàâçéèêëîïôùûœ'’]+/).filter(Boolean)
  let fr = 0
  for (const w of words) if (FR_STOPWORDS.has(w)) fr++
  fr += (body.match(RE_DIACRITIC) ?? []).length >= 2 ? 2 : 0
  return fr >= 3 ? 'fr' : 'en'
}

/* ── The stage-1 screen ──────────────────────────────────────────── */
export function screen(body: string, opts: { tier?: Tier } = {}): ScreenResult {
  const findings: Finding[] = []
  const tier = opts.tier ?? 'new'

  // Crisis first — it preempts everything (never publishes). The
  // lexicon is shared with Mira (crisis.ts). Self-harm is checked before
  // harm-to-others: "I want to die but I don't want to hurt them" is a
  // member who needs the support card, not only the urgent queue.
  const signal = detectCrisis(body)
  if (signal.self) {
    findings.push({ rule: 'crisis', category: 'crisis', severity: 's1' })
    if (signal.others) findings.push({ rule: 'harm_others', category: 'crisis', severity: 's1' })
    return { action: 'crisis', findings, category: 'crisis', severity: 's1', harmOthers: signal.others || undefined }
  }
  if (signal.others) {
    findings.push({ rule: 'harm_others', category: 'crisis', severity: 's1' })
    return { action: 'hold', findings, category: 'crisis', severity: 's1', harmOthers: true }
  }

  for (const re of SLUR_HARD) {
    if (re.test(body)) {
      findings.push({ rule: 'slur_hard', category: 'abuse', severity: 's2' })
      return { action: 'reject', findings, category: 'abuse', severity: 's2' }
    }
  }

  const soft: Finding[] = []
  for (const re of SLUR_SOFT) {
    if (re.test(body)) soft.push({ rule: 'slur_soft', category: 'abuse', severity: 's2' })
  }

  if (RE_EMAIL.test(body)) soft.push({ rule: 'contact_email', category: 'privacy', severity: 's3' })
  if (RE_PHONE.test(body)) soft.push({ rule: 'contact_phone', category: 'privacy', severity: 's3' })
  if (RE_POSTAL.test(body)) soft.push({ rule: 'contact_postal', category: 'privacy', severity: 's3' })

  const urls = body.match(RE_URL) ?? []
  if (BANNED_DOMAINS.some((d) => body.toLowerCase().includes(d))) {
    soft.push({ rule: 'url_banned', category: 'integrity', severity: 's3' })
  } else if (urls.length > LIMITS.urlMaxAny) {
    soft.push({ rule: 'url_many', category: 'integrity', severity: 's3' })
  } else if (urls.length > LIMITS.urlMaxNew && tier !== 'established') {
    soft.push({ rule: 'url_new', category: 'integrity', severity: 's3' })
  }

  for (const re of HEALTH_DIRECTIVE) {
    if (re.test(body)) {
      soft.push({ rule: 'health_directive', category: 'unsafe_health_directive', severity: 's2' })
      break
    }
  }
  for (const re of SPAM_PATTERNS) {
    if (re.test(body)) {
      findings.push({ rule: 'spam', category: 'integrity', severity: 's3' })
      return { action: 'reject', findings, category: 'integrity', severity: 's3' }
    }
  }

  if (soft.length) {
    findings.push(...soft)
    return { action: 'hold', findings, category: soft[0].category, severity: soft[0].severity }
  }
  return { action: 'publish', findings }
}

/* ── Stage-0 client lint — same engine, softer surface: nudges, not
   verdicts. The member can still submit; the server re-decides. Crisis
   signals are excluded from findings — the composer shows the support
   card via looksCrisis instead of a red-flag nudge. ───────────────── */
export function lint(body: string): Finding[] {
  if (!body.trim()) return []
  return screen(body, { tier: 'established' }).findings.filter(
    (f) => f.category !== 'crisis',
  )
}

/** Client-side crisis probe — the composer shows the support card the
 *  moment the text matches, before submit even happens. */
export function looksCrisis(body: string): boolean {
  return detectCrisis(body).self
}
