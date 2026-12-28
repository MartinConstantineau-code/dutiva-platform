export interface SyncBackend {
  userId(token: string): Promise<string | null>
  deviceActive(userId: string, deviceId: string): Promise<boolean>
  rpc<T>(name: string, args: Record<string, unknown>): Promise<T>
}
