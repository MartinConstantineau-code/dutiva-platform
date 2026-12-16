/**
 * invest-invite — the one public write: a signed-out visitor asks for an
 * invite. It grants nothing (invest_access stays manual) and answers the
 * same whether the address is new, already filed, or a bot's, so it can't
 * be used to learn who has asked.
 */
import { corsPreflight, json, serviceClient } from "../_shared/db.ts";
import { readTextAtMost } from "../_shared/httpBody.ts";
import {
  clientIp,
  hashSource,
  INVITE_MAX_BODY_CHARS,
  INVITE_PER_DAY,
  INVITE_PER_SOURCE_PER_HOUR,
  parseInvite,
} from "../_shared/invite.ts";

/* Hard outer transport bound derived from the existing 4,000-UTF-16-unit
   invite-body product cap. Valid text needs no more than three UTF-8 bytes
   per unit, and 16 KiB leaves margin; this is an edge-memory ceiling, not a
   new invite policy. */
export const INVEST_INVITE_REQUEST_LIMIT = 16 * 1024;

Deno.serve(async (req: Request) => {
  if (req.method === "OPTIONS") return corsPreflight();
  if (req.method !== "POST") return json({ error: "method_not_allowed" }, 405);

  const text = await readTextAtMost(req, INVEST_INVITE_REQUEST_LIMIT).catch(() => "");
  if (text === null) return json({ error: "request_too_large" }, 413);
  if (text.length > INVITE_MAX_BODY_CHARS) return json({ error: "invite_invalid" }, 400);
  let body: unknown = null;
  try {
    body = JSON.parse(text);
  } catch {
    /* parseInvite refuses a missing body. */
  }
  const input = parseInvite(body);
  if (input.kind === "trap") return json({ ok: true });
  if (input.kind === "invalid") return json({ error: "invite_invalid" }, 400);

  const sb = serviceClient();
  const now = new Date();

  try {
    const ip = clientIp(req.headers);
    const ipHash = ip
      ? await hashSource(ip, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? "", now)
      : null;
    const { data: claim, error } = await sb.rpc("invest_claim_invite", {
      p_email: input.email,
      p_lang: input.lang,
      p_note: input.note,
      p_ip_hash: ipHash,
      p_per_source: INVITE_PER_SOURCE_PER_HOUR,
      p_per_day: INVITE_PER_DAY,
    });
    if (error) throw error;
    if (claim === "limited") return json({ error: "invite_limited" }, 429);

    return json({ ok: true });
  } catch (e) {
    console.error("invest-invite", e instanceof Error ? e.message : "failed");
    return json({ error: "invite_failed" }, 500);
  }
});
