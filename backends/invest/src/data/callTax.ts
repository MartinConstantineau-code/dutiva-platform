/**
 * Tax context for a non-registered sell call. This is an estimate from the
 * book's average costs, not a tax calculation or advice: fill-level gains,
 * acquisition-date FX and a holder's other transactions are outside the
 * inputs available here.
 */
import type { CallPosition } from "./calls.ts";

export interface CallTaxEstimate {
  /** Units the sell draft would use. */
  quantity: number;
  /** Estimated capital gain (positive) or loss (negative), in the book's base currency. */
  estimatedGainBase: number | null;
  baseCurrency: string;
  /** The same estimate in the listing currency when cost and price are comparable there. */
  estimatedGainListing: number | null;
  listingCurrency: string;
  /** The 61-day superficial-loss window around the sale date, shown only for a loss. */
  superficialLossWindow: { start: string; end: string } | null;
}

const round = (n: number, places = 2) => {
  const scale = 10 ** places;
  return Math.round((n + Number.EPSILON) * scale) / scale;
};

export function estimateCallTax(args: {
  held: boolean;
  accountType: string | null;
  sellQuantity: number | null;
  position: CallPosition | null;
  listingCurrency: string;
  price: number | null;
  priceBase: number | null;
  baseCurrency: string;
  now: Date;
}): CallTaxEstimate | null {
  const { held, accountType, sellQuantity, position, listingCurrency, price, priceBase, now } =
    args;
  if (!held || accountType !== "nonreg" || !sellQuantity || !position) return null;
  const quantity = sellQuantity;
  const costListing =
    position.accountAvgCostListing ??
    (position.currency === listingCurrency ? position.accountAvgCost : null) ??
    position.avgCostListing ??
    (position.currency === listingCurrency ? position.avgCost : null);
  const gainListing =
    price !== null && costListing !== null ? round((price - costListing) * quantity, 2) : null;
  const costBasePerUnit =
    position.accountCostBase != null && position.accountQuantity
      ? position.accountCostBase / position.accountQuantity
      : position.costBase !== null && position.quantity > 0
        ? position.costBase / position.quantity
        : null;
  const gainBase =
    priceBase !== null && costBasePerUnit !== null
      ? round((priceBase - costBasePerUnit) * quantity, 2)
      : null;
  const loss = (gainBase ?? gainListing ?? 0) < 0;
  const dayMs = 86_400_000;
  return {
    quantity,
    estimatedGainBase: gainBase,
    baseCurrency: args.baseCurrency,
    estimatedGainListing: gainListing,
    listingCurrency,
    superficialLossWindow: loss
      ? {
          start: new Date(now.getTime() - 30 * dayMs).toISOString().slice(0, 10),
          end: new Date(now.getTime() + 30 * dayMs).toISOString().slice(0, 10),
        }
      : null,
  };
}
