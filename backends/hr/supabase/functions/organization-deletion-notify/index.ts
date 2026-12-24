import 'jsr:@supabase/functions-js/edge-runtime.d.ts'
import { createClient } from 'npm:@supabase/supabase-js@2'
import { readJsonObjectAtMost } from '../_shared/httpBody.ts'
import { resendSend } from '../_shared/resendSend.ts'
import { secretEquals } from '../_shared/secretEqual.ts'
import {
  deletionLanguage,
  renderDeletionEmail,
  sendDeletionEmails,
} from '../_shared/organizationDeletionEmail.ts'

/**
 * Tells an organization's owners and admins that an owner asked to delete
 * it, or kept it (RET-REQ-022). Called by the database (migration 0250's
 * trigger, through pg_net) once the change has committed; the purge worker
 * sends the last one, "deleted", itself.
 *
 * Body: { organization_id, event: 'requested' | 'kept' }. The rest is read
 * here, never taken from the caller.
 */

function json(body: unknown, status = 200) {
  return new Response(JSON.stringify(body), {
    status,
    headers: { 'Content-Type': 'application/json' },
  })
}

/* Hard outer transport bound for deletion notices. Legitimate bodies are an
   organization id and one event; this is an edge-memory ceiling, not input
   policy. */
export const ORGANIZATION_DELETION_NOTIFY_REQUEST_LIMIT = 64 * 1024

const handler = async (req: Request) => {
  if (req.method !== 'POST') return json({ error: 'Method not allowed' }, 405)

  const supabaseUrl = Deno.env.get('SUPABASE_URL')
  const serviceRoleKey = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')
  if (!supabaseUrl || !serviceRoleKey) return json({ error: 'Server configuration missing' }, 500)

  // Only the database (its vault key is the service role's) may call this.
  const presented = (req.headers.get('Authorization') ?? '').replace(/^Bearer /, '')
  if (!secretEquals(presented, serviceRoleKey)) return json({ error: 'Forbidden' }, 403)

  const body = await readJsonObjectAtMost(req, ORGANIZATION_DELETION_NOTIFY_REQUEST_LIMIT)
  if (body === null) return json({ error: 'request_too_large' }, 413)
  const org = typeof body.organization_id === 'string' ? body.organization_id : ''
  const event = body.event === 'requested' || body.event === 'kept' ? body.event : null
  if (!org || !event) return json({ error: 'Bad request' }, 400)

  const apiKey = Deno.env.get('RESEND_API_KEY') ?? Deno.env.get('SUPPORT_EMAIL_PROVIDER_API_KEY')
  if (!apiKey) return json({ ok: true, skipped: true, reason: 'no_provider' })
  const from =
    Deno.env.get('ACCOUNT_EMAIL_FROM') ??
    Deno.env.get('SUPPORT_EMAIL_FROM') ??
    'Dutiva HR <noreply@dutiva.ca>'

  const admin = createClient(supabaseUrl, serviceRoleKey)
  const [{ data: row, error: rowError }, { data: emails, error: emailError }] = await Promise.all([
    admin
      .from('organizations')
      .select('name, default_language, deletion_requested_at, purge_after')
      .eq('id', org)
      .maybeSingle(),
    admin.rpc('_hr_org_admin_emails', { p_org_id: org }),
  ])
  if (rowError || emailError) return json({ error: (rowError ?? emailError)!.message }, 500)
  if (!row) return json({ ok: true, skipped: true, reason: 'gone' })
  // The state now, not the state asked about: a keep right after a request
  // sends only what is still true.
  const closing = row.deletion_requested_at !== null
  if ((event === 'requested') !== closing) {
    return json({ ok: true, skipped: true, reason: 'changed_since' })
  }

  const email = renderDeletionEmail({
    language: deletionLanguage(row.default_language),
    event,
    organizationName: String(row.name ?? ''),
    purgeAfter: row.purge_after,
  })
  const failed = await sendDeletionEmails(
    (to, subject, text) => resendSend(apiKey, from, { to, subject, text }),
    emails ?? [],
    email,
  )
  return json({ ok: failed.length === 0, failed }, failed.length > 0 ? 502 : 200)
}

Deno.serve(handler)
