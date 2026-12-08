import { withCors } from '../_shared/cors.ts'
import { liveDeps } from '../_shared/deps.ts'
import { fail } from '../_shared/http.ts'
import { handle } from './router.ts'

Deno.serve(async (req) => {
  const deps = liveDeps()
  const res = deps ? await handle(req, deps) : fail('server_misconfigured', 500)
  return withCors(req, res)
})
