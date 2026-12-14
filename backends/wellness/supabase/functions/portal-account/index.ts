/**
 * portal-account — member-initiated erasure, self-serve.
 *
 * POST (member bearer token):
 *   1. remove the member's media (community-media/member/<uid>/) through
 *      the Storage API — files can't be deleted from SQL;
 *   2. erase_member(uid): every owned row (portal_*, community_*, notes,
 *      standing, letters, vectors), the moderation rows about their
 *      content, and the auth user in ONE transaction — never half-erased;
 *   3. sweep the deterministic media prefix again for a concurrent upload.
 * Storage is outside SQL, so erase_member commits a minimal durable cleanup
 * receipt. A post-commit storage failure is reported as incomplete and the
 * community worker retries it; success is never claimed early.
 * portal_invites is untouched: staff-managed, keyed by email.
 */
import { createClient } from 'npm:@supabase/supabase-js@2'
import {
  finishWellnessErasureCleanup,
  removeWellnessMediaPrefix,
} from '../_shared/erasureCleanup.ts'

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

  // 1. Media before the irreversible database/account commit. The second
  // pass below catches a concurrent device upload admitted just before the
  // purge's table locks.
  const firstPass = await removeWellnessMediaPrefix(db, user.id)
  if (!firstPass.ok) return json({ error: firstPass.error ?? 'media_delete_failed' }, 500)

  // 2. Rows and the auth identity — one transaction, verified in SQL.
  const { error: eraseError } = await db.rpc('erase_member', { uid: user.id })
  if (eraseError) return json({ error: 'erase_failed' }, 500)

  // 3. The durable receipt remains if bytes still cannot be removed. Never
  // call that successful erasure: the community sweep retries it.
  const secondPass = await finishWellnessErasureCleanup(db, user.id)
  if (!secondPass.ok) {
    return json({
      error: 'delete_incomplete',
      step: 'media',
      accountDeleted: true,
      recovery: 'server_cleanup_scheduled',
    }, 502)
  }

  return json({ deleted: true })
})
