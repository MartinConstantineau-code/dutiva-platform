/**
 * invest-invite — the one public write: a signed-out visitor asks for an
 * invite. It grants nothing (invest_access stays manual) and answers the
 * same whether the address is new, already filed, or a bot's, so it can't
 * be used to learn who has asked.
 */
import { corsPreflight, json, serviceClient } from "../_shared/db.ts";
import {
  clientIp,
  hashSource,
  INVITE_MAX_BODY_CHARS,
  INVITE_PER_DAY,
  INVITE_PER_SOURCE_PER_HOUR,
  parseInvite,
} from "../_shared/invite.ts";

const HOUR_MS = 3_600_000;
const DAY_MS = 24 * HOUR_MS;

Deno.serve(async (req: Request) => {
  if (req.method === "OPTIONS") return corsPreflight();
  if (req.method !== "POST") return json({ error: "method_not_allowed" }, 405);

  const text = await req.text().catch(() => "");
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
  const ago = (ms: number) => new Date(now.getTime() - ms).toISOString();
  const table = () => sb.from("invest_invite_requests");

  try {
    const ip = clientIp(req.headers);
    const ipHash = ip
      ? await hashSource(ip, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? "", now)
      : null;
    if (ipHash) {
      const { count } = await table()
        .select("id", { count: "exact", head: true })
        .eq("ip_hash", ipHash)
        .gte("created_at", ago(HOUR_MS));
      if ((count ?? 0) >= INVITE_PER_SOURCE_PER_HOUR) {
        return json({ error: "invite_limited" }, 429);
      }
    }
    const { count: today } = await table()
      .select("id", { count: "exact", head: true })
      .gte("created_at", ago(DAY_MS));
    if ((today ?? 0) >= INVITE_PER_DAY) return json({ error: "invite_limited" }, 429);

    const { error } = await table().upsert(
      { email: input.email, lang: input.lang, note: input.note, ip_hash: ipHash },
      { onConflict: "email", ignoreDuplicates: true },
    );
    if (error) throw error;

    return json({ ok: true });
  } catch (e) {
    console.error("invest-invite", e instanceof Error ? e.message : "failed");
    return json({ error: "invite_failed" }, 500);
  }
});
