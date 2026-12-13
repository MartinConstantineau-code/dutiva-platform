/* Probe budget reservations. A probe attempt is written before the gate's
   budget read as a failed, still-running row, then updated to its verdict.
   Because the insert commits before the count, concurrent attempts are
   ordered by their audit rows: a later attempt sees the earlier one even
   though neither network contact has finished. A crash leaves an honest
   failed row, fail-closed for the budget window. */

import type { Db } from './deps.ts'

type Row = Record<string, unknown>

export interface ProbeReservation {
  id: string
  budget: { assetHour: number; orgDay: number }
}

/** Writes the attempt and reads the budget with this reservation itself
    subtracted. `row` names organization, asset, tier, target and actor. */
export async function reserveProbe(
  admin: Db,
  row: Row,
): Promise<{ reservation: ProbeReservation } | { error: string }> {
  const { data, error } = await admin.from('sentinel_probe_runs').insert({
    ...row,
    status: 'failed',
    detail: { phase: 'running' },
    duration_ms: null,
  }).select('id').single()
  if (error) return { error: error.message }
  const id = String((data as Row | null)?.id ?? '')
  if (!id) return { error: 'write_failed' }
  const { data: budget, error: budgetError } = await admin.rpc('sentinel_probe_budget', {
    p_org: row.organization_id,
    p_asset: row.asset_id,
    p_tier: row.tier,
  })
  if (budgetError) return { error: budgetError.message }
  const b = (budget ?? {}) as Row
  return {
    reservation: {
      id,
      budget: {
        assetHour: Math.max(0, Number(b.asset_hour ?? 0) - 1),
        orgDay: Math.max(0, Number(b.org_day ?? 0) - 1),
      },
    },
  }
}

/** Replaces the reservation with the attempt's verdict. */
export async function finishProbe(admin: Db, id: string, verdict: Row): Promise<void> {
  await admin.from('sentinel_probe_runs').update({
    ...verdict,
    detail: verdict.detail ?? {},
  }).eq('id', id)
}
