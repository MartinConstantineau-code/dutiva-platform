import 'jsr:@supabase/functions-js/edge-runtime.d.ts'
import { createClient } from 'npm:@supabase/supabase-js@2'
import { readJsonObjectAtMost } from '../_shared/httpBody.ts'
import { makeCorsHeaders, withCors } from '../_shared/cors.ts'
import {
  completePersonalErasureOperations,
  finishPersonalErasureCleanup,
  removePersonalObjects,
} from '../_shared/personalErasureCleanup.ts'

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


const OPERATION_ID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i
const operationIdFrom = (value: unknown) => {
  const id = typeof value === 'string' ? value.trim() : ''
  return OPERATION_ID.test(id) ? id : null
}

type ErasureOperation = {
  operation_id: string
  erased_user_id: string
  status: 'started' | 'account_deleted' | 'complete'
}

async function readOperation(admin: any, operationId: string): Promise<ErasureOperation | null> {
  const { data, error } = await admin
    .from('personal_erasure_operations')
    .select('operation_id,erased_user_id,status')
    .eq('operation_id', operationId)
    .maybeSingle()
  if (error) throw new Error(`erasure_operation_read:${error.message}`)
  return (data as ErasureOperation | null) ?? null
}

const incomplete = () =>
  json({
    error: 'delete_incomplete',
    step: 'storage',
    accountDeleted: true,
    recovery: 'server_cleanup_scheduled',
  }, 502)

async function finishTrackedCleanup(admin: any, uid: string, operationId: string | null) {
  for (const bucket of ['support-attachments', 'health-journal-images']) {
    const { data: cleanup, error: cleanupError } = await admin
      .from('personal_erasure_cleanups')
      .select('sweep_until')
      .eq('erased_user_id', uid)
      .eq('bucket', bucket)
      .maybeSingle()
    if (cleanupError) return { ok: false, error: 'cleanup_receipt_read_failed' }
    const done = await finishPersonalErasureCleanup(
      admin,
      uid,
      bucket,
      0,
      cleanup?.sweep_until == null ? undefined : String(cleanup.sweep_until),
      async () =>
        await completePersonalErasureOperations(admin, uid, bucket, operationId ?? undefined),
    )
    if (!done.ok) return done
  }
  return { ok: true }
}

async function resume(admin: any, operation: ErasureOperation) {
  const done = await finishTrackedCleanup(admin, operation.erased_user_id, operation.operation_id)
  return done.ok ? json({ deleted: true, replayed: true }) : incomplete()
}

/* Hard outer transport bound for erasure requests. Legitimate bodies are
   only an optional operation id; this is an edge-memory ceiling, not input
   policy. */
export const DELETE_PERSONAL_ACCOUNT_REQUEST_LIMIT = 64 * 1024

export const deletePersonalAccountHandler = async (
  req: Request,
  createDbClient: typeof createClient = createClient,
) => {
  if (req.method === 'OPTIONS') return new Response('ok', { headers: corsHeaders(req) })
  if (req.method !== 'POST') return json({ error: 'Method not allowed' }, 405)

  const supabaseUrl = Deno.env.get('SUPABASE_URL')
  const anonKey = Deno.env.get('SUPABASE_ANON_KEY')
  const serviceRoleKey = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')
  if (!supabaseUrl || !anonKey || !serviceRoleKey) return json({ error: 'Server configuration missing' }, 500)

  const body = await readJsonObjectAtMost(req, DELETE_PERSONAL_ACCOUNT_REQUEST_LIMIT)
  if (body === null) return json({ error: 'request_too_large' }, 413)
  const operationId = body.operationId === undefined ? null : operationIdFrom(body.operationId)
  if (body.operationId !== undefined && operationId == null) {
    return json({ error: 'invalid_operation_id' }, 400)
  }
  const admin = createDbClient(supabaseUrl, serviceRoleKey)

  const authHeader = req.headers.get('Authorization') ?? ''
  const token = authHeader.replace(/^Bearer\s+/i, '')
  const anon = createDbClient(supabaseUrl, anonKey)
  const { data: userData, error: userError } = token
    ? await anon.auth.getUser(token)
    : { data: { user: null }, error: null }
  const user = userData?.user

  if (operationId != null) {
    const operation = await readOperation(admin, operationId)
    if (operation && operation.status !== 'started') {
      /* The random operation id is the retry credential after auth deletion.
         It permits only finishing the erasure receipt it names. */
      if (user && user.id !== operation.erased_user_id) return json({ error: 'forbidden' }, 403)
      if (operation.status === 'complete') return json({ deleted: true, replayed: true })
      return await resume(admin, operation)
    }
    if (operation && user?.id !== operation.erased_user_id) return json({ error: 'forbidden' }, 403)
  }
  if (userError || !user) return json({ error: 'Invalid user token' }, 401)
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

  if (operationId != null) {
    const { error } = await admin.from('personal_erasure_operations').insert({
      operation_id: operationId,
      erased_user_id: uid,
      status: 'started',
      updated_at: new Date().toISOString(),
    })
    if (error) {
      /* A pre-commit retry may legitimately meet its own receipt, but a
         receipt never changes the person it names. */
      const existing = await readOperation(admin, operationId)
      if (existing?.erased_user_id !== uid) return json({ error: 'operation_receipt_failed' }, 500)
    }
  }

  // Personal files first: storage does not cascade with auth.users. Support
  // tickets can remain as operational records with their requester identity
  // nulled, but files the person uploaded cannot.
  for (const bucket of ['support-attachments', 'health-journal-images']) {
    const firstPass = await removePersonalObjects(admin, bucket, uid)
    if (!firstPass.ok) return json({ error: 'delete_failed', table: 'storage.objects' }, 500)
  }

  // The auth delete's BEFORE DELETE trigger moves every public-schema row
  // in the same database transaction (migration 0274) and commits the two
  // minimal storage-cleanup receipts with it (0286). If Auth refuses or any
  // row update fails, the whole account delete rolls back together.
  const { error: authDeleteError } = await admin.auth.admin.deleteUser(uid)
  if (authDeleteError) {
    /* A duplicate retry can lose the serialized auth-delete race after the
       winner committed. Its operation receipt is the proof: finish that
       post-commit erasure rather than reporting a pre-commit failure. */
    if (operationId != null) {
      const operation = await readOperation(admin, operationId)
      if (operation && operation.status !== 'started') return await resume(admin, operation)
    }
    return json({ error: 'delete_failed', table: 'auth.users' }, 500)
  }

  // Sweep the deterministic uid prefixes again after the account commit: a
  // concurrent upload admitted just before the database locks is still
  // erased. Failure leaves the durable receipts for the daily purge worker
  // and is honestly reported as incomplete, never as deletion success.
  const secondPass = await finishTrackedCleanup(admin, uid, operationId)
  if (!secondPass.ok) return incomplete()
  return json({ deleted: true })
}

