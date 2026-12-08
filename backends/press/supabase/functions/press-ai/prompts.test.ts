/* Ported from the portal's pr-ai.test.ts (tone, drafts, clusters, GEO
   prompts) and pr-fetch-meta.test.ts (page meta), plus the new ops'
   parsers. */
import { describe, it } from '@std/testing/bdd'
import { expect } from '@std/expect'
import {
  cleanDraft,
  crisisDraftPrompt,
  draftPrompt,
  extractPageMeta,
  mailtoLink,
  mediaListPrompt,
  parseClusters,
  parseMediaList,
  parsePairs,
  parsePromptList,
  parseTone,
  parseToneList,
  pitchPrompt,
  releasePrompt,
  summaryPrompt,
  tonePrompt,
} from './prompts.ts'

describe('parseTone / parseToneList', () => {
  it('extracts tone words, tolerating numbering and French', () => {
    expect(parseTone('positive')).toBe('positive')
    expect(parseTone('2. positive.')).toBe('positive')
    expect(parseTone('- negative')).toBe('negative')
    expect(parseTone('négatif')).toBe('negative')
    expect(parseTone('neutre')).toBe('neutral')
    expect(parseTone('I cannot determine that')).toBeNull()
    expect(parseTone('\n\nnegative\nbecause')).toBe('negative')
  })
  it('keeps positions: a garbled line is a null slot, not a shift', () => {
    expect(parseToneList('garbled junk\npositive', 2)).toEqual([null, 'positive'])
    expect(parseToneList('positive', 3)).toEqual(['positive', null, null])
    expect(parseToneList('Here are the tones:\npositive\nnegative\nthanks!', 2)).toEqual([
      'positive',
      'negative',
    ])
  })
  it('tonePrompt numbers headlines and judges tone toward the organization', () => {
    const p = tonePrompt('Maple Grove', ['Foo acquired', 'Layoffs at Baz'])
    expect(p).toContain('1. Foo acquired')
    expect(p).toContain('"Maple Grove"')
    expect(p).toContain('one word per line')
  })
})

describe('cleanDraft', () => {
  it('strips fences, colon preambles and headers; keeps real content', () => {
    expect(cleanDraft('```markdown\nDraft text here.\n```')).toBe('Draft text here.')
    expect(cleanDraft('Here is a draft:\nActual content.')).toBe('Actual content.')
    expect(cleanDraft('Voici une ébauche :\nContenu réel.')).toBe('Contenu réel.')
    const en = 'Here at Maple Grove we bake bread.'
    expect(cleanDraft(en)).toBe(en)
    expect(cleanDraft('# Press release\n\nToday we announced…')).toBe('Today we announced…')
  })
})

describe('bilingual pairs', () => {
  it('requires both languages of every required field', () => {
    const ok = parsePairs('{"title_en":"A","title_fr":"B","body_en":"x","body_fr":"y"}', [
      'title',
      'body',
    ], ['body'])
    expect(ok).toEqual({ title_en: 'A', title_fr: 'B', body_en: 'x', body_fr: 'y' })
    expect(parsePairs('{"body_en":"x"}', ['body'], ['body'])).toBeNull()
    expect(parsePairs('not json', ['body'], ['body'])).toBeNull()
    expect(parsePairs('```json\n{"body_en":"x","body_fr":"y"}\n```', ['body'], ['body'])?.body_fr)
      .toBe('y')
  })
  it('public-facing prompts carry the claims rules and the pair rule', () => {
    for (
      const p of [
        draftPrompt('Org', { itemKind: 'post', channel: '', title: 'T', notes: '' }),
        releasePrompt('Org', {
          angle: 'a',
          facts: '',
          dateline: '',
          boilerplateEn: '',
          boilerplateFr: '',
        }),
        pitchPrompt('Org', { name: 'N', outlet: '', beat: '', note: '', campaigns: [], angle: '' }),
        crisisDraftPrompt('Org', 'a recall'),
      ]
    ) {
      expect(p).toContain('never promise or predict coverage')
      expect(p).toContain('Canadian French')
      expect(p).not.toMatch(/Dutiva is a Canadian HR/)
    }
    expect(
      releasePrompt('Org', {
        angle: 'a',
        facts: '',
        dateline: '',
        boilerplateEn: 'About',
        boilerplateFr: 'À propos',
      }),
    )
      .toContain('verbatim')
  })
  it('summary pins the model to the given numbers', () => {
    expect(summaryPrompt('{"total":3}', 'March 2026', 'fr')).toContain('Never add a number')
  })
})

describe('media-list', () => {
  it('chooses only from the numbered book', () => {
    const p = mediaListPrompt('Org', 'new bakery', [{
      name: 'Marie',
      outlet: 'La Presse',
      beat: 'food',
      language: 'fr',
    }], 'en')
    expect(p).toContain('1. Marie — La Presse (food) [fr]')
    expect(p).toContain('never add a person')
  })
  it('drops invented, duplicate and out-of-range numbers', () => {
    expect(parseMediaList('1 | food beat\n1 | again\n9 | invented\n2. | covers openings\nnoise', 3))
      .toEqual([
        { index: 0, why: 'food beat' },
        { index: 1, why: 'covers openings' },
      ])
  })
  it('mailto is built only for a real address', () => {
    expect(mailtoLink('marie@lapresse.example', 'Sujet', 'Corps & plus')).toBe(
      'mailto:marie%40lapresse.example?subject=Sujet&body=Corps%20%26%20plus',
    )
    expect(mailtoLink('', 'a', 'b')).toBeNull()
  })
})

describe('parseClusters / parsePromptList', () => {
  it('parses theme lines and drops out-of-range indices', () => {
    expect(parseClusters('Product news | 1,3\nCriticism | 2', 5)).toEqual([
      { theme: 'Product news', indices: [0, 2] },
      { theme: 'Criticism', indices: [1] },
    ])
    expect(parseClusters('News | 1,9,abc,2', 5)).toEqual([{ theme: 'News', indices: [0, 1] }])
    expect(parseClusters('preamble\nA | 1\nB | 2\nC | 3\nD | 4\nE | 5', 5)).toHaveLength(4)
  })
  it('strips numbering and dedupes against tracked prompts', () => {
    expect(parsePromptList('1. Best bakery in Ottawa?\n- "Alternatives to Grocer X"', [])).toEqual([
      'Best bakery in Ottawa?',
      'Alternatives to Grocer X',
    ])
    expect(
      parsePromptList('What is Maple Grove?\nBread delivery near me', ['what is maple grove?']),
    ).toEqual([
      'Bread delivery near me',
    ])
  })
})

describe('extractPageMeta', () => {
  it('prefers og tags, falls back to <title> and the hostname, decodes entities', () => {
    const html =
      `<title>Fallback</title><meta property="og:title" content="The real headline &amp; more" />
      <meta property="og:site_name" content="Trade Weekly" /><meta property="article:published_time" content="2026-09-14T13:00:00Z" />`
    expect(extractPageMeta(html, 'https://www.example.com/s')).toEqual({
      title: 'The real headline & more',
      source: 'Trade Weekly',
      publishedAt: '2026-09-14T13:00:00Z',
    })
    const plain = extractPageMeta('<title>Plain page</title>', 'https://www.cbc.ca/news/x')
    expect([plain.title, plain.source, plain.publishedAt]).toEqual(['Plain page', 'cbc.ca', null])
    expect(
      extractPageMeta('<meta content="Fish &#8212; now" property="og:title">', 'https://x.test/')
        .title,
    ).toBe('Fish — now')
    expect(extractPageMeta('junk', 'https://x.test/').title).toBe('')
  })
})
