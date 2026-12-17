/* Bounded member-controlled request bodies. These are transport memory
   ceilings, not product input-length policy. */

/** Small structured fixed-provider API output (OAuth tokens, captcha
    verdicts, provider error metadata). Transport memory/cost ceiling, not
    response policy. */
export const SMALL_PROVIDER_RESPONSE_LIMIT = 64 * 1024

/** Reads bounded JSON or returns null for malformed/over-ceiling provider
    output. Callers keep their ordinary provider-failure path. */
export async function readProviderJsonAtMost(
  res: Response,
  max: number = SMALL_PROVIDER_RESPONSE_LIMIT,
): Promise<unknown | null> {
  const read = await readJsonAtMost(res, max)
  return read.kind === 'ok' ? read.value : null
}

/** Reads bounded provider text or a fixed marker when the ceiling is crossed. */
export async function readProviderTextAtMost(
  res: Response,
  max: number = SMALL_PROVIDER_RESPONSE_LIMIT,
): Promise<string> {
  return (await readTextAtMost(res, max)) ?? 'response_too_large'
}

export function declaredOver(headers: Headers, max: number): boolean {
  const declared = headers.get('content-length')
  return declared !== null && /^\d+$/.test(declared) && Number(declared) > max
}

export async function readStreamAtMost(
  body: ReadableStream<Uint8Array> | null,
  max: number,
): Promise<Uint8Array<ArrayBuffer> | null> {
  if (!body) return new Uint8Array(new ArrayBuffer(0))
  const reader = body.getReader()
  const chunks: Uint8Array<ArrayBufferLike>[] = []
  let total = 0
  for (;;) {
    const { done, value } = await reader.read()
    if (done) break
    total += value.byteLength
    if (total > max) {
      await reader.cancel().catch(() => {})
      return null
    }
    chunks.push(value)
  }
  const out = new Uint8Array(total)
  let offset = 0
  for (const chunk of chunks) {
    out.set(chunk, offset)
    offset += chunk.byteLength
  }
  return out
}

/** Reads one text body within `max` bytes. Null means only that the outer
    transport ceiling was crossed; decoding remains the endpoint's existing
    webhook-body representation. */
export async function readTextAtMost(source: Request | Response, max: number): Promise<string | null> {
  if (declaredOver(source.headers, max)) return null
  const bytes = await readStreamAtMost(source.body, max)
  if (bytes === null) return null
  return new TextDecoder().decode(bytes)
}

export type JsonRead =
  | { kind: 'ok'; value: unknown }
  | { kind: 'too_large' }
  | { kind: 'bad_json' }

/** Reads one JSON value within `max` bytes, distinguishing only the outer
    transport refusal. Endpoint validation still owns shape and field rules. */
export async function readJsonAtMost(source: Request | Response, max: number): Promise<JsonRead> {
  if (declaredOver(source.headers, max)) return { kind: 'too_large' }
  const bytes = await readStreamAtMost(source.body, max)
  if (bytes === null) return { kind: 'too_large' }
  try {
    return { kind: 'ok', value: JSON.parse(new TextDecoder().decode(bytes)) }
  } catch {
    return { kind: 'bad_json' }
  }
}

export type JsonObjectRead =
  | { kind: 'ok'; value: Record<string, unknown> }
  | { kind: 'too_large' }
  | { kind: 'bad_json' }

/** Reads one JSON object within `max` bytes while preserving the endpoint's
    existing malformed-input branch. Non-object JSON is malformed input for
    these object-envelope endpoints. */
export async function readJsonObjectResultAtMost(
  req: Request,
  max: number,
): Promise<JsonObjectRead> {
  const read = await readJsonAtMost(req, max)
  if (read.kind !== 'ok') return read
  const value = read.value
  if (!value || typeof value !== 'object' || Array.isArray(value)) return { kind: 'bad_json' }
  return { kind: 'ok', value: value as Record<string, unknown> }
}

/** The object endpoint pattern most functions use: malformed JSON and
    non-objects take the existing empty-object validation path; null here
    means only that the transport ceiling was crossed. */
export async function readJsonObjectAtMost(
  req: Request,
  max: number,
): Promise<Record<string, unknown> | null> {
  const read = await readJsonObjectResultAtMost(req, max)
  if (read.kind === 'too_large') return null
  if (read.kind !== 'ok') return {}
  return read.value
}
