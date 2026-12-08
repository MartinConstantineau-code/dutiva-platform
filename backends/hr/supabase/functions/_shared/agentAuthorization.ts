/* Server-side authority for Advisor organization mutations. The digest uses
   canonical JSON (object keys sorted at every depth), so the same action
   payload has exactly one identity regardless of key order. */

import type { SupabaseClient } from 'npm:@supabase/supabase-js@2'

export type ActionKind =
  'read' | 'organize' | 'remind' | 'draft' | 'record' | 'send' | 'money' | 'verdict'
export type AutonomyLevel = 'off' | 'suggest' | 'prepare' | 'act'

const RANK: Record<AutonomyLevel, number> = { off: 0, suggest: 1, prepare: 2, act: 3 }

export function canonicalJson(value: unknown): string {
  if (value === null || typeof value !== 'object') return JSON.stringify(value)
  if (Array.isArray(value)) return `[${value.map(canonicalJson).join(',')}]`
  const row = value as Record<string, unknown>
  return `{${Object.keys(row)
    .sort()
    .map((key) => `${JSON.stringify(key)}:${canonicalJson(row[key])}`)
    .join(',')}}`
}

export async function sha256Hex(text: string): Promise<string> {
  const bytes = await crypto.subtle.digest('SHA-256', new TextEncoder().encode(text))
  return [...new Uint8Array(bytes)].map((b) => b.toString(16).padStart(2, '0')).join('')
}

export function ceilingLevel(ceiling: unknown, kind: ActionKind): AutonomyLevel {
  if (!ceiling || typeof ceiling !== 'object' || Array.isArray(ceiling)) return 'off'
  if (!Object.prototype.hasOwnProperty.call(ceiling, kind)) return 'act'
  const value = (ceiling as Record<string, unknown>)[kind]
  return value === 'off' || value === 'suggest' || value === 'prepare' || value === 'act'
    ? value
    : 'off'
}

/** Filing or executing an approved organization mutation needs `prepare`;
    HR has no autonomous server execution stage. */
export function ceilingAllows(
  ceiling: unknown,
  kind: ActionKind,
  _stage: 'proposal' | 'approved_execution',
): boolean {
  return RANK[ceilingLevel(ceiling, kind)] >= RANK.prepare
}

export function actionKindOf(toolId: string): ActionKind {
  return toolId === 'documents.send_for_signature' ? 'send' : 'record'
}

export function moduleOf(toolId: string): string {
  if (toolId.startsWith('tasks.')) return 'compliance'
  if (toolId.startsWith('communications.')) return 'communications'
  return 'documents'
}

const row = (v: unknown) => v as Record<string, unknown>

export interface AdvisorAuthority {
  role: string
  ceiling: unknown
  revision: string
  moduleAllowed: boolean
}

/** Fresh authority, read with the caller's own JWT at the mutation decision:
    active membership, unexpired consultant access, module scope and the
    organization ceiling. A missing row or read failure fails closed. */
export async function advisorAuthority(
  db: SupabaseClient,
  orgId: string,
  userId: string,
  module: string,
): Promise<AdvisorAuthority | null> {
  const [membership, org, moduleResult] = await Promise.all([
    db
      .from('organization_members')
      .select('role,status,access_expires_at,granted_modules')
      .eq('organization_id', orgId)
      .eq('user_id', userId)
      .maybeSingle(),
    db.from('organizations').select('agent_ceiling').eq('id', orgId).maybeSingle(),
    db.rpc('org_member_has_module', {
      check_org_id: orgId,
      check_user_id: userId,
      check_module: module,
    }),
  ])
  if (membership.error || !membership.data || org.error || !org.data || moduleResult.error)
    return null
  const m = row(membership.data)
  const role = String(m.role ?? '')
  if (
    !['owner', 'admin', 'manager', 'professional', 'member', 'consultant', 'viewer'].includes(role)
  ) {
    return null
  }
  if (m.status !== 'active') return null
  // A nullable timestamp is legitimate; a missing or malformed one is not.
  const expires = m.access_expires_at
  if (expires !== null) {
    if (typeof expires !== 'string') return null
    const expiry = Date.parse(expires)
    if (!Number.isFinite(expiry) || expiry <= Date.now()) return null
  }
  const ceiling = row(org.data).agent_ceiling
  if (!ceiling || typeof ceiling !== 'object' || Array.isArray(ceiling)) return null
  const moduleAllowed = moduleResult.data === true
  return {
    role,
    ceiling,
    moduleAllowed,
    revision: await sha256Hex(
      canonicalJson({
        role,
        module,
        moduleAllowed,
        accessExpiresAt: expires,
        grantedModules: m.granted_modules ?? [],
        ceiling,
      }),
    ),
  }
}

/** The agent layer's intrinsic role ceiling: organization record writes need
    at least a member, while document posture and the communication log need
    an owner/admin because their RLS and legal/audit effects do. Platform
    staff never count here: this is the actual organization_members row. */
export function roleWrites(toolId: string, role: string): boolean {
  const rank: Record<string, number> = {
    viewer: 0,
    consultant: 1,
    member: 2,
    professional: 3,
    manager: 4,
    admin: 5,
    owner: 6,
  }
  const at = rank[role] ?? -1
  if (toolId.startsWith('tasks.')) return at >= rank.member
  return role === 'owner' || role === 'admin'
}

export async function proposalDigest(parts: {
  orgId: string
  requestedByUserId: string
  toolId: string
  actionKind: ActionKind
  payload: unknown
}): Promise<string> {
  return await sha256Hex(
    canonicalJson({
      organization_id: parts.orgId,
      requested_by_user_id: parts.requestedByUserId,
      tool_id: parts.toolId,
      action_kind: parts.actionKind,
      payload: parts.payload,
    }),
  )
}
