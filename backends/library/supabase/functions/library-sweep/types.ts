export interface ErasureOperationRow {
  operation_id: string
  stage: 'objects_pending' | 'finished'
  chunk_count: number
  sealed_bytes: number
}

export interface SweepBackend {
  rpc<T>(name: string, args: Record<string, unknown>): Promise<T>
  pendingErasure(userId: string): Promise<ErasureOperationRow | null>
}
