import { withCors } from '../_shared/cors.ts'
import { liveDeps } from '../_shared/deps.ts'
import { handle } from './router.ts'

Deno.serve(async (req) => {
  const deps = liveDeps()
  const res = deps ? await handle(req, deps) : new Response('server_misconfigured', { status: 500 })
  return withCors(req, res)
})
