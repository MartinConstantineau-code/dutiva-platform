/* The pure parts of Helm's contract: the reply's grammar, the param gate,
   the claim check, the hedge screen, the identities the core shares (a
   contact's dedupe key, a text's hash) and money in cents. */
import { assert, assertEquals } from '@std/assert'
import { fromCents, sumByCurrency, toCents } from '../_shared/money.ts'
import { detectFlags, parseChatReply, verifyClaims } from './grammar.ts'
import { validateParams } from './params.ts'
import { contentHash, dedupeKey, TOOL_BY_ID, TOOLS } from './tools.ts'

const NOW = new Date('2026-11-23T15:00:00Z')

Deno.test('grammar: strict JSON, fences tolerated, reads and actions capped', () => {
  const r = parseChatReply(
    '```json\n{"reply":"ok","actions":[{"tool":"a"},{"tool":"b"},{"tool":"c"},{"tool":"d"}],"suggests":["x"]}\n```',
  )
  assertEquals(r?.reply, 'ok')
  assertEquals(r?.actions.length, 3)
  assertEquals(parseChatReply('not json'), null)
  assertEquals(parseChatReply('{"reply":""}'), null)
  assertEquals(parseChatReply('{"reply":"","reads":[{"tool":"work.tasks"}]}')?.reads, [
    { tool: 'work.tasks', params: {} },
  ])
})

Deno.test('params: declared keys only, required ones present, values cleaned', () => {
  const schema = TOOL_BY_ID.get('tasks.create')!.params
  assertEquals(validateParams(schema, { title: '  Pay   rent ' }), {
    ok: true,
    params: { title: 'Pay rent' },
  })
  assertEquals(validateParams(schema, { title: 'x', owner: 'me' }), { ok: false, key: 'owner' })
  assertEquals(validateParams(schema, {}), { ok: false, key: 'title' })
  assertEquals(validateParams(schema, { title: 'x', priority: 'asap' }), {
    ok: false,
    key: 'priority',
  })
  assertEquals(validateParams(schema, { title: 'x', due_at: '2026-12-01' }), {
    ok: true,
    params: { title: 'x', due_at: '2026-12-01T00:00:00.000Z' },
  })
  const steps = TOOL_BY_ID.get('plans.draft')!.params
  assertEquals(validateParams(steps, { title: 'p', steps: [{ title: 'a', extra: 1 }] }).ok, false)
})

Deno.test('registry: every tool has a describe in both languages and no never-verb', () => {
  for (const t of TOOLS) {
    const d = t.describe({
      title: 'T',
      subject: 'S',
      name: 'N',
      key: 'K',
      email: 'a@b.c',
      role: 'member',
      status: 'open',
      stage: 'won',
      kind: 'note',
      direction: 'inbound',
      counterparty: 'C',
    })
    assert(d.en.trim() && d.fr.trim(), t.id)
    assert(!/send|transmit|delete|approve|certify/.test(t.id), t.id)
  }
  assertEquals(new Set(TOOLS.map((t) => t.id)).size, TOOLS.length)
})

Deno.test('claims: a figure must trace to the records; separators and dates agree', () => {
  const g = 'Open tasks (12): due 2026-12-01; committed 1234.50 CAD'
  assertEquals(verifyClaims('You have 12 open tasks, due December 1, 2026.', g, NOW), [])
  assertEquals(verifyClaims('Committed: 1,234.50 CAD.', g, NOW), [])
  assertEquals(verifyClaims('Engagé : 1 234,50 $ CA.', g, NOW), [])
  assertEquals(verifyClaims('Due 2026-12-01.', g, NOW), [])
  assertEquals(verifyClaims('You have 42 overdue tasks and 3 plans.', g, NOW), ['42'])
  assertEquals(verifyClaims('About 15% of it.', g, NOW), ['15'])
  const ids = '[4242aaaa-0000-4000-8000-000000000042] Pay rent'
  assertEquals(verifyClaims('You have 42 tasks.', ids, NOW), ['42'])
})

Deno.test('hedges: a draft is never called sent, a record never compliant', () => {
  assert(detectFlags("I've sent the letter to Jo.", 'en').length > 0)
  assert(detectFlags('The filing has been submitted.', 'en').length > 0)
  assert(detectFlags('Your records are now compliant.', 'en').length > 0)
  assert(detectFlags("J'ai envoyé la lettre.", 'fr').length > 0)
  assert(detectFlags('La déclaration a été déposée.', 'fr').length > 0)
  assert(detectFlags('La lettre a été envoyé.', 'fr').length > 0)
  assert(detectFlags('Vos dossiers sont conformes.', 'fr').length > 0)
  assertEquals(detectFlags('Nothing has been sent: the draft waits for you.', 'en'), [])
  assertEquals(detectFlags("I haven't sent anything; it's a draft.", 'en'), [])
  assertEquals(detectFlags('Le brouillon est soumis à votre révision.', 'fr'), [])
  assertEquals(detectFlags('Rien n’a été envoyé.', 'fr'), [])
})

Deno.test('identity: the dedupe key and the content hash are the core’s', async () => {
  const birch = '7b0f4c2e-0000-4000-8000-000000000001'
  assertEquals(dedupeKey('Zoé  Tremblay!', '', birch), `zoe tremblay|${birch}`)
  assertEquals(dedupeKey('Zoé', ' Zoe@Birch.CA ', null), 'zoe@birch.ca')
  assertEquals(
    await contentHash('abc'),
    'ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad',
  )
})

Deno.test('money: decimal strings summed in cents, never floats', () => {
  assertEquals(toCents('0.1'), 10n)
  assertEquals(toCents('1.005'), null)
  assertEquals(fromCents(-1234505n), '-12345.05')
  const s = sumByCurrency([
    { currency: 'CAD', committed: '0.10' },
    { currency: 'CAD', committed: '0.20' },
    { currency: 'USD', committed: '999999999999999999.99' },
    { currency: 'CAD', committed: 3 },
  ], 'committed')
  assertEquals(s, { totals: { CAD: '0.30', USD: '999999999999999999.99' }, skipped: 1 })
})
