import { describe, expect, it } from 'vitest'
import { proposalAccessError } from '../_shared/proposalAccess.ts'

const base = {
  requested_by_user_id: 'user',
  status: 'pending',
  expires_at: '2026-12-15T00:00:00Z',
  payload_digest: 'digest',
}
const now = new Date('2026-12-08T00:00:00Z').getTime()

describe('proposal execution access boundary', () => {
  it('accepts only the bound actor, pending state, unexpired proposal and exact digest', () => {
    expect(proposalAccessError(base, 'user', 'digest', now)).toBeNull()
  })

  it('refuses another actor, replay, withdrawal, expiry and an altered payload', () => {
    expect(proposalAccessError(base, 'other', 'digest', now)).toBe('not_yours')
    expect(proposalAccessError({ ...base, status: 'consumed' }, 'user', 'digest', now)).toBe(
      'replayed',
    )
    expect(proposalAccessError({ ...base, status: 'failed' }, 'user', 'digest', now)).toBe(
      'replayed',
    )
    expect(proposalAccessError({ ...base, status: 'withdrawn' }, 'user', 'digest', now)).toBe(
      'not_pending',
    )
    expect(
      proposalAccessError({ ...base, expires_at: '2026-12-01T00:00:00Z' }, 'user', 'digest', now),
    ).toBe('stale_authority')
    expect(proposalAccessError(base, 'user', 'altered', now)).toBe('payload_mismatch')
  })
})
