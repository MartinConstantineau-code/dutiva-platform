import { describe, expect, it } from 'vitest'
import {
  CLAIRE_CRISIS_OTHERS_EN,
  CLAIRE_CRISIS_REPLY_EN,
  CLAIRE_CRISIS_REPLY_FR,
  claireCrisis,
} from './crisis'
import { CRISIS_WINDOW } from '../_shared/crisis'

describe('claireCrisis', () => {
  it('answers a crisis turn with the fixed reply and 988, in the candidate’s language', () => {
    expect(claireCrisis('I want to kill myself', [], 'en')).toEqual({
      reply: CLAIRE_CRISIS_REPLY_EN,
      others: false,
    })
    expect(claireCrisis('je ne vois plus d’issue', [], 'fr')?.reply).toBe(CLAIRE_CRISIS_REPLY_FR)
    expect(CLAIRE_CRISIS_REPLY_EN).toContain('988')
    expect(CLAIRE_CRISIS_REPLY_FR).toContain('988')
  })

  it('sends someone else’s danger to 911', () => {
    expect(claireCrisis('I’m going to hurt someone', [], 'en')).toEqual({
      reply: CLAIRE_CRISIS_OTHERS_EN,
      others: true,
    })
  })

  it('leaves an ordinary job-search turn to Claire', () => {
    expect(claireCrisis('How do I answer a salary question?', [], 'en')).toBeNull()
    expect(claireCrisis('This interview killed me, it was so long', [], 'en')).toBeNull()
  })

  it('reads the candidate’s last turns: a “yes” after a crisis turn stays one', () => {
    expect(claireCrisis('yes', ['I keep thinking about suicide'], 'en')).not.toBeNull()
    const older = Array.from({ length: CRISIS_WINDOW }, () => 'ok')
    expect(claireCrisis('yes', [...older, 'I keep thinking about suicide'], 'en')).toBeNull()
  })
})
