/* An idempotency key from a client: a canonical lowercase UUID, or null.
   Anything else is refused before it reaches the database, so a key is
   always the shape the unique index expects. */
const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/;

export function parseOpId(value: unknown): string | null {
  if (typeof value !== "string") return null;
  const v = value.trim().toLowerCase();
  return UUID.test(v) ? v : null;
}
