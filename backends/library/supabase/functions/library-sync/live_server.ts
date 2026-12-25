import { liveBackend } from './backend.ts'
import { withCors } from '../_shared/cors.ts'
import { handle } from './router.ts'

const backend = liveBackend()
if (!backend) {
  throw new Error('SUPABASE_URL, SUPABASE_SERVICE_ROLE_KEY and SUPABASE_ANON_KEY are required')
}
const port = Number(Deno.env.get('LIBRARY_SYNC_LIVE_EDGE_PORT') ?? '43191')

Deno.serve({ hostname: '127.0.0.1', port }, async (req) => {
  if (req.method === 'OPTIONS') return withCors(req, new Response(null, { status: 204 }))
  return withCors(req, await handle(req, { backend }))
})
