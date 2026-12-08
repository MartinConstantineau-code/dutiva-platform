/**
 * Turn shape — deterministic, around the model like safety.ts.
 *
 * The failure it exists for: a member writes "Hey, how are you?" and a
 * model, handed a long record, answers the record instead — "it sounds
 * like you're going through a really tough time" — then lists a
 * technique nobody asked for. Small talk deserves small talk.
 *
 *   before — turnShape() names a light turn (greeting, thanks, a check-
 *            in at Mira); the turn gets a "reply in kind" note and no
 *            tools, so nothing gets proposed.
 *   after  — shapeGuard() catches a light turn that still came back
 *            long, structured, or presuming feelings, and swaps in a
 *            short, warm reply. Logged as 'reshaped' like other guards.
 *
 * Pure — vitest covers it without Deno.
 */
type Lang = 'en' | 'fr'
export type TurnShape = 'light' | 'full'

const words = (s: string) => s.trim().split(/\s+/).filter(Boolean).length

/** Greetings, thanks, sign-offs and "how are you" at Mira — EN + FR. */
const LIGHT_RE =
  /^(?:(?:hi|hey|hello|hiya|yo|morning|good (?:morning|afternoon|evening|night)|evening|bonjour|bonsoir|salut|allo|allô|coucou)\b|(?:thanks|thank you|thx|ty|merci)\b|(?:how are you|how're you|how are things|how's it going|hows it going|what'?s up|sup|ça va|ca va|comment ça va|comment vas[- ]tu|comment allez[- ]vous)\b|(?:ok(?:ay)?|cool|nice|great|good night|bye|see you|à plus|bonne nuit)\b)/i

/** Words that carry weight — a "hi" that says more than hi is not light.
    Negations count: "hey, not doing great" is a share, not small talk. */
const WEIGHT_RE =
  /n['’]t\b|\b(?:not|no|never|meh|ugh|bof|pas|jamais|sad|tired|exhausted|anxious|anxiety|stress(?:ed)?|scared|afraid|alone|lonely|hurt|cry|crying|angry|panic|depress\w*|overwhelm\w*|bad|awful|terrible|rough|hard|struggl\w*|help|triste|fatigu\w*|épuis\w*|anxi\w*|peur|seul\w*|mal|pleur\w*|fâch\w*|colère|panique|déprim\w*|dépass\w*|difficile|aide)\b/i

export function turnShape(message: string): TurnShape {
  const m = message.trim()
  if (!m || words(m) > 12) return 'full'
  if (WEIGHT_RE.test(m)) return 'full'
  return LIGHT_RE.test(m) ? 'light' : 'full'
}

/**
 * Which routes a chat turn draws its provider chain from, in order.
 * A light turn tries `mira_chat_light` first (the cheapest rung lives
 * there), then falls back to `mira_chat`. A crisis turn is never light
 * and never touches the light route — the caller passes `crisis` and
 * the answer is always `['mira_chat']`.
 */
export function turnRoutes(crisis: boolean, message: string): { shape: TurnShape; routes: string[] } {
  const shape = crisis ? 'full' : turnShape(message)
  return { shape, routes: shape === 'light' ? ['mira_chat_light', 'mira_chat'] : ['mira_chat'] }
}

/** Added to the system prompt every chat turn — grounding first. */
export function turnNote(shape: TurnShape): string {
  const base =
    'THIS TURN — answer the member’s latest message, in their words. The record is background: bring it in only if this message connects to it. Never attribute a feeling, event, or "sharing so much" they did not say.'
  if (shape === 'full') return base
  return `${base}\nThe latest message is light (a greeting, thanks, or small talk). Reply in kind in one to three short sentences — greet back, and at most one easy, open question. No techniques, no lists, no record summary, no assumptions about how they feel.`
}

const ASSUMES_RE =
  /\b(?:sounds like you(?:'|’)re (?:going through|dealing with|struggling|feeling)|you(?:'|’)re sharing so much|going through a (?:really )?(?:tough|hard|difficult) time|under (?:such|so much) pressure|it(?:'|’)s (?:completely )?normal to feel)\b|\b(?:on dirait que tu (?:traverses|vis)|tu traverses une (?:période|passe) difficile)\b/i
const STRUCTURE_RE = /(?:^|\n)\s*(?:#{1,6}\s|\d+[.)]\s|[-*•]\s)|\*\*[^*]+\*\*/

export interface ShapeResult {
  text: string
  action: 'pass' | 'reshaped'
  reasons: string[]
}

export function shapeGuard(reply: string, opts: { lang: Lang; shape: TurnShape; message: string }): ShapeResult {
  if (opts.shape !== 'light') return { text: reply, action: 'pass', reasons: [] }
  const reasons: string[] = []
  if (words(reply) > 70) reasons.push('too_long')
  if (STRUCTURE_RE.test(reply)) reasons.push('structured')
  if (ASSUMES_RE.test(reply)) reasons.push('assumed_feeling')
  if (!reasons.length) return { text: reply, action: 'pass', reasons }
  return { text: lightReply(opts.lang, opts.message), action: 'reshaped', reasons }
}

/** A short, warm reply in kind — what a light turn should have got. */
export function lightReply(lang: Lang, message: string): string {
  const m = message.toLowerCase()
  const thanks = /\b(?:thanks|thank you|thx|ty|merci)\b/.test(m)
  const bye = /\b(?:bye|see you|good ?night|bonne nuit|à plus)\b/.test(m)
  const asked = /how are you|how're you|how's it going|hows it going|how are things|what'?s up|ça va|ca va|comment (?:ça va|vas|allez)/.test(m)
  if (lang === 'fr') {
    if (thanks) return 'Avec plaisir. Je suis là quand tu veux en parler.'
    if (bye) return 'Prends soin de toi. Je serai là la prochaine fois.'
    if (asked) return 'Merci de demander — je suis là, prête à écouter. Et toi, comment se passe ta journée ?'
    return 'Salut — contente que tu sois passé·e. Comment se passe ta journée ?'
  }
  if (thanks) return 'You’re welcome. I’m here whenever you want to talk.'
  if (bye) return 'Take care of yourself. I’ll be here next time.'
  if (asked) return 'Thanks for asking — I’m here and ready to listen. How’s today going for you?'
  return 'Hi — glad you stopped by. How’s today going?'
}
