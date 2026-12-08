/**
 * Field guide — the pure rules, shared by the portal (gentle checks
 * while writing, markers for device-primary members) and mira-chat
 * (context block, propose_guide_line). Zero imports, like
 * communityRules: one copy of the rules, two callers.
 *
 * Spec: FIELD_GUIDE.md v0.1. IDs (FG*, FI*) cite it.
 */

export type GuideSection = 's1' | 's2' | 's3' | 's4' | 's5' | 's6' | 's7' | 's8' | 's9'
export type LineKind = 'sign' | 'move' | 'reason' | 'note' | 'letter'
export type DayMode = 'full' | 'steady' | 'low'
export type LinkType = 'habit' | 'practice' | 'exercise' | 'path' | 'read' | 'record'

export const SECTIONS: readonly GuideSection[] = ['s1', 's2', 's3', 's4', 's5', 's6', 's7', 's8', 's9']

/** Which kinds each section holds — the first is the add field's default. */
export const SECTION_KINDS: Record<GuideSection, readonly LineKind[]> = {
  s1: ['note', 'reason'],
  s2: ['reason'],
  s3: ['sign', 'move'],
  s4: ['move', 'note'],
  s5: ['sign', 'move'],
  s6: ['move', 'note', 'letter'],
  s7: ['note'],
  s8: ['note'],
  s9: ['note'],
}

/** Sections whose lines may go into "Notes for my provider" (§7). */
export const PROVIDER_SECTIONS: readonly GuideSection[] = ['s9', 's5', 's8']

/** FI3 / F2 — Mira never proposes here, and never reads it in v1. */
export const MIRA_CLOSED: GuideSection = 's6'

/**
 * F3 (founder): markers wait for a line in the Wellness notice. The
 * code ships whole and tested; flip this once the notice says so.
 */
export const MARKERS_ENABLED = false

/* ── gentle checks (FG) — offers, never errors ──────────────────────── */

const words = (s: string) => s.trim().split(/\s+/).filter(Boolean).length

/** FG1 — one idea per line; notes and letters may run long. */
export function tooLong(body: string, kind: LineKind): boolean {
  return kind !== 'note' && kind !== 'letter' && words(body) > 20
}

/** FG4 — grading words, with one kinder rewrite. Original always kept. */
const GRADING: [RegExp, string][] = [
  [/\bI should\b/gi, 'I’d like to'],
  [/\bshould\b/gi, 'could'],
  [/\bI failed to\b/gi, 'I didn’t manage to'],
  [/\bfailed\b/gi, 'didn’t manage'],
  [/\blazy\b/gi, 'low on energy'],
  [/\bbad at\b/gi, 'still learning'],
  [/\bje devrais\b/gi, 'j’aimerais'],
  [/\bj[’']ai échoué à\b/gi, 'je n’ai pas réussi à'],
  [/\bj[’']ai échoué\b/gi, 'je n’ai pas réussi'],
  [/\bparesseu(?:x|se|x·se)\b/gi, 'à court d’énergie'],
  [/\bnul(?:le|·le)? en\b/gi, 'en train d’apprendre'],
]
export function gradingRewrite(body: string): string | null {
  let out = body
  for (const [re, kinder] of GRADING) out = out.replace(re, kinder)
  return out === body ? null : out
}

/** FG7 — a label belongs in Your record, which has its own consent. */
const LABEL_RE =
  /\b(?:diagnos\w*|depression|depressive|anxiety disorder|GAD|panic disorder|ADHD|ADD|bipolar|PTSD|OCD|schizophreni\w*|autis\w*|borderline|BPD|eating disorder|anorexi\w*|bulimi\w*|insomnia disorder|medication|meds|prescri\w*|sertraline|zoloft|prozac|fluoxetine|lexapro|escitalopram|citalopram|wellbutrin|bupropion|effexor|venlafaxine|lithium|adderall|ritalin|vyvanse|xanax|ativan|lorazepam|clonazepam|seroquel|quetiapine|abilify|trazodone|dépression|dépressi\w+|trouble anxieux|TDAH|bipolaire|TSPT|TOC|schizophrén\w*|diagnostiqu\w*|médicament\w*|ordonnance)\b/i
export function namesLabel(body: string): boolean {
  return LABEL_RE.test(body)
}

/** FG3 — a move that needs a good day to start. */
const BIG_MOVE_RE =
  /\b(?:\d{2,}\s*(?:min|mins|minute|minutes|km|miles)|an hour|hours|all day|the whole (?:day|house)|gym|workout|deep clean|clean the (?:house|apartment)|run \d|une heure|des heures|toute la journée|salle de sport|grand ménage)\b/i
export function needsFullDay(body: string, kind: LineKind): boolean {
  return kind === 'move' && BIG_MOVE_RE.test(body)
}

/** FG6 — 120 days without an edit or "still true". */
export const STILL_TRUE_DAYS = 120
export function stillTrueDue(affirmedAt: string, now: Date = new Date()): boolean {
  return now.getTime() - Date.parse(affirmedAt) > STILL_TRUE_DAYS * 86_400_000
}

/** FG5 — a move that names something it could link to. */
export interface LinkCandidate {
  type: LinkType
  ref: string
  label: string
}
const PRACTICE_WORDS: [RegExp, string][] = [
  [/\b(?:breath\w*|breathe|respir\w*)\b/i, 'breathe'],
  [/\b(?:ground\w*|5-4-3-2-1|ancr\w*)\b/i, 'ground'],
  [/\b(?:soften\w*|unclench|relâch\w*|détend\w*)\b/i, 'soften'],
]
const fold = (s: string) => s.toLowerCase().normalize('NFD').replace(/[̀-ͯ]/g, '')
export function suggestLink(
  body: string,
  catalog: { habits: { id: string; name: string }[]; exercises: { slug: string; title: string }[] },
): LinkCandidate | null {
  const b = fold(body)
  for (const h of catalog.habits) {
    if (h.name.trim().length >= 3 && b.includes(fold(h.name.trim()))) return { type: 'habit', ref: h.id, label: h.name }
  }
  for (const e of catalog.exercises) {
    if (e.title.trim().length >= 4 && b.includes(fold(e.title.trim()))) return { type: 'exercise', ref: e.slug, label: e.title }
  }
  for (const [re, id] of PRACTICE_WORDS) if (re.test(body)) return { type: 'practice', ref: id, label: id }
  return null
}

/* ── copy rules (FI8) — never, in either language ───────────────────── */

export const BANNED_TERMS: readonly RegExp[] = [
  /\bcare plan\b/i,
  /\bsafety plan\b/i,
  /\bcrisis plan\b/i,
  /\brecovery plan\b/i,
  /\bwellness plan\b/i,
  /\btreatment\b/i,
  /\bsymptoms?\b/i,
  /\brelapse\b/i,
  /\bwarning signs?\b/i,
  /\btriggers?\b/i,
  /\bdetect\w*/i,
  /\bmonitor\w*/i,
  /\balerts?\b/i,
  /\btrack your progress\b/i,
  /\bstreaks?\b/i,
  /\bmissed\b/i,
  /\bbehind\b/i,
  /\boverdue\b/i,
  /\bcomplete your guide\b/i,
  /\bplan de (?:soins|sécurité|crise|rétablissement)\b/i,
  /\btraitement\b/i,
  /\bsymptôme/i,
  /\brechute\b/i,
  /\bsignes? avant-coureurs?\b/i,
  /\bdéclencheur/i,
  /\bdétect/i,
  /\bsurveill/i,
  /\balerte/i,
  /\bsuivre vos progrès\b/i,
  /\bséries?\b/i,
  /\bmanqué/i,
  /\ben retard\b/i,
  /\bcomplétez votre guide\b/i,
]
export function bannedIn(text: string): RegExp | null {
  return BANNED_TERMS.find((re) => re.test(text)) ?? null
}

/* ── markers (§5) — arithmetic over the member's own numbers ────────── */

export type MarkerMeasure = 'mood' | 'energy' | 'habit' | 'day_mode'
export interface Marker {
  id: string
  line_id: string
  measure: MarkerMeasure
  habit_id: string | null
  threshold: number | null
  hits: number
  window_days: number
  snoozed_until: string | null
  active: boolean
}
export interface MarkerDay {
  day: string
  mood: number | null
  energy: number | null
  day_mode: DayMode | null
}

const dayNum = (d: string) => Math.round(Date.parse(`${d}T00:00:00Z`) / 86_400_000)

/** How many days in the marker's window count toward it. */
export function markerCount(
  m: Marker,
  day: string,
  checkins: MarkerDay[],
  habitLogs: { habit_id: string; day: string }[],
): number {
  const today = dayNum(day)
  const inWindow = (d: string, w: number) => {
    const n = dayNum(d)
    return n > today - w && n <= today
  }
  if (m.measure === 'habit') {
    return habitLogs.filter((l) => l.habit_id === m.habit_id && inWindow(l.day, 7)).length
  }
  return checkins.filter((c) => {
    if (!inWindow(c.day, m.window_days)) return false
    if (m.measure === 'day_mode') return c.day_mode === 'low'
    const v = m.measure === 'mood' ? c.mood : c.energy
    return v !== null && m.threshold !== null && v <= m.threshold
  }).length
}

/** Same rule as guide_markers_met() in the migration — for device-primary members. */
export function markersMet(
  markers: Marker[],
  day: string,
  checkins: MarkerDay[],
  habitLogs: { habit_id: string; day: string }[],
): Marker[] {
  return markers.filter((m) => {
    if (!m.active) return false
    if (m.snoozed_until && m.snoozed_until >= day) return false
    const n = markerCount(m, day, checkins, habitLogs)
    return m.measure === 'habit' ? n < m.hits : n >= m.hits
  })
}

/** Glance (§10) — low-battery days this month, and how many had a keep.
    Counts what happened; a day without a keep is simply not counted. */
export function lowBatteryMonth(
  checkins: { day: string; day_mode: DayMode | null }[],
  keptDays: ReadonlySet<string>,
  month: string,
): { days: number; kept: number } {
  const low = checkins.filter((c) => c.day.startsWith(month) && c.day_mode === 'low')
  return { days: low.length, kept: low.filter((c) => keptDays.has(c.day)).length }
}

/** "Not now" quiets a marker for three days. */
export function snoozeUntil(day: string): string {
  const d = new Date(`${day}T00:00:00Z`)
  d.setUTCDate(d.getUTCDate() + 3)
  return d.toISOString().slice(0, 10)
}

/* ── Mira's context (§7) ─────────────────────────────────────────────── */

const SECTION_LABEL: Record<GuideSection, string> = {
  s1: 'How I work',
  s2: 'What matters to me',
  s3: 'Energy: what fills, what drains',
  s4: 'My day modes',
  s5: 'Early signs and what I try',
  s6: 'On a hard day',
  s7: 'People and places',
  s8: 'What I’d want others to know',
  s9: 'Bringing it to care',
}
export const sectionLabel = (s: GuideSection) => SECTION_LABEL[s]

export interface ContextLine {
  id: string
  section: GuideSection
  kind: LineKind
  body: string
  mode: DayMode | null
  pair_id: string | null
}

/**
 * FIELD GUIDE LINES THE MEMBER SHARED — only sections with consent, never
 * the hard-day card (F2), plus MARKERS CURRENTLY MET for shared sections
 * only. Member-authored: she may organize and reflect, never assert
 * beyond it. Returns '' when nothing is shared.
 */
export function guideContextBlock(
  shared: ReadonlySet<GuideSection>,
  lines: ContextLine[],
  metSignIds: ReadonlySet<string> = new Set(),
): string {
  const open = lines.filter((l) => shared.has(l.section) && l.section !== MIRA_CLOSED)
  if (!open.length) return ''
  const byId = new Map(open.map((l) => [l.id, l]))
  const rows = open.map((l) => {
    const mode = l.mode ? ` (${l.mode === 'low' ? 'low-battery' : l.mode} day)` : ''
    const pair = l.pair_id && byId.get(l.pair_id) ? ` — answers: "${byId.get(l.pair_id)!.body}"` : ''
    return `- [${SECTION_LABEL[l.section]}] ${l.kind}${mode}: ${l.body}${pair}`
  })
  const met = open.filter((l) => metSignIds.has(l.id))
  const metBlock = met.length
    ? `\n\nMARKERS CURRENTLY MET (rules the member set over their own logs — say "you asked me to point this out", never present it as your own observation):\n${met.map((l) => `- ${l.body}`).join('\n')}`
    : ''
  return `FIELD GUIDE LINES THE MEMBER SHARED (their own words about how they work — reflect them back, hedged; never a label, never "you should", never grade them against it):\n${rows.join('\n')}${metBlock}`
}
