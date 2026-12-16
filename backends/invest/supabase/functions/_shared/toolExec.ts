/**
 * toolExec.ts — the network side of Tally's read tools (tools.ts holds the
 * registry and the gate). Each executor gets gated args only and returns
 * data shaped for the model: rounded figures, short text, ids to cite.
 *
 * What leaves the server: a ticker (get_quote — the same request the daily
 * sync makes), or a few sanitized words with no amounts (search_news to
 * Google News RSS, web_search to Brave). Never a holder id, never a figure.
 */
import { fetchQuote } from "./market.ts";
import { readJsonResponseAtMost, readTextAtMost } from "./httpBody.ts";
import { googleNewsUrl, parseRssItems } from "./news.ts";
import { CALLS_TOOL, READ_TOOLS, type ToolExecutor, type ToolSpec } from "./tools.ts";
import type { AssetClass } from "../../../src/data/types.ts";

const FETCH_TIMEOUT_MS = 10_000;
/* Public search/RSS responses are provider-controlled memory/cost input.
   The 256 KiB ceiling is transport-only; the executors still extract at most
   five shaped results. */
export const INVEST_LIVE_WEB_RESPONSE_LIMIT = 256 * 1024;

async function readLiveWebText(res: Response): Promise<string> {
  const text = await readTextAtMost(res, INVEST_LIVE_WEB_RESPONSE_LIMIT);
  if (text === null) throw new Error("web_response_too_large");
  return text;
}

async function readLiveWebJson(res: Response): Promise<unknown> {
  const read = await readJsonResponseAtMost(res, INVEST_LIVE_WEB_RESPONSE_LIMIT);
  if (read.kind !== "ok") throw new Error(`web_response_${read.kind}`);
  return read.value;
}
/* Bare symbols priced as crypto when the holder's own rows don't say —
   fetchQuote then tries CoinGecko and falls back to Yahoo's SYMBOL-USD.
   Anything else is quoted as a listed security. */
const CRYPTO = new Set(["BTC", "ETH", "SOL", "ADA", "XRP", "DOGE", "DOT", "LTC", "AVAX", "LINK"]);

const round = (n: number, dp: number) => Number(n.toFixed(dp));
const money = (n: number) => round(n, Math.abs(n) >= 1 ? 2 : 4);
/** Figures inside a headline or snippet — the reply may quote them. */
const figuresIn = (text: string): number[] =>
  (text.match(/\d[\d,]*(?:\.\d+)?/g) ?? [])
    .map((x) => Number(x.replace(/,/g, "")))
    .filter((n) => Number.isFinite(n));

export function readToolRegistry(opts: {
  webSearch: boolean;
  /** The holder's Charter exists — the what_if read registers (D41). */
  whatIf?: boolean;
  /** The internal tier — the holder's own calls register (ADR-0036). */
  calls?: boolean;
}): Record<string, ToolSpec> {
  const { get_quote, search_news, web_search, what_if } = READ_TOOLS;
  const base: Record<string, ToolSpec> = { get_quote, search_news };
  if (opts.webSearch) base.web_search = web_search;
  if (opts.whatIf) base.what_if = what_if;
  if (opts.calls) base.read_calls = CALLS_TOOL;
  return base;
}

export function readToolExecutors(opts: {
  /** The holder's own asset class for a symbol, when they hold or watch it. */
  assetClassOf: (symbol: string) => AssetClass | undefined;
  braveKey?: string;
}): Record<string, ToolExecutor> {
  const executors: Record<string, ToolExecutor> = {
    get_quote: async (a) => {
      const symbol = String(a.symbol);
      const cls = opts.assetClassOf(symbol) ?? (CRYPTO.has(symbol) ? "crypto" : "equity");
      const q = await fetchQuote(symbol, cls);
      if (!q) return { id: `quote:${symbol}`, ok: false, reason: "no_quote" };
      const price = Number(q.price);
      const prev = Number(q.prevClose ?? q.stats?.prevClose ?? NaN);
      const day =
        Number.isFinite(prev) && prev > 0 ? round(((price - prev) / prev) * 100, 1) : null;
      const data = {
        symbol,
        name: q.name ?? null,
        price: money(price),
        currency: q.currency,
        dayChangePct: day,
        asOf: q.fetchedAt,
      };
      return {
        id: `quote:${symbol}`,
        ok: true,
        data,
        figures: [price, money(price), ...(day === null ? [] : [day])],
      };
    },
    search_news: async (a) => {
      const query = String(a.query);
      const res = await fetch(googleNewsUrl(query), {
        redirect: "error",
        headers: { "user-agent": "dutiva-invest/1.0" },
        signal: AbortSignal.timeout(FETCH_TIMEOUT_MS),
      });
      if (!res.ok) return { id: `news:${query}`, ok: false, reason: `http_${res.status}` };
      const rows = parseRssItems(await readLiveWebText(res), { symbol: "" }, 5);
      const items = rows.map((r) => ({
        title: r.title,
        source: r.source,
        published: r.published_at?.slice(0, 10) ?? null,
        url: r.url,
      }));
      return {
        id: `news:${query}`,
        ok: true,
        data: items.length ? items : { note: "no headlines found" },
        sources: items.map((i) => i.url),
        figures: items.flatMap((i) => figuresIn(i.title)),
      };
    },
  };
  if (opts.braveKey) {
    const key = opts.braveKey;
    executors.web_search = async (a) => {
      const query = String(a.query);
      const res = await fetch(
        `https://api.search.brave.com/res/v1/web/search?q=${encodeURIComponent(query)}&count=5&safesearch=strict`,
        {
          redirect: "error",
          headers: { accept: "application/json", "x-subscription-token": key },
          signal: AbortSignal.timeout(FETCH_TIMEOUT_MS),
        },
      );
      if (!res.ok) return { id: `web:${query}`, ok: false, reason: `http_${res.status}` };
      const j = await readLiveWebJson(res) as { web?: { results?: Record<string, unknown>[] } };
      const items = (j.web?.results ?? []).slice(0, 5).map((r) => ({
        title: String(r.title ?? "").slice(0, 200),
        url: String(r.url ?? ""),
        snippet: String(r.description ?? "")
          .replace(/<[^>]+>/g, "")
          .slice(0, 300),
      }));
      return {
        id: `web:${query}`,
        ok: true,
        data: items.length ? items : { note: "no results" },
        sources: items.map((i) => i.url).filter(Boolean),
        figures: items.flatMap((i) => figuresIn(`${i.title} ${i.snippet}`)),
      };
    };
  }
  return executors;
}
