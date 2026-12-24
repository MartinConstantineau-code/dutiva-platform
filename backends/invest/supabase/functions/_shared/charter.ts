/**
 * The Charter on the server (docs/CHARTER.md, D33): the daily check's
 * Charter pass, and the human-invoked sign / confirm / withdraw actions.
 * Every decision runs the shared modules in src/data — the same lint the
 * builder shows, the same evaluation the dev seed runs — so the server
 * never disagrees with what the holder saw.
 */
import type { SupabaseClient } from "jsr:@supabase/supabase-js@2";
import type { MarkedPosition } from "../../../src/data/bookkeeping.ts";
import {
  activeCharter,
  drawdownFromHighExact,
  evaluateCharter,
} from "../../../src/data/charterEval.ts";
import {
  charterLiveExact,
  heldBets,
  mapCharter,
} from "../../../src/data/charterLive.ts";
import { planConfirm, planSign } from "../../../src/data/charterSign.ts";
import {
  lastLoggedReview,
  loggedOverrides,
  mapDecision,
  planAnswer,
  planReview,
} from "../../../src/data/charterLog.ts";
import { RULES_PACK } from "../../../src/data/rulesPack.ts";
import type {
  CharterDecision,
  InvestCharter,
} from "../../../src/data/charterTypes.ts";
import type { InvestThesis } from "../../../src/data/types.ts";
import { json } from "./db.ts";

/** Enough daily marks for a high a year back. */
const HISTORY_DAYS = 400;

const UUID_RE =
  /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;

function canonicalJson(value: unknown): string {
  if (Array.isArray(value)) return `[${value.map(canonicalJson).join(",")}]`;
  if (value && typeof value === "object") {
    return `{${
      Object.entries(value as Record<string, unknown>)
        .sort(([a], [b]) => a.localeCompare(b))
        .map(([k, v]) => `${JSON.stringify(k)}:${canonicalJson(v)}`)
        .join(",")
    }}`;
  }
  return JSON.stringify(value);
}

async function fallbackOperationId(
  userId: string,
  action: string,
  client: unknown,
): Promise<string> {
  const digest = await crypto.subtle.digest(
    "SHA-256",
    new TextEncoder().encode(`${userId}:${action}:${canonicalJson(client)}`),
  );
  const hex = [...new Uint8Array(digest)].map((b) =>
    b.toString(16).padStart(2, "0")
  ).join("");
  return `${hex.slice(0, 8)}-${hex.slice(8, 12)}-${hex.slice(12, 16)}-${
    hex.slice(16, 20)
  }-${hex.slice(20, 32)}`;
}

async function lifecycleOperationId(
  userId: string,
  action: string,
  client: unknown,
  given: unknown,
): Promise<string | null> {
  if (typeof given === "string" && UUID_RE.test(given)) return given;
  if (given !== undefined) return null;
  return await fallbackOperationId(userId, action, client);
}

async function lifecycleReplay(
  sb: SupabaseClient,
  userId: string,
  operationId: string,
  action: string,
  client: unknown,
): Promise<Response | null> {
  const { data, error } = await sb.rpc("invest_charter_lifecycle_replay", {
    p_user_id: userId,
    p_operation_id: operationId,
    p_action: action,
    p_client: client,
  });
  if (error) {
    const detail = `${error.message ?? ""} ${error.details ?? ""}`;
    if (detail.includes("key_conflict")) {
      return json({ error: "key_conflict" }, 409);
    }
    return json({ error: "write_failed" }, 500);
  }
  return data ? json(data) : null;
}

function lifecycleError(
  error: { message?: string; details?: string | null },
  action: string,
): Response {
  const detail = `${error.message ?? ""} ${error.details ?? ""}`;
  if (detail.includes("key_conflict")) {
    return json({ error: "key_conflict" }, 409);
  }
  if (detail.includes("sync_conflict")) {
    return json({ error: "sync_conflict" }, 409);
  }
  if (detail.includes("nothing_waiting")) {
    return json({ error: "charter_nothing_waiting" }, 409);
  }
  if (detail.includes("still_waiting")) {
    return json({ error: "charter_still_waiting" }, 409);
  }
  if (detail.includes("decision_not_found")) {
    return json({ error: "decision_not_found" }, 404);
  }
  if (detail.includes("decision_answered")) {
    return json({ error: "decision_answered" }, 409);
  }
  if (detail.includes("decision_not_due")) {
    return json({ error: "decision_not_due" }, 409);
  }
  if (detail.includes("bad_outcome") || detail.includes("bad_answer_commit")) {
    return json(
      { error: action === "answer" ? "bad_outcome" : "write_failed" },
      action === "answer" ? 409 : 500,
    );
  }
  return json({ error: "write_failed" }, 500);
}

export async function loadCharters(
  sb: SupabaseClient,
  userId: string,
): Promise<InvestCharter[]> {
  const { data, error } = await sb
    .from("invest_charters")
    .select("*")
    .eq("user_id", userId)
    .order("version", { ascending: false });
  if (error) throw new Error(`invest_charters:${error.message}`);
  return (data ?? []).map((r) => mapCharter(r as Record<string, unknown>));
}

/** The holder's decision log, newest first (A10.2). */
export async function loadDecisions(
  sb: SupabaseClient,
  userId: string,
): Promise<CharterDecision[]> {
  const { data, error } = await sb
    .from("invest_decisions")
    .select("*")
    .eq("user_id", userId)
    .order("created_at", { ascending: false });
  if (error) throw new Error(`invest_decisions:${error.message}`);
  return (data ?? []).map((r) => mapDecision(r as Record<string, unknown>));
}

/** The book-level daily marks, oldest first. */
export async function bookHistory(
  sb: SupabaseClient,
  userId: string,
): Promise<string[]> {
  const { data, error } = await sb
    .from("invest_book_snapshots")
    .select("value_text:value::text, mark_date")
    .eq("user_id", userId)
    .is("account_id", null)
    .order("mark_date", { ascending: false })
    .limit(HISTORY_DAYS);
  if (error) throw new Error(`invest_book_snapshots:${error.message}`);
  return (data ?? []).map((r) => String(r.value_text)).reverse();
}

/** The daily check's Charter pass — writes the plan state on the version in force. */
export async function charterPass(
  sb: SupabaseClient,
  userId: string,
  marked: MarkedPosition[],
  theses: InvestThesis[],
  totalValue: string | null,
  now: Date,
): Promise<boolean> {
  const rows = await loadCharters(sb, userId);
  const active = activeCharter(rows);
  if (!active) return false;
  const live = charterLiveExact(marked, theses, totalValue);
  const [history, log] = await Promise.all([
    bookHistory(sb, userId),
    loadDecisions(sb, userId),
  ]);
  const e = evaluateCharter({
    body: active.body,
    positions: live.positions,
    bets: live.bets,
    history,
    signedAt: active.signedAt,
    portfolioValue: live.portfolioValue,
    overrides: loggedOverrides(log),
    reviewedAt: lastLoggedReview(log),
    now,
  });
  const { error } = await sb
    .from("invest_charters")
    .update({
      eval_state: e.state,
      eval_detail: e,
      last_evaluated_at: now.toISOString(),
    })
    .eq("id", active.id);
  return !error;
}

/** sign-charter — the holder signs; the server re-lints and versions. */
export async function signCharter(
  sb: SupabaseClient,
  userId: string,
  body: Record<string, unknown>,
  live: {
    marked: MarkedPosition[];
    theses: InvestThesis[];
    totalValue: string | null;
  },
): Promise<Response> {
  const draftId = String(body.draftId ?? "");
  const name = String(body.name ?? "");
  const reason = String(body.reason ?? "");
  const exactFacts = body.baseRevision !== undefined && body.body !== undefined;
  const baseRevision = Number(body.baseRevision);
  if (
    !exactFacts || !Number.isSafeInteger(baseRevision) || baseRevision < 1 ||
    !body.body || typeof body.body !== "object" || Array.isArray(body.body)
  ) {
    return json({ error: "bad_sign_request" }, 400);
  }
  const client: Record<string, unknown> = {
    draftId,
    name,
    reason,
    review: body.review ?? null,
    baseRevision,
    body: body.body,
  };
  const operationId = await lifecycleOperationId(
    userId,
    "sign",
    client,
    body.operationId,
  );
  if (!operationId) return json({ error: "bad_operation_id" }, 400);
  const replayed = await lifecycleReplay(
    sb,
    userId,
    operationId,
    "sign",
    client,
  );
  if (replayed) return replayed;

  const rows = await loadCharters(sb, userId);
  const draft = rows.find((r) => r.id === draftId && r.status === "draft");
  if (!draft) return json({ error: "draft_not_found" }, 404);
  const now = new Date();
  /* The guided annual review signs through here: every falsification
     test answered, then the review date is stamped server-side. */
  let review: ReturnType<typeof planReview> | null = null;
  if (body.review !== undefined) {
    review = planReview(draft.body, body.review, now);
    if (!review.ok) return json({ error: `charter_${review.error}` }, 409);
    draft.body = review.body;
  }
  const exactL = charterLiveExact(live.marked, live.theses, live.totalValue);
  const history = await bookHistory(sb, userId);
  const overrides = loggedOverrides(await loadDecisions(sb, userId));
  const plan = planSign({
    rows: rows.filter((r) => r.status !== "draft"),
    body: draft.body,
    overrides,
    name,
    reason,
    now,
    investable: exactL.investable,
    portfolioValue: exactL.portfolioValue,
    bets: heldBets(exactL),
    drawdownPct: drawdownFromHighExact(history),
  });
  if (!plan.ok) {
    return json(
      {
        error: `charter_${plan.error}`,
        findings: plan.findings?.map((f) => f.id) ?? [],
      },
      409,
    );
  }
  const e = evaluateCharter({
    body: draft.body,
    positions: exactL.positions,
    bets: exactL.bets,
    history,
    signedAt: now.toISOString(),
    portfolioValue: exactL.portfolioValue,
    overrides,
    now,
  });
  if (!draft.syncRevision) return json({ error: "sync_conflict" }, 409);
  /* Superseding, signing, the review log and the exact retry receipt commit
     in one transaction. The client-owned body/base revision are part of the
     operation identity; verdict facts remain server-computed commit data. */
  const { data, error } = await sb.rpc("invest_charter_lifecycle_commit", {
    p_user_id: userId,
    p_operation_id: operationId,
    p_action: "sign",
    p_request: {
      client,
      commit: {
        finalBody: draft.body,
        version: plan.version,
        rulesPack: RULES_PACK.version,
        changeReason: reason.trim() || null,
        signedAt: now.toISOString(),
        signedName: name.trim(),
        stressEdit: plan.stressEdit,
        effectiveAt: plan.effectiveAt,
        evalState: plan.stressEdit ? null : e.state,
        evalDetail: plan.stressEdit ? null : e,
        lastEvaluatedAt: plan.stressEdit ? null : now.toISOString(),
        supersedes: plan.supersedes,
        reviewWhat: review?.ok
          ? `Annual review — version ${plan.version}`
          : null,
        reviewWhy: review?.ok ? reason.trim() : null,
        reviewPayload: review?.ok ? { results: review.results } : null,
      },
    },
  });
  if (error) return lifecycleError(error, "sign");
  return json(
    data ?? {
      ok: true,
      version: plan.version,
      stressEdit: plan.stressEdit,
      effectiveAt: plan.effectiveAt,
    },
  );
}

/** confirm-charter — a stress edit's wait is over and the holder confirms again. */
export async function confirmCharter(
  sb: SupabaseClient,
  userId: string,
  body: Record<string, unknown>,
): Promise<Response> {
  const client = { id: String(body.id ?? "") };
  const operationId = await lifecycleOperationId(
    userId,
    "confirm",
    client,
    body.operationId,
  );
  if (!operationId) return json({ error: "bad_operation_id" }, 400);
  const replayed = await lifecycleReplay(
    sb,
    userId,
    operationId,
    "confirm",
    client,
  );
  if (replayed) return replayed;

  const rows = await loadCharters(sb, userId);
  const plan = planConfirm(rows, client.id, new Date());
  if (!plan.ok) return json({ error: `charter_${plan.error}` }, 409);
  const { data, error } = await sb.rpc("invest_charter_lifecycle_commit", {
    p_user_id: userId,
    p_operation_id: operationId,
    p_action: "confirm",
    p_request: {
      client,
      commit: { supersedes: plan.supersedes },
    },
  });
  if (error) return lifecycleError(error, "confirm");
  return json(data ?? { ok: true });
}

/** withdraw-charter — drops a stress edit still waiting; the version in force stays. */
export async function withdrawCharter(
  sb: SupabaseClient,
  userId: string,
  body: Record<string, unknown>,
): Promise<Response> {
  const client = { id: String(body.id ?? "") };
  const operationId = await lifecycleOperationId(
    userId,
    "withdraw",
    client,
    body.operationId,
  );
  if (!operationId) return json({ error: "bad_operation_id" }, 400);
  const replayed = await lifecycleReplay(
    sb,
    userId,
    operationId,
    "withdraw",
    client,
  );
  if (replayed) return replayed;

  const { data, error } = await sb.rpc("invest_charter_lifecycle_commit", {
    p_user_id: userId,
    p_operation_id: operationId,
    p_action: "withdraw",
    p_request: { client, commit: {} },
  });
  if (error) return lifecycleError(error, "withdraw");
  return json(data ?? { ok: true });
}

/** answer-decision — the holder's check-back on a logged decision (A10.2). */
export async function answerDecision(
  sb: SupabaseClient,
  userId: string,
  body: Record<string, unknown>,
): Promise<Response> {
  const note = typeof body.note === "string"
    ? body.note.trim().slice(0, 2000) || null
    : null;
  const client = {
    id: String(body.id ?? ""),
    outcome: String(body.outcome ?? ""),
    note,
  };
  const operationId = await lifecycleOperationId(
    userId,
    "answer",
    client,
    body.operationId,
  );
  if (!operationId) return json({ error: "bad_operation_id" }, 400);
  const replayed = await lifecycleReplay(
    sb,
    userId,
    operationId,
    "answer",
    client,
  );
  if (replayed) return replayed;

  const { data } = await sb
    .from("invest_decisions")
    .select("*")
    .eq("id", client.id)
    .eq("user_id", userId)
    .maybeSingle();
  if (!data) return json({ error: "decision_not_found" }, 404);
  const now = new Date();
  const plan = planAnswer(
    mapDecision(data as Record<string, unknown>),
    body.outcome,
    body.note,
    now,
  );
  if (!plan.ok) return json({ error: plan.error }, 409);
  const { data: committed, error } = await sb.rpc(
    "invest_charter_lifecycle_commit",
    {
      p_user_id: userId,
      p_operation_id: operationId,
      p_action: "answer",
      p_request: {
        client,
        commit: { checkedAt: now.toISOString() },
      },
    },
  );
  if (error) return lifecycleError(error, "answer");
  return json(committed ?? { ok: true });
}
