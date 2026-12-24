/* Shared exact-byte helpers for the Sentinel canonical Ed25519 formats. */

export type ExactBytes = Uint8Array<ArrayBuffer>

export function hexBytes(value: unknown, bytes: number): ExactBytes | null {
  if (typeof value !== 'string' || !new RegExp(`^[0-9a-f]{${bytes * 2}}$`).test(value)) return null
  const out = new Uint8Array(bytes)
  for (let i = 0; i < bytes; i++) out[i] = parseInt(value.slice(i * 2, i * 2 + 2), 16)
  return out
}

export async function sha256Hex(bytes: ExactBytes): Promise<string> {
  return Array.from(new Uint8Array(await crypto.subtle.digest('SHA-256', bytes)))
    .map((byte) => byte.toString(16).padStart(2, '0')).join('')
}

export async function verifyEd25519(
  publicKeyBytes: ExactBytes,
  signature: ExactBytes,
  message: ExactBytes,
): Promise<boolean> {
  try {
    const key = await crypto.subtle.importKey('raw', publicKeyBytes, 'Ed25519', false, ['verify'])
    return await crypto.subtle.verify('Ed25519', key, signature, message)
  } catch {
    return false
  }
}
