/* An idempotency key from a client: a canonical lowercase UUID, or null.
   Anything else is refused before it reaches the database, so a key is
   always the shape the unique index expects. */
const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/;

export function parseOpId(value: unknown): string | null {
  if (typeof value !== "string") return null;
  const v = value.trim().toLowerCase();
  return UUID.test(v) ? v : null;
}

/* A server-side idempotency key for an entry whose fields are themselves
   the operation's identity, scoped to the day it is recorded. A retry
   after a lost response names the same UUID; a later genuinely separate
   entry does not collide with it. The digest is formatted as a v5 UUID so
   it passes the same shape check as a client key. */
export async function semanticOpId(kind: string, parts: unknown[], at = new Date()): Promise<string> {
  const day = at.toISOString().slice(0, 10);
  const text = JSON.stringify([kind, day, ...parts.map((p) => String(p ?? "").trim())]);
  const bytes = new Uint8Array(await crypto.subtle.digest("SHA-256", new TextEncoder().encode(text)));
  bytes[6] = (bytes[6] & 0x0f) | 0x50;
  bytes[8] = (bytes[8] & 0x3f) | 0x80;
  const hex = [...bytes].map((b) => b.toString(16).padStart(2, "0")).join("");
  return `${hex.slice(0, 8)}-${hex.slice(8, 12)}-${hex.slice(12, 16)}-${hex.slice(16, 20)}-${hex.slice(20, 32)}`;
}
