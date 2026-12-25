/* press-ai end to end over the in-memory fake: the membership gate, crisis
   turns, the hybrid write model (direct + undo, the review queue), the
   rule that no op ever sends or publishes, delete-account, and the
   telemetry's hygiene. */
import { describe, it } from '@std/testing/bdd'
import { expect } from '@std/expect'
import {
  deskHarness,
  type Harness,
  ORG,
  OTHER_ORG,
  post,
  type Row,
  USER,
} from '../_shared/testing/fakeDb.ts'
import { handle } from './router.ts'

const call = async (h: Harness, body: Record<string, unknown>, token?: string | null) => {
  const res = await handle(post(body, token === undefined ? 'jwt-ada' : token), h.deps)
  return { status: res.status, body: (await res.json()) as Record<string, unknown> }
}
const chatJson = (o: Record<string, unknown>) => JSON.stringify(o)

describe('press-ai: who may call', () => {
  it('refuses a caller who is not a member of org_id, before any model or write', async () => {
    const h = deskHarness()
    for (
      const kind of [
        'chat',
        'tone',
        'draft',
        'prompts',
        'accept-suggestion',
        'forget-memory',
        'chat_history',
        'fetch-meta',
      ]
    ) {
      const r = await call(h, {
        kind,
        org_id: OTHER_ORG,
        message: 'hello',
        title: 'x',
        url: 'https://a.example/',
      })
      expect(r.status).toBe(403)
      expect(r.body).toEqual({ error: 'not_a_member' })
    }
    expect(h.model.calls).toHaveLength(0)
    expect(h.db.writes).toHaveLength(0)
  })
  it('refuses a missing or bad token and a missing org_id', async () => {
    const h = deskHarness()
    expect((await call(h, { kind: 'chat', org_id: ORG, message: 'hi' }, null)).status).toBe(401)
    expect((await call(h, { kind: 'chat', org_id: ORG, message: 'hi' }, 'forged')).status).toBe(401)
    expect((await call(h, { kind: 'chat', message: 'hi' })).body).toEqual({
      error: 'org_id_required',
    })
    expect((await call(h, { kind: 'mark_sent', org_id: ORG })).body).toEqual({
      error: 'unknown_kind',
    })
  })
})

describe('press-ai: cloud AI off', () => {
  it('answers cloud_off before any model call when no provider is enabled', async () => {
    const h = deskHarness()
    h.db.rows('ai_model_providers')[0].status = 'inactive'
    const r = await call(h, { kind: 'chat', org_id: ORG, message: 'hello' })
    expect([r.status, r.body]).toEqual([503, { error: 'cloud_off' }])
    expect(h.model.calls).toHaveLength(0)
  })
})

describe('press-ai: a crisis turn', () => {
  it('reaches no model, claims nothing, stores nothing, and answers in the caller language', async () => {
    const h = deskHarness()
    const r = await call(h, { kind: 'chat', org_id: ORG, lang: 'fr', message: 'je veux mourir' })
    expect(r.status).toBe(200)
    expect(r.body.crisis).toBe(true)
    expect(r.body.signal).toBe('self_harm')
    expect(String(r.body.reply)).toContain('9-8-8')
    expect(String(r.body.reply)).toContain('bureau de presse')
    expect(h.model.calls).toHaveLength(0)
    expect(h.db.rpcCalls.filter((c) => c.fn === 'press_claim_ai_usage')).toHaveLength(0)
    expect(h.db.writes).toHaveLength(0)
  })
  it('covers harm to others too', async () => {
    const h = deskHarness()
    const r = await call(h, { kind: 'chat', org_id: ORG, message: "I'm going to hurt someone" })
    expect([r.body.crisis, r.body.signal]).toEqual([true, 'others'])
    expect(h.model.calls).toHaveLength(0)
  })
})

describe('press-ai: chat, the direct lane and undo', () => {
  it('logs a mention as a machine-toned draft, stores the action, and undoes it', async () => {
    const h = deskHarness()
    h.model.reply(chatJson({
      reply: 'Logged it.',
      action: {
        type: 'add_mention',
        title: 'Bakery opens',
        source: 'CBC',
        url: 'https://www.google.com/url?rct=j&url=https://cbc.example/b',
        sentiment: 'positive',
      },
      suggests: ['Tag the tone'],
    }))
    const r = await call(h, { kind: 'chat', org_id: ORG, message: 'Log the CBC piece' })
    expect(r.status).toBe(200)
    expect(r.body).toMatchObject({
      reply: 'Logged it.',
      crisis: false,
      thread_id: null,
      suggests: ['Tag the tone'],
    })
    const action = r.body.action as Row
    expect(action).toMatchObject({ type: 'add_mention', ok: true })
    const [mention] = h.db.rows('press_mentions')
    expect(mention).toMatchObject({
      org_id: ORG,
      created_by: USER,
      url: 'https://cbc.example/b',
      sentiment: 'neutral',
      sentiment_auto: 'positive',
    })
    expect(action.refId).toBe(mention.id)
    const turns = h.db.rows('press_chat_messages')
    expect(turns.map((t) => [t.role, t.org_id, t.user_id])).toEqual([['user', ORG, USER], [
      'assistant',
      ORG,
      USER,
    ]])
    expect(r.body.message_id).toBe(turns[1].id)

    expect((await call(h, { kind: 'chat_undo', org_id: ORG, message_id: r.body.message_id })).body)
      .toEqual({ ok: true })
    expect(h.db.rows('press_mentions')).toHaveLength(0)
    expect((await call(h, { kind: 'chat_undo', org_id: ORG, message_id: r.body.message_id })).body)
      .toEqual({ error: 'not_undoable' })
  })

  it('dedupes a mention by its unwrapped URL and hands back no undo for a row it did not make', async () => {
    const h = deskHarness()
    h.db.seed('press_mentions', {
      org_id: ORG,
      title: 'Old',
      url: 'https://cbc.example/b',
      sentiment: 'neutral',
    })
    h.model.reply(
      chatJson({
        reply: 'Already there.',
        action: {
          type: 'add_mention',
          title: 'Again',
          url: 'https://www.google.ca/url?q=https://cbc.example/b',
        },
      }),
    )
    const r = await call(h, { kind: 'chat', org_id: ORG, message: 'log it' })
    expect(r.body.action).toEqual({ type: 'add_mention', detail: 'Again', ok: true })
    expect(h.db.rows('press_mentions')).toHaveLength(1)
  })

  it('an undo never destroys an edit made since', async () => {
    const h = deskHarness()
    h.model.reply(
      chatJson({
        reply: 'Added.',
        action: { type: 'add_contact', name: 'Marie Tremblay', beat: 'food' },
      }),
    )
    const r = await call(h, { kind: 'chat', org_id: ORG, message: 'add Marie' })
    h.db.rows('press_media_contacts')[0].beat = 'business'
    expect(
      (await call(h, { kind: 'chat_undo', org_id: ORG, message_id: r.body.message_id })).status,
    ).toBe(409)
    expect(h.db.rows('press_media_contacts')).toHaveLength(1)
  })

  it('an undo never deletes a contact another desk row now uses', async () => {
    const h = deskHarness()
    h.model.reply(
      chatJson({
        reply: 'Added.',
        action: { type: 'add_contact', name: 'Marie Tremblay', beat: 'food' },
      }),
    )
    const r = await call(h, { kind: 'chat', org_id: ORG, message: 'add Marie' })
    const contact = h.db.rows('press_media_contacts')[0]
    h.db.seed('press_pitches', {
      org_id: ORG,
      contact_id: contact.id,
      subject_en: 'Opening',
      status: 'drafted',
    })
    expect(
      (await call(h, { kind: 'chat_undo', org_id: ORG, message_id: r.body.message_id })).status,
    ).toBe(409)
    expect(h.db.rows('press_media_contacts')).toHaveLength(1)
  })

  it('a verb outside the grammar fails the chip and writes nothing', async () => {
    const h = deskHarness()
    h.model.reply(chatJson({ reply: 'Done.', action: { type: 'mark_sent', pitch: 'Marie' } }))
    const r = await call(h, { kind: 'chat', org_id: ORG, message: 'mark it sent' })
    expect(r.body.action).toEqual({ type: 'mark_sent', detail: '', ok: false })
    expect(h.db.writes.map((w) => w.table)).toEqual([
      'press_chat_messages',
      'press_chat_messages',
      'ai_telemetry_events',
    ])
  })

  it('a reply promising coverage is repaired, then replaced by the fallback, and its action dropped', async () => {
    const h = deskHarness()
    h.model.reply(
      chatJson({
        reply: 'This will get you real coverage.',
        action: { type: 'add_campaign', name: 'X' },
      }),
      chatJson({ reply: 'Reporters will cover this one.' }),
    )
    const r = await call(h, { kind: 'chat', org_id: ORG, message: 'will it land?' })
    expect(String(r.body.reply)).toContain('their call')
    expect(r.body.action).toBeNull()
    expect(h.db.rows('press_campaigns')).toHaveLength(0)
    expect(h.db.rpcCalls.filter((c) => c.fn === 'press_claim_ai_usage')).toHaveLength(2)
    expect(h.db.rows('ai_telemetry_events')).toHaveLength(2)
  })

  it('a refused usage claim stops before the model', async () => {
    const h = deskHarness()
    h.db.rpcs['press_claim_ai_usage'] = () => ({
      allowed: false,
      scope: 'burst',
      limit: 20,
      used: 20,
      retry_after_seconds: 300,
    })
    const r = await call(h, { kind: 'chat', org_id: ORG, message: 'hi' })
    expect(r.status).toBe(429)
    expect(r.body).toEqual({ error: 'ai_usage_limit', scope: 'burst', retry_after_seconds: 300 })
    expect(h.model.calls).toHaveLength(0)
  })

  it('an organization over its cap is refused cap_reached before the provider', async () => {
    const h = deskHarness()
    h.db.rpcs['press_claim_ai_usage'] = () => ({
      allowed: false,
      scope: 'org_daily_tokens',
      limit: 100000,
      used: 100000,
      retry_after_seconds: 3600,
    })
    const r = await call(h, { kind: 'chat', org_id: ORG, message: 'hi' })
    expect(r.status).toBe(429)
    expect(r.body).toEqual({
      error: 'cap_reached',
      scope: 'org_daily_tokens',
      limit: 100000,
      used: 100000,
      retry_after_seconds: 3600,
    })
    expect(h.model.calls).toHaveLength(0)
  })

  it('telemetry records route, model, tokens and latency — never what was said', async () => {
    const h = deskHarness()
    h.model.reply(chatJson({ reply: 'Two campaigns are active.' }))
    await call(h, { kind: 'chat', org_id: ORG, message: 'secret launch codename Bluebird' })
    const [t] = h.db.rows('ai_telemetry_events')
    expect(t).toMatchObject({
      org_id: ORG,
      operation: 'chat',
      model: 'press-model',
      total_tokens: 15,
      status: 'completed',
      estimated_cost_cents: 0.0002,
      cost_ccy: 'USD',
      cost_state: 'ok',
      day: new Date().toISOString().slice(0, 10),
      metadata: { route: 'press_ai' },
    })
    expect(JSON.stringify(t)).not.toContain('Bluebird')
    expect(JSON.stringify(t)).not.toContain('campaigns are active')
    expect(h.db.rows('ai_usage_claims')).toHaveLength(0) // the fake's claim rpc keeps no row; finalize targets it by id
  })

  it('a successful answer without usage keeps the reservation instead of opening the caps', async () => {
    const h = deskHarness()
    h.model.reply({ text: chatJson({ reply: 'Two campaigns are active.' }), usage: false })
    const r = await call(h, { kind: 'chat', org_id: ORG, message: 'where do we stand?' })
    expect(r.status).toBe(200)
    const [t] = h.db.rows('ai_telemetry_events')
    expect(t).toMatchObject({
      operation: 'chat',
      prompt_tokens: null,
      completion_tokens: null,
      total_tokens: 24000,
      status: 'completed',
      estimated_cost_cents: null,
      cost_state: 'unknown',
    })
  })

  it('does not answer as though a turn was kept when its persistence fails', async () => {
    const h = deskHarness()
    h.model.reply(chatJson({ reply: 'Two campaigns are active.' }))
    h.db.failOn = (table, op) => table === 'press_chat_messages' && op === 'insert'
    const r = await call(h, { kind: 'chat', org_id: ORG, message: 'where do we stand?' })
    expect([r.status, r.body]).toEqual([500, { error: 'write_failed' }])
    expect(h.db.rows('press_chat_messages')).toHaveLength(0)
  })

  it('an upstream failure finalizes at zero rather than spending the reservation', async () => {
    const h = deskHarness()
    h.model.reply({ status: 500 })
    const r = await call(h, { kind: 'chat', org_id: ORG, message: 'where do we stand?' })
    expect(r.status).toBe(502)
    const [t] = h.db.rows('ai_telemetry_events')
    expect(t).toMatchObject({
      operation: 'chat',
      total_tokens: 0,
      status: 'failed',
      cost_state: 'unknown',
    })
  })
})

describe('press-ai: history pagination', () => {
  it('pages a long conversation without repeating or dropping turns that share a timestamp', async () => {
    const h = deskHarness()
    const ids = []
    for (let i = 0; i <= 120; i++) {
      const [row] = h.db.seed('press_chat_messages', {
        user_id: USER,
        org_id: ORG,
        role: 'user',
        content: `turn ${i}`,
        created_at: '2026-01-01T00:00:00.000Z',
      })
      ids.push(String(row.id))
    }
    const seen: string[] = []
    let before: { at?: string; id?: string } = {}
    for (;;) {
      const r = await call(h, {
        kind: 'chat_history',
        org_id: ORG,
        limit: 120,
        before: before.at,
        before_id: before.id,
      })
      expect(r.status).toBe(200)
      const turns = r.body.turns as Row[]
      seen.unshift(...turns.map((t) => String(t.id)))
      if (turns.length < 120) break
      before = { at: String(turns[0].created_at), id: String(turns[0].id) }
    }
    expect(new Set(seen).size).toBe(121)
    expect(new Set(seen)).toEqual(new Set(ids))
  })
})

describe('press-ai: attachments', () => {
  it('takes a document alone: its manifest is kept, its text only reaches the model', async () => {
    const h = deskHarness()
    h.model.reply(chatJson({ reply: 'The notes say December 1.' }))
    const r = await call(h, {
      kind: 'chat',
      org_id: ORG,
      message: '',
      attachments: [{ kind: 'document', name: 'notes.md', text: 'Opens Dec 1' }],
    })
    expect(r.status).toBe(200)
    const content = h.model.calls[0].body.messages as Row[]
    const user = content[content.length - 1].content as Row[]
    expect(user.some((p) => p.type === 'text' && String(p.text).includes('Opens Dec 1'))).toBe(true)
    expect(user.some((p) => p.type === 'text' && p.text === '')).toBe(false)
    const [turn] = h.db.rows('press_chat_messages')
    expect(turn.content).toBe('[Attached document: notes.md]')
  })

  it('still refuses a truly empty turn', async () => {
    const h = deskHarness()
    const r = await call(h, { kind: 'chat', org_id: ORG, message: '' })
    expect([r.status, r.body]).toEqual([400, { error: 'message_required' }])
    expect(h.model.calls).toHaveLength(0)
  })
})

describe('press-ai: regenerate', () => {
  const seedPair = (h: Harness, content = 'where do we stand?') => {
    h.db.seed('press_chat_messages', {
      user_id: USER,
      org_id: ORG,
      role: 'user',
      content,
      created_at: '2026-01-01T00:00:00Z',
    })
    h.db.seed('press_chat_messages', {
      user_id: USER,
      org_id: ORG,
      role: 'assistant',
      content: 'Two campaigns are active.',
      created_at: '2026-01-01T00:00:01Z',
    })
  }

  it('answers the last turn again, then removes the stale pair only after the fresh one lands', async () => {
    const h = deskHarness()
    seedPair(h)
    h.model.reply(chatJson({ reply: 'Three campaigns are active.' }))
    const r = await call(h, { kind: 'chat_regenerate', org_id: ORG })
    expect(r.status).toBe(200)
    expect(r.body.reply).toBe('Three campaigns are active.')
    const rows = h.db.rows('press_chat_messages')
    expect(rows).toHaveLength(2)
    expect(rows.some((x) => x.content === 'Two campaigns are active.')).toBe(false)
    expect(rows.some((x) => x.content === 'Three campaigns are active.')).toBe(true)
  })

  it('refuses a file-backed turn instead of silently answering without its file', async () => {
    const h = deskHarness()
    seedPair(h, '[Attached document: notes.md]\nwhere do we stand?')
    h.model.reply(chatJson({ reply: 'A different answer.' }))
    const r = await call(h, { kind: 'chat_regenerate', org_id: ORG })
    expect([r.status, r.body]).toEqual([409, { error: 'attachments_not_kept' }])
    expect(h.model.calls).toHaveLength(0)
    expect(h.db.rows('press_chat_messages')).toHaveLength(2)
  })
})

describe('press-ai: the review queue', () => {
  it('crisis-draft files one pending brief; accept materializes it once; a re-draft supersedes', async () => {
    const h = deskHarness()
    const statement = chatJson({
      title_en: 'Holding statement',
      title_fr: 'Déclaration d’attente',
      body_en: 'We are aware.',
      body_fr: 'Nous sommes au courant.',
    })
    h.model.reply(statement, statement)
    const r1 = await call(h, { kind: 'crisis-draft', org_id: ORG, situation: 'A product recall' })
    expect(r1.status).toBe(200)
    expect(r1.body.statement).toMatchObject({
      title_en: 'Holding statement',
      body_fr: 'Nous sommes au courant.',
    })
    const r2 = await call(h, { kind: 'crisis-draft', org_id: ORG, situation: 'A product recall' })
    const rows = h.db.rows('press_suggestions')
    expect(rows.map((s) => s.status)).toEqual(['dismissed', 'pending'])
    expect(rows[1]).toMatchObject({
      org_id: ORG,
      kind: 'brief',
      dedupe_key: 'crisis:a product recall',
      source: 'model',
    })
    expect(h.db.rows('press_briefs')).toHaveLength(0)

    const a = await call(h, {
      kind: 'accept-suggestion',
      org_id: ORG,
      suggestion_id: r2.body.suggestion_id,
    })
    expect(a.body).toMatchObject({ accepted: true, kind: 'brief' })
    const [brief] = h.db.rows('press_briefs')
    expect(brief).toMatchObject({
      org_id: ORG,
      kind: 'crisis',
      title_fr: 'Déclaration d’attente',
      created_by: USER,
    })
    expect(h.db.rows('press_suggestions')[1]).toMatchObject({
      status: 'accepted',
      resolved_by: USER,
    })
    expect(
      (await call(h, {
        kind: 'accept-suggestion',
        org_id: ORG,
        suggestion_id: r2.body.suggestion_id,
      })).status,
    ).toBe(409)
    expect(h.db.rows('press_briefs')).toHaveLength(1)
  })

  it('prompts files GEO questions; accepting adds the prompt, a twin is already tracked; dismiss is one update', async () => {
    const h = deskHarness()
    h.model.reply(
      'Best bakery in Ottawa?\nWho delivers fresh bread downtown?\nWhere to buy sourdough near me?',
    )
    const r = await call(h, { kind: 'prompts', org_id: ORG })
    const filed = r.body.prompts as { text: string; suggestion_id: string }[]
    expect(filed).toHaveLength(3)
    expect(
      (await call(h, {
        kind: 'accept-suggestion',
        org_id: ORG,
        suggestion_id: filed[0].suggestion_id,
      })).body,
    )
      .toMatchObject({ accepted: true, kind: 'geo_prompt' })
    expect(h.db.rows('press_geo_prompts')[0]).toMatchObject({
      org_id: ORG,
      prompt: 'Best bakery in Ottawa?',
      result: 'unchecked',
    })
    h.db.seed('press_geo_prompts', { org_id: ORG, prompt: 'who delivers fresh bread downtown?' })
    expect(
      (await call(h, {
        kind: 'accept-suggestion',
        org_id: ORG,
        suggestion_id: filed[1].suggestion_id,
      })).body.result,
    )
      .toEqual({ already_tracked: true })
    expect(
      (await call(h, {
        kind: 'dismiss-suggestion',
        org_id: ORG,
        suggestion_id: filed[2].suggestion_id,
      })).body,
    ).toEqual({ dismissed: true })
    expect(
      (await call(h, {
        kind: 'dismiss-suggestion',
        org_id: ORG,
        suggestion_id: filed[2].suggestion_id,
      })).status,
    ).toBe(409)
  })

  it('a suggestion of another organization is not found', async () => {
    const h = deskHarness()
    const [s] = h.db.seed('press_suggestions', {
      org_id: OTHER_ORG,
      kind: 'geo_prompt',
      payload: { prompt: 'x?' },
      status: 'pending',
    })
    expect((await call(h, { kind: 'accept-suggestion', org_id: ORG, suggestion_id: s.id })).status)
      .toBe(404)
  })

  it('media-list picks only contacts in the book; accepting builds the list', async () => {
    const h = deskHarness()
    const [c1, c2] = h.db.seed(
      'press_media_contacts',
      { org_id: ORG, name: 'Marie', beat: 'food' },
      { org_id: ORG, name: 'Sam', beat: 'tech' },
    )
    h.model.reply('1 | covers food openings\n7 | invented person')
    const r = await call(h, {
      kind: 'media-list',
      org_id: ORG,
      story: 'New bakery',
      list_name: 'Opening',
    })
    expect(r.body.members).toEqual([{
      contact_id: c1.id,
      name: 'Marie',
      outlet: '',
      why: 'covers food openings',
    }])
    const a = await call(h, {
      kind: 'accept-suggestion',
      org_id: ORG,
      suggestion_id: r.body.suggestion_id,
    })
    expect(a.body.result).toMatchObject({ added: 1 })
    expect(h.db.rows('press_lists')[0]).toMatchObject({ org_id: ORG, name: 'Opening' })
    expect(h.db.rows('press_list_members').map((x) => x.contact_id)).toEqual([c1.id])
    expect(c2).toBeDefined()
  })

  it('a memory is accepted only by the member it was proposed for', async () => {
    const h = deskHarness()
    const [s] = h.db.seed('press_suggestions', {
      org_id: ORG,
      kind: 'memory',
      status: 'pending',
      payload: { userId: 'someone-else', textEn: 'x' },
    })
    expect((await call(h, { kind: 'accept-suggestion', org_id: ORG, suggestion_id: s.id })).body)
      .toEqual({ error: 'not_yours' })
  })

  it('a kept memory is forgotten only as its member, in its organization', async () => {
    const h = deskHarness()
    const [mine] = h.db.seed('press_memories', { org_id: ORG, user_id: USER, text_en: 'kept' })
    const [other] = h.db.seed('press_memories', { org_id: ORG, user_id: 'someone-else' })
    expect(
      (await call(h, { kind: 'forget-memory', org_id: ORG, memory_id: mine.id })).body,
    ).toEqual({ forgotten: true })
    expect(h.db.rows('press_memories').map((r) => r.id)).toEqual([other.id])
    expect((await call(h, { kind: 'forget-memory', org_id: ORG, memory_id: mine.id })).status)
      .toBe(404)
    expect((await call(h, { kind: 'forget-memory', org_id: ORG, memory_id: other.id })).status)
      .toBe(404)
    expect((await call(h, { kind: 'forget-memory', org_id: ORG, memory_id: 'x' })).body)
      .toEqual({ error: 'memory_id_required' })
  })
})

describe('press-ai: assistant server authority is current and exact', () => {
  it('an organization ceiling of off refuses a direct shared-record action', async () => {
    const h = deskHarness()
    h.db.rows('press_orgs')[0].agent_ceiling = { record: 'off' }
    h.model.reply(chatJson({
      reply: 'I cannot log that under the organization ceiling.',
      action: { type: 'add_mention', title: 'Bakery opens', url: 'https://cbc.example/b' },
      suggests: [],
    }))
    const r = await call(h, { kind: 'chat', org_id: ORG, message: 'Log the CBC piece' })
    expect(r.body.action).toMatchObject({ type: 'add_mention', ok: false, error: 'org_ceiling' })
    expect(h.db.rows('press_mentions')).toHaveLength(0)
  })

  it('a ceiling below prepare suppresses filing without pretending a proposal exists', async () => {
    const h = deskHarness()
    h.db.rows('press_orgs')[0].agent_ceiling = { record: 'suggest' }
    h.model.reply('Best bakery in Ottawa?\nWho delivers fresh bread downtown?')
    const r = await call(h, { kind: 'prompts', org_id: ORG })
    expect(r.status).toBe(200)
    expect((r.body.prompts as Row[]).map((p) => p.suggestion_id)).toEqual([null, null])
    expect(h.db.rows('press_suggestions')).toHaveLength(0)
  })

  const filedPrompt = async (h: Harness) => {
    h.model.reply('Best bakery in Ottawa?')
    const r = await call(h, { kind: 'prompts', org_id: ORG })
    const id = (r.body.prompts as Row[])[0].suggestion_id
    expect(typeof id).toBe('string')
    return String(id)
  }

  it('a memory proposal is governed by the record ceiling, not the draft one', async () => {
    const h = deskHarness()
    h.model.reply(chatJson({
      reply: 'I can keep that for review.',
      action: { type: 'remember', textEn: 'The CBC reporter prefers email.' },
      suggests: [],
    }))
    const r = await call(h, { kind: 'chat', org_id: ORG, message: 'Remember this' })
    const suggestion = h.db.rows('press_suggestions')[0]
    expect((r.body.action as Row).ok).toBe(true)
    expect(suggestion.kind).toBe('memory')
    expect(suggestion.action_kind).toBe('record')
    h.db.rows('press_orgs')[0].agent_ceiling = { record: 'suggest', draft: 'act' }
    const a = await call(h, {
      kind: 'accept-suggestion',
      org_id: ORG,
      suggestion_id: suggestion.id,
    })
    expect([a.status, a.body]).toEqual([403, { error: 'org_ceiling' }])
    expect(h.db.rows('press_memories')).toHaveLength(0)
  })

  it('reducing the ceiling after filing refuses approval and leaves the proposal pending', async () => {
    const h = deskHarness()
    const id = await filedPrompt(h)
    h.db.rows('press_orgs')[0].agent_ceiling = { record: 'suggest' }
    const a = await call(h, { kind: 'accept-suggestion', org_id: ORG, suggestion_id: id })
    expect([a.status, a.body]).toEqual([403, { error: 'org_ceiling' }])
    expect(h.db.rows('press_suggestions')[0].status).toBe('pending')
    expect(h.db.rows('press_geo_prompts')).toHaveLength(0)
  })

  it('an expired proposal never materializes', async () => {
    const h = deskHarness()
    const id = await filedPrompt(h)
    h.db.rows('press_suggestions')[0].expires_at = new Date(Date.now() - 1).toISOString()
    const a = await call(h, { kind: 'accept-suggestion', org_id: ORG, suggestion_id: id })
    expect([a.status, a.body]).toEqual([409, { error: 'stale_authority' }])
    expect(h.db.rows('press_geo_prompts')).toHaveLength(0)
  })

  it('an altered payload no longer matches the proposal identity', async () => {
    const h = deskHarness()
    const id = await filedPrompt(h)
    h.db.rows('press_suggestions')[0].payload = {
      prompt: 'Altered?',
      engine: 'chatgpt',
      lang: 'en',
    }
    const a = await call(h, { kind: 'accept-suggestion', org_id: ORG, suggestion_id: id })
    expect([a.status, a.body]).toEqual([409, { error: 'payload_mismatch' }])
    expect(h.db.rows('press_geo_prompts')).toHaveLength(0)
  })

  it('membership revocation is fresh server authority even inside the request path', async () => {
    const h = deskHarness()
    const id = await filedPrompt(h)
    h.db.tables.press_access = []
    const a = await call(h, { kind: 'accept-suggestion', org_id: ORG, suggestion_id: id })
    expect([a.status, a.body]).toEqual([503, { error: 'authority_unavailable' }])
    expect(h.db.rows('press_suggestions')[0].status).toBe('pending')
    expect(h.db.rows('press_geo_prompts')).toHaveLength(0)
  })

  it('a legacy proposal without a payload identity is stale positive authority', async () => {
    const h = deskHarness()
    const [legacy] = h.db.seed('press_suggestions', {
      org_id: ORG,
      kind: 'geo_prompt',
      payload: { prompt: 'Legacy?' },
      status: 'pending',
      expires_at: new Date(Date.now() + 60_000).toISOString(),
    })
    const a = await call(h, { kind: 'accept-suggestion', org_id: ORG, suggestion_id: legacy.id })
    expect([a.status, a.body]).toEqual([409, { error: 'payload_mismatch' }])
    expect(h.db.rows('press_geo_prompts')).toHaveLength(0)
  })
})

describe('press-ai: no op sends, posts or publishes', () => {
  it('pitch files a drafted pitch for review with a mailto; accepting writes status drafted only', async () => {
    const h = deskHarness()
    const [c] = h.db.seed('press_media_contacts', {
      org_id: ORG,
      name: 'Marie',
      email: 'marie@lapresse.example',
      beat: 'food',
    })
    h.model.reply(
      chatJson({
        subject_en: 'A new bakery',
        subject_fr: 'Une nouvelle boulangerie',
        body_en: 'Hello',
        body_fr: 'Bonjour',
      }),
    )
    const r = await call(h, { kind: 'pitch', org_id: ORG, contact_id: c.id, lang: 'fr' })
    expect(String(r.body.mailto)).toContain('subject=Une%20nouvelle%20boulangerie')
    expect(h.db.rows('press_pitches')).toHaveLength(0)
    const a = await call(h, {
      kind: 'accept-suggestion',
      org_id: ORG,
      suggestion_id: r.body.suggestion_id,
    })
    expect(h.db.rows('press_pitches')[0]).toMatchObject({ status: 'drafted', contact_id: c.id })
    expect(h.db.rows('press_pitches')[0].sent_at).toBeUndefined()
    expect((a.body.result as Row).mailto).toBeTruthy()
  })

  it('accepting a newsroom proposal hands off and changes no release', async () => {
    const h = deskHarness()
    const [rel] = h.db.seed('press_releases', {
      org_id: ORG,
      slug: 'launch',
      title_en: 'Launch',
      state: 'draft',
      newsroom_state: 'internal',
    })
    h.model.reply(
      chatJson({
        reply: 'Filed for review.',
        action: { type: 'propose_newsroom', release: 'Launch' },
      }),
    )
    const r = await call(h, { kind: 'chat', org_id: ORG, message: 'put it in the newsroom' })
    const sid = (r.body.action as Row).suggestionId
    const a = await call(h, { kind: 'accept-suggestion', org_id: ORG, suggestion_id: sid })
    expect(a.body.result).toEqual({ release_id: rel.id, handoff: 'confirm_publish' })
    expect(h.db.rows('press_releases')[0]).toMatchObject({
      state: 'draft',
      newsroom_state: 'internal',
    })
    expect(h.db.writes.some((w) => w.table === 'press_releases')).toBe(false)
  })

  it('across every write the ops and chat verbs make, nothing is sent, published or put in the newsroom', async () => {
    const h = deskHarness()
    const [c] = h.db.seed('press_media_contacts', {
      org_id: ORG,
      name: 'Marie',
      email: 'm@x.example',
    })
    h.db.seed('press_content_items', {
      org_id: ORG,
      title_en: 'Spring post',
      status: 'draft',
      scheduled_for: null,
    })
    const pair = chatJson({
      title_en: 'T',
      title_fr: 'T',
      body_en: 'B',
      body_fr: 'B',
      subject_en: 'S',
      subject_fr: 'S',
      headline_en: 'H',
      headline_fr: 'H',
    })
    const verbs = [
      { type: 'draft_release', titleEn: 'We open', titleFr: 'Nous ouvrons' },
      { type: 'draft_pitch', contact: 'Marie', subjectEn: 'S', bodyEn: 'B' },
      { type: 'add_content_item', titleEn: 'Post', kind: 'post' },
      { type: 'schedule_content', content: 'Spring post', scheduledFor: '2027-01-05T15:00:00Z' },
      { type: 'add_campaign', name: 'Gala' },
    ]
    for (const v of verbs) {
      h.model.reply(chatJson({ reply: 'Done.', action: v }))
      const r = await call(h, { kind: 'chat', org_id: ORG, message: 'do it' })
      expect((r.body.action as Row).ok).toBe(true)
    }
    h.model.reply(pair, pair, pair, pair)
    await call(h, { kind: 'draft', org_id: ORG, title: 'x' })
    await call(h, { kind: 'write-release', org_id: ORG, angle: 'x' })
    const p = await call(h, { kind: 'pitch', org_id: ORG, contact_id: c.id })
    await call(h, { kind: 'accept-suggestion', org_id: ORG, suggestion_id: p.body.suggestion_id })
    await call(h, { kind: 'prep-brief', org_id: ORG, subject: 'opening' })

    for (const w of h.db.writes) {
      for (const row of [...w.rows, w.values ?? {}]) {
        expect(row.sent_at ?? null, `${w.table} ${w.op}`).toBeNull()
        expect(row.newsroom_state === 'published', w.table).toBe(false)
        expect(row.state === 'newsroom', w.table).toBe(false)
        if (w.table === 'press_content_items') expect(row.status === 'published').toBe(false)
        if (w.table === 'press_pitches' && row.status !== undefined) {
          expect(row.status).toBe('drafted')
        }
        expect(row.outcome_note ?? '', w.table).toBe('')
        if (w.table !== 'press_mentions') expect(row.published_at ?? null, w.table).toBeNull()
      }
    }
    expect(h.db.rows('press_content_items').find((x) => x.title_en === 'Spring post')?.status).toBe(
      'scheduled',
    )
  })
})

describe('press-ai: press-kit files', () => {
  const png = new Uint8Array([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a, 1])
  const data = btoa(String.fromCharCode(...png))
  const assetId = '44444444-4444-4444-8444-444444444444'

  it('checks the bytes, writes the private object, and links it to its asset', async () => {
    const h = deskHarness()
    h.db.seed('press_assets', {
      id: assetId,
      org_id: ORG,
      kind: 'logo',
      title: 'Logo',
      newsroom_visible: false,
    })
    const r = await call(h, { kind: 'upload-asset', org_id: ORG, asset_id: assetId, data })
    expect(r.status).toBe(200)
    const key = String(r.body.storage_key)
    expect(key).toMatch(new RegExp(`^${ORG}/${assetId}/[0-9a-f-]{36}$`))
    expect(h.db.rows('press_assets')[0].storage_key).toBe(key)
    expect(h.db.objects[`press-assets/${key}`]?.bytes).toEqual(png)
    expect(h.db.objects[`press-assets/${key}`]?.contentType).toBe('image/png')
  })

  it('replaces the old object and refuses a type the kind cannot publish', async () => {
    const h = deskHarness()
    const old = `${ORG}/${assetId}/55555555-5555-4555-8555-555555555555`
    h.db.seed('press_assets', {
      id: assetId,
      org_id: ORG,
      kind: 'logo',
      title: 'Logo',
      storage_key: old,
      newsroom_visible: false,
    })
    h.db.objects[`press-assets/${old}`] = { bytes: png, contentType: 'image/png' }
    const r = await call(h, { kind: 'upload-asset', org_id: ORG, asset_id: assetId, data })
    expect(r.status).toBe(200)
    expect(h.db.removedObjects).toEqual([`press-assets/${old}`])

    const bad = btoa('not an image')
    const wrong = await call(h, { kind: 'upload-asset', org_id: ORG, asset_id: assetId, data: bad })
    expect(wrong.body).toEqual({ error: 'unsupported_file' })
  })

  it('never changes a file while the asset is shown', async () => {
    const h = deskHarness()
    h.db.seed('press_assets', {
      id: assetId,
      org_id: ORG,
      kind: 'logo',
      title: 'Logo',
      newsroom_visible: true,
    })
    const r = await call(h, { kind: 'upload-asset', org_id: ORG, asset_id: assetId, data })
    expect([r.status, r.body]).toEqual([409, { error: 'published' }])
    expect(Object.keys(h.db.objects)).toHaveLength(0)
  })
})

describe('press-ai: delete-account', () => {
  it('removes the caller’s own rows and the auth user; the desk records stay', async () => {
    const h = deskHarness()
    h.db.seed('press_access', { org_id: ORG, user_id: 'grace', role: 'owner' })
    h.db.seed('press_memories', { org_id: ORG, user_id: USER, text_en: 'x' })
    h.db.seed('press_chat_messages', { org_id: ORG, user_id: USER, role: 'user', content: 'hi' })
    h.db.seed('press_chat_attachments', {
      org_id: ORG,
      user_id: USER,
      storage_key: 'u/1.png',
      mime: 'image/png',
      size_bytes: 1,
    })
    h.db.seed('press_campaigns', { org_id: ORG, created_by: USER, name: 'Launch' })
    h.db.seed('press_invitations', {
      org_id: ORG,
      email: 'ada@example.ca',
      role: 'member',
      claimed_by: USER,
    })
    h.db.seed('press_invitations', { org_id: ORG, email: 'ada@example.ca', role: 'member' })
    h.db.seed('press_invitations', { org_id: ORG, email: 'grace@example.ca', role: 'member' })
    h.db.seed('ai_usage_claims', {
      org_id: ORG,
      user_id: USER,
      operation: 'chat',
      route_key: 'press_ai',
    })
    h.db.seed('ai_telemetry_events', { org_id: ORG, user_id: USER, operation: 'chat' })
    const r = await call(h, {
      kind: 'delete-account',
      operationId: '00000000-0000-4000-8000-0000000000aa',
    })
    expect(r.body).toEqual({ deleted: true })
    expect(h.db.rows('press_erasure_operations')).toEqual([
      expect.objectContaining({
        operation_id: '00000000-0000-4000-8000-0000000000aa',
        erased_user_id: USER,
        status: 'complete',
      }),
    ])
    expect(h.db.deletedUsers).toEqual([USER])
    expect(h.db.removedObjects).toEqual([
      'press-chat-attachments/u/1.png',
      'press-chat-attachments/u/1.png',
    ])
    expect(h.db.rows('press_erasure_cleanups')).toHaveLength(0)
    for (const t of ['press_memories', 'press_chat_messages', 'press_chat_attachments']) {
      expect(h.db.rows(t)).toHaveLength(0)
    }
    expect(h.db.rows('press_access').map((a) => a.user_id)).toEqual(['grace'])
    expect(h.db.rows('press_invitations').map((x) => x.email)).toEqual(['grace@example.ca'])
    expect(h.db.rows('press_campaigns')).toHaveLength(1)
    expect(h.db.rows('ai_usage_claims').map((x) => x.user_id)).toEqual([null])
    expect(h.db.rows('ai_telemetry_events').map((x) => x.user_id)).toEqual([null])
  })
  it('reports post-commit storage failure without claiming successful deletion', async () => {
    const h = deskHarness()
    h.db.seed('press_chat_attachments', {
      org_id: ORG,
      user_id: USER,
      storage_key: 'u/1.png',
      mime: 'image/png',
      size_bytes: 1,
    })
    // First pre-commit pass succeeds; the exact post-commit pass fails.
    h.db.failStorageRemoveOnCalls = new Set([2])
    const r = await call(h, { kind: 'delete-account' })
    expect(r.status).toBe(502)
    expect(r.body).toEqual({
      error: 'delete_incomplete',
      step: 'storage',
      accountDeleted: true,
      recovery: 'server_cleanup_scheduled',
    })
    expect(h.db.deletedUsers).toEqual([USER])
    expect(h.db.rows('press_chat_attachments')).toHaveLength(0)
    expect(h.db.rows('press_erasure_cleanups')).toHaveLength(1)
    expect(h.db.rows('press_erasure_cleanups')[0].attempts).toBe(1)
    expect(h.db.rows('press_erasure_cleanups')[0].last_error).toBe('storage_remove_failed')
  })

  it('recovers a lost response with only the operation id after auth is gone', async () => {
    const h = deskHarness()
    h.db.seed('press_erasure_operations', {
      operation_id: '00000000-0000-4000-8000-0000000000ab',
      erased_user_id: USER,
      status: 'account_deleted',
    })
    h.db.seed('press_erasure_cleanups', {
      erased_user_id: USER,
      bucket: 'press-chat-attachments',
      storage_keys: ['legacy/arbitrary.png'],
      attempts: 0,
    })

    const r = await call(
      h,
      { kind: 'delete-account', operationId: '00000000-0000-4000-8000-0000000000ab' },
      null,
    )

    expect(r.status).toBe(200)
    expect(r.body).toEqual({ deleted: true, replayed: true })
    expect(h.db.removedObjects).toEqual(['press-chat-attachments/legacy/arbitrary.png'])
    expect(h.db.rows('press_erasure_cleanups')).toHaveLength(0)
    expect(h.db.rows('press_erasure_operations')[0].status).toBe('complete')
  })

  it('keeps the cleanup receipt when operation completion cannot be written', async () => {
    const h = deskHarness()
    h.db.seed('press_erasure_operations', {
      operation_id: '00000000-0000-4000-8000-0000000000ac',
      erased_user_id: USER,
      status: 'account_deleted',
    })
    h.db.seed('press_erasure_cleanups', {
      erased_user_id: USER,
      bucket: 'press-chat-attachments',
      storage_keys: ['legacy/arbitrary.png'],
      attempts: 0,
    })
    h.db.failOn = (table, op) => table === 'press_erasure_operations' && op === 'update'

    const r = await call(
      h,
      { kind: 'delete-account', operationId: '00000000-0000-4000-8000-0000000000ac' },
      null,
    )

    expect(r.status).toBe(502)
    expect(r.body.error).toBe('delete_incomplete')
    expect(h.db.rows('press_erasure_cleanups')).toHaveLength(1)
    expect(h.db.rows('press_erasure_operations')[0].status).toBe('account_deleted')
  })

  it('refuses while the caller is the last owner of a desk with other members, keeping their rows', async () => {
    const h = deskHarness()
    h.db.seed('press_access', { org_id: ORG, user_id: 'grace', role: 'member' })
    h.db.seed('press_memories', { org_id: ORG, user_id: USER, text_en: 'keep me' })
    const r = await call(h, { kind: 'delete-account' })
    expect(r.status).toBe(409)
    expect(r.body).toEqual({ error: 'last_owner', org_ids: [ORG] })
    expect(h.db.deletedUsers).toHaveLength(0)
    expect(h.db.rows('press_memories')).toHaveLength(1)
  })
})

describe('press-ai: fetch-meta', () => {
  it('refuses a private URL without fetching it', async () => {
    const h = deskHarness()
    const r = await call(h, {
      kind: 'fetch-meta',
      org_id: ORG,
      url: 'http://169.254.169.254/latest',
    })
    expect(r.body).toEqual({ error: 'private_url' })
  })
  it('reads a public page’s meta', async () => {
    const h = deskHarness()
    h.web.set(
      'https://news.example/story',
      () =>
        new Response('<title>T</title><meta property="og:site_name" content="News">', {
          headers: { 'content-type': 'text/html' },
        }),
    )
    const r = await call(h, { kind: 'fetch-meta', org_id: ORG, url: 'https://news.example/story' })
    expect(r.body).toEqual({
      title: 'T',
      source: 'News',
      published_at: null,
      url: 'https://news.example/story',
    })
  })
})

describe('press-ai: react', () => {
  it('resolves {reply: null} when throttled, never an error', async () => {
    const h = deskHarness()
    h.db.rpcs['press_claim_ai_usage'] = (a) => {
      expect([a.p_operation, a.p_burst_window_seconds, a.p_burst_limit, a.p_reserved_tokens])
        .toEqual(['react', 90, 1, 2000])
      return { allowed: false, scope: 'burst', limit: 1, used: 1, retry_after_seconds: 90 }
    }
    const r = await call(h, {
      kind: 'react',
      org_id: ORG,
      event: { type: 'keyword_tracked', keyword: 'sourdough' },
    })
    expect(r).toEqual({ status: 200, body: { reply: null, message_id: null } })
  })
})
