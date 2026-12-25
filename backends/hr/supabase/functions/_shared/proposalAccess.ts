/* Pure access boundary for a server-filed Advisor proposal, kept separate
   from the edge-runtime imports so contract tests run in the repo's Vitest
   harness exactly as the function uses it. */

export type ProposalAccessRow = Record<string, unknown>

const str = (v: unknown) => (typeof v === 'string' ? v : '')

export function proposalAccessError(
  proposal: ProposalAccessRow,
  userId: string,
  digest: string,
  nowMs: number,
): string | null {
  if (proposal.requested_by_user_id !== userId) return 'not_yours'
  if (proposal.status === 'consumed' || proposal.status === 'failed') return 'replayed'
  if (proposal.status !== 'pending' && proposal.status !== 'executing') return 'not_pending'
  if (proposal.status === 'pending') {
    const expiresAt = str(proposal.expires_at)
    if (!expiresAt || new Date(expiresAt).getTime() <= nowMs) return 'stale_authority'
  }
  if (proposal.payload_digest !== digest) return 'payload_mismatch'
  return null
}
