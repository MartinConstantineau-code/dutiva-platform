/**
 * earnings.ts — the next results report's date for check-ups that review
 * on results (D29), so questions asked "on earnings" come back after the
 * report rather than on a 91-day count that drifts. Best-effort, like the
 * quote feed: a failed fetch is a warning on the run, and the check-up
 * keeps its cadence. A date the holder set always wins.
 *
 * Yahoo's calendar needs a session cookie and a crumb, fetched once per
 * sweep and reused for every symbol.
 */
import type { NextReview } from "../../../src/data/types.ts";
import { readJsonResponseAtMost, readTextAtMost } from "./httpBody.ts";

export interface EarningsDate {
  /** YYYY-MM-DD, the exchange's calendar day. */
  date: string;
  /** The company hasn't confirmed it yet. */
  estimate: boolean;
}

const UA = "Mozilla/5.0 (compatible; dutiva-invest/1.0)";
const DAY = 86_400_000;
/** A market estimate this close is fetched again — companies confirm late. */
const REFRESH_WITHIN_DAYS = 21;
/* Yahoo's crumb is normally a few bytes; calendarEvents for one symbol is
   small. Both ceilings are outer transport memory/cost bounds, not product
   policy. */
export const YAHOO_CRUMB_RESPONSE_LIMIT = 4 * 1024;
export const YAHOO_EARNINGS_RESPONSE_LIMIT = 64 * 1024;

async function readCrumbText(res: Response): Promise<string> {
  const text = await readTextAtMost(res, YAHOO_CRUMB_RESPONSE_LIMIT);
  if (text === null) throw new Error("crumb_response_too_large");
  return text;
}

async function readEarningsJson(res: Response): Promise<unknown> {
  const read = await readJsonResponseAtMost(res, YAHOO_EARNINGS_RESPONSE_LIMIT);
  if (read.kind !== "ok") throw new Error(`earnings_response_${read.kind}`);
  return read.value;
}

/** quoteSummary(calendarEvents) JSON → the next report on or after today. */
export function earningsFromSummary(j: unknown, today: string): EarningsDate | null {
  const cal = (
    j as {
      quoteSummary?: {
        result?: {
          calendarEvents?: {
            earnings?: {
              earningsDate?: { raw?: number; fmt?: string }[];
              isEarningsDateEstimate?: boolean;
            };
          };
        }[];
      };
    }
  )?.quoteSummary?.result?.[0]?.calendarEvents?.earnings;
  const days = (cal?.earningsDate ?? [])
    .map((d) =>
      typeof d.fmt === "string" && /^\d{4}-\d{2}-\d{2}$/.test(d.fmt)
        ? d.fmt
        : typeof d.raw === "number" && Number.isFinite(d.raw)
          ? new Date(d.raw * 1000).toISOString().slice(0, 10)
          : null,
    )
    .filter((d): d is string => d !== null && d >= today)
    .sort();
  if (days.length === 0) return null;
  /* Two dates is Yahoo's window for an unconfirmed report — the first day
     is when to ask, and it's an estimate whatever the flag says. */
  return { date: days[0], estimate: cal?.isEarningsDateEstimate === true || days.length > 1 };
}

/** Whether this check-up wants a market date looked up today. */
export function wantsEarningsDate(
  nr: NextReview | null | undefined,
  assetClass: string,
  today: string,
): boolean {
  if (assetClass === "crypto" || nr?.kind !== "earnings") return false;
  if (!nr.date || nr.date < today) return true;
  if (nr.dateFrom === "holder") return false;
  return (
    nr.dateFrom === "market" &&
    nr.estimate === true &&
    Date.parse(nr.date) - Date.parse(today) <= REFRESH_WITHIN_DAYS * DAY
  );
}

/** The next review with the market's date, or null when nothing changes. */
export function withEarningsDate(nr: NextReview, found: EarningsDate | null): NextReview | null {
  if (!found) return null;
  if (nr.date === found.date && nr.dateFrom === "market" && !!nr.estimate === found.estimate)
    return null;
  return {
    kind: "earnings",
    ...(nr.note ? { note: nr.note } : {}),
    date: found.date,
    dateFrom: "market",
    ...(found.estimate ? { estimate: true } : {}),
  };
}

/** One session for a sweep; null when Yahoo won't hand out a crumb. */
async function yahooSession(): Promise<{ cookie: string; crumb: string } | null> {
  const first = await fetch("https://fc.yahoo.com", {
    headers: { "user-agent": UA },
    redirect: "manual",
    signal: AbortSignal.timeout(10_000),
  });
  await first.body?.cancel();
  const cookie = first.headers
    .getSetCookie()
    .map((c) => c.split(";")[0])
    .join("; ");
  if (!cookie) return null;
  const res = await fetch("https://query2.finance.yahoo.com/v1/test/getcrumb", {
    redirect: "error",
    headers: { "user-agent": UA, cookie },
    signal: AbortSignal.timeout(10_000),
  });
  const crumb = res.ok ? (await readCrumbText(res)).trim() : "";
  return crumb && !crumb.includes("<") ? { cookie, crumb } : null;
}

/**
 * Next report dates for these symbols. A symbol with no report on file
 * (an ETF, say) is simply absent; `failed` is true when the feed itself
 * didn't answer, so the run can say so.
 */
export async function fetchEarningsDates(
  symbols: string[],
  today: string,
): Promise<{ dates: Map<string, EarningsDate>; failed: boolean }> {
  const dates = new Map<string, EarningsDate>();
  if (symbols.length === 0) return { dates, failed: false };
  let session: { cookie: string; crumb: string } | null = null;
  try {
    session = await yahooSession();
  } catch {
    session = null;
  }
  if (!session) return { dates, failed: true };
  let failed = false;
  for (const symbol of symbols) {
    try {
      const url = `https://query2.finance.yahoo.com/v10/finance/quoteSummary/${encodeURIComponent(symbol)}?modules=calendarEvents&crumb=${encodeURIComponent(session.crumb)}`;
      const res = await fetch(url, {
        redirect: "error",
        headers: { "user-agent": UA, cookie: session.cookie },
        signal: AbortSignal.timeout(10_000),
      });
      // 404: no such calendar (an ETF, a fund) — nothing to say.
      if (res.status === 404) {
        await res.body?.cancel();
        continue;
      }
      if (!res.ok) {
        await res.body?.cancel();
        failed = true;
        continue;
      }
      const found = earningsFromSummary(await readEarningsJson(res), today);
      if (found) dates.set(symbol, found);
    } catch {
      failed = true;
    }
  }
  return { dates, failed };
}
