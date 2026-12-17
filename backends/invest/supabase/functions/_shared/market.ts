/**
 * market.ts — quote fetchers for the sync pass. Fetches are best-effort:
 * a failed feed becomes a warning on the run, never a silent stale mark.
 */
import { fromScaled, SCALE, toScaled } from "../../../src/data/fx.ts";
import {
  classifyBusinessShape,
  combinedExpectationsSource,
  type EquityExpectations,
  mergeEquityExpectations,
  parseYahooAnalysisHtml,
  parseYahooBusinessProfileJson,
  parseYahooKeyStatisticsHtml,
  parseYahooQuoteSummaryJson,
} from "../../../src/data/expectations.ts";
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
  /** Dated daily closes from the same chart, oldest first. Benchmark marks
      need the dates; `stats.closes30d` deliberately stays only the tail the
      draft context reads. */
  history?: DailyClose[];
}

export interface DailyClose {
  date: string;
  close: number;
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

const addDay = (isoDate: string): string =>
  new Date(Date.parse(`${isoDate}T00:00:00Z`) + 86_400_000).toISOString().slice(0, 10);

/* Benchmark history uses sweep-date semantics: the row for a morning is
   the newest close before that morning, so weekends and holidays carry the
   prior session forward. Today's row is not backfilled here — the sweep
   writes the live quote itself. */
export function benchmarkBackfillRows(
  symbol: string,
  history: DailyClose[] | undefined,
  today = new Date(),
): { symbol: string; mark_date: string; close: string }[] {
  const byDate = new Map<string, number>();
  for (const h of history ?? []) {
    if (/^\d{4}-\d{2}-\d{2}$/.test(h.date) && Number.isFinite(h.close) && h.close > 0) {
      byDate.set(h.date, h.close);
    }
  }
  const days = [...byDate.keys()].sort();
  if (!days.length) return [];
  const todayIso = today.toISOString().slice(0, 10);
  const rows: { symbol: string; mark_date: string; close: string }[] = [];
  let latest = -1;
  for (let day = addDay(days[0]); day < todayIso; day = addDay(day)) {
    while (latest + 1 < days.length && days[latest + 1] < day) latest++;
    if (latest >= 0) {
      rows.push({ symbol, mark_date: day, close: priceString(byDate.get(days[latest])!) });
    }
  }
  return rows;
}

/* The current close joins the backfill only when this sync verified the
   mark: fresh enough to keep, or successfully rewritten. Without that gate
   a failed feed would falsify today's history with whatever stale price was
   already stored. */
export function benchmarkRowsForSync(
  symbol: string,
  currentClose: string,
  history: DailyClose[] | undefined,
  verified: boolean,
  today = new Date(),
): { symbol: string; mark_date: string; close: string }[] {
  if (!verified) return [];
  return [
    ...benchmarkBackfillRows(symbol, history, today),
    { symbol, mark_date: today.toISOString().slice(0, 10), close: currentClose },
  ];
}

const COINGECKO_IDS: Record<string, string> = {
  BTC: "bitcoin",
  ETH: "ethereum",
  SOL: "solana",
};

export type YahooRange = "1y" | "2y";

async function yahooQuote(symbol: string, range: YahooRange = "1y"): Promise<Quote | null> {
  /* range=1y: the same meta fields as the 1d call plus the daily close
     series every technical column is derived from — one fetch fills the
     whole snapshot row. Benchmarks may ask for 2y so the 400-day book
     window has endpoint coverage; the technicals below still use only the
     newest 252 sessions. */
  const url = `https://query1.finance.yahoo.com/v8/finance/chart/${encodeURIComponent(symbol)}?interval=1d&range=${range}`;
  const res = await fetch(url, {
    headers: { "user-agent": "dutiva-invest/1.0" },
    signal: AbortSignal.timeout(15_000),
  });
  if (!res.ok) return null;
  return quoteFromChart(symbol, await res.json());
}

interface YahooSession {
  cookie: string;
  crumb: string;
}

const YAHOO_SESSION_TTL_MS = 30 * 60 * 1000;
const YAHOO_SESSION_FAILURE_TTL_MS = 60 * 1000;
let yahooSessionCache: { at: number; session: YahooSession | null } | null = null;

/* Yahoo's public quote-summary endpoint requires a cookie+crumb pair. The
   pair is cached only inside this edge isolate and never persisted. */
async function yahooSession(): Promise<YahooSession | null> {
  const now = Date.now();
  if (yahooSessionCache) {
    const ttl = yahooSessionCache.session ? YAHOO_SESSION_TTL_MS : YAHOO_SESSION_FAILURE_TTL_MS;
    if (now - yahooSessionCache.at < ttl) return yahooSessionCache.session;
  }
  let session: YahooSession | null = null;
  try {
    const home = await fetch("https://fc.yahoo.com", {
      headers: { "user-agent": "Mozilla/5.0 dutiva-invest/1.0" },
      signal: AbortSignal.timeout(8_000),
    });
    await home.body?.cancel();
    const cookie = (
      (home.headers as Headers & { getSetCookie?: () => string[] }).getSetCookie?.() ?? []
    )
      .map((part) => part.split(";")[0])
      .filter(Boolean)
      .join("; ");
    if (cookie) {
      const crumbRes = await fetch("https://query2.finance.yahoo.com/v1/test/getcrumb", {
        headers: { "user-agent": "Mozilla/5.0 dutiva-invest/1.0", cookie },
        signal: AbortSignal.timeout(8_000),
      });
      const crumb = crumbRes.ok ? (await crumbRes.text()).trim() : "";
      if (crumb) session = { cookie, crumb };
    }
  } catch {
    session = null;
  }
  yahooSessionCache = { at: now, session };
  return session;
}

async function fetchYahooQuoteSummary(symbol: string) {
  try {
    const session = await yahooSession();
    if (!session) return null;
    const modules = encodeURIComponent("assetProfile,price,summaryDetail,financialData,defaultKeyStatistics,earnings,earningsTrend");
    const crumb = encodeURIComponent(session.crumb);
    const url = `https://query2.finance.yahoo.com/v10/finance/quoteSummary/${encodeURIComponent(symbol)}?modules=${modules}&crumb=${crumb}`;
    const res = await fetch(url, {
      headers: { "user-agent": "Mozilla/5.0 dutiva-invest/1.0", cookie: session.cookie },
      signal: AbortSignal.timeout(10_000),
    });
    if (!res.ok) return null;
    return await res.json();
  } catch {
    return null;
  }
}

async function fetchYahooHtml(symbol: string, page: "analysis" | "key-statistics") {
  const url = `https://finance.yahoo.com/quote/${encodeURIComponent(symbol)}/${page}/`;
  const res = await fetch(url, {
    headers: { "user-agent": "Mozilla/5.0 dutiva-invest/1.0" },
    signal: AbortSignal.timeout(10_000),
  });
  return res.ok ? await res.text() : null;
}

/** Best-effort public estimate scrape for equities; null means unknown, never zero.
    The public analysis page wins when it supplies a value, the key-statistics
    page fills gaps, and the same cookie/crumb quoteSummary payload used for
    asset identity fills fields Yahoo omits from those pages. Provenance records
    every contributing source. */
export async function fetchEquityExpectations(symbol: string): Promise<EquityExpectations | null> {
  try {
    const [analysisHtml, quoteSummaryJson] = await Promise.all([
      fetchYahooHtml(symbol, "analysis").catch(() => null),
      fetchYahooQuoteSummary(symbol),
    ]);
    const analysis = analysisHtml ? parseYahooAnalysisHtml(analysisHtml) : null;
    const quoteSummary = quoteSummaryJson ? parseYahooQuoteSummaryJson(quoteSummaryJson) : null;
    const profile = quoteSummaryJson ? parseYahooBusinessProfileJson(quoteSummaryJson) : null;
    const preliminaryShape = classifyBusinessShape({
      quoteType: analysis?.quoteType ?? profile?.quoteType ?? null,
      sector: profile?.sector ?? null,
      industry: profile?.industry ?? null,
    });
    let keyStatistics: EquityExpectations | null = null;
    if (
      !analysis || !profile || preliminaryShape === "bank" || preliminaryShape === "insurer" ||
      preliminaryShape === "reit" || preliminaryShape === "deep_cyclical"
    ) {
      const keyStatisticsHtml = await fetchYahooHtml(symbol, "key-statistics").catch(() => null);
      keyStatistics = keyStatisticsHtml ? parseYahooKeyStatisticsHtml(keyStatisticsHtml) : null;
    }
    const pageParsed = mergeEquityExpectations(analysis, keyStatistics);
    const parsed = mergeEquityExpectations(pageParsed, quoteSummary);
    if (!parsed) return null;
    const combinedSource = combinedExpectationsSource([analysis, keyStatistics, quoteSummary]);
    if (combinedSource) parsed.estimatesSource = combinedSource;
    if (!profile) return parsed;
    return {
      ...parsed,
      quoteType: parsed.quoteType ?? profile.quoteType,
      sector: profile.sector,
      industry: profile.industry,
    };
  } catch {
    return null;
  }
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
  const rawCloses = indicators?.quote?.[0]?.close ?? [];
  const closes = rawCloses.filter(
    (c): c is number => typeof c === "number" && Number.isFinite(c) && c > 0,
  );
  const rawTimestamps = (result as { timestamp?: unknown }).timestamp;
  const timestamps = Array.isArray(rawTimestamps) ? rawTimestamps : [];
  const history = rawCloses.flatMap((c, i) => {
    const t = timestamps[i];
    if (typeof c !== "number" || !Number.isFinite(c) || c <= 0) return [];
    if (typeof t !== "number" || !Number.isFinite(t) || t <= 0) return [];
    return [{ date: new Date(t * 1000).toISOString().slice(0, 10), close: c }];
  });
  /* 252 sessions is the technical year even when the caller asked the
     chart for a longer benchmark history. */
  const stats = closes.length ? dailyStats(closes.slice(-252)) : undefined;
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
    ...(history.length ? { history } : {}),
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
export async function fetchQuote(
  symbol: string,
  assetClass: AssetClass,
  range: YahooRange = "1y",
): Promise<Quote | null> {
  try {
    if (assetClass === "crypto") {
      const cg = await coingeckoQuote(symbol);
      /* CoinGecko stays the price authority but supplies no series — borrow
         Yahoo's chart for the technicals (BTC-USD etc. chart the same spot). */
      if (cg) {
        const chart = await yahooQuote(`${symbol}-USD`, range).catch(() => null);
        cg.stats = chart?.stats;
        cg.history = chart?.history;
        // One source per row: the chart's daily close when it came back,
        // else CoinGecko's 24h-ago price.
        cg.prevClose = chart?.stats?.prevClose ?? cg.prevClose;
        return cg;
      }
      /* The fallback charts SYMBOL-USD but the quote belongs to the held
         symbol — returned as "DOGE-USD" it never matched the DOGE position
         and the coin stayed unpriced forever. */
      const yq = await yahooQuote(`${symbol}-USD`, range);
      return yq ? { ...yq, symbol } : null;
    }
    return await yahooQuote(symbol, range);
  } catch {
    return null;
  }
}

/** Freshness gate — skip a fetch when the mark is younger than ttlMs. */
export function markFresh(fetchedAt: string | null | undefined, now: Date, ttlMs: number): boolean {
  if (!fetchedAt) return false;
  return now.getTime() - new Date(fetchedAt).getTime() < ttlMs;
}
