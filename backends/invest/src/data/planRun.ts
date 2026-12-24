/**
 * planRun — pure strategy evaluation (ENGINE.md §The sweep, pass 2).
 * Cadence gating happens in the caller; this matches an enabled strategy's
 * rules against snapshots inside its scope and returns the plan — signals,
 * order drafts, warnings — without writing anything.
 */
import { convert, decAdd, decCmp, decDiv, decMul, decRound, type FxRates } from "./fx.ts";
import { snapshotStale } from "./freshness.ts";
import {
  compareOp,
  isBookMetric,
  observeMetric,
  positionMark,
  ruleIdent,
  ruleScore,
  type MetricContext,
} from "./rules.ts";
import { findSnapshot } from "./types.ts";
import type {
  AssetClass,
  InvestAccount,
  InvestPosition,
  InvestStrategy,
  MarketSnapshot,
  OrderSide,
  SignalKind,
  StrategyRule,
  WarningDetail,
} from "./types.ts";

export interface PlannedSignal {
  kind: SignalKind;
  symbol: string | null;
  assetClass: AssetClass | null;
  ruleIdent: string;
  ruleTitle: string;
  observed: string;
  score: number;
  dedupeKey: string;
  inFeed: boolean;
  evalDetail: {
    ruleIdent: string;
    title: string;
    metric: string;
    op: string;
    value: number | string;
    value2?: number | string;
    observed: string;
    symbol: string | null;
  };
}

export interface PlannedDraft {
  accountId: string;
  symbol: string;
  assetClass: AssetClass;
  side: OrderSide;
  quantity: string;
  requestedPrice: string | null;
  ruleIdent: string;
  dedupeKey: string;
}

export interface RunPlan {
  symbolsScanned: string[];
  ruleHits: Record<string, number>;
  signals: PlannedSignal[];
  drafts: PlannedDraft[];
  warnings: WarningDetail[];
}

export interface RunInput {
  strategy: InvestStrategy;
  positions: InvestPosition[];
  watchSymbols: Map<string, AssetClass>;
  snapshots: Map<string, MarketSnapshot>;
  accounts: InvestAccount[];
  fxRates: FxRates;
  baseCurrency: string;
  /** Signal dedupe slots still held (new/acknowledged or in re-arm window). */
  suppressedSignalKeys: Set<string>;
  /** Open (draft/queued) order dedupe slots, including same-run plans. */
  openDraftKeys: Set<string>;
  now: Date;
}

export function signalDedupeKey(
  strategyId: string,
  symbol: string | null,
  kind: SignalKind,
  rule: StrategyRule,
): string {
  return `${strategyId}:${symbol ?? ""}:${kind}:${ruleIdent(rule)}`;
}

export function draftDedupeKey(strategyId: string, symbol: string, rule: StrategyRule): string {
  return `${strategyId}:${symbol}:${ruleIdent(rule)}`;
}

/** scope resolves to symbols[] ∪ (held ∪ watched when watchlist). */
export function resolveScope(input: RunInput): string[] {
  /* Scope symbols normalize to the canonical uppercase every other symbol
     source (positions, watchlist, snapshots) is keyed by — a lowercase
     "aapl" in scope must hit the AAPL mark, not miss it. */
  const out = new Set<string>(input.strategy.scope.symbols.map((s) => s.toUpperCase()));
  if (input.strategy.scope.watchlist) {
    for (const p of input.positions) out.add(p.symbol);
    for (const s of input.watchSymbols.keys()) out.add(s);
  }
  return [...out];
}

/**
 * One symbol's holding across every active account, as a single position:
 * quantities sum, avg cost is the quantity-weighted mean. Mixed holding
 * currencies restate cost in base; a cost that can't convert leaves avgCost
 * "0" so unrealized gain reads unobservable instead of wrong.
 */
export function aggregatePosition(
  held: InvestPosition[],
  baseCurrency: string,
  fx: FxRates,
): InvestPosition | null {
  if (held.length === 0) return null;
  if (held.length === 1) return held[0];
  const ccys = new Set(held.map((p) => p.currency));
  const currency = ccys.size === 1 ? held[0].currency : baseCurrency;
  let qty = "0";
  let cost: string | null = "0";
  for (const p of held) {
    qty = decAdd(qty, p.quantity);
    const legCost = convert(decMul(p.quantity, p.avgCost), p.currency, currency, fx);
    cost = cost === null || legCost === null ? null : decAdd(cost, legCost);
  }
  const avgCost = cost === null || decCmp(qty, "0") <= 0 ? "0" : decDiv(cost, qty);
  return {
    ...held[0],
    id: held.map((p) => p.id).join("+"),
    quantity: qty,
    avgCost,
    currency,
    lastPrice: held.find((p) => p.lastPrice !== null)?.lastPrice ?? null,
  };
}

function aggregateCash(accounts: InvestAccount[], base: string, fx: FxRates): string | null {
  let total = "0";
  for (const a of accounts) {
    if (a.status !== "active") continue;
    const converted = convert(a.cashBalance, a.baseCurrency, base, fx);
    if (converted === null) return null;
    total = decAdd(total, converted);
  }
  return total;
}

export function planRun(input: RunInput): RunPlan {
  const { strategy, positions, watchSymbols, snapshots, accounts, fxRates, baseCurrency, now } =
    input;
  const plan: RunPlan = {
    symbolsScanned: [],
    ruleHits: {},
    signals: [],
    drafts: [],
    warnings: [],
  };
  if (!strategy.enabled || strategy.rules.length === 0) return plan;

  const symbols = resolveScope(input);
  plan.symbolsScanned = symbols;

  const bookCash = aggregateCash(accounts, baseCurrency, fxRates);
  if (bookCash === null) {
    // A cash leg that can't convert leaves the whole book unobservable —
    // warn, don't silently mark it as zero.
    plan.warnings.push({ code: "fx_missing", detail: "cash" });
  }
  const paperAccount = accounts.find((a) => a.kind === "paper" && a.status === "active") ?? null;
  const watchSet = new Map(watchSymbols);
  const inactiveAccounts = new Set(accounts.filter((a) => a.status !== "active").map((a) => a.id));

  // Marked book value = Σ position marks (base) + aggregate cash. A failed
  // leg nulls the total — weight_pct rules then can't observe, never guess.
  let markedBook: string | null = bookCash;
  const warnedFx = new Set<string>();
  for (const p of positions) {
    if (inactiveAccounts.has(p.accountId)) continue;
    const snap = findSnapshot(snapshots, p.symbol, p.assetClass);
    const { mark, source } = positionMark(p, snap);
    const leg = convert(
      decMul(p.quantity, mark),
      markCurrency(p, snap, source),
      baseCurrency,
      fxRates,
    );
    if (leg === null) {
      markedBook = null;
      if (!warnedFx.has(p.symbol)) {
        warnedFx.add(p.symbol);
        plan.warnings.push({ code: "fx_missing", symbol: p.symbol });
      }
    } else if (markedBook !== null) {
      markedBook = decAdd(markedBook, leg);
    }
  }

  /* A scope symbol is the instrument the holder holds or watches — its
     class picks the snapshot, so an equity "ETH" never reads crypto ETH's
     mark. Only an unheld, unwatched scope symbol takes any class's row. */
  const activeHeld = positions.filter((p) => !inactiveAccounts.has(p.accountId));
  const classOf = (symbol: string): AssetClass | null =>
    activeHeld.find((p) => p.symbol === symbol)?.assetClass ?? watchSet.get(symbol) ?? null;
  const heldAs = (symbol: string, assetClass: AssetClass | null) =>
    activeHeld.filter(
      (p) => p.symbol === symbol && (assetClass === null || p.assetClass === assetClass),
    );

  // Freshness warnings per in-scope symbol — a stale/missing snapshot drops to
  // the mirrored lastPrice (no_snapshot); nothing priced at all is no_mark.
  for (const symbol of symbols) {
    const snap = findSnapshot(snapshots, symbol, classOf(symbol));
    const stale =
      snap !== null && snapshotStale(snap.asOf, snap.assetClass, snap.source, now, snap.symbol);
    if (snap && !stale) continue;
    const pos = heldAs(symbol, classOf(symbol))[0];
    // lastPrice or avgCost can still mark the book — the feed gap is
    // no_snapshot; nothing to price with at all (watch-only symbol) is no_mark.
    const priced =
      pos !== undefined && (decCmp(pos.lastPrice ?? "0", "0") > 0 || decCmp(pos.avgCost, "0") > 0);
    plan.warnings.push({
      code: priced ? "no_snapshot" : "no_mark",
      symbol,
    });
  }

  const fireSignal = (
    rule: StrategyRule,
    symbol: string | null,
    assetClass: AssetClass | null,
    observed: string,
  ) => {
    const sev = rule.type === "signal" ? rule.severity : "alert";
    /* Severity is the stored signal kind: an insight feeds Today's
       overnight list; an alert stays in triage. Mapping insight to
       "screen" meant no sweep ever wrote the kind the overnight list
       reads. */
    const kind: SignalKind = sev === "alert" ? "alert" : "insight";
    const key = signalDedupeKey(strategy.id, symbol, kind, rule);
    plan.ruleHits[ruleIdent(rule)] = (plan.ruleHits[ruleIdent(rule)] ?? 0) + 1;
    if (input.suppressedSignalKeys.has(key)) return;
    plan.signals.push({
      kind,
      symbol,
      assetClass,
      ruleIdent: ruleIdent(rule),
      ruleTitle: rule.title,
      observed,
      score: ruleScore(observed, rule.op, rule.value, rule.value2),
      dedupeKey: key,
      inFeed: strategy.notify.inApp,
      evalDetail: {
        ruleIdent: ruleIdent(rule),
        title: rule.title,
        metric: rule.metric,
        op: rule.op,
        value: rule.value,
        value2: rule.value2,
        observed,
        symbol,
      },
    });
  };

  const proposeDraft = (
    rule: StrategyRule & { type: "order_proposal" },
    symbol: string,
    assetClass: AssetClass,
    observed: string,
    ctx: MetricContext,
  ) => {
    plan.ruleHits[ruleIdent(rule)] = (plan.ruleHits[ruleIdent(rule)] ?? 0) + 1;
    if (!paperAccount) {
      plan.warnings.push({ code: "no_paper_account", symbol });
      return;
    }
    // The draft files on the paper account — sells and position-relative
    // sizing read that account's holding, never another account's.
    const pos =
      positions.find(
        (p) =>
          p.symbol === symbol && p.assetClass === assetClass && p.accountId === paperAccount.id,
      ) ?? null;
    let qty: string | null = null;
    let clamped = false;
    if (!Number.isFinite(rule.qty)) {
      plan.warnings.push({ code: "qty_unresolvable", symbol });
      return;
    }
    if (rule.side === "sell" && (!pos || decCmp(pos.quantity, "0") <= 0)) {
      plan.warnings.push({ code: "sell_nothing_held", symbol });
      return;
    }
    switch (rule.qtyUnit) {
      case "shares":
        qty = String(rule.qty);
        break;
      case "percent_of_position": {
        if (!pos || decCmp(pos.quantity, "0") <= 0) {
          plan.warnings.push({ code: "qty_unresolvable", symbol });
          return;
        }
        qty = decRound(decDiv(decMul(pos.quantity, String(rule.qty)), "100"), 8);
        break;
      }
      case "currency": {
        const snap = ctx.snapshot;
        if (!snap) {
          plan.warnings.push({ code: "qty_unresolvable", symbol });
          return;
        }
        const quoteCcy = snapCurrency(pos, snap);
        const priceBase =
          quoteCcy === null ? null : convert(snap.price, quoteCcy, baseCurrency, fxRates);
        if (priceBase === null || decCmp(priceBase, "0") <= 0) {
          if (priceBase === null && !warnedFx.has(symbol)) {
            warnedFx.add(symbol);
            plan.warnings.push({ code: "fx_missing", symbol });
          }
          plan.warnings.push({ code: "qty_unresolvable", symbol });
          return;
        }
        qty = decRound(decDiv(String(rule.qty), priceBase), 8);
        break;
      }
    }
    if (qty === null || decCmp(qty, "0") <= 0) {
      plan.warnings.push({ code: "qty_unresolvable", symbol });
      return;
    }
    if (rule.side === "sell" && pos && decCmp(qty, pos.quantity) > 0) {
      qty = pos.quantity;
      clamped = true;
    }
    if (clamped) plan.warnings.push({ code: "qty_clamped", symbol });
    const key = draftDedupeKey(strategy.id, symbol, rule);
    if (input.openDraftKeys.has(key)) return;
    input.openDraftKeys.add(key); // dedupe same-run plans
    plan.drafts.push({
      accountId: paperAccount.id,
      symbol,
      assetClass,
      side: rule.side,
      quantity: qty,
      requestedPrice: ctx.snapshot?.price ?? null,
      ruleIdent: ruleIdent(rule),
      dedupeKey: key,
    });
    void observed;
  };

  // Book-level rules evaluate once per strategy evaluation.
  for (const rule of strategy.rules) {
    if (!isBookMetric(rule.metric)) continue;
    if (rule.type === "order_proposal") {
      plan.warnings.push({ code: "book_metric_proposal", detail: rule.title });
      continue;
    }
    const ctx: MetricContext = {
      snapshot: null,
      position: null,
      markedBookValue: markedBook,
      bookCash,
      baseCurrency,
      fxRates,
    };
    const observed = observeMetric(rule, ctx);
    if (observed === null) continue;
    if (compareOp(observed, rule.op, rule.value, rule.value2)) {
      fireSignal(rule, null, null, observed);
    }
  }

  // Symbol-level rules across the resolved scope.
  for (const symbol of symbols) {
    const known = classOf(symbol);
    const snap = findSnapshot(snapshots, symbol, known);
    const fresh =
      snap !== null && !snapshotStale(snap.asOf, snap.assetClass, snap.source, now, snap.symbol);
    if (!fresh) continue; // a dead feed can't trigger a rule
    const assetClass: AssetClass = known ?? snap.assetClass;
    // Weight/value/gain read the whole holding, not whichever account sorts first.
    const pos = aggregatePosition(heldAs(symbol, assetClass), baseCurrency, fxRates);
    for (const rule of strategy.rules) {
      if (isBookMetric(rule.metric)) continue;
      const ctx: MetricContext = {
        snapshot: snap,
        position: pos,
        markedBookValue: markedBook,
        bookCash,
        baseCurrency,
        fxRates,
      };
      const observed = observeMetric(rule, ctx);
      if (observed === null) continue;
      if (!compareOp(observed, rule.op, rule.value, rule.value2)) continue;
      if (rule.type === "order_proposal") {
        proposeDraft(rule, symbol, assetClass, observed, ctx);
      } else {
        fireSignal(rule, symbol, assetClass, observed);
      }
    }
  }

  return plan;
}

/* The snapshot price is in the feed's quote currency — that is what it
   converts from. The position's currency was preferred before, so a USD
   quote on a CAD-held coin was read as CAD and buys oversized ~37%. */
function snapCurrency(pos: InvestPosition | null, snap: MarketSnapshot): string | null {
  const quote = snap.fundamentals?.currency;
  if (typeof quote === "string" && quote) return quote;
  return pos?.currency ?? null;
}

/** A snapshot mark quotes in the feed's currency, not the position's own. */
function markCurrency(
  p: InvestPosition,
  snap: MarketSnapshot | null,
  source: "snapshot" | "last_price" | "avg_cost",
): string {
  if (source === "snapshot") {
    const ccy = snap?.fundamentals?.currency;
    if (typeof ccy === "string" && ccy) return ccy;
  }
  return p.currency;
}
