import type { Db, Deps } from './deps.ts'
import { bearer, fail, isUuid } from './http.ts'

/* The caller of a member action: their JWT verified, and their membership
   of the request's `org_id` checked through `is_press_member` with that
   same JWT — the database answers for `auth.uid()`, so the check is the
   RLS the desk writes will then run under. */

export interface Caller {
  userId: string
  email: string
  token: string
  /** The caller's own client: RLS applies to every read and write. */
  db: Db
}

export interface Member extends Caller {
  orgId: string
}

export async function authenticate(req: Request, deps: Deps): Promise<Caller | Response> {
  const token = bearer(req)
  if (!token) return fail('not_signed_in', 401)
  const db = deps.userDb(token)
  try {
    const { data, error } = await db.auth.getUser(token)
    if (error || !data?.user?.id) return fail('not_signed_in', 401)
    return { userId: data.user.id, email: data.user.email ?? '', token, db }
  } catch {
    return fail('not_signed_in', 401)
  }
}

/** 403 `not_a_member` unless the caller belongs to `orgId`. */
export async function requireMember(caller: Caller, orgId: unknown): Promise<Member | Response> {
  if (!isUuid(orgId)) return fail('org_id_required', 400)
  const { data, error } = await caller.db.rpc('is_press_member', { check_org: orgId })
  if (error) return fail('membership_unavailable', 503)
  if (data !== true) return fail('not_a_member', 403)
  return { ...caller, orgId }
}
