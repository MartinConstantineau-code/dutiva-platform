/* Server-side authority for assistant-driven organization mutations. The
   digest uses canonical JSON (object keys sorted at every depth), so the
   same proposal payload has exactly one identity regardless of key order. */

import type { Member } from './auth.ts'

export type ActionKind =
  | 'read'
  | 'organize'
  | 'remind'
  | 'draft'
  | 'record'
  | 'send'
  | 'money'
  | 'verdict'
export type AutonomyLevel = 'off' | 'suggest' | 'prepare' | 'act'

const RANK: Record<AutonomyLevel, number> = { off: 0, suggest: 1, prepare: 2, act: 3 }

export function canonicalJson(value: unknown): string {
  if (value === null || typeof value !== 'object') return JSON.stringify(value)
  if (Array.isArray(value)) return `[${value.map(canonicalJson).join(',')}]`
  const row = value as Record<string, unknown>
  return `{${
    Object.keys(row).sort().map((key) => `${JSON.stringify(key)}:${canonicalJson(row[key])}`).join(
      ',',
    )
  }}`
}

export async function sha256Hex(text: string): Promise<string> {
  const bytes = await crypto.subtle.digest('SHA-256', new TextEncoder().encode(text))
  return [...new Uint8Array(bytes)].map((b) => b.toString(16).padStart(2, '0')).join('')
}

export function ceilingLevel(ceiling: unknown, kind: ActionKind): AutonomyLevel {
  if (!ceiling || typeof ceiling !== 'object' || Array.isArray(ceiling)) return 'act'
  const value = (ceiling as Record<string, unknown>)[kind]
  return value === 'off' || value === 'suggest' || value === 'prepare' || value === 'act'
    ? value
    : 'act'
}

/** Filing or executing an approved organization mutation needs `prepare`;
    Sentinel has no autonomous server execution stage. */
export function ceilingAllows(
  ceiling: unknown,
  kind: ActionKind,
  _stage: 'proposal' | 'approved_execution',
): boolean {
  return RANK[ceilingLevel(ceiling, kind)] >= RANK.prepare
}

export interface OrgAuthority {
  role: string
  ceiling: unknown
  revision: string
}

/** Fresh authority, read with the caller's own JWT at the mutation decision:
    membership/role from `organization_members`, ceiling from `organizations`.
    A missing row or read failure fails closed. */
export async function orgAuthority(m: Member): Promise<OrgAuthority | null> {
  const [membership, org] = await Promise.all([
    m.db.from('organization_members').select('role').eq('organization_id', m.orgId).eq(
      'user_id',
      m.userId,
    ).maybeSingle(),
    m.db.from('organizations').select('agent_ceiling').eq('id', m.orgId).maybeSingle(),
  ])
  if (membership.error || !membership.data || org.error || !org.data) return null
  const role = String((membership.data as Record<string, unknown>).role ?? '')
  if (!['owner', 'admin', 'member'].includes(role)) return null
  const ceiling = (org.data as Record<string, unknown>).agent_ceiling ?? {}
  return {
    role,
    ceiling,
    revision: await sha256Hex(canonicalJson({ role, ceiling })),
  }
}

export function suggestionActionKind(kind: string, _payload: unknown): ActionKind {
  if (kind === 'memory') return 'draft'
  if (kind === 'risk_accept') return 'verdict'
  // Every estate mutation Sentinel reviews is a record the organization
  // sees, including a probe request: it is read-only at the target, but it
  // originates traffic and writes the probe audit.
  return 'record'
}

export async function suggestionDigest(parts: {
  orgId: string
  requestedBy: string | null
  kind: string
  actionKind: ActionKind
  payload: unknown
}): Promise<string> {
  return await sha256Hex(canonicalJson({
    organization_id: parts.orgId,
    requested_by: parts.requestedBy,
    kind: parts.kind,
    action_kind: parts.actionKind,
    payload: parts.payload,
  }))
}
