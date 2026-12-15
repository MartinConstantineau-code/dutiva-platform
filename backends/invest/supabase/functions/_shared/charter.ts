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
import { charterLiveExact, heldBets, mapCharter } from "../../../src/data/charterLive.ts";
import { planConfirm, planSign } from "../../../src/data/charterSign.ts";
import {
  lastLoggedReview,
  loggedOverrides,
  mapDecision,
  planAnswer,
  planReview,
} from "../../../src/data/charterLog.ts";
import { RULES_PACK } from "../../../src/data/rulesPack.ts";
import type { CharterDecision, InvestCharter } from "../../../src/data/charterTypes.ts";
import type { InvestThesis } from "../../../src/data/types.ts";
import { json } from "./db.ts";

/** Enough daily marks for a high a year back. */
const HISTORY_DAYS = 400;

export async function loadCharters(sb: SupabaseClient, userId: string): Promise<InvestCharter[]> {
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
export async function bookHistory(sb: SupabaseClient, userId: string): Promise<string[]> {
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
  const [history, log] = await Promise.all([bookHistory(sb, userId), loadDecisions(sb, userId)]);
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
    .update({ eval_state: e.state, eval_detail: e, last_evaluated_at: now.toISOString() })
    .eq("id", active.id);
  return !error;
}

/** sign-charter — the holder signs; the server re-lints and versions. */
export async function signCharter(
  sb: SupabaseClient,
  userId: string,
  body: Record<string, unknown>,
  live: { marked: MarkedPosition[]; theses: InvestThesis[]; totalValue: string | null },
): Promise<Response> {
  const rows = await loadCharters(sb, userId);
  const draft = rows.find((r) => r.id === String(body.draftId ?? "") && r.status === "draft");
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
    name: String(body.name ?? ""),
    reason: String(body.reason ?? ""),
    now,
    investable: exactL.investable,
    portfolioValue: exactL.portfolioValue,
    bets: heldBets(exactL),
    drawdownPct: drawdownFromHighExact(history),
  });
  if (!plan.ok) {
    return json(
      { error: `charter_${plan.error}`, findings: plan.findings?.map((f) => f.id) ?? [] },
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
  /* Superseding, signing and the review log commit in one database
     transaction. The base revision makes a draft saved after this read a
     conflict instead of overwrite authority; the same advisory lock as
     draft admission serializes whichever write wins. */
  const { error } = await sb.rpc("invest_charter_sign_commit", {
    p_user_id: userId,
    p_draft_id: draft.id,
    p_base_revision: Number(draft.syncRevision),
    p_body: draft.body,
    p_version: plan.version,
    p_rules_pack: RULES_PACK.version,
    p_change_reason: String(body.reason ?? "").trim() || null,
    p_signed_at: now.toISOString(),
    p_signed_name: String(body.name ?? "").trim(),
    p_stress_edit: plan.stressEdit,
    p_effective_at: plan.effectiveAt,
    p_eval_state: plan.stressEdit ? null : e.state,
    p_eval_detail: plan.stressEdit ? null : e,
    p_last_evaluated_at: plan.stressEdit ? null : now.toISOString(),
    p_supersedes: plan.supersedes,
    p_review_what: review?.ok ? `Annual review — version ${plan.version}` : null,
    p_review_why: review?.ok ? String(body.reason ?? "").trim() : null,
    p_review_payload: review?.ok ? { results: review.results } : null,
  });
  if (error) {
    const detail = `${error.message ?? ""} ${error.details ?? ""}`;
    if (detail.includes("sync_conflict")) return json({ error: "sync_conflict" }, 409);
    return json({ error: "write_failed" }, 500);
  }
  return json({
    ok: true,
    version: plan.version,
    stressEdit: plan.stressEdit,
    effectiveAt: plan.effectiveAt,
  });
}

/** confirm-charter — a stress edit's wait is over and the holder confirms again. */
export async function confirmCharter(
  sb: SupabaseClient,
  userId: string,
  body: Record<string, unknown>,
): Promise<Response> {
  const rows = await loadCharters(sb, userId);
  const plan = planConfirm(rows, String(body.id ?? ""), new Date());
  if (!plan.ok) return json({ error: `charter_${plan.error}` }, 409);
  /* Confirming and superseding the version in force are one lifecycle
     transaction. The database checks the waiting state again under the row
     lock, so a withdraw that won the race cannot be confirmed afterwards. */
  const { error } = await sb.rpc("invest_charter_confirm_commit", {
    p_user_id: userId,
    p_charter_id: plan.id,
    p_supersedes: plan.supersedes,
  });
  if (error) {
    const detail = `${error.message ?? ""} ${error.details ?? ""}`;
    if (detail.includes("nothing_waiting")) return json({ error: "charter_nothing_waiting" }, 409);
    if (detail.includes("still_waiting")) return json({ error: "charter_still_waiting" }, 409);
    if (detail.includes("sync_conflict")) return json({ error: "sync_conflict" }, 409);
    return json({ error: "write_failed" }, 500);
  }
  return json({ ok: true });
}

/** withdraw-charter — drops a stress edit still waiting; the version in force stays. */
export async function withdrawCharter(
  sb: SupabaseClient,
  userId: string,
  body: Record<string, unknown>,
): Promise<Response> {
  const { data, error } = await sb
    .from("invest_charters")
    .update({ status: "superseded" })
    .eq("id", String(body.id ?? ""))
    .eq("user_id", userId)
    .eq("status", "signed")
    .eq("stress_edit", true)
    .is("confirmed_at", null)
    .select("id");
  if (error) return json({ error: "write_failed" }, 500);
  if (!data?.length) return json({ error: "charter_nothing_waiting" }, 409);
  return json({ ok: true });
}

/** answer-decision — the holder's check-back on a logged decision (A10.2). */
export async function answerDecision(
  sb: SupabaseClient,
  userId: string,
  body: Record<string, unknown>,
): Promise<Response> {
  const { data } = await sb
    .from("invest_decisions")
    .select("*")
    .eq("id", String(body.id ?? ""))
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
  const { data: saved, error } = await sb
    .from("invest_decisions")
    .update({ outcome: plan.outcome, outcome_note: plan.note, checked_at: now.toISOString() })
    .eq("id", String(data.id))
    .eq("user_id", userId)
    .is("outcome", null)
    .select("id");
  if (error) return json({ error: "write_failed" }, 500);
  if (!saved?.length) return json({ error: "decision_answered" }, 409);
  return json({ ok: true });
}
