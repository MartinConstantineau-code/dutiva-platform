/**
 * api.ts — row mapping and the single read/write layer. snake_case stays in
 * Postgres; domain objects are camelCase at the boundary. Reads fail loudly:
 * every query returns a ReadResult, never a silent empty book.
 */
import type { SupabaseClient } from "jsr:@supabase/supabase-js@2";
import type { PlanBreak } from "./charterTypes.ts";
import { decimalText, fromScaled, toScaled } from "./fx.ts";
import type {
  AccessGrant,
  InviteRequest,
  InviteRequestStatus,
  AgentSuggestion,
  ChatAttachment,
  ChatMessage,
  ChatThread,
  InvestAccount,
  InvestBenchmarkMark,
  InvestBookSnapshot,
  InvestBotRun,
  InvestCashEvent,
  InvestGoal,
  InvestMemory,
  InvestNewsItem,
  InvestOrder,
  InvestPosition,
  InvestScanItem,
  InvestSignal,
  InvestStrategy,
  CheckAnswer,
  InvestThesis,
  InvestThesisEvent,
  InvestUserProfile,
  InvestWatchItem,
  MarketSnapshot,
  NewsSourceMute,
  OrderFill,
  Profile,
  ReadResult,
  RecurringContribution,
  StressScenario,
} from "./types.ts";

function ok<T>(data: T): ReadResult<T> {
  return { ok: true, data };
}
function fail<T>(code: string, message: string): ReadResult<T> {
  return { ok: false, error: { code, message } };
}

type Row = Record<string, unknown>;
const s = (v: unknown): string | null => (v === null || v === undefined ? null : String(v));
const n = (v: unknown): number | null => (v === null || v === undefined ? null : Number(v));

/**
 * Postgres numeric columns per table. PostgREST sends numeric as a JSON
 * number, so digits past float precision are gone before the mapper runs —
 * reads request each one again as `<col>_text:<col>::text` (exactSelect) and
 * the mappers prefer that alias.
 */
export const NUMERIC_COLUMNS = {
  invest_accounts: ["cash_balance"],
  invest_positions: ["quantity", "avg_cost", "last_price", "target_weight_pct"],
  invest_goals: ["target", "baseline"],
  invest_market_snapshots: [
    "price",
    "prev_close",
    "ma50",
    "ma200",
    "rsi14",
    "return_7d",
    "return_30d",
    "vol_30d",
    "week_52_high",
    "week_52_low",
  ],
  fx_rates: ["rate"],
  invest_benchmark_marks: ["close"],
  invest_orders: ["quantity", "limit_price", "requested_price", "executed_price"],
  invest_order_fills: ["quantity", "price", "avg_cost_at_fill"],
  invest_book_snapshots: ["value"],
  invest_cash_events: ["amount", "balance_after"],
  invest_recurring_contributions: ["amount"],
} as const satisfies Record<string, readonly string[]>;

export type ExactTable = keyof typeof NUMERIC_COLUMNS;

/** `*` plus a text cast of every numeric column — the exact digits ride beside the float. */
export function exactSelect(table: ExactTable, columns = "*"): string {
  return [columns, ...NUMERIC_COLUMNS[table].map((c) => `${c}_text:${c}::text`)].join(",");
}

/** Raw row with each `<col>_text` alias folded back over its column (exports). */
export function foldExact(table: ExactTable, r: Row): Row {
  const out: Row = { ...r };
  for (const c of NUMERIC_COLUMNS[table]) {
    const k = `${c}_text`;
    if (k in out) {
      out[c] = out[k];
      delete out[k];
    }
  }
  return out;
}

/**
 * Decimal-string read of a numeric column: the text alias when present,
 * else the JSON value. A bare number (select("*") callers) expands exponent
 * form — String(1e-7) is "1e-7" — but its float precision is already spent.
 */
export function decCol(r: Row, col: string): string | null {
  const t = r[`${col}_text`];
  const v = typeof t === "string" ? t : r[col];
  if (v === null || v === undefined) return null;
  if (typeof v === "number" && Number.isFinite(v)) return fromScaled(toScaled(v));
  return String(v);
}
const dec = (r: Row, col: string): string => decCol(r, col) ?? String(r[col]);

export function mapAccount(r: Row): InvestAccount {
  return {
    id: String(r.id),
    userId: String(r.user_id),
    name: String(r.name),
    kind: r.kind as InvestAccount["kind"],
    baseCurrency: String(r.base_currency),
    cashBalance: dec(r, "cash_balance"),
    status: r.status as InvestAccount["status"],
    createdAt: String(r.created_at),
  };
}

export function mapPosition(r: Row): InvestPosition {
  return {
    id: String(r.id),
    userId: String(r.user_id),
    accountId: String(r.account_id),
    assetClass: r.asset_class as InvestPosition["assetClass"],
    symbol: String(r.symbol),
    quantity: dec(r, "quantity"),
    avgCost: dec(r, "avg_cost"),
    currency: String(r.currency),
    targetWeightPct: decCol(r, "target_weight_pct"),
    lastPrice: decCol(r, "last_price"),
    lastPriceAt: s(r.last_price_at),
    createdAt: String(r.created_at),
  };
}

/** Some crypto feeds name coins by their id ("solana"): a name written
    all in lowercase gets capital initials, so it reads as a name. */
export function tidyName(name: string | null): string | null {
  if (!name || name !== name.toLowerCase() || !/[a-z]/.test(name)) return name;
  return name.replace(/(^|[\s-])([a-z])/g, (_, sep: string, c: string) => sep + c.toUpperCase());
}

export function mapSnapshot(r: Row): MarketSnapshot {
  return {
    assetClass: r.asset_class as MarketSnapshot["assetClass"],
    symbol: String(r.symbol),
    price: dec(r, "price"),
    asOf: String(r.as_of),
    prevClose: decCol(r, "prev_close"),
    ma50: decCol(r, "ma50"),
    ma200: decCol(r, "ma200"),
    rsi14: decCol(r, "rsi14"),
    return7d: decCol(r, "return_7d"),
    return30d: decCol(r, "return_30d"),
    vol30d: decCol(r, "vol_30d"),
    week52High: decCol(r, "week_52_high"),
    week52Low: decCol(r, "week_52_low"),
    fundamentals: (r.fundamentals as Record<string, unknown> | null) ?? null,
    closes30d: Array.isArray(r.closes_30d)
      ? (r.closes_30d as unknown[]).map(decimalText).filter((c): c is string => c !== null)
      : [],
    source: String(r.source),
    quoteName: tidyName(s(r.quote_name)),
    userId: s(r.user_id),
  };
}

export function mapStrategy(r: Row): InvestStrategy {
  return {
    id: String(r.id),
    userId: String(r.user_id),
    name: String(r.name),
    description: String(r.description ?? ""),
    rules: (r.rules as InvestStrategy["rules"]) ?? [],
    enabled: Boolean(r.enabled),
    cadence: r.cadence as InvestStrategy["cadence"],
    scope: (r.scope as InvestStrategy["scope"]) ?? { watchlist: false, symbols: [] },
    notify: (r.notify as InvestStrategy["notify"]) ?? { inApp: true },
    multiMatch: (r.multi_match as InvestStrategy["multiMatch"]) ?? "each",
    template: String(r.template ?? ""),
    lastEvaluatedAt: s(r.last_evaluated_at),
    createdAt: String(r.created_at),
  };
}

export function mapSignal(r: Row): InvestSignal {
  return {
    id: String(r.id),
    userId: String(r.user_id),
    kind: r.kind as InvestSignal["kind"],
    status: r.status as InvestSignal["status"],
    symbol: s(r.symbol),
    assetClass: (r.asset_class as InvestSignal["assetClass"]) ?? null,
    strategyId: s(r.strategy_id),
    ruleId: s(r.rule_id),
    title: String(r.title),
    body: s(r.body),
    titleFr: s(r.title_fr),
    bodyFr: s(r.body_fr),
    score: n(r.score),
    evalDetail: (r.eval_detail as Record<string, unknown> | null) ?? null,
    dismissedAt: s(r.dismissed_at),
    inFeed: Boolean(r.in_feed ?? true),
    createdAt: String(r.created_at),
  };
}

export function mapOrder(r: Row): InvestOrder {
  return {
    id: String(r.id),
    userId: String(r.user_id),
    accountId: String(r.account_id),
    assetClass: r.asset_class as InvestOrder["assetClass"],
    symbol: String(r.symbol),
    side: r.side as InvestOrder["side"],
    quantity: dec(r, "quantity"),
    mode: r.mode as InvestOrder["mode"],
    orderType: r.order_type as InvestOrder["orderType"],
    limitPrice: decCol(r, "limit_price"),
    status: r.status as InvestOrder["status"],
    signalId: s(r.signal_id),
    ruleId: s(r.rule_id),
    strategyId: s(r.strategy_id),
    requestedPrice: decCol(r, "requested_price"),
    executedPrice: decCol(r, "executed_price"),
    executedAt: s(r.executed_at),
    note: s(r.note),
    error: s(r.error),
    createdAt: String(r.created_at),
    outOfPlan: Array.isArray(r.out_of_plan) ? (r.out_of_plan as PlanBreak[]) : null,
    overrideReason: s(r.override_reason),
    overrideExpected: s(r.override_expected),
    coolingUntil: s(r.cooling_until),
  };
}

export function mapFill(r: Row): OrderFill {
  return {
    id: String(r.id),
    orderId: String(r.order_id),
    userId: String(r.user_id),
    side: r.side === "buy" || r.side === "sell" ? r.side : null,
    quantity: dec(r, "quantity"),
    price: dec(r, "price"),
    currency: s(r.currency),
    avgCostAtFill: decCol(r, "avg_cost_at_fill"),
    filledAt: String(r.filled_at),
    accountId: s(r.account_id),
    assetClass: (s(r.asset_class) as OrderFill["assetClass"]) ?? null,
    symbol: s(r.symbol),
  };
}

export function mapBotRun(r: Row): InvestBotRun {
  return {
    id: String(r.id),
    userId: String(r.user_id),
    strategyId: s(r.strategy_id),
    symbolsScanned: (r.symbols_scanned as string[] | null) ?? [],
    ruleHits: (r.rule_hits as Record<string, number> | null) ?? {},
    warningDetails: (r.warning_details as InvestBotRun["warningDetails"] | null) ?? [],
    durationMs: Number(r.duration_ms ?? 0),
    summary: String(r.summary ?? ""),
    status: r.status as InvestBotRun["status"],
    createdAt: String(r.created_at),
  };
}

export function mapThesis(r: Row): InvestThesis {
  return {
    id: String(r.id),
    userId: String(r.user_id),
    assetClass: r.asset_class as InvestThesis["assetClass"],
    symbol: String(r.symbol),
    thesis: String(r.thesis),
    thesisFr: s(r.thesis_fr),
    intent: r.intent as InvestThesis["intent"],
    breakRules: (r.break_rules as InvestThesis["breakRules"]) ?? [],
    driftRules: (r.drift_rules as InvestThesis["driftRules"]) ?? [],
    checks: Array.isArray(r.checks) ? (r.checks as InvestThesis["checks"]) : [],
    archetype: (r.archetype as InvestThesis["archetype"]) ?? null,
    drivers: Array.isArray(r.drivers) ? (r.drivers as InvestThesis["drivers"]) : [],
    expectedDrawdown: (r.expected_drawdown as InvestThesis["expectedDrawdown"]) ?? null,
    nextReview: (r.next_review as InvestThesis["nextReview"]) ?? null,
    notBettingOn: s(r.not_betting_on),
    brokenSince: s(r.broken_since),
    lastReview: (r.last_review as InvestThesis["lastReview"]) ?? null,
    status: r.status as InvestThesis["status"],
    evalDetail: (r.eval_detail as InvestThesis["evalDetail"]) ?? null,
    lastEvaluatedAt: s(r.last_evaluated_at),
    swot: (r.swot as InvestThesis["swot"]) ?? null,
    reaffirmedAt: s(r.reaffirmed_at),
    createdAt: String(r.created_at),
  };
}

export function mapCheckAnswer(r: Row): CheckAnswer {
  return {
    id: String(r.id),
    userId: String(r.user_id),
    thesisId: String(r.thesis_id),
    checkId: String(r.check_id),
    answer: r.answer as CheckAnswer["answer"],
    createdAt: String(r.created_at),
  };
}

export function mapThesisEvent(r: Row): InvestThesisEvent {
  return {
    id: String(r.id),
    userId: String(r.user_id),
    thesisId: String(r.thesis_id),
    assetClass: String(r.asset_class),
    symbol: String(r.symbol),
    kind: r.kind as InvestThesisEvent["kind"],
    detail: (r.detail as InvestThesisEvent["detail"]) ?? {},
    createdAt: String(r.created_at),
  };
}

export function mapGoal(r: Row): InvestGoal {
  return {
    id: String(r.id),
    userId: String(r.user_id),
    title: String(r.title),
    metric: r.metric as InvestGoal["metric"],
    op: r.op as InvestGoal["op"],
    target: dec(r, "target"),
    baseline: decCol(r, "baseline"),
    deadline: s(r.deadline),
    status: r.status as InvestGoal["status"],
    evalDetail: (r.eval_detail as InvestGoal["evalDetail"]) ?? null,
    lastEvaluatedAt: s(r.last_evaluated_at),
    createdAt: String(r.created_at),
  };
}

export function mapScanItem(r: Row): InvestScanItem {
  return {
    id: String(r.id),
    userId: String(r.user_id),
    theme: r.theme as InvestScanItem["theme"],
    direction: r.direction as InvestScanItem["direction"],
    symbols: (r.symbols as string[] | null) ?? [],
    note: s(r.note),
    lastReviewedAt: s(r.last_reviewed_at),
    createdAt: String(r.created_at),
  };
}

export function mapMemory(r: Row): InvestMemory {
  return {
    id: String(r.id),
    userId: String(r.user_id),
    kind: r.kind as InvestMemory["kind"],
    symbol: s(r.symbol),
    source: r.source as InvestMemory["source"],
    text: String(r.text),
    createdAt: String(r.created_at),
  };
}

export function mapWatchItem(r: Row): InvestWatchItem {
  return {
    id: String(r.id),
    userId: String(r.user_id),
    assetClass: r.asset_class as InvestWatchItem["assetClass"],
    symbol: String(r.symbol),
    createdAt: String(r.created_at),
  };
}

/* UTF-8 stored through a latin1 decode leaves mojibake — 'Push â€" 8'
   for 'Push — 8'. Repair the common sequences at the boundary; the
   bytes upstream syncs wrote stay upstream, the render stays clean. */
const MOJIBAKE: [RegExp, string][] = [
  [/â€œ/g, "“"],
  [/â€\u201c/g, "–"],
  [/â€\u201d/g, "—"],
  [/â€™|â€˜/g, "’"],
  [/â€¦/g, "…"],
  [/â€¢/g, "•"],
  [/Â /g, " "],
  [/Ã©/g, "é"],
  [/Ã¨/g, "è"],
  [/Ã /g, "à"],
  [/Ã§/g, "ç"],
  [/Ãª/g, "ê"],
  [/Ã´/g, "ô"],
];
const cleanTitle = (x: string) => {
  if (!/[âÃÂ]/.test(x)) return x;
  for (const [re, fix] of MOJIBAKE) x = x.replace(re, fix);
  return x;
};

export function mapNewsItem(r: Row): InvestNewsItem {
  return {
    id: String(r.id),
    symbol: String(r.symbol ?? ""),
    title: cleanTitle(String(r.title)),
    url: String(r.url),
    source: s(r.source),
    publishedAt: s(r.published_at),
    viaTheme: s(r.via_theme),
    kind: (r.kind as InvestNewsItem["kind"]) ?? null,
  };
}

export function mapMute(r: Row): NewsSourceMute {
  return {
    userId: String(r.user_id),
    source: String(r.source),
    createdAt: String(r.created_at),
  };
}

export function mapBookSnapshot(r: Row): InvestBookSnapshot {
  return {
    id: String(r.id),
    userId: String(r.user_id),
    accountId: s(r.account_id),
    value: dec(r, "value"),
    currency: String(r.currency),
    markDate: String(r.mark_date),
    createdAt: String(r.created_at),
  };
}

export function mapBenchmarkMark(r: Row): InvestBenchmarkMark {
  return {
    symbol: String(r.symbol),
    markDate: String(r.mark_date),
    close: dec(r, "close"),
  };
}

export function mapUserProfile(r: Row): InvestUserProfile {
  return {
    userId: String(r.user_id),
    risk: s(r.risk),
    horizon: s(r.horizon),
    goal: s(r.goal),
    mandate: s(r.mandate),
    planObjective: s(r.plan_objective),
    planNotes: s(r.plan_notes),
    planReviewedAt: s(r.plan_reviewed_at),
  };
}

export function mapCashEvent(r: Row): InvestCashEvent {
  return {
    id: String(r.id),
    userId: String(r.user_id),
    accountId: String(r.account_id),
    kind: r.kind as InvestCashEvent["kind"],
    amount: dec(r, "amount"),
    currency: String(r.currency),
    balanceAfter: dec(r, "balance_after"),
    note: s(r.note),
    createdAt: String(r.created_at),
  };
}

export function mapRecurring(r: Row): RecurringContribution {
  return {
    id: String(r.id),
    userId: String(r.user_id),
    accountId: String(r.account_id),
    amount: dec(r, "amount"),
    cadence: r.cadence as RecurringContribution["cadence"],
    nextRunOn: String(r.next_run_on),
    anchorDay: typeof r.anchor_day === "number" ? r.anchor_day : null,
    enabled: Boolean(r.enabled),
    createdAt: String(r.created_at),
  };
}

export function mapScenario(r: Row): StressScenario {
  return {
    id: String(r.id),
    userId: String(r.user_id),
    name: String(r.name),
    shocks: (r.shocks as StressScenario["shocks"]) ?? [],
    createdAt: String(r.created_at),
  };
}

export function mapSuggestion(r: Row): AgentSuggestion {
  return {
    id: String(r.id),
    userId: String(r.user_id),
    kind: r.kind as AgentSuggestion["kind"],
    title: String(r.title),
    titleFr: s(r.title_fr),
    payload: (r.payload as Record<string, unknown>) ?? {},
    dedupeKey: String(r.dedupe_key),
    status: r.status as AgentSuggestion["status"],
    resolvedAt: s(r.resolved_at),
    createdAt: String(r.created_at),
  };
}

export function mapThread(r: Row): ChatThread {
  return {
    id: String(r.id),
    userId: String(r.user_id),
    title: s(r.title),
    closedAt: s(r.closed_at),
    createdAt: String(r.created_at),
    updatedAt: String(r.updated_at),
  };
}

export function mapChatMessage(r: Row): ChatMessage {
  return {
    id: String(r.id),
    threadId: String(r.thread_id),
    userId: String(r.user_id),
    role: r.role as ChatMessage["role"],
    content: String(r.content),
    action: (r.action as Record<string, unknown> | null) ?? null,
    actionUndone: Boolean(r.action_undone ?? false),
    sources: (r.sources as string[] | null) ?? null,
    reasoning: s(r.reasoning),
    feedback: (r.feedback as ChatMessage["feedback"]) ?? null,
    meta: (r.meta as ChatMessage["meta"]) ?? null,
    createdAt: String(r.created_at),
  };
}

export function mapAttachment(r: Row): ChatAttachment {
  return {
    id: String(r.id),
    userId: String(r.user_id),
    messageId: s(r.message_id),
    storageKey: String(r.storage_key),
    mime: String(r.mime),
    sizeBytes: Number(r.size_bytes ?? 0),
    extractionStatus: (r.extraction_status as ChatAttachment["extractionStatus"]) ?? "pending",
    createdAt: String(r.created_at),
  };
}

export function mapProfile(r: Row): Profile {
  return {
    userId: String(r.user_id),
    languageDefault: (r.language_default as Profile["languageDefault"]) ?? "en",
    themeDefault: (r.theme_default as Profile["themeDefault"]) ?? null,
    prefs: (r.prefs as Profile["prefs"]) ?? {},
  };
}

export function mapInviteRequest(r: Row): InviteRequest {
  return {
    id: String(r.id),
    email: String(r.email),
    lang: r.lang === "fr" ? "fr" : "en",
    note: r.note ? String(r.note) : null,
    status: r.status as InviteRequestStatus,
    createdAt: String(r.created_at),
  };
}

export function mapAccess(r: Row): AccessGrant {
  return { userId: String(r.user_id), role: r.role as AccessGrant["role"] };
}

export { ok as readOk, fail as readFail };

/** Run a select query that must return rows or a typed failure. */
export async function select<T>(
  promise: PromiseLike<{
    data: unknown[] | null;
    error: { message: string; code?: string } | null;
  }>,
  map: (r: Row) => T,
): Promise<ReadResult<T[]>> {
  try {
    const { data, error } = await promise;
    if (error) return fail(error.code ?? "read_failed", error.message);
    return ok((data ?? []).map((r) => map(r as Row)));
  } catch (e) {
    // A rejected fetch (offline, aborted) is a read failure, not a crash.
    return fail("read_failed", e instanceof Error ? e.message : String(e));
  }
}

/**
 * Every row, paged with .range(). PostgREST caps a response at its max-rows
 * setting and says nothing — a single select past the cap is a silently
 * short book. Advances by what each page returned and stops on an empty
 * page, so a server cap below the requested page size still reads it all.
 * Callers order by a unique key so pages never overlap.
 */
export const PAGE_ROWS = 1000;
export async function selectAll<T>(
  page: (
    from: number,
    to: number,
  ) => PromiseLike<{ data: unknown[] | null; error: { message: string; code?: string } | null }>,
  map: (r: Row) => T,
): Promise<ReadResult<T[]>> {
  const out: T[] = [];
  try {
    for (let from = 0; ;) {
      const { data, error } = await page(from, from + PAGE_ROWS - 1);
      if (error) return fail(error.code ?? "read_failed", error.message);
      const rows = data ?? [];
      if (rows.length === 0) return ok(out);
      for (const r of rows) out.push(map(r as Row));
      from += rows.length;
    }
  } catch (e) {
    return fail("read_failed", e instanceof Error ? e.message : String(e));
  }
}

export async function selectOne<T>(
  promise: PromiseLike<{ data: unknown; error: { message: string; code?: string } | null }>,
  map: (r: Row) => T,
): Promise<ReadResult<T>> {
  try {
    const { data, error } = await promise;
    if (error) return fail(error.code ?? "read_failed", error.message);
    if (data === null || data === undefined) return fail("not_found", "no row");
    return ok(map(data as Row));
  } catch (e) {
    return fail("read_failed", e instanceof Error ? e.message : String(e));
  }
}

/** A read that may legitimately find nothing — absence is ok(null), not an error. */
export async function selectMaybe<T>(
  promise: PromiseLike<{ data: unknown; error: { message: string; code?: string } | null }>,
  map: (r: Row) => T,
): Promise<ReadResult<T | null>> {
  try {
    const { data, error } = await promise;
    if (error) return fail(error.code ?? "read_failed", error.message);
    return ok(data === null || data === undefined ? null : map(data as Row));
  } catch (e) {
    return fail("read_failed", e instanceof Error ? e.message : String(e));
  }
}

/** Edge-function invoke returning a ReadResult — the function's own
    {error} body survives as the failure message when it rejects. */
export async function invokeAction(
  client: SupabaseClient,
  fn: "invest-bot" | "invest-ai" | "invest-invite",
  body: Record<string, unknown>,
  signal?: AbortSignal,
): Promise<ReadResult<Record<string, unknown>>> {
  try {
    const { data, error } = await client.functions.invoke(fn, { body, signal });
    if (error) {
      // FunctionsHttpError carries the response — read its {error} payload
      // so "oversell"/"fill_price_required" reaches the surface verbatim.
      // FunctionsFetchError's context is the raw fetch failure instead.
      const ctx = (error as { context?: unknown }).context;
      if (ctx instanceof Response) {
        const parsed = (await ctx
          .clone()
          .json()
          .catch(() => null)) as {
          error?: string;
        } | null;
        if (parsed?.error) {
          const r = fail<never>("invoke_failed", parsed.error);
          /* Extra body fields (a clause conflict's proposed/current)
             ride along in detail — the flat message can't hold them. */
          const { error: _code, ...rest } = parsed;
          if (!r.ok && Object.keys(rest).length > 0) r.error.detail = rest;
          return r;
        }
      } else if (ctx instanceof Error && ctx.message) {
        return fail("invoke_failed", ctx.message);
      }
      return fail("invoke_failed", error.message);
    }
    return ok((data ?? {}) as Record<string, unknown>);
  } catch (e) {
    /* A holder-stopped call resolves as a typed 'aborted', not a generic
       invoke failure — surfaces can say 'stopped', not 'error'. */
    if (signal?.aborted) return fail("aborted", "Stopped by the holder");
    return fail("invoke_failed", e instanceof Error ? e.message : String(e));
  }
}
