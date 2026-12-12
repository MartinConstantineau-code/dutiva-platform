import { describe, expect, it } from 'vitest'
import {
  boardJobsUrl,
  decideAction,
  greenhouseSubmitUrl,
  mapSettingsRow,
  matchesPreferences,
  normalizeGreenhouse,
  normalizeLever,
  parseBoardsConfig,
  resolveSubmitChannel,
  stripHtml,
  validateAction,
  unsupportedRequiredGreenhouseFields,
  validateApplicationId,
  type AgentSettings,
  type DiscoveredPosting,
} from './handlers'

const baseSettings: AgentSettings = {
  enabled: true,
  autonomy: 'review',
  keywords: [],
  locations: [],
  remote_ok: true,
  min_match_score: 70,
  boards: [],
  daily_apply_cap: 5,
}

const posting: DiscoveredPosting = {
  source: 'greenhouse',
  external_id: '42',
  company: 'Acme',
  title: 'Payroll Specialist',
  location: 'Toronto, ON',
  url: 'https://boards.greenhouse.io/acme/jobs/42',
  apply_url: 'https://boards.greenhouse.io/acme/jobs/42',
  description: 'Run payroll for 500 employees.',
}

describe('parseBoardsConfig', () => {
  it('keeps valid boards and drops malformed entries', () => {
    const boards = parseBoardsConfig([
      { ats: 'greenhouse', slug: 'acme-co' },
      { ats: 'lever', slug: 'northstar' },
      { ats: 'indeed', slug: 'scraped' },
      { ats: 'greenhouse', slug: 'bad slug!' },
      'not-an-object',
      null,
    ])
    expect(boards).toEqual([
      { ats: 'greenhouse', slug: 'acme-co' },
      { ats: 'lever', slug: 'northstar' },
    ])
  })

  it('caps the board list', () => {
    const boards = parseBoardsConfig(
      Array.from({ length: 40 }, (_, i) => ({ ats: 'greenhouse', slug: `co-${i}` })),
    )
    expect(boards).toHaveLength(25)
  })

  it('returns [] for non-array input', () => {
    expect(parseBoardsConfig(null)).toEqual([])
    expect(parseBoardsConfig('greenhouse:acme')).toEqual([])
  })
})

describe('mapSettingsRow', () => {
  it('maps a full row', () => {
    const settings = mapSettingsRow({
      enabled: true,
      autonomy: 'auto_submit',
      keywords: ['payroll'],
      locations: ['Toronto'],
      remote_ok: false,
      min_match_score: 55,
      boards: [{ ats: 'lever', slug: 'acme' }],
      daily_apply_cap: 3,
      auto_submit_consented_at: '2026-11-27T12:00:00Z',
      auto_submit_consent_version: '2026-11-27',
      auto_submit_consented_cap: 5,
    })
    expect(settings.autonomy).toBe('auto_submit')
    expect(settings.keywords).toEqual(['payroll'])
    expect(settings.min_match_score).toBe(55)
    expect(settings.boards).toEqual([{ ats: 'lever', slug: 'acme' }])
    expect(settings.daily_apply_cap).toBe(3)
  })

  it('reads auto_submit as review without the candidate’s consent, or above its limit', () => {
    const base = { autonomy: 'auto_submit', daily_apply_cap: 3 }
    expect(mapSettingsRow(base).autonomy).toBe('review')
    expect(
      mapSettingsRow({
        ...base,
        auto_submit_consented_at: '2026-11-27T12:00:00Z',
        auto_submit_consent_version: '2026-11-27',
        auto_submit_consented_cap: 2,
      }).autonomy,
    ).toBe('review')
    expect(
      mapSettingsRow({
        ...base,
        auto_submit_consented_at: '2026-11-27T12:00:00Z',
        auto_submit_consented_cap: 5,
      }).autonomy,
    ).toBe('review')
  })

  it('rejects invalid, blank or nonpositive consent inputs', () => {
    const valid = { enabled: true, autonomy: 'auto_submit', daily_apply_cap: 3,
      auto_submit_consented_at: '2026-11-27T12:00:00Z',
      auto_submit_consent_version: '2026-11-27', auto_submit_consented_cap: 5 }
    for (const invalid of [
      { auto_submit_consented_at: 'not-a-date' },
      { auto_submit_consent_version: ' ' },
      { daily_apply_cap: 0 },
      { daily_apply_cap: -1 },
      { daily_apply_cap: 2.5 },
      { auto_submit_consented_cap: 0 },
    ]) {
      expect(mapSettingsRow({ ...valid, ...invalid }).autonomy).toBe('review')
    }
  })

  it('falls back to safe defaults', () => {
    const settings = mapSettingsRow({})
    expect(settings.enabled).toBe(false)
    expect(settings.autonomy).toBe('review')
    expect(settings.min_match_score).toBe(70)
    expect(settings.daily_apply_cap).toBe(5)
  })
})

describe('boardJobsUrl', () => {
  it('builds the Greenhouse jobs endpoint', () => {
    expect(boardJobsUrl({ ats: 'greenhouse', slug: 'acme' })).toBe(
      'https://boards-api.greenhouse.io/v1/boards/acme/jobs?content=true',
    )
  })

  it('builds the Lever postings endpoint', () => {
    expect(boardJobsUrl({ ats: 'lever', slug: 'acme' })).toBe(
      'https://api.lever.co/v0/postings/acme?mode=json',
    )
  })
})

describe('stripHtml', () => {
  it('removes tags and decodes entities', () => {
    expect(stripHtml('<p>Payroll &amp; benefits</p><ul><li>Item</li></ul>')).toBe(
      'Payroll & benefits Item',
    )
  })
})

describe('normalizeGreenhouse', () => {
  it('maps the jobs payload', () => {
    const postings = normalizeGreenhouse(
      {
        jobs: [
          {
            id: 1234,
            title: ' HR Coordinator ',
            absolute_url: 'https://boards.greenhouse.io/acme/jobs/1234',
            location: { name: 'Montreal, QC' },
            content: '<p>Coordinate hiring.</p>',
          },
          { title: 'no id — dropped' },
        ],
      },
      'acme-co',
    )
    expect(postings).toHaveLength(1)
    expect(postings[0]).toMatchObject({
      source: 'greenhouse',
      external_id: '1234',
      company: 'acme-co',
      title: 'HR Coordinator',
      location: 'Montreal, QC',
      description: 'Coordinate hiring.',
    })
  })


  it('uses the board’s own company name when provided', () => {
    const postings = normalizeGreenhouse(
      {
        jobs: [
          {
            id: 1234,
            title: 'HR Coordinator',
            company_name: 'Acme Corporation',
            absolute_url: 'https://boards.greenhouse.io/acme/jobs/1234',
          },
        ],
      },
      'acme-co',
    )
    expect(postings[0]?.company).toBe('Acme Corporation')
  })

  it('drops non-HTTPS posting links', () => {
    const postings = normalizeGreenhouse(
      {
        jobs: [
          {
            id: 1234,
            title: 'HR Coordinator',
            absolute_url: 'javascript:alert(1)',
          },
        ],
      },
      'acme-co',
    )
    expect(postings[0]?.url).toBe('')
    expect(postings[0]?.apply_url).toBeNull()
  })

  it('handles an empty payload', () => {
    expect(normalizeGreenhouse({}, 'acme')).toEqual([])
  })
})

describe('normalizeLever', () => {
  it('maps the postings array', () => {
    const postings = normalizeLever(
      [
        {
          id: 'abc-123',
          text: 'People Partner',
          hostedUrl: 'https://jobs.lever.co/acme/abc-123',
          categories: { location: 'Remote — Canada' },
          descriptionPlain: 'Partner with leaders.',
        },
      ],
      'acme',
    )
    expect(postings).toHaveLength(1)
    expect(postings[0]).toMatchObject({
      source: 'lever',
      external_id: 'abc-123',
      title: 'People Partner',
      location: 'Remote — Canada',
    })
  })

  it('returns [] for non-array payloads', () => {
    expect(normalizeLever({}, 'acme')).toEqual([])
  })
})

describe('matchesPreferences', () => {
  it('passes everything when no filters are set', () => {
    expect(matchesPreferences(posting, baseSettings)).toBe(true)
  })

  it('requires a keyword hit against title or description', () => {
    const settings = { ...baseSettings, keywords: ['payroll'] }
    expect(matchesPreferences(posting, settings)).toBe(true)
    expect(matchesPreferences(posting, { ...settings, keywords: ['welding'] })).toBe(false)
  })

  it('matches location or remote when remote_ok', () => {
    const settings = { ...baseSettings, locations: ['montreal'] }
    expect(matchesPreferences(posting, settings)).toBe(false)
    expect(matchesPreferences({ ...posting, location: 'Remote — Canada' }, settings)).toBe(true)
    expect(matchesPreferences({ ...posting, location: 'Montreal, QC' }, settings)).toBe(true)
  })

  it('excludes remote jobs when remote_ok is off and no location filter', () => {
    const settings = { ...baseSettings, remote_ok: false }
    expect(matchesPreferences({ ...posting, location: 'Remote — US' }, settings)).toBe(false)
    expect(matchesPreferences(posting, settings)).toBe(true)
  })
})

describe('decideAction', () => {
  it('skips below the threshold', () => {
    expect(decideAction(baseSettings, 40)).toBe('skip')
    expect(decideAction(baseSettings, null)).toBe('skip')
  })

  it('queues for review or submit by autonomy', () => {
    expect(decideAction(baseSettings, 80)).toBe('prepare_review')
    expect(decideAction({ ...baseSettings, autonomy: 'auto_submit' }, 80)).toBe('prepare_review')
    expect(decideAction({ ...baseSettings, autonomy: 'auto_submit', consent: { at: '2026-11-27T12:00:00Z', version: '2026-11-27' } }, 80)).toBe('prepare_submit')
  })

  it('honours a lowered threshold', () => {
    expect(decideAction({ ...baseSettings, min_match_score: 30 }, 40)).toBe('prepare_review')
  })
})

describe('resolveSubmitChannel', () => {
  it('uses the Greenhouse API and marks other sources manual', () => {
    expect(resolveSubmitChannel('greenhouse')).toBe('greenhouse_api')
    expect(resolveSubmitChannel('lever')).toBe('manual')
    expect(resolveSubmitChannel('search')).toBe('manual')
  })

  it('builds the Greenhouse submit URL', () => {
    expect(greenhouseSubmitUrl('acme', '42')).toBe(
      'https://boards-api.greenhouse.io/v1/boards/acme/jobs/42',
    )
  })
})

describe('validateAction / validateApplicationId', () => {
  it('accepts the three actions', () => {
    expect(validateAction('scan')).toEqual({ ok: true, value: 'scan' })
    expect(validateAction('scan-all')).toEqual({ ok: true, value: 'scan-all' })
    expect(validateAction('submit')).toEqual({ ok: true, value: 'submit' })
    expect(validateAction('delete')).toMatchObject({ ok: false })
  })

  it('requires a uuid application id', () => {
    expect(validateApplicationId('8b2f1f60-7f1d-4b3b-9b1f-7c1d0f2a3b4c').ok).toBe(true)
    expect(validateApplicationId('nope').ok).toBe(false)
    expect(validateApplicationId('8b2f1f607f1d4b3b9b1f7c1d0f2a3b4c').ok).toBe(false)
    expect(validateApplicationId('8b2f1f60-7f1d-4b3b-9b1f-7c1d0f2a3b4c/extra').ok).toBe(false)
  })
})

describe('unsupportedRequiredGreenhouseFields', () => {
  const basic = new Set(['first_name', 'last_name', 'email', 'phone', 'resume_text', 'cover_letter_text'])

  it('accepts the standard truthful fields, including a résumé text alternative', () => {
    expect(
      unsupportedRequiredGreenhouseFields(
        {
          questions: [
            { label: 'First Name', required: true, fields: [{ name: 'first_name' }] },
            {
              label: 'Resume/CV',
              required: true,
              fields: [{ name: 'resume' }, { name: 'resume_text' }],
            },
          ],
        },
        basic,
      ),
    ).toEqual([])
  })

  it('names required custom questions instead of inventing answers', () => {
    expect(
      unsupportedRequiredGreenhouseFields(
        {
          questions: [
            {
              label: 'Are you authorized to work in Canada?',
              required: true,
              fields: [{ name: 'question_123' }],
            },
            { label: 'Anything else?', required: false, fields: [{ name: 'question_456' }] },
          ],
        },
        basic,
      ),
    ).toEqual(['Are you authorized to work in Canada?'])
  })
})
