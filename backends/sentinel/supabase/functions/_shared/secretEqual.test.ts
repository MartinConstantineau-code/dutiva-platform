import { describe, it } from '@std/testing/bdd'
import { expect } from '@std/expect'
import { rotatingSecrets, secretEquals, secretEqualsAny } from './secretEqual.ts'

describe('secretEquals', () => {
  it('accepts an exact match only', () => {
    expect(secretEquals('trigger-secret-abc', 'trigger-secret-abc')).toBe(true)
    expect(secretEquals('trigger-secret-abd', 'trigger-secret-abc')).toBe(false)
  })

  it('rejects prefix shares and wrong lengths', () => {
    expect(secretEquals('trigger-secret', 'trigger-secret-abc')).toBe(false)
    expect(secretEquals('trigger-secret-abc-extra', 'trigger-secret-abc')).toBe(false)
  })

  it('never accepts an empty expected secret', () => {
    expect(secretEquals('', '')).toBe(false)
    expect(secretEquals('anything', '')).toBe(false)
  })

  it('handles unicode and case sensitivity', () => {
    expect(secretEquals('clé-secrète', 'clé-secrète')).toBe(true)
    expect(secretEquals('Secret', 'secret')).toBe(false)
  })
})

describe('rotatingSecrets and secretEqualsAny', () => {
  it('requires the active secret and keeps one optional previous secret', () => {
    expect(rotatingSecrets(undefined, 'previous')).toBeNull()
    expect(rotatingSecrets('', 'previous')).toBeNull()
    expect(rotatingSecrets('active')).toEqual(['active'])
    expect(rotatingSecrets('active', '')).toEqual(['active'])
    expect(rotatingSecrets('active', 'previous')).toEqual(['active', 'previous'])
  })

  it('accepts either configured rotation secret without accepting another', () => {
    const secrets = rotatingSecrets('active', 'previous')
    expect(secrets).not.toBeNull()
    expect(secretEqualsAny('active', secrets!)).toBe(true)
    expect(secretEqualsAny('previous', secrets!)).toBe(true)
    expect(secretEqualsAny('other', secrets!)).toBe(false)
    expect(secretEqualsAny('', secrets!)).toBe(false)
    expect(secretEqualsAny('active', [])).toBe(false)
  })
})
