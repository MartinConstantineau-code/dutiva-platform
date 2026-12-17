/* Pure execution-recovery decisions for advisor-agent-action, kept separate
   from edge-runtime imports so the Vitest contract covers the exact rules the
   function uses. */

import {
  type ActionKind,
  ceilingAllows,
  roleWrites,
} from './agentAuthorization.ts'

export function executionLeaseInProgress(
  executionLeaseAt: unknown,
  nowMs: number,
  leaseMs = 5 * 60_000,
): boolean {
  if (typeof executionLeaseAt !== 'string' || executionLeaseAt === '') return false
  const at = new Date(executionLeaseAt).getTime()
  return !Number.isNaN(at) && nowMs - at < leaseMs
}

export function transientExecutionFailure(code: string): boolean {
  return ['read_failed', 'write_failed', 'invite_failed'].includes(code)
}

export function executionFailureHttpStatus(code: string, transient: boolean): number {
  if (code === 'not_found') return 404
  if (transient) return 502
  return 409
}

export type ApprovedExecutionAuthority = {
  role: string
  ceiling: unknown
  moduleAllowed: boolean
}

/** The authority barrier for a first execution claim and for every recovery
    lease after a crash or uncertain external effect. Recovery is allowed only
    while the same live membership, module, role ceiling and organization
    ceiling still authorize the write; a blocked recovery leaves the executing
    row for explicit reconciliation rather than silently rewriting it as a
    terminal failure. */
export function approvedExecutionAuthorityError(
  authority: ApprovedExecutionAuthority | null,
  toolId: string,
  actionKind: ActionKind,
): 'authority_unavailable' | 'not_allowed' | 'org_ceiling' | null {
  if (!authority || !authority.moduleAllowed || !roleWrites(toolId, authority.role)) {
    return authority ? 'not_allowed' : 'authority_unavailable'
  }
  if (!ceilingAllows(authority.ceiling, actionKind, 'approved_execution')) return 'org_ceiling'
  return null
}
