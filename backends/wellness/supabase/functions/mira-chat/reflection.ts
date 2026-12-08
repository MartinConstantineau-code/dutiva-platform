/**
 * checkin_reflection — Mira's one line beside a check-in just saved.
 *
 * The native core asks after every "Mira may read" save
 * (dutiva-platform docs/wiki/Core.md): her own words on the saved
 * check-in — mood, energy and sensory load as 1 to 5, the note in the
 * member's words — rendered as words by the server, never numbers,
 * never a score. Nothing is stored, no thread is touched.
 *
 * The device's crisis rule screens the note before it leaves; the note
 * is checked again here, and a tripping note never reaches a model —
 * the branch answers empty and the app's support card stands.
 */

export interface ReflectionCheckin {
  mood: number | null
  energy: number | null
  sensoryLoad: number | null
  note: string
  lang: 'en' | 'fr'
}

/** Each scale as low/middle/high words, per language — a scale is never
    a number in the prompt, so the reply can never echo one. */
const SCALE_WORDS: Record<string, { en: [string, string, string]; fr: [string, string, string] }> = {
  mood: { en: ['low', 'even', 'bright'], fr: ['basse', 'ordinaire', 'lumineuse'] },
  energy: { en: ['low', 'steady', 'high'], fr: ['basse', 'stable', 'haute'] },
  sensory: { en: ['light', 'ordinary', 'heavy'], fr: ['léger', 'ordinaire', 'lourd'] },
}

/** 1–2 → low, 3 → middle, 4–5 → high; a value outside 1–5 reads as middle. */
function scaleWord(which: string, v: number, lang: 'en' | 'fr'): string {
  const band = v <= 2 ? 0 : v === 3 ? 1 : 2
  return SCALE_WORDS[which][lang][v >= 1 && v <= 5 ? band : 1]
}

const SCALE_LABEL: Record<string, { en: string; fr: string }> = {
  mood: { en: 'mood', fr: 'humeur' },
  energy: { en: 'energy', fr: 'énergie' },
  sensory: { en: 'sensory load', fr: 'charge sensorielle' },
}

/** The check-in as data for the prompt — the member's words stay hers. */
export function checkinReflectionBody(c: ReflectionCheckin): string {
  const part = (which: 'mood' | 'energy' | 'sensory', v: number) =>
    `${SCALE_LABEL[which][c.lang]}: ${scaleWord(which, v, c.lang)}`
  const parts: string[] = []
  if (c.mood != null) parts.push(part('mood', c.mood))
  if (c.energy != null) parts.push(part('energy', c.energy))
  if (c.sensoryLoad != null) parts.push(part('sensory', c.sensoryLoad))
  const scales = parts.length ? parts.join(', ') : c.lang === 'fr' ? 'rien de coché' : 'nothing ticked'
  const note = c.note.trim()
  const noteLine = note
    ? (c.lang === 'fr' ? `\nSa note, dans ses mots : "${note}"` : `\nTheir note, in their words: "${note}"`)
    : ''
  return c.lang === 'fr'
    ? `Le membre vient d'enregistrer son check-in du jour — ${scales}.${noteLine}`
    : `The member just saved today's check-in — ${scales}.${noteLine}`
}

/** The instruction for the reflection — her words, one line. */
export function checkinReflectionAsk(lang: 'en' | 'fr'): string {
  return lang === 'fr'
    ? 'Écris une seule courte réflexion sur ce check-in — chaleureuse, jamais de surveillance, jamais de chiffre ni de score. Une ou deux phrases. Ne pose pas de question.'
    : 'Write one short reflection on this check-in — warm, never surveillance-flavored, never a number or a score. One or two sentences. Ask no question.'
}
