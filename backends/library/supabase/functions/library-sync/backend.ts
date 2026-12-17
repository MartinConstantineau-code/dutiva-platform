import { createClient, type SupabaseClient } from '@supabase/supabase-js'
import { firstErrorMessage, RpcError } from '../_shared/rpc.ts'

export { RpcError }

export interface SyncBackend {
  userId(token: string): Promise<string | null>
  deviceActive(userId: string, deviceId: string): Promise<boolean>
  rpc<T>(name: string, args: Record<string, unknown>): Promise<T>
}

class SupabaseSyncBackend implements SyncBackend {
  constructor(
    private readonly admin: SupabaseClient,
    private readonly userDb: (token: string) => SupabaseClient,
  ) {}

  async userId(token: string): Promise<string | null> {
    try {
      const { data, error } = await this.userDb(token).auth.getUser(token)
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

  async rpc<T>(name: string, args: Record<string, unknown>): Promise<T> {
    const { data, error } = await this.admin.rpc(name, args)
    if (error) throw new RpcError(firstErrorMessage(error))
    return data as T
  }
}

export function liveBackend(): SyncBackend | null {
  const url = Deno.env.get('SUPABASE_URL')
  const service = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')
  const anon = Deno.env.get('SUPABASE_ANON_KEY')
  if (!url || !service || !anon) return null
  const opts = { auth: { persistSession: false, autoRefreshToken: false } }
  return new SupabaseSyncBackend(
    createClient(url, service, opts),
    (token) =>
      createClient(url, anon, {
        ...opts,
        global: { headers: { Authorization: `Bearer ${token}` } },
      }),
  )
}
