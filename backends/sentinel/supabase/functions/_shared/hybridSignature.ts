/* ADR-0039 hybrid signature primitives: every Sentinel managed signature is
   Ed25519 AND ML-DSA-65 (FIPS 204) over the same canonical bytes. Verification
   requires both; stripping either fails closed. Key and signature carriers are
   the concatenation of the two exact byte strings, hex-encoded:

     public key: ed25519 (32 bytes) || ml-dsa-65 (1952 bytes) = 1984 bytes
     signature:  ed25519 (64 bytes) || ml-dsa-65 (3309 bytes) = 3373 bytes

   The composite is one opaque carrier so no surface can accidentally verify
   or store only one half. */

import { ml_dsa65 } from 'npm:@noble/post-quantum@0.8.1/ml-dsa.js'
import { type ExactBytes, hexBytes, verifyEd25519 } from './ed25519.ts'

export const HYBRID_PUBLIC_KEY_BYTES = 32 + 1952
export const HYBRID_SIGNATURE_BYTES = 64 + 3309
export const HYBRID_PUBLIC_KEY_HEX = /^[0-9a-f]{3968}$/
export const HYBRID_SIGNATURE_HEX = /^[0-9a-f]{6746}$/

export type HybridPublicKey = {
  readonly composite: ExactBytes
  readonly ed25519: ExactBytes
  readonly mlDsa: ExactBytes
}

export type HybridSignature = {
  readonly ed25519: ExactBytes
  readonly mlDsa: ExactBytes
}

export function hybridPublicKeyBytes(value: unknown): HybridPublicKey | null {
  const bytes = hexBytes(value, HYBRID_PUBLIC_KEY_BYTES)
  if (!bytes) return null
  return {
    composite: bytes,
    ed25519: new Uint8Array(bytes.slice(0, 32)),
    mlDsa: new Uint8Array(bytes.slice(32)),
  }
}

export function hybridSignatureBytes(value: unknown): HybridSignature | null {
  const bytes = hexBytes(value, HYBRID_SIGNATURE_BYTES)
  if (!bytes) return null
  return {
    ed25519: new Uint8Array(bytes.slice(0, 64)),
    mlDsa: new Uint8Array(bytes.slice(64)),
  }
}

/** Verifies BOTH halves against the same canonical bytes. Any exception,
    malformed input or single-half failure is a refusal, never a pass. */
export async function verifyHybrid(
  publicKey: HybridPublicKey,
  signature: HybridSignature,
  message: ExactBytes,
): Promise<boolean> {
  try {
    const ed = await verifyEd25519(publicKey.ed25519, signature.ed25519, message)
    if (!ed) return false
    return ml_dsa65.verify(signature.mlDsa, message, publicKey.mlDsa)
  } catch {
    return false
  }
}
