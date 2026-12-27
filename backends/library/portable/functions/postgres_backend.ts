import postgres from 'postgres'

import type { SyncBackend } from '../../supabase/functions/library-sync/types.ts'
import type {
  ChunkRow,
  ErasureOperationRow,
  LibraryBackend,
  ManifestChunkRow,
  ManifestRow,
} from '../../supabase/functions/library-storage/types.ts'
import type { SweepBackend } from '../../supabase/functions/library-sweep/types.ts'
import { firstErrorMessage, RpcError } from '../../supabase/functions/_shared/rpc.ts'

type Sql = ReturnType<typeof postgres>

function parseSafeBigint(value: string): number {
  const result = Number(value)
  if (!Number.isSafeInteger(result)) {
    throw new Error(`PostgreSQL bigint is outside JavaScript's safe integer range: ${value}`)
  }
  return result
}

function parseTimestamp(value: string): string {
  const match = /^(\d{4}-\d{2}-\d{2}) (\d{2}:\d{2}:\d{2}(?:\.\d+)?)([+-]\d{2})(?::?(\d{2}))?$/.exec(
    value,
  )
  if (!match) throw new Error(`invalid PostgreSQL timestamp: ${value}`)
  const isoText = `${match[1]}T${match[2]}${match[3]}:${match[4] ?? '00'}`
  const milliseconds = Date.parse(isoText)
  if (!Number.isFinite(milliseconds)) throw new Error(`invalid PostgreSQL timestamp: ${value}`)
  return new Date(milliseconds).toISOString()
}

function validRpcName(name: string): boolean {
  return /^shelf_[a-z0-9_]+$/.test(name)
}

function validParameterName(name: string): boolean {
  return /^p_[a-z0-9_]+$/.test(name)
}

async function sha256Hex(value: string): Promise<string> {
  const digest = await crypto.subtle.digest('SHA-256', new TextEncoder().encode(value))
  return [...new Uint8Array(digest)].map((byte) => byte.toString(16).padStart(2, '0')).join('')
}

function rpcError(error: unknown): RpcError {
  return new RpcError(firstErrorMessage(error))
}

/* Direct PostgreSQL implementation of the narrow backend surface used by the
   reference routers. It deliberately uses the same SQL functions as the
   Supabase compatibility adapter; endpoint code does not reimplement compare
   write, quota, lifecycle or receipt rules. */
export class PostgresLibraryBackend implements SyncBackend, LibraryBackend, SweepBackend {
  constructor(private readonly sql: Sql) {}

  async userId(token: string): Promise<string | null> {
    try {
      const tokenHash = await sha256Hex(token)
      const rows = await this.sql<Array<{ user_id: string }>>`
        select user_id
        from public.library_portable_tokens
        where token_hash = ${tokenHash}
          and revoked_at is null
          and (expires_at is null or expires_at > now())
        limit 1
      `
      return rows[0]?.user_id ?? null
    } catch {
      return null
    }
  }

  async deviceActive(userId: string, deviceId: string): Promise<boolean> {
    try {
      const rows = await this.sql<Array<{ device_id: string }>>`
        select device_id
        from public.shelf_devices
        where user_id = ${userId}
          and device_id = ${deviceId}
          and revoked_at is null
        limit 1
      `
      return rows.length === 1
    } catch (error) {
      throw rpcError(error)
    }
  }

  async erasureOperation(userId: string): Promise<ErasureOperationRow | null> {
    try {
      const rows = await this.sql<ErasureOperationRow[]>`
        select user_id, operation_id, stage, chunk_count, sealed_bytes
        from public.shelf_erasure_operations
        where user_id = ${userId}
        limit 1
      `
      return rows[0] ?? null
    } catch (error) {
      throw rpcError(error)
    }
  }

  async erasureOperationById(operationId: string): Promise<ErasureOperationRow | null> {
    try {
      const rows = await this.sql<ErasureOperationRow[]>`
        select user_id, operation_id, stage, chunk_count, sealed_bytes
        from public.shelf_erasure_operations
        where operation_id = ${operationId}
        limit 1
      `
      return rows[0] ?? null
    } catch (error) {
      throw rpcError(error)
    }
  }

  async rpc<T>(name: string, args: Record<string, unknown>): Promise<T> {
    if (!validRpcName(name)) throw new RpcError('invalid_rpc_name')
    const entries = Object.entries(args)
    for (const [parameter] of entries) {
      if (!validParameterName(parameter)) throw new RpcError('invalid_rpc_parameter')
    }
    const parameters = entries.map(([parameter], index) => `${parameter} => $${index + 1}`)
    const values = entries.map(([, value]) => value)
    const query = parameters.length
      ? `select * from public.${name}(${parameters.join(', ')})`
      : `select * from public.${name}()`
    try {
      const rows = await this.sql.unsafe(query, values as never[]) as Array<Record<string, unknown>>
      if (rows.length === 1) {
        const keys = Object.keys(rows[0])
        if (keys.length === 1 && keys[0] === name) return rows[0][name] as T
      }
      return rows as T
    } catch (error) {
      throw rpcError(error)
    }
  }

  async manifest(userId: string, manifestId: string): Promise<ManifestRow | null> {
    try {
      const rows = await this.sql<ManifestRow[]>`
        select manifest_id, item_id, expected_chunks, total_sealed_bytes, state, expires_at
        from public.shelf_manifests
        where user_id = ${userId}
          and manifest_id = ${manifestId}
        limit 1
      `
      return rows[0] ?? null
    } catch (error) {
      throw rpcError(error)
    }
  }

  async manifestChunk(
    userId: string,
    manifestId: string,
    chunkId: string,
  ): Promise<ManifestChunkRow | null> {
    try {
      const rows = await this.sql<ManifestChunkRow[]>`
        select chunk_id, sealed_bytes
        from public.shelf_manifest_chunks
        where user_id = ${userId}
          and manifest_id = ${manifestId}
          and chunk_id = ${chunkId}
        limit 1
      `
      return rows[0] ?? null
    } catch (error) {
      throw rpcError(error)
    }
  }

  async chunk(userId: string, chunkId: string): Promise<ChunkRow | null> {
    try {
      const rows = await this.sql<ChunkRow[]>`
        select chunk_id, object_key, sealed_bytes
        from public.shelf_chunks
        where user_id = ${userId}
          and chunk_id = ${chunkId}
        limit 1
      `
      return rows[0] ?? null
    } catch (error) {
      throw rpcError(error)
    }
  }

  async deletionPending(userId: string, chunkId: string): Promise<boolean> {
    return await this.rpc<boolean>('shelf_chunk_deletion_pending', {
      p_user_id: userId,
      p_chunk_id: chunkId,
    }) === true
  }

  async pendingDeletions(userId: string): Promise<number> {
    try {
      const rows = await this.sql<Array<{ count: number }>>`
        select count(*)::bigint as count
        from public.shelf_object_deletions
        where user_id = ${userId}
      `
      return rows[0]?.count ?? 0
    } catch (error) {
      throw rpcError(error)
    }
  }

  async pendingErasure(userId: string): Promise<
    {
      operation_id: string
      stage: 'objects_pending' | 'finished'
      chunk_count: number
      sealed_bytes: number
    } | null
  > {
    try {
      const rows = await this.sql<
        Array<{
          operation_id: string
          stage: 'objects_pending' | 'finished'
          chunk_count: number
          sealed_bytes: number
        }>
      >`
        select operation_id, stage, chunk_count, sealed_bytes
        from public.shelf_erasure_operations
        where user_id = ${userId}
          and stage = 'objects_pending'
        limit 1
      `
      return rows[0] ?? null
    } catch (error) {
      throw rpcError(error)
    }
  }

  async close(): Promise<void> {
    await this.sql.end()
  }
}

export function postgresBackend(connectionString: string): PostgresLibraryBackend {
  const sql = postgres(connectionString, {
    max: 4,
    connection: {
      DateStyle: 'ISO',
    },
    types: {
      int8: { from: [20], parse: parseSafeBigint },
      timestamp: { from: [1114], parse: parseTimestamp },
      timestamptz: { from: [1184], parse: parseTimestamp },
    },
  })
  return new PostgresLibraryBackend(sql)
}
