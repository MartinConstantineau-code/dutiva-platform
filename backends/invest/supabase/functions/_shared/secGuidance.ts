/**
 * Best-effort SEC EDGAR official-guidance document lookup for US-reporting
 * equities. This is deliberately narrow: recent 8-K exhibits, plus verified
 * cross-listed Canadian 6-K/8-K filings, bounded fetches, and explicit numeric
 * operating-guidance sentences only. Failure means no guidance row — never an
 * inferred or filled-in row.
 */
import {
  guidanceExcerpt,
  htmlToText,
  issuerNameMatches,
} from "../../../src/data/guidance.ts";

const SEC_USER_AGENT = "Dutiva Invest expectation research contact@dutiva.ca";
const SEC_TIMEOUT_MS = 10_000;
const SEC_FILING_LOOKBACK_DAYS = 180;
const MAX_FILINGS_PER_SYMBOL = 2;

export const GUIDANCE_EXTRACTION_VERSION = "guidance_excerpt_v1" as const;

export interface GuidanceDocumentRow {
  id: string;
  symbol: string;
  source: "sec_edgar" | "globenewswire";
  extractorVersion: typeof GUIDANCE_EXTRACTION_VERSION;
  title: string;
  url: string;
  publishedAt: string;
  excerpt: string;
}

interface SecTickerRow {
  cik_str?: unknown;
  ticker?: unknown;
  title?: unknown;
}

interface SecTickerIdentity {
  cik: number;
  title: string;
}

let tickerMapPromise: Promise<Map<string, SecTickerIdentity>> | null = null;

async function fetchJson(url: string): Promise<unknown> {
  const res = await fetch(url, {
    headers: { "user-agent": SEC_USER_AGENT, "accept": "application/json" },
    signal: AbortSignal.timeout(SEC_TIMEOUT_MS),
  });
  if (!res.ok) throw new Error(`sec_http_${res.status}`);
  return await res.json();
}

async function fetchText(url: string): Promise<string> {
  const res = await fetch(url, {
    headers: { "user-agent": SEC_USER_AGENT },
    signal: AbortSignal.timeout(SEC_TIMEOUT_MS),
  });
  if (!res.ok) throw new Error(`sec_http_${res.status}`);
  return await res.text();
}

async function secTickerMap(): Promise<Map<string, SecTickerIdentity>> {
  tickerMapPromise ??= (async () => {
    const data = await fetchJson(
      "https://www.sec.gov/files/company_tickers.json",
    );
    const out = new Map<string, SecTickerIdentity>();
    for (
      const row of Object.values((data ?? {}) as Record<string, SecTickerRow>)
    ) {
      const ticker = String(row.ticker ?? "").trim().toUpperCase();
      const cik = Number(row.cik_str);
      if (ticker && Number.isInteger(cik) && cik > 0) {
        out.set(ticker, { cik, title: String(row.title ?? "").trim() });
      }
    }
    return out;
  })().catch((e) => {
    tickerMapPromise = null;
    throw e;
  });
  return tickerMapPromise;
}

function isoDayAge(date: string, now: Date): number {
  return (now.getTime() - Date.parse(`${date}T00:00:00Z`)) / 86_400_000;
}

/** Rank filing HTML documents toward earnings-release exhibits, while keeping
    the primary report as a fallback. Deterministic and deliberately conservative. */
export function secDocumentCandidates(
  names: string[],
  primaryDocument: string | null,
): string[] {
  const score = (raw: string): number => {
    const name = raw.toLowerCase();
    if (!name.endsWith(".htm") && !name.endsWith(".html")) return -100;
    if (
      name.includes("index") || /^r\d+\.htm/.test(name) ||
      name.includes("filingummary")
    ) {
      return -100;
    }
    let out = 0;
    if (/ex[-_]?99|exhibit[-_]?99/.test(name)) out += 10;
    if (/q[1-4]|earn|result|release/.test(name)) out += 4;
    if (/ex[-_]?\d|exhibit/.test(name)) out += 2;
    if (primaryDocument && name === primaryDocument.toLowerCase()) out += 1;
    return out;
  };
  return [...new Set(names)]
    .map((name) => ({ name, score: score(name) }))
    .filter((row) => row.score > 0)
    .sort((a, b) => b.score - a.score || a.name.localeCompare(b.name))
    .map((row) => row.name);
}

function canadianLookupSymbol(symbol: string): string | null {
  if (!symbol.endsWith(".TO") && !symbol.endsWith(".V")) return null;
  const base = symbol.replace(/\.(?:TO|V)$/, "");
  return /^[A-Z][A-Z0-9.-]{0,14}$/.test(base) ? base : null;
}

/** Fetch one recent official SEC guidance document for a ticker, if a recent
    exhibit contains explicit numeric operating guidance. Canadian-listed
    symbols use the US-reporting base ticker only when the SEC filer name also
    verifies against the quote name; otherwise they fail closed. */
export async function fetchSecGuidanceDocument(
  symbolInput: string,
  now = new Date(),
  quoteName?: string,
): Promise<GuidanceDocumentRow | null> {
  const symbol = symbolInput.trim().toUpperCase();
  const canadianBase = canadianLookupSymbol(symbol);
  const lookupSymbol = canadianBase ?? symbol;
  if (
    !/^[A-Z][A-Z0-9.-]{0,14}$/.test(lookupSymbol) ||
    (canadianBase !== null && !quoteName)
  ) {
    return null;
  }
  try {
    const tickers = await secTickerMap();
    const identity = tickers.get(lookupSymbol);
    if (!identity) return null;
    if (
      canadianBase !== null &&
      !issuerNameMatches(identity.title, quoteName ?? "")
    ) {
      return null;
    }
    const cik = identity.cik;
    const submissions = await fetchJson(
      `https://data.sec.gov/submissions/CIK${
        String(cik).padStart(10, "0")
      }.json`,
    ) as {
      filings?: {
        recent?: {
          form?: unknown[];
          filingDate?: unknown[];
          accessionNumber?: unknown[];
          primaryDocument?: unknown[];
        };
      };
    };
    const recent = submissions.filings?.recent;
    if (!recent) return null;
    const rows = (recent.form ?? []).map((form, i) => ({
      form: String(form ?? ""),
      filingDate: String(recent.filingDate?.[i] ?? ""),
      accession: String(recent.accessionNumber?.[i] ?? ""),
      primaryDocument: String(recent.primaryDocument?.[i] ?? ""),
    })).filter((row) =>
      (canadianBase === null
        ? row.form === "8-K"
        : ["8-K", "6-K"].includes(row.form)) &&
      /^\d{4}-\d{2}-\d{2}$/.test(row.filingDate) &&
      isoDayAge(row.filingDate, now) >= 0 &&
      isoDayAge(row.filingDate, now) <= SEC_FILING_LOOKBACK_DAYS &&
      row.accession
    ).slice(0, MAX_FILINGS_PER_SYMBOL);

    for (const filing of rows) {
      const accessionPath = filing.accession.replaceAll("-", "");
      const base =
        `https://www.sec.gov/Archives/edgar/data/${cik}/${accessionPath}`;
      try {
        const index = await fetchJson(`${base}/index.json`) as {
          directory?: { item?: { name?: unknown }[] };
        };
        const names = (index.directory?.item ?? []).map((item) =>
          String(item.name ?? "")
        );
        for (
          const name of secDocumentCandidates(names, filing.primaryDocument)
            .slice(0, 2)
        ) {
          try {
            const url = `${base}/${name}`;
            const excerpt = guidanceExcerpt(htmlToText(await fetchText(url)));
            if (!excerpt) continue;
            return {
              id: `guidance:${symbol}:${filing.accession}`,
              symbol,
              source: "sec_edgar",
              extractorVersion: GUIDANCE_EXTRACTION_VERSION,
              title:
                `SEC ${filing.form} guidance exhibit, ${filing.filingDate}`,
              url,
              publishedAt: `${filing.filingDate}T00:00:00Z`,
              excerpt,
            };
          } catch {
            // Try the other candidate exhibit before giving up on this filing.
          }
        }
      } catch {
        // A missing index or exhibit is an absence of evidence, not a sync failure.
      }
    }
  } catch {
    return null;
  }
  return null;
}
