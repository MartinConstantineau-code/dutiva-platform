/* Internal audit-export endpoint. It admits only the archival machine caller,
   enforces the isolated distributed audit-export ceiling, can write one
   retry-safe completeness anchor before a retrieval, and returns one bounded
   evidence page through the dedicated exporter database principal. Shape
   validation is transport hygiene only; independent hash verification remains
   the archival consumer's job. This endpoint is not an archival schedule,
   immutable transport or retention policy. */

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

export type ManagedAuditExportDeps = ManagedVerifierDeps
export type { RateLimiter }
export { minuteLimiter }

const MAX_BODY_BYTES = 1024
const MAX_RPC_RESPONSE_BYTES = 512 * 1024
const STRICT_UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/
const HASH = /^[0-9a-f]{64}$/
const ACTOR = /^[a-z0-9_]{1,64}$/
const DOMAIN = 'DUTIVA-SENTINEL-MANAGED-AUDIT-V1'
const TRANSPORT_FIELDS = ['organization_id', 'after_sequence', 'limit', 'anchor']
const PAGE_FIELDS = [
  'export_version',
  'hash_domain',
  'organization_id',
  'after_sequence',
  'limit',
  'next_after_sequence',
  'has_more',
  'rows',
]
const ANCHOR_FIELDS = [
  'anchor_version',
  'organization_id',
  'sequence',
  'id',
  'row_hash',
  'appended',
]
const ROW_FIELDS = [
  'sequence',
  'id',
  'organization_id',
  'command_id',
  'action',
  'outcome',
  'actor_role',
  'detail',
  'detail_text',
  'created_at_epoch_microseconds',
  'previous_hash',
  'row_hash',
]

function exactKeys(value: Record<string, unknown>, fields: readonly string[]): boolean {
  return Object.keys(value).length === fields.length &&
    fields.every((field) => Object.hasOwn(value, field))
}

function integerIn(value: unknown, minimum: number, maximum: number): value is number {
  return typeof value === 'number' && Number.isSafeInteger(value) && value >= minimum &&
    value <= maximum
}

function validHash(value: unknown): boolean {
  return typeof value === 'string' && HASH.test(value)
}

function validAnchor(value: unknown, organization: string): value is Record<string, unknown> {
  if (typeof value !== 'object' || value === null || Array.isArray(value)) return false
  const anchor = value as Record<string, unknown>
  return exactKeys(anchor, ANCHOR_FIELDS) &&
    anchor.anchor_version === 1 &&
    anchor.organization_id === organization &&
    integerIn(anchor.sequence, 1, Number.MAX_SAFE_INTEGER) &&
    typeof anchor.id === 'string' && STRICT_UUID.test(anchor.id) &&
    validHash(anchor.row_hash) &&
    typeof anchor.appended === 'boolean'
}

function validExportRow(
  row: unknown,
  organization: string,
  after: number,
): row is Record<string, unknown> {
  if (typeof row !== 'object' || row === null || Array.isArray(row)) return false
  const value = row as Record<string, unknown>
  if (!exactKeys(value, ROW_FIELDS)) return false
  if (!integerIn(value.sequence, after + 1, Number.MAX_SAFE_INTEGER)) return false
  if (typeof value.id !== 'string' || !STRICT_UUID.test(value.id)) return false
  if (value.organization_id !== organization) return false
  if (
    value.command_id !== null &&
    (typeof value.command_id !== 'string' || !STRICT_UUID.test(value.command_id))
  ) return false
  if (typeof value.action !== 'string' || value.action.length === 0) return false
  if (typeof value.outcome !== 'string' || value.outcome.length === 0) return false
  if (typeof value.actor_role !== 'string' || !ACTOR.test(value.actor_role)) return false
  if (typeof value.detail !== 'object' || value.detail === null || Array.isArray(value.detail)) {
    return false
  }
  if (typeof value.detail_text !== 'string') return false
  if (!integerIn(value.created_at_epoch_microseconds, 0, Number.MAX_SAFE_INTEGER)) return false
  if (value.previous_hash !== null && !validHash(value.previous_hash)) return false
  return validHash(value.row_hash)
}

function validExportPage(
  page: unknown,
  organization: string,
  after: number,
  limit: number,
): page is Record<string, unknown> {
  if (typeof page !== 'object' || page === null || Array.isArray(page)) return false
  const value = page as Record<string, unknown>
  if (!exactKeys(value, PAGE_FIELDS)) return false
  if (value.export_version !== 1 || value.hash_domain !== DOMAIN) return false
  if (value.organization_id !== organization) return false
  if (value.after_sequence !== after || value.limit !== limit) return false
  if (!integerIn(value.next_after_sequence, after, Number.MAX_SAFE_INTEGER)) return false
  if (typeof value.has_more !== 'boolean' || !Array.isArray(value.rows)) return false
  if (value.rows.length > limit || (value.rows.length < limit && value.has_more)) return false
  let expected = after
  for (const row of value.rows) {
    if (!validExportRow(row, organization, expected)) return false
    expected = (row as Record<string, unknown>).sequence as number
  }
  return value.next_after_sequence === expected
}

export async function handleManagedAuditExport(
  req: Request,
  deps: ManagedAuditExportDeps,
  allow: RateLimiter,
): Promise<Response> {
  if (req.method !== 'POST') return fail('method_not_allowed', 405)
  const secrets = rotatingSecrets(
    deps.env('SENTINEL_AUDIT_EXPORT_SECRET'),
    deps.env('SENTINEL_AUDIT_EXPORT_SECRET_PREVIOUS'),
  )
  if (!secrets) return fail('server_misconfigured', 500)
  if (!secretEqualsAny(req.headers.get('x-sentinel-audit-export-secret') ?? '', secrets)) {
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
  const after = body.after_sequence
  const limit = body.limit
  if (
    typeof organization !== 'string' || !STRICT_UUID.test(organization) ||
    !integerIn(after, 0, Number.MAX_SAFE_INTEGER) ||
    !integerIn(limit, 1, 100) ||
    typeof body.anchor !== 'boolean'
  ) {
    return fail('bad_request', 400)
  }

  const config = verifierRestConfig(deps, 'SENTINEL_AUDIT_EXPORTER_JWT')
  if (!config) return fail('server_misconfigured', 500)
  if (body.anchor === true) {
    const anchored = await verifierRpc(
      deps,
      config.restUrl,
      config.jwt,
      'sentinel_managed_audit_anchor_export',
      { p_org: organization },
      4096,
    )
    if (!anchored.ok || !validAnchor(anchored.data, organization)) {
      return fail('exporter_unavailable', 503)
    }
  }
  const exported = await verifierRpc(
    deps,
    config.restUrl,
    config.jwt,
    'sentinel_managed_audit_service_export',
    { p_org: organization, p_after_sequence: after, p_limit: limit },
    MAX_RPC_RESPONSE_BYTES,
  )
  if (!exported.ok || !validExportPage(exported.data, organization, after, limit)) {
    return fail('exporter_unavailable', 503)
  }
  return json(exported.data)
}

export function createManagedAuditExportHandler(
  deps: ManagedAuditExportDeps,
): (req: Request) => Promise<Response> {
  const limit = positiveInteger(deps.env('SENTINEL_AUDIT_EXPORT_RATE_LIMIT_PER_MINUTE'))
  if (!limit) return () => Promise.resolve(fail('server_misconfigured', 500))
  const config = verifierRestConfig(deps, 'SENTINEL_AUDIT_EXPORTER_JWT')
  if (!config) return () => Promise.resolve(fail('server_misconfigured', 500))
  const allow = combinedMinuteLimiter(
    minuteLimiter(limit),
    rpcMinuteLimiter(
      deps,
      config.restUrl,
      config.jwt,
      'sentinel_audit_export_rate_limit',
      limit,
    ),
  )
  return (req) => handleManagedAuditExport(req, deps, allow)
}

export function liveManagedAuditExportDeps(): ManagedAuditExportDeps {
  return {
    env: (name) => Deno.env.get(name),
    fetch: (input, init) => fetch(input, { redirect: 'error', ...init }),
  }
}
