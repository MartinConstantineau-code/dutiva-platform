/* Vercel Edge entry for the public newsroom (NEWSROOM.md). vercel.json
   rewrites the four newsroom address shapes here; everything else is in
   newsroom/handler.ts. Env: PRESS_SUPABASE_URL and PRESS_SUPABASE_ANON_KEY
   (the public anon key only, never a service key). */

import { handle } from '../newsroom/handler.ts'

export const config = { runtime: 'edge' }

type ProcessLike = { process?: { env?: Record<string, string | undefined> } }

export default function newsroom(request: Request): Promise<Response> {
  const env = (globalThis as ProcessLike).process?.env ?? {}
  return handle(request, {
    supabaseUrl: env.PRESS_SUPABASE_URL,
    anonKey: env.PRESS_SUPABASE_ANON_KEY,
  })
}
