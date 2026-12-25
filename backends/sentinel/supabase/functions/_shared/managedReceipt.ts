/* ADR-0037 canonical receipt envelope and device Ed25519 verification. A
   valid receipt is only the enrolled device's signed report; it is never
   independent proof that protection is active. */

import { type ExactBytes, sha256Hex } from './ed25519.ts'
import { hybridPublicKeyBytes, hybridSignatureBytes, verifyHybrid } from './hybridSignature.ts'

export const RECEIPT_FIELDS = [
  'receipt_id',
  'tenant_id',
  'command_id',
  'asset_id',
  'enrollment_id',
  'nonce',
  'outcome',
  'receipted_at',
] as const

export type ReceiptEnvelope = {
  readonly [K in (typeof RECEIPT_FIELDS)[number]]: string
}

const ID = /^[A-Za-z0-9_-]{1,128}$/
const HEX_64 = /^[0-9a-f]{64}$/
const INTEGER = /^[1-9][0-9]{0,14}$/
const OUTCOMES = new Set(['refused', 'succeeded', 'failed', 'partial', 'unknown'])
const DOMAIN = 'DUTIVA-SENTINEL-RECEIPT-V2'

export function parseReceiptEnvelope(value: unknown): ReceiptEnvelope | null {
  if (typeof value !== 'object' || value === null || Array.isArray(value)) return null
  const record = value as Record<string, unknown>
  if (Object.keys(record).length !== RECEIPT_FIELDS.length) return null
  for (const field of RECEIPT_FIELDS) {
    if (!Object.hasOwn(record, field) || typeof record[field] !== 'string') return null
    const text = record[field] as string
    const pattern = field === 'nonce' ? HEX_64 : field === 'receipted_at' ? INTEGER : ID
    if (!pattern.test(text) || /[\r\n]/.test(text)) return null
  }
  const envelope = Object.fromEntries(
    RECEIPT_FIELDS.map((field) => [field, record[field]]),
  ) as ReceiptEnvelope
  if (!OUTCOMES.has(envelope.outcome)) return null
  return envelope
}

/** Canonical ASCII LF-delimited bytes, or null for a malformed envelope. */
export function canonicalReceipt(value: unknown): ExactBytes | null {
  const envelope = parseReceiptEnvelope(value)
  if (!envelope) return null
  return new TextEncoder().encode(
    [DOMAIN, ...RECEIPT_FIELDS.map((field) => envelope[field]), ''].join('\n'),
  )
}

export interface VerifiedReceipt {
  envelope: ReceiptEnvelope
  canonical: ExactBytes
  receiptDigest: string
}

/** Canonical receipt digest before key selection. This is not verification;
    it only lets exact-retry lookup find the immutable row being retried. */
export async function unverifiedReceiptDigest(value: unknown): Promise<string | null> {
  const envelope = parseReceiptEnvelope(value)
  const canonical = envelope ? canonicalReceipt(envelope) : null
  return canonical ? await sha256Hex(canonical) : null
}

/** Verifies a device signature over the exact canonical receipt. A true
    result is evidence attributed to that device key only; it is not replay
    protection, current enrollment authority or independent verification. */
export async function verifyReceiptSignature(
  value: unknown,
  signatureHex: unknown,
  publicKeyHex: unknown,
): Promise<VerifiedReceipt | null> {
  const envelope = parseReceiptEnvelope(value)
  const canonical = envelope ? canonicalReceipt(envelope) : null
  const signature = hybridSignatureBytes(signatureHex)
  const publicKeyBytes = hybridPublicKeyBytes(publicKeyHex)
  if (!envelope || !canonical || !signature || !publicKeyBytes) return null
  if (!await verifyHybrid(publicKeyBytes, signature, canonical)) return null
  return { envelope, canonical, receiptDigest: await sha256Hex(canonical) }
}
