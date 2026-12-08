/**
 * invite.ts — what the public invite form may send, and how often. Pure, so
 * the bounds are tested without a server.
 */
export const INVITE_MAX_BODY_CHARS = 4_000;
export const INVITE_MAX_NOTE_CHARS = 500;
export const INVITE_MAX_EMAIL_CHARS = 254;
/** Requests one source may file in an hour. */
export const INVITE_PER_SOURCE_PER_HOUR = 5;
/** Requests everyone may file in a day — a flood stops here. */
export const INVITE_PER_DAY = 200;
export const INVITE_KEEP_DAYS = 365;

const EMAIL = /^[^\s@]+@[^\s@]+\.[^\s@]+$/;
// deno-lint-ignore no-control-regex
const CONTROL_CHARS = /[\u0000-\u0008\u000b-\u001f\u007f]/g;

export type InviteInput =
  | { kind: "ok"; email: string; lang: "en" | "fr"; note: string | null }
  /** The hidden field was filled: a bot. It gets the same answer as anyone. */
  | { kind: "trap" }
  | { kind: "invalid" };

export function parseInvite(raw: unknown): InviteInput {
  if (!raw || typeof raw !== "object") return { kind: "invalid" };
  const o = raw as Record<string, unknown>;
  if (typeof o.website === "string" && o.website.trim()) return { kind: "trap" };
  const email = typeof o.email === "string" ? o.email.trim().toLowerCase() : "";
  if (email.length > INVITE_MAX_EMAIL_CHARS || !EMAIL.test(email)) return { kind: "invalid" };
  const note =
    typeof o.note === "string"
      ? o.note.replace(CONTROL_CHARS, "").trim().slice(0, INVITE_MAX_NOTE_CHARS)
      : "";
  return { kind: "ok", email, lang: o.lang === "fr" ? "fr" : "en", note: note || null };
}

/** The source as the proxy reports it: the first address, or nothing. */
export function clientIp(headers: Headers): string | null {
  const first = (headers.get("x-forwarded-for") ?? "").split(",")[0].trim();
  return first || headers.get("cf-connecting-ip")?.trim() || null;
}

/**
 * The Privacy page's promise, run by the daily check: a source hash is gone
 * within a day (the limit only looks back an hour), a request after a year.
 */
export const inviteCutoffs = (now: Date) => ({
  hashBefore: new Date(now.getTime() - 3_600_000).toISOString(),
  requestBefore: new Date(now.getTime() - INVITE_KEEP_DAYS * 86_400_000).toISOString(),
});

/** One-way and salted per day, so a source can't be followed across days. */
export async function hashSource(ip: string, salt: string, now: Date): Promise<string> {
  const day = now.toISOString().slice(0, 10);
  const bytes = new TextEncoder().encode(`${salt}:${day}:${ip}`);
  const digest = await crypto.subtle.digest("SHA-256", bytes);
  return [...new Uint8Array(digest)].map((b) => b.toString(16).padStart(2, "0")).join("");
}
