/**
 * invest-bot — the deterministic engine. Actions:
 *   sync | run | run-all | test-scan | execute-order | import-fill |
 *   record-cash | record-dividend | record-split | accept-suggestion |
 *   answer-check | save-checks | sign-charter | confirm-charter |
 *   withdraw-charter | delete-account
 *
 * Sweep passes (run / run-all):
 *   0 market sync → 1 rule eval → 2 order proposals (draft rows only) →
 *   3 insight pass → 4 suggestion pass → 5 thesis pass →
 *   6 goal eval → 7 bookkeeping (recurring advance, fills settle) →
 *   8 Charter (the signed plan against the marked book, docs/CHARTER.md).
 *
 * run-all also refreshes the shared headline feed — one pass over the
 * union of every holder's positions, watch symbols, and scan themes
 * (invest_market_news is shared, not per-user). A forced sync that asks for
 * news does the same for the caller's own symbols.
 *
 * The bot never executes orders: execute-order is human-invoked only.
 */
import { planRun, type PlannedSignal, type RunInput } from "../../../src/data/planRun.ts";
import { ruleNum, ruleSentence } from "../../../src/i18n/verdict.ts";
import {
  advanceRecurring,
  applyFill,
  markBook,
  planFillSettlement,
} from "../../../src/data/bookkeeping.ts";
import {
  decCmp,
  decimalText,
  type FxRates,
  fxRatesFromRows,
  positiveCashAmountText,
  positiveMemberDecimalText,
} from "../../../src/data/fx.ts";
import { connectScan, evaluateGoals } from "../../../src/data/evaluateGoals.ts";
import { cadenceDue, THESIS_HEAL_EVALS } from "../../../src/data/freshness.ts";
import {
  deadPremiseKeys,
  type ExistingSuggestion,
  planSuggestions,
  regenDue,
} from "../../../src/data/suggest.ts";
import {
  compareOp,
  type MetricContext,
  observeMetric,
  ruleIdent,
} from "../../../src/data/rules.ts";
import { CHECK_ANSWERS, checkResults, normalizeChecks } from "../../../src/data/checks.ts";
import {
  isArchetype,
  loosenedFired,
  normalizeDrawdown,
  normalizeDrivers,
  normalizeNextReview,
} from "../../../src/data/thesisSpec.ts";
import type {
  CheckAnswer,
  CheckAnswerValue,
  InvestStrategy,
  InvestThesis,
  MarketSnapshot,
  RuleMetric,
  RuleOp,
  StrategyRule,
  SuggestionKind,
  WarningDetail,
} from "../../../src/data/types.ts";
import { findSnapshot, snapKey } from "../../../src/data/types.ts";
import { decCol, exactSelect, mapCheckAnswer, mapThesis } from "../../../src/data/api.ts";
import {
  auditRun,
  caller,
  corsPreflight,
  isInternalDutivaAccount,
  json,
  loadBook,
  loadIntel,
  loadTheses,
  requireAccess,
  serviceClient,
} from "../_shared/db.ts";
import {
  benchmarkRowsForSync,
  fetchEquityExpectations,
  fetchQuote,
  markFresh,
  type Quote,
  type YahooRange,
} from "../_shared/market.ts";
import {
  assessBankImplied,
  assessCyclicalImplied,
  assessInsurerImplied,
  assessReitImplied,
  assessReverseImplied,
  mergeExpectationInputs,
} from "../../../src/data/expectations.ts";
import { assessDeepGap } from "../../../src/data/deepGap.ts";
import { expectationSnapshotRow } from "../../../src/data/expectationSnapshots.ts";
import {
  expectationOutcomesPass,
  writeExpectationSnapshot,
} from "../_shared/expectationOutcomes.ts";
import { writeExpectationCalibrationReport } from "../_shared/expectationCalibrationReport.ts";
import {
  answerDecision,
  charterPass,
  confirmCharter,
  signCharter,
  withdrawCharter,
} from "../_shared/charter.ts";
import { charterGate } from "../_shared/charterGate.ts";
import { callsPass } from "../_shared/callsPass.ts";
import { callScoresPass } from "../_shared/callScores.ts";
import { callRuleTunePass } from "../_shared/callRuleTune.ts";
import { callOrderDrafts, CALL_BENCHMARKS } from "../../../src/data/calls.ts";
import { fetchEarningsDates, wantsEarningsDate, withEarningsDate } from "../_shared/earnings.ts";
import { errorCode, TICKER } from "../_shared/chat.ts";
import { acceptCharterClause } from "../_shared/charterClause.ts";
import { inviteCutoffs } from "../_shared/invite.ts";
import { parseOpId, semanticOpId } from "../_shared/opId.ts";
import {
  googleNewsUrl,
  interleaveNewsFeeds,
  newsQueries,
  type NewsRow,
  type NewsTarget,
  newsThemeQueries,
  parseRssItems,
} from "../_shared/news.ts";
import type { SupabaseClient } from "jsr:@supabase/supabase-js@2";
import { readJsonObjectAtMost, readTextAtMost } from "../_shared/httpBody.ts";
import { INVEST_LIVE_WEB_RESPONSE_LIMIT } from "../_shared/toolExec.ts";

const MARK_TTL_MS = 6 * 3_600_000;
/* Estimate pages are heavier than quotes: refresh them about once a day,
   and bound first-run cost so one sweep never starts a scrape per holding. */
const ESTIMATES_TTL_MS = 20 * 3_600_000;
const ESTIMATES_MAX_PER_SYNC = 3;
/* A forced sync re-quotes every referenced pair — one per holder per
   window; a repeat inside it falls back to the TTL-gated sync. */
const FORCE_SYNC_MIN_MS = 60_000;
const CCY = /^[A-Z]{3}$/;
/* test-scan dry-runs caller-supplied symbols — bounded like the contract says. */
const TEST_SCAN_MAX_SYMBOLS = 64;
const NEWS_STAGGER_MS = 300;
const NEWS_MAX_ITEMS = 40;
const NEWS_MAX_THEME_ITEMS = 24;
/* Someone is waiting on a click: stop starting feeds past this. */
const NEWS_CLICK_BUDGET_MS = 30_000;

function pause(ms: number) {
  return new Promise((r) => setTimeout(r, ms));
}

export async function fetchText(url: string): Promise<string | null> {
  try {
    const res = await fetch(url, { redirect: "error", signal: AbortSignal.timeout(15_000) });
    if (!res.ok) return null;
    return await readTextAtMost(res, INVEST_LIVE_WEB_RESPONSE_LIMIT);
  } catch {
    return null;
  }
}

/* The book's reporting currency is the first active account's — accounts
   load ordered by created_at so this is deterministic across sweeps. */
function baseCurrency(accounts: { baseCurrency: string; status?: string }[]): string {
  return (accounts.find((a) => a.status === "active") ?? accounts[0])?.baseCurrency ?? "CAD";
}

function estimatesFresh(fundamentals: Record<string, unknown> | null | undefined, now: Date) {
  const stamps = [
    typeof fundamentals?.estimatesAsOf === "string" ? fundamentals.estimatesAsOf : null,
    typeof fundamentals?.estimatesCheckedAt === "string" ? fundamentals.estimatesCheckedAt : null,
  ].filter((stamp): stamp is string => stamp !== null);
  const latest = Math.max(...stamps.map((stamp) => Date.parse(stamp)));
  return Number.isFinite(latest) && now.getTime() - latest < ESTIMATES_TTL_MS;
}

// ---------- pass 0: market sync ----------

async function syncMarks(
  sb: SupabaseClient,
  userId: string,
  symbols: { symbol: string; assetClass: string }[],
  snapshots: Map<string, MarketSnapshot>,
  force = false,
  quoteRange: YahooRange = "1y",
): Promise<{
  fetched: number;
  warnings: string[];
  quotes: Map<string, Quote>;
  usable: Set<string>;
}> {
  const now = new Date();
  const warnings: string[] = [];
  const quotes = new Map<string, Quote>();
  const usable = new Set<string>();
  let fetched = 0;
  let estimateFetches = 0;
  for (const { symbol, assetClass } of symbols) {
    /* Holder-typed symbols reach the shared snapshot table — anything the
       ticker grammar rejects is never quoted or written. */
    if (!TICKER.test(symbol) || !ASSET_CLASSES.has(assetClass)) {
      warnings.push(`invalid_symbol:${symbol.slice(0, 16)}`);
      continue;
    }
    const key = snapKey(assetClass, symbol);
    const mark = snapshots.get(key);
    if (!force && markFresh(mark?.asOf, now, MARK_TTL_MS)) {
      usable.add(key);
      continue;
    }
    const q = await fetchQuote(symbol, assetClass as never, quoteRange);
    if (!q) {
      warnings.push(`mark_unavailable:${symbol}`);
      continue;
    }
    const priorFundamentals =
      mark?.fundamentals && typeof mark.fundamentals === "object" ? mark.fundamentals : {};
    let fundamentals: Record<string, unknown> = { ...priorFundamentals, currency: q.currency };
    if (
      assetClass === "equity" &&
      estimateFetches < ESTIMATES_MAX_PER_SYNC &&
      !estimatesFresh(priorFundamentals, now)
    ) {
      estimateFetches++;
      const estimates = await fetchEquityExpectations(symbol);
      if (estimates) {
        fundamentals = mergeExpectationInputs(fundamentals, estimates);
        /* Transitional shadow artifact plus the frozen research snapshot.
           Call evaluation reads neither artifact. */
        const reverseImpliedShadow = assessReverseImplied(fundamentals);
        fundamentals.reverseImpliedShadow = reverseImpliedShadow;
        fundamentals.bankResidualIncomeShadow = assessBankImplied(fundamentals);
        fundamentals.insurerResidualIncomeShadow = assessInsurerImplied(fundamentals);
        fundamentals.reitDistributionShadow = assessReitImplied(fundamentals);
        fundamentals.cyclicalNormalizedEarningsShadow = assessCyclicalImplied(fundamentals);
        fundamentals.deepGapShadow = assessDeepGap(fundamentals, reverseImpliedShadow);
        const snapshot = expectationSnapshotRow({
          assetClass,
          symbol,
          quotePrice: q.price,
          quotePriceAsOf: q.fetchedAt,
          fundamentals,
          now,
        });
        /* Duplicate users may refresh the same public input on the same day;
           ignoreDuplicates keeps the first frozen row instead of rewriting it. */
        if (snapshot && !(await writeExpectationSnapshot(sb, snapshot))) {
          warnings.push(`expectation_snapshot_write_failed:${symbol}`);
        }
      } else {
        /* A miss is cached too; otherwise the first few broken symbols would
           consume the bounded scrape budget on every sweep. */
        fundamentals.estimatesCheckedAt = now.toISOString();
        fundamentals.estimatesSource = "yahoo_analysis_key_statistics_quote_summary";
      }
    }
    // Feed rows key (asset_class, symbol, source='feed'); the feed_key
    // partial index enforces one feed row per symbol.
    const { error } = await sb.from("invest_market_snapshots").upsert(
      {
        asset_class: assetClass,
        symbol: q.symbol,
        source: "feed",
        price: q.price,
        as_of: q.fetchedAt,
        quote_name: q.name ?? null,
        fundamentals,
        /* The technical columns drafts and rules read — only present when
           the feed returned a daily series; absent stats leave prior values
           untouched rather than nulling a richer previous fetch. */
        ...(q.stats
          ? {
              prev_close: q.stats.prevClose,
              ma50: q.stats.ma50,
              ma200: q.stats.ma200,
              rsi14: q.stats.rsi14,
              return_7d: q.stats.return7d,
              return_30d: q.stats.return30d,
              vol_30d: q.stats.vol30d,
              week_52_high: q.stats.week52High,
              week_52_low: q.stats.week52Low,
              closes_30d: q.stats.closes30d,
            }
          : {}),
        /* The quote's own previous close beats the series' second-last bar,
           and still lands when the chart call failed — a stale prev_close
           beside a fresh price skewed every day-change rule. */
        ...((q.prevClose ?? q.stats?.prevClose)
          ? { prev_close: q.prevClose ?? q.stats?.prevClose }
          : {}),
      },
      { onConflict: "asset_class,symbol,source" },
    );
    if (error) warnings.push(`mark_write_failed:${symbol}`);
    else {
      fetched++;
      usable.add(key);
      quotes.set(key, q);
    }
  }
  return { fetched, warnings, quotes, usable };
}

async function syncForUser(
  sb: SupabaseClient,
  userId: string,
  force = false,
): Promise<{ fetched: number; warnings: string[] }> {
  const throttled: string[] = [];
  if (force) {
    /* The newest run row is the throttle anchor — clients can't write
       invest_bot_runs (0012), and a forced sync logs one below. */
    const { data: last } = await sb
      .from("invest_bot_runs")
      .select("created_at")
      .eq("user_id", userId)
      .order("created_at", { ascending: false })
      .limit(1)
      .maybeSingle();
    const lastAt = last?.created_at ? Date.parse(String(last.created_at)) : NaN;
    if (Number.isFinite(lastAt) && Date.now() - lastAt < FORCE_SYNC_MIN_MS) {
      force = false;
      throttled.push("sync_throttled");
    }
  }
  const book = await loadBook(sb, userId);
  /* Quote (class, symbol) pairs — the same ticker under two classes feeds
     two snapshot rows; a symbol-only list would quote one and leave the
     other stale forever. */
  const kinds = new Map<string, { symbol: string; assetClass: string }>();
  for (const p of book.positions) {
    kinds.set(snapKey(p.assetClass, p.symbol), {
      symbol: p.symbol,
      assetClass: p.assetClass,
    });
  }
  for (const [symbol, cls] of book.watchSymbols) {
    const assetClass = cls ?? "equity";
    kinds.set(snapKey(assetClass, symbol), { symbol, assetClass });
  }
  /* Explicit strategy scope is part of the quote universe too. Scope rows
     historically carry only a symbol, so an unheld/unwatched entry uses an
     existing mark's class when one exists and the equity/etf quote path
     otherwise; without this pass such a rule could never observe a price. */
  const { data: scopedStrategies, error: scopeErr } = await sb
    .from("invest_strategies")
    .select("scope, enabled")
    .eq("user_id", userId);
  if (scopeErr) throw new Error(`invest_strategies:${scopeErr.message}`);
  for (const st of scopedStrategies ?? []) {
    if (st.enabled !== true) continue;
    const scope = st.scope as { symbols?: unknown } | null;
    if (!Array.isArray(scope?.symbols)) continue;
    for (const raw of scope.symbols) {
      const symbol = String(raw ?? "").trim().toUpperCase();
      if (!TICKER.test(symbol)) continue;
      const alreadyClassed = [...kinds.values()].some((k) => k.symbol === symbol);
      if (alreadyClassed) continue;
      const assetClass = findSnapshot(book.snapshots, symbol, null)?.assetClass ?? "equity";
      kinds.set(snapKey(assetClass, symbol), { symbol, assetClass });
    }
  }
  const marks = await syncMarks(sb, userId, [...kinds.values()], book.snapshots, force);
  const fxWarnings = await syncFx(sb, book, baseCurrency(book.accounts), force);
  const warnings = [...throttled, ...marks.warnings, ...fxWarnings];
  if (force) {
    await auditRun(sb, userId, {
      status: "ok",
      summary: `sync: ${marks.fetched} marks re-quoted`,
      warningDetails: warnings.map((w) => ({ code: w.split(":")[0] })),
    });
  }
  return { fetched: marks.fetched, warnings };
}

/** FX pairs the book needs: every position and account currency vs base,
    plus each held symbol's quote currency — a USD-quoted coin held in CAD
    needs USD:CAD (to value it) even though no position says "USD". */
async function syncFx(
  sb: SupabaseClient,
  book: Awaited<ReturnType<typeof loadBook>>,
  base: string,
  force = false,
): Promise<string[]> {
  const warnings: string[] = [];
  const pairs = new Set<string>();
  for (const p of book.positions) {
    if (p.currency !== base) pairs.add(`${p.currency}:${base}`);
    const quoteCcy = findSnapshot(book.snapshots, p.symbol, p.assetClass)?.fundamentals?.currency;
    if (typeof quoteCcy === "string" && quoteCcy) {
      if (quoteCcy !== base) pairs.add(`${quoteCcy}:${base}`);
      if (quoteCcy !== p.currency) pairs.add(`${quoteCcy}:${p.currency}`);
    }
  }
  for (const a of book.accounts) {
    if (a.baseCurrency !== base) pairs.add(`${a.baseCurrency}:${base}`);
  }
  /* Rates age like marks — a pair present in fxRates but written days ago
     must re-quote, else every daily mark prices FX off a frozen rate. */
  const { data: fxRows } = await sb.from("fx_rates").select("from_ccy, to_ccy, as_of");
  const fxAsOf = new Map(
    (fxRows ?? [])
      .filter((r) => r.from_ccy && r.to_ccy)
      .map((r) => [`${r.from_ccy}:${r.to_ccy}`, r.as_of as string]),
  );
  const now = new Date();
  for (const pair of pairs) {
    const [from, to] = pair.split(":");
    /* Currencies are holder-typed (positions, accounts) or feed-reported —
       only ISO-shaped codes reach the feed or the shared fx_rates table. */
    if (!CCY.test(from) || !CCY.test(to)) {
      warnings.push(`invalid_currency:${pair.slice(0, 16)}`);
      continue;
    }
    if (!force && markFresh(fxAsOf.get(pair), now, MARK_TTL_MS)) continue;
    // Yahoo FX symbol: FROMTO=X — one feed, one path.
    const q = await fetchQuote(`${from}${to}=X`, "other" as never);
    if (!q) {
      warnings.push(`fx_unavailable:${pair}`);
      continue;
    }
    const { error } = await sb
      .from("fx_rates")
      .upsert(
        { from_ccy: from, to_ccy: to, rate: q.price, as_of: q.fetchedAt },
        { onConflict: "from_ccy,to_ccy" },
      );
    if (error) warnings.push(`fx_write_failed:${pair}`);
  }
  return warnings;
}

// ---------- passes 1-7 ----------

/* The alert's words, written once when it fires so every client — web or
   native — renders the same sentence instead of the bare observed number.
   Vacuous bounds fold away the way the web's alertText does. */
const RULE_BIG = 9999;

type AlertEvalDetail = {
  metric: string;
  op: string;
  value: number | string;
  value2?: number | string;
};

function alertCondition(d: AlertEvalDetail) {
  const metric = d.metric as RuleMetric;
  const op = d.op as RuleOp;
  if ((op === "lt" && decCmp(d.value, RULE_BIG) >= 0) || (op === "gt" && decCmp(d.value, -RULE_BIG) <= 0)) {
    return null;
  }
  if (op === "between") {
    const second = d.value2 ?? d.value;
    const lo = decCmp(d.value, second) <= 0 ? d.value : second;
    const hi = decCmp(d.value, second) <= 0 ? second : d.value;
    const pctFloor = metric.endsWith("_pct") && decCmp(lo, -100) <= 0;
    if (decCmp(lo, -RULE_BIG) <= 0 || pctFloor) return { metric, op: "lt" as RuleOp, value: hi };
    if (decCmp(hi, RULE_BIG) >= 0) return { metric, op: "gt" as RuleOp, value: lo };
    return { metric, op, value: lo, value2: hi };
  }
  return { metric, op, value: d.value, value2: d.value2 };
}

export function alertText(
  sig: { symbol: string | null; observed: number | string; evalDetail: AlertEvalDetail },
): { en: string; fr: string } {
  const cond = alertCondition(sig.evalDetail);
  const one = (lang: "en" | "fr"): string => {
    const seen = ruleNum(sig.evalDetail.metric, sig.observed, lang);
    const today = lang === "fr" ? `Aujourd'hui : ${seen}.` : `Today it's ${seen}.`;
    const body = cond ? `${cap(ruleSentence(cond, lang))}. ${today}` : today;
    return sig.symbol ? `${sig.symbol} — ${body}` : body;
  };
  return { en: one("en"), fr: one("fr") };
}

const cap = (s: string) => s.charAt(0).toUpperCase() + s.slice(1);

async function sweepUser(
  sb: SupabaseClient,
  userId: string,
  internal: boolean,
  /** The cron sweep honours each strategy's cadence; "Scan now" (run)
      forces every enabled strategy (ENGINE.md, Evaluate). */
  scheduled = false,
): Promise<Record<string, unknown>> {
  const now = new Date();
  /* The calls pass measures every sleeve against its benchmark even when
     the holder neither owns nor watches the benchmark fund. */
  const book = await loadBook(sb, userId, Object.values(CALL_BENCHMARKS));
  const intel = await loadIntel(sb, userId);
  const base = baseCurrency(book.accounts);
  const warnings: WarningDetail[] = [];
  const allWarnings = (...ws: WarningDetail[]) => warnings.push(...ws);

  // Pass 1-2: strategies → signals + draft orders.
  let signalsWritten = 0;
  let draftsWritten = 0;
  for (const strategy of intel.strategies) {
    if (scheduled && !cadenceDue(strategy.cadence, strategy.lastEvaluatedAt, now)) continue;
    const input: RunInput = {
      strategy,
      positions: book.positions,
      watchSymbols: book.watchSymbols as never,
      snapshots: book.snapshots,
      accounts: book.accounts,
      fxRates: book.fxRates,
      baseCurrency: base,
      suppressedSignalKeys: new Set(book.suppressedSignalKeys),
      openDraftKeys: new Set(book.openDraftKeys),
      now,
    };
    const plan = planRun(input);
    allWarnings(...plan.warnings);
    for (const sig of plan.signals) {
      const text = alertText(sig);
      const { error } = await sb.from("invest_signals").upsert(
        {
          user_id: userId,
          kind: sig.kind,
          status: "new",
          symbol: sig.symbol,
          asset_class: sig.assetClass,
          strategy_id: strategy.id,
          rule_id: sig.ruleIdent,
          title: text.en,
          title_fr: text.fr,
          body: text.en,
          body_fr: text.fr,
          score: sig.score,
          eval_detail: sig.evalDetail,
          in_feed: sig.inFeed,
          dedupe_key: sig.dedupeKey,
        },
        { onConflict: "user_id,dedupe_key" },
      );
      if (!error) signalsWritten++;
      book.suppressedSignalKeys.add(sig.dedupeKey);
    }
    for (const d of plan.drafts) {
      // The bot proposes; it never executes.
      const { error } = await sb.from("invest_orders").insert({
        user_id: userId,
        account_id: d.accountId,
        asset_class: d.assetClass,
        symbol: d.symbol,
        side: d.side,
        quantity: d.quantity,
        mode: "paper",
        status: "draft",
        rule_id: d.ruleIdent,
        strategy_id: strategy.id,
        requested_price: d.requestedPrice,
        dedupe_key: d.dedupeKey,
      });
      if (!error) draftsWritten++;
      book.openDraftKeys.add(d.dedupeKey);
    }
    await sb
      .from("invest_strategies")
      .update({ last_evaluated_at: now.toISOString() })
      .eq("id", strategy.id);
    /* A run row per rule — the native client's "last ran" line keys on
       strategy_id, and a single sweep-wide row leaves every rule reading
       "hasn't run yet" even though it ran. */
    await auditRun(sb, userId, {
      strategyId: strategy.id,
      status: plan.warnings.length > 0 ? "partial" : "ok",
      summary: `${strategy.name}: ${plan.signals.length} signals, ${plan.drafts.length} drafts`,
      symbolsScanned: plan.symbolsScanned,
      ruleHits: plan.ruleHits,
      warningDetails: plan.warnings,
    });
  }

  // Mark the book once — thesis, goal and insight passes share it.
  const marked = markBook(book.positions, book.accounts, book.snapshots, book.fxRates, base);
  allWarnings(...marked.warnings);

  /* Persist the daily book mark — the chart's history lives in
     invest_book_snapshots; a null book (failed FX leg) writes nothing and
     the gap shows up as a missing day, not a fake zero. The book-level row
     keys (user_id, mark_date) with account_id NULL through a partial index
     PostgREST can't target, so the database upsert owns the rewrite as one
     statement. */
  if (marked.totalValue !== null) {
    const markDate = now.toISOString().slice(0, 10);
    const { error: snapErr } = await sb.rpc("invest_mark_book", {
      p_user: userId,
      p_value: marked.totalValue,
      p_currency: base,
      p_mark_date: markDate,
    });
    // Codes only — the warning feeds suggestion payloads and the run response.
    if (snapErr) warnings.push({ code: "book_snapshot_write_failed" });
  }

  /* Results dates (D29): check-ups that review on results learn the next
     report's day, so questions asked on results come back after it. A
     date the holder set wins; a missing feed keeps the cadence. */
  const today = now.toISOString().slice(0, 10);
  const wanting = intel.theses.filter((t) => wantsEarningsDate(t.nextReview, t.assetClass, today));
  if (wanting.length > 0) {
    const { dates, failed } = await fetchEarningsDates(
      [...new Set(wanting.map((t) => t.symbol))],
      today,
    );
    if (failed) warnings.push({ code: "earnings_unavailable" });
    for (const thesis of wanting) {
      const next = withEarningsDate(thesis.nextReview!, dates.get(thesis.symbol) ?? null);
      if (!next) continue;
      const { error } = await sb
        .from("invest_theses")
        .update({ next_review: next })
        .eq("id", thesis.id);
      if (!error) thesis.nextReview = next;
    }
  }

  // Pass 5: thesis verdicts — server writes, UI renders.
  const thesisSymbols = new Set(intel.theses.map((t) => t.symbol));
  const answers = await loadCheckAnswers(sb, userId);
  let thesesUpdated = 0;
  for (const thesis of intel.theses) {
    const position = book.positions.find((p) => p.symbol === thesis.symbol) ?? null;
    const ctx: MetricContext = {
      snapshot: findSnapshot(book.snapshots, thesis.symbol, thesis.assetClass),
      position,
      markedBookValue: marked.totalValue,
      bookCash: marked.cashTotal,
      baseCurrency: base,
      fxRates: book.fxRates,
    };
    if (await evalThesisRow(sb, thesis, ctx, now, answers)) thesesUpdated++;
  }

  // Scan connections — degraded theses × watching scans → scan signals.
  const degraded = intel.theses.filter((t) => t.status === "drifting" || t.status === "broken");
  const connections = connectScan(intel.scans, degraded);
  for (const c of connections) {
    if (book.suppressedSignalKeys.has(c.dedupeKey)) continue;
    await sb.from("invest_signals").upsert(
      {
        user_id: userId,
        kind: "scan",
        status: "new",
        symbol: c.symbol,
        title: `Watch: ${c.theme}`,
        title_fr: `Veille : ${c.theme}`,
        eval_detail: { scanItemId: c.scanItemId, theme: c.theme },
        dedupe_key: c.dedupeKey,
      },
      { onConflict: "user_id,dedupe_key" },
    );
  }

  // Pass 6: goals — same marked book and FX path.
  const goalEvals = evaluateGoals(intel.goals, marked, thesisSymbols, now);
  for (const g of goalEvals) {
    if (!g.transitioned && g.observed === null) continue;
    await sb
      .from("invest_goals")
      .update({
        status: g.status,
        eval_detail: g.evalDetail,
        last_evaluated_at: now.toISOString(),
      })
      .eq("id", g.goalId);
  }

  // Pass 4: suggestions — regen on cadence, rank, dedupe on stable keys.
  // The throttle anchors on the newest filed suggestion; a cold book files
  // its first batch immediately.
  let suggestionsWritten = 0;
  const lastSuggestionAt = intel.suggestions.reduce<string | null>(
    (m, s) => (m === null || s.createdAt > m ? s.createdAt : m),
    null,
  );
  if (regenDue(lastSuggestionAt, now)) {
    const existing: ExistingSuggestion[] = intel.suggestions.map((s) => ({
      dedupeKey: s.dedupeKey,
      kind: s.kind,
      status: s.status,
      resolvedAt: s.resolvedAt,
    }));
    const pending = intel.suggestions.filter((s) => s.status === "pending");
    const dead = deadPremiseKeys(pending, {
      thesisIds: new Set(intel.theses.map((t) => t.id)),
      // Premise liveness keys on order *row ids* — a dedupe key can never
      // satisfy it, so passing openDraftKeys expired every cross-suggestion.
      orderIds: book.openOrderIds,
      // Warning cards live while their condition does — a healed warning
      // frees the slot without counting as a dismissal.
      warningKeys: new Set(marked.warnings.map((w) => `${w.code}:${w.detail ?? w.symbol ?? ""}`)),
    });
    if (dead.length > 0) {
      await sb
        .from("agent_suggestions")
        .update({ status: "expired", resolved_at: now.toISOString() })
        .eq("user_id", userId)
        .eq("status", "pending")
        .in("id", dead);
    }
    const candidates = buildCandidates(marked, intel.strategies, degraded);
    const ranked = planSuggestions({ candidates, existing, now, internal });
    // The dedupe index is partial (pending only) — upsert can't target it;
    // the planner already suppressed held keys, so a plain insert is correct.
    const pendingKeys = new Set(pending.map((s) => s.dedupeKey));
    for (const s of ranked) {
      if (pendingKeys.has(s.dedupeKey)) continue;
      const { error } = await sb.from("agent_suggestions").insert({
        user_id: userId,
        kind: s.kind,
        status: "pending",
        title: s.title,
        title_fr: s.titleFr,
        payload: s.payload,
        dedupe_key: s.dedupeKey,
      });
      if (!error) suggestionsWritten++;
    }
  }

  // Pass 7: bookkeeping — due recurring contributions post cash events.
  let recurringPosted = 0;
  for (const r of intel.recurring) {
    if (!r.enabled) continue;
    const advanced = advanceRecurring(r, now, r.anchorDay ?? undefined);
    if (!advanced.due) continue;
    /* One statement posts the deposit and advances the schedule against
       the live balance — never the balance loaded at sweep start — and
       passes the next_run_on it saw, so a repeated or concurrent run
       cannot post the same contribution twice. */
    const { data: balanceAfter, error } = await sb.rpc("invest_post_recurring", {
      p_id: r.id,
      p_seen_run_on: r.nextRunOn,
      p_next_run_on: advanced.nextRunOn,
    });
    if (error) {
      warnings.push({ code: "recurring_failed", detail: r.id });
      continue;
    }
    if (balanceAfter !== null) recurringPosted++;
  }

  /* Pass 8: the Charter — after the thesis pass, so a holding's sleeve
     and tier read today's check-up. A failed read degrades to a warning. */
  let charterEvaluated = false;
  try {
    charterEvaluated = await charterPass(
      sb,
      userId,
      marked.positions,
      intel.theses,
      marked.totalValue,
      now,
    );
  } catch {
    warnings.push({ code: "charter_failed" });
  }

  /* Pass 9: calls (dutiva-platform ADR-0036) — the internal tier only,
     on the holder's own book: the same marked book, today's check-ups and
     the Charter just read. A failed pass degrades to a warning. */
  let callsWritten = 0;
  if (internal) {
    try {
      const r = await callsPass(sb, userId, {
        marked,
        accounts: book.accounts,
        watchSymbols: book.watchSymbols,
        snapshots: book.snapshots,
        theses: intel.theses,
        fxRates: book.fxRates,
        base,
        now,
      });
      callsWritten = r.written;
      /* Phase 2: a crossed level files a draft order, never an execution.
         The row waits for the holder's yes; execute-order's Charter gate is
         unchanged. A tracked-only account produces no draft by construction. */
      for (const c of r.calls) {
        for (const d of callOrderDrafts(c, now)) {
          if (book.openDraftKeys.has(d.dedupeKey)) continue;
          const { error } = await sb.from("invest_orders").insert({
            user_id: userId,
            account_id: d.accountId,
            asset_class: d.assetClass,
            symbol: d.symbol,
            side: d.side,
            quantity: String(d.quantity),
            mode: "paper",
            status: "draft",
            order_type: d.side === "buy" && d.requestedPrice !== null ? "limit" : "market",
            limit_price:
              d.side === "buy" && d.requestedPrice !== null ? String(d.requestedPrice) : null,
            rule_id: "call",
            requested_price: d.requestedPrice === null ? null : String(d.requestedPrice),
            note: "call",
            dedupe_key: d.dedupeKey,
          });
          if (!error) {
            draftsWritten++;
            book.openDraftKeys.add(d.dedupeKey);
          }
        }
      }
      await callScoresPass(sb, userId, book.snapshots, now);
      await callRuleTunePass(sb, userId);
      const ideaDetails: Record<string, unknown> = {};
      await maybeRequestIdeas(userId, internal, sb, ideaDetails);
      if (typeof ideaDetails.ideasWarning === "string") {
        warnings.push({ code: String(ideaDetails.ideasWarning) });
      }
    } catch {
      warnings.push({ code: "calls_failed" });
    }
  }

  return {
    charterEvaluated,
    callsWritten,
    signalsWritten,
    draftsWritten,
    thesesUpdated,
    goalEvals: goalEvals.length,
    suggestionsWritten,
    recurringPosted,
    warnings,
  };
}

interface CandidateRow {
  kind: SuggestionKind;
  title: string;
  titleFr: string;
  payload: Record<string, unknown>;
}
function buildCandidates(
  marked: ReturnType<typeof markBook>,
  strategies: InvestStrategy[],
  degraded: { symbol: string }[],
): CandidateRow[] {
  const out: CandidateRow[] = [];
  for (const s of strategies.filter((s) => !s.enabled)) {
    out.push({
      kind: "strategy",
      title: `${s.name} is disabled`,
      titleFr: `${s.name} est désactivée`,
      payload: { strategyId: s.id },
    });
  }
  for (const t of degraded) {
    out.push({
      kind: "thesis",
      title: `Thesis on ${t.symbol} needs review`,
      titleFr: `La thèse sur ${t.symbol} doit être révisée`,
      payload: { symbol: t.symbol },
    });
  }
  for (const w of marked.warnings) {
    const { en, fr } = warningTitle(w);
    out.push({
      kind: "profile",
      title: en,
      titleFr: fr,
      payload: {
        code: w.code,
        symbol: w.symbol ?? null,
        detail: w.detail ?? null,
      },
    });
  }
  return out;
}

/**
 * Human titles for engine warning cards — raw codes ("no_mark") and missing
 * details never reach the card. Subjects name the symbol or the FX leg.
 */
function warningTitle(w: WarningDetail): { en: string; fr: string } {
  const subject = w.symbol ?? (w.detail?.startsWith("cash:") ? w.detail.slice(5) : w.detail) ?? "";
  const pair = (en: (s: string) => string, fr: (s: string) => string) => ({
    en: en(subject),
    fr: fr(subject),
  });
  switch (w.code) {
    case "no_mark":
      return pair(
        (s) => `No price found${s ? ` for ${s}` : ""}`,
        (s) => `Aucun cours trouvé${s ? ` pour ${s}` : ""}`,
      );
    case "no_snapshot":
      return pair(
        (s) => `No fresh quote${s ? ` for ${s}` : ""} — last price used`,
        (s) => `Aucun nouveau cours${s ? ` pour ${s}` : ""} — dernier cours utilisé`,
      );
    case "fx_missing":
      return pair(
        (s) => `No FX rate${s ? ` for ${s}` : ""}`,
        (s) => `Aucun taux de change${s ? ` pour ${s}` : ""}`,
      );
    case "no_paper_account":
      return pair(
        (s) => `No paper account${s ? ` for ${s}` : ""}`,
        (s) => `Aucun compte papier${s ? ` pour ${s}` : ""}`,
      );
    case "fx_stale":
      return pair(
        (s) => `FX rate${s ? ` ${s}` : ""} is out of date — values use the last rate`,
        (s) => `Le taux de change${s ? ` ${s}` : ""} n'est plus à jour — dernier taux utilisé`,
      );
    case "book_snapshot_write_failed":
      return pair(
        () => `Book mark failed to save`,
        () => `Échec de l'enregistrement du relevé`,
      );
    default:
      return pair(
        (s) => `Book warning: ${w.code}${s ? ` — ${s}` : ""}`,
        (s) => `Alerte du livre : ${w.code}${s ? ` — ${s}` : ""}`,
      );
  }
}

// ---------- human-invoked actions ----------

/** What the Charter is checked against — the marked book and the check-ups. */
async function charterInputs(sb: SupabaseClient, userId: string) {
  const [book, theses] = await Promise.all([loadBook(sb, userId), loadTheses(sb, userId)]);
  const base = baseCurrency(book.accounts);
  const marked = markBook(book.positions, book.accounts, book.snapshots, book.fxRates, base);
  return {
    marked: marked.positions,
    theses,
    totalValue: marked.totalValue,
    baseCurrency: base,
    fxRates: book.fxRates,
  };
}

async function executeOrder(
  sb: SupabaseClient,
  userId: string,
  body: Record<string, unknown>,
  quoteFetch: typeof fetchQuote = fetchQuote,
): Promise<Response> {
  const orderId = String(body.orderId ?? "");
  const { data: orderData } = await sb
    .from("invest_orders")
    .select(exactSelect("invest_orders"))
    .eq("id", orderId)
    .eq("user_id", userId)
    .maybeSingle();
  if (!orderData) return json({ error: "order_not_found" }, 404);
  const order = orderData as unknown as Record<string, unknown>;
  if (order.status === "executed") {
    /* The order id is the execution's idempotency identity. Once its fill
       exists, a retry after a lost response is a receipt, not a conflict
       that makes the holder wonder whether the trade happened. */
    const { data: fillData } = await sb
      .from("invest_order_fills")
      .select("id")
      .eq("order_id", orderId)
      .eq("user_id", userId)
      .limit(1);
    if (fillData?.length) {
      return json({ ok: true, status: "executed", replayed: true });
    }
  }
  if (order.status !== "draft" && order.status !== "queued") {
    return json({ error: "order_not_open" }, 409);
  }
  const orderQty = decCol(order, "quantity") ?? String(order.quantity);
  const requestedPrice = decCol(order, "requested_price") ??
    (order.requested_price == null ? null : String(order.requested_price));
  const price = String(body.fillPrice ?? requestedPrice ?? "");
  const qty = String(body.quantity ?? orderQty);
  if (!price) return json({ error: "fill_price_required" }, 400);

  const { data: posData } = await sb
    .from("invest_positions")
    .select(exactSelect("invest_positions"))
    .eq("user_id", userId)
    .eq("account_id", order.account_id)
    .eq("asset_class", order.asset_class)
    .eq("symbol", order.symbol)
    .maybeSingle();
  const pos = posData === null
    ? null
    : posData as unknown as Record<string, unknown>;
  const posQuantity = pos ? decCol(pos, "quantity") ?? String(pos.quantity) : null;
  const posAvgCost = pos ? decCol(pos, "avg_cost") ?? String(pos.avg_cost) : null;
  /* Inventory check before settlement — sells against nothing held or past
     the position's size reject here, never negative quantity, never free
     cash. */
  const applied = applyFill(
    pos === null || posQuantity === null || posAvgCost === null
      ? null
      : { quantity: posQuantity, avgCost: posAvgCost },
    order.side as "buy" | "sell",
    qty,
    price,
  );
  if (!applied.ok) return json({ error: applied.error }, 400);

  /* Settlement math upfront — buys debit, sells credit, converted through
     the one FX path. Validation failures leave the order open so the
     holder can retry (deposit cash, wait for the sweep's fx_rates). */
  const { data: acctData } = await sb
    .from("invest_accounts")
    .select(exactSelect("invest_accounts", "base_currency,cash_balance"))
    .eq("id", order.account_id)
    .eq("user_id", userId)
    .maybeSingle();
  if (!acctData) return json({ error: "account_not_found" }, 404);
  const acct = acctData as unknown as Record<string, unknown>;
  const accountCash = decCol(acct, "cash_balance") ?? String(acct.cash_balance);
  /* Quote currency comes from the symbol's own mark, scoped to the order's
     asset class — feed rows (user_id NULL) plus this holder's manual marks.
     Ordering on as_of (the only timestamp the table carries) picks the
     freshest; without this the lookup silently failed and a foreign-currency
     first buy settled at 1:1. */
  const { data: snap } = await sb
    .from("invest_market_snapshots")
    .select("fundamentals")
    .eq("asset_class", order.asset_class)
    .eq("symbol", order.symbol)
    .or(`source.neq.manual,and(source.eq.manual,user_id.eq.${userId})`)
    .order("as_of", { ascending: false })
    .limit(1)
    .maybeSingle();
  const snapCcy =
    snap?.fundamentals && typeof snap.fundamentals === "object"
      ? (snap.fundamentals as Record<string, unknown>).currency
      : null;
  const snapQuoteCcy = typeof snapCcy === "string" ? snapCcy.trim().toUpperCase() : "";
  if (!snapQuoteCcy) {
    /* The UI shows a feed price without currency as unknown, never guessed.
       The same rule applies to settlement: neither the position nor account
       currency may be substituted for a quote currency the feed did not
       provide. */
    return json({ error: "fill_currency_unknown" }, 400);
  }
  const quoteCcy = snapQuoteCcy;
  const positionCcy = pos?.currency ? String(pos.currency) : null;
  if (positionCcy !== null && positionCcy !== quoteCcy) {
    /* A position's stored average cost is in one currency, and fills written
       before migration 0067 have no execution-currency fact. Re-denominating
       after a symbol changes quote currency would silently mix currencies in
       that basis, so refuse until that product decision is made explicitly.
       Cash settlement can still convert the fill itself. */
    return json(
      { error: "fill_currency_mismatch", detail: `${positionCcy}:${quoteCcy}` },
      400,
    );
  }
  const baseCcy = String(acct.base_currency);
  // Exact decimal text, zero/garbage rates treated as missing — one path.
  const { data: fxRows } = await sb
    .from("fx_rates")
    .select(exactSelect("fx_rates"))
    .in("from_ccy", [quoteCcy, baseCcy]);
  const fxRates: FxRates = fxRatesFromRows((fxRows ?? []) as unknown as Record<string, unknown>[]);
  /* The sweep only syncs pairs held positions need — a first foreign buy
     would deadlock without this. Fetch the missing leg on demand through
     the same Yahoo =X quote path and persist it for reuse. */
  if (
    quoteCcy !== baseCcy &&
    CCY.test(quoteCcy) &&
    CCY.test(baseCcy) &&
    !fxRates.has(`${quoteCcy}:${baseCcy}`) &&
    !fxRates.has(`${baseCcy}:${quoteCcy}`)
  ) {
    const q = await quoteFetch(`${quoteCcy}${baseCcy}=X`, "other" as never);
    if (q) {
      await sb.from("fx_rates").upsert(
        {
          from_ccy: quoteCcy,
          to_ccy: baseCcy,
          rate: q.price,
          as_of: q.fetchedAt,
        },
        { onConflict: "from_ccy,to_ccy" },
      );
      fxRates.set(`${quoteCcy}:${baseCcy}`, String(q.price));
    }
  }
  const plan = planFillSettlement(
    order.side as "buy" | "sell",
    qty,
    price,
    quoteCcy,
    baseCcy,
    accountCash,
    fxRates,
  );
  if (!plan.ok) return json({ error: plan.error, detail: plan.detail }, 400);

  /* The Charter's out-of-plan gate (A8.2) — a trade the holder makes now.
     An imported fill records a trade already made elsewhere. */
  const gate = body.imported
    ? { log: null }
    : await charterGate(
        sb,
        userId,
        order,
        body,
        // Settled in the account's currency — the gate restates it in the book's.
        { amount: plan.amount, currency: baseCcy },
        () => charterInputs(sb, userId),
      );
  if ("response" in gate) return gate.response;

  const now = new Date().toISOString();
  /* import-fill may carry a historical date — it backdates the fill and
     the order's executed_at (YTD P&L keys off filled_at). The cash event
     keeps its own timestamp: the ledger records when the book absorbed
     the trade, and balance_after must sequence against now. */
  let fillTs = now;
  if (body.filledAt != null) {
    /* A live execution happens now. Only import-fill may carry the date
       the broker's fill happened; otherwise a direct caller could rewrite
       when a position was owned. */
    if (body.imported !== true) return json({ error: "bad_filled_at" }, 400);
    const d = new Date(String(body.filledAt));
    if (isNaN(d.getTime()) || d.getTime() > Date.now()) {
      return json({ error: "bad_filled_at" }, 400);
    }
    fillTs = d.toISOString();
  }
  /* One database transaction now owns the claim, cash, fill and position
     writes. The edge still does validation and decimal math; the RPC
     re-locks and re-checks the order and position it was computed from.
     A failure returns before the charter log, with the order still open:
     retrying is safe whether the transaction rolled back or had already
     committed beyond an ambiguous network error. */
  const { data: settlementRows, error: settleErr } = await sb.rpc("invest_execute_fill", {
    p_user: userId,
    p_order: orderId,
    p_quantity: qty,
    p_price: price,
    p_filled_at: fillTs,
    p_cash_kind: plan.kind,
    p_cash_amount: plan.amount,
    p_position_id: pos?.id ?? null,
    p_expected_position_quantity: pos ? posQuantity : null,
    p_expected_position_avg_cost: pos ? posAvgCost : null,
    p_new_position_quantity: applied.quantity,
    p_new_position_avg_cost: applied.avgCost,
    p_avg_cost_at_fill: applied.avgCostAtFill,
    p_quote_currency: quoteCcy,
  });
  if (settleErr) {
    const msg = settleErr.message ?? "";
    const known = [
      "order_not_open",
      "concurrent_fill",
      "overdraft",
      "account_not_found",
      "order_not_found",
      "invalid_settlement",
      "invalid_quantity",
      "invalid_price",
      "invalid_kind",
      "backdated_before_ledger",
      "fill_currency_mismatch",
    ].find((code) => msg.includes(code));
    if (known === "order_not_open" || known === "concurrent_fill") {
      return json({ error: known }, 409);
    }
    if (known) return json({ error: known }, known === "order_not_found" ? 404 : 400);
    return json({ error: "execution_failed", detail: "settlement" }, 500);
  }
  const settled = {
    ok: true as const,
    balanceAfter: String((settlementRows as { balance_after?: unknown }[] | null)?.[0]?.balance_after ?? ""),
  };

  const logged = gate.log ? await gate.log() : null;
  return json({
    ok: true,
    status: "executed",
    settled,
    ...(logged === false ? { warning: "override_not_logged" } : {}),
  });
}

const CASH_ERRORS = new Set([
  "invalid_kind",
  "amount_nonpositive",
  "invalid_amount",
  "account_not_found",
  "overdraft",
  "invalid_op_id",
  "op_id_conflict",
]);

async function postCashEvent(
  sb: SupabaseClient,
  userId: string,
  accountId: string,
  kind: "deposit" | "withdrawal" | "dividend",
  amount: string,
  note: string | null,
): Promise<{ ok: boolean; error?: string; balanceAfter?: string }> {
  const cashAmount = positiveCashAmountText(amount);
  if (cashAmount === null) return { ok: false, error: "invalid_amount" };
  /* Balance delta and ledger row land in one statement under the account
     row lock — no read-modify-write, so concurrent posts can't clobber
     each other and the ledger can't diverge from the balance. */
  const { data, error } = await sb.rpc("invest_post_cash_exact", {
    p_user: userId,
    p_account: accountId,
    p_kind: kind,
    p_amount: cashAmount,
    p_note: note,
  });
  if (error) {
    return {
      ok: false,
      error: CASH_ERRORS.has(error.message) ? error.message : "ledger_write_failed",
    };
  }
  return { ok: true, balanceAfter: String(data) };
}

/* The once-only path: the native apps send an opId with every attempt of an
   offline entry, and a retry after a lost response returns the first post's
   balance instead of posting again (migration 0026). */
async function postCashEventOnce(
  sb: SupabaseClient,
  userId: string,
  body: Record<string, unknown>,
  opId: string,
): Promise<Response> {
  const cashAmount = positiveCashAmountText(String(body.amount ?? ""));
  if (cashAmount === null) return json({ error: "invalid_amount" }, 400);
  const { data, error } = await sb.rpc("invest_post_cash_once_exact", {
    p_user: userId,
    p_account: String(body.accountId ?? ""),
    p_kind: String(body.kind ?? "deposit"),
    p_amount: cashAmount,
    p_note: (body.note as string | undefined) ?? null,
    p_op: opId,
  });
  if (error) {
    const code = CASH_ERRORS.has(error.message) ? error.message : "ledger_write_failed";
    return json(
      { error: code },
      code === "account_not_found" ? 404 : code === "op_id_conflict" ? 409 : 400,
    );
  }
  const row = Array.isArray(data) ? data[0] : data;
  return json({
    ok: true,
    balanceAfter: String(row?.balance_after ?? ""),
    replayed: row?.replayed === true,
  });
}

async function recordCash(
  sb: SupabaseClient,
  userId: string,
  body: Record<string, unknown>,
): Promise<Response> {
  if (body.opId !== undefined) {
    const opId = parseOpId(body.opId);
    if (!opId) return json({ error: "invalid_op_id" }, 400);
    return await postCashEventOnce(sb, userId, body, opId);
  }
  const r = await postCashEvent(
    sb,
    userId,
    String(body.accountId ?? ""),
    String(body.kind ?? "deposit") as "deposit" | "withdrawal" | "dividend",
    String(body.amount ?? ""),
    (body.note as string | undefined) ?? null,
  );
  if (!r.ok) {
    return json({ error: r.error }, r.error === "account_not_found" ? 404 : 400);
  }
  return json({ ok: true, balanceAfter: r.balanceAfter });
}

/* One thesis's verdict — shared by the sweep pass and the accept path:
   an accepted draft shouldn't idle 'unscanned' until tomorrow's cron.
   anyObserved is the honesty gate: a rule whose metric can't be observed
   (no snapshot, no position, missing book mark) is silence, and silence
   is not a verdict — an unscanned thesis doesn't resolve on it and a
   degraded one doesn't heal on it. Returns true when the status changed. */
async function evalThesisRow(
  sb: SupabaseClient,
  thesis: InvestThesis,
  ctx: MetricContext,
  now: Date,
  answers: CheckAnswer[] = [],
): Promise<boolean> {
  let anyObserved = false;
  /* Every rule is observed and recorded — the card names the rule and the
     number behind a verdict instead of a bare "Broken". */
  const results: {
    ruleIdent: string;
    title: string;
    fired: boolean;
    observed: string | null;
  }[] = [];
  const fire = (rule: StrategyRule) => {
    const observed = observeMetric(rule, ctx);
    const fired = observed !== null && compareOp(observed, rule.op, rule.value, rule.value2);
    if (observed !== null) anyObserved = true;
    results.push({
      ruleIdent: ruleIdent(rule),
      title: rule.title,
      fired,
      observed,
    });
    return fired;
  };
  const brokenHits = thesis.breakRules.map(fire);
  const driftHits = thesis.driftRules.map(fire);
  /* Business checks (D15): the holder's latest answer is the observation.
     Never answered is silence, like a rule with no number. */
  const checks = checkResults(
    thesis.checks ?? [],
    answers.filter((a) => a.thesisId === thesis.id),
  );
  if (checks.some((c) => c.answer !== null)) anyObserved = true;
  const broken = brokenHits.some(Boolean) || checks.some((c) => c.firedAs === "break");
  const drifting =
    !broken && (driftHits.some(Boolean) || checks.some((c) => c.firedAs === "drift"));
  thesis.evalDetail = { ...thesis.evalDetail, rules: results, checks };
  let status = thesis.status;
  if (broken || drifting) {
    status = broken ? "broken" : "drifting";
    // A degraded eval clears the heal streak — recovery needs
    // THESIS_HEAL_EVALS *consecutive* clean passes, not cumulative.
    thesis.evalDetail = { ...thesis.evalDetail, improvedEvals: 0 };
  } else if (anyObserved && thesis.status === "unscanned") {
    // First eval on real evidence resolves the placeholder outright —
    // unscanned is no degraded verdict, so the heal streak doesn't apply.
    status = "healthy";
  } else if (anyObserved && thesis.status !== "healthy") {
    // Healing hysteresis: THESIS_HEAL_EVALS consecutive clean evals before
    // a degraded thesis returns to healthy.
    const improved = (thesis.evalDetail?.improvedEvals ?? 0) + 1;
    thesis.evalDetail = { ...thesis.evalDetail, improvedEvals: improved };
    if (improved >= THESIS_HEAL_EVALS) status = "healthy";
  }
  if (status !== thesis.status) {
    await sb
      .from("invest_theses")
      .update({
        status,
        eval_detail: thesis.evalDetail,
        last_evaluated_at: now.toISOString(),
      })
      .eq("id", thesis.id);
    thesis.status = status;
    return true;
  }
  if (anyObserved) {
    /* A standing verdict re-confirmed on observable evidence — the eval
       ran, so the stamp moves even though the status didn't. */
    await sb
      .from("invest_theses")
      .update({
        eval_detail: thesis.evalDetail,
        last_evaluated_at: now.toISOString(),
      })
      .eq("id", thesis.id);
  }
  return false;
}

/* Fresh verdict for a just-accepted thesis — same eval as the sweep,
   scoped to the row accept just wrote. Returns the final status; null
   when the row can't be found. */
async function evaluateAcceptedThesis(
  sb: SupabaseClient,
  userId: string,
  payload: Record<string, unknown>,
): Promise<string | null> {
  const symbol = String(payload.symbol ?? "").toUpperCase();
  const cls = ASSET_CLASSES.has(String(payload.assetClass)) ? String(payload.assetClass) : "equity";
  const { data: row } = await sb
    .from("invest_theses")
    .select("*")
    .eq("user_id", userId)
    .eq("asset_class", cls)
    .eq("symbol", symbol)
    .maybeSingle();
  if (!row) return null;
  const thesis = mapThesis(row as Record<string, unknown>);
  const ctx = await holdingRuleContext(sb, userId, thesis.symbol, thesis.assetClass);
  await evalThesisRow(sb, thesis, ctx, new Date(), await loadCheckAnswers(sb, userId, thesis.id));
  return thesis.status;
}

async function loadCheckAnswers(
  sb: SupabaseClient,
  userId: string,
  thesisId?: string,
): Promise<CheckAnswer[]> {
  let q = sb.from("invest_check_answers").select("*").eq("user_id", userId);
  if (thesisId) q = q.eq("thesis_id", thesisId);
  const { data } = await q.order("created_at", { ascending: false }).limit(2000);
  return ((data ?? []) as Record<string, unknown>[]).map(mapCheckAnswer);
}

async function loadOwnThesis(
  sb: SupabaseClient,
  userId: string,
  thesisId: string,
): Promise<InvestThesis | null> {
  const { data } = await sb
    .from("invest_theses")
    .select("*")
    .eq("id", thesisId)
    .eq("user_id", userId)
    .maybeSingle();
  return data ? mapThesis(data as Record<string, unknown>) : null;
}

/* The holder answers a business check: the answer is recorded (history via
   the 0019 trigger) and the check-up re-evaluated at once, so the status
   and its reason move with the answer — server-written as always. Migration
   0063 folds an exact repeat of the latest answer inside the correction
   window, so a retry after a lost response still succeeds here and runs the
   evaluation again without duplicating the answer or its history. */
async function answerCheck(
  sb: SupabaseClient,
  userId: string,
  body: Record<string, unknown>,
): Promise<Response> {
  const answer = String(body.answer ?? "") as CheckAnswerValue;
  if (!CHECK_ANSWERS.includes(answer)) {
    return json({ error: "invalid_answer" }, 400);
  }
  const thesis = await loadOwnThesis(sb, userId, String(body.thesisId ?? ""));
  if (!thesis) return json({ error: "thesis_not_found" }, 404);
  const checkId = String(body.checkId ?? "");
  if (!thesis.checks.some((c) => c.id === checkId)) {
    return json({ error: "check_not_found" }, 404);
  }
  const { error } = await sb.from("invest_check_answers").insert({
    user_id: userId,
    thesis_id: thesis.id,
    check_id: checkId,
    answer,
  });
  if (error) return json({ error: "write_failed" }, 500);
  const ctx = await holdingRuleContext(sb, userId, thesis.symbol, thesis.assetClass);
  await evalThesisRow(sb, thesis, ctx, new Date(), await loadCheckAnswers(sb, userId, thesis.id));
  return json({ ok: true, status: thesis.status });
}

/* A check-up's questions, as the holder left them in the editor. Existing
   checks keep their id and start date (their answers stay theirs); the
   check-up is re-evaluated so a removed "no" stops counting at once. */
async function saveChecks(
  sb: SupabaseClient,
  userId: string,
  body: Record<string, unknown>,
): Promise<Response> {
  const thesis = await loadOwnThesis(sb, userId, String(body.thesisId ?? ""));
  if (!thesis) return json({ error: "thesis_not_found" }, 404);
  const prior = new Map(thesis.checks.map((c) => [c.id, c]));
  const checks = normalizeChecks(body.checks).map((c) =>
    prior.has(c.id) ? { ...c, addedAt: prior.get(c.id)!.addedAt } : c,
  );
  /* L14 / P8: a trigger that has reached can't be loosened or removed
     quietly — the change needs a reason, logged as a rewrite. */
  const answers = await loadCheckAnswers(sb, userId, thesis.id);
  const fired = new Set(
    checkResults(thesis.checks, answers)
      .filter((r) => r.firedAs !== null)
      .map((r) => r.checkId),
  );
  const loosened = loosenedFired(thesis.checks, checks, fired);
  const reason = typeof body.reason === "string" ? body.reason.trim().slice(0, 500) : "";
  if (loosened.length && !reason) {
    return json(
      {
        error: "rewrite_reason_required",
        detail: loosened.join(","),
      },
      409,
    );
  }
  const { error } = await sb
    .from("invest_theses")
    .update({
      checks,
      ...(reason ? { last_rewrite: { reason, at: new Date().toISOString() } } : {}),
    })
    .eq("id", thesis.id)
    .eq("user_id", userId);
  if (error) return json({ error: "write_failed" }, 500);
  thesis.checks = checks;
  const ctx = await holdingRuleContext(sb, userId, thesis.symbol, thesis.assetClass);
  await evalThesisRow(sb, thesis, ctx, new Date(), answers);
  return json({ ok: true, checks, status: thesis.status });
}

/** The context the daily check reads for one holding's rules. */
async function holdingRuleContext(
  sb: SupabaseClient,
  userId: string,
  symbol: string,
  assetClass: string,
): Promise<MetricContext> {
  const book = await loadBook(sb, userId);
  const base = baseCurrency(book.accounts);
  const marked = markBook(book.positions, book.accounts, book.snapshots, book.fxRates, base);
  return {
    snapshot: findSnapshot(book.snapshots, symbol, assetClass),
    position: book.positions.find((p) => p.symbol === symbol) ?? null,
    markedBookValue: marked.totalValue,
    bookCash: marked.cashTotal,
    baseCurrency: base,
    fxRates: book.fxRates,
  };
}

async function acceptSuggestion(
  sb: SupabaseClient,
  userId: string,
  body: Record<string, unknown>,
  internal: boolean,
): Promise<Response> {
  const id = String(body.suggestionId ?? body.id ?? "");
  const { data: sug } = await sb
    .from("agent_suggestions")
    .select("*")
    .eq("id", id)
    .eq("user_id", userId)
    .maybeSingle();
  if (!sug) return json({ error: "suggestion_not_found" }, 404);
  /* The suggestion id is the accept's operation identity too. Once the
     first accept has resolved the card, a retry after a lost response is
     its receipt; it must not look like a missing proposal. */
  if (sug.status === "accepted") return json({ ok: true, applied: true, replayed: true });
  if (sug.status !== "pending") return json({ error: "suggestion_not_open" }, 409);
  if (sug.kind === "idea" && !internal) return json({ error: "forbidden" }, 403);

  /* A check-up draft's rules can be changed in review before accepting —
     the holder's edits replace the drafted ones, and the stored card
     keeps what was actually applied. */
  let payload = (sug.payload ?? {}) as Record<string, unknown>;
  const edits = body.edits as Record<string, unknown> | undefined;
  if (sug.kind === "thesis" && edits && typeof edits === "object") {
    // D17: price rules go to Alerts at accept; triggers are the edit that matters.
    for (const k of ["breakRules", "driftRules", "checks"] as const) {
      if (Array.isArray(edits[k])) payload = { ...payload, [k]: edits[k] };
    }
  }

  // Human confirmation disposes: deterministic kinds materialize here.
  const applied = await applySuggestion(sb, userId, sug.kind, payload, {
    opId: String(sug.id ?? id),
    /* A clause whose draft moved gets the difference shown first; the
       second accept carries the hash of the version the holder
       confirmed — a bare boolean or a stale hash doesn't write (§5).
       The flag confirm travels the same way: the kinds the card showed
       and the holder confirmed — the server recomputes and asks again
       when its list isn't covered (D40). */
    confirmChanged:
      sug.kind === "charter_clause" && typeof edits?.confirmChanged === "string"
        ? edits.confirmChanged
        : undefined,
    confirmFlags:
      sug.kind === "charter_clause" && Array.isArray(edits?.confirmFlags)
        ? edits.confirmFlags.filter((f): f is string => typeof f === "string")
        : undefined,
    internal,
  });
  if (!applied.ok) {
    return json(
      {
        error: applied.error,
        ...(applied.conflict ? { conflict: applied.conflict } : {}),
        ...(applied.flags ? { flags: applied.flags } : {}),
      },
      applied.status ?? 400,
    );
  }

  /* A clause's flags are what the server recomputed at accept — the
     stored card keeps the server's list, never the client's (D40). */
  if (sug.kind === "charter_clause" && Array.isArray(applied.flags)) {
    payload = { ...payload, flags: applied.flags };
  }

  await sb
    .from("agent_suggestions")
    .update({
      status: "accepted",
      resolved_at: new Date().toISOString(),
      ...(payload !== sug.payload ? { payload } : {}),
    })
    .eq("id", id);
  /* The apply already persisted — evaluate immediately so the card shows
     a verdict, not a placeholder until the daily sweep. An eval failure
     degrades to 'unscanned' (reported, not disguised), never a failed
     accept. */
  let thesisStatus: string | null = null;
  let evalError: string | null = null;
  if (sug.kind === "thesis" || sug.kind === "idea") {
    try {
      thesisStatus = await evaluateAcceptedThesis(sb, userId, payload);
    } catch (e) {
      // Stable code to the client and in the member-readable run row;
      // the raw exception stays in operator logs only.
      evalError = "thesis_eval_failed";
      console.error("accept-suggestion thesis eval failed", e);
      await auditRun(sb, userId, {
        status: "failed",
        summary: "accept-suggestion thesis eval failed",
        warningDetails: [{ code: "internal", detail: errorCode(e, "internal_error") }],
      });
    }
  }
  return json({
    ok: true,
    applied: applied.applied,
    ...(applied.movedToAlerts ? { movedToAlerts: applied.movedToAlerts } : {}),
    ...(applied.thesisStarted ? { thesisStarted: applied.thesisStarted } : {}),
    ...(thesisStatus ? { thesisStatus } : {}),
    ...(evalError ? { evalError } : {}),
  });
}

/** Best-effort first account for payloads that don't name one. */
async function defaultAccount(sb: SupabaseClient, userId: string) {
  const { data } = await sb
    .from("invest_accounts")
    .select("id, base_currency")
    .eq("user_id", userId)
    .eq("status", "active")
    .order("created_at")
    .limit(1)
    .maybeSingle();
  return data;
}

const ASSET_CLASSES = new Set(["equity", "etf", "crypto", "bond", "cash", "other"]);

const RULE_METRICS_OK = new Set([
  "day_change_pct",
  "vs_ma50",
  "price",
  "value_floor",
  "weight_pct",
  "unrealized_gain_pct",
  "cash_above",
]);
const RULE_OPS_OK = new Set(["lt", "gt", "between"]);

/* Draft payloads are model-shaped, not type-shaped: keep only rules the
   eval can actually observe — a garbage metric would count as 'observed'
   and resolve unscanned on evidence that never existed. Returns the
   cleaned list; undefined when the payload didn't carry an array. */
/* Rules carry a minted id from the moment they persist — dedupe keys and
   signal history follow the id, so a rule without one fell back to its
   title and re-fired (and re-drafted orders) whenever it was renamed or
   tuned. A string id the payload already carries is kept. */
function withRuleId<T>(rule: T): T & { id: string } {
  const r = (rule ?? {}) as Record<string, unknown>;
  const id = typeof r.id === "string" && r.id ? r.id : crypto.randomUUID();
  return { ...(rule as object), id } as T & { id: string };
}

function sanitizeRules(rs: unknown): StrategyRule[] | undefined {
  if (!Array.isArray(rs)) return undefined;
  const out: StrategyRule[] = [];
  for (const r of rs.slice(0, 6)) {
    const o = (r ?? {}) as Record<string, unknown>;
    const metric = String(o.metric ?? "");
    const op = String(o.op ?? "");
    const value = decimalText(o.value);
    const title = String(o.title ?? "")
      .trim()
      .slice(0, 120)
      .replace(/(\$\d[\d,]*)\.00\b/g, "$1");
    if (!RULE_METRICS_OK.has(metric) || !RULE_OPS_OK.has(op) || value === null || !title) {
      continue;
    }
    const value2 = decimalText(o.value2);
    out.push({
      id: withRuleId(o).id,
      type: "signal",
      severity: "insight",
      metric: metric as RuleMetric,
      op: op as RuleOp,
      value,
      ...(op === "between" && value2 !== null ? { value2 } : {}),
      title,
    });
  }
  return out;
}

/* Apply writes fail with a stable code — Postgres messages name tables,
   constraints and values, and the accept response reaches the client. */
const WRITE_FAILED = { ok: false, error: "write_failed", status: 500 } as const;

/* A duplicate of a deterministic accept key means this same logical write
   already landed (a retry after a lost response), not a failed accept. */
const idempotentWriteResult = (error: { code?: string } | null) =>
  error
    ? error.code === "23505" ? { ok: true, applied: true } : WRITE_FAILED
    : { ok: true, applied: true };

export async function applySuggestion(
  sb: SupabaseClient,
  userId: string,
  kind: string,
  payload: Record<string, unknown>,
  opts?: { confirmChanged?: string; confirmFlags?: string[]; internal?: boolean; opId?: string },
): Promise<{
  ok: boolean;
  applied?: boolean;
  thesisStarted?: boolean;
  error?: string;
  status?: number;
  /** Price rules a thesis draft carried, filed as an alert instead (L6). */
  movedToAlerts?: number;
  /* A clause accepted against a moved draft: the holder is shown the
     difference and asked again — never overwritten (§5). */
  conflict?: { field: string; proposed: unknown; current: unknown };
  /* A clause's flags, recomputed server-side at accept and stored on
     the card — never the client's list (D40). */
  flags?: string[];
}> {
  const cls = (v: unknown) => (ASSET_CLASSES.has(String(v)) ? String(v) : "equity");
  /* Payloads are client-writable (agent_suggestions RLS) and model-shaped,
     and every write below runs as the service role — an account id is
     only usable once it is proven to be the caller's. */
  if (payload.accountId !== undefined && payload.accountId !== null) {
    const { data: owned } = await sb
      .from("invest_accounts")
      .select("id")
      .eq("id", String(payload.accountId))
      .eq("user_id", userId)
      .maybeSingle();
    if (!owned) return { ok: false, error: "account_not_found", status: 404 };
  }
  switch (kind) {
    case "watchlist": {
      const symbol = String(payload.symbol ?? "").toUpperCase();
      if (!symbol) return { ok: false, error: "missing_symbol" };
      if (!TICKER.test(symbol)) return { ok: false, error: "invalid_symbol" };
      const { error } = await sb
        .from("invest_watchlist")
        .upsert(
          { user_id: userId, asset_class: cls(payload.assetClass), symbol },
          { onConflict: "user_id,asset_class,symbol" },
        );
      return error ? WRITE_FAILED : { ok: true, applied: true };
    }
    case "memory": {
      const text = String(payload.text ?? "").slice(0, 4000);
      if (!text) return { ok: false, error: "missing_text" };
      const mk = ["preference", "plan", "fact", "philosophy"].includes(String(payload.kind))
        ? String(payload.kind)
        : "fact";
      const symbol = payload.symbol ? String(payload.symbol).toUpperCase() : null;
      const now = new Date().toISOString();
      const { error } = await sb.from("invest_memory_items").insert({
        id: opts?.opId ?? crypto.randomUUID(),
        user_id: userId,
        domain: "invest",
        kind: mk,
        subject_kind: symbol ? "symbol" : null,
        subject_ref: symbol,
        text,
        source: "model_proposed",
        provenance: [],
        scope: "synced",
        /* Accepting the suggestion confirms the memory; it is not by itself
           the separate versioned grant that lets the assistant read it. */
        assistant_consent_at: null,
        confirmed_at: now,
      });
      return idempotentWriteResult(error);
    }
    case "order": {
      const accountId = String(payload.accountId ?? (await defaultAccount(sb, userId))?.id ?? "");
      const side = String(payload.side ?? "");
      const qty = String(payload.quantity ?? "");
      if (!accountId || (side !== "buy" && side !== "sell") || !qty) {
        return { ok: false, error: "incomplete_order" };
      }
      const orderSymbol = String(payload.symbol ?? "").toUpperCase();
      if (!TICKER.test(orderSymbol)) {
        return { ok: false, error: "invalid_symbol" };
      }
      const { error } = await sb.from("invest_orders").insert({
        ...(opts?.opId ? { id: opts.opId } : {}),
        user_id: userId,
        account_id: accountId,
        asset_class: cls(payload.assetClass),
        symbol: orderSymbol,
        side,
        quantity: qty,
        mode: "paper",
        status: "draft",
        order_type: payload.limitPrice ? "limit" : "market",
        limit_price: payload.limitPrice ? String(payload.limitPrice) : null,
        dedupe_key: opts?.opId ? `suggestion-order:${opts.opId}` : null,
      });
      return idempotentWriteResult(error);
    }
    case "cash": {
      const accountId = String(payload.accountId ?? (await defaultAccount(sb, userId))?.id ?? "");
      const amount = String(payload.amount ?? "");
      const k = String(payload.kind ?? "deposit");
      if (!accountId || !amount || !["deposit", "withdrawal", "dividend"].includes(k)) {
        return { ok: false, error: "incomplete_cash" };
      }
      let r: { ok: boolean; error?: string };
      if (opts?.opId) {
        /* Accepting is retried after lost responses and can race a double
           tap. The suggestion id is the cash operation key, so the second
           attempt receives the first post's receipt instead of posting
           money again. */
        const { error } = await sb.rpc("invest_post_cash_once_exact", {
          p_user: userId,
          p_account: accountId,
          p_kind: k,
          p_amount: amount,
          p_note: "suggestion",
          p_op: opts.opId,
        });
        r = error
          ? {
            ok: false,
            error: CASH_ERRORS.has(error.message) ? error.message : "ledger_write_failed",
          }
          : { ok: true };
      } else {
        r = await postCashEvent(sb, userId, accountId, k as never, amount, "suggestion");
      }
      return r.ok ? { ok: true, applied: true } : { ok: false, error: r.error };
    }
    case "extraction": {
      const positions = Array.isArray(payload.positions) ? payload.positions : [];
      const accountId = String(payload.accountId ?? (await defaultAccount(sb, userId))?.id ?? "");
      if (!accountId || positions.length === 0) {
        return { ok: false, error: "incomplete_positions" };
      }
      /* The fallback currency is the account the rows are being written
         to — not the book's first account. An extraction aimed at a
         non-default account used to inherit the default account's currency. */
      const { data: accountRow } = await sb
        .from("invest_accounts")
        .select("base_currency")
        .eq("id", accountId)
        .eq("user_id", userId)
        .maybeSingle();
      if (!accountRow) return { ok: false, error: "account_not_found" };
      const rows = (positions as Record<string, unknown>[])
        .filter((p) => p.symbol && p.quantity !== undefined)
        .map((p) => ({
          user_id: userId,
          account_id: accountId,
          asset_class: cls(p.assetClass),
          symbol: String(p.symbol).toUpperCase(),
          quantity: String(p.quantity),
          avg_cost: p.avgCost === undefined || p.avgCost === "" ? "" : String(p.avgCost),
          currency: String(p.currency ?? "").toUpperCase(),
        }));
      if (rows.length === 0) {
        return { ok: false, error: "incomplete_positions" };
      }
      /* A statement that shows units but no cost cannot write cost zero:
         that fabricates a gain. The import starts those rows at the newest
         mark the holder's book may read instead — the review copy says the
         cost is priced when accepted. No mark means the row is incomplete. */
      const missingCost = rows.filter((r) => r.avg_cost === "");
      if (missingCost.length > 0) {
        const symbols = [...new Set(missingCost.map((r) => r.symbol))];
        const { data: markRows, error: markErr } = await sb
          .from("invest_market_snapshots")
          .select(exactSelect("invest_market_snapshots"))
          .in("symbol", symbols)
          .or(`source.neq.manual,and(source.eq.manual,user_id.eq.${userId})`)
          .order("as_of", { ascending: false });
        if (markErr) return WRITE_FAILED;
        const marks = new Map<string, { price: string; currency: string | null }>();
        for (const raw of (markRows ?? []) as unknown as Record<string, unknown>[]) {
          const key = `${String(raw.asset_class)}:${String(raw.symbol).toUpperCase()}`;
          if (marks.has(key)) continue; // query order is freshest first
          const price = decCol(raw, "price");
          if (!price) continue;
          const fundamentals = raw.fundamentals && typeof raw.fundamentals === "object"
            ? raw.fundamentals as Record<string, unknown>
            : {};
          const currency = typeof fundamentals.currency === "string"
            ? fundamentals.currency.toUpperCase()
            : null;
          marks.set(key, { price, currency });
        }
        for (const row of missingCost) {
          const mark = marks.get(`${row.asset_class}:${row.symbol}`);
          if (!mark) return { ok: false, error: "incomplete_positions" };
          row.avg_cost = mark.price;
          if (!row.currency && mark.currency) row.currency = mark.currency;
        }
      }
      for (const row of rows) {
        if (!CCY.test(row.currency)) row.currency = String(accountRow.base_currency ?? "CAD");
      }
      const { error } = await sb
        .from("invest_positions")
        .upsert(rows, { onConflict: "account_id,asset_class,symbol" });
      return error ? WRITE_FAILED : { ok: true, applied: true };
    }
    case "strategy": {
      const name = String(payload.name ?? "").slice(0, 200);
      if (!name) return { ok: false, error: "incomplete_strategy" };
      const cadence = ["manual", "daily", "weekly", "monthly"].includes(String(payload.cadence))
        ? String(payload.cadence)
        : "manual";
      const { error } = await sb.from("invest_strategies").insert({
        user_id: userId,
        name,
        description: String(payload.description ?? ""),
        rules: Array.isArray(payload.rules) ? payload.rules.map(withRuleId) : [],
        cadence,
        scope:
          payload.scope && typeof payload.scope === "object"
            ? payload.scope
            : { watchlist: true, symbols: [] },
        notify:
          payload.notify && typeof payload.notify === "object" ? payload.notify : { inApp: true },
        enabled: false,
        template: String(payload.template ?? ""),
        ...(opts?.opId ? { id: opts.opId } : {}),
      });
      return idempotentWriteResult(error);
    }
    case "rule_add":
    case "rule_tune":
    case "scope_add": {
      const strategyId = String(payload.strategyId ?? "");
      /* ADR-0036's call-rule feedback is a review card, not a strategy
         patch: accepting it means the holder has reviewed the evidence.
         The server never rewrites its own rules or the Charter here. */
      if (!strategyId && typeof payload.callRule === "string") {
        return { ok: true, applied: true };
      }
      if (!strategyId) return { ok: false, error: "missing_strategy" };
      let rpcRule: Record<string, unknown> | null = null;
      let symbols: string[] = [];
      if (kind === "scope_add") {
        symbols = [...new Set(
          (Array.isArray(payload.symbols) ? payload.symbols : []).map((s) =>
            String(s).toUpperCase()
          ),
        )];
        if (symbols.length === 0) return { ok: false, error: "incomplete_scope" };
      } else if (kind === "rule_add") {
        if (!payload.rule || typeof payload.rule !== "object") {
          return { ok: false, error: "incomplete_rule" };
        }
        /* The suggestion id is the rule id when the draft did not carry
           one, so a retried accept is a replay inside the locked patch
           instead of a second copy. */
        rpcRule = withRuleId({
          ...(payload.rule as Record<string, unknown>),
          ...(opts?.opId && !(payload.rule as Record<string, unknown>).id
            ? { id: `suggestion:${opts.opId}` }
            : {}),
        });
      } else {
        if (!payload.rule || typeof payload.rule !== "object") {
          return { ok: false, error: "incomplete_rule" };
        }
        rpcRule = payload.rule as Record<string, unknown>;
      }
      const { error } = await sb.rpc("invest_patch_strategy", {
        p_user: userId,
        p_strategy: strategyId,
        p_action: kind,
        p_rule: rpcRule,
        p_rule_ident: kind === "rule_tune" ? String(payload.ruleIdent ?? "") : null,
        p_symbols: kind === "scope_add" ? symbols : null,
      });
      if (error) {
        const msg = error.message ?? "";
        if (msg.includes("strategy_not_found")) return { ok: false, error: "strategy_not_found" };
        if (msg.includes("rule_not_found")) return { ok: false, error: "rule_not_found" };
        if (msg.includes("incomplete_scope")) return { ok: false, error: "incomplete_scope" };
        if (msg.includes("incomplete_rule")) return { ok: false, error: "incomplete_rule" };
        return WRITE_FAILED;
      }
      return { ok: true, applied: true };
    }
    case "idea": {
      /* ADR-0036: ideas are internal-tier only. A yes adds the symbol to
         the watchlist and starts its check-up draft, never an order. An
         existing thesis is the holder's words and is never overwritten. */
      if (opts?.internal !== true) return { ok: false, error: "forbidden", status: 403 };
      const symbol = String(payload.symbol ?? "")
        .trim()
        .toUpperCase();
      const assetClass = cls(payload.assetClass);
      const thesis = String(payload.thesis ?? payload.case ?? "")
        .trim()
        .slice(0, 4000);
      if (!symbol || !TICKER.test(symbol) || !thesis) {
        return { ok: false, error: "incomplete_idea" };
      }
      const { error: watchErr } = await sb.from("invest_watchlist").upsert(
        {
          user_id: userId,
          asset_class: assetClass,
          symbol,
        },
        { onConflict: "user_id,asset_class,symbol", ignoreDuplicates: true },
      );
      if (watchErr) return WRITE_FAILED;
      const { data: existingIdeaThesis } = await sb
        .from("invest_theses")
        .select("id")
        .eq("user_id", userId)
        .eq("asset_class", assetClass)
        .eq("symbol", symbol)
        .maybeSingle();
      if (existingIdeaThesis) return { ok: true, applied: true, thesisStarted: false };
      const thesisFr =
        typeof payload.thesisFr === "string" && payload.thesisFr.trim()
          ? payload.thesisFr.trim().slice(0, 4000)
          : typeof payload.caseFr === "string" && payload.caseFr.trim()
            ? payload.caseFr.trim().slice(0, 4000)
            : null;
      const intent = ["core", "growth", "income", "speculative", "hedge"].includes(
        String(payload.intent),
      )
        ? String(payload.intent)
        : assetClass === "crypto"
          ? "speculative"
          : "growth";
      const proveWrong = String(payload.proveWrong ?? "")
        .trim()
        .slice(0, 600);
      const { error } = await sb.from("invest_theses").insert({
        user_id: userId,
        asset_class: assetClass,
        symbol,
        thesis,
        thesis_fr: thesisFr,
        intent,
        ...(isArchetype(payload.betKind) ? { archetype: payload.betKind } : {}),
        ...(proveWrong ? { not_betting_on: proveWrong } : {}),
        break_rules: [],
        drift_rules: [],
        checks: [],
        status: "unscanned",
        last_evaluated_at: null,
        ...(opts?.opId ? { id: opts.opId } : {}),
      });
      if (error) return idempotentWriteResult(error);
      return { ok: true, applied: true, thesisStarted: true };
    }
    case "thesis": {
      const symbol = String(payload.symbol ?? "").toUpperCase();
      const thesis = String(payload.thesis ?? payload.text ?? "").slice(0, 4000);
      /* The French reason rides beside the English one (D11). Absent, the
         stored French clears — it described the text being replaced. */
      const thesisFr =
        typeof payload.thesisFr === "string" && payload.thesisFr.trim()
          ? payload.thesisFr.trim().slice(0, 4000)
          : null;
      if (!symbol || !thesis) return { ok: false, error: "incomplete_thesis" };
      if (!TICKER.test(symbol)) return { ok: false, error: "invalid_symbol" };
      const intent = ["core", "growth", "income", "speculative", "hedge"].includes(
        String(payload.intent),
      )
        ? String(payload.intent)
        : "core";
      /* A reaffirm that omits rules must not wipe them — and a payload
         whose rules all sanitize away carries nothing either: stripping
         evaluable criteria would leave the thesis permanently unscanned.
         Only a non-empty cleaned set replaces. */
      const { data: existing } = await sb
        .from("invest_theses")
        .select("break_rules, drift_rules, checks, status")
        .eq("user_id", userId)
        .eq("asset_class", cls(payload.assetClass))
        .eq("symbol", symbol)
        .maybeSingle();
      /* P2 / L6: price rules never enter a check-up. A draft that carries
         them (an older card, a chat action) files them as this holding's
         price alert — the holder's position rules — and says so. */
      const priceRules = [
        ...(sanitizeRules(payload.breakRules) ?? []),
        ...(sanitizeRules(payload.driftRules) ?? []),
        ...(sanitizeRules(payload.positionRules) ?? []),
      ];
      const ck = normalizeChecks(payload.checks);
      const drivers = normalizeDrivers(payload.drivers);
      const drawdown = normalizeDrawdown(payload.expectedDrawdown);
      const nextReview = normalizeNextReview(payload.nextReview);
      const notBettingOn =
        typeof payload.notBettingOn === "string" && payload.notBettingOn.trim()
          ? payload.notBettingOn.trim().slice(0, 600)
          : null;
      const keepsCriteria = !ck.length;
      const { error } = await sb.from("invest_theses").upsert(
        {
          user_id: userId,
          asset_class: cls(payload.assetClass),
          symbol,
          thesis,
          thesis_fr: thesisFr,
          intent,
          break_rules: [],
          drift_rules: [],
          ...(ck.length ? { checks: ck } : {}),
          ...(isArchetype(payload.archetype) ? { archetype: payload.archetype } : {}),
          ...(drivers.length ? { drivers } : {}),
          ...(drawdown ? { expected_drawdown: drawdown } : {}),
          ...(nextReview ? { next_review: nextReview } : {}),
          ...(notBettingOn ? { not_betting_on: notBettingOn } : {}),
          /* A verdict belongs to the criteria it was computed on: new
             triggers reset to unscanned; a re-draft that keeps the
             existing ones keeps their verdict. */
          status: existing && keepsCriteria ? existing.status : "unscanned",
          ...(existing && keepsCriteria ? {} : { last_evaluated_at: null }),
        },
        { onConflict: "user_id,asset_class,symbol" },
      );
      if (error) return WRITE_FAILED;
      if (priceRules.length) {
        const { error: alertErr } = await sb.from("invest_strategies").insert({
          user_id: userId,
          name: `${symbol} — price alerts`,
          description:
            "From a Tally draft you accepted. Price rules say how much to hold, not whether your reason still holds.",
          rules: priceRules.map((r) => ({
            ...r,
            type: "signal",
            severity: "alert",
          })),
          enabled: true,
          cadence: "daily",
          scope: { watchlist: false, symbols: [symbol] },
          ...(opts?.opId ? { id: opts.opId } : {}),
        });
        if (alertErr) return idempotentWriteResult(alertErr);
      }
      return {
        ok: true,
        applied: true,
        ...(priceRules.length ? { movedToAlerts: priceRules.length } : {}),
      };
    }
    case "goal": {
      const METRICS = new Set([
        "book_value",
        "cash_pct",
        "max_weight_pct",
        "unrealized_gain_pct",
        "thesis_coverage",
        "position_count",
      ]);
      const title = String(payload.title ?? "").slice(0, 200);
      const metric = String(payload.metric ?? "");
      const op = String(payload.op ?? "");
      const target = decimalText(payload.target);
      const baseline = payload.baseline !== undefined ? decimalText(payload.baseline) : null;
      if (
        !title || !METRICS.has(metric) || !["gte", "lte"].includes(op) || target === null ||
        (payload.baseline !== undefined && baseline === null)
      ) {
        return { ok: false, error: "incomplete_goal" };
      }
      const { error } = await sb.from("invest_goals").insert({
        user_id: userId,
        title,
        metric,
        op,
        target,
        baseline,
        deadline: payload.deadline ? String(payload.deadline) : null,
        ...(opts?.opId ? { id: opts.opId } : {}),
      });
      return idempotentWriteResult(error);
    }
    case "scan": {
      const THEMES = new Set([
        "economy",
        "policy",
        "sector",
        "currency",
        "geopolitical",
        "company",
      ]);
      const DIRECTIONS = new Set(["tailwind", "headwind", "monitor"]);
      const theme = String(payload.theme ?? "");
      const direction = String(payload.direction ?? "");
      if (!THEMES.has(theme) || !DIRECTIONS.has(direction)) {
        return { ok: false, error: "incomplete_scan" };
      }
      const { error } = await sb.from("invest_scan_items").insert({
        user_id: userId,
        theme,
        direction,
        symbols: Array.isArray(payload.symbols)
          ? payload.symbols.map((s) => String(s).toUpperCase())
          : [],
        note: payload.note ? String(payload.note) : null,
        ...(opts?.opId ? { id: opts.opId } : {}),
      });
      return idempotentWriteResult(error);
    }
    case "swot": {
      if (!payload.swot || typeof payload.swot !== "object") {
        return { ok: false, error: "incomplete_swot" };
      }
      // Chat drafts often name the position, not the row id — resolve
      // assetClass+symbol to the thesis the quadrant belongs on.
      let thesisId = String(payload.thesisId ?? "");
      if (!thesisId && payload.symbol) {
        const { data: th } = await sb
          .from("invest_theses")
          .select("id")
          .eq("user_id", userId)
          .eq("asset_class", cls(payload.assetClass))
          .eq("symbol", String(payload.symbol).toUpperCase())
          .maybeSingle();
        thesisId = String(th?.id ?? "");
      }
      if (!thesisId) return { ok: false, error: "incomplete_swot" };
      const { error } = await sb
        .from("invest_theses")
        .update({ swot: payload.swot })
        .eq("id", thesisId)
        .eq("user_id", userId);
      return error ? WRITE_FAILED : { ok: true, applied: true };
    }
    case "profile": {
      /* Engine warning cards (code/detail payloads) carry nothing to write —
         accepting acknowledges them; real profile payloads write slots. */
      if (payload.code !== undefined) return { ok: true, applied: false };
      const SLOTS = new Set(["risk", "horizon", "goal", "mandate", "plan_objective", "plan_notes"]);
      const patch: Record<string, unknown> = { user_id: userId };
      if (SLOTS.has(String(payload.slot)) && payload.value !== undefined) {
        patch[String(payload.slot)] = String(payload.value);
      } else {
        for (const k of SLOTS) {
          if (payload[k] !== undefined) patch[k] = String(payload[k]);
        }
      }
      if (Object.keys(patch).length === 1) {
        return { ok: false, error: "incomplete_profile" };
      }
      patch.updated_at = new Date().toISOString();
      const { error } = await sb
        .from("invest_user_profile")
        .upsert(patch, { onConflict: "user_id" });
      return error ? WRITE_FAILED : { ok: true, applied: true };
    }
    case "recurring": {
      const accountId = String(payload.accountId ?? (await defaultAccount(sb, userId))?.id ?? "");
      const amount = String(payload.amount ?? "");
      const cadence = String(payload.cadence ?? "");
      if (!accountId || !amount || !["weekly", "monthly"].includes(cadence)) {
        return { ok: false, error: "incomplete_recurring" };
      }
      const cashAmount = positiveCashAmountText(amount);
      if (cashAmount === null) return { ok: false, error: "invalid_amount" };
      const { error } = await sb.from("invest_recurring_contributions").insert({
        user_id: userId,
        account_id: accountId,
        amount: cashAmount,
        cadence,
        next_run_on: String(payload.nextRunOn ?? new Date().toISOString().slice(0, 10)),
        anchor_day: Number(
          String(payload.nextRunOn ?? new Date().toISOString().slice(0, 10)).slice(8, 10),
        ),
        enabled: true,
        ...(opts?.opId ? { id: opts.opId } : {}),
      });
      return idempotentWriteResult(error);
    }
    case "stress_scenario": {
      const name = String(payload.name ?? "").slice(0, 200);
      if (!name || !Array.isArray(payload.shocks)) {
        return { ok: false, error: "incomplete_scenario" };
      }
      const { error } = await sb
        .from("invest_stress_scenarios")
        .insert({
          user_id: userId,
          name,
          shocks: payload.shocks,
          ...(opts?.opId ? { id: opts.opId } : {}),
        });
      return idempotentWriteResult(error);
    }
    case "order_cross":
    case "exit_proposal": {
      // Planner payloads carry references (orderId/thesisId) — resolve them
      // into order fields; explicit payload fields still win.
      let ref: Record<string, unknown> = {};
      if (kind === "order_cross") {
        const orderId = String(payload.orderId ?? "");
        if (orderId) {
          const { data: o } = await sb
            .from("invest_orders")
            .select(
              exactSelect("invest_orders", "account_id,asset_class,symbol,side,quantity,order_type,limit_price"),
            )
            .eq("id", orderId)
            .eq("user_id", userId)
            .maybeSingle();
          if (!o) return { ok: false, error: "order_not_found" };
          const row = o as unknown as Record<string, unknown>;
          const quantity = decCol(row, "quantity");
          const limitPrice = decCol(row, "limit_price") ?? undefined;
          ref = {
            accountId: row.account_id,
            assetClass: row.asset_class,
            symbol: row.symbol,
            side: row.side === "buy" ? "sell" : "buy",
            quantity,
            limitPrice,
          };
        }
      } else {
        const thesisId = String(payload.thesisId ?? "");
        if (thesisId) {
          const { data: t } = await sb
            .from("invest_theses")
            .select("asset_class,symbol")
            .eq("id", thesisId)
            .eq("user_id", userId)
            .maybeSingle();
          if (!t) return { ok: false, error: "thesis_not_found" };
          ref = { assetClass: t.asset_class, symbol: t.symbol, side: "sell" };
          const { data: pos } = await sb
            .from("invest_positions")
            .select(exactSelect("invest_positions", "account_id,quantity"))
            .eq("user_id", userId)
            .eq("asset_class", t.asset_class)
            .eq("symbol", t.symbol)
            .gt("quantity", 0)
            .order("quantity", { ascending: false })
            .limit(1)
            .maybeSingle();
          if (pos) {
            const row = pos as unknown as Record<string, unknown>;
            ref = {
              ...ref,
              accountId: row.account_id,
              quantity: decCol(row, "quantity"),
            };
          }
        }
      }
      if (payload.limitPrice === undefined && ref.limitPrice !== undefined) {
        payload = { ...payload, limitPrice: ref.limitPrice };
      }
      const accountId = String(
        payload.accountId ?? ref.accountId ?? (await defaultAccount(sb, userId))?.id ?? "",
      );
      const symbol = String(payload.symbol ?? ref.symbol ?? "").toUpperCase();
      const side = kind === "exit_proposal" ? "sell" : String(payload.side ?? ref.side ?? "");
      const qty = String(payload.quantity ?? ref.quantity ?? "");
      if (!accountId || !symbol || !qty || (side !== "buy" && side !== "sell")) {
        return { ok: false, error: "incomplete_order" };
      }
      const { error } = await sb.from("invest_orders").insert({
        ...(opts?.opId ? { id: opts.opId } : {}),
        user_id: userId,
        account_id: accountId,
        asset_class: cls(payload.assetClass ?? ref.assetClass),
        symbol,
        side,
        quantity: qty,
        mode: "paper",
        status: "draft",
        order_type: payload.limitPrice ? "limit" : "market",
        limit_price: payload.limitPrice ? String(payload.limitPrice) : null,
        signal_id: null,
        dedupe_key: opts?.opId ? `suggestion-order:${opts.opId}` : null,
      });
      return idempotentWriteResult(error);
    }
    case "charter_clause":
      /* CHARTER.md §5 — a clause patches the holder's draft only: never
         a signed row, never the status, never a lint override. The §5
         verdict and the compare-and-swap live in _shared/charterClause —
         a card that reached the inbox any other way is still refused,
         and a moved draft shows the difference instead of overwriting. */
      return acceptCharterClause(sb, userId, payload, opts?.confirmChanged, opts?.confirmFlags);
    default:
      return { ok: true, applied: false };
  }
  return { ok: true, applied: false };
}

type StorageEntry = {
  id?: string | null;
  name?: string;
};

async function listStorageRecursive(
  sb: SupabaseClient,
  bucket: string,
  prefix: string,
  depth: number,
): Promise<{ keys?: string[]; error?: string }> {
  if (depth > 8) return { error: "storage_prefix_too_deep" };
  const keys: string[] = [];
  for (let offset = 0; offset < 100_000; offset += 1000) {
    const { data, error } = await sb.storage.from(bucket).list(prefix, {
      limit: 1000,
      offset,
      sortBy: { column: "name", order: "asc" },
    });
    if (error) return { error: "storage_list_failed" };
    const entries = (data ?? []) as StorageEntry[];
    for (const entry of entries) {
      const name = String(entry.name ?? "");
      if (!name || name === ".emptyFolderPlaceholder") continue;
      const path = `${prefix}/${name}`;
      if (entry.id == null) {
        const nested = await listStorageRecursive(sb, bucket, path, depth + 1);
        if (nested.error) return nested;
        keys.push(...(nested.keys ?? []));
      } else {
        keys.push(path);
      }
    }
    if (entries.length < 1000) break;
  }
  return { keys };
}

/* Exported for the Deno unit tests: storage is the one erasure effect SQL
   cannot roll back, so its prefix walk and failure reporting are exercised
   directly rather than being trusted as glue. */
export async function removeStoragePrefix(
  sb: SupabaseClient,
  bucket: string,
  prefix: string,
): Promise<{ ok: boolean; removed: number; error?: string }> {
  const listed = await listStorageRecursive(sb, bucket, prefix, 0);
  if (listed.error) return { ok: false, removed: 0, error: listed.error };
  const keys = listed.keys ?? [];
  for (let at = 0; at < keys.length; at += 500) {
    const { error } = await sb.storage.from(bucket).remove(keys.slice(at, at + 500));
    if (error) return { ok: false, removed: at, error: "storage_remove_failed" };
  }
  return { ok: true, removed: keys.length };
}

export async function finishErasureCleanup(
  sb: SupabaseClient,
  userId: string,
  prefix: string,
  attempts = 0,
  sweepUntil?: string,
  beforeRetire?: () => Promise<boolean>,
): Promise<{ ok: boolean; error?: string; retired?: boolean }> {
  const removed = await removeStoragePrefix(sb, "invest-chat", prefix);
  if (removed.ok) {
    const windowClosed = sweepUntil != null && Date.parse(sweepUntil) <= Date.now();
    if (windowClosed && beforeRetire != null && !(await beforeRetire())) {
      return { ok: false, error: "cleanup_operation_update_failed" };
    }
    const query = sb.from("invest_erasure_cleanups");
    const { error } = windowClosed
      ? await query.delete().eq("erased_user_id", userId)
      : await query.update({ last_error: null, updated_at: new Date().toISOString() })
        .eq("erased_user_id", userId);
    if (error) return { ok: false, error: "cleanup_receipt_update_failed" };
    return { ok: true, retired: windowClosed };
  }
  await sb
    .from("invest_erasure_cleanups")
    .update({
      attempts: attempts + 1,
      last_error: removed.error ?? "storage_remove_failed",
      updated_at: new Date().toISOString(),
    })
    .eq("erased_user_id", userId);
  return { ok: false, error: removed.error ?? "storage_remove_failed" };
}

export async function processErasureCleanups(sb: SupabaseClient): Promise<{
  pending: number;
  finished: number;
  failed: number;
}> {
  const { data: rows, error } = await sb
    .from("invest_erasure_cleanups")
    .select("erased_user_id,storage_prefix,attempts,sweep_until")
    .order("created_at", { ascending: true })
    .limit(100);
  if (error) return { pending: 0, finished: 0, failed: 1 };
  let finished = 0;
  let failed = 0;
  for (const row of rows ?? []) {
    const r = row as {
      erased_user_id?: string;
      storage_prefix?: string;
      attempts?: number;
      sweep_until?: string;
    };
    const done = await finishErasureCleanup(
      sb,
      String(r.erased_user_id),
      String(r.storage_prefix),
      Number(r.attempts ?? 0),
      r.sweep_until == null ? undefined : String(r.sweep_until),
      async () => await completeErasureOperations(sb, String(r.erased_user_id)),
    ).catch(() => ({ ok: false }));
    if (done.ok) finished++;
    else failed++;
  }
  return { pending: (rows ?? []).length, finished, failed };
}

const ERASURE_OPERATION_ID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;

function parseErasureOperationId(value: unknown): string | null {
  const id = typeof value === "string" ? value.trim() : "";
  return ERASURE_OPERATION_ID.test(id) ? id : null;
}

type ErasureOperation = {
  operation_id: string;
  erased_user_id: string;
  status: "account_deleted" | "complete";
};

async function readErasureOperation(
  sb: SupabaseClient,
  operationId: string,
): Promise<ErasureOperation | null> {
  const { data, error } = await sb
    .from("invest_erasure_operations")
    .select("operation_id,erased_user_id,status")
    .eq("operation_id", operationId)
    .maybeSingle();
  if (error) throw new Error(`erasure_operation_read:${error.message}`);
  return (data as ErasureOperation | null) ?? null;
}

async function completeErasureOperations(
  sb: SupabaseClient,
  userId: string,
  operationId?: string,
): Promise<boolean> {
  let query = sb
    .from("invest_erasure_operations")
    .update({ status: "complete", updated_at: new Date().toISOString() })
    .eq("erased_user_id", userId);
  if (operationId != null) query = query.eq("operation_id", operationId);
  const { error } = await query;
  return error == null;
}

async function finishTrackedErasureCleanup(
  sb: SupabaseClient,
  userId: string,
  prefix: string,
  operationId: string | null,
): Promise<{ ok: boolean; error?: string }> {
  const { data: cleanup, error: cleanupError } = await sb
    .from("invest_erasure_cleanups")
    .select("sweep_until")
    .eq("erased_user_id", userId)
    .maybeSingle();
  if (cleanupError) return { ok: false, error: "cleanup_receipt_read_failed" };
  const sweepUntil = (cleanup as { sweep_until?: string } | null)?.sweep_until;
  return await finishErasureCleanup(
    sb,
    userId,
    prefix,
    0,
    sweepUntil,
    operationId == null
      ? undefined
      : async () => await completeErasureOperations(sb, userId, operationId),
  );
}

function incompleteErasure(): Response {
  return json({
    error: "delete_incomplete",
    step: "storage",
    accountDeleted: true,
    recovery: "server_cleanup_scheduled",
  }, 502);
}

async function resumeErasure(sb: SupabaseClient, operation: ErasureOperation): Promise<Response> {
  const userId = operation.erased_user_id;
  const done = await finishTrackedErasureCleanup(
    sb,
    userId,
    `chat/${userId}`,
    operation.operation_id,
  );
  return done.ok ? json({ ok: true, replayed: true }) : incompleteErasure();
}

async function deleteAccount(
  sb: SupabaseClient,
  userId: string,
  email: string | null,
  operationId: string | null,
): Promise<Response> {
  const prefix = `chat/${userId}`;
  /* Storage is outside the SQL transaction. Remove the known bytes before
     the irreversible account delete, then sweep the deterministic user
     prefix again afterwards: that post-delete sweep catches an attachment
     uploaded by a concurrent device while the atomic purge was committing.
     The receipt then remains for a 48-hour token-tail window so the sweep
     can also remove an object written by a still-valid access token after
     this first successful pass. */
  const firstPass = await removeStoragePrefix(sb, "invest-chat", prefix);
  if (!firstPass.ok) return json({ error: "delete_failed", step: "storage" }, 502);

  const { data: erased, error: eraseError } = await sb.rpc("invest_erase_account", {
    p_user: userId,
    p_email: email?.toLowerCase() ?? null,
    p_operation_id: operationId,
  });
  if (eraseError) {
    console.error("invest account erasure failed", errorCode(eraseError, "unknown"));
    return json({ error: "delete_failed", step: "database" }, 500);
  }
  const eraseResult = (erased as { error?: string } | null)?.error;
  if (eraseResult) {
    if (eraseResult === "not_found") {
      /* A retry can arrive after the atomic delete committed but before its
         response did. The operation row is authoritative when this client
         supplied one; the storage receipt covers an older client. */
      if (operationId != null) {
        const operation = await readErasureOperation(sb, operationId);
        if (operation) return await resumeErasure(sb, operation);
      }
      const { data: receipt } = await sb
        .from("invest_erasure_cleanups")
        .select("erased_user_id")
        .eq("erased_user_id", userId)
        .maybeSingle();
      if (receipt) {
        const done = await finishTrackedErasureCleanup(sb, userId, prefix, operationId);
        return done.ok ? json({ ok: true, replayed: true }) : incompleteErasure();
      }
      return json({ ok: true, alreadyDeleted: true });
    }
    return json({ error: "delete_failed", step: eraseResult }, 500);
  }

  const secondPass = await finishTrackedErasureCleanup(sb, userId, prefix, operationId);
  if (!secondPass.ok) {
    /* The durable receipt committed with the account purge, and the sweep
       retries it. Never claim success while bytes may remain. */
    return incompleteErasure();
  }
  return json({ ok: true });
}

// ---------- shared headline sync (run-all, and Check now) ----------

/* The shared feed refreshes once per sweep, not per user — every holder
   reads the same invest_market_news. Universe: every held position and
   watch symbol across users (service role — this is the shared feed,
   not user data), plus scan-board themes as their own feeds. */
async function syncSharedNews(
  sb: SupabaseClient,
  grantedUserIds: string[],
  deadline = Infinity,
): Promise<{ feeds: number; stored: number; added: number; warnings: string[] }> {
  const warnings: string[] = [];
  let reached = 0;
  /* Granted holders only — an ungranted account must never steer the
     shared feed every holder reads. */
  const [{ data: positions }, { data: watch }, { data: scans }] = await Promise.all([
    sb.from("invest_positions").select("symbol,asset_class").in("user_id", grantedUserIds),
    sb.from("invest_watchlist").select("symbol,asset_class").in("user_id", grantedUserIds),
    sb.from("invest_scan_items").select("theme,symbols").in("user_id", grantedUserIds),
  ]);
  const targets = new Map<string, NewsTarget>();
  for (const p of positions ?? []) {
    const sym = String(p.symbol ?? "")
      .trim()
      .toUpperCase();
    // Holder-typed symbols steer shared Google News queries — grammar first.
    if (sym && TICKER.test(sym)) {
      targets.set(sym, {
        symbol: sym,
        assetClass: String(p.asset_class ?? "equity"),
        held: true,
      });
    }
  }
  for (const w of watch ?? []) {
    const sym = String(w.symbol ?? "")
      .trim()
      .toUpperCase();
    if (sym && TICKER.test(sym) && !targets.has(sym)) {
      targets.set(sym, {
        symbol: sym,
        assetClass: String(w.asset_class ?? "equity"),
      });
    }
  }
  /* Quote names beat tickers for headline matching — "Apple" finds the
     story "AAPL" never mentions by name. Read names only for symbols that
     can steer a feed; the shared market table itself is not the universe. */
  const names = new Map<string, string>();
  const targetSymbols = [...targets.keys()];
  for (let i = 0; i < targetSymbols.length; i += 100) {
    const { data: marks } = await sb
      .from("invest_market_snapshots")
      .select("symbol,quote_name")
      .in("symbol", targetSymbols.slice(i, i + 100));
    for (const m of marks ?? []) {
      const sym = String(m.symbol ?? "")
        .trim()
        .toUpperCase();
      const name = String(m.quote_name ?? "").trim();
      if (sym && name) names.set(sym, name);
    }
  }
  for (const target of targets.values()) {
    target.name = names.get(target.symbol);
  }

  const seen = new Set<string>();
  const rows: NewsRow[] = [];
  const push = (item: NewsRow, cap: number) => {
    const key = `${item.symbol}:${item.url}`;
    if (seen.has(key)) {
      /* A theme-fed copy of a story already filed adds its provenance to
         the row that won the dedupe rather than double-filing. */
      if (item.via_theme) {
        const won = rows.find((r) => r.symbol === item.symbol && r.url === item.url);
        if (won && !won.via_theme) won.via_theme = item.via_theme;
      }
      return;
    }
    if (rows.length >= cap) return;
    seen.add(key);
    rows.push(item);
  };

  // Symbol + general feeds — fetched first, then interleaved so an early
  // feed can't drain the shared budget on every run.
  const perFeed: NewsRow[][] = [];
  for (const q of newsQueries([...targets.values()])) {
    if (Date.now() > deadline) break;
    const xml = await fetchText(googleNewsUrl(q.query));
    if (xml) reached++;
    perFeed.push(xml ? parseRssItems(xml, { symbol: q.symbol, name: q.name }) : []);
    await pause(NEWS_STAGGER_MS);
  }
  const feedCount = perFeed.length;
  for (const item of interleaveNewsFeeds(perFeed)) {
    if (rows.length >= NEWS_MAX_ITEMS) break;
    push(item, NEWS_MAX_ITEMS);
  }

  // Scan-board themes drive their own feeds: rows tag by the item's
  // declared symbols (linkage) with via_theme provenance — never by a
  // text match the headline can't support. The query is built from the
  // closed theme list and symbols only: a holder's free-text note is
  // private and must never reach Google or the shared via_theme column.
  const themeFeeds: NewsRow[][] = [];
  for (const tq of newsThemeQueries(
    (scans ?? []).map((s) => {
      // Scan symbols are holder-typed too — only ticker-shaped ones query.
      const syms = (Array.isArray(s.symbols) ? s.symbols : [])
        .map((x) => String(x).trim().toUpperCase())
        .filter((x) => TICKER.test(x));
      return {
        query: `${String(s.theme ?? "")} ${syms.join(" ")}`.trim(),
        symbols: syms,
      };
    }),
  )) {
    if (Date.now() > deadline) break;
    const xml = await fetchText(googleNewsUrl(tq.query));
    if (xml) reached++;
    themeFeeds.push(
      xml
        ? parseRssItems(xml, {
            symbol: "",
            linked: tq.symbols,
            viaTheme: tq.query,
          })
        : [],
    );
    await pause(NEWS_STAGGER_MS);
  }
  const themeCap = NEWS_MAX_ITEMS + NEWS_MAX_THEME_ITEMS;
  for (const item of interleaveNewsFeeds(themeFeeds)) {
    if (rows.length >= themeCap) break;
    push(item, themeCap);
  }

  // Reaching no feed isn't the same as finding no news — say which.
  if (reached === 0) warnings.push("news_unavailable");

  let stored = 0;
  let added = 0;
  if (rows.length > 0) {
    // Duplicates are skipped, so the rows handed back are the new ones.
    const { data: inserted, error } = await sb
      .from("invest_market_news")
      .upsert(rows, { onConflict: "symbol,url", ignoreDuplicates: true })
      .select("id");
    if (error) warnings.push("news_write_failed");
    else {
      stored = rows.length;
      added = inserted?.length ?? 0;
    }
    // The card windows up to 30 days — older rows are dead storage.
    const cutoff = new Date(Date.now() - 30 * 86_400_000).toISOString();
    await sb.from("invest_market_news").delete().lt("published_at", cutoff);
    await sb.from("invest_market_news").delete().is("published_at", null).lt("created_at", cutoff);
  }
  return { feeds: feedCount + themeFeeds.length, stored, added, warnings };
}

/* Benchmarks: the book chart's XEQT/SPY pair plus the calls' one benchmark
   per sleeve. Shared rows, quoted once per sweep rather than once per holder. */
async function syncBenchmarks(sb: SupabaseClient): Promise<string[]> {
  const symbols = [...new Set(["XEQT.TO", "SPY", ...Object.values(CALL_BENCHMARKS)])];
  const existing = new Map<string, MarketSnapshot>();
  const { data } = await sb
    .from("invest_market_snapshots")
    .select("asset_class,symbol,price,as_of,source")
    .in("symbol", symbols)
    .eq("asset_class", "etf")
    .neq("source", "manual");
  for (const r of data ?? []) {
    existing.set(snapKey("etf", String(r.symbol)), {
      assetClass: "etf",
      symbol: String(r.symbol),
      price: String(r.price),
      asOf: String(r.as_of),
    } as MarketSnapshot);
  }
  const r = await syncMarks(
    sb,
    "benchmarks",
    symbols.map((symbol) => ({ symbol, assetClass: "etf" })),
    existing,
    false,
    "2y",
  );
  const warnings = [...r.warnings];
  const now = new Date();
  const { data: fresh } = await sb
    .from("invest_market_snapshots")
    .select("symbol,price")
    .in("symbol", symbols)
    .eq("asset_class", "etf")
    .neq("source", "manual");
  for (const row of fresh ?? []) {
    const symbol = String(row.symbol);
    const key = snapKey("etf", symbol);
    const rows = benchmarkRowsForSync(
      symbol,
      String(row.price),
      r.quotes.get(key)?.history,
      r.usable.has(key),
      now,
    );
    if (!rows.length) continue;
    const { error } = await sb.from("invest_benchmark_marks").upsert(rows, {
      onConflict: "symbol,mark_date",
    });
    if (error) warnings.push(`benchmark_write_failed:${symbol}`);
  }
  return warnings;
}

/* The full sweep: every granted holder under *their own* tier — external
   holders never see order-bearing suggestions, even from the cron path.
   Row existence = active grant; there is no status column. One user's
   failure lands as a failed run row, never stops the rest of the book. */
/* The response carries aggregate counts only — per-user results (ids,
   symbols, rule titles, raw errors) stay in each user's own run row, so a
   manual run-all never exposes one holder's book to another. */
/* First, so a slow sweep can't skip it. A failure waits for tomorrow's run. */
async function tidyInviteRequests(sb: SupabaseClient): Promise<void> {
  const { hashBefore, requestBefore } = inviteCutoffs(new Date());
  const table = () => sb.from("invest_invite_requests");
  const { error: hashError } = await table()
    .update({ ip_hash: null })
    .lt("created_at", hashBefore)
    .not("ip_hash", "is", null);
  const { error: rowError } = await table().delete().lt("created_at", requestBefore);
  const failed = hashError ?? rowError;
  if (failed) console.error("tidy invite requests", failed.message);
}

export function runAllWarningDetails(syncWarnings: string[], sweepWarnings: unknown): unknown[] {
  // Sync warnings carry the symbol after the colon; audit only the stable
  // warning code so a holding never becomes telemetry.
  return [
    ...syncWarnings.map((w) => ({ code: w.split(":")[0] })),
    ...(Array.isArray(sweepWarnings) ? sweepWarnings : []),
  ];
}

/** Ask Tally for the week's ideas, at most once a week. The idea model
    proposes review cards only; accepting them is still the holder's yes. */
async function maybeRequestIdeas(
  userId: string,
  internal: boolean,
  sb: SupabaseClient,
  details: Record<string, unknown>,
): Promise<void> {
  if (!internal) return;
  const since = new Date(Date.now() - 7 * 86_400_000).toISOString();
  const { data: recent } = await sb
    .from("agent_suggestions")
    .select("id")
    .eq("user_id", userId)
    .eq("kind", "idea")
    .gte("created_at", since)
    .limit(1);
  if (recent?.length) {
    details.ideasSkipped = "weekly_cadence";
    return;
  }
  const base = Deno.env.get("SUPABASE_URL");
  const key = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
  const secret = Deno.env.get("INVEST_SWEEP_SECRET");
  if (!base || !key || !secret) {
    details.ideasWarning = "ideas_not_configured";
    return;
  }
  try {
    const res = await fetch(`${base}/functions/v1/invest-ai`, {
      method: "POST",
      redirect: "error",
      headers: {
        "content-type": "application/json",
        authorization: `Bearer ${key}`,
        apikey: key,
        "x-invest-sweep": secret,
      },
      body: JSON.stringify({ action: "weekly-ideas", userId }),
      // Weekly generation can occupy most of the model budget; the ceiling
      // is a transport backstop, not generation policy.
      signal: AbortSignal.timeout(120_000),
    });
    details.ideasStatus = res.status;
    if (!res.ok) details.ideasWarning = "ideas_unavailable";
  } catch {
    details.ideasWarning = "ideas_unavailable";
  }
}

async function sweepAll(sb: SupabaseClient): Promise<{
  users: number;
  succeeded: number;
  failed: number;
  signals: number;
  drafts: number;
  news: { feeds: number; stored: number; warnings: number };
}> {
  /* Erasure receipts are time-sensitive privacy work. A storage outage must
     not wait for a member who can no longer sign in; every cron sweep first
     finishes whatever the delete request could not. */
  await processErasureCleanups(sb).catch((e) => {
    console.error("invest erasure cleanup sweep failed", errorCode(e, "unknown"));
  });
  await tidyInviteRequests(sb);
  const { data: users } = await sb.from("invest_access").select("user_id, role");
  /* listUsers pages — reading one page dropped every holder past the first
     thousand to the external tier. A failed page stops the walk; a missing
     or unconfirmed identity resolves external, the safe side. */
  const identities = new Map<string, { email: string | null; email_confirmed_at: string | null }>();
  const PER_PAGE = 1000;
  for (let page = 1; page <= 1000; page++) {
    const { data: auth, error } = await sb.auth.admin.listUsers({
      page,
      perPage: PER_PAGE,
    });
    if (error) break;
    const batch = auth?.users ?? [];
    for (const u of batch) {
      identities.set(u.id as string, {
        email: u.email ?? null,
        email_confirmed_at: u.email_confirmed_at ?? null,
      });
    }
    if (batch.length < PER_PAGE) break;
  }
  const benchmarkWarnings = await syncBenchmarks(sb).catch(() => ["benchmark_sync_failed"]);
  const expectationOutcomes = await expectationOutcomesPass(sb).catch(() => ({
    measured: 0,
    warnings: ["expectation_outcomes_failed"],
  }));
  benchmarkWarnings.push(...expectationOutcomes.warnings);
  const calibrationReport = await writeExpectationCalibrationReport(sb).catch(() => ({
    written: false,
    warnings: ["expectation_calibration_report_failed"],
  }));
  benchmarkWarnings.push(...calibrationReport.warnings);
  const totals = { users: 0, succeeded: 0, failed: 0, signals: 0, drafts: 0 };
  for (const u of users ?? []) {
    totals.users++;
    const internal = u.role === "admin" || isInternalDutivaAccount(identities.get(u.user_id));
    try {
      const sync = await syncForUser(sb, u.user_id);
      const sweep = await sweepUser(sb, u.user_id, internal, true);
      totals.succeeded++;
      totals.signals += Number(sweep.signalsWritten) || 0;
      totals.drafts += Number(sweep.draftsWritten) || 0;
      await auditRun(sb, u.user_id, {
        status: "ok",
        summary: `run-all: ${sweep.signalsWritten} signals, ${sweep.draftsWritten} drafts`,
        warningDetails: runAllWarningDetails(
          [...benchmarkWarnings, ...sync.warnings],
          sweep.warnings,
        ),
      });
    } catch (e) {
      console.error("run-all user sweep failed", e);
      totals.failed++;
      await auditRun(sb, u.user_id, {
        status: "failed",
        summary: "run-all failed",
        warningDetails: [{ code: "internal", detail: errorCode(e, "internal_error") }],
      });
    }
  }
  // Shared headline feed — once per sweep, after the user passes; a feed
  // outage degrades to warnings, never fails the run.
  const news = await syncSharedNews(
    sb,
    (users ?? []).map((u) => String(u.user_id)),
  ).catch((e) => {
    console.error("shared news sync failed", e);
    return {
      feeds: 0,
      stored: 0,
      added: 0,
      warnings: ["news_failed"],
    };
  });
  return {
    ...totals,
    news: {
      feeds: news.feeds,
      stored: news.stored,
      warnings: news.warnings.length,
    },
  };
}

// ---------- dispatch ----------

/* Constant-time secret check: both sides hash to fixed-length digests,
   so neither the length nor the first differing byte shows in timing.
   An unset secret never matches. */
async function secretMatches(given: string | null, expected: string | undefined) {
  if (!given || !expected) return false;
  const enc = new TextEncoder();
  const [a, b] = await Promise.all([
    crypto.subtle.digest("SHA-256", enc.encode(given)),
    crypto.subtle.digest("SHA-256", enc.encode(expected)),
  ]);
  const x = new Uint8Array(a);
  const y = new Uint8Array(b);
  let diff = 0;
  for (let i = 0; i < x.length; i++) diff |= x[i] ^ y[i];
  return diff === 0;
}

/** Hard outer transport bound for one deterministic-engine envelope.
    Legitimate bodies are ids, exact decimal text, dates, notes and small
    rule/symbol arrays; this is an edge-memory ceiling, not input policy. */
export const INVEST_BOT_REQUEST_LIMIT = 256 * 1024;

export interface InvestBotHandlerDeps {
  client?: ReturnType<typeof serviceClient>;
  sweepAll?: typeof sweepAll;
  waitUntil?: (promise: Promise<unknown>) => void;
  fetchQuote?: typeof fetchQuote;
}

export async function investBotHandler(
  req: Request,
  deps: InvestBotHandlerDeps = {},
): Promise<Response> {
  if (req.method === "OPTIONS") return corsPreflight();
  if (req.method !== "POST") return json({ error: "method_not_allowed" }, 405);
  const sb = deps.client ?? serviceClient();
  const body = await readJsonObjectAtMost(req, INVEST_BOT_REQUEST_LIMIT);
  if (body === null) return json({ error: "request_too_large" }, 413);
  const action = String(body.action ?? "");

  // Cron entry: run-all with the sweep secret, no user context.
  if (
    action === "run-all" &&
    (await secretMatches(req.headers.get("x-invest-sweep"), Deno.env.get("INVEST_SWEEP_SECRET")))
  ) {
    const work = (deps.sweepAll ?? sweepAll)(sb);
    const edge = (
      globalThis as {
        EdgeRuntime?: { waitUntil?: (p: Promise<unknown>) => void };
      }
    ).EdgeRuntime;
    const waitUntil = deps.waitUntil ?? edge?.waitUntil?.bind(edge);
    if (waitUntil) {
      /* A cron dispatch is authorized or rejected synchronously, then the
         minutes-long sweep runs behind the response. Without this the cron
         cannot tell "accepted" apart from a connection that is merely hanging
         on the full sweep. Per-user outcomes still land in invest_bot_runs. */
      waitUntil(
        work.catch((e) => {
          console.error("invest sweep failed", e instanceof Error ? e.message : String(e));
        }),
      );
      return json({ ok: true, queued: true }, 202);
    }
    return json({
      ok: true,
      ...((await work) as object),
    });
  }

  const me = await caller(req, sb);
  if (action === "delete-account" && body.operationId !== undefined) {
    const operationId = parseErasureOperationId(body.operationId);
    if (operationId == null) return json({ error: "invalid_operation_id" }, 400);
    const operation = await readErasureOperation(sb, operationId);
    if (operation) {
      /* The random operation id is the retry credential: after auth deletion
         the member's token may no longer resolve, but this row proves the
         atomic commit happened. It permits only finishing that erasure. */
      if (me && me.id !== operation.erased_user_id) return json({ error: "forbidden" }, 403);
      if (operation.status === "complete") return json({ ok: true, replayed: true });
      return await resumeErasure(sb, operation);
    }
    if (!me) return json({ error: "unauthorized" }, 401);
  }
  if (!me) return json({ error: "unauthorized" }, 401);
  const access = await requireAccess(sb, me.id);
  if (!access.ok) return json({ error: access.error }, access.status);
  const internal = access.role === "admin" || isInternalDutivaAccount(me);

  try {
    switch (action) {
      case "sync": {
        /* Manual scans pass force — a user-clicked refresh inside the TTL
           window should actually re-quote, not re-mark identical prices. */
        const r = await syncForUser(sb, me.id, body.force === true);
        /* Check now also looks for headlines, inside the same one-per-minute
           window. A news failure never costs the holder their prices. */
        if (body.force !== true || body.news !== true || r.warnings.includes("sync_throttled")) {
          return json({ ok: true, ...r });
        }
        const news = await syncSharedNews(sb, [me.id], Date.now() + NEWS_CLICK_BUDGET_MS).catch(
          () => ({ added: 0, warnings: ["news_unavailable"] }),
        );
        return json({
          ok: true,
          ...r,
          newsAdded: news.added,
          warnings: [...r.warnings, ...news.warnings],
        });
      }
      case "run": {
        const r = await sweepUser(sb, me.id, internal);
        await auditRun(sb, me.id, {
          status: "ok",
          summary: `run: ${r.signalsWritten} signals, ${r.draftsWritten} drafts, ${r.suggestionsWritten} suggestions`,
          warningDetails: r.warnings,
        });
        return json({ ok: true, ...r });
      }
      case "run-all": {
        // Admin only — an @dutiva.ca client grant is not an operator.
        if (access.role !== "admin") return json({ error: "not_admin" }, 403);
        return json({ ok: true, ...(await sweepAll(sb)) });
      }
      case "test-scan": {
        // Dry-run one strategy's rules against the live book — writes nothing.
        const symbols = Array.isArray(body.symbols) ? body.symbols.map(String) : [];
        if (symbols.length > TEST_SCAN_MAX_SYMBOLS) {
          return json({ error: "too_many_symbols", max: TEST_SCAN_MAX_SYMBOLS }, 400);
        }
        const book = await loadBook(sb, me.id, symbols);
        const probe = {
          id: "test",
          userId: me.id,
          name: "test-scan",
          description: "",
          rules: body.rules ?? [],
          enabled: true,
          cadence: "manual",
          scope: { symbols, watchlist: false },
          notify: { inApp: true },
          multiMatch: "each",
          template: "",
          lastEvaluatedAt: null,
          createdAt: new Date().toISOString(),
        } as InvestStrategy;
        const plan = planRun({
          strategy: probe,
          positions: book.positions,
          watchSymbols: book.watchSymbols as never,
          snapshots: book.snapshots,
          accounts: book.accounts,
          fxRates: book.fxRates,
          baseCurrency: baseCurrency(book.accounts),
          suppressedSignalKeys: new Set(),
          openDraftKeys: new Set(),
          now: new Date(),
        });
        return json({
          ok: true,
          hits: plan.signals.length,
          drafts: plan.drafts.length,
          warnings: plan.warnings,
          // Per-rule health — "does my rule fire", not just a total.
          byRule: ((body.rules ?? []) as StrategyRule[]).map((r, i) => ({
            title: r.title || `rule ${i + 1}`,
            hits: plan.ruleHits[ruleIdent(r)] ?? 0,
          })),
        });
      }
      case "execute-order":
        return await executeOrder(sb, me.id, body, deps.fetchQuote);
      case "import-fill": {
        // A fill against a draft order reuses the same settlement path.
        const orderId = String(body.orderId ?? "");
        const { data: ord } = await sb
          .from("invest_orders")
          .select("status")
          .eq("id", orderId)
          .eq("user_id", me.id)
          .maybeSingle();
        if (!ord) return json({ error: "order_not_found" }, 404);
        let filledAt: string | undefined;
        if (body.filledAt != null) {
          const d = new Date(String(body.filledAt));
          if (isNaN(d.getTime())) return json({ error: "bad_filled_at" }, 400);
          if (d.getTime() > Date.now()) {
            return json({ error: "bad_filled_at" }, 400);
          }
          filledAt = d.toISOString();
        }
        return await executeOrder(
          sb,
          me.id,
          {
            orderId,
            fillPrice: body.price,
            quantity: body.quantity,
            filledAt,
            imported: true,
          },
          deps.fetchQuote,
        );
      }
      case "record-cash":
        return await recordCash(sb, me.id, body);
      case "record-dividend": {
        /* A dividend pays on a position the account holds (or held — the
           row outlives a full sale, and payment lands after the ex-date). */
        const symbol = String(body.symbol ?? "").trim().toUpperCase();
        let divQ = sb
          .from("invest_positions")
          .select("id")
          .eq("user_id", me.id)
          .eq("account_id", String(body.accountId ?? ""))
          .eq("symbol", symbol);
        if (body.assetClass !== undefined) {
          divQ = divQ.eq("asset_class", String(body.assetClass));
        }
        const { data: held } = await divQ.limit(1);
        if (!held?.length) return json({ error: "position_not_found" }, 404);
        /* The dividend key is always the entry's semantic key, even when
           an older client sends a fresh random one on each attempt: the
           server cannot tell that random key's retry from a deliberate
           second entry. The recording day is part of the key, so next
           quarter's identical dividend is another operation. */
        const opId = await semanticOpId("invest-dividend", [
          String(body.accountId ?? ""),
          symbol,
          String(body.assetClass ?? ""),
          String(body.amount ?? ""),
          String(body.note ?? ""),
        ]);
        return await recordCash(sb, me.id, {
          ...body,
          opId,
          kind: "dividend",
          note: body.note ?? `dividend:${symbol}`,
        });
      }
      case "record-split": {
        const splitSymbol = String(body.symbol ?? "").trim().toUpperCase();
        const ratioText = positiveMemberDecimalText(String(body.ratio ?? ""));
        if (ratioText === null) return json({ error: "invalid_ratio" }, 400);
        const opId = body.opId === undefined
          ? await semanticOpId("invest-split", [
            String(body.accountId ?? ""),
            String(body.assetClass ?? ""),
            splitSymbol,
            ratioText,
          ])
          : parseOpId(body.opId);
        if (!opId) return json({ error: "invalid_op_id" }, 400);
        /* The database transaction owns the row lock, ratio validation,
           fixed-decimal split arithmetic, operation key and position write.
           The edge only translates the member action and stable refusal;
           direct table writes are never the ledger boundary. */
        const { data: splitRows, error: splitErr } = await sb.rpc("invest_apply_split", {
          p_user: me.id,
          p_account: String(body.accountId ?? ""),
          p_asset_class: body.assetClass === undefined ? null : String(body.assetClass),
          p_symbol: splitSymbol,
          p_ratio: ratioText,
          p_op: opId,
        });
        if (splitErr) {
          const msg = splitErr.message ?? "";
          const known = [
            "invalid_ratio",
            "invalid_op_id",
            "invalid_symbol",
            "position_not_found",
            "account_not_found",
            "invalid_settlement",
          ].find((code) => msg.includes(code));
          if (known === "position_not_found" || known === "account_not_found") {
            return json({ error: known }, 404);
          }
          if (known) return json({ error: known }, 400);
          return json({ error: "write_failed" }, 500);
        }
        const splitRow = (splitRows as Record<string, unknown>[] | null)?.[0];
        if (!splitRow) return json({ error: "write_failed" }, 500);
        return json({
          ok: true,
          quantity: String(splitRow.split_quantity ?? ""),
          avgCost: String(splitRow.split_avg_cost ?? ""),
          ...(splitRow.replayed === true ? { replayed: true } : {}),
        });
      }
      case "accept-suggestion":
        return await acceptSuggestion(sb, me.id, body, internal);
      case "answer-check":
        return await answerCheck(sb, me.id, body);
      case "save-checks":
        return await saveChecks(sb, me.id, body);
      case "sign-charter": {
        // Human-invoked only — the model never signs (Charter §5).
        return await signCharter(sb, me.id, body, await charterInputs(sb, me.id));
      }
      case "answer-decision":
        return await answerDecision(sb, me.id, body);
      case "confirm-charter":
        return await confirmCharter(sb, me.id, body);
      case "withdraw-charter":
        return await withdrawCharter(sb, me.id, body);
      case "delete-account":
        return await deleteAccount(sb, me.id, me.email, parseErasureOperationId(body.operationId));
      default:
        return json({ error: "unknown_action" }, 400);
    }
  } catch (e) {
    /* Run rows are member-readable. Keep only a stable code there; the
       raw exception stays in operator logs because it can carry schema or
       environment detail. */
    console.error("invest-bot action failed", { action, error: e });
    await auditRun(sb, me.id, {
      status: "failed",
      summary: `${action} failed`,
      warningDetails: [{ code: "internal", detail: errorCode(e, "internal_error") }],
    });
    return json({ error: "internal" }, 500);
  }
}
