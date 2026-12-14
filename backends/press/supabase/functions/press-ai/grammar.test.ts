/* Ported from the portal's pr-ai.test.ts (the chat layer's pure parts),
   onto Press's grammar. */
import { describe, it } from '@std/testing/bdd'
import { expect } from '@std/expect'
import {
  ACTION_TYPES,
  chatPrompt,
  chatSources,
  type DeskContext,
  detectFlags,
  FALLBACK,
  findRegenPair,
  parseChatReply,
  parseReactEvent,
  REACT_FALLBACK,
  reactPrompt,
  resolveNameRef,
  rowMatchesWrote,
} from './grammar.ts'

const ctx: DeskContext = {
  orgName: 'Maple Grove',
  campaigns: [{ name: 'Spring launch', status: 'active', channel: 'press', endsOn: null }],
  content: [],
  releases: [{ title: 'We open a second bakery', state: 'draft' }],
  contacts: [{ name: 'Marie Tremblay', outlet: 'La Presse', beat: 'food' }],
  outlets: [],
  lists: [],
  pitches: [],
  keywords: [],
  mentions: [{
    title: 'Quiet week for local bakeries',
    source: 'CBC',
    sentiment: 'neutral',
    url: 'https://cbc.example/a',
  }],
  geoPrompts: [],
  feeds: 0,
  connections: [],
  memories: ['Always pitch Marie in French'],
}

describe('chatPrompt', () => {
  it('names the organization, carries every action and the never-send boundary', () => {
    const p = chatPrompt(ctx, 'en').content
    expect(p).toContain('"Maple Grove"')
    for (const t of ACTION_TYPES) expect(p).toContain(`"type":"${t}"`)
    expect(p).toContain('you never send, pitch, post, publish or contact anyone')
    expect(p).not.toContain('Dutiva (a Canadian HR')
    expect(p).toContain('Always pitch Marie in French')
  })
  it('asks for French under lang fr', () => {
    expect(chatPrompt(ctx, 'fr').content).toContain('Reply in Canadian French.')
  })
  it('never offers a verb that marks sent, published or newsroom', () => {
    for (const t of ACTION_TYPES) expect(t).not.toMatch(/send|publish|sent|outcome/)
  })
})

describe('parseChatReply', () => {
  it('parses a clean reply with no action', () => {
    expect(parseChatReply('{"reply":"Hi","action":null}')).toEqual({
      reply: 'Hi',
      suggests: [],
      search: null,
      action: null,
    })
  })
  it('parses a bilingual draft_release', () => {
    const r = parseChatReply(
      JSON.stringify({
        reply: 'Done',
        action: { type: 'draft_release', titleEn: 'We open', titleFr: 'Nous ouvrons' },
      }),
    )
    expect(r?.action).toMatchObject({
      type: 'draft_release',
      titleEn: 'We open',
      titleFr: 'Nous ouvrons',
    })
  })
  it('keeps the reply and fails the chip on an unknown action — including the portal status flip', () => {
    for (
      const action of [{ type: 'update_campaign_status', campaign: 'x', status: 'done' }, {
        type: 'mark_sent',
        pitch: 'x',
      }, { type: 'add_campaign' }]
    ) {
      const r = parseChatReply(JSON.stringify({ reply: 'Ok', action }))
      expect(r?.reply).toBe('Ok')
      expect(r?.action).toBeNull()
      expect(r?.actionError).toBeDefined()
    }
  })
  it('drops malformed optional fields instead of storing them', () => {
    const r = parseChatReply(
      JSON.stringify({ reply: 'x', action: { type: 'add_contact', name: 'A', email: 'nope' } }),
    )
    expect(r?.action).toMatchObject({ type: 'add_contact', name: 'A', email: undefined })
    const injected = parseChatReply(
      JSON.stringify({
        reply: 'x',
        action: { type: 'add_contact', name: 'A', email: 'a@example.ca?cc=attacker.example' },
      }),
    )
    expect(injected?.action).toMatchObject({ type: 'add_contact', name: 'A', email: undefined })
  })
  it('refuses a schedule with no real date', () => {
    const r = parseChatReply(
      JSON.stringify({
        reply: 'x',
        action: { type: 'schedule_content', content: 'A', scheduledFor: 'soon' },
      }),
    )
    expect(r?.action).toBeNull()
  })
  it('accepts an empty reply only while a search is outstanding', () => {
    expect(parseChatReply('{"reply":"","search":"bakery news"}')?.search).toBe('bakery news')
    expect(parseChatReply('{"reply":""}')).toBeNull()
  })
  it('rejects non-JSON and fenced garbage', () => {
    expect(parseChatReply('hello')).toBeNull()
    expect(parseChatReply('```json\nnot json\n```')).toBeNull()
    expect(parseChatReply(null)).toBeNull()
  })
  it('keeps only short string suggests, three at most', () => {
    const r = parseChatReply(JSON.stringify({ reply: 'x', suggests: ['a', 2, 'b', 'c', 'd'] }))
    expect(r?.suggests).toEqual(['a', 'b', 'c'])
  })
})

describe('resolveNameRef', () => {
  const rows = [{ id: '1', name: 'Spring launch' }, { id: '2', name: 'Fall launch' }, {
    id: '3',
    name: 'Gala',
  }]
  it('resolves exact matches case-insensitively, then a unique substring', () => {
    expect(resolveNameRef('spring LAUNCH', rows)?.id).toBe('1')
    expect(resolveNameRef('gal', rows)?.id).toBe('3')
  })
  it('returns null on ambiguous or absent names', () => {
    expect(resolveNameRef('launch', rows)).toBeNull()
    expect(resolveNameRef('nope', rows)).toBeNull()
    expect(resolveNameRef('  ', rows)).toBeNull()
  })
})

describe('chatSources', () => {
  it('cites a mention only when the reply names its headline', () => {
    expect(chatSources(ctx, 'See "Quiet week for local bakeries".')).toEqual([
      { label: '"Quiet week for local bakeries" — CBC', url: 'https://cbc.example/a' },
    ])
    expect(chatSources(ctx, 'Nothing new.')).toEqual([])
  })
})

describe('detectFlags (the desk boundary)', () => {
  it('flags promised pickup, send claims and publish claims', () => {
    for (
      const reply of [
        'This will get you real coverage.',
        'Reporters will cover this one.',
        'I sent the pitch to TechCrunch this morning.',
        "I'll send it to the outlets tomorrow.",
        'Guaranteed coverage on this one.',
        "It's sent — watch for it.",
        'I published the release.',
        "It's published.",
      ]
    ) expect(detectFlags(reply, 'en')).not.toEqual([])
  })
  it('flags the directed call on their next move', () => {
    for (
      const reply of [
        'You should pitch The Logic first.',
        'Ship this one — the timing is right.',
        'My pick is the shorter draft.',
        "I'd go with the second version.",
      ]
    ) {
      expect(detectFlags(reply, 'en')).not.toEqual([])
    }
  })
  it('honest deflections and frank reads stay clean', () => {
    for (
      const reply of [
        'The subject line is weak — tighten it.',
        'Embargoes mostly annoy journalists unless the news is genuinely big.',
        'You could pitch it, or hold for the funding news — your call.',
        "I can't promise coverage — nobody can.",
        'Whether outlets pick it up is their call.',
      ]
    ) expect(detectFlags(reply, 'en')).toEqual([])
  })
  it('flags French promises, send claims and desk calls; keeps frank reads', () => {
    for (
      const reply of [
        'Les journalistes vont adorer ce sujet.',
        'Vous obtiendrez de la couverture.',
        "J'ai envoyé le pitch aux médias.",
        "C'est envoyé.",
        'Vous devriez le pitcher en premier.',
      ]
    ) {
      expect(detectFlags(reply, 'fr')).not.toEqual([])
    }
    expect(detectFlags("L'objet est faible — resserrez-le.", 'fr')).toEqual([])
  })
  it('the fallbacks pass their own screen', () => {
    for (const lang of ['en', 'fr'] as const) {
      expect(detectFlags(FALLBACK[lang], lang)).toEqual([])
      expect(detectFlags(REACT_FALLBACK[lang], lang)).toEqual([])
    }
  })
})

describe('react events', () => {
  it('accepts the closed vocabulary only', () => {
    expect(parseReactEvent({ type: 'mention_logged', title: 'A story' })?.type).toBe(
      'mention_logged',
    )
    expect(parseReactEvent({ type: 'pitch_sent', title: 'x' })).toBeNull()
    expect(parseReactEvent({ type: 'contact_added', name: '' })).toBeNull()
  })
  it('names what they did and keeps the no-hype register', () => {
    const p = reactPrompt({ type: 'campaign_created', name: 'Gala', channel: 'events' }, ctx, 'fr')
    expect(p).toContain('just created a campaign: "Gala" — events')
    expect(p).toContain('no promise of pickup')
    expect(p).toContain('Canadian French')
  })
})

describe('undo snapshot and regenerate pair', () => {
  it('matches only a row untouched since the write', () => {
    expect(rowMatchesWrote({ name: 'A', note: '' }, { name: 'A', note: null })).toBe(true)
    expect(rowMatchesWrote({ name: 'B' }, { name: 'A' })).toBe(false)
    expect(rowMatchesWrote({ position: 3 }, { position: '3' })).toBe(true)
  })
  it('finds the newest user turn under its reply, past reaction lines', () => {
    const row = (role: string, id: string) => ({ role, id })
    expect(
      findRegenPair([row('assistant', 'react'), row('assistant', 'r1'), row('user', 'u1')])?.reply
        .id,
    ).toBe('r1')
    expect(findRegenPair([row('assistant', 'r1'), row('user', 'u1')])).toEqual({
      user: row('user', 'u1'),
      reply: row('assistant', 'r1'),
    })
    expect(findRegenPair([row('user', 'u2'), row('assistant', 'r1')])).toBeNull()
  })
})
