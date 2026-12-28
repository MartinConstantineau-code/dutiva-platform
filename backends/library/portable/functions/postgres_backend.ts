import postgres from 'postgres'

import type { AuthPrincipal, SyncBackend } from '../../supabase/functions/library-sync/types.ts'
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

async function sha256BytesHex(value: Uint8Array): Promise<string> {
  const copy = new Uint8Array(value)
  const digest = await crypto.subtle.digest('SHA-256', copy)
  return [...new Uint8Array(digest)].map((byte) => byte.toString(16).padStart(2, '0')).join('')
}

function decodeCredentialSecret(value: string): Uint8Array | null {
  if (!/^[A-Za-z0-9_-]{43}$/.test(value)) return null
  const base64 = value.replaceAll('-', '+').replaceAll('_', '/') + '='
  try {
    const binary = atob(base64)
    if (binary.length !== 32) return null
    return Uint8Array.from(binary, (char) => char.charCodeAt(0))
  } catch {
    return null
  }
}

export function pairingSecretBytes(value: string): Uint8Array | null {
  if (!/^DLP1-(?:[A-Z2-7]{4}-){7}[A-Z2-7]{4}$/.test(value)) return null
  const alphabet = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ234567'
  const text = value.slice(5).replaceAll('-', '')
  let bits = 0
  let bitCount = 0
  const output: number[] = []
  for (const char of text) {
    const digit = alphabet.indexOf(char)
    if (digit < 0) return null
    bits = (bits << 5) | digit
    bitCount += 5
    if (bitCount >= 8) {
      bitCount -= 8
      output.push((bits >> bitCount) & 0xff)
    }
  }
  if (output.length !== 20 || bitCount !== 0) return null
  return new Uint8Array(output)
}

function validHash(value: unknown): value is string {
  return typeof value === 'string' && /^[0-9a-f]{64}$/.test(value)
}

function validUuid(value: unknown): value is string {
  return typeof value === 'string' &&
    /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/.test(value)
}

function uniqueViolation(error: unknown): boolean {
  return typeof error === 'object' && error !== null &&
    (error as { code?: unknown }).code === '23505'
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
    const principal = await this.principal(token)
    return principal?.userId ?? null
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

  async principal(token: string): Promise<AuthPrincipal | null> {
    try {
      const secret = decodeCredentialSecret(token)
      if (!secret) return null
      const credentialHash = await sha256BytesHex(secret)
      const rows = await this.sql<Array<{ user_id: string; device_id: string }>>`
        select user_id, device_id
        from public.library_portable_credentials
        where credential_hash = ${credentialHash}
          and revoked_at is null
          and expires_at > now()
        limit 1
      `
      const row = rows[0]
      return row ? { userId: row.user_id, deviceId: row.device_id } : null
    } catch {
      return null
    }
  }

  private async claimPortableRate(userId: string, action: string): Promise<boolean> {
    const hourly = {
      create_pairing: 60,
      claim_pairing: 120,
      rotate_credential: 120,
    }[action]
    if (!hourly) return false
    const rows = await this.sql<Array<{ request_count: number }>>`
      insert into public.shelf_rate_windows(user_id, action, window_started_at, request_count)
      values (${userId}, ${action}, now(), 1)
      on conflict (user_id, action) do update set
        window_started_at = case
          when public.shelf_rate_windows.window_started_at + interval '1 hour' <= now()
            then now()
          else public.shelf_rate_windows.window_started_at
        end,
        request_count = case
          when public.shelf_rate_windows.window_started_at + interval '1 hour' <= now()
            then 1
          else public.shelf_rate_windows.request_count + 1
        end
      returning request_count
    `
    return (rows[0]?.request_count ?? hourly + 1) <= hourly
  }

  async createPairing(
    userId: string,
    deviceId: string,
    operationId: string,
    pairingHash: string,
  ): Promise<{ expiresAt: string; replayed: boolean }> {
    if (!validUuid(deviceId) || !validUuid(operationId) || !validHash(pairingHash)) {
      throw new RpcError('invalid_pairing')
    }
    try {
      const prior = await this.sql<
        Array<{
          pairing_hash: string
          created_by_device: string | null
          expires_at: string
        }>
      >`
        select pairing_hash, created_by_device, expires_at
        from public.library_portable_pairings
        where user_id = ${userId} and operation_id = ${operationId}
        limit 1
      `
      if (prior[0]) {
        if (prior[0].pairing_hash !== pairingHash || prior[0].created_by_device !== deviceId) {
          throw new RpcError('operation_conflict')
        }
        return { expiresAt: prior[0].expires_at, replayed: true }
      }
      if (!await this.claimPortableRate(userId, 'create_pairing')) {
        throw new RpcError('rate_limited')
      }
      return await this.sql.begin(async (sql) => {
        await sql`select 1 from public.shelf_accounts where user_id = ${userId} for update`
        const existing = await sql<
          Array<{
            pairing_hash: string
            created_by_device: string | null
            expires_at: string
          }>
        >`
          select pairing_hash, created_by_device, expires_at
          from public.library_portable_pairings
          where user_id = ${userId} and operation_id = ${operationId}
          limit 1
        `
        if (existing[0]) {
          if (
            existing[0].pairing_hash !== pairingHash || existing[0].created_by_device !== deviceId
          ) {
            throw new RpcError('operation_conflict')
          }
          return { expiresAt: existing[0].expires_at, replayed: true }
        }
        const inserted = await sql<Array<{ expires_at: string }>>`
          insert into public.library_portable_pairings(
            pairing_hash, user_id, operation_id, created_by_device, expires_at
          ) values (
            ${pairingHash}, ${userId}, ${operationId}, ${deviceId}, now() + interval '10 minutes'
          )
          returning expires_at
        `
        return { expiresAt: inserted[0].expires_at, replayed: false }
      })
    } catch (error) {
      if (error instanceof RpcError) throw error
      if (uniqueViolation(error)) throw new RpcError('operation_conflict')
      throw rpcError(error)
    }
  }

  async claimPairing(
    pairingSecret: string,
    deviceId: string,
    credentialHash: string,
    claimId: string,
  ): Promise<{ userId: string; replayed: boolean }> {
    const secret = pairingSecretBytes(pairingSecret)
    if (!secret || !validUuid(deviceId) || !validUuid(claimId) || !validHash(credentialHash)) {
      throw new RpcError('invalid_pairing')
    }
    const pairingHash = await sha256BytesHex(secret)
    try {
      const initial = await this.sql<
        Array<{
          user_id: string
          expired: boolean
          consumed_at: string | null
          claim_id: string | null
          claimed_device_id: string | null
          claimed_credential_hash: string | null
        }>
      >`
        select user_id, expires_at <= now() as expired, consumed_at, claim_id, claimed_device_id, claimed_credential_hash
        from public.library_portable_pairings
        where pairing_hash = ${pairingHash}
        limit 1
      `
      const first = initial[0]
      if (!first) throw new RpcError('pairing_not_found')
      if (first.consumed_at !== null) {
        if (
          first.claim_id === claimId &&
          first.claimed_device_id === deviceId &&
          first.claimed_credential_hash === credentialHash
        ) {
          return { userId: first.user_id, replayed: true }
        }
        if (first.claim_id === claimId) throw new RpcError('operation_conflict')
        throw new RpcError('pairing_consumed')
      }
      if (first.expired) throw new RpcError('pairing_expired')
      if (!await this.claimPortableRate(first.user_id, 'claim_pairing')) {
        throw new RpcError('rate_limited')
      }

      return await this.sql.begin(async (sql) => {
        const pairings = await sql<
          Array<{
            user_id: string
            expired: boolean
            consumed_at: string | null
            claim_id: string | null
            claimed_device_id: string | null
            claimed_credential_hash: string | null
          }>
        >`
          select user_id, expires_at <= now() as expired, consumed_at, claim_id, claimed_device_id, claimed_credential_hash
          from public.library_portable_pairings
          where pairing_hash = ${pairingHash}
          limit 1
          for update
        `
        const pairing = pairings[0]
        if (!pairing) throw new RpcError('pairing_not_found')
        if (pairing.consumed_at !== null) {
          if (
            pairing.claim_id === claimId &&
            pairing.claimed_device_id === deviceId &&
            pairing.claimed_credential_hash === credentialHash
          ) {
            return { userId: pairing.user_id, replayed: true }
          }
          if (pairing.claim_id === claimId) throw new RpcError('operation_conflict')
          throw new RpcError('pairing_consumed')
        }
        if (pairing.expired) throw new RpcError('pairing_expired')

        const priorClaims = await sql<
          Array<{ pairing_hash: string; device_id: string; credential_hash: string }>
        >`
          select pairing_hash, device_id, credential_hash
          from public.library_portable_claims
          where user_id = ${pairing.user_id} and claim_id = ${claimId}
          limit 1
        `
        if (priorClaims[0]) throw new RpcError('operation_conflict')
        const devices = await sql<Array<{ device_id: string }>>`
          select device_id from public.library_portable_credentials
          where user_id = ${pairing.user_id} and device_id = ${deviceId}
          limit 1
        `
        if (devices[0]) throw new RpcError('device_conflict')
        const hashes = await sql<Array<{ credential_hash: string }>>`
          select credential_hash from public.library_portable_credentials
          where credential_hash = ${credentialHash}
          limit 1
        `
        if (hashes[0]) throw new RpcError('credential_conflict')

        await sql`
          insert into public.library_portable_credentials(user_id, device_id, credential_hash)
          values (${pairing.user_id}, ${deviceId}, ${credentialHash})
        `
        await sql`
          insert into public.library_portable_claims(
            user_id, claim_id, pairing_hash, device_id, credential_hash
          ) values (
            ${pairing.user_id}, ${claimId}, ${pairingHash}, ${deviceId}, ${credentialHash}
          )
        `
        await sql`
          update public.library_portable_pairings
          set consumed_at = now(),
            claim_id = ${claimId},
            claimed_device_id = ${deviceId},
            claimed_credential_hash = ${credentialHash}
          where pairing_hash = ${pairingHash}
        `
        return { userId: pairing.user_id, replayed: false }
      })
    } catch (error) {
      if (error instanceof RpcError) throw error
      if (uniqueViolation(error)) throw new RpcError('operation_conflict')
      throw rpcError(error)
    }
  }

  async rotateCredential(
    userId: string,
    deviceId: string,
    operationId: string,
    nextCredentialHash: string,
  ): Promise<{ replayed: boolean }> {
    if (!validUuid(deviceId) || !validUuid(operationId) || !validHash(nextCredentialHash)) {
      throw new RpcError('invalid_rotation')
    }
    try {
      const prior = await this.sql<
        Array<{
          credential_hash: string
          rotation_operation_id: string | null
          rotation_next_hash: string | null
        }>
      >`
        select credential_hash, rotation_operation_id, rotation_next_hash
        from public.library_portable_credentials
        where user_id = ${userId} and device_id = ${deviceId}
        limit 1
      `
      if (prior[0]?.rotation_operation_id === operationId) {
        if (
          prior[0].rotation_next_hash !== nextCredentialHash ||
          prior[0].credential_hash !== nextCredentialHash
        ) {
          throw new RpcError('operation_conflict')
        }
        return { replayed: true }
      }
      if (!await this.claimPortableRate(userId, 'rotate_credential')) {
        throw new RpcError('rate_limited')
      }
      return await this.sql.begin(async (sql) => {
        const rows = await sql<
          Array<{
            credential_hash: string
            revoked_at: string | null
            expires_at: string
            expired: boolean
            rotation_operation_id: string | null
            rotation_next_hash: string | null
          }>
        >`
          select credential_hash, revoked_at, expires_at, expires_at <= now() as expired, rotation_operation_id, rotation_next_hash
          from public.library_portable_credentials
          where user_id = ${userId} and device_id = ${deviceId}
          limit 1
          for update
        `
        const row = rows[0]
        if (!row || row.revoked_at !== null || row.expired) {
          throw new RpcError('credential_inactive')
        }
        if (row.rotation_operation_id === operationId) {
          if (
            row.rotation_next_hash !== nextCredentialHash ||
            row.credential_hash !== nextCredentialHash
          ) {
            throw new RpcError('operation_conflict')
          }
          return { replayed: true }
        }
        const collision = await sql<Array<{ user_id: string }>>`
          select user_id from public.library_portable_credentials
          where credential_hash = ${nextCredentialHash}
          limit 1
        `
        if (collision[0]) throw new RpcError('credential_conflict')
        await sql`
          update public.library_portable_credentials
          set credential_hash = ${nextCredentialHash},
            rotated_at = now(),
            rotation_operation_id = ${operationId},
            rotation_next_hash = ${nextCredentialHash},
            expires_at = now() + interval '180 days'
          where user_id = ${userId} and device_id = ${deviceId}
        `
        return { replayed: false }
      })
    } catch (error) {
      if (error instanceof RpcError) throw error
      if (uniqueViolation(error)) throw new RpcError('operation_conflict')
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
