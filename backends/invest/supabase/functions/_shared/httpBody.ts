/* Bounded member-controlled request bodies. These are transport memory
   ceilings, not product input-length policy. */

export function declaredOver(headers: Headers, max: number): boolean {
  const declared = headers.get("content-length");
  return declared !== null && /^\d+$/.test(declared) && Number(declared) > max;
}

export async function readStreamAtMost(
  body: ReadableStream<Uint8Array> | null,
  max: number,
): Promise<Uint8Array<ArrayBuffer> | null> {
  if (!body) return new Uint8Array(new ArrayBuffer(0));
  const reader = body.getReader();
  const chunks: Uint8Array<ArrayBufferLike>[] = [];
  let total = 0;
  for (;;) {
    const { done, value } = await reader.read();
    if (done) break;
    total += value.byteLength;
    if (total > max) {
      await reader.cancel().catch(() => {});
      return null;
    }
    chunks.push(value);
  }
  const out = new Uint8Array(total);
  let offset = 0;
  for (const chunk of chunks) {
    out.set(chunk, offset);
    offset += chunk.byteLength;
  }
  return out;
}

/** Reads one text body within `max` bytes. Null means only that the outer
    transport ceiling was crossed. */
export async function readTextAtMost(
  source: Request | Response,
  max: number,
): Promise<string | null> {
  if (declaredOver(source.headers, max)) return null;
  const bytes = await readStreamAtMost(source.body, max);
  if (bytes === null) return null;
  return new TextDecoder().decode(bytes);
}

/** Reads one expected JSON object within `max` bytes. Null means over the
    transport ceiling; malformed JSON or a non-object keeps the endpoint's
    existing empty-object validation path rather than throwing at access. */
export async function readJsonObjectAtMost(
  req: Request,
  max: number,
): Promise<Record<string, unknown> | null> {
  if (declaredOver(req.headers, max)) return null;
  const bytes = await readStreamAtMost(req.body, max);
  if (bytes === null) return null;
  if (!bytes.byteLength) return {};
  try {
    const parsed = JSON.parse(new TextDecoder().decode(bytes));
    if (!parsed || typeof parsed !== "object" || Array.isArray(parsed)) return {};
    return parsed as Record<string, unknown>;
  } catch {
    return {};
  }
}

export type JsonValueRead =
  | { kind: "ok"; value: unknown }
  | { kind: "too_large" }
  | { kind: "bad_json" };

/** Reads one upstream JSON value within `max` bytes. An over-ceiling
    declared wire length is refused before reading; otherwise the stream is
    counted as the edge receives it. This is a transport memory/cost ceiling
    for provider-controlled data, not response policy. */
export async function readJsonResponseAtMost(res: Response, max: number): Promise<JsonValueRead> {
  if (declaredOver(res.headers, max)) return { kind: "too_large" };
  const bytes = await readStreamAtMost(res.body, max);
  if (bytes === null) return { kind: "too_large" };
  try {
    return { kind: "ok", value: JSON.parse(new TextDecoder().decode(bytes)) };
  } catch {
    return { kind: "bad_json" };
  }
}
