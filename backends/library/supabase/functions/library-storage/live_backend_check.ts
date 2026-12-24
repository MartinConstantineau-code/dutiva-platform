import { assert, assertEquals } from '@std/assert'
import { createClient } from '@supabase/supabase-js'
import { SupabaseLibraryBackend } from './backend.ts'

const url = Deno.env.get('LIVE_SUPABASE_URL')
const service = Deno.env.get('LIVE_SERVICE_JWT')
if (!url || !service) throw new Error('LIVE_SUPABASE_URL and LIVE_SERVICE_JWT are required')

const USER = '00000000-0000-0000-0000-000000000001'
const ITEM = '00000000-0000-0000-0000-000000000202'
const DELETE_ITEM = '00000000-0000-0000-0000-000000000201'
const OP = '00000000-0000-0000-0000-000000000302'
const CHUNK_A = 'a'.repeat(64)
const CHUNK_B = 'b'.repeat(64)
const CHUNK_DELETE = 'd'.repeat(64)

const admin = createClient(url, service, {
  auth: { persistSession: false, autoRefreshToken: false },
})
const backend = new SupabaseLibraryBackend(admin, () => admin)

assertEquals(
  await backend.rpc<boolean>('shelf_claim_storage_rate', {
    p_user_id: USER,
    p_action: 'open_upload',
  }),
  true,
)
const manifestId = await backend.rpc<string>('shelf_open_upload', {
  p_user_id: USER,
  p_operation_id: OP,
  p_item_id: ITEM,
  p_expected_chunks: 2,
  p_total_sealed_bytes: 300,
})
assertEquals(typeof manifestId, 'string')
assertEquals(
  await backend.rpc<string>('shelf_open_upload', {
    p_user_id: USER,
    p_operation_id: OP,
    p_item_id: ITEM,
    p_expected_chunks: 2,
    p_total_sealed_bytes: 300,
  }),
  manifestId,
  'live exact retry returns the same manifest',
)

assertEquals(
  await backend.rpc<number>('shelf_add_manifest_chunks', {
    p_user_id: USER,
    p_manifest_id: manifestId,
    p_chunks: [
      { chunkId: CHUNK_A, sealedBytes: 100 },
      { chunkId: CHUNK_B, sealedBytes: 200 },
    ],
  }),
  2,
)

const manifest = await backend.manifest(USER, manifestId)
assertEquals(manifest?.item_id, ITEM)
assertEquals((await backend.manifestChunk(USER, manifestId, CHUNK_A))?.sealed_bytes, 100)

await backend.rpc('shelf_complete_chunk', {
  p_user_id: USER,
  p_manifest_id: manifestId,
  p_chunk_id: CHUNK_A,
  p_sealed_bytes: 100,
})
await backend.rpc('shelf_complete_chunk', {
  p_user_id: USER,
  p_manifest_id: manifestId,
  p_chunk_id: CHUNK_B,
  p_sealed_bytes: 200,
})
assertEquals((await backend.chunk(USER, CHUNK_A))?.object_key, `owner/${USER}/chunks/${CHUNK_A}`)
await backend.rpc('shelf_commit_manifest', { p_user_id: USER, p_manifest_id: manifestId })
assertEquals((await backend.manifest(USER, manifestId))?.state, 'committed')

assertEquals(await backend.deletionPending(USER, CHUNK_DELETE), false)
assertEquals(
  await backend.rpc<number>('shelf_prepare_item_chunk_deletion', {
    p_user_id: USER,
    p_item_id: DELETE_ITEM,
  }),
  1,
)
assertEquals(await backend.deletionPending(USER, CHUNK_DELETE), true)
const lease = crypto.randomUUID()
const claimed = await backend.rpc<Array<{ chunk_id: string; object_key: string }>>(
  'shelf_claim_object_deletions',
  { p_user_id: USER, p_lease_token: lease, p_limit: 2, p_lease_seconds: 120 },
)
assertEquals(claimed, [{
  chunk_id: CHUNK_DELETE,
  object_key: `owner/${USER}/chunks/${CHUNK_DELETE}`,
}])
assertEquals(await backend.pendingDeletions(USER), 1)
await backend.rpc('shelf_finish_object_deletion', {
  p_user_id: USER,
  p_chunk_id: CHUNK_DELETE,
  p_object_key: `owner/${USER}/chunks/${CHUNK_DELETE}`,
  p_lease_token: lease,
})
assertEquals(await backend.pendingDeletions(USER), 0)
assert((await backend.chunk(USER, CHUNK_A)) !== null, 'deduplicated committed chunks remain')

console.log('LIVE BACKEND POSTGREST PASSED')
