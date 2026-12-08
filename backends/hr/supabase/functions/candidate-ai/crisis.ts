/**
 * Claire's crisis turn (dutiva-platform ADR-0022, decision 8): a turn
 * whose words, or the candidate's last few turns in the thread, carry a
 * crisis signal never reaches a model. It gets HR's fixed reply with
 * 988 (911 when someone else is in danger), the same words the core
 * gives on every place (`hr_advisor.rs`, `HR_CRISIS_*`), and it is
 * checked before the daily rail, so a person who has used up the day's
 * calls still gets it.
 *
 * Pure — the caller reads the thread and writes the turn.
 */
import { CRISIS_WINDOW, detectCrisis } from '../_shared/crisis.ts'

export const CLAIRE_CRISIS_REPLY_EN =
  'It sounds like this is a very hard moment. I am software and cannot help with this, but people can, right now: in Canada, call or text 988, the Suicide Crisis Helpline, any time.'
export const CLAIRE_CRISIS_REPLY_FR =
  'On dirait que ce moment est très difficile. Je suis un logiciel et je ne peux pas vous aider avec cela, mais des personnes le peuvent, dès maintenant : au Canada, appelez ou textez le 988, la Ligne d’aide en cas de crise de suicide, en tout temps.'
export const CLAIRE_CRISIS_OTHERS_EN =
  'If someone is in danger right now, call 911. For support, in Canada you can call or text 988 any time.'
export const CLAIRE_CRISIS_OTHERS_FR =
  'Si quelqu’un est en danger en ce moment, appelez le 911. Pour du soutien, au Canada, vous pouvez appeler ou texter le 988 en tout temps.'

export interface CrisisTurn {
  /** The fixed reply, in the candidate's language. */
  reply: string
  /** Someone else is in danger, and the candidate is not. */
  others: boolean
}

/**
 * The fixed reply when this turn is a crisis turn, else `null`.
 *
 * @param message   the candidate's words this turn
 * @param earlier   the candidate's own earlier turns in the thread,
 *                  newest first (their words only, never Claire's)
 * @param lang      the reply's language
 */
export function claireCrisis(
  message: string,
  earlier: readonly string[],
  lang: 'en' | 'fr',
): CrisisTurn | null {
  const texts = [message, ...earlier.slice(0, Math.max(0, CRISIS_WINDOW - 1))]
  let self = false
  let others = false
  for (const t of texts) {
    const s = detectCrisis(t)
    self ||= s.self
    others ||= s.others
  }
  if (!self && !others) return null
  const onlyOthers = others && !self
  const reply = onlyOthers
    ? lang === 'fr'
      ? CLAIRE_CRISIS_OTHERS_FR
      : CLAIRE_CRISIS_OTHERS_EN
    : lang === 'fr'
      ? CLAIRE_CRISIS_REPLY_FR
      : CLAIRE_CRISIS_REPLY_EN
  return { reply, others: onlyOthers }
}
