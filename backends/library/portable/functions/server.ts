import { postgresBackend } from './postgres_backend.ts'
import { handle as handlePairing } from './pairing.ts'
import { handle as handleSync } from '../../supabase/functions/library-sync/router.ts'
import { handle as handleStorage } from '../../supabase/functions/library-storage/router.ts'
import { handle as handleSweep } from '../../supabase/functions/library-sweep/router.ts'
import { withCors } from '../../supabase/functions/_shared/cors.ts'
import { fail, ok } from '../../supabase/functions/_shared/http.ts'

const connectionString = Deno.env.get('LIBRARY_PG_URL')
if (!connectionString) throw new Error('LIBRARY_PG_URL is required')

const backend = postgresBackend(connectionString)
const deps = {
  backend,
  env: (name: string) => Deno.env.get(name),
  fetch: (input: string | URL, init?: RequestInit) => fetch(input, { redirect: 'error', ...init }),
  now: () => new Date(),
}
const port = Number(Deno.env.get('LIBRARY_PORTABLE_PORT') ?? '43200')
const hostname = Deno.env.get('LIBRARY_PORTABLE_HOST') ?? '127.0.0.1'

Deno.serve({ hostname, port }, async (req, info) => {
  if (req.method === 'OPTIONS') return withCors(req, new Response(null, { status: 204 }))
  const path = new URL(req.url).pathname
  let res: Response
  if (path === '/health') {
    res = ok({ portable: true })
  } else if (path === '/pairing') {
    const remote = info.remoteAddr.transport === 'tcp' ? info.remoteAddr.hostname : 'unknown'
    res = await handlePairing(req, backend, remote)
  } else if (path === '/sync') {
    res = await handleSync(req, { backend })
  } else if (path === '/storage') {
    res = await handleStorage(req, deps)
  } else if (path === '/sweep') {
    res = await handleSweep(req, deps)
  } else {
    res = fail('not_found', 404)
  }
  return withCors(req, res)
})
