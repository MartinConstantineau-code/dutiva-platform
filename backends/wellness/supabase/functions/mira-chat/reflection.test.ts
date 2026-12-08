import { describe, it } from 'jsr:@std/testing/bdd'
import { expect } from 'jsr:@std/expect'
import { checkinReflectionAsk, checkinReflectionBody } from './reflection.ts'

const base = { mood: null, energy: null, sensoryLoad: null, note: '', lang: 'en' as const }

describe('checkin_reflection prompt', () => {
  it('renders each scale as a word — never a number', () => {
    const body = checkinReflectionBody({ ...base, mood: 1, energy: 3, sensoryLoad: 5 })
    expect(body).toContain('mood: low')
    expect(body).toContain('energy: steady')
    expect(body).toContain('sensory load: heavy')
    expect(body).not.toMatch(/\d/)
  })

  it('bands the ends low/high and the middle middle', () => {
    for (const v of [1, 2]) expect(checkinReflectionBody({ ...base, mood: v })).toContain('mood: low')
    expect(checkinReflectionBody({ ...base, mood: 3 })).toContain('mood: even')
    for (const v of [4, 5]) expect(checkinReflectionBody({ ...base, mood: v })).toContain('mood: bright')
  })

  it('keeps the member’s note in her own words, quoted', () => {
    const body = checkinReflectionBody({ ...base, note: '  A walk helped.  ' })
    expect(body).toContain('Their note, in their words: "A walk helped."')
  })

  it('names the empty check-in honestly — nothing ticked, no note line', () => {
    const body = checkinReflectionBody(base)
    expect(body).toContain('nothing ticked')
    expect(body).not.toContain('note')
  })

  it('speaks French for a French save, same hedge strength', () => {
    const body = checkinReflectionBody({ ...base, lang: 'fr', mood: 4, note: 'Une marche.' })
    expect(body).toContain('check-in du jour')
    expect(body).toContain('humeur: lumineuse')
    expect(body).toContain('Sa note, dans ses mots : "Une marche."')
    expect(checkinReflectionAsk('fr')).toContain('réflexion')
  })
})
