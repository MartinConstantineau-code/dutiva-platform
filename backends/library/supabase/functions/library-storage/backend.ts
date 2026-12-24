import { createClient, type SupabaseClient } from '@supabase/supabase-js'
import { firstErrorMessage, RpcError } from '../_shared/rpc.ts'

/* Narrow database surface used by library-storage. The member JWT is used
   only to authenticate; ciphertext ledger writes are service-role RPCs because
   members deliberately have no direct write privilege. */

export interface ManifestRow {
  manifest_id: string
  item_id: string
  expected_chunks: number
  total_sealed_bytes: number
  state: 'open' | 'committed' | 'aborted'
  expires_at: string
}

export interface ManifestChunkRow {
  chunk_id: string
  sealed_bytes: number
}

export interface ChunkRow {
  chunk_id: string
  object_key: string
  sealed_bytes: number
}

export interface RpcFailure {
  message: string
}

export interface ErasureOperationRow {
  user_id: string
  operation_id: string
  stage: 'objects_pending' | 'finished'
  chunk_count: number
  sealed_bytes: number
}

export interface LibraryBackend {
  userId(token: string): Promise<string | null>
  deviceActive(userId: string, deviceId: string): Promise<boolean>
  erasureOperation(userId: string): Promise<ErasureOperationRow | null>
  erasureOperationById(operationId: string): Promise<ErasureOperationRow | null>
  rpc<T>(name: string, args: Record<string, unknown>): Promise<T>
  manifest(userId: string, manifestId: string): Promise<ManifestRow | null>
  manifestChunk(
    userId: string,
    manifestId: string,
    chunkId: string,
  ): Promise<ManifestChunkRow | null>
  chunk(userId: string, chunkId: string): Promise<ChunkRow | null>
  deletionPending(userId: string, chunkId: string): Promise<boolean>
  pendingDeletions(userId: string): Promise<number>
}

export class SupabaseLibraryBackend implements LibraryBackend {
  constructor(
    private readonly admin: SupabaseClient,
    private readonly userDb: (token: string) => SupabaseClient,
  ) {}

  async userId(token: string): Promise<string | null> {
    try {
      const db = this.userDb(token)
      const { data, error } = await db.auth.getUser(token)
      if (error || !data?.user?.id) return null
      return data.user.id
    } catch {
      return null
    }
  }

  async deviceActive(userId: string, deviceId: string): Promise<boolean> {
    const { data, error } = await this.admin
      .from('shelf_devices')
      .select('device_id')
      .eq('user_id', userId)
      .eq('device_id', deviceId)
      .is('revoked_at', null)
      .maybeSingle()
    if (error) throw new RpcError(firstErrorMessage(error))
    return data !== null
  }

  async erasureOperation(userId: string): Promise<ErasureOperationRow | null> {
    const { data, error } = await this.admin
      .from('shelf_erasure_operations')
      .select('user_id,operation_id,stage,chunk_count,sealed_bytes')
      .eq('user_id', userId)
      .maybeSingle()
    if (error) throw new RpcError(firstErrorMessage(error))
    return (data as ErasureOperationRow | null) ?? null
  }

  async erasureOperationById(operationId: string): Promise<ErasureOperationRow | null> {
    const { data, error } = await this.admin
      .from('shelf_erasure_operations')
      .select('user_id,operation_id,stage,chunk_count,sealed_bytes')
      .eq('operation_id', operationId)
      .maybeSingle()
    if (error) throw new RpcError(firstErrorMessage(error))
    return (data as ErasureOperationRow | null) ?? null
  }

  async rpc<T>(name: string, args: Record<string, unknown>): Promise<T> {
    const { data, error } = await this.admin.rpc(name, args)
    if (error) throw new RpcError(firstErrorMessage(error))
    return data as T
  }

  async manifest(userId: string, manifestId: string): Promise<ManifestRow | null> {
    const { data, error } = await this.admin
      .from('shelf_manifests')
      .select('manifest_id,item_id,expected_chunks,total_sealed_bytes,state,expires_at')
      .eq('user_id', userId)
      .eq('manifest_id', manifestId)
      .maybeSingle()
    if (error) throw new RpcError(firstErrorMessage(error))
    return (data as ManifestRow | null) ?? null
  }

  async manifestChunk(
    userId: string,
    manifestId: string,
    chunkId: string,
  ): Promise<ManifestChunkRow | null> {
    const { data, error } = await this.admin
      .from('shelf_manifest_chunks')
      .select('chunk_id,sealed_bytes')
      .eq('user_id', userId)
      .eq('manifest_id', manifestId)
      .eq('chunk_id', chunkId)
      .maybeSingle()
    if (error) throw new RpcError(firstErrorMessage(error))
    return (data as ManifestChunkRow | null) ?? null
  }

  async chunk(userId: string, chunkId: string): Promise<ChunkRow | null> {
    const { data, error } = await this.admin
      .from('shelf_chunks')
      .select('chunk_id,object_key,sealed_bytes')
      .eq('user_id', userId)
      .eq('chunk_id', chunkId)
      .maybeSingle()
    if (error) throw new RpcError(firstErrorMessage(error))
    return (data as ChunkRow | null) ?? null
  }

  async deletionPending(userId: string, chunkId: string): Promise<boolean> {
    return await this.rpc<boolean>('shelf_chunk_deletion_pending', {
      p_user_id: userId,
      p_chunk_id: chunkId,
    }) === true
  }

  async pendingDeletions(userId: string): Promise<number> {
    const { count, error } = await this.admin
      .from('shelf_object_deletions')
      .select('chunk_id', { count: 'exact', head: true })
      .eq('user_id', userId)
    if (error) throw new RpcError(firstErrorMessage(error))
    return count ?? 0
  }
}

export interface LiveBackendDeps {
  backend: LibraryBackend
  env: (name: string) => string | undefined
  fetch: (input: string | URL, init?: RequestInit) => Promise<Response>
  now: () => Date
}

export function liveDeps(): LiveBackendDeps | null {
  const url = Deno.env.get('SUPABASE_URL')
  const service = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')
  const anon = Deno.env.get('SUPABASE_ANON_KEY')
  if (!url || !service || !anon) return null
  const opts = { auth: { persistSession: false, autoRefreshToken: false } }
  const admin = createClient(url, service, opts)
  return {
    backend: new SupabaseLibraryBackend(
      admin,
      (token) =>
        createClient(url, anon, {
          ...opts,
          global: { headers: { Authorization: `Bearer ${token}` } },
        }),
    ),
    env: (name) => Deno.env.get(name),
    fetch: (input, init) => fetch(input, { redirect: 'error', ...init }),
    now: () => new Date(),
  }
}
