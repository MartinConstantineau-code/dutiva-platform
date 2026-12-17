import { liveDeps } from './backend.ts'
import { withCors } from '../_shared/cors.ts'
import { handle } from './router.ts'

const deps = liveDeps()
if (!deps) throw new Error('library live server configuration missing')
const port = Number(Deno.env.get('LIBRARY_LIVE_EDGE_PORT') ?? '43189')

Deno.serve({ hostname: '127.0.0.1', port }, async (req) => {
  if (req.method === 'OPTIONS') return withCors(req, new Response(null, { status: 204 }))
  return withCors(req, await handle(req, deps))
})
