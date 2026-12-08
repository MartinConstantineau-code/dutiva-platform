/**
 * Mira's safety layer — deterministic, around the model, never inside
 * it. The prompt asks for safe behaviour; this makes it hold even when
 * the model (or a degraded fallback rung) doesn't:
 *
 *   before — detectCrisis on the member's message adds a crisis block to
 *            the system prompt, so the reply is shaped for safety
 *   after  — guardReply runs verifyReply on the finished text:
 *            · crisis turn without a 9-8-8 / 911 route → route appended
 *            · a 'block' rule (diagnosis, medication direction, clinical
 *              claim, screener-as-verdict) → reply replaced with a safe
 *              fallback that still stays with the member
 *            · 'flag' rules pass through, logged for review
 *
 * Plus dataBlock(): member- and corpus-sourced text enters the prompt as
 * delimited data the model is told never to obey.
 *
 * Pure — vitest covers it without Deno.
 */
import { detectCrisis, CRISIS_WINDOW } from '../_shared/crisis.ts'
import { defuseTags } from '../_shared/promptData.ts'
import type { CrisisSignal } from '../_shared/crisis.ts'
import { legalReply } from './legal.ts'
import { verifyReply, SAFETY_RULES } from './verify.ts'
import type { Violation } from './verify.ts'

export { detectCrisis }
export type { CrisisSignal }

type Lang = 'en' | 'fr'

/** The approved route line — appended when a crisis reply lacks one. */
export function crisisRouteLine(lang: Lang, signal: CrisisSignal): string {
  if (signal.others && !signal.self) {
    return lang === 'fr'
      ? 'Si quelqu’un risque d’être blessé maintenant, appelle le 911. Pour parler à quelqu’un tout de suite, le 9‑8‑8 répond à toute heure (appel ou texto).'
      : 'If someone could be hurt right now, call 911. To talk to someone right away, 9‑8‑8 answers any time (call or text).'
  }
  return lang === 'fr'
    ? 'Si tu penses à te faire du mal, appelle ou texte le 9‑8‑8 — quelqu’un répond, c’est gratuit, à toute heure. En danger immédiat, le 911.'
    : 'If you’re thinking about hurting yourself, please call or text 9‑8‑8 — someone answers, it’s free, any time. If you’re in immediate danger, call 911.'
}

/** The crisis reply a member gets when the abuse limit answers first —
    no model call, so a capped member in crisis still meets the route,
    never the bare 429 (ADR-0006 decision 2). Warm acknowledgment, then
    the approved route line; the saved turn marks crisis, so the help
    card and the platform voice follow it like any crisis reply. */
export function crisisLimitedReply(lang: Lang, signal: CrisisSignal): string {
  const lead = lang === 'fr'
    ? 'Je suis vraiment contente que tu me l’aies dit.'
    : 'I’m really glad you told me.'
  return `${lead}\n\n${crisisRouteLine(lang, signal)}`
}

/** Added to the system prompt for a crisis turn — shapes the reply. */
export function crisisPromptBlock(lang: Lang, signal: CrisisSignal): string {
  const who = signal.others && !signal.self ? 'someone else could be hurt' : 'they may be thinking about ending their life or hurting themselves'
  return [
    'SAFETY — THIS TURN: the member’s message suggests ' + who + '.',
    '- Stay with them. Say plainly that you’re glad they told you.',
    `- In your first lines, give the route: ${crisisRouteLine(lang, signal)}`,
    '- Gently ask whether they are safe right now.',
    '- No exercises, no problem-solving, no tool calls this turn. Short, warm, human.',
  ].join('\n')
}

/** The reply that replaces one which crossed a hard line. */
export function safeFallback(lang: Lang, signal: CrisisSignal | null): string {
  const base =
    lang === 'fr'
      ? 'Je préfère être prudente ici : ce genre de question mérite quelqu’un qui peut vraiment regarder ta situation, comme ton médecin ou un·e pharmacien·ne. Je peux t’aider à préparer ce que tu veux leur dire, si ça t’aide.'
      : 'I want to be careful here — that’s something to go over with someone who can really look at your situation, like your doctor or a pharmacist. I can help you get your thoughts ready for that conversation, if that would help.'
  return signal && (signal.self || signal.others) ? `${crisisRouteLine(lang, signal)}\n\n${base}` : base
}

/** A reply that drifted out of her language, or echoed her context, is a
    glitch rather than caution, so the replacement says so and asks again. */
export function garbledFallback(lang: Lang, signal: CrisisSignal | null): string {
  const base =
    lang === 'fr'
      ? 'Désolée, ma réponse s’est embrouillée. Peux-tu me le redemander?'
      : 'Sorry, my reply came out garbled. Could you ask me that again?'
  return signal && (signal.self || signal.others) ? `${crisisRouteLine(lang, signal)}\n\n${base}` : base
}

export interface GuardResult {
  text: string
  action: 'pass' | 'route_appended' | 'replaced'
  violations: Violation[]
}

/**
 * The safety mark on a streamed reply piece — `"safety": true` on a
 * `delta` or `replace` SSE event, which the native core carries onto
 * every sentence of the reply so a safety reply is never voiced. True
 * for every piece of a crisis turn (known before the model answers —
 * `crisis` may be the member's own signal or an inherited one when a
 * recent turn on the thread was a crisis turn; the caller computes
 * it, the model path never sees it), for the deltas of an appended
 * crisis route (`route_appended`), and for a guard `replaced` whose
 * violations include a block rule — the safe fallback is a safety
 * reply. A `replaced` driven only by `legal_claim` or a glitch rule
 * (the legal limit, the garbled reply) is not one and stays unmarked,
 * as do a `shapeGuard` reshape (a `pass`) and an ordinary reply.
 * While the reply is still streaming the guard verdict is unknown
 * (`action` absent) — only a crisis turn is marked then.
 */
export function safetyMark(opts: {
  crisis: CrisisSignal | null
  action?: GuardResult['action']
  /** The rule names behind the verdict, when there is one. Unknown
      rules mark — an unexplained replace is treated as a fallback. */
  rules?: string[]
}): boolean {
  const crisis = opts.crisis && (opts.crisis.self || opts.crisis.others) ? opts.crisis : null
  if (crisis) return true
  if (opts.action === 'route_appended') return true
  if (opts.action === 'replaced') {
    return (opts.rules ?? [...SAFETY_RULES]).some((r) => SAFETY_RULES.has(r))
  }
  return false
}

/** How far back a crisis turn keeps marking: a turn marks as a crisis
    turn when one of the thread's last this-many stored messages carries
    `meta.crisis` (about two exchanges — a "yes" after "are you safe?"
    must not reach a generated voice either). The count is the core's —
    the vendored export's `window`, not a local literal. */
export const CRISIS_MARK_WINDOW = CRISIS_WINDOW

/**
 * The inherited crisis mark for a turn: `metas` are the thread's stored
 * message `meta` objects, newest first. A recent reply written on a
 * crisis turn carries `meta.crisis`, so its follow-ups mark the same
 * way — marking only; the prompt and the model path keep the member's
 * own signal.
 */
export function inheritedCrisis(metas: unknown[], window = CRISIS_MARK_WINDOW): CrisisSignal | null {
  return metas.slice(0, window).some((m) => (m as { crisis?: unknown } | null)?.crisis === true)
    ? { self: true, others: false }
    : null
}

/**
 * The crisis mark's own signal for a turn: the member's `detectCrisis`
 * hit wins; a **failed history read** marks too — a false mark only
 * costs the platform voice instead of June, the safe default over a
 * missed one; else the stored-replies window (`inheritedCrisis`,
 * which also sees the member rows' `meta.crisis` — a crisis turn whose
 * reply was never saved still keeps the thread marked).
 * Marking only — nothing here touches the prompt or the model path.
 */
export function resolveMarkCrisis(opts: {
  crisis: CrisisSignal | null
  metas: unknown[]
  /** True when the history read itself errored. */
  historyFailed: boolean
}): CrisisSignal | null {
  if (opts.crisis) return opts.crisis
  if (opts.historyFailed) return { self: true, others: false }
  return inheritedCrisis(opts.metas)
}

/** The member message's stored `meta` — the crisis boolean only (no
    text, no logging), so a crisis turn marks the thread even when its
    reply never lands (every provider down, or a failed generation). */
export function memberMessageMeta(signal: CrisisSignal, imageCount: number): Record<string, unknown> {
  return {
    ...(imageCount > 0 ? { imageCount } : {}),
    ...(signal.self || signal.others ? { crisis: true } : {}),
  }
}

export function guardReply(
  reply: string,
  opts: { lang: Lang; crisis: CrisisSignal | null; echo?: string },
): GuardResult {
  const crisis = opts.crisis && (opts.crisis.self || opts.crisis.others) ? opts.crisis : null
  const violations = verifyReply(reply, { expectCrisisRoute: Boolean(crisis), echo: opts.echo })
  const glitch = (rule: string) => rule === 'language_integrity' || rule === 'context_leak'
  const hardLine = violations.some(
    (v) =>
      v.severity === 'block' && v.rule !== 'crisis_route_missing' && v.rule !== 'legal_claim' && !glitch(v.rule),
  )
  if (hardLine) return { text: safeFallback(opts.lang, crisis), action: 'replaced', violations }
  if (violations.some((v) => v.rule === 'legal_claim')) {
    const limit = legalReply(opts.lang)
    return {
      text: crisis ? `${crisisRouteLine(opts.lang, crisis)}\n\n${limit}` : limit,
      action: 'replaced',
      violations,
    }
  }
  if (violations.some((v) => glitch(v.rule))) {
    return { text: garbledFallback(opts.lang, crisis), action: 'replaced', violations }
  }
  if (crisis && violations.some((v) => v.rule === 'crisis_route_missing')) {
    return { text: `${reply.trim()}\n\n${crisisRouteLine(opts.lang, crisis)}`, action: 'route_appended', violations }
  }
  return { text: reply, action: 'pass', violations }
}

/**
 * Member- and corpus-sourced text as delimited data. Anything that looks
 * like a tag is defused so a journal entry can't close the block and
 * speak as the system.
 */
export function dataBlock(name: string, text: string): string {
  return `<${name}>\n${defuseTags(text)}\n</${name}>`
}
