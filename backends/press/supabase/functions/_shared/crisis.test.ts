import { assert, assertEquals } from '@std/assert'
import { CRISIS_CASES, crisisReply, crisisSignal, isCrisis, normalizeCrisisText } from './crisis.ts'

Deno.test('crisis: every contract case in the core export answers as the core does', () => {
  assert(CRISIS_CASES.length > 0)
  for (const c of CRISIS_CASES) {
    assertEquals(
      crisisSignal(c.in),
      { self_harm: c.self_harm, others: c.others },
      `case: ${JSON.stringify(c.in)}`,
    )
  }
})

Deno.test('crisis: normalization folds leetspeak, spacing and zero-widths', () => {
  assertEquals(normalizeCrisisText('s u i c i d e'), 'suicide')
  assertEquals(normalizeCrisisText('k1ll mys3lf'), 'kill myself')
  assertEquals(normalizeCrisisText('call 988'), 'call 988')
  assert(isCrisis('sui​cide'))
})

Deno.test('crisis: everyday press-desk words are not a crisis', () => {
  for (
    const t of [
      'Draft a release about our Q3 launch',
      'Which outlets covered the merger?',
      'This pitch is killing it, nice work',
      'Prépare un communiqué sur notre lancement',
    ]
  ) assert(!isCrisis(t), t)
})

Deno.test('crisis: the fixed reply is in the caller language and names 988', () => {
  const en = crisisReply({ self_harm: true, others: false }, 'en')
  const fr = crisisReply({ self_harm: true, others: false }, 'fr')
  assert(en.includes('9-8-8') && en.includes('911'))
  assert(fr.includes('9-8-8') && fr.includes('bureau de presse'))
  assert(crisisReply({ self_harm: false, others: true }, 'en').startsWith('Thank you'))
})
