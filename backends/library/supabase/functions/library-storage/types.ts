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

export interface AuthPrincipal {
  userId: string
  deviceId?: string
}

export interface LibraryBackend {
  userId(token: string): Promise<string | null>
  principal?(token: string): Promise<AuthPrincipal | null>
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
