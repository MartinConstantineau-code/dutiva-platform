/**
 * Tax context for a non-registered sell call. This is an estimate from the
 * book's average costs, not a tax calculation or advice: fill-level gains,
 * acquisition-date FX and a holder's other transactions are outside the
 * inputs available here.
 */
import type { CallPosition } from "./calls.ts";
import { decCmp, decDiv, decMul, decRound, decSub } from "./fx.ts";

export interface CallTaxEstimate {
  /** Units the sell draft would use. */
  quantity: string;
  /** Estimated capital gain (positive) or loss (negative), in the book's base currency. */
  estimatedGainBase: string | null;
  baseCurrency: string;
  /** The same estimate in the listing currency when cost and price are comparable there. */
  estimatedGainListing: string | null;
  listingCurrency: string;
  /** The 61-day superficial-loss window around the sale date, shown only for a loss. */
  superficialLossWindow: { start: string; end: string } | null;
}

export function estimateCallTax(args: {
  held: boolean;
  accountType: string | null;
  sellQuantity: string | null;
  position: CallPosition | null;
  listingCurrency: string;
  price: string | null;
  priceBase: string | null;
  baseCurrency: string;
  now: Date;
}): CallTaxEstimate | null {
  const { held, accountType, sellQuantity, position, listingCurrency, price, priceBase, now } =
    args;
  if (
    !held || accountType !== "nonreg" || !sellQuantity || decCmp(sellQuantity, "0") <= 0 ||
    !position
  ) return null;
  const quantity = sellQuantity;
  const costListing =
    position.accountAvgCostListing ??
    (position.currency === listingCurrency ? position.accountAvgCost : null) ??
    position.avgCostListing ??
    (position.currency === listingCurrency ? position.avgCost : null);
  const gainListing =
    price !== null && costListing !== null
      ? decRound(decMul(decSub(price, costListing), quantity), 2)
      : null;
  const costBasePerUnit =
    position.accountCostBase != null &&
      position.accountQuantity &&
      decCmp(position.accountQuantity, "0") > 0
      ? decDiv(position.accountCostBase, position.accountQuantity)
      : position.costBase !== null && decCmp(position.quantity, "0") > 0
        ? decDiv(position.costBase, position.quantity)
        : null;
  const gainBase =
    priceBase !== null && costBasePerUnit !== null
      ? decRound(decMul(decSub(priceBase, costBasePerUnit), quantity), 2)
      : null;
  const loss = decCmp(gainBase ?? gainListing ?? "0", "0") < 0;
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
