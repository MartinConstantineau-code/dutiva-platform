import 'jsr:@supabase/functions-js/edge-runtime.d.ts'
import { createClient, type SupabaseClient } from 'npm:@supabase/supabase-js@2'
import { secretEquals } from '../_shared/secretEqual.ts'
import { processPersonalErasureCleanups } from '../_shared/personalErasureCleanup.ts'
import { resendSend } from '../_shared/resendSend.ts'
import {
  deletionLanguage,
  renderDeletionEmail,
  sendDeletionEmails,
} from '../_shared/organizationDeletionEmail.ts'

/**
 * Purges the organizations whose owners asked for deletion 30 days ago or
 * more (migration 0249). Runs daily (pg_cron -> this function).
 *
 * Files first, then rows: an organization's stored files sit under
 * `<organization id>/` in its buckets, and storage objects are removed
 * through the Storage API, never by deleting from storage.objects. Every
 * bucket is swept, so a bucket added later is never left behind. Only once
 * an organization's files are gone does purge_organization delete its rows
 * and the organization, so a failed run leaves it whole to retry tomorrow.
 *
 * Organizations under a legal hold are never due (the SQL decides).
 *
 * Once one is gone, its owners and admins are told (RET-REQ-022): their
 * addresses and its name are read before the rows go, and nothing is kept.
 */

const PAGE = 1000

function json(body: unknown, status = 200) {
  return new Response(JSON.stringify(body), {
    status,
    headers: { 'Content-Type': 'application/json' },
  })
}

/** Every object key under `prefix`, folders walked. */
async function keysUnder(admin: SupabaseClient, bucket: string, prefix: string): Promise<string[]> {
  const keys: string[] = []
  const folders = [prefix]
  while (folders.length > 0) {
    const folder = folders.pop()!
    for (let offset = 0; ; offset += PAGE) {
      const { data, error } = await admin.storage.from(bucket).list(folder, { limit: PAGE, offset })
      if (error) throw new Error(`${bucket}/${folder}: ${error.message}`)
      const items = data ?? []
      for (const item of items) {
        const path = `${folder}/${item.name}`
        // A folder has no id; a file has one.
        if (item.id === null) folders.push(path)
        else keys.push(path)
      }
      if (items.length < PAGE) break
    }
  }
  return keys
}

async function removeFiles(admin: SupabaseClient, org: string): Promise<number> {
  const { data: buckets, error } = await admin.storage.listBuckets()
  if (error) throw new Error(`buckets: ${error.message}`)
  let removed = 0
  for (const bucket of buckets ?? []) {
    const keys = await keysUnder(admin, bucket.id, org)
    for (let i = 0; i < keys.length; i += PAGE) {
      const batch = keys.slice(i, i + PAGE)
      const { error: removeError } = await admin.storage.from(bucket.id).remove(batch)
      if (removeError) throw new Error(`${bucket.id}: ${removeError.message}`)
      removed += batch.length
    }
  }
  return removed
}

const handler = async (req: Request) => {
  if (req.method !== 'POST') return json({ error: 'Method not allowed' }, 405)

  const supabaseUrl = Deno.env.get('SUPABASE_URL')
  const serviceRoleKey = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')
  if (!supabaseUrl || !serviceRoleKey) return json({ error: 'Server configuration missing' }, 500)

  // Only the schedule (its vault key is the service role's) may run this.
  const presented = (req.headers.get('Authorization') ?? '').replace(/^Bearer /, '')
  if (!secretEquals(presented, serviceRoleKey)) return json({ error: 'Forbidden' }, 403)

  const admin = createClient(supabaseUrl, serviceRoleKey)
  // Personal erasure receipts are privacy-critical recovery work. Finish
  // whatever the member-facing delete request could not before the ordinary
  // organization purge.
  const personalErasure = await processPersonalErasureCleanups(admin).catch(() => ({
    pending: 0,
    finished: 0,
    failed: 1,
  }))
  const { data: due, error: dueError } = await admin.rpc('organizations_due_for_purge')
  if (dueError) return json({ error: dueError.message }, 500)

  const apiKey = Deno.env.get('RESEND_API_KEY') ?? Deno.env.get('SUPPORT_EMAIL_PROVIDER_API_KEY')
  const from =
    Deno.env.get('ACCOUNT_EMAIL_FROM') ??
    Deno.env.get('SUPPORT_EMAIL_FROM') ??
    'Dutiva HR <noreply@dutiva.ca>'

  const purged: string[] = []
  const failed: { organization: string; error: string }[] = []
  for (const org of (due ?? []) as string[]) {
    try {
      // Who to tell, read while the rows still exist.
      const [{ data: row }, { data: emails }] = await Promise.all([
        admin.from('organizations').select('name, default_language').eq('id', org).maybeSingle(),
        admin.rpc('_hr_org_admin_emails', { p_org_id: org }),
      ])
      const files = await removeFiles(admin, org)
      const { error } = await admin.rpc('purge_organization', { p_organization_id: org })
      if (error) throw new Error(error.message)
      purged.push(org)
      console.log(`[purge-organizations] purged ${org} (${files} files)`)
      if (apiKey && row) {
        const email = renderDeletionEmail({
          language: deletionLanguage(row.default_language),
          event: 'purged',
          organizationName: String(row.name ?? ''),
        })
        const unsent = await sendDeletionEmails(
          (to, subject, text) => resendSend(apiKey, from, { to, subject, text }),
          emails ?? [],
          email,
        )
        // Logged as a count: the addresses are gone with the organization.
        if (unsent.length > 0) {
          console.error(`[purge-organizations] ${org}: ${unsent.length} email(s) not sent`)
        }
      }
    } catch (e) {
      const message = e instanceof Error ? e.message : String(e)
      failed.push({ organization: org, error: message })
      console.error(`[purge-organizations] ${org}: ${message}`)
    }
  }
  return json(
    { purged: purged.length, failed, personalErasure },
    failed.length > 0 || personalErasure.failed > 0 ? 500 : 200,
  )
}

Deno.serve(handler)
