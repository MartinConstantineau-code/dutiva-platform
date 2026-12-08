/**
 * market.ts — quote fetchers for the sync pass. Fetches are best-effort:
 * a failed feed becomes a warning on the run, never a silent stale mark.
 */
import { fromScaled, SCALE, toScaled } from "../../../src/data/fx.ts";
import type { AssetClass } from "../../../src/data/types.ts";

export interface Quote {
  symbol: string;
  price: string;
  currency: string;
  fetchedAt: string;
  /** Display name when the feed supplies one — drives headline matching. */
  name?: string;
  /** Previous session close from the quote itself, independent of the
      chart — present even when the technicals fetch failed, so the row
      never pairs a fresh price with an old prev_close. */
  prevClose?: string;
  /** Daily-series technicals when the feed supplies a chart — absent when
      only a spot price was fetched. */
  stats?: DailyStats;
}

/* Technicals derived from a year of daily closes — the snapshot columns the
   draft context and the day_change_pct / vs_ma50 / rsi metrics read. Without
   them the model invents the setup and those metrics can never evaluate. */
export interface DailyStats {
  prevClose: string | null;
  ma50: string | null;
  ma200: string | null;
  rsi14: number | null;
  return7d: number | null;
  return30d: number | null;
  /** Annualized stdev of the last 30 daily returns, in percent. */
  vol30d: number | null;
  week52High: string | null;
  week52Low: string | null;
  closes30d: number[];
}

const round = (n: number, dp: number): number => {
  const f = 10 ** dp;
  return Math.round(n * f) / f;
};

const mean = (xs: number[]): number => xs.reduce((a, b) => a + b, 0) / xs.length;

/**
 * Price-level rounding that keeps `sig` significant figures and never fewer
 * than 4 decimals — a fixed 4dp stored a sub-cent coin's closes as "0".
 */
export function roundPrice(n: number, sig = 8): number {
  if (!Number.isFinite(n) || n === 0) return n;
  const magnitude = Math.floor(Math.log10(Math.abs(n)));
  const dp = Math.min(SCALE, Math.max(4, sig - 1 - magnitude));
  return Number(n.toFixed(dp));
}

/** roundPrice as a plain decimal string — String(1.2e-7) is "1.2e-7". */
export function priceString(n: number, sig = 8): string {
  return fromScaled(toScaled(roundPrice(n, sig)));
}

/** Wilder-smoothed RSI over the close series. */
export function rsi(closes: number[], period = 14): number | null {
  if (closes.length < period + 1) return null;
  let avgG = 0;
  let avgL = 0;
  for (let i = 1; i <= period; i++) {
    const d = closes[i] - closes[i - 1];
    if (d >= 0) avgG += d;
    else avgL -= d;
  }
  avgG /= period;
  avgL /= period;
  for (let i = period + 1; i < closes.length; i++) {
    const d = closes[i] - closes[i - 1];
    avgG = (avgG * (period - 1) + Math.max(d, 0)) / period;
    avgL = (avgL * (period - 1) + Math.max(-d, 0)) / period;
  }
  if (avgL === 0) return avgG === 0 ? 50 : 100;
  return round(100 - 100 / (1 + avgG / avgL), 1);
}

function pctReturn(closes: number[], days: number): number | null {
  if (closes.length < days + 1) return null;
  const past = closes[closes.length - 1 - days];
  if (!past) return null;
  return round(((closes[closes.length - 1] - past) / past) * 100, 2);
}

/** Annualized % volatility of the last `n` daily returns. */
export function annualizedVol(closes: number[], n = 30): number | null {
  if (closes.length < n + 1) return null;
  const tail = closes.slice(-(n + 1));
  const rets = tail.slice(1).map((c, i) => c / tail[i] - 1);
  const m = mean(rets);
  const variance = rets.reduce((a, r) => a + (r - m) ** 2, 0) / (rets.length - 1);
  return round(Math.sqrt(variance * 252) * 100, 1);
}

export function dailyStats(closes: number[]): DailyStats {
  const n = closes.length;
  return {
    prevClose: n >= 2 ? priceString(closes[n - 2]) : null,
    ma50: n >= 50 ? priceString(mean(closes.slice(-50))) : null,
    ma200: n >= 200 ? priceString(mean(closes.slice(-200))) : null,
    rsi14: rsi(closes),
    return7d: pctReturn(closes, 7),
    return30d: pctReturn(closes, 30),
    vol30d: annualizedVol(closes),
    week52High: n ? priceString(Math.max(...closes)) : null,
    week52Low: n ? priceString(Math.min(...closes)) : null,
    closes30d: closes.slice(-30).map((c) => roundPrice(c)),
  };
}

const COINGECKO_IDS: Record<string, string> = {
  BTC: "bitcoin",
  ETH: "ethereum",
  SOL: "solana",
};

async function yahooQuote(symbol: string): Promise<Quote | null> {
  /* range=1y: the same meta fields as the 1d call plus the daily close
     series every technical column is derived from — one fetch fills the
     whole snapshot row. */
  const url = `https://query1.finance.yahoo.com/v8/finance/chart/${encodeURIComponent(symbol)}?interval=1d&range=1y`;
  const res = await fetch(url, {
    headers: { "user-agent": "dutiva-invest/1.0" },
    signal: AbortSignal.timeout(15_000),
  });
  if (!res.ok) return null;
  return quoteFromChart(symbol, await res.json());
}

const finitePositive = (v: unknown): v is number =>
  typeof v === "number" && Number.isFinite(v) && v > 0;

/** Yahoo chart JSON → Quote; null when there is no usable price. */
export function quoteFromChart(symbol: string, j: unknown): Quote | null {
  const result = (j as { chart?: { result?: Record<string, unknown>[] } })?.chart?.result?.[0];
  const meta = result?.meta as Record<string, unknown> | undefined;
  const price = meta?.regularMarketPrice;
  if (!meta || typeof price !== "number" || !Number.isFinite(price)) return null;
  /* The series can carry null bars (holidays/halts) — drop them; the last
     bar is today's partial session, so prevClose is the bar before it. */
  const indicators = result?.indicators as { quote?: { close?: (number | null)[] }[] } | undefined;
  const closes = (indicators?.quote?.[0]?.close ?? []).filter(
    (c): c is number => typeof c === "number" && Number.isFinite(c) && c > 0,
  );
  const stats = closes.length ? dailyStats(closes) : undefined;
  /* The quote's own previous close beats the series guess — before the
     open there is no partial bar, and closes[n-2] is two sessions back.
     chartPreviousClose is skipped: on range=1y it is the close before
     the window, a year old. */
  const metaPrev = [meta.previousClose, meta.regularMarketPreviousClose].find(finitePositive);
  const prevClose =
    metaPrev !== undefined ? priceString(metaPrev) : (stats?.prevClose ?? undefined);
  if (stats && prevClose !== undefined) stats.prevClose = prevClose;
  const str = (v: unknown) => (typeof v === "string" && v ? v : undefined);
  return {
    symbol,
    price: String(price),
    currency: str(meta.currency) ?? "USD",
    /* The quote's own market time, not the fetch time — a halted or
       delisted ticker keeps returning its last price, and stamping that
       "now" hid it from every staleness check. */
    fetchedAt: quoteTime(meta.regularMarketTime),
    name: str(meta.shortName) ?? str(meta.longName) ?? str(meta.displayName),
    prevClose,
    stats,
  };
}

async function coingeckoQuote(symbol: string): Promise<Quote | null> {
  const id = COINGECKO_IDS[symbol.toUpperCase()];
  if (!id) return null;
  const url = `https://api.coingecko.com/api/v3/simple/price?ids=${id}&vs_currencies=usd&include_last_updated_at=true&include_24hr_change=true`;
  const res = await fetch(url);
  if (!res.ok) return null;
  const j = await res.json();
  const price = j?.[id]?.usd;
  if (typeof price !== "number") return null;
  // 24/7 tape has no session close — the 24h-ago price stands in for it.
  const change = j?.[id]?.usd_24h_change;
  const prev =
    typeof change === "number" && Number.isFinite(change) && change > -100
      ? price / (1 + change / 100)
      : null;
  return {
    symbol,
    price: String(price),
    currency: "USD",
    fetchedAt: quoteTime(j?.[id]?.last_updated_at),
    name: id,
    prevClose: prev !== null && prev > 0 ? priceString(prev) : undefined,
  };
}

/** A provider's unix-seconds timestamp as ISO; fetch time only when absent. */
export function quoteTime(unixSeconds: unknown, now: Date = new Date()): string {
  if (typeof unixSeconds === "number" && Number.isFinite(unixSeconds) && unixSeconds > 0) {
    const t = new Date(unixSeconds * 1000);
    if (t.getTime() <= now.getTime() + 60_000) return t.toISOString();
  }
  return now.toISOString();
}

/** One fetch path per asset class; returns null on any failure. */
export async function fetchQuote(symbol: string, assetClass: AssetClass): Promise<Quote | null> {
  try {
    if (assetClass === "crypto") {
      const cg = await coingeckoQuote(symbol);
      /* CoinGecko stays the price authority but supplies no series — borrow
         Yahoo's chart for the technicals (BTC-USD etc. chart the same spot). */
      if (cg) {
        const chart = await yahooQuote(`${symbol}-USD`).catch(() => null);
        cg.stats = chart?.stats;
        // One source per row: the chart's daily close when it came back,
        // else CoinGecko's 24h-ago price.
        cg.prevClose = chart?.stats?.prevClose ?? cg.prevClose;
        return cg;
      }
      /* The fallback charts SYMBOL-USD but the quote belongs to the held
         symbol — returned as "DOGE-USD" it never matched the DOGE position
         and the coin stayed unpriced forever. */
      const yq = await yahooQuote(`${symbol}-USD`);
      return yq ? { ...yq, symbol } : null;
    }
    return await yahooQuote(symbol);
  } catch {
    return null;
  }
}

/** Freshness gate — skip a fetch when the mark is younger than ttlMs. */
export function markFresh(fetchedAt: string | null | undefined, now: Date, ttlMs: number): boolean {
  if (!fetchedAt) return false;
  return now.getTime() - new Date(fetchedAt).getTime() < ttlMs;
}
