/**
 * db.ts — edge-only DB helpers. Domain objects reuse the camelCase mappers
 * from src/data/api.ts; the service client writes with explicit user_id —
 * never trusting the model, never cross-user.
 */
import { createClient, type SupabaseClient } from "jsr:@supabase/supabase-js@2";
import {
  exactSelect,
  type ExactTable,
  NUMERIC_COLUMNS,
  mapAccount,
  mapGoal,
  mapNewsItem,
  mapPosition,
  mapRecurring,
  mapScanItem,
  mapSnapshot,
  mapStrategy,
  mapSuggestion,
  mapThesis,
  mapWatchItem,
} from "../../../src/data/api.ts";
import { fxRatesFromRows, type FxRates } from "../../../src/data/fx.ts";
import { DEDUPE_WINDOW_MS } from "../../../src/data/freshness.ts";
import { snapIndex } from "../../../src/data/types.ts";
import type { InvestAccount, InvestPosition, MarketSnapshot } from "../../../src/data/types.ts";

const env = (k: string) => Deno.env.get(k) ?? "";

export function serviceClient(): SupabaseClient {
  return createClient(env("SUPABASE_URL"), env("SUPABASE_SERVICE_ROLE_KEY"), {
    auth: { persistSession: false },
  });
}

export interface InternalIdentity {
  email?: string | null;
  email_confirmed_at?: string | null;
}

/** ADR-0036's email path is internal only after the current auth identity
    has confirmed its internal-domain address. */
export function isInternalDutivaAccount(user: InternalIdentity | null | undefined): boolean {
  return typeof user?.email === "string" &&
    user.email.toLowerCase().endsWith("@dutiva.ca") &&
    typeof user.email_confirmed_at === "string" &&
    user.email_confirmed_at.length > 0;
}

export interface Caller {
  id: string;
  email: string | null;
  email_confirmed_at: string | null;
}

/** Resolve the bearer token to a user; returns null on any failure. */
export async function caller(req: Request, sb: SupabaseClient): Promise<Caller | null> {
  const jwt = req.headers.get("Authorization")?.replace(/^Bearer\s+/i, "") ?? "";
  if (!jwt) return null;
  const { data, error } = await sb.auth.getUser(jwt);
  if (error || !data.user) return null;
  return {
    id: data.user.id,
    email: data.user.email ?? null,
    email_confirmed_at: data.user.email_confirmed_at ?? null,
  };
}

/** Invite gate: an active invest_access row or nothing. */
export async function requireAccess(
  sb: SupabaseClient,
  userId: string,
): Promise<{ ok: true; role: string } | { ok: false; status: number; error: string }> {
  const { data, error } = await sb
    .from("invest_access")
    .select("role")
    .eq("user_id", userId)
    .maybeSingle();
  if (error) return { ok: false, status: 500, error: error.message };
  if (!data) return { ok: false, status: 403, error: "no_access" };
  return { ok: true, role: data.role ?? "client" };
}

async function rows<T>(
  sb: SupabaseClient,
  table: string,
  userId: string,
  map: (r: Record<string, unknown>) => T,
): Promise<T[]> {
  const cols = table in NUMERIC_COLUMNS ? exactSelect(table as ExactTable) : "*";
  const { data, error } = await sb.from(table).select(cols).eq("user_id", userId);
  if (error) throw new Error(`${table}:${error.message}`);
  return (data ?? []).map((r) => map(r as unknown as Record<string, unknown>));
}

export interface BookInputs {
  accounts: InvestAccount[];
  positions: InvestPosition[];
  watchSymbols: Map<string, string>;
  snapshots: Map<string, MarketSnapshot>;
  fxRates: FxRates;
  suppressedSignalKeys: Set<string>;
  openDraftKeys: Set<string>;
  /** Row ids of draft/queued orders — premise liveness for order_cross. */
  openOrderIds: Set<string>;
  activeSymbols: string[];
}

export async function loadBook(
  sb: SupabaseClient,
  userId: string,
  extraSymbols: string[] = [],
): Promise<BookInputs> {
  /* created_at order keeps accounts[0] — the book base currency — stable
     across sweeps. */
  const { data: accountRows, error: accountErr } = await sb
    .from("invest_accounts")
    .select(exactSelect("invest_accounts"))
    .eq("user_id", userId)
    .order("created_at");
  if (accountErr) throw new Error(`invest_accounts:${accountErr.message}`);
  const accounts = (accountRows ?? []).map((r) =>
    mapAccount(r as unknown as Record<string, unknown>),
  );
  const [positions, watch, strategyRows, thesisRows] = await Promise.all([
    rows(sb, "invest_positions", userId, mapPosition),
    rows(sb, "invest_watchlist", userId, mapWatchItem),
    sb.from("invest_strategies").select("scope").eq("user_id", userId),
    sb.from("invest_theses").select("asset_class, symbol").eq("user_id", userId),
  ]);
  if (strategyRows.error) throw new Error(`invest_strategies:${strategyRows.error.message}`);
  if (thesisRows.error) throw new Error(`invest_theses:${thesisRows.error.message}`);

  /* Snapshots: the shared feed rows this book can actually evaluate ∪
     owner-scoped manual marks (manual wins). Loading every holder's feed
     row made every sweep, chat turn and order grow with the shared market
     table. Strategy scopes and check-ups count even when the symbol is not
     held or watched; callers such as test-scan pass their probe symbols in
     extraSymbols. */
  const feedSymbols = new Set<string>();
  for (const p of positions) feedSymbols.add(p.symbol);
  for (const w of watch) feedSymbols.add(w.symbol);
  for (const row of strategyRows.data ?? []) {
    const scope = (row as { scope?: { symbols?: unknown } }).scope;
    if (!Array.isArray(scope?.symbols)) continue;
    for (const s of scope.symbols) {
      const symbol = String(s ?? "").trim().toUpperCase();
      if (symbol) feedSymbols.add(symbol);
    }
  }
  for (const row of thesisRows.data ?? []) {
    const symbol = String((row as { symbol?: unknown }).symbol ?? "").trim().toUpperCase();
    if (symbol) feedSymbols.add(symbol);
  }
  for (const raw of extraSymbols) {
    const symbol = raw.trim().toUpperCase();
    if (symbol) feedSymbols.add(symbol);
  }
  const feed: Record<string, unknown>[] = [];
  const symbols = [...feedSymbols];
  for (let i = 0; i < symbols.length; i += 100) {
    const { data, error } = await sb
      .from("invest_market_snapshots")
      .select(exactSelect("invest_market_snapshots"))
      .neq("source", "manual")
      .in("symbol", symbols.slice(i, i + 100));
    if (error) throw new Error(`invest_market_snapshots:${error.message}`);
    feed.push(...((data ?? []) as unknown as Record<string, unknown>[]));
  }
  const { data: manual, error: manualErr } = await sb
    .from("invest_market_snapshots")
    .select(exactSelect("invest_market_snapshots"))
    .eq("source", "manual")
    .eq("user_id", userId);
  if (manualErr) throw new Error(`invest_market_snapshots:${manualErr.message}`);
  /* Keys carry the class — an equity "ETH" row and a crypto "ETH" row are
     two instruments; a symbol-only index marks one position with the
     other's price. */
  const snapshots: Map<string, MarketSnapshot> = snapIndex(
    [...(feed ?? []), ...(manual ?? [])].map((r) =>
      mapSnapshot(r as unknown as Record<string, unknown>),
    ),
  );

  const { data: fxRows, error: fxErr } = await sb.from("fx_rates").select(exactSelect("fx_rates"));
  if (fxErr) throw new Error(`fx_rates:${fxErr.message}`);
  const fxRates: FxRates = fxRatesFromRows((fxRows ?? []) as unknown as Record<string, unknown>[]);

  /* Suppression = live signals + recently dismissed ones still inside the
     re-arm window — dismissing "AAPL -10%" shouldn't re-ping next sweep
     while the same condition still holds. Hidden (in_feed=false) rows
     can't be dismissed, so they suppress only for DEDUPE_WINDOW_MS, then
     re-arm — otherwise an opted-out rule's key would lock forever. */
  const rearmCutoff = new Date(Date.now() - DEDUPE_WINDOW_MS).toISOString();
  const { data: liveSignals, error: sigErr } = await sb
    .from("invest_signals")
    .select("dedupe_key")
    .eq("user_id", userId)
    .or(
      `and(status.eq.dismissed,dismissed_at.gte.${rearmCutoff}),` +
        `and(status.neq.dismissed,in_feed.eq.true),` +
        `and(status.neq.dismissed,created_at.gte.${rearmCutoff})`,
    );
  if (sigErr) throw new Error(`invest_signals:${sigErr.message}`);
  const suppressedSignalKeys = new Set(
    (liveSignals ?? []).map((r) => String((r as { dedupe_key: string }).dedupe_key)),
  );
  const { data: openOrders, error: ordErr } = await sb
    .from("invest_orders")
    .select("id, dedupe_key")
    .eq("user_id", userId)
    .in("status", ["draft", "queued"]);
  if (ordErr) throw new Error(`invest_orders:${ordErr.message}`);
  const openDraftKeys = new Set(
    (openOrders ?? [])
      .map((r) => (r as { dedupe_key: string | null }).dedupe_key)
      .filter((k): k is string => k !== null),
  );
  const openOrderIds = new Set((openOrders ?? []).map((r) => String((r as { id: string }).id)));

  const watchSymbols = new Map<string, string>();
  for (const w of watch) watchSymbols.set(w.symbol, w.assetClass);

  const activeSymbols = [...new Set([...positions.map((p) => p.symbol), ...watchSymbols.keys()])];
  return {
    accounts,
    positions,
    watchSymbols,
    snapshots,
    fxRates,
    suppressedSignalKeys,
    openDraftKeys,
    openOrderIds,
    activeSymbols,
  };
}

export interface IntelInputs {
  strategies: Awaited<ReturnType<typeof loadStrategies>>;
  theses: Awaited<ReturnType<typeof loadTheses>>;
  goals: Awaited<ReturnType<typeof loadGoals>>;
  scans: Awaited<ReturnType<typeof loadScans>>;
  suggestions: Awaited<ReturnType<typeof loadSuggestions>>;
  news: Awaited<ReturnType<typeof loadNews>>;
  recurring: Awaited<ReturnType<typeof loadRecurring>>;
}

const loadStrategies = (sb: SupabaseClient, u: string) =>
  rows(sb, "invest_strategies", u, mapStrategy);
export const loadTheses = (sb: SupabaseClient, u: string) =>
  rows(sb, "invest_theses", u, mapThesis);
const loadGoals = (sb: SupabaseClient, u: string) => rows(sb, "invest_goals", u, mapGoal);
const loadScans = (sb: SupabaseClient, u: string) => rows(sb, "invest_scan_items", u, mapScanItem);
const loadSuggestions = (sb: SupabaseClient, u: string) =>
  rows(sb, "agent_suggestions", u, mapSuggestion);
const loadNews = async (sb: SupabaseClient, _u: string) => {
  const { data, error } = await sb
    .from("invest_market_news")
    .select("*")
    .order("published_at", { ascending: false })
    .limit(100);
  if (error) throw new Error(`invest_market_news:${error.message}`);
  return (data ?? []).map((r) => mapNewsItem(r as Record<string, unknown>));
};
const loadRecurring = (sb: SupabaseClient, u: string) =>
  rows(sb, "invest_recurring_contributions", u, mapRecurring);

export async function loadIntel(sb: SupabaseClient, userId: string): Promise<IntelInputs> {
  const [strategies, theses, goals, scans, suggestions, news, recurring] = await Promise.all([
    loadStrategies(sb, userId),
    loadTheses(sb, userId),
    loadGoals(sb, userId),
    loadScans(sb, userId),
    loadSuggestions(sb, userId),
    loadNews(sb, userId),
    loadRecurring(sb, userId),
  ]);
  return { strategies, theses, goals, scans, suggestions, news, recurring };
}

/* invest_bot_runs has no action/detail columns — audit rows map onto the
   real schema: status is constrained ('ok'|'partial'|'failed'), free-form
   detail lands in warning_details so nothing is dropped on the floor. */
export async function auditRun(
  sb: SupabaseClient,
  userId: string,
  run: {
    status: "ok" | "partial" | "failed";
    summary: string;
    strategyId?: string | null;
    symbolsScanned?: unknown;
    ruleHits?: unknown;
    warningDetails?: unknown;
    durationMs?: number;
  },
): Promise<void> {
  await sb.from("invest_bot_runs").insert({
    user_id: userId,
    strategy_id: run.strategyId ?? null,
    symbols_scanned: run.symbolsScanned ?? [],
    rule_hits: run.ruleHits ?? {},
    warning_details: run.warningDetails ?? [],
    duration_ms: run.durationMs ?? 0,
    summary: run.summary,
    status: run.status,
  });
}

/* Browser calls preflight OPTIONS — without these headers the fetch
   dies before reaching the handler and the surface sees a bare network
   failure. Auth stays on the Bearer JWT, so `*` is safe. */
const CORS_HEADERS = {
  "access-control-allow-origin": "*",
  "access-control-allow-methods": "POST, OPTIONS",
  "access-control-allow-headers":
    "authorization, apikey, content-type, x-client-info, x-invest-sweep",
};

/* The streamed chat reply is cross-origin like every other response —
   without the CORS headers the browser drops it before the first byte
   and Tally reports "reply didn't go through" on a turn that ran. */
export const SSE_HEADERS = {
  "content-type": "text/event-stream",
  "cache-control": "no-cache",
  ...CORS_HEADERS,
};

export function corsPreflight(): Response {
  return new Response(null, { status: 204, headers: CORS_HEADERS });
}

export function json(body: unknown, status = 200): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { "content-type": "application/json", ...CORS_HEADERS },
  });
}
