/* delete-account: the caller leaves Ops entirely, without asking anyone
   (self-serve). Their own rows go — Helm's attachments (rows and stored
   files), messages, threads and their own memories, their memberships
   (with them their notifications and proposals), their profile — then the
   auth user, through the service role (the only client that may delete an
   auth user or a membership outside 0003's functions). The organizations'
   records stay: they are the organization's book, and `created_by` falls to
   null.

   Refused with `last_owner` while the caller is the only owner of an open
   organization that still has other members (0003's rule: the last owner
   stays); they name another owner first. An organization they leave with no
   member at all can be reached by nobody, so it is closed as an owner would
   close it (0005): purged by the sweep 30 days later. */

import type { Caller } from '../_shared/auth.ts'
import type { Deps } from '../_shared/deps.ts'
import { fail, json } from '../_shared/http.ts'

type Row = Record<string, unknown>

export async function deleteAccount(deps: Deps, caller: Caller): Promise<Response> {
  const admin = deps.admin
  const uid = caller.userId
  const { data: mine, error } = await admin.from('organization_members').select(
    'id, organization_id, role',
  ).eq('user_id', uid)
  if (error) return fail('read_failed', 500)
  const memberships = (mine ?? []) as Row[]
  const blocked: string[] = []
  const emptied: string[] = []
  for (const a of memberships) {
    const org = String(a.organization_id)
    const [{ data: team }, { data: o }] = await Promise.all([
      admin.from('organization_members').select('user_id, role').eq('organization_id', org),
      admin.from('organizations').select('closing_requested_at').eq('id', org).maybeSingle(),
    ])
    const others = ((team ?? []) as Row[]).filter((t) => t.user_id !== uid)
    const closing = (o as Row | null)?.closing_requested_at != null
    if (others.length === 0) {
      if (!closing) emptied.push(org)
      continue
    }
    if (a.role === 'owner' && !closing && !others.some((t) => t.role === 'owner')) blocked.push(org)
  }
  if (blocked.length > 0) return fail('last_owner', 409, { org_ids: blocked })

  // The service role reads the account being erased: the caller token may
  // expire between authentication and this point, and erasure must not
  // silently leave an invitation's address behind.
  const { data: authUser, error: authUserError } = await admin.auth.admin.getUserById(uid)
  if (authUserError) return fail('read_failed', 500, { table: 'auth.users' })
  const email = String(authUser?.user?.email ?? '').trim().toLowerCase()
  if (email) {
    // An invitation carries the account's address whether or not it was
    // claimed. Erasure cannot leave that address behind in an organization's
    // door log; the membership and authored organization records are already
    // governed by their own retention rules.
    const { error: inviteError } = await admin.from('org_invites').delete().eq('email', email)
    if (inviteError) return fail('delete_failed', 500, { table: 'org_invites' })
  }

  const memberIds = memberships.map((a) => String(a.id))
  if (memberIds.length > 0) {
    const { data: files } = await admin.from('helm_chat_attachments').select('storage_path').in(
      'member_id',
      memberIds,
    )
    const keys = ((files ?? []) as Row[]).map((f) => String(f.storage_path ?? '')).filter((k) =>
      k !== ''
    )
    if (keys.length > 0) {
      try {
        await admin.storage.from(deps.env('OPS_ATTACHMENTS_BUCKET') ?? 'helm-chat-attachments')
          .remove(keys)
      } catch { /* best-effort; the rows go regardless */ }
    }
    for (
      const table of ['helm_chat_attachments', 'helm_messages', 'helm_threads', 'helm_memories']
    ) {
      const { error: e } = await admin.from(table).delete().in('member_id', memberIds)
      if (e) return fail('delete_failed', 500, { table })
    }
  }
  const { error: me } = await admin.from('organization_members').delete().eq('user_id', uid)
  if (me) return fail('delete_failed', 500, { table: 'organization_members' })
  const after = new Date(deps.now().getTime() + 30 * 86_400_000).toISOString()
  for (const org of emptied) {
    await admin.from('organizations').update({
      closing_requested_at: deps.now().toISOString(),
      closing_requested_by: null,
      purge_after: after,
    }).eq('id', org).is('closing_requested_at', null)
  }
  await admin.from('profiles').delete().eq('id', uid)
  const { error: authError } = await admin.auth.admin.deleteUser(uid)
  if (authError) return fail('delete_failed', 500, { table: 'auth.users' })
  return json({ deleted: true, closing_org_ids: emptied })
}
