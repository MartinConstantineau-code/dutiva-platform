import { readFileSync } from 'node:fs'
import { describe, expect, it } from 'vitest'
import { proposalAccessError } from '../_shared/proposalAccess.ts'
import {
  approvedExecutionAuthorityError,
  executionFailureHttpStatus,
  executionLeaseInProgress,
  transientExecutionFailure,
} from '../_shared/advisorExecution.ts'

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

  it('does not strand a claimed execution as permanently replayed before its receipt exists', () => {
    expect(proposalAccessError({ ...base, status: 'executing' }, 'user', 'digest', now)).toBeNull()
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

describe('proposal execution recovery decisions', () => {
  it('treats a fresh execution lease as in progress and an expired or absent lease as recoverable', () => {
    expect(executionLeaseInProgress('2026-12-14T23:59:00Z', Date.parse('2026-12-15T00:00:00Z')))
      .toBe(true)
    expect(executionLeaseInProgress('2026-12-14T23:54:00Z', Date.parse('2026-12-15T00:00:00Z')))
      .toBe(false)
    expect(executionLeaseInProgress(null, Date.parse('2026-12-15T00:00:00Z'))).toBe(false)
  })

  it('keeps uncertain external or database effects recoverable instead of writing a terminal failure', () => {
    expect(transientExecutionFailure('invite_failed')).toBe(true)
    expect(transientExecutionFailure('write_failed')).toBe(true)
    expect(transientExecutionFailure('key_conflict')).toBe(false)
    expect(executionFailureHttpStatus('invite_failed', true)).toBe(502)
    expect(executionFailureHttpStatus('key_conflict', false)).toBe(409)
  })
})

describe('approved execution authority barrier', () => {
  const authority = { role: 'member', ceiling: { record: 'prepare' }, moduleAllowed: true }

  it('permits only live role, module and organization-ceiling authority', () => {
    expect(approvedExecutionAuthorityError(authority, 'tasks.create', 'record')).toBeNull()
    expect(approvedExecutionAuthorityError(null, 'tasks.create', 'record')).toBe(
      'authority_unavailable',
    )
    expect(
      approvedExecutionAuthorityError({ ...authority, moduleAllowed: false }, 'tasks.create', 'record'),
    ).toBe('not_allowed')
    expect(
      approvedExecutionAuthorityError({ ...authority, role: 'viewer' }, 'tasks.create', 'record'),
    ).toBe('not_allowed')
    expect(
      approvedExecutionAuthorityError(
        { ...authority, ceiling: { record: 'suggest' } },
        'tasks.create',
        'record',
      ),
    ).toBe('org_ceiling')
  })

  it('runs before either a first execution claim or a crash-recovery lease in the handler', () => {
    const source = readFileSync(new URL('./index.ts', import.meta.url), 'utf8')
    const barrier = source.indexOf('const authorityError = approvedExecutionAuthorityError')
    const branch = source.indexOf("if (p.status === 'pending')")
    expect(barrier).toBeGreaterThan(-1)
    expect(branch).toBeGreaterThan(-1)
    expect(barrier).toBeLessThan(branch)
  })
})
