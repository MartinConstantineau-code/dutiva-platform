import { createClient, type SupabaseClient } from '@supabase/supabase-js'

/* What an Ops function reaches outside itself, injected so the tests can
   drive the handlers over an in-memory fake (testing/fakeDb.ts):

   - `admin`: the service-role client. Used only where the function is the
     table's only writer or the work is the server's (Helm's messages,
     proposals, the agent's trail, Helm's own memories and one-use draft capabilities; the sweep's
     passes and run records; usage claims and telemetry; route lookup; the
     auth user's deletion) — never for a module write on a member's behalf.
   - `userDb(token)`: a client carrying the caller's JWT, so every read and
     every module write runs under the organization's RLS.
   - `fetch`: every outbound call. ops-ai makes exactly one kind: the model
     provider of the resolved route. Nothing else leaves (nothing transmits).
   - `now`: the clock, so the sweep's dates are testable. */

export type Db = SupabaseClient

export type FetchImpl = (input: string | URL, init?: RequestInit) => Promise<Response>

export interface Deps {
  env: (name: string) => string | undefined
  admin: Db
  userDb: (token: string) => Db
  fetch: FetchImpl
  now: () => Date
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
    now: () => new Date(),
  }
}
