import { liveDeps } from './backend.ts'
import { withCors } from '../_shared/cors.ts'
import { fail } from '../_shared/http.ts'
import { handle } from './router.ts'

Deno.serve(async (req) => {
  if (req.method === 'OPTIONS') return withCors(req, new Response(null, { status: 204 }))
  const deps = liveDeps()
  const res = deps ? await handle(req, deps) : fail('server_misconfigured', 500)
  return withCors(req, res)
})
