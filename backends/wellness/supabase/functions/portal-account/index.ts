/**
 * portal-account — member-initiated erasure, self-serve.
 *
 * POST (member bearer token) → three steps, in this order:
 *   1. remove the member's media (community-media/member/<uid>/) through
 *      the Storage API — files can't be deleted from SQL;
 *   2. erase_member(uid): every owned row (portal_*, community_*, notes,
 *      standing, letters, vectors) plus the moderation rows about their
 *      content, in ONE transaction — never half-erased;
 *   3. delete the auth user.
 * Each step is safe to re-run, so a failure at any point can be retried.
 * portal_invites is untouched: staff-managed, keyed by email.
 */
import { createClient } from 'npm:@supabase/supabase-js@2'

const SUPABASE_URL = Deno.env.get('SUPABASE_URL')!
const SUPABASE_ANON_KEY = Deno.env.get('SUPABASE_ANON_KEY')!
const SUPABASE_SERVICE_ROLE_KEY = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!

const CORS = {
  'access-control-allow-origin': '*',
  'access-control-allow-headers': 'authorization, x-client-info, apikey, content-type',
}
const json = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), {
    status,
    headers: { ...CORS, 'content-type': 'application/json' },
  })

const MEDIA_BUCKET = 'community-media'

Deno.serve(async (req) => {
  if (req.method === 'OPTIONS') return new Response('ok', { headers: CORS })
  if (req.method !== 'POST') return json({ error: 'method not allowed' }, 405)

  const authHeader = req.headers.get('authorization')
  if (!authHeader) return json({ error: 'unauthorized' }, 401)

  // Explicit JWT — the global-headers authorization override breaks
  // GoTrue validation under current supabase-js@2 (verified live).
  const anon = createClient(SUPABASE_URL, SUPABASE_ANON_KEY)
  const { data: userData } = await anon.auth.getUser(
    authHeader.replace(/^Bearer\s+/i, ''),
  )
  const user = userData.user
  if (!user) return json({ error: 'unauthorized' }, 401)

  const db = createClient(SUPABASE_URL, SUPABASE_SERVICE_ROLE_KEY)

  // 1. Media. Paged list → remove; the prefix is the member's own.
  const prefix = `member/${user.id}`
  for (;;) {
    const { data: objects, error: listError } = await db.storage
      .from(MEDIA_BUCKET)
      .list(prefix, { limit: 100 })
    if (listError) return json({ error: 'media_list_failed' }, 500)
    if (!objects?.length) break
    const { error: rmError } = await db.storage
      .from(MEDIA_BUCKET)
      .remove(objects.map((o) => `${prefix}/${o.name}`))
    if (rmError) return json({ error: 'media_delete_failed' }, 500)
    if (objects.length < 100) break
  }

  // 2. Rows — one transaction.
  const { error: eraseError } = await db.rpc('erase_member', { uid: user.id })
  if (eraseError) return json({ error: 'erase_failed' }, 500)

  // 3. The account itself.
  const { error } = await db.auth.admin.deleteUser(user.id)
  if (error) return json({ error: 'account removal failed' }, 500)

  return json({ deleted: true })
})
