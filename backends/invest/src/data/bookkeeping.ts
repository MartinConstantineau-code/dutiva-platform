/**
 * Bookkeeping — marks, cash-event pairs, split/fill math, recurring advance.
 * Money math is fixed-precision through the one FX path (fx.ts).
 */
import { fxRateStale } from "./freshness.ts";
import {
  convert,
  decAdd,
  decCmp,
  decDiv,
  decMul,
  decRound,
  decSub,
  fxRateAsOf,
  positiveMemberDecimalText,
  type FxRates,
} from "./fx.ts";
import { markCurrency, positionMark } from "./rules.ts";
import { findSnapshot } from "./types.ts";
import type {
  InvestAccount,
  InvestPosition,
  MarketSnapshot,
  RecurringContribution,
  WarningDetail,
} from "./types.ts";

export interface MarkedPosition {
  position: InvestPosition;
  /** Raw mark in its own currency (a crypto feed quotes USD, not CAD). */
  mark: string;
  markCcy: string;
  /** Mark restated in the position's currency — null when FX is missing. */
  markPos: string | null;
  /** Mark in the book's base currency — null when FX is missing. */
  markBase: string | null;
  /** Avg cost in the book's base currency — null when FX is missing. */
  costUnit: string | null;
  /** Total cost (quantity × avg cost) in base — null when FX is missing. */
  costBase: string | null;
  markSource: "snapshot" | "last_price" | "avg_cost";
  valueBase: string | null; // null when no FX rate
  weightPct: string | null;
  unrealizedGainPct: string | null;
}

export interface BookMark {
  baseCurrency: string;
  cashTotal: string | null;
  positionsValue: string | null;
  totalValue: string | null; // positions + cash — the whole book
  positions: MarkedPosition[];
  warnings: WarningDetail[];
}

/**
 * Mark the book: snapshot → lastPrice → avgCost per position, plus cash.
 * A stored FX rate past fxRateStale still converts, with an `fx_stale`
 * warning per currency (detail "FROM:BASE") — never a quiet days-old rate.
 */
export function markBook(
  positions: InvestPosition[],
  accounts: InvestAccount[],
  snapshots: Map<string, MarketSnapshot>,
  fxRates: FxRates,
  baseCurrency: string,
  now: Date = new Date(),
): BookMark {
  const warnings: WarningDetail[] = [];
  const staleChecked = new Set<string>();
  const checkFxAge = (ccy: string) => {
    if (ccy === baseCurrency || staleChecked.has(ccy)) return;
    staleChecked.add(ccy);
    const asOf = fxRateAsOf(ccy, baseCurrency, fxRates);
    if (asOf !== null && fxRateStale(asOf, now)) {
      warnings.push({ code: "fx_stale", detail: `${ccy}:${baseCurrency}` });
    }
  };
  let cashTotal: string | null = "0";
  for (const a of accounts) {
    if (a.status !== "active") continue;
    checkFxAge(a.baseCurrency);
    const leg = convert(a.cashBalance, a.baseCurrency, baseCurrency, fxRates);
    if (leg === null) {
      cashTotal = null;
      warnings.push({ code: "fx_missing", detail: `cash:${a.baseCurrency}` });
    } else if (cashTotal !== null) {
      cashTotal = decAdd(cashTotal, leg);
    }
  }

  const inactiveAccounts = new Set(accounts.filter((a) => a.status !== "active").map((a) => a.id));

  const marked: MarkedPosition[] = [];
  let positionsValue: string | null = "0";
  for (const p of positions) {
    if (inactiveAccounts.has(p.accountId)) continue;
    const snap = findSnapshot(snapshots, p.symbol, p.assetClass);
    const { mark, source } = positionMark(p, snap);
    if (!snap) {
      warnings.push({
        code: source === "avg_cost" && !p.lastPrice ? "no_mark" : "no_snapshot",
        symbol: p.symbol,
      });
    }
    const markCcy = markCurrency(p, snap, source);
    checkFxAge(markCcy);
    checkFxAge(p.currency);
    const markPos = markCcy === p.currency ? mark : convert(mark, markCcy, p.currency, fxRates);
    const markBase =
      markCcy === baseCurrency ? mark : convert(mark, markCcy, baseCurrency, fxRates);
    const valueBase = convert(decMul(p.quantity, mark), markCcy, baseCurrency, fxRates);
    const costUnit =
      p.currency === baseCurrency
        ? p.avgCost
        : convert(p.avgCost, p.currency, baseCurrency, fxRates);
    const costBase = convert(decMul(p.quantity, p.avgCost), p.currency, baseCurrency, fxRates);
    if (valueBase === null) {
      positionsValue = null;
      warnings.push({ code: "fx_missing", symbol: p.symbol });
    } else if (positionsValue !== null) {
      positionsValue = decAdd(positionsValue, valueBase);
    }
    const unrealizedGainPct =
      valueBase !== null && costBase !== null && decCmp(costBase, "0") > 0
        ? decMul(decDiv(decSub(valueBase, costBase), costBase), "100")
        : null;
    marked.push({
      position: p,
      mark,
      markCcy,
      markPos,
      markBase,
      costUnit,
      costBase,
      markSource: source,
      valueBase,
      weightPct: null,
      unrealizedGainPct,
    });
  }

  const totalValue =
    positionsValue !== null && cashTotal !== null ? decAdd(positionsValue, cashTotal) : null;
  for (const m of marked) {
    m.weightPct =
      m.valueBase !== null && totalValue !== null && decCmp(totalValue, "0") > 0
        ? decMul(decDiv(m.valueBase, totalValue), "100")
        : null;
  }
  return {
    baseCurrency,
    cashTotal,
    positionsValue,
    totalValue,
    positions: marked,
    warnings,
  };
}

export { markCurrency };

/** Cash event + balance pair. Overdrafts are rejected, not clamped. */
export function applyCashEvent(
  account: Pick<InvestAccount, "cashBalance">,
  kind: "deposit" | "withdrawal" | "dividend",
  amount: string,
): { ok: true; balanceAfter: string } | { ok: false; error: string } {
  if (decCmp(amount, "0") <= 0) return { ok: false, error: "amount_nonpositive" };
  if (kind === "withdrawal") {
    const after = decSub(account.cashBalance, amount);
    if (decCmp(after, "0") < 0) return { ok: false, error: "overdraft" };
    return { ok: true, balanceAfter: after };
  }
  return { ok: true, balanceAfter: decAdd(account.cashBalance, amount) };
}

/**
 * Settlement plan for a fill: buys debit, sells credit, notional converted
 * to the account's base currency through the one FX path. Validation only —
 * no writes — so the caller can reject before persisting anything.
 */
export function planFillSettlement(
  side: "buy" | "sell",
  quantity: string,
  price: string,
  quoteCcy: string,
  baseCcy: string,
  cashBalance: string,
  fxRates: FxRates,
):
  | { ok: true; kind: "deposit" | "withdrawal"; amount: string }
  | { ok: false; error: string; detail: string } {
  const quantityText = positiveMemberDecimalText(quantity);
  if (quantityText === null) {
    return { ok: false, error: "invalid_quantity", detail: quantity };
  }
  const priceText = positiveMemberDecimalText(price);
  if (priceText === null) {
    return { ok: false, error: "invalid_price", detail: price };
  }
  const notional = decMul(quantityText, priceText);
  const settle = convert(notional, quoteCcy, baseCcy, fxRates);
  if (settle === null) {
    return { ok: false, error: "fx_unavailable", detail: `${quoteCcy}:${baseCcy}` };
  }
  if (side === "buy") {
    const check = applyCashEvent({ cashBalance }, "withdrawal", settle);
    if (!check.ok) {
      return { ok: false, error: check.error, detail: settle };
    }
    return { ok: true, kind: "withdrawal", amount: settle };
  }
  return { ok: true, kind: "deposit", amount: settle };
}

/** Split: quantity × ratio, avgCost ÷ ratio. */
export function applySplit(
  position: Pick<InvestPosition, "quantity" | "avgCost">,
  ratio: string,
): { ok: true; quantity: string; avgCost: string } | { ok: false; error: string } {
  /* A split ratio is a positive decimal ("2" for 2-for-1, "0.1" for a
     1-for-10 reverse split) inside the same member-input boundary as a
     quantity or price. Zero wiped the position; negatives inverted quantity
     and cost, and over-precision must never throw past the refusal layer. */
  const ratioText = positiveMemberDecimalText(ratio);
  if (ratioText === null) {
    return { ok: false, error: "invalid_ratio" };
  }
  return {
    ok: true,
    quantity: decMul(position.quantity, ratioText),
    avgCost: decDiv(position.avgCost, ratioText),
  };
}

/**
 * Apply one fill to a position. Buys update weighted avg cost; sells reduce
 * quantity at unchanged avg cost and return realized P&L (uses avgCostAtFill
 * so realized P&L survives later mutation). Selling more than is held — or
 * with nothing held — is rejected, never negative inventory; so is a
 * quantity ≤ 0 or a negative price.
 */
export function applyFill(
  position: Pick<InvestPosition, "quantity" | "avgCost"> | null,
  side: "buy" | "sell",
  qty: string,
  price: string,
):
  | {
      ok: true;
      quantity: string;
      avgCost: string;
      realizedPnl: string | null;
      avgCostAtFill: string;
    }
  | { ok: false; error: string } {
  // Only the fixed positive decimal contract may reach ledger math. Raw
  // localized text belongs to the core/client conversion layer; here it is
  // invalid, never reinterpreted.
  const qtyText = positiveMemberDecimalText(qty);
  if (qtyText === null) {
    return { ok: false, error: "invalid_quantity" };
  }
  const priceText = positiveMemberDecimalText(price);
  if (priceText === null) return { ok: false, error: "invalid_price" };
  const prevQty = position?.quantity ?? "0";
  const prevCost = position?.avgCost ?? priceText;
  if (side === "buy") {
    const newQty = decAdd(prevQty, qtyText);
    const newCost =
      decCmp(newQty, "0") === 0
        ? "0"
        : decDiv(decAdd(decMul(prevQty, prevCost), decMul(qtyText, priceText)), newQty);
    return {
      ok: true,
      quantity: newQty,
      avgCost: newCost,
      realizedPnl: null,
      avgCostAtFill: prevCost,
    };
  }
  if (position === null) return { ok: false, error: "sell_nothing_held" };
  if (decCmp(qtyText, prevQty) > 0) return { ok: false, error: "oversell" };
  const newQty = decSub(prevQty, qtyText);
  const realized = decMul(decSub(priceText, prevCost), qtyText);
  return {
    ok: true,
    quantity: newQty,
    avgCost: prevCost,
    realizedPnl: decRound(realized, 8),
    avgCostAtFill: prevCost,
  };
}

/** VWAP across a fill set — the completing fill's executedPrice. */
export function fillsVwap(fills: { quantity: string; price: string }[]): string {
  let qty = "0";
  let notional = "0";
  for (const f of fills) {
    qty = decAdd(qty, f.quantity);
    notional = decAdd(notional, decMul(f.quantity, f.price));
  }
  return decCmp(qty, "0") === 0 ? "0" : decDiv(notional, qty);
}

/** Calendar date (YYYY-MM-DD) of `now` in the book's zone — schedules are date-only. */
export function torontoDate(now: Date): string {
  return new Intl.DateTimeFormat("en-CA", {
    timeZone: "America/Toronto",
    year: "numeric",
    month: "2-digit",
    day: "2-digit",
  }).format(now);
}

/**
 * Advance a recurring contribution's nextRunOn past today. Due compares
 * calendar dates in America/Toronto — a UTC-midnight compare posted the
 * evening before.
 *
 * Monthly keeps the anchor day, clamped to the month's last day (Jan 31 →
 * Feb 28 → Mar 31 within one advance). The schedule row stores no anchor,
 * so across calls it is `anchorDay` when the caller knows it, else the day
 * of the current nextRunOn: a 31st schedule that lands on Feb 28 continues
 * on the 28th. Preserving the day keeps 28th–30th schedules intact; a true
 * month-end schedule needs the anchor passed in.
 */
export function advanceRecurring(
  rec: Pick<RecurringContribution, "cadence" | "nextRunOn">,
  now: Date,
  anchorDay?: number,
): { nextRunOn: string; due: boolean } {
  const today = torontoDate(now);
  const start = rec.nextRunOn.slice(0, 10);
  const due = start <= today;
  // Not yet due: the schedule stands as stored.
  if (!due) return { nextRunOn: start, due };
  const [y0, m0, d0] = start.split("-").map(Number);
  const anchor = anchorDay !== undefined && anchorDay >= 1 && anchorDay <= 31 ? anchorDay : d0;
  let next = new Date(Date.UTC(y0, m0 - 1, d0));
  const iso = (d: Date) => d.toISOString().slice(0, 10);
  do {
    if (rec.cadence === "weekly") {
      next = new Date(next.getTime() + 7 * 24 * 60 * 60 * 1000);
    } else {
      const year = next.getUTCFullYear();
      const month = next.getUTCMonth() + 1;
      const last = new Date(Date.UTC(year, month + 1, 0)).getUTCDate();
      next = new Date(Date.UTC(year, month, Math.min(anchor, last)));
    }
  } while (iso(next) <= today);
  return { nextRunOn: iso(next), due };
}
