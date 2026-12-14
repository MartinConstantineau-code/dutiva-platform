/* The public file endpoint behind the newsroom. It is deliberately narrow:
   one exact object key, only while that key belongs to an asset currently
   shown in a newsroom, and never a listing or a signed URL. The bucket is
   private, so this function is the file's only public read. */

import type { Deps } from '../_shared/deps.ts'

const KEY = /^[0-9a-f-]{36}\/[0-9a-f-]{36}\/[0-9a-f-]{36}$/
const SECURITY: Record<string, string> = {
  'X-Content-Type-Options': 'nosniff',
  'Referrer-Policy': 'strict-origin-when-cross-origin',
  'Cache-Control': 'no-store',
}

export async function handle(req: Request, deps: Deps): Promise<Response> {
  if (req.method !== 'GET' && req.method !== 'HEAD') {
    return new Response('method_not_allowed', { status: 405, headers: SECURITY })
  }
  const key = new URL(req.url).searchParams.get('key') ?? ''
  if (!KEY.test(key)) return new Response('not_found', { status: 404, headers: SECURITY })

  const bucket = deps.env('PRESS_ASSETS_BUCKET') ?? 'press-assets'
  const orgId = key.split('/')[0]
  const { data: org, error: orgError } = await deps.admin.from('press_orgs')
    .select('id').eq('id', orgId).is('closing_requested_at', null).limit(1)
  if (orgError) return new Response('unavailable', { status: 500, headers: SECURITY })
  if (!Array.isArray(org) || org.length === 0) {
    return new Response('not_found', { status: 404, headers: SECURITY })
  }
  const { data: asset, error: readError } = await deps.admin.from('press_assets')
    .select('id').eq('storage_key', key).eq('newsroom_visible', true).limit(1)
  if (readError) return new Response('unavailable', { status: 500, headers: SECURITY })
  if (!Array.isArray(asset) || asset.length === 0) {
    return new Response('not_found', { status: 404, headers: SECURITY })
  }

  const { data, error } = await deps.admin.storage.from(bucket).download(key)
  if (error || !(data instanceof Blob)) {
    return new Response('not_found', { status: 404, headers: SECURITY })
  }
  const headers = new Headers(SECURITY)
  headers.set('Content-Type', data.type || 'application/octet-stream')
  headers.set('Content-Length', String(data.size))
  return new Response(req.method === 'HEAD' ? null : data, { status: 200, headers })
}
