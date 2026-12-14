/**
 * execute-order's Charter gate (docs/CHARTER.md A8.2–A8.4, D34, D38). A
 * trade the Charter flags waits for a 20-word reason, then for the
 * cooling-off date; going ahead after that date logs the override (it
 * counts toward CH18). A trade breaking a guardrail needs the same reason
 * but no wait — break glass, logged as its own override row, one per
 * guardrail. The rules come from src/data/charterTrade.ts — the same ones
 * the Trades page flags with.
 */
import type { SupabaseClient } from "jsr:@supabase/supabase-js@2";
import type { MarkedPosition } from "../../../src/data/bookkeeping.ts";
import { activeCharter, drawdownFromHigh } from "../../../src/data/charterEval.ts";
import { charterLive, charterLiveExact } from "../../../src/data/charterLive.ts";
import {
  guardrailBreaks,
  guardrailTz,
  type GuardrailContext,
  OVERRIDE_MIN_WORDS,
  overridesThisMonth,
  ownWords,
  planBreaks,
  planTrade,
} from "../../../src/data/charterTrade.ts";
import type { CharterBody } from "../../../src/data/charterTypes.ts";
import type { InvestThesis } from "../../../src/data/types.ts";
import { convert, decimalText, type FxRates } from "../../../src/data/fx.ts";
import { bookHistory, loadCharters, loadDecisions } from "./charter.ts";
import { json } from "./db.ts";

export type GateResult =
  | { response: Response }
  /** Go ahead; `log` records the overrides once the trade has settled. */
  | { log: (() => Promise<boolean>) | null };

/** What a guardrail needs that the book read doesn't carry: the month's
    log count, the symbol's price-history snapshot, and its freshest
    headline. Each read fails unknown, never a pass (A8.3). */
async function guardrailInputs(
  sb: SupabaseClient,
  userId: string,
  assetClass: string,
  symbol: string,
  now: Date,
  body: CharterBody,
): Promise<
  Pick<
    GuardrailContext,
    "overridesThisMonth" | "closes30d" | "snapshotAsOf" | "snapshotSource" | "newsAt"
  >
> {
  const [decisions, snaps, news] = await Promise.all([
    loadDecisions(sb, userId),
    // Feed rows only — a manual mark prices the book but carries no history.
    sb
      .from("invest_market_snapshots")
      .select("asset_class, symbol, closes_30d, as_of, source")
      .eq("asset_class", assetClass)
      .eq("symbol", symbol)
      .neq("source", "manual")
      .order("as_of", { ascending: false })
      .limit(1),
    /* "About the holding" is exactly what the news surfaces show under a
       symbol: a row whose symbol tag names it, set by mentionsHolding or a
       theme feed's declared linkage (see _shared/news.ts). */
    sb
      .from("invest_market_news")
      .select("published_at")
      .eq("symbol", symbol)
      .order("published_at", { ascending: false })
      .limit(1),
  ]);
  const snap = (snaps.data ?? [])[0] as
    { closes_30d?: unknown; as_of?: unknown; source?: unknown } | undefined;
  const closes = Array.isArray(snap?.closes_30d)
    ? (snap!.closes_30d as unknown[]).map(decimalText).filter((c): c is string => c !== null)
    : null;
  const published = (news.data ?? [])[0]?.published_at;
  return {
    overridesThisMonth: overridesThisMonth(decisions, now, guardrailTz(body)),
    closes30d: closes?.length ? closes : null,
    snapshotAsOf: typeof snap?.as_of === "string" ? snap.as_of : null,
    snapshotSource: typeof snap?.source === "string" ? snap.source : null,
    newsAt: typeof published === "string" ? published : null,
  };
}

export async function charterGate(
  sb: SupabaseClient,
  userId: string,
  order: Record<string, unknown>,
  body: Record<string, unknown>,
  trade: { amount: string; currency: string },
  inputs: () => Promise<{
    marked: MarkedPosition[];
    theses: InvestThesis[];
    totalValue: string | null;
    baseCurrency: string;
    fxRates: FxRates;
  }>,
): Promise<GateResult> {
  const active = activeCharter(await loadCharters(sb, userId));
  if (!active) return { log: null };
  const now = new Date();
  const side = order.side === "sell" ? "sell" : "buy";
  const symbol = String(order.symbol);
  const sym = symbol.toUpperCase();
  const assetClass = String(order.asset_class ?? "");
  const [i, history, extra] = await Promise.all([
    inputs(),
    bookHistory(sb, userId),
    guardrailInputs(sb, userId, assetClass, symbol, now, active.body),
  ]);
  const live = charterLive(i.marked, i.theses, i.totalValue);
  const exactLive = charterLiveExact(i.marked, i.theses, i.totalValue);
  // The one FX path: the trade in the book's currency, like every holding.
  const restated = convert(trade.amount, trade.currency, i.baseCurrency, i.fxRates);
  const valueBase = restated;
  const breaks = planBreaks({
    body: active.body,
    side,
    symbol,
    valueBase,
    live: exactLive,
    drawdownPct: drawdownFromHigh(history),
  });
  const thesis = i.theses.find((t) => t.symbol.toUpperCase() === sym);
  const glass = guardrailBreaks({
    body: active.body,
    breaks,
    side,
    symbol,
    ctx: {
      ...extra,
      now,
      assetClass,
      held: live.positions.some((p) => p.symbol.toUpperCase() === sym),
      /* brokenSince stamps when a deal-breaker last reached — the
         headline guardrail's exception (A8.3). */
      dealBreaker: thesis?.brokenSince != null,
    },
  });
  const what = `${order.side} ${order.quantity} ${order.symbol}`;
  const glassReasons = (body.glass && typeof body.glass === "object" ? body.glass : {}) as Record<
    string,
    unknown
  >;
  const plan = planTrade({
    body: active.body,
    breaks,
    glass,
    order: {
      coolingUntil: order.cooling_until ? String(order.cooling_until) : null,
      overrideReason: order.override_reason ? String(order.override_reason) : null,
    },
    reason: typeof body.reason === "string" ? body.reason : null,
    glassReasons: Object.fromEntries(
      Object.entries(glassReasons).filter(([, v]) => typeof v === "string"),
    ) as Record<string, string>,
    what,
    now,
  });
  if (!plan.ok) {
    return {
      response: json(
        {
          error:
            plan.error === "guardrail"
              ? `charter_guardrail_${plan.needs[0]}`
              : `charter_${plan.error}`,
          breaks: plan.breaks,
          glass: plan.glass,
          needs: plan.needs,
          words: ownWords(active.body, plan.breaks, live),
          minWords: OVERRIDE_MIN_WORDS,
          coolingUntil: plan.coolingUntil ?? null,
        },
        409,
      ),
    };
  }
  if (plan.step === "in_plan") return { log: null };
  if (plan.step === "start") {
    const expected = typeof body.expected === "string" ? body.expected.trim().slice(0, 2000) : "";
    const { data, error } = await sb
      .from("invest_orders")
      .update({
        out_of_plan: breaks,
        override_reason: String(body.reason).trim().slice(0, 4000),
        override_expected: expected || null,
        cooling_until: plan.coolingUntil,
      })
      .eq("id", String(order.id))
      .eq("user_id", userId)
      .in("status", ["draft", "queued"])
      .is("cooling_until", null)
      .select("id");
    if (error) return { response: json({ error: "write_failed" }, 500) };
    if (!data?.length) return { response: json({ error: "order_not_open" }, 409) };
    return { response: json({ ok: true, status: "cooling", coolingUntil: plan.coolingUntil }) };
  }
  return {
    log: async () => {
      /* One row per pass: the out-of-plan override plus one break-glass
         row per guardrail — every row an override with a 90-day check,
         so CH18 counts them (A8.4). (user_id, order_id, guardrail) is
         unique, so a retried execute can't log a pass twice. */
      const tradeInfo = {
        side: order.side,
        quantity: decimalText(order.quantity),
        symbol: order.symbol,
      };
      /* The reason's "what I expect" was saved at start for out-of-plan
         trades; a glass-only trade sends it with this call. */
      const expected =
        order.override_expected ??
        (typeof body.expected === "string" ? body.expected.trim().slice(0, 2000) || null : null);
      const rows = [
        ...(plan.override
          ? [
              {
                user_id: userId,
                kind: "override",
                charter_id: active.id,
                order_id: String(order.id),
                what: plan.override.what,
                why: plan.override.reason,
                expected,
                check_at: plan.checkAt,
                payload: { breaks, trade: tradeInfo },
              },
            ]
          : []),
        ...plan.glass.map((g) => ({
          user_id: userId,
          kind: "override",
          charter_id: active.id,
          order_id: String(order.id),
          what,
          why: g.reason,
          expected,
          check_at: plan.checkAt,
          guardrail: g.key,
          payload: {
            breaks: glass.filter((b) => b.key === g.key),
            trade: tradeInfo,
          },
        })),
      ];
      if (!rows.length) return true;
      const { error } = await sb.from("invest_decisions").insert(rows);
      // A retried execute echoes a 23505 — the rows already landed.
      return !error || error.code === "23505";
    },
  };
}
