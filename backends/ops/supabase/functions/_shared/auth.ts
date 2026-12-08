import type { Db, Deps } from './deps.ts'
import { bearer, fail, isUuid } from './http.ts'
import { type Module, MODULES, type Role, ROLES } from './reach.ts'

/* The caller of a member action: their JWT verified, then their membership
   of the request's `org_id` read through `ops_memberships()` with that same
   JWT — the database answers for `auth.uid()`, so what it says is what the
   RLS the module writes then run under will say. The role, a consultant's
   modules and the caller's member id come from the server, never the
   request. An expired member, and a member of a closing organization, is
   not a member (403 not_a_member). */

export interface Caller {
  userId: string
  token: string
  /** The caller's own client: RLS applies to every read and write. */
  db: Db
}

export interface Member extends Caller {
  orgId: string
  memberId: string
  role: Role
  /** A consultant's granted modules; empty for every other role. */
  modules: Module[]
}

export async function authenticate(req: Request, deps: Deps): Promise<Caller | Response> {
  const token = bearer(req)
  if (!token) return fail('not_signed_in', 401)
  const db = deps.userDb(token)
  try {
    const { data, error } = await db.auth.getUser(token)
    if (error || !data?.user?.id) return fail('not_signed_in', 401)
    return { userId: data.user.id, token, db }
  } catch {
    return fail('not_signed_in', 401)
  }
}

interface MembershipRow {
  organization_id?: unknown
  member_id?: unknown
  role?: unknown
  granted_modules?: unknown
  expired?: unknown
  closing?: unknown
}

/** 403 `not_a_member` unless the caller belongs to `orgId`, unexpired, in
    an organization that isn't closing. */
export async function requireMember(caller: Caller, orgId: unknown): Promise<Member | Response> {
  if (!isUuid(orgId)) return fail('org_id_required', 400)
  let rows: MembershipRow[]
  try {
    const { data, error } = await caller.db.rpc('ops_memberships', {})
    if (error || !Array.isArray(data)) return fail('membership_unavailable', 503)
    rows = data as MembershipRow[]
  } catch {
    return fail('membership_unavailable', 503)
  }
  const row = rows.find((r) => r.organization_id === orgId)
  if (!row || row.expired === true || row.closing === true) return fail('not_a_member', 403)
  const role = ROLES.find((r) => r === row.role)
  if (!role || !isUuid(row.member_id)) return fail('not_a_member', 403)
  const modules = Array.isArray(row.granted_modules)
    ? MODULES.filter((m) => (row.granted_modules as unknown[]).includes(m))
    : []
  return {
    ...caller,
    orgId,
    memberId: row.member_id,
    role,
    modules: role === 'consultant' ? modules : [],
  }
}
