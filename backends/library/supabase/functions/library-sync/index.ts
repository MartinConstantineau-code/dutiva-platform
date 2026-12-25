import { liveBackend } from './backend.ts'
import { withCors } from '../_shared/cors.ts'
import { fail } from '../_shared/http.ts'
import { handle } from './router.ts'

Deno.serve((req) => {
  if (req.method === 'OPTIONS') return withCors(req, new Response(null, { status: 204 }))
  const backend = liveBackend()
  if (!backend) return withCors(req, fail('server_misconfigured', 500))
  return handle(req, { backend }).then((res) => withCors(req, res))
})
