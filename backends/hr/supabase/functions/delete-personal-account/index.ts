import 'jsr:@supabase/functions-js/edge-runtime.d.ts'
import { createClient, type SupabaseClient } from 'npm:@supabase/supabase-js@2'
import { makeCorsHeaders, withCors } from '../_shared/cors.ts'

/**
 * delete-personal-account — the caller leaves HR/Careers without asking
 * anyone. Personal rows are erased inside the auth-user delete transaction
 * (migration 0271); organization-owned records stay with the organization,
 * with their actor references nulled by migration 0266. A candidate profile
 * and its applications go with the person.
 *
 * Refused with `last_owner` while the caller is the only active owner of
 * an organization that is not already closing: they name another owner or
 * request the organization's deletion first. Closing organizations purge
 * through the existing 30-day organization-deletion path.
 */

const corsHeaders = makeCorsHeaders()

function json(body: unknown, status = 200, headers: Record<string, string> = {}) {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...corsHeaders(), 'Content-Type': 'application/json', ...headers },
  })
}

type Membership = {
  organization_id: string
  role: string
  status: string
  access_expires_at: string | null
}

type OwnerRow = {
  user_id: string
  access_expires_at: string | null
}

// Storage objects are not database rows, so auth.users deletion cannot
// cascade them. Personal buckets are uid-prefixed; every object under that
// prefix belongs to the person, not an organization. Organization buckets
// are org-prefixed and are deliberately untouched.
async function keysUnder(admin: SupabaseClient, bucket: string, prefix: string): Promise<string[]> {
  const PAGE = 100
  const out: string[] = []
  const walk = async (folder: string) => {
    for (let offset = 0; ; offset += PAGE) {
      const { data, error } = await admin.storage.from(bucket).list(folder, { limit: PAGE, offset })
      if (error) throw new Error(`${bucket}/${folder}: ${error.message}`)
      for (const item of data ?? []) {
        if (item.id == null) {
          await walk(folder ? `${folder}/${item.name}` : item.name)
        } else {
          out.push(folder ? `${folder}/${item.name}` : item.name)
        }
      }
      if ((data ?? []).length < PAGE) break
    }
  }
  await walk(prefix)
  return out
}

async function removePersonalObjects(admin: SupabaseClient, bucket: string, uid: string) {
  let keys: string[] = []
  try {
    keys = await keysUnder(admin, bucket, uid)
  } catch (e) {
    // The legacy health bucket is absent where that wrong-product data was
    // never migrated. Its absence is not a deletion failure.
    if (bucket === 'health-journal-images') return
    throw e
  }
  for (let at = 0; at < keys.length; at += 100) {
    const batch = keys.slice(at, at + 100)
    const { error } = await admin.storage.from(bucket).remove(batch)
    if (error) throw new Error(`${bucket}: ${error.message}`)
  }
}

const handler = async (req: Request) => {
  if (req.method === 'OPTIONS') return new Response('ok', { headers: corsHeaders(req) })
  if (req.method !== 'POST') return json({ error: 'Method not allowed' }, 405)

  const supabaseUrl = Deno.env.get('SUPABASE_URL')
  const anonKey = Deno.env.get('SUPABASE_ANON_KEY')
  const serviceRoleKey = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')
  if (!supabaseUrl || !anonKey || !serviceRoleKey) return json({ error: 'Server configuration missing' }, 500)

  const authHeader = req.headers.get('Authorization') ?? ''
  if (!authHeader.startsWith('Bearer ')) return json({ error: 'Missing bearer token' }, 401)
  const token = authHeader.replace(/^Bearer\s+/i, '')
  const anon = createClient(supabaseUrl, anonKey)
  const { data: userData, error: userError } = await anon.auth.getUser(token)
  const user = userData?.user
  if (userError || !user) return json({ error: 'Invalid user token' }, 401)

  const admin = createClient(supabaseUrl, serviceRoleKey)
  const uid = user.id

  const { data: mine, error: membershipError } = await admin
    .from('organization_members')
    .select('organization_id, role, status, access_expires_at')
    .eq('user_id', uid)
  if (membershipError) return json({ error: 'membership_read_failed' }, 500)

  const blocked: string[] = []
  const now = Date.now()
  for (const membership of (mine ?? []) as Membership[]) {
    if (membership.role !== 'owner' || membership.status !== 'active') continue
    /* Expired access is not active access anywhere else in HR (0268). In
       particular an expired owner can no longer name a successor inside the
       product, so that row must not trap the person in the account either. */
    if (
      membership.access_expires_at &&
      new Date(membership.access_expires_at).getTime() <= now
    ) {
      continue
    }
    const orgId = membership.organization_id
    const [{ data: org }, { data: owners, error: ownersError }] = await Promise.all([
      admin.from('organizations').select('deletion_requested_at').eq('id', orgId).maybeSingle(),
      admin
        .from('organization_members')
        .select('user_id, access_expires_at')
        .eq('organization_id', orgId)
        .eq('role', 'owner')
        .eq('status', 'active'),
    ])
    if (ownersError) return json({ error: 'owner_read_failed' }, 500)
    const anotherOwner = ((owners ?? []) as OwnerRow[]).some((owner) =>
      owner.user_id !== uid &&
      (!owner.access_expires_at || new Date(owner.access_expires_at).getTime() > now)
    )
    const closing = Boolean((org as { deletion_requested_at?: string | null } | null)?.deletion_requested_at)
    if (!closing && !anotherOwner) blocked.push(orgId)
  }
  if (blocked.length > 0) return json({ error: 'last_owner', org_ids: blocked }, 409)

  // Personal files first: storage does not cascade with auth.users. Support
  // tickets can remain as operational records with their requester identity
  // nulled, but files the person uploaded cannot.
  try {
    await removePersonalObjects(admin, 'support-attachments', uid)
    await removePersonalObjects(admin, 'health-journal-images', uid)
  } catch (_) {
    return json({ error: 'delete_failed', table: 'storage.objects' }, 500)
  }

  // The auth delete's BEFORE DELETE trigger moves every public-schema row
  // in the same database transaction (migration 0271). If Auth refuses or
  // any row update fails, the whole account delete rolls back together.
  const { error: authDeleteError } = await admin.auth.admin.deleteUser(uid)
  if (authDeleteError) return json({ error: 'delete_failed', table: 'auth.users' }, 500)
  return json({ deleted: true })
}

Deno.serve(async (req) => {
  const res = await handler(req)
  return withCors(req, res)
})
