/**
 * Best-effort GlobeNewswire official-guidance lookup for Canadian-listed
 * equities. This is deliberately narrow: exact ticker metadata plus an issuer
 * name match are required before a release can become evidence. Failure means
 * no guidance row — never an inferred, third-party, or loosely matched row.
 */
import { guidanceExcerpt, htmlToText } from "../../../src/data/guidance.ts";
import type { GuidanceDocumentRow } from "./secGuidance.ts";

const GNW_USER_AGENT = "Dutiva Invest expectation research contact@dutiva.ca";
const GNW_TIMEOUT_MS = 10_000;
const MAX_ARTICLES_PER_SYMBOL = 4;
const GNW_LOOKBACK_DAYS = 180;
const GNW_BASE = "https://rss.globenewswire.com";

export interface GlobeNewswireSearchResult {
  title: string;
  url: string;
}

function decodeEntities(text: string): string {
  return text
    .replace(/&#0?39;|&apos;/gi, "'")
    .replace(/&#0?34;|&quot;/gi, '"')
    .replace(/&nbsp;/gi, " ")
    .replace(/&amp;/gi, "&");
}

function stripTags(text: string): string {
  return decodeEntities(
    text.replace(/<[^>]+>/g, " ").replace(/\s+/g, " ").trim(),
  );
}

/** Parse GlobeNewswire search-result cards. The cards are discovery only;
    issuer identity is verified again from article metadata before use. */
export function globeNewswireSearchResults(
  html: string,
): GlobeNewswireSearchResult[] {
  const out: GlobeNewswireSearchResult[] = [];
  for (const item of html.split('<li class="row">').slice(1)) {
    const match = item.match(
      /<div class="date-source">[\s\S]*?<div class="mainLink">\s*<a href="([^"]+)">([\s\S]*?)<\/a>/i,
    );
    if (!match) continue;
    const url = new URL(match[1], GNW_BASE).toString();
    const title = stripTags(match[2]);
    if (title) out.push({ title, url });
  }
  return out.slice(0, 10);
}

function metaContent(html: string, name: string): string | null {
  const escaped = name.replace(/[.*+?^${}()|[\]\\]/g, "\\$&");
  for (
    const pattern of [
      new RegExp(
        `<meta\\s+[^>]*(?:name|property)=["']${escaped}["'][^>]*content=["']([^"']+)["']`,
        "i",
      ),
      new RegExp(
        `<meta\\s+[^>]*content=["']([^"']+)["'][^>]*(?:name|property)=["']${escaped}["']`,
        "i",
      ),
    ]
  ) {
    const match = html.match(pattern);
    if (match?.[1]) return decodeEntities(match[1]).trim();
  }
  return null;
}

const tickerKey = (value: string): string =>
  value.toUpperCase().replace(/[^A-Z0-9]/g, "");

const NAME_NOISE = new Set([
  "inc",
  "corp",
  "corporation",
  "ltd",
  "limited",
  "co",
  "company",
  "the",
  "trust",
  "fund",
  "reit",
  "group",
  "holdings",
  "holding",
  "plc",
  "sa",
]);

function nameKeys(value: string): string[] {
  return value
    .toLowerCase()
    .replace(/&/g, " and ")
    .replace(/[^a-z0-9]+/g, " ")
    .split(/\s+/)
    .filter((word) => word.length >= 4 && !NAME_NOISE.has(word));
}

/** Conservative issuer/source match. Exact legal-name equality is not
    required, but at least one distinctive issuer word must appear in the
    release author/source. A missing quote name fails closed. */
export function issuerNameMatches(author: string, quoteName: string): boolean {
  const authorKeys = new Set(nameKeys(author));
  return nameKeys(quoteName).some((word) => authorKeys.has(word));
}

export function canadianBaseSymbol(symbol: string): string | null {
  const upper = symbol.trim().toUpperCase();
  if (!upper.endsWith(".TO") && !upper.endsWith(".V")) return null;
  const base = upper.replace(/\.(?:TO|V)$/, "");
  return /^[A-Z][A-Z0-9.-]{0,14}$/.test(base) ? base : null;
}

function articleTickers(html: string): { exchange: string; ticker: string }[] {
  return (metaContent(html, "ticker") ?? "")
    .split(",")
    .map((raw) => {
      const entry = raw.trim();
      const [exchange, ticker] = entry.includes(":")
        ? entry.split(":", 2)
        : ["", entry];
      return { exchange: tickerKey(exchange), ticker: tickerKey(ticker) };
    })
    .filter((entry) => entry.exchange && entry.ticker);
}

export function articleMatchesTicker(
  html: string,
  baseSymbol: string,
): boolean {
  const wanted = tickerKey(baseSymbol);
  return articleTickers(html).some((entry) =>
    (entry.exchange === "TSX" || entry.exchange === "TSXV") &&
    entry.ticker === wanted
  );
}

function articleId(url: string): string {
  const match = url.match(/\/news-release\/\d{4}\/\d{2}\/\d{2}\/(\d+)\//);
  return match?.[1] ?? url.split("/").pop()?.replace(/\.html$/i, "") ??
    "unknown";
}

async function fetchText(url: string): Promise<string> {
  const res = await fetch(url, {
    headers: { "user-agent": GNW_USER_AGENT, accept: "text/html" },
    signal: AbortSignal.timeout(GNW_TIMEOUT_MS),
  });
  if (!res.ok) throw new Error(`gnw_http_${res.status}`);
  return await res.text();
}

function searchQueries(base: string, quoteName: string | undefined): string[] {
  const queries = [
    `${base} guidance`,
    `${base.replaceAll("-", ".")} guidance`,
    quoteName
      ? `${
        quoteName.replace(/\s+(?:inc|corp|corporation|ltd|limited)\.?$/i, "")
      } guidance`
      : "",
  ];
  return [...new Set(queries.map((q) => q.trim()).filter(Boolean))].slice(0, 3);
}

/** Fetch one recent official GlobeNewswire guidance document for a Canadian
    ticker. Only exact issuer releases with explicit numeric operating
    guidance are returned; irrelevant or third-party search hits are dropped. */
export async function fetchCanadianGuidanceDocument(
  symbolInput: string,
  quoteName?: string,
  now = new Date(),
): Promise<GuidanceDocumentRow | null> {
  const symbol = symbolInput.trim().toUpperCase();
  const base = canadianBaseSymbol(symbol);
  if (!base || !quoteName) return null;
  try {
    const seen = new Set<string>();
    let examined = 0;
    for (const query of searchQueries(base, quoteName)) {
      const searchUrl = `${GNW_BASE}/en/search/keyword/${
        encodeURIComponent(query)
      }`;
      const results = globeNewswireSearchResults(await fetchText(searchUrl))
        .filter((row) => !seen.has(row.url));
      for (const result of results) seen.add(result.url);
      for (const result of results) {
        if (examined >= MAX_ARTICLES_PER_SYMBOL) break;
        examined += 1;
        try {
          const html = await fetchText(result.url);
          const author = metaContent(html, "author") ?? "";
          if (!articleMatchesTicker(html, base)) continue;
          if (!issuerNameMatches(author, quoteName)) continue;
          const excerpt = guidanceExcerpt(htmlToText(html));
          if (!excerpt) continue;
          const date = metaContent(html, "DC.date.issued") ?? "";
          if (!/^\d{4}-\d{2}-\d{2}$/.test(date)) continue;
          const ageDays = (now.getTime() - Date.parse(`${date}T00:00:00Z`)) /
            86_400_000;
          if (ageDays < 0 || ageDays > GNW_LOOKBACK_DAYS) continue;
          const id = articleId(result.url);
          return {
            id: `guidance:${symbol}:gnw:${id}`,
            symbol,
            title: result.title,
            url: metaContent(html, "original-source") ?? result.url,
            publishedAt: `${date}T00:00:00Z`,
            excerpt,
          };
        } catch {
          // Inaccessible search hits are absence of evidence, not sync failures.
        }
      }
      if (examined >= MAX_ARTICLES_PER_SYMBOL) break;
    }
  } catch {
    return null;
  }
  return null;
}
