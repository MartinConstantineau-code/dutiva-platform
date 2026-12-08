/**
 * charterClause.ts — the server side of a Charter clause (CHARTER.md
 * §5, step 6, D40). Two jobs live here so neither index file grows:
 *
 * gateClauseActions — the chat gate. A draft_charter_clause only files
 * in interview mode; every clause runs the §5 verdict, and a refusal
 * changes the reply (the refusal outcome is appended in both
 * languages) and keeps its rule code in warnings for telemetry.
 *
 * acceptCharterClause — the review-inbox accept. The value is
 * validated against the allowlist schema before any write, then the
 * patch lands compare-and-swap: the update carries the raw body the
 * holder saw, so a draft that moved or signed between read and write
 * updates zero rows — answered as charter_changed/no_draft_charter,
 * never applied: true. Never a signed row, the status, or a lint
 * override; the decision log and provenance stay out of the table.
 */

import type { SupabaseClient } from "jsr:@supabase/supabase-js@2";
import { ARTICLE_KEYS, normalizeBody } from "../../../src/data/charterRules.ts";
import type { CharterBody } from "../../../src/data/charterTypes.ts";
import {
  applyClauseValue,
  bodySymbols,
  charterClauseFlags,
  charterClauseVerdict,
  getAtPath,
  hashCharterBody,
  REFUSAL_BI,
  type CharterClausePayload,
  type CharterRefusal,
} from "../../../src/data/charterInterview.ts";
import { RULES_PACK } from "../../../src/data/rulesPack.ts";

interface ClauseReply {
  actions: { kind: string; payload: Record<string, unknown> }[];
  warnings: string[];
  en: string;
  fr: string;
}

const CTX = {
  articleKeys: ARTICLE_KEYS as Record<string, string[]>,
  pack: RULES_PACK,
};

/**
 * The chat gate. Returns the filtered action list; pushes
 * `clause_refused:<code>` warnings and appends the refusal sentence to
 * the reply so a refused clause is an outcome the holder reads, never
 * a silent drop. Outside interview mode no clause files — the doc's
 * word and the code's word are the same.
 */
export function gateClauseActions(
  reply: ClauseReply,
  ctx: { interview: boolean; currentBody?: unknown; ownSymbols?: string[] },
): void {
  const kept: ClauseReply["actions"] = [];
  const refusals = new Set<CharterRefusal>();
  for (const a of reply.actions) {
    if (a.kind !== "draft_charter_clause") {
      kept.push(a);
      continue;
    }
    const refusal: CharterRefusal | null = !ctx.interview
      ? "not_interview"
      : ctx.currentBody == null
        ? "no_draft_charter"
        : charterClauseVerdict(a.payload as unknown as CharterClausePayload, {
            ...CTX,
            currentBody: ctx.currentBody,
            symbols: [
              ...bodySymbols(ctx.currentBody),
              /* The holder's own held and watched symbols — a clause
                 naming one names a security even off the lists (W6). */
              ...(ctx.ownSymbols ?? []),
            ],
          });
    if (refusal) {
      refusals.add(refusal);
      reply.warnings.push(`clause_refused:${refusal}`);
      continue;
    }
    /* Flags — the heuristics that can't be judged by words alone. The
       clause files; each kind is counted in warnings (never the text)
       and stored on the payload by the server — a flag a client or a
       model set on the way in is overwritten here (D40). */
    const flags = charterClauseFlags(a.payload as unknown as CharterClausePayload, CTX);
    (a.payload as Record<string, unknown>).flags = flags;
    for (const f of flags) reply.warnings.push(`clause_flagged:${f}`);
    kept.push(a);
  }
  reply.actions = kept;
  for (const r of refusals) {
    const bi = REFUSAL_BI[r];
    reply.en = `${reply.en} No clause was filed — ${bi.en}.`;
    reply.fr = `${reply.fr} Aucune clause n'a été déposée — ${bi.fr}.`;
  }
}

/**
 * Does this turn open the article's interview? The server decides from
 * stored turns — a user message carries meta.interviewArticle — never
 * from a client flag. An aborted first send (no stamp yet) retries as
 * the opening; a holder who rewrote the opening text still landed
 * under the mode. A fresh thread always opens.
 */
export async function interviewOpening(
  sb: SupabaseClient,
  threadId: string | null,
  userId: string,
  article: string,
): Promise<boolean> {
  if (!threadId) return true;
  const { data: earlier } = await sb
    .from("invest_chat_messages")
    .select("id")
    .eq("thread_id", threadId)
    .eq("user_id", userId)
    .eq("role", "user")
    .eq("meta->>interviewArticle", article)
    .limit(1);
  return (earlier ?? []).length === 0;
}

export interface ClauseConflict {
  field: string;
  proposed: unknown;
  current: unknown;
  /** The hash of the draft version the difference was read from — the
      holder's second accept carries it back as confirmChanged. */
  hash: string;
}

interface AcceptResult {
  ok: boolean;
  applied?: boolean;
  error?: string;
  status?: number;
  conflict?: ClauseConflict;
  /** The clause's flags, recomputed here — the server writes them on
      the stored card, never the client (D40). */
  flags?: string[];
}

const conflictOf = (
  clause: CharterClausePayload,
  normalized: CharterBody,
  hash: string,
): AcceptResult => ({
  ok: false,
  error: "charter_changed",
  status: 409,
  conflict: {
    field: clause.field,
    proposed: clause.value,
    current: getAtPath(normalized, clause.field),
    hash,
  },
});

/**
 * The §5 accept — a clause patches the holder's draft only.
 * `confirmChanged` is the hash of the version the holder confirmed the
 * difference on (the conflict's `hash`), never a bare boolean — a
 * confirm over a stale difference doesn't write. `confirmFlags` is the
 * flag kinds the holder confirmed on the card — a flagged clause needs
 * them all or it answers `needs_flag_confirm` and asks again (D40).
 */
export async function acceptCharterClause(
  sb: SupabaseClient,
  userId: string,
  payload: Record<string, unknown>,
  confirmChanged?: string,
  confirmFlags?: string[],
): Promise<AcceptResult> {
  const clause = payload as unknown as CharterClausePayload;
  const { data: draft } = await sb
    .from("invest_charters")
    .select("id, body, status, updated_at")
    .eq("user_id", userId)
    .eq("status", "draft")
    .maybeSingle();
  if (!draft) return { ok: false, error: "no_draft_charter", status: 409 };

  /* Same normalization on both sides — an old draft's raw shape never
     reads as "changed" just because it predates a default. A stored
     body malformed enough to break it can't take a patch — refuse as
     unreadable rather than crash the accept (W2). */
  let normalized: CharterBody;
  try {
    normalized = normalizeBody(draft.body as CharterBody);
  } catch {
    return { ok: false, error: "write_failed", status: 500 };
  }
  const currentHash = hashCharterBody(normalized);

  /* Changed since Tally drafted? Show the difference and ask again —
     the confirm the holder sends carries this version's hash. Checked
     before the verdict so a stale clause (a second accept included)
     answers with the difference, not a verdict against a moved draft. */
  const confirmed = typeof confirmChanged === "string" && confirmChanged === currentHash;
  if (clause.baseHash !== currentHash && !confirmed) {
    return conflictOf(clause, normalized, currentHash);
  }

  /* The verdict runs again — schema, limit direction, text rules — so a
     card that reached the inbox any other way is still refused. It
     reads the current body: a confirmed accept still can't loosen. */
  const refusal = charterClauseVerdict(clause, {
    ...CTX,
    currentBody: normalized,
    symbols: bodySymbols(normalized),
  });
  if (refusal) {
    return { ok: false, error: `clause_refused:${refusal}`, status: 400 };
  }
  /* The flags the gate stored at file time are recomputed now — the
     same current body, the same code. A stale or hand-edited flag list
     on the stored card is replaced by what the server sees. The extra
     confirm is enforced here too, not just on the card: a flagged
     clause accepts only when every recomputed kind was confirmed —
     an edited payload or an older client answers `needs_flag_confirm`
     with the server's list, and the card asks again (D40, T2). */
  const flags = charterClauseFlags(clause, CTX);
  if (flags.some((f) => !confirmFlags?.includes(f))) {
    return { ok: false, error: "needs_flag_confirm", status: 409, flags };
  }

  const next = applyClauseValue(normalized, clause.field, clause.value);
  /* Compare-and-swap on the row's updated_at — the trigger bumps it on
     any write, so a draft that moved or signed between read and write
     updates zero rows. (An eq on the body object would serialize as
     "eq.[object Object]" — PostgREST 400s, never a compare.)
     status:'draft' stays the second lock; .select("id") returns what
     the write touched. */
  const { data: updated, error } = await sb
    .from("invest_charters")
    .update({ body: next })
    .eq("id", draft.id)
    .eq("status", "draft")
    .eq("updated_at", draft.updated_at)
    .select("id");
  if (error) return { ok: false, error: "write_failed", status: 500 };
  if (!updated || updated.length !== 1) {
    const { data: again } = await sb
      .from("invest_charters")
      .select("id")
      .eq("user_id", userId)
      .eq("status", "draft")
      .maybeSingle();
    if (!again) return { ok: false, error: "no_draft_charter", status: 409 };
    const { data: fresh } = await sb
      .from("invest_charters")
      .select("body")
      .eq("id", again.id)
      .maybeSingle();
    const reBody = normalizeBody((fresh?.body ?? draft.body) as CharterBody);
    return conflictOf(clause, reBody, hashCharterBody(reBody));
  }
  return { ok: true, applied: true, flags };
}
