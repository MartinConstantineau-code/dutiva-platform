import { describe, expect, it, vi } from 'vitest'
import {
  deletionDay,
  deletionLanguage,
  renderDeletionEmail,
  sendDeletionEmails,
} from './organizationDeletionEmail.ts'

describe('organization deletion emails', () => {
  it('reads the organization language', () => {
    expect(deletionLanguage('FR')).toBe('fr')
    expect(deletionLanguage('fr-CA')).toBe('fr')
    expect(deletionLanguage('EN')).toBe('en')
    expect(deletionLanguage(null)).toBe('en')
  })

  it('names the purge day in Eastern time, never shifted to the next day', () => {
    // 02:00 UTC is still the evening before in Toronto.
    expect(deletionDay('2026-12-24T02:00:00Z', 'en')).toBe('December 23, 2026')
    expect(deletionDay('2026-12-24T02:00:00Z', 'fr')).toBe('23 décembre 2026')
    expect(deletionDay('not a date', 'en')).toBe('not a date')
  })

  it('says when it goes and how to keep it, in both languages', () => {
    const en = renderDeletionEmail({
      language: 'en',
      event: 'requested',
      organizationName: 'Maple Bakery',
      purgeAfter: '2026-12-23T17:00:00Z',
    })
    expect(en.subject).toBe('Maple Bakery is closed and will be deleted')
    expect(en.text).toContain('December 23, 2026')
    expect(en.text).toContain('Keep the organization')
    const fr = renderDeletionEmail({
      language: 'fr',
      event: 'requested',
      organizationName: 'Boulangerie Érable',
      purgeAfter: '2026-12-23T17:00:00Z',
    })
    expect(fr.text).toContain('23 décembre 2026')
    expect(fr.text).toContain('Conserver l’organisation')
    for (const event of ['kept', 'purged'] as const) {
      const a = renderDeletionEmail({ language: 'en', event, organizationName: 'Maple' })
      const b = renderDeletionEmail({ language: 'fr', event, organizationName: 'Maple' })
      expect(a.subject).toContain('Maple')
      expect(b.subject).toContain('Maple')
      expect(a.text).not.toBe(b.text)
    }
  })

  it('sends once per address and reports the failures', async () => {
    const send = vi.fn(async (to: string) => {
      if (to === 'bad@x.ca') throw new Error('bounced')
    })
    const failed = await sendDeletionEmails(
      send,
      ['Owner@x.ca', 'owner@x.ca', 'bad@x.ca', null, 'no-at-sign'],
      { subject: 's', text: 't' },
    )
    expect(send).toHaveBeenCalledTimes(2)
    expect(failed).toEqual(['bad@x.ca'])
  })
})
