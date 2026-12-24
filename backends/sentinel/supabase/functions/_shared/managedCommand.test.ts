import { describe, it } from '@std/testing/bdd'
import { expect } from '@std/expect'
import {
  canonicalCommand,
  COMMAND_FIELDS,
  parseCommandEnvelope,
  verifyCommandSignature,
} from './managedCommand.ts'

const payload = new TextEncoder().encode('{"fixture":"firewall-policy-A"}')
const envelope = Object.freeze({
  key_id: 'fixture-key',
  command_id: 'command-a',
  tenant_id: 'tenant-a',
  asset_id: 'asset-a',
  enrollment_id: 'enrollment-a',
  actor_id: 'actor-a',
  grant_id: 'grant-a',
  approval_id: 'approval-a',
  capability: 'host_firewall',
  policy_version: '1',
  parameters_sha256: '50f3ca301706596f8f08af76f2b5b50ce8a44550fe60afdb1c07d1ca50010371',
  issued_at: '1000',
  expires_at: '1300',
})
const publicKey = '03a107bff3ce10be1d70dd18e74bc09967e4d6309ba50d5f1ddc8664125531b8'
const signature =
  '27e02f4a04eec9ad98083bd90aab1ebea9c3c2d5e1b53aac0c9d5d3cd2184b8eecbf8241c2906f33bc048d86a7a7747a8e662fc499561220138c1852c2b7dc02'
const canonicalHex =
  '4455544956412d53454e54494e454c2d434f4d4d414e442d56310a666978747572652d6b65790a636f6d6d616e642d610a74656e616e742d610a61737365742d610a656e726f6c6c6d656e742d610a6163746f722d610a6772616e742d610a617070726f76616c2d610a686f73745f6669726577616c6c0a310a353066336361333031373036353936663866303861663736663262356235306365386134343535306665363061666462316330376431636135303031303337310a313030300a313330300a'
const commandDigest = 'f5d917daf9b9dacb9d98c7c975cda31a6550abe64ad6dec4645532fd5a08dd3b'

const hex = (bytes: Uint8Array) =>
  Array.from(bytes).map((byte) => byte.toString(16).padStart(2, '0')).join('')
const verify = (
  now = 1100,
  value: unknown = envelope,
  key = publicKey,
  sig = signature,
  body = payload,
) => verifyCommandSignature(value, body, sig, key, now)

describe('managed command canonical verifier', () => {
  it('verifies the fixed cross-runtime Ed25519 vector and command digest', async () => {
    const verified = await verify()
    expect(verified).not.toBeNull()
    expect(hex(verified!.canonical)).toBe(canonicalHex)
    expect(verified!.commandDigest).toBe(commandDigest)
  })

  it('canonicalizes fields in schema order, not object insertion order', () => {
    const reversed = Object.fromEntries(Object.entries(envelope).reverse())
    expect(hex(canonicalCommand(reversed)!)).toBe(canonicalHex)
  })

  it('rejects tampering with every signed field', async () => {
    const changed: Record<string, string> = {
      key_id: 'key-b',
      command_id: 'command-b',
      tenant_id: 'tenant-b',
      asset_id: 'asset-b',
      enrollment_id: 'enrollment-b',
      actor_id: 'actor-b',
      grant_id: 'grant-b',
      approval_id: 'approval-b',
      capability: 'disk_encryption',
      policy_version: '2',
      parameters_sha256: 'a'.repeat(64),
      issued_at: '1001',
      expires_at: '1299',
    }
    for (const field of COMMAND_FIELDS) {
      expect(await verify(1100, { ...envelope, [field]: changed[field] })).toBeNull()
    }
  })

  it('rejects a wrong payload, key or signature', async () => {
    expect(await verify(1100, envelope, publicKey, signature, new TextEncoder().encode('modified')))
      .toBeNull()
    expect(await verify(1100, envelope, '02'.repeat(32))).toBeNull()
    expect(await verify(1100, envelope, publicKey, `0${signature.slice(1)}`)).toBeNull()
    expect(await verify(1100, envelope, publicKey, signature.slice(0, -2))).toBeNull()
  })

  it('uses a half-open integer freshness interval', async () => {
    for (const now of [999, 1300, 1301, Number.NaN, 1000.5]) {
      expect(await verify(now)).toBeNull()
    }
    expect(await verify(1000)).not.toBeNull()
    expect(await verify(1299)).not.toBeNull()
  })

  it('rejects schema ambiguity, non-ASCII separators and excess lifetime', () => {
    const invalid = [
      { tenant_id: 'tenant\nother' },
      { tenant_id: 'tenant\n' },
      { tenant_id: 'é' },
      { policy_version: '01' },
      { policy_version: 1 },
      { expires_at: '1301' },
      { expires_at: '1000' },
      { capability: 'unknown' },
      { extra: 'field' },
    ]
    for (const change of invalid) {
      expect(parseCommandEnvelope({ ...envelope, ...change })).toBeNull()
    }
    const missing = { ...envelope, grant_id: undefined } as Record<string, unknown>
    delete missing.grant_id
    expect(parseCommandEnvelope(missing)).toBeNull()
    expect(parseCommandEnvelope(null)).toBeNull()
    expect(parseCommandEnvelope([])).toBeNull()
  })

  it('rejects malformed public keys, signatures and payload carriers', async () => {
    expect(await verify(1100, envelope, 'zz')).toBeNull()
    expect(await verify(1100, envelope, publicKey, 'zz')).toBeNull()
    expect(await verifyCommandSignature(envelope, payload.buffer, signature, publicKey, 1100))
      .toBeNull()
  })

  it('signature verification alone is not replay protection', async () => {
    expect(await verify()).not.toBeNull()
    expect(await verify()).not.toBeNull()
  })
})
