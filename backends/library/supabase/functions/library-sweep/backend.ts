import { createClient, type SupabaseClient } from '@supabase/supabase-js'
import { firstErrorMessage, RpcError } from '../_shared/rpc.ts'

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

export class SupabaseSweepBackend implements SweepBackend {
  constructor(private readonly admin: SupabaseClient) {}

  async rpc<T>(name: string, args: Record<string, unknown>): Promise<T> {
    const { data, error } = await this.admin.rpc(name, args)
    if (error) throw new RpcError(firstErrorMessage(error))
    return data as T
  }

  async pendingErasure(userId: string): Promise<ErasureOperationRow | null> {
    const { data, error } = await this.admin
      .from('shelf_erasure_operations')
      .select('operation_id,stage,chunk_count,sealed_bytes')
      .eq('user_id', userId)
      .eq('stage', 'objects_pending')
      .maybeSingle()
    if (error) throw new RpcError(firstErrorMessage(error))
    return (data as ErasureOperationRow | null) ?? null
  }
}

export interface SweepDeps {
  backend: SweepBackend
  env: (name: string) => string | undefined
  fetch: (input: string | URL, init?: RequestInit) => Promise<Response>
  now: () => Date
}

export function liveDeps(): SweepDeps | null {
  const url = Deno.env.get('SUPABASE_URL')
  const service = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')
  if (!url || !service) return null
  return {
    backend: new SupabaseSweepBackend(createClient(url, service, {
      auth: { persistSession: false, autoRefreshToken: false },
    })),
    env: (name) => Deno.env.get(name),
    fetch: (input, init) => fetch(input, init),
    now: () => new Date(),
  }
}
