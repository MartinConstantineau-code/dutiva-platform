/* Pure execution-recovery decisions for advisor-agent-action, kept separate
   from edge-runtime imports so the Vitest contract covers the exact rules the
   function uses. */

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
