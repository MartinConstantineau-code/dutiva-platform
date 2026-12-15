/* Shared bounded transport for Sentinel managed-verifier endpoints. These
   helpers are transport plumbing only; canonical signatures and SQL admission
   remain the trust boundary. */

import type { FetchImpl } from './deps.ts'

export interface ManagedVerifierDeps {
  env: (name: string) => string | undefined
  fetch: FetchImpl
  now?: () => number
}

export type RateLimiter = (nowSeconds: number) => boolean

/** A small instance-local fixed-minute limiter. It is a defensive ceiling,
    not the still-undecided production rollout budget or distributed rate
    limit. */
export function minuteLimiter(limit: number): RateLimiter {
  let minute = -1
  let count = 0
  return (nowSeconds) => {
    const current = Math.floor(nowSeconds / 60)
    if (current !== minute) {
      minute = current
      count = 0
    }
    count += 1
    return count <= limit
  }
}

export function positiveInteger(value: string | undefined): number | null {
  if (!value || !/^[1-9][0-9]{0,8}$/.test(value)) return null
  const parsed = Number(value)
  return Number.isSafeInteger(parsed) ? parsed : null
}

async function readLimitedBody(
  body: ReadableStream<Uint8Array> | null,
  max: number,
): Promise<Uint8Array | null> {
  if (!body) return new Uint8Array()
  const reader = body.getReader()
  const chunks: Uint8Array[] = []
  let total = 0
  try {
    for (;;) {
      const { done, value } = await reader.read()
      if (done) break
      total += value.byteLength
      if (total > max) {
        await reader.cancel()
        return null
      }
      chunks.push(value)
    }
  } catch {
    return null
  }
  const out = new Uint8Array(total)
  let offset = 0
  for (const chunk of chunks) {
    out.set(chunk, offset)
    offset += chunk.byteLength
  }
  return out
}

export async function readRequest(req: Request, max: number): Promise<Uint8Array | null> {
  const length = req.headers.get('content-length')
  if (length !== null && (!/^[0-9]+$/.test(length) || Number(length) > max)) return null
  return await readLimitedBody(req.body, max)
}

async function responseJsonLimited(
  res: Response,
  max: number,
): Promise<{ ok: true; data: unknown } | { ok: false }> {
  const bytes = await readLimitedBody(res.body, max)
  if (!bytes) return { ok: false }
  try {
    return { ok: true, data: JSON.parse(new TextDecoder().decode(bytes)) }
  } catch {
    return { ok: false }
  }
}

function rpcUrl(restUrl: string, name: string): string {
  return `${restUrl.replace(/\/+$/, '')}/rpc/${name}`
}

export async function verifierRpc(
  deps: ManagedVerifierDeps,
  restUrl: string,
  jwt: string,
  name: string,
  args: Record<string, unknown>,
  maxResponseBytes: number,
): Promise<{ ok: true; data: unknown } | { ok: false }> {
  let res: Response
  try {
    res = await deps.fetch(rpcUrl(restUrl, name), {
      method: 'POST',
      headers: {
        apikey: jwt,
        Authorization: `Bearer ${jwt}`,
        'Content-Type': 'application/json',
      },
      body: JSON.stringify(args),
      redirect: 'error',
      signal: AbortSignal.timeout(5000),
    })
  } catch {
    return { ok: false }
  }
  if (!res.ok) {
    await res.body?.cancel()
    return { ok: false }
  }
  return await responseJsonLimited(res, maxResponseBytes)
}

export function verifierRestConfig(
  deps: ManagedVerifierDeps,
  jwtEnv = 'SENTINEL_COMMAND_VERIFIER_JWT',
): { restUrl: string; jwt: string } | null {
  const base = deps.env('SUPABASE_REST_URL') ??
    (deps.env('SUPABASE_URL') ? `${deps.env('SUPABASE_URL')!.replace(/\/+$/, '')}/rest/v1` : '')
  const jwt = deps.env(jwtEnv) ?? ''
  if (!base || !jwt) return null
  return { restUrl: base, jwt }
}

export function verifierTimestamp(seconds: string): string {
  return new Date(Number(seconds) * 1000).toISOString()
}
