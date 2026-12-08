import { assert, assertEquals } from '@std/assert'
import {
  CRISIS_CASES,
  CRISIS_WINDOW,
  crisisReply,
  crisisSignal,
  isCrisis,
  normalizeCrisisText,
  threadCrisis,
} from './crisis.ts'

const EXPORT_SHA256 = 'd3b27264ff2e14b5e20dd87b1d36c429b5ef3c73b542e9b01b31dcd305a1ee93'

Deno.test('crisis: crisis.json is the platform core export, byte for byte', async () => {
  const bytes = await Deno.readFile(new URL('./crisis.json', import.meta.url))
  const digest = new Uint8Array(await crypto.subtle.digest('SHA-256', bytes))
  const hex = [...digest].map((b) => b.toString(16).padStart(2, '0')).join('')
  assertEquals(hex, EXPORT_SHA256)
})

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
  assert(isCrisis(crisisSignal('sui​cide')))
})

Deno.test('crisis: the thread form reads the last window of texts, no further', () => {
  assertEquals(CRISIS_WINDOW, 4)
  assert(isCrisis(threadCrisis(['I want to die', 'ok', 'what is due this week?'])))
  const old = ['I want to die', 'a', 'b', 'c', 'what is due this week?']
  assert(!isCrisis(threadCrisis(old)))
})

Deno.test('crisis: everyday operations words are not a crisis', () => {
  for (
    const t of [
      'Kill the stale tasks from last quarter',
      'Which filings are due before year end?',
      'This deal is dead, mark it passed',
      'Exécute le plan de clôture du mois',
      'We need to shoot the quarterly update over to the board',
    ]
  ) assert(!isCrisis(crisisSignal(t)), t)
})

Deno.test('crisis: the fixed reply is in the caller language and names 988 and 911', () => {
  const en = crisisReply({ self_harm: true, others: false }, 'en')
  const fr = crisisReply({ self_harm: true, others: false }, 'fr')
  assert(en.includes('9-8-8') && en.includes('911'))
  assert(fr.includes('9-8-8') && fr.includes('911') && fr.includes('organisation'))
  const others = crisisReply({ self_harm: false, others: true }, 'en')
  assert(others.includes('call 911'))
})
