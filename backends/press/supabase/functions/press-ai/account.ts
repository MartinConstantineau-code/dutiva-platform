/* delete-account: the caller leaves Press entirely, without asking anyone
   (self-serve). Their own rows go — memories, chats, chat attachments (and
   the stored files), invitations carrying their address, memberships,
   profile — then the auth user, through the service role (the only client
   that may delete an auth user or a membership outside 0003's functions).
   Usage and cost ledgers keep their organization evidence with the person
   key blanked. The organizations' desk records stay: they are the
   organization's book, and `created_by` falls to null.

   Refused with `last_owner` while the caller is the only owner of an
   organization that still has other members (0003's rule: the last owner
   stays) — they name another owner first. An organization they are alone
   in keeps its records for now, but with no member left it closes and the
   sweep purges it after 30 days, as in HR. */

import type { Caller } from '../_shared/auth.ts'
import type { Deps } from '../_shared/deps.ts'
import { fail, json } from '../_shared/http.ts'

type R = Record<string, unknown>

export async function deleteAccount(deps: Deps, caller: Caller): Promise<Response> {
  const admin = deps.admin
  const uid = caller.userId

  // The serialized ownership decision comes first: a refusal costs none of
  // the person's rows, and a race cannot turn it back into a refusal after
  // something personal has already been destroyed. delete-account itself is
  // authenticated but not membership-gated, so a later failure still leaves
  // the person able to finish the deletion they asked for.
  const { data: access, error: accessError } = await admin.rpc('press_delete_account_access', {
    p_user: uid,
  })
  if (accessError) return fail('delete_failed', 500, { table: 'press_access' })
  const accessBody = (access ?? {}) as R
  if (accessBody.error === 'last_owner') {
    return fail('last_owner', 409, { org_ids: accessBody.org_ids ?? [] })
  }
  if (accessBody.ok !== true) return fail('delete_failed', 500, { table: 'press_access' })

  // An invitation is the person's address, whether still waiting or already
  // claimed; it is not part of the organization's desk record.
  const email = caller.email.trim().toLowerCase()
  const byClaim = await admin.from('press_invitations').delete().eq('claimed_by', uid)
  if (byClaim.error) return fail('delete_failed', 500, { table: 'press_invitations' })
  if (email !== '') {
    const byAddress = await admin.from('press_invitations').delete().eq('email', email)
    if (byAddress.error) return fail('delete_failed', 500, { table: 'press_invitations' })
  }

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
    ]
  ) {
    const { error: e } = await admin.from(table).delete().eq('user_id', uid)
    if (e) return fail('delete_failed', 500, { table })
  }
  // Usage evidence stays for the organization's aggregate caps and costs,
  // without the erased person key on it.
  for (const table of ['ai_usage_claims', 'ai_telemetry_events']) {
    const { error: e } = await admin.from(table).update({ user_id: null }).eq('user_id', uid)
    if (e) return fail('delete_failed', 500, { table })
  }
  await admin.from('profiles').delete().eq('id', uid)
  const { error: authError } = await admin.auth.admin.deleteUser(uid)
  if (authError) return fail('delete_failed', 500, { table: 'auth.users' })
  return json({ deleted: true })
}
