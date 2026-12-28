export interface AuthPrincipal {
  userId: string
  deviceId?: string
}

export interface SyncBackend {
  userId(token: string): Promise<string | null>
  principal?(token: string): Promise<AuthPrincipal | null>
  deviceActive(userId: string, deviceId: string): Promise<boolean>
  rpc<T>(name: string, args: Record<string, unknown>): Promise<T>
}
