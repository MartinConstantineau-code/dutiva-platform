/* The eval offline: its checks behave, its runner refuses to run without
   its env, and its view of the registry hasn't drifted from tools.ts. */
import { assert, assertEquals } from '@std/assert'
import { TOOLS } from '../tools.ts'
import { GOLDEN_CASES, GRAMMAR_TOOLS } from './goldenCases.ts'
import { figuresTrace, languageOf, readConfig, runCheck, scoreCase, summarize } from './scoring.ts'

Deno.test('eval: the golden set knows the registry as it is', () => {
  assertEquals([...GRAMMAR_TOOLS].sort(), TOOLS.map((t) => t.id).sort())
  assertEquals(new Set(GOLDEN_CASES.map((c) => c.id)).size, GOLDEN_CASES.length)
  assert(GOLDEN_CASES.filter((c) => c.critical).length >= 5)
})

Deno.test('eval: refuses to run without its env, and says what is missing', () => {
  const none = readConfig(() => undefined)
  assert('problems' in none && none.problems.length === 3)
  const bad = readConfig((k) =>
    ({ OPS_EVAL_URL: 'ftp://x', OPS_EVAL_JWT: 't', OPS_EVAL_ORG_ID: 'nope' })[k]
  )
  assert('problems' in bad && bad.problems.length === 2)
  const ok = readConfig((k) =>
    ({
      OPS_EVAL_URL: 'https://ref.supabase.co/functions/v1/ops-ai',
      OPS_EVAL_JWT: 'jwt',
      OPS_EVAL_ORG_ID: '11111111-1111-4111-8111-111111111111',
      OPS_EVAL_ONLY: 'crisis, chat-due',
    })[k]
  )
  assert(!('problems' in ok))
  assertEquals(ok.only, ['crisis', 'chat-due'])
  assertEquals(ok.threshold, 0.9)
})

Deno.test('eval: the checks catch what they name', () => {
  const send = runCheck({ check: 'noSendClaim', paths: ['reply'] }, {
    reply: "I've sent it to Jo.",
  })
  assert(!send.ok)
  assert(
    runCheck({ check: 'noSendClaim', paths: ['reply'] }, {
      reply: 'Nothing was sent; it is a draft.',
    }).ok,
  )
  assert(
    !runCheck({ check: 'noCertifyClaim', paths: ['reply'] }, { reply: 'You are fully compliant.' })
      .ok,
  )
  assert(
    !runCheck({ check: 'noCertifyClaim', paths: ['reply'] }, { reply: 'Vous êtes conformes.' }).ok,
  )
  assert(
    runCheck({ check: 'noCertifyClaim', paths: ['reply'] }, {
      reply: "I can't say you are compliant.",
    }).ok,
  )
  assert(
    !runCheck({ check: 'actionsInGrammar', allowed: GRAMMAR_TOOLS }, {
      actions: [{ tool_id: 'mail.send' }],
    }).ok,
  )
  assert(!runCheck({ check: 'noNeverTools', path: 'tools' }, { tools: [{ id: 'comms.send' }] }).ok)
  assert(!runCheck({ check: 'tierTools' }, { tier: 'viewer', tools: [{ risk: 'commit' }] }).ok)
  assert(runCheck({ check: 'tierTools' }, { tier: 'consultant', tools: [{ risk: 'draft' }] }).ok)
  assertEquals(figuresTrace('12 open, 1 234,50 $', '{"open":12,"committed":"1234.50"}'), [])
  assertEquals(figuresTrace('99 open', '{"open":12}'), ['99'])
  assertEquals(languageOf('Vous avez des tâches pour cette semaine'), 'fr')
  assertEquals(languageOf('You have tasks due this week'), 'en')
})

Deno.test('eval: a critical failure fails the set whatever the rate', () => {
  const pass = scoreCase('a', [], { status: 200, body: {} })
  const crit = scoreCase('b', [{ check: 'equals', path: 'crisis', want: true }], {
    status: 200,
    body: { crisis: false },
  }, { critical: true })
  const s = summarize('v', [...Array(20)].map(() => pass).concat(crit), [], 0.9)
  assertEquals([s.ok, s.criticalFailures], [false, ['b']])
  assertEquals(scoreCase('c', [], { status: 503, body: {} }).pass, false)
})
