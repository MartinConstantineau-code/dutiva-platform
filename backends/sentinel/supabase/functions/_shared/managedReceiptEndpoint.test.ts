import { describe, it } from '@std/testing/bdd'
import { expect } from '@std/expect'
import {
  createManagedReceiptHandler,
  handleManagedReceipt,
  type ManagedReceiptDeps,
} from './managedReceiptEndpoint.ts'
import { minuteLimiter } from './managedVerifierTransport.ts'

const org = '00000000-0000-0000-0000-000000000001'
const command = '00000000-0000-0000-0000-000000000101'
const receipt = '00000000-0000-0000-0000-000000000201'
const envelope = Object.freeze({
  receipt_id: receipt,
  tenant_id: org,
  command_id: command,
  asset_id: '00000000-0000-0000-0000-000000000002',
  enrollment_id: '00000000-0000-0000-0000-000000000003',
  nonce: 'b'.repeat(64),
  outcome: 'succeeded',
  receipted_at: '1100',
})
const publicKey = 'ea4a6c63e29c520abef5507b132ec5f9954776aebebe7b92421eea691446d22c'
const fingerprint = 'fe812c12f3ab4ce6ac5db69ac352f906cb1b11ef43fb33e252ef7ff552263889'
const rotatedPublicKey = 'f'.repeat(64)
const rotatedFingerprint = 'af9613760f72635fbdb44a5a0a63c39f12af30f950a6ee5c971be188e89c4051'
const signature =
  '064fb5dac93d4ff2fd4220c7b945b7ccf2f0150d38cdcb43b5baa5bbebf33afe0035cdae2453a7be3a20ba73fe0665daa7ff9d58d028ad95cf60fd87c5fe1006'
const digest = '4ca1f0993f71733d2179cfb6a3d9e3563d75294ab674939e7ee5a86c239918ce'

type Call = { url: string; args: Record<string, unknown>; authorization: string | null }

function request(body: unknown): Request {
  return new Request('https://edge.example/', {
    method: 'POST',
    headers: { 'content-type': 'application/json' },
    body: typeof body === 'string' ? body : JSON.stringify(body),
  })
}

function receiptBody(changes: Record<string, unknown> = {}) {
  return { envelope, signature_hex: signature, ...changes }
}

function fixture(options: {
  deviceRows?: unknown
  exactRows?: unknown
  recorded?: unknown
  deviceStatus?: number
  exactStatus?: number
  recordStatus?: number
  rateResult?: unknown
  rateStatus?: number
} = {}) {
  const calls: Call[] = []
  const fetchImpl = (input: string | URL | Request, init?: RequestInit): Promise<Response> => {
    const url = String(input)
    const args = JSON.parse(String(init?.body ?? '{}')) as Record<string, unknown>
    calls.push({ url, args, authorization: new Headers(init?.headers).get('authorization') })
    if (url.endsWith('/rpc/sentinel_receipt_rate_limit')) {
      return Promise.resolve(
        new Response(
          JSON.stringify(options.rateResult === undefined ? true : options.rateResult),
          { status: options.rateStatus ?? 200 },
        ),
      )
    }
    if (url.endsWith('/rpc/sentinel_managed_receipt_device_key')) {
      return Promise.resolve(
        new Response(
          JSON.stringify(
            options.deviceRows ?? [{ public_key_hex: publicKey, key_fingerprint: fingerprint }],
          ),
          { status: options.deviceStatus ?? 200 },
        ),
      )
    }
    if (url.endsWith('/rpc/sentinel_managed_receipt_exact_key')) {
      return Promise.resolve(
        new Response(
          JSON.stringify(options.exactRows ?? []),
          { status: options.exactStatus ?? 200 },
        ),
      )
    }
    if (url.endsWith('/rpc/sentinel_managed_record_receipt')) {
      return Promise.resolve(
        new Response(
          JSON.stringify(options.recorded === undefined ? receipt : options.recorded),
          { status: options.recordStatus ?? 200 },
        ),
      )
    }
    return Promise.resolve(new Response('null', { status: 404 }))
  }
  const deps: ManagedReceiptDeps = {
    env: (name) =>
      ({
        SUPABASE_URL: 'https://db.example',
        SENTINEL_RECEIPT_VERIFIER_JWT: 'receipt-verifier-jwt',
      })[name],
    fetch: fetchImpl,
    now: () => 1_100_000,
  }
  return { calls, deps }
}

async function handle(body: unknown, options: Parameters<typeof fixture>[0] = {}) {
  const f = fixture(options)
  const res = await handleManagedReceipt(request(body), f.deps, minuteLimiter(10))
  return { res, calls: f.calls }
}

describe('managed receipt verification endpoint', () => {
  it('verifies and records through the narrow verifier role with exact receipt facts', async () => {
    const { res, calls } = await handle(receiptBody())
    expect(res.status).toBe(200)
    expect(await res.json()).toEqual({ status: 'recorded', receipt_id: receipt })
    expect(calls.map((call) => call.url.split('/rpc/')[1])).toEqual([
      'sentinel_managed_receipt_device_key',
      'sentinel_managed_record_receipt',
    ])
    expect(calls.map((call) => call.authorization)).toEqual([
      'Bearer receipt-verifier-jwt',
      'Bearer receipt-verifier-jwt',
    ])
    expect(calls[0].args).toEqual({ p_org: org, p_command: command })
    expect(calls[1].args).toEqual({
      p_org: org,
      p_command: command,
      p_receipt: receipt,
      p_nonce: envelope.nonce,
      p_receipt_digest: digest,
      p_outcome: 'succeeded',
      p_signature_hex: signature,
      p_device_key_fingerprint: fingerprint,
      p_receipted_at: '1970-01-01T00:18:20.000Z',
    })
  })

  it('refuses malformed schema, uppercase UUIDs, extras and bad signatures before lookup', async () => {
    const bodies = [
      '{',
      JSON.stringify({ ...receiptBody(), extra: true }),
      JSON.stringify(receiptBody({
        envelope: { ...envelope, command_id: 'A0000000-0000-0000-0000-000000000101' },
      })),
      JSON.stringify(receiptBody({ envelope: { ...envelope, extra: 'field' } })),
      JSON.stringify(receiptBody({ signature_hex: 'zz' })),
      JSON.stringify(receiptBody({ envelope: { ...envelope, outcome: 'verified' } })),
    ]
    for (const body of bodies) {
      const { res, calls } = await handle(body)
      expect(res.status).toBe(400)
      expect(calls).toEqual([])
    }
  })

  it('refuses a future receipt timestamp before lookup or Date conversion', async () => {
    const futureEnvelope = { ...envelope, receipted_at: '999999999999999' }
    const futureSignature =
      '848571422c0e3020c4901dda32dcc2a9a5f8249d036615ae3c6ab73b23c0407b5d269a9f1f031ca3cb325560e17df6f410da1671fb4e5844b2a73b9a19f0210f'
    const { res, calls } = await handle(receiptBody({
      envelope: futureEnvelope,
      signature_hex: futureSignature,
    }))
    expect(res.status).toBe(422)
    expect(calls).toEqual([])
  })

  it('verifies every signed fact before recording', async () => {
    const alteredOutcome = receiptBody({ envelope: { ...envelope, outcome: 'failed' } })
    const alteredSignature = receiptBody({ signature_hex: `1${signature.slice(1)}` })
    for (const body of [alteredOutcome, alteredSignature]) {
      const { res, calls } = await handle(body)
      expect(res.status).toBe(422)
      expect(calls.map((call) => call.url)).toHaveLength(2)
    }
  })

  it('reconciles an exact retry signed by a rotated-out device key', async () => {
    const { res, calls } = await handle(receiptBody(), {
      deviceRows: [{ public_key_hex: rotatedPublicKey, key_fingerprint: rotatedFingerprint }],
      exactRows: [{ public_key_hex: publicKey, key_fingerprint: fingerprint }],
    })
    expect(res.status).toBe(200)
    expect(await res.json()).toEqual({ status: 'recorded', receipt_id: receipt })
    expect(calls.map((call) => call.url.split('/rpc/')[1])).toEqual([
      'sentinel_managed_receipt_device_key',
      'sentinel_managed_receipt_exact_key',
      'sentinel_managed_record_receipt',
    ])
    expect(calls[1].args).toEqual({
      p_org: org,
      p_command: command,
      p_receipt: receipt,
      p_nonce: envelope.nonce,
      p_receipt_digest: digest,
      p_outcome: 'succeeded',
      p_signature_hex: signature,
      p_receipted_at: '1970-01-01T00:18:20.000Z',
    })
    expect(calls[2].args.p_device_key_fingerprint).toBe(fingerprint)
  })

  it('does not give a rotated-out key authority without exact immutable evidence', async () => {
    const { res, calls } = await handle(receiptBody(), {
      deviceRows: [{ public_key_hex: rotatedPublicKey, key_fingerprint: rotatedFingerprint }],
      exactRows: [],
    })
    expect(res.status).toBe(422)
    expect(calls.map((call) => call.url.split('/rpc/')[1])).toEqual([
      'sentinel_managed_receipt_device_key',
      'sentinel_managed_receipt_exact_key',
    ])
  })

  it('fails closed on malformed exact-key evidence', async () => {
    for (
      const exactRows of [
        [{ public_key_hex: publicKey, key_fingerprint: '0'.repeat(64) }],
        [{ public_key_hex: publicKey, key_fingerprint: fingerprint }, {
          public_key_hex: publicKey,
          key_fingerprint: fingerprint,
        }],
        {},
      ]
    ) {
      const { res } = await handle(receiptBody(), {
        deviceRows: [{ public_key_hex: rotatedPublicKey, key_fingerprint: rotatedFingerprint }],
        exactRows,
      })
      expect(res.status).toBe(503)
    }
  })

  it('does not record for an unknown device key or SQL refusal', async () => {
    for (const options of [{ deviceRows: [] }, { recorded: null }]) {
      const { res, calls } = await handle(receiptBody(), options)
      expect(res.status).toBe(422)
      expect(calls.length).toBe(options.deviceRows ? 1 : 2)
    }
  })

  it('fails closed on verifier/database unavailability or malformed success', async () => {
    for (
      const options of [
        { deviceStatus: 500 },
        { deviceRows: {} },
        { deviceRows: [{ public_key_hex: publicKey, key_fingerprint: '0'.repeat(64) }] },
        { recordStatus: 500 },
        { recorded: true },
        { recorded: '00000000-0000-0000-0000-000000000999' },
      ]
    ) {
      const { res } = await handle(receiptBody(), options)
      expect(res.status).toBe(503)
    }
  })

  it('wires the database-backed receipt ceiling before device-key lookup', async () => {
    const f = fixture()
    const env = f.deps.env
    const deps: ManagedReceiptDeps = {
      ...f.deps,
      env: (name) => name === 'SENTINEL_RECEIPT_RATE_LIMIT_PER_MINUTE' ? '2' : env(name),
    }
    const res = await createManagedReceiptHandler(deps)(request(receiptBody()))
    expect(res.status).toBe(200)
    expect(f.calls[0].url.endsWith('/rpc/sentinel_receipt_rate_limit')).toBe(true)
    expect(f.calls[0].args).toEqual({ p_limit: 2 })
  })

  it('fails closed when the database-backed receipt ceiling refuses', async () => {
    for (const options of [{ rateResult: false }, { rateStatus: 500 }, { rateResult: null }]) {
      const f = fixture(options)
      const env = f.deps.env
      const deps: ManagedReceiptDeps = {
        ...f.deps,
        env: (name) => name === 'SENTINEL_RECEIPT_RATE_LIMIT_PER_MINUTE' ? '2' : env(name),
      }
      const res = await createManagedReceiptHandler(deps)(request(receiptBody()))
      expect(res.status).toBe(429)
      expect(f.calls.map((call) => call.url)).toHaveLength(1)
    }
  })

  it('applies the instance-local device-request ceiling before reading another body', async () => {
    const f = fixture()
    const allow = minuteLimiter(1)
    const first = await handleManagedReceipt(request(receiptBody()), f.deps, allow)
    const second = await handleManagedReceipt(request('{'), f.deps, allow)
    expect(first.status).toBe(200)
    expect(second.status).toBe(429)
  })
})
