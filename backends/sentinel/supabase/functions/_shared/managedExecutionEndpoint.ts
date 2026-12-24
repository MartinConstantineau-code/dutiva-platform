/* Internal execution-recheck endpoint. This separate authenticated channel
   never claims a command and never returns parameters or signed work. It only
   evaluates current authority for one already claimed command immediately
   before an execution-channel caller may act. `ready_at_recheck` is evidence
   about that serialized database instant only: it is not network dispatch,
   execution, device stop/rollback or authority at any later time. */

import { fail, json } from './http.ts'
import {
  combinedMinuteLimiter,
  type ManagedVerifierDeps,
  minuteLimiter,
  positiveInteger,
  type RateLimiter,
  readRequest,
  rpcMinuteLimiter,
  verifierRestConfig,
  verifierRpc,
} from './managedVerifierTransport.ts'
import { rotatingSecrets, secretEqualsAny } from './secretEqual.ts'

export type ManagedExecutionDeps = ManagedVerifierDeps
export type { RateLimiter }
export { minuteLimiter }

const MAX_BODY_BYTES = 1024
const MAX_RPC_RESPONSE_BYTES = 1024
const STRICT_UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/
const TRANSPORT_FIELDS = ['organization_id', 'command_id']

function exactKeys(value: Record<string, unknown>, fields: readonly string[]): boolean {
  return Object.keys(value).length === fields.length &&
    fields.every((field) => Object.hasOwn(value, field))
}

export async function handleManagedExecutionRecheck(
  req: Request,
  deps: ManagedExecutionDeps,
  allow: RateLimiter,
): Promise<Response> {
  if (req.method !== 'POST') return fail('method_not_allowed', 405)
  const secrets = rotatingSecrets(
    deps.env('SENTINEL_EXECUTION_SECRET'),
    deps.env('SENTINEL_EXECUTION_SECRET_PREVIOUS'),
  )
  if (!secrets) return fail('server_misconfigured', 500)
  if (!secretEqualsAny(req.headers.get('x-sentinel-execution-secret') ?? '', secrets)) {
    return fail('forbidden', 403)
  }
  const nowSeconds = Math.floor((deps.now?.() ?? Date.now()) / 1000)
  if (!(await allow(nowSeconds))) return fail('rate_limited', 429)

  const raw = await readRequest(req, MAX_BODY_BYTES)
  if (!raw || raw.byteLength === 0) return fail('bad_json', 400)
  let body: Record<string, unknown>
  try {
    const parsed = JSON.parse(new TextDecoder().decode(raw))
    if (typeof parsed !== 'object' || parsed === null || Array.isArray(parsed)) {
      throw new Error('shape')
    }
    body = parsed as Record<string, unknown>
  } catch {
    return fail('bad_json', 400)
  }
  if (!exactKeys(body, TRANSPORT_FIELDS)) return fail('bad_request', 400)
  const organization = body.organization_id
  const command = body.command_id
  if (
    typeof organization !== 'string' || typeof command !== 'string' ||
    !STRICT_UUID.test(organization) || !STRICT_UUID.test(command)
  ) {
    return fail('bad_request', 400)
  }

  const config = verifierRestConfig(deps, 'SENTINEL_EXECUTION_VERIFIER_JWT')
  if (!config) return fail('server_misconfigured', 500)
  const recheck = await verifierRpc(
    deps,
    config.restUrl,
    config.jwt,
    'sentinel_managed_execution_recheck',
    { p_org: organization, p_command: command },
    MAX_RPC_RESPONSE_BYTES,
  )
  if (!recheck.ok) return fail('verifier_unavailable', 503)
  if (recheck.data === 'refused' || recheck.data === null) return fail('refused', 422)
  if (recheck.data !== 'ready') return fail('verifier_unavailable', 503)

  return json({ status: 'ready_at_recheck', command_id: command })
}

export function createManagedExecutionHandler(
  deps: ManagedExecutionDeps,
): (req: Request) => Promise<Response> {
  const limit = positiveInteger(deps.env('SENTINEL_EXECUTION_RATE_LIMIT_PER_MINUTE'))
  if (!limit) return () => Promise.resolve(fail('server_misconfigured', 500))
  const config = verifierRestConfig(deps, 'SENTINEL_EXECUTION_VERIFIER_JWT')
  if (!config) return () => Promise.resolve(fail('server_misconfigured', 500))
  const allow = combinedMinuteLimiter(
    minuteLimiter(limit),
    rpcMinuteLimiter(
      deps,
      config.restUrl,
      config.jwt,
      'sentinel_execution_rate_limit',
      limit,
    ),
  )
  return (req) => handleManagedExecutionRecheck(req, deps, allow)
}

export function liveManagedExecutionDeps(): ManagedExecutionDeps {
  return {
    env: (name) => Deno.env.get(name),
    fetch: (input, init) => fetch(input, { redirect: 'error', ...init }),
  }
}
