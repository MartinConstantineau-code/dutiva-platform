/**
 * Rule model and metric semantics — one line each, no inventing (ENGINE.md §Rule model).
 * All *_pct metrics read in percent points: 5.2 means 5.2%.
 */
import { convert, decCmp, decDiv, decMul, decSub, type FxRates } from "./fx.ts";
import type { AssetClass, InvestPosition, MarketSnapshot, StrategyRule } from "./types.ts";

/** Stable identity — minted `id`, title only as the pre-minted fallback. */
export function ruleIdent(rule: StrategyRule): string {
  return rule.id ?? rule.title;
}

/** Stable signature for rule_tune dedupe: metric+op+value(+value2). */
export function ruleSig(rule: StrategyRule): string {
  const parts = [rule.metric, rule.op, String(rule.value)];
  if (rule.op === "between") parts.push(String(rule.value2 ?? ""));
  return parts.join(":");
}

/** 'between' is inclusive and order-agnostic (bounds normalize to min/max). */
export function compareOp(
  observed: number | string,
  op: "lt" | "gt" | "between",
  value: number | string,
  value2?: number | string,
): boolean {
  try {
    switch (op) {
      case "lt":
        return decCmp(observed, value) < 0;
      case "gt":
        return decCmp(observed, value) > 0;
      case "between": {
        const second = value2 ?? value;
        const lo = decCmp(value, second) <= 0 ? value : second;
        const hi = decCmp(value, second) <= 0 ? second : value;
        return decCmp(observed, lo) >= 0 && decCmp(observed, hi) <= 0;
      }
    }
  } catch {
    /* Malformed persisted criteria are unobservable, never a verdict. */
    return false;
  }
}

/** Feed ranking score: 50 + distance×50, capped at 100. */
export function ruleScore(
  observed: number | string,
  op: "lt" | "gt" | "between",
  value: number | string,
  value2?: number | string,
): number {
  void value2;
  const observedNum = Number(observed);
  const valueNum = Number(value);
  if (!Number.isFinite(observedNum) || !Number.isFinite(valueNum)) return 50;
  let distance: number;
  if (op === "between") {
    distance = 0; // fired inside the band — nothing "past" a threshold
  } else {
    const denom = Math.max(Math.abs(valueNum), 1);
    distance = Math.min(Math.abs(observedNum - valueNum) / denom, 1);
  }
  return Math.min(100, 50 + distance * 50);
}

/** Metrics that evaluate against the book, not a symbol. */
export const BOOK_METRICS = new Set(["cash_above"]);

export function isBookMetric(metric: string): boolean {
  return BOOK_METRICS.has(metric);
}

export interface MetricContext {
  snapshot: MarketSnapshot | null;
  position: InvestPosition | null;
  /** Marked book value in base currency (positions + cash). */
  markedBookValue: string | null;
  /** Aggregate cashBalance across active accounts, in base currency. */
  bookCash: string | null;
  baseCurrency: string;
  fxRates: FxRates;
}

function pctChange(numerator: string, denominator: string): string | null {
  try {
    if (decCmp(denominator, "0") === 0) return null;
    return decMul(decDiv(numerator, denominator), "100");
  } catch {
    return null;
  }
}

/**
 * The position's effective mark: snapshot → lastPrice → avgCost chain.
 * `marked` is the price actually used for book valuation after the fallback.
 */
export function positionMark(
  position: InvestPosition,
  snapshot: MarketSnapshot | null,
): { mark: string; source: "snapshot" | "last_price" | "avg_cost" } {
  if (snapshot) return { mark: snapshot.price, source: "snapshot" };
  if (position.lastPrice && decCmp(position.lastPrice, "0") > 0) {
    return { mark: position.lastPrice, source: "last_price" };
  }
  return { mark: position.avgCost, source: "avg_cost" };
}

/** A snapshot mark quotes in the feed's currency, not the position's own. */
export function markCurrency(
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

/**
 * Observed value for one metric against one context, in percent points or
 * native units. Returns null when the metric cannot be observed (no mark, no
 * rate, no position) — a null observed never fires a rule.
 */
export function observeMetric(rule: StrategyRule, ctx: MetricContext): string | null {
  const { snapshot, position, fxRates, baseCurrency } = ctx;
  switch (rule.metric) {
    case "day_change_pct": {
      if (!snapshot?.prevClose) return null;
      return pctChange(decSub(snapshot.price, snapshot.prevClose), snapshot.prevClose);
    }
    case "vs_ma50": {
      if (!snapshot?.ma50) return null;
      return pctChange(decSub(snapshot.price, snapshot.ma50), snapshot.ma50);
    }
    case "price": {
      // deliberately NOT FX-converted — "SHOP above 150" means 150 of the
      // quoting currency.
      return snapshot ? snapshot.price : null;
    }
    case "value_floor": {
      if (!position) return null;
      const { mark, source } = positionMark(position, snapshot);
      const value = decMul(position.quantity, mark);
      const converted = convert(
        value,
        markCurrency(position, snapshot, source),
        baseCurrency,
        fxRates,
      );
      return converted;
    }
    case "weight_pct": {
      if (!position || !ctx.markedBookValue || decCmp(ctx.markedBookValue, "0") <= 0) {
        return null;
      }
      // Same currency markBook values the book in — a USD feed mark on a
      // CAD-held coin converts from USD, or the weight disagrees with the
      // book it is divided by.
      const { mark, source } = positionMark(position, snapshot);
      const value = convert(
        decMul(position.quantity, mark),
        markCurrency(position, snapshot, source),
        baseCurrency,
        fxRates,
      );
      if (value === null) return null;
      return decMul(decDiv(value, ctx.markedBookValue), "100");
    }
    case "unrealized_gain_pct": {
      if (!position) return null;
      if (decCmp(position.avgCost, "0") <= 0) return null;
      const { mark, source } = positionMark(position, snapshot);
      // both legs converted to base — an unconvertible leg is null, not a
      // cross-currency diff. The mark speaks the feed's currency, the cost
      // the position's.
      const lastBase = convert(
        mark,
        markCurrency(position, snapshot, source),
        baseCurrency,
        fxRates,
      );
      const costBase = convert(position.avgCost, position.currency, baseCurrency, fxRates);
      if (lastBase === null || costBase === null) return null;
      return pctChange(decSub(lastBase, costBase), costBase);
    }
    case "cash_above": {
      return ctx.bookCash;
    }
    default:
      /* A metric outside the closed set (model-emitted garbage) is
         silence, not evidence — unobservable, never 'observed'. */
      return null;
  }
}

export function assetClassOfSymbol(
  positions: InvestPosition[],
  watchSymbols: Map<string, AssetClass>,
  symbol: string,
): AssetClass {
  const held = positions.find((p) => p.symbol === symbol);
  if (held) return held.assetClass;
  return watchSymbols.get(symbol) ?? "equity";
}
