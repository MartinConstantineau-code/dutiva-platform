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
import { readJsonObjectAtMost } from '../_shared/httpBody.ts'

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


/** Hard outer transport bound for erasure requests. Legitimate bodies are
    only an optional operation id; this is an edge-memory ceiling, not an
    input policy. */
export const PORTAL_ACCOUNT_REQUEST_LIMIT = 64 * 1024

const OPERATION_ID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i
const operationIdFrom = (value: unknown) => {
  const id = typeof value === 'string' ? value.trim() : ''
  return OPERATION_ID.test(id) ? id : null
}

type ErasureOperation = {
  operation_id: string
  erased_user_id: string
  status: 'account_deleted' | 'complete'
}

async function readOperation(db: any, operationId: string): Promise<ErasureOperation | null> {
  const { data, error } = await db
    .from('portal_erasure_operations')
    .select('operation_id,erased_user_id,status')
    .eq('operation_id', operationId)
    .maybeSingle()
  if (error) throw new Error(`erasure_operation_read:${error.message}`)
  return (data as ErasureOperation | null) ?? null
}

async function finishTrackedCleanup(db: any, userId: string, operationId: string | null) {
  const { data: cleanup, error: cleanupError } = await db
    .from('portal_erasure_cleanups')
    .select('sweep_until')
    .eq('erased_user_id', userId)
    .maybeSingle()
  if (cleanupError) return { ok: false, error: 'cleanup_receipt_read_failed' }
  return await finishWellnessErasureCleanup(
    db,
    userId,
    0,
    cleanup?.sweep_until == null ? undefined : String(cleanup.sweep_until),
    operationId == null
      ? undefined
      : async () => {
        const { error } = await db
          .from('portal_erasure_operations')
          .update({ status: 'complete', updated_at: new Date().toISOString() })
          .eq('erased_user_id', userId)
          .eq('operation_id', operationId)
        return error == null
      },
  )
}

const incomplete = () =>
  json({
    error: 'delete_incomplete',
    step: 'media',
    accountDeleted: true,
    recovery: 'server_cleanup_scheduled',
  }, 502)

async function resume(db: any, operation: ErasureOperation) {
  const done = await finishTrackedCleanup(db, operation.erased_user_id, operation.operation_id)
  return done.ok ? json({ deleted: true, replayed: true }) : incomplete()
}

export async function portalAccountHandler(
  req: Request,
  createDbClient: typeof createClient = createClient,
): Promise<Response> {
  if (req.method === 'OPTIONS') return new Response('ok', { headers: CORS })
  if (req.method !== 'POST') return json({ error: 'method not allowed' }, 405)

  const body = await readJsonObjectAtMost(req, PORTAL_ACCOUNT_REQUEST_LIMIT)
  if (body === null) return json({ error: 'request_too_large' }, 413)
  const operationId = body.operationId === undefined ? null : operationIdFrom(body.operationId)
  if (body.operationId !== undefined && operationId == null) {
    return json({ error: 'invalid_operation_id' }, 400)
  }
  const db = createDbClient(SUPABASE_URL, SUPABASE_SERVICE_ROLE_KEY)

  const authHeader = req.headers.get('authorization')
  // Explicit JWT — the global-headers authorization override breaks
  // GoTrue validation under current supabase-js@2 (verified live).
  const anon = createDbClient(SUPABASE_URL, SUPABASE_ANON_KEY)
  const { data: userData } = await anon.auth.getUser(
    (authHeader ?? '').replace(/^Bearer\s+/i, ''),
  )
  const user = userData.user

  if (operationId != null) {
    const operation = await readOperation(db, operationId)
    if (operation) {
      /* The random operation id is the retry credential after auth deletion.
         It permits only finishing the erasure receipt it names. */
      if (user && user.id !== operation.erased_user_id) return json({ error: 'forbidden' }, 403)
      if (operation.status === 'complete') return json({ deleted: true, replayed: true })
      return await resume(db, operation)
    }
  }
  if (!user) return json({ error: 'unauthorized' }, 401)

  // 1. Media before the irreversible database/account commit. The second
  // pass below catches a concurrent device upload admitted just before the
  // purge's table locks.
  const firstPass = await removeWellnessMediaPrefix(db, user.id)
  if (!firstPass.ok) return json({ error: firstPass.error ?? 'media_delete_failed' }, 500)

  // 2. Rows and the auth identity — one transaction, verified in SQL.
  const { error: eraseError } = await db.rpc('erase_member', {
    uid: user.id,
    p_operation_id: operationId,
  })
  if (eraseError) {
    /* A duplicate retry can lose the serialized auth-delete race after the
       winner committed. The operation receipt commits only inside the winner's
       transaction, so it is the proof that this is post-commit recovery. */
    if (operationId != null) {
      const operation = await readOperation(db, operationId)
      if (operation) return await resume(db, operation)
    }
    return json({ error: 'erase_failed' }, 500)
  }

  // 3. The durable receipt remains if bytes still cannot be removed. Never
  // call that successful erasure: the community sweep retries it.
  const secondPass = await finishTrackedCleanup(db, user.id, operationId)
  if (!secondPass.ok) return incomplete()

  return json({ deleted: true })
}
