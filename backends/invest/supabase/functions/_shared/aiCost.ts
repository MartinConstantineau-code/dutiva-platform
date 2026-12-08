/**
 * aiCost.ts — per-turn cost and the monthly ceiling (ADR-0006). Prices are
 * data (`ai_model_prices`), never code: a call's estimated cost is
 * `tokens × price`, logged on the telemetry row. Two states log NULL —
 * never a guess: `unpriced` when the provider has no price row, and
 * `unknown` when the provider never reported its usage. A provider's
 * monthly ceiling is data too (`ai_monthly_budget`); near it the founder
 * gets a staff notice, at it the rung stops serving and the turn walks
 * to the next rung or the existing "Tally is unavailable" path. Every
 * rung walk — chat, draft, both ambient calls, vision — goes through the
 * same gate. The month's sums run in SQL (`ai_cost_month_provider_spend`,
 * `ai_cost_daily`): Postgres counts what the API's row cap would hide.
 * Months are Toronto months, the calendar the founder reads. Nothing
 * here ever returns a holder id or a message body.
 */
import type { SupabaseClient } from "jsr:@supabase/supabase-js@2";

export interface AiPrice {
  providerId: string;
  inputPerMtok: number;
  outputPerMtok: number;
  ccy: string;
  checkedOn: string;
  sourceUrl: string;
}

export interface AiBudget {
  providerId: string;
  ceiling: number;
  ccy: string;
  /** Fraction of the ceiling that counts as "near" — default 0.9. */
  near: number;
}

export type CostState = "ok" | "unpriced" | "unknown";

/** Price rows keyed by provider id — one select per turn, not per call. */
export async function loadAiPrices(sb: SupabaseClient): Promise<Map<string, AiPrice>> {
  const { data } = await sb
    .from("ai_model_prices")
    .select("provider_id, input_per_mtok, output_per_mtok, ccy, checked_on, source_url");
  return new Map(
    (data ?? []).map((r) => [
      String(r.provider_id),
      {
        providerId: String(r.provider_id),
        inputPerMtok: Number(r.input_per_mtok),
        outputPerMtok: Number(r.output_per_mtok),
        ccy: String(r.ccy ?? "USD"),
        checkedOn: String(r.checked_on ?? ""),
        sourceUrl: String(r.source_url ?? ""),
      },
    ]),
  );
}

/** Budget rows keyed by provider id. */
export async function loadAiBudgets(sb: SupabaseClient): Promise<Map<string, AiBudget>> {
  const { data } = await sb.from("ai_monthly_budget").select("provider_id, ceiling, ccy, near");
  return new Map(
    (data ?? []).map((r) => [
      String(r.provider_id),
      {
        providerId: String(r.provider_id),
        ceiling: Number(r.ceiling),
        ccy: String(r.ccy ?? "USD"),
        near: Number(r.near ?? 0.9),
      },
    ]),
  );
}

/**
 * The estimated cost of one call, as telemetry fields. `unpriced`: no
 * price row — the rung logs nothing rather than inventing a figure the
 * books can't source. `unknown`: usage metadata never arrived (a stream
 * cut before its metadata event) — NULL too, since zero would log a
 * free call that wasn't. Both stay out of the spend sums; the staff
 * report counts them beside it so the founder sees what isn't counted.
 */
export function estimateCost(
  price: AiPrice | null | undefined,
  promptTokens: number | null,
  completionTokens: number | null,
): { cost: number | null; ccy: string | null; state: CostState } {
  if (!price) return { cost: null, ccy: null, state: "unpriced" };
  if (promptTokens === null || completionTokens === null) {
    return { cost: null, ccy: price.ccy, state: "unknown" };
  }
  const cost =
    (promptTokens * price.inputPerMtok + completionTokens * price.outputPerMtok) / 1_000_000;
  return { cost: Math.round(cost * 1e6) / 1e6, ccy: price.ccy, state: "ok" };
}

/** Telemetry columns for one call's cost — spread onto the row. */
export function costTelemetry(
  price: AiPrice | null | undefined,
  promptTokens: number | null,
  completionTokens: number | null,
): { estimated_cost: number | null; cost_ccy: string | null; cost_state: CostState } {
  const e = estimateCost(price, promptTokens, completionTokens);
  return { estimated_cost: e.cost, cost_ccy: e.ccy, cost_state: e.state };
}

/** What the ceiling verdict is for a rung this month. */
export function budgetVerdict(
  spend: number,
  budget: AiBudget | null | undefined,
): "uncapped" | "ok" | "near" | "reached" {
  if (!budget) return "uncapped";
  if (spend >= budget.ceiling) return "reached";
  if (spend >= budget.ceiling * budget.near) return "near";
  return "ok";
}

/** Toronto month key — "2026-11" — the calendar the founder reads. */
export function torontoMonthKey(d = new Date()): string {
  const parts = new Intl.DateTimeFormat("en-CA", {
    timeZone: "America/Toronto",
    year: "numeric",
    month: "2-digit",
  }).formatToParts(d);
  const pick = (t: string) => parts.find((x) => x.type === t)?.value ?? "00";
  return `${pick("year")}-${pick("month")}`;
}

/** One turn's spend ledger: prices, budgets and cached month sums. */
export interface SpendGate {
  prices: Map<string, AiPrice>;
  budgets: Map<string, AiBudget>;
  /** Cached per turn; null means the spend couldn't be read. */
  spends: Map<string, number | null>;
  monthKey: string;
}

export async function openSpendGate(sb: SupabaseClient): Promise<SpendGate> {
  const [prices, budgets] = await Promise.all([loadAiPrices(sb), loadAiBudgets(sb)]);
  return { prices, budgets, spends: new Map(), monthKey: torontoMonthKey() };
}

/** The side effects a ceiling check needs — injected so tests stay pure. */
export interface CeilingDeps {
  /** This Toronto month's logged spend on the provider, via SQL.
      NULL means unreadable — never read as 0. */
  spend(providerId: string): Promise<number | null>;
  telemetry(ev: Record<string, unknown>): Promise<unknown>;
  notice(key: string, kind: string, detail: Record<string, unknown>): Promise<unknown>;
}

/**
 * The ceiling check every rung walk shares. Returns true when the rung
 * is at its ceiling: it writes `skipped_ceiling` telemetry, fires the
 * once-a-month notice, and the walk moves to the next rung. `near`
 * still serves — it only warns — so the founder hears about it before
 * the rung goes dark.
 */

/** A provider walk is capped only when every candidate rung was skipped by
    its ceiling — failures of uncapped or unbudgeted rungs stay ordinary
    model-unavailability failures. */
export function allRungsSkippedByCeiling(skipped: number, candidates: number): boolean {
  return candidates > 0 && skipped === candidates;
}

export async function rungSkippedByCeiling(
  deps: CeilingDeps,
  gate: SpendGate,
  p: { id: string; rung: number },
  route: string,
): Promise<boolean> {
  const budget = gate.budgets.get(p.id);
  if (!budget) return false;
  if (!gate.spends.has(p.id)) gate.spends.set(p.id, await deps.spend(p.id));
  const spend = gate.spends.get(p.id);
  /* Fail closed: a budgeted rung whose spend can't be read is skipped —
     an unknown spend never passes, the same rule the Charter's momentum
     guardrail follows. The founder hears it once a Toronto month. */
  if (spend == null) {
    await deps.telemetry({
      route,
      provider_id: p.id,
      rung: p.rung,
      latency_ms: 0,
      outcome: "skipped_ceiling",
      detail: { reason: "spend_unreadable", month: gate.monthKey },
    });
    await deps.notice(`spend_unreadable:${p.id}:${gate.monthKey}`, "spend_unreadable", {
      provider: p.id,
      month: gate.monthKey,
    });
    return true;
  }
  const verdict = budgetVerdict(spend, budget);
  if (verdict === "reached") {
    await deps.telemetry({
      route,
      provider_id: p.id,
      rung: p.rung,
      latency_ms: 0,
      outcome: "skipped_ceiling",
      detail: {
        spend,
        ceiling: budget.ceiling,
        ccy: budget.ccy,
        month: gate.monthKey,
      },
    });
    await deps.notice(`spend_reached:${p.id}:${gate.monthKey}`, "spend_reached", {
      provider: p.id,
      spend,
      ceiling: budget.ceiling,
      ccy: budget.ccy,
      month: gate.monthKey,
    });
    return true;
  }
  if (verdict === "near") {
    await deps.notice(`spend_near:${p.id}:${gate.monthKey}`, "spend_near", {
      provider: p.id,
      spend,
      ceiling: budget.ceiling,
      ccy: budget.ccy,
      month: gate.monthKey,
    });
  }
  return false;
}

/** This Toronto month's logged spend on a provider — summed in SQL.
    NULL when the sum can't be read: an unreadable budget is unknown,
    and unknown never passes. */
export async function monthSpend(sb: SupabaseClient, providerId: string): Promise<number | null> {
  const { data, error } = await sb.rpc("ai_cost_month_provider_spend");
  if (error || !data) return null;
  const row = data.find((r: { provider_id?: unknown }) => String(r.provider_id) === providerId);
  return Number(row?.spend ?? 0);
}

/**
 * One staff notice per (kind, provider, month): the key makes a repeat
 * insert a no-op, so the founder sees it once, not once a turn.
 */
export async function notifyStaffOnce(
  sb: SupabaseClient,
  key: string,
  kind: string,
  detail: Record<string, unknown>,
): Promise<void> {
  await sb
    .from("ai_staff_notices")
    .upsert(
      { nkey: key, kind, provider_id: String(detail.provider ?? ""), detail },
      { onConflict: "nkey", ignoreDuplicates: true },
    );
}

/**
 * The staff-only report: daily estimated cost by route (Toronto days),
 * this Toronto month's total against each budget, how many calls logged
 * an unknown or unpriced cost, and open notices. All sums run in SQL —
 * no user_id column is ever selected, no body can leak.
 */
export async function aiSpendReport(sb: SupabaseClient): Promise<{
  daily: {
    day: string;
    route: string;
    ccy: string;
    cost: number;
    unknownCalls: number;
    unpricedCalls: number;
  }[];
  month: {
    providerId: string;
    spend: number | null;
    ccy: string;
    verdict: string;
    ceiling: number | null;
    unknownCalls: number;
    unpricedCalls: number;
    /** The SQL sum itself failed — never rendered as 0. */
    unreadable?: boolean;
  }[];
  monthKey: string;
  notices: { kind: string; providerId: string; detail: Record<string, unknown>; at: string }[];
}> {
  const [{ data: dailyRows }, { data: monthRows, error: monthErr }, budgets] = await Promise.all([
    sb.rpc("ai_cost_daily", { p_days: 31 }),
    sb.rpc("ai_cost_month_provider_spend"),
    loadAiBudgets(sb),
  ]);
  const monthUnreadable = !!monthErr || monthRows == null;
  const byProvider = new Map<
    string,
    { spend: number; unknownCalls: number; unpricedCalls: number }
  >(
    ((monthRows ?? []) as Record<string, unknown>[]).map((r) => [
      String(r.provider_id),
      {
        spend: Number(r.spend ?? 0),
        unknownCalls: Number(r.unknown_calls ?? 0),
        unpricedCalls: Number(r.unpriced_calls ?? 0),
      },
    ]),
  );
  const pids = new Set<string>([...byProvider.keys(), ...budgets.keys()]);
  const month = [...pids].map((providerId) => {
    const b = budgets.get(providerId);
    const m = byProvider.get(providerId);
    if (monthUnreadable) {
      return {
        providerId,
        spend: null,
        ccy: b?.ccy ?? "?",
        verdict: "unreadable",
        ceiling: b?.ceiling ?? null,
        unknownCalls: 0,
        unpricedCalls: 0,
        unreadable: true,
      };
    }
    const spend = Math.round((m?.spend ?? 0) * 1e6) / 1e6;
    return {
      providerId,
      spend,
      ccy: b?.ccy ?? "?",
      verdict: budgetVerdict(spend, b),
      ceiling: b?.ceiling ?? null,
      unknownCalls: m?.unknownCalls ?? 0,
      unpricedCalls: m?.unpricedCalls ?? 0,
    };
  });
  const { data: notices } = await sb
    .from("ai_staff_notices")
    .select("kind, provider_id, detail, created_at")
    .order("created_at", { ascending: false })
    .limit(10);
  return {
    daily: (dailyRows ?? []).map((r: Record<string, unknown>) => ({
      day: String(r.day),
      route: String(r.route),
      ccy: String(r.cost_ccy ?? "?"),
      cost: Number(r.cost ?? 0),
      unknownCalls: Number(r.unknown_calls ?? 0),
      unpricedCalls: Number(r.unpriced_calls ?? 0),
    })),
    month,
    monthKey: torontoMonthKey(),
    notices: (notices ?? []).map((n) => ({
      kind: String(n.kind),
      providerId: String(n.provider_id ?? ""),
      detail: (n.detail ?? {}) as Record<string, unknown>,
      at: String(n.created_at),
    })),
  };
}
