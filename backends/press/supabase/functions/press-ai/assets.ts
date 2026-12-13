/* Press-kit files. The file itself is checked here from its bytes, never
   from a name or a client-supplied type: a logo or photo is PNG, JPEG or
   WebP, a fact sheet a PDF, each at most 5 MiB. The object is private at
   `<org>/<asset>/<random>`; only `press-file` serves it, and only while
   the row is shown in the newsroom. */

import type { Member } from '../_shared/auth.ts'
import type { Deps } from '../_shared/deps.ts'
import { fail, isUuid, json } from '../_shared/http.ts'

const MAX_FILE = 5 * 1024 * 1024
const MAX_BASE64 = Math.ceil(MAX_FILE / 3) * 4

type FileKind = { mime: string } | { error: string }

export function assetFileKind(kind: string, bytes: Uint8Array): FileKind {
  const png = bytes.length > 8 && bytes[0] === 0x89 && bytes[1] === 0x50 && bytes[2] === 0x4e &&
    bytes[3] === 0x47
  const jpeg = bytes.length > 3 && bytes[0] === 0xff && bytes[1] === 0xd8 && bytes[2] === 0xff
  const webp = bytes.length > 12 && bytes[0] === 0x52 && bytes[1] === 0x49 && bytes[2] === 0x46 &&
    bytes[3] === 0x46 && bytes[8] === 0x57 && bytes[9] === 0x45 && bytes[10] === 0x42 &&
    bytes[11] === 0x50
  const pdf = bytes.length > 5 && bytes[0] === 0x25 && bytes[1] === 0x50 && bytes[2] === 0x44 &&
    bytes[3] === 0x46 && bytes[4] === 0x2d
  const image = png ? 'image/png' : jpeg ? 'image/jpeg' : webp ? 'image/webp' : null
  if ((kind === 'logo' || kind === 'photo') && image) return { mime: image }
  if (kind === 'fact_sheet' && pdf) return { mime: 'application/pdf' }
  return { error: 'unsupported_file' }
}

function decodeBase64(text: string): Uint8Array | null {
  if (!/^[A-Za-z0-9+/]*={0,2}$/.test(text) || text.length % 4 !== 0) return null
  try {
    return Uint8Array.from(atob(text), (c) => c.charCodeAt(0))
  } catch {
    return null
  }
}

export async function uploadAsset(
  deps: Deps,
  m: Member,
  body: Record<string, unknown>,
): Promise<Response> {
  if (!isUuid(body.asset_id)) return fail('bad_asset_id', 400)
  if (typeof body.data !== 'string' || body.data.length === 0) return fail('empty_file', 400)
  if (body.data.length > MAX_BASE64) return fail('file_too_large', 400)
  const bytes = decodeBase64(body.data)
  if (!bytes || bytes.length === 0) return fail('unsupported_file', 400)
  if (bytes.length > MAX_FILE) return fail('file_too_large', 400)

  const { data: asset, error: readError } = await m.db.from('press_assets')
    .select('id, kind, storage_key, newsroom_visible')
    .eq('id', body.asset_id).eq('org_id', m.orgId).maybeSingle()
  if (readError) return fail('read_failed', 500)
  if (!asset) return fail('not_found', 404)
  const row = asset as {
    id: string
    kind: string
    storage_key: string | null
    newsroom_visible: boolean
  }
  if (row.newsroom_visible) return fail('published', 409)

  const file = assetFileKind(row.kind, bytes)
  if ('error' in file) return fail(file.error, 400)
  const key = `${m.orgId}/${row.id}/${crypto.randomUUID()}`
  const bucket = deps.env('PRESS_ASSETS_BUCKET') ?? 'press-assets'
  const { error: uploadError } = await deps.admin.storage.from(bucket).upload(key, bytes, {
    contentType: file.mime,
    upsert: false,
  })
  if (uploadError) return fail('file_write_failed', 500)

  const { data: updated, error: updateError } = await m.db.from('press_assets')
    .update({ storage_key: key })
    .eq('id', row.id).eq('org_id', m.orgId).is('storage_key', row.storage_key).select('id')
  if (updateError) {
    await deps.admin.storage.from(bucket).remove([key])
    return fail('write_failed', 500)
  }
  if (!Array.isArray(updated) || updated.length === 0) {
    // Two replacements raced: the one whose row write did not land removes
    // its own object rather than leaving private bytes orphaned.
    await deps.admin.storage.from(bucket).remove([key])
    return fail('sync_needed', 409)
  }
  if (row.storage_key && row.storage_key !== key) {
    // Replaced bytes are unlinked now; removing them is best effort because
    // the new row is already the truth.
    await deps.admin.storage.from(bucket).remove([row.storage_key])
  }
  return json({ storage_key: key })
}
