/* ADR-0037 canonical enrollment proof. The proof binds the exact tenant,
   asset, invitation, device-key fingerprint and invitation-token digest. The
   invitation token remains the enrollment authority; this proof only shows
   control of the device key being enrolled. */

import { type ExactBytes, sha256Hex } from './ed25519.ts'
import { hybridPublicKeyBytes, hybridSignatureBytes, verifyHybrid } from './hybridSignature.ts'

const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/
const HEX_64 = /^[0-9a-f]{64}$/
const DOMAIN = 'DUTIVA-SENTINEL-ENROLLMENT-V3'

export interface EnrollmentScope {
  organization: string
  asset: string
  invitation: string
}

export interface VerifiedEnrollmentProof {
  keyFingerprint: string
  publicKeyHex: string
  tokenDigest: string
}

export function enrollmentMessage(
  scope: unknown,
  keyFingerprint: unknown,
  tokenDigest: unknown,
): ExactBytes | null {
  const record = scope as EnrollmentScope | null
  if (
    !record || !UUID.test(record.organization) || !UUID.test(record.asset) ||
    !UUID.test(record.invitation) || typeof keyFingerprint !== 'string' ||
    !HEX_64.test(keyFingerprint) || typeof tokenDigest !== 'string' || !HEX_64.test(tokenDigest)
  ) {
    return null
  }
  return new TextEncoder().encode(
    [DOMAIN, record.organization, record.asset, record.invitation, keyFingerprint, tokenDigest, '']
      .join('\n'),
  )
}

export async function verifyEnrollmentProof(
  scope: unknown,
  token: unknown,
  publicKeyHex: unknown,
  signatureHex: unknown,
): Promise<VerifiedEnrollmentProof | null> {
  if (typeof token !== 'string' || !HEX_64.test(token) || typeof publicKeyHex !== 'string') {
    return null
  }
  const publicKey = hybridPublicKeyBytes(publicKeyHex)
  const signature = hybridSignatureBytes(signatureHex)
  if (!publicKey || !signature) return null
  const keyFingerprint = await sha256Hex(publicKey.composite)
  const tokenBytes = new Uint8Array(new TextEncoder().encode(token))
  const tokenDigest = await sha256Hex(tokenBytes)
  const message = enrollmentMessage(scope, keyFingerprint, tokenDigest)
  if (!message || !await verifyHybrid(publicKey, signature, message)) return null
  return { keyFingerprint, publicKeyHex, tokenDigest }
}
