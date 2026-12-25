import { createClient, type SupabaseClient } from '@supabase/supabase-js'
import type { FetchImpl } from './publicUrl.ts'

/* What a Press function reaches outside itself, injected so the tests can
   drive the handlers over an in-memory fake (testing/fakeDb.ts):

   - `admin`: the service-role client. Used only where the function is the
     table's only writer or the work is the server's (the review queue's
     filing, the sweep's run records, usage claims and telemetry, route
     lookup, the auth user's deletion) — never for a desk write on a
     member's behalf.
   - `userDb(token)`: a client carrying the caller's JWT, so every desk
     read and write runs under the organization's RLS.
   - `fetch`: every outbound call (model providers, web search, feeds,
     pasted links). */

export type Db = SupabaseClient

export interface Deps {
  env: (name: string) => string | undefined
  admin: Db
  userDb: (token: string) => Db
  fetch: FetchImpl
}

export function liveDeps(): Deps | null {
  const url = Deno.env.get('SUPABASE_URL')
  const service = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')
  const anon = Deno.env.get('SUPABASE_ANON_KEY')
  if (!url || !service || !anon) return null
  const opts = { auth: { persistSession: false, autoRefreshToken: false } }
  return {
    env: (name) => Deno.env.get(name),
    admin: createClient(url, service, opts),
    userDb: (token) =>
      createClient(url, anon, {
        ...opts,
        global: { headers: { Authorization: `Bearer ${token}` } },
      }),
    fetch: (input, init) => fetch(input, { redirect: 'error', ...init }),
  }
}
