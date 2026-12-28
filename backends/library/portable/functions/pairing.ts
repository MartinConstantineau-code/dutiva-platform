import type { PostgresLibraryBackend } from './postgres_backend.ts'
import { RpcError } from '../../supabase/functions/_shared/rpc.ts'
import { bearer, fail, isUuid, ok } from '../../supabase/functions/_shared/http.ts'
import { readJsonObjectAtMost } from '../../supabase/functions/_shared/httpBody.ts'

const REQUEST_BYTES = 16 * 1024
const unknownClaimAttempts = new Map<string, { started: number; count: number }>()

function claimThrottled(remote: string): boolean {
  const now = Date.now()
  const current = unknownClaimAttempts.get(remote)
  if (!current || current.started + 60_000 <= now) {
    unknownClaimAttempts.set(remote, { started: now, count: 1 })
    return false
  }
  current.count += 1
  return current.count > 30
}

async function authenticate(
  req: Request,
  backend: PostgresLibraryBackend,
): Promise<{ userId: string; deviceId: string } | Response> {
  const token = bearer(req)
  if (!token || !backend.principal) return fail('not_signed_in', 401)
  const principal = await backend.principal(token)
  if (
    !principal || !isUuid(principal.userId) || !principal.deviceId || !isUuid(principal.deviceId)
  ) {
    return fail('not_signed_in', 401)
  }
  return { userId: principal.userId, deviceId: principal.deviceId }
}

function errorResponse(error: unknown, action: string): Response {
  if (error instanceof RpcError) {
    const code = error.message
    if (code === 'invalid_pairing' || code === 'invalid_rotation') return fail(code, 400)
    if (code === 'operation_conflict') return fail(code, 409)
    if (code === 'pairing_not_found') return fail(code, 404)
    if (code === 'pairing_expired') return fail(code, 410)
    if (code === 'pairing_consumed') return fail(code, 409)
    if (code === 'device_conflict' || code === 'credential_conflict') return fail(code, 409)
    if (code === 'credential_inactive') return fail('not_signed_in', 401)
    if (code === 'rate_limited') return fail('rate_limited', 429)
  }
  return fail(`${action}_failed`, 503)
}

export async function handle(
  req: Request,
  backend: PostgresLibraryBackend,
  remoteAddress = 'unknown',
): Promise<Response> {
  if (req.method !== 'POST') return fail('method_not_allowed', 405)
  const read = await readJsonObjectAtMost(req, REQUEST_BYTES)
  if (read.kind === 'too_large') return fail('too_large', 413)
  if (read.kind === 'bad_json') return fail('bad_json', 400)
  const body = read.value

  if (body.action === 'claim_pairing') {
    if (claimThrottled(remoteAddress)) return fail('rate_limited', 429)
    try {
      const claim = await backend.claimPairing(
        body.pairingSecret as string,
        body.deviceId as string,
        body.credentialHash as string,
        body.claimId as string,
      )
      return ok({ claimed: true, memberId: claim.userId })
    } catch (error) {
      return errorResponse(error, 'pairing_claim')
    }
  }

  const caller = await authenticate(req, backend)
  if (caller instanceof Response) return caller
  if (!isUuid(body.deviceId) || (body.deviceId as string).toLowerCase() !== caller.deviceId) {
    return fail('device_credential_mismatch', 403)
  }
  if (!await backend.deviceActive(caller.userId, caller.deviceId)) {
    return fail('device_not_registered', 403)
  }

  if (body.action === 'create_pairing') {
    try {
      const result = await backend.createPairing(
        caller.userId,
        caller.deviceId,
        body.opId as string,
        body.pairingHash as string,
      )
      return ok({ expiresAt: result.expiresAt })
    } catch (error) {
      return errorResponse(error, 'pairing_create')
    }
  }

  if (body.action === 'rotate_credential') {
    try {
      const result = await backend.rotateCredential(
        caller.userId,
        caller.deviceId,
        body.opId as string,
        body.nextCredentialHash as string,
      )
      return ok({ rotated: true })
    } catch (error) {
      return errorResponse(error, 'credential_rotation')
    }
  }

  return fail('invalid_request', 400)
}
