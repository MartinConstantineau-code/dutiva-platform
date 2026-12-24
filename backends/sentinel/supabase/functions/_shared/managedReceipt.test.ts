import { describe, it } from '@std/testing/bdd'
import { expect } from '@std/expect'
import {
  canonicalReceipt,
  parseReceiptEnvelope,
  RECEIPT_FIELDS,
  verifyReceiptSignature,
} from './managedReceipt.ts'

const envelope = Object.freeze({
  receipt_id: 'receipt-a',
  tenant_id: 'tenant-a',
  command_id: 'command-a',
  asset_id: 'asset-a',
  enrollment_id: 'enrollment-a',
  nonce: 'a'.repeat(64),
  outcome: 'succeeded',
  receipted_at: '1400',
})
const publicKey = 'ea4a6c63e29c520abef5507b132ec5f9954776aebebe7b92421eea691446d22c'
const signature =
  '8b297d5604486afc8a60b0aa75387d71c64b0a6ec8e348a2d030e35c31524acf124c12fece67908a0aa005a16c42aea4657c622e4b31fdb02bd030939318ca0d'
const canonicalHex =
  '4455544956412d53454e54494e454c2d524543454950542d56310a726563656970742d610a74656e616e742d610a636f6d6d616e642d610a61737365742d610a656e726f6c6c6d656e742d610a616161616161616161616161616161616161616161616161616161616161616161616161616161616161616161616161616161616161616161616161616161610a7375636365656465640a313430300a'
const receiptDigest = '7c4a94dc66a9230813eff23e9492190f0fb7d64aa8b804d78f31ff2828ea6e81'

const hex = (bytes: Uint8Array) =>
  Array.from(bytes).map((byte) => byte.toString(16).padStart(2, '0')).join('')
const verify = (value: unknown = envelope, key = publicKey, sig = signature) =>
  verifyReceiptSignature(value, sig, key)

describe('managed receipt canonical verifier', () => {
  it('verifies the fixed cross-runtime device Ed25519 vector and digest', async () => {
    const verified = await verify()
    expect(verified).not.toBeNull()
    expect(hex(verified!.canonical)).toBe(canonicalHex)
    expect(verified!.receiptDigest).toBe(receiptDigest)
  })

  it('canonicalizes fields in schema order, not object insertion order', () => {
    const reversed = Object.fromEntries(Object.entries(envelope).reverse())
    expect(hex(canonicalReceipt(reversed)!)).toBe(canonicalHex)
  })

  it('rejects tampering with every signed field', async () => {
    const changed: Record<string, string> = {
      receipt_id: 'receipt-b',
      tenant_id: 'tenant-b',
      command_id: 'command-b',
      asset_id: 'asset-b',
      enrollment_id: 'enrollment-b',
      nonce: 'b'.repeat(64),
      outcome: 'failed',
      receipted_at: '1401',
    }
    for (const field of RECEIPT_FIELDS) {
      expect(await verify({ ...envelope, [field]: changed[field] })).toBeNull()
    }
  })

  it('rejects a wrong key, signature or malformed carrier', async () => {
    expect(await verify(envelope, '02'.repeat(32))).toBeNull()
    expect(await verify(envelope, publicKey, `0${signature.slice(1)}`)).toBeNull()
    expect(await verify(envelope, publicKey, signature.slice(0, -2))).toBeNull()
    expect(await verify(envelope, 'zz')).toBeNull()
    expect(await verify(envelope, publicKey, 'zz')).toBeNull()
    expect(await verify(null)).toBeNull()
  })

  it('rejects schema ambiguity, non-ASCII separators and invalid outcomes', () => {
    const invalid = [
      { tenant_id: 'tenant\nother' },
      { tenant_id: 'é' },
      { receipted_at: '01' },
      { receipted_at: 1400 },
      { nonce: 'A'.repeat(64) },
      { outcome: 'verified' },
      { extra: 'field' },
    ]
    for (const change of invalid) {
      expect(parseReceiptEnvelope({ ...envelope, ...change })).toBeNull()
    }
    const missing = { ...envelope } as Record<string, unknown>
    delete missing.command_id
    expect(parseReceiptEnvelope(missing)).toBeNull()
    expect(parseReceiptEnvelope([])).toBeNull()
  })

  it('signature verification alone is neither replay protection nor verification', async () => {
    expect(await verify()).not.toBeNull()
    expect(await verify()).not.toBeNull()
  })
})
