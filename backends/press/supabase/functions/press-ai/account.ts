/* delete-account: the caller leaves Press entirely, without asking anyone
   (self-serve). Their own rows go — memories, chats, chat attachments (and
   the stored files), memberships, profile — then the auth user, through
   the service role (the only client that may delete an auth user or a
   membership outside 0003's functions). The organizations' desk records
   stay: they are the organization's book, and `created_by` falls to null.

   Refused with `last_owner` while the caller is the only owner of an
   organization that still has other members (0003's rule: the last owner
   stays) — they name another owner first. An organization they are alone
   in keeps its records and is left with no members. */

import type { Caller } from '../_shared/auth.ts'
import type { Deps } from '../_shared/deps.ts'
import { fail, json } from '../_shared/http.ts'

type R = Record<string, unknown>

export async function deleteAccount(deps: Deps, caller: Caller): Promise<Response> {
  const admin = deps.admin
  const uid = caller.userId
  const { data: mine, error } = await admin.from('press_access').select('org_id, role').eq(
    'user_id',
    uid,
  )
  if (error) return fail('read_failed', 500)
  const blocked: string[] = []
  for (const a of (mine ?? []) as R[]) {
    if (a.role !== 'owner') continue
    const { data: team } = await admin.from('press_access').select('user_id, role').eq(
      'org_id',
      a.org_id as string,
    )
    const others = ((team ?? []) as R[]).filter((t) => t.user_id !== uid)
    if (others.length > 0 && !others.some((t) => t.role === 'owner')) blocked.push(String(a.org_id))
  }
  if (blocked.length > 0) return fail('last_owner', 409, { org_ids: blocked })

  const { data: files } = await admin.from('press_chat_attachments').select('storage_key').eq(
    'user_id',
    uid,
  )
  const keys = ((files ?? []) as R[]).map((f) => String(f.storage_key)).filter((k) => k !== '')
  if (keys.length > 0) {
    try {
      await admin.storage.from(deps.env('PRESS_ATTACHMENTS_BUCKET') ?? 'press-chat-attachments')
        .remove(keys)
    } catch { /* best-effort; the rows go regardless */ }
  }
  for (
    const table of [
      'press_chat_attachments',
      'press_chat_messages',
      'press_chat_threads',
      'press_memories',
      'press_access',
    ]
  ) {
    const { error: e } = await admin.from(table).delete().eq('user_id', uid)
    if (e) return fail('delete_failed', 500, { table })
  }
  await admin.from('profiles').delete().eq('id', uid)
  const { error: authError } = await admin.auth.admin.deleteUser(uid)
  if (authError) return fail('delete_failed', 500, { table: 'auth.users' })
  return json({ deleted: true })
}
