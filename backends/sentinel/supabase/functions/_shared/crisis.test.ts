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

Deno.test('crisis: everyday security words are not a crisis', () => {
  for (
    const t of [
      'Kill the process listening on port 23',
      'Which findings are critical on maple.ca?',
      'This exploit is killing our patch window',
      'Explique ce constat sur le certificat',
    ]
  ) assert(!isCrisis(t), t)
})

Deno.test('crisis: the fixed reply is in the caller language and names 988', () => {
  const en = crisisReply({ self_harm: true, others: false }, 'en')
  const fr = crisisReply({ self_harm: true, others: false }, 'fr')
  assert(en.includes('9-8-8') && en.includes('911'))
  assert(fr.includes('9-8-8') && fr.includes('outil de sécurité'))
  assert(crisisReply({ self_harm: false, others: true }, 'en').startsWith('Thank you'))
})
