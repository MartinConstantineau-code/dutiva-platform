/* Bounded member-controlled request bodies. These are transport memory
   ceilings, not product input-length policy. */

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


/** Reads one upstream text body within `max` bytes. Null means only that
    the outer transport ceiling was crossed. */
export async function readTextResponseAtMost(res: Response, max: number): Promise<string | null> {
  if (declaredOver(res.headers, max)) return null
  const bytes = await readStreamAtMost(res.body, max)
  if (bytes === null) return null
  return new TextDecoder().decode(bytes)
}

export type JsonObjectRead =
  | { kind: 'ok'; value: Record<string, unknown> }
  | { kind: 'too_large' }
  | { kind: 'bad_json' }

/** Reads one JSON object within `max` bytes. Malformed JSON and non-objects
    stay on the endpoint's ordinary bad-input path; only crossing the outer
    transport ceiling is distinguished. */
export async function readJsonObjectAtMost(req: Request, max: number): Promise<JsonObjectRead> {
  if (declaredOver(req.headers, max)) return { kind: 'too_large' }
  const bytes = await readStreamAtMost(req.body, max)
  if (bytes === null) return { kind: 'too_large' }
  try {
    const parsed = JSON.parse(new TextDecoder().decode(bytes))
    if (!parsed || typeof parsed !== 'object' || Array.isArray(parsed)) return { kind: 'bad_json' }
    return { kind: 'ok', value: parsed as Record<string, unknown> }
  } catch {
    return { kind: 'bad_json' }
  }
}

export type JsonValueRead =
  | { kind: 'ok'; value: unknown }
  | { kind: 'too_large' }
  | { kind: 'bad_json' }

/** Reads one upstream JSON value within `max` bytes. An over-ceiling
    declared wire length is refused before reading; otherwise the stream is
    counted as the edge receives it. This is a transport memory/cost ceiling
    for provider-controlled data, not response policy. */
export async function readJsonResponseAtMost(res: Response, max: number): Promise<JsonValueRead> {
  if (declaredOver(res.headers, max)) return { kind: 'too_large' }
  const bytes = await readStreamAtMost(res.body, max)
  if (bytes === null) return { kind: 'too_large' }
  try {
    return { kind: 'ok', value: JSON.parse(new TextDecoder().decode(bytes)) }
  } catch {
    return { kind: 'bad_json' }
  }
}
