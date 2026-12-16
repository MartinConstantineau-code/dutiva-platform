import { assertEquals } from "jsr:@std/assert";
import {
  earningsFromSummary,
  fetchEarningsDates,
  wantsEarningsDate,
  withEarningsDate,
  YAHOO_CRUMB_RESPONSE_LIMIT,
  YAHOO_EARNINGS_RESPONSE_LIMIT,
} from "./earnings.ts";

const summary = (dates: { raw?: number; fmt?: string }[], estimate?: boolean) => ({
  quoteSummary: {
    result: [
      { calendarEvents: { earnings: { earningsDate: dates, isEarningsDateEstimate: estimate } } },
    ],
  },
});

Deno.test("earningsFromSummary: the next report on or after today", () => {
  assertEquals(earningsFromSummary(summary([{ fmt: "2027-02-02" }], true), "2026-11-04"), {
    date: "2027-02-02",
    estimate: true,
  });
  assertEquals(earningsFromSummary(summary([{ fmt: "2026-11-12" }], false), "2026-11-04"), {
    date: "2026-11-12",
    estimate: false,
  });
});

Deno.test("earningsFromSummary: a past report or no calendar is nothing", () => {
  assertEquals(earningsFromSummary(summary([{ fmt: "2026-10-28" }]), "2026-11-04"), null);
  assertEquals(earningsFromSummary({ quoteSummary: { result: [{}] } }, "2026-11-04"), null);
  assertEquals(earningsFromSummary(null, "2026-11-04"), null);
});

Deno.test("earningsFromSummary: a two-day window is an estimate on its first day", () => {
  assertEquals(
    earningsFromSummary(
      summary([{ fmt: "2027-01-28" }, { fmt: "2027-01-27" }], false),
      "2026-11-04",
    ),
    { date: "2027-01-27", estimate: true },
  );
});

Deno.test("earningsFromSummary: falls back to the raw timestamp", () => {
  assertEquals(
    earningsFromSummary(summary([{ raw: 1801602000 }]), "2026-11-04")?.date,
    "2027-02-02",
  );
});

Deno.test("wantsEarningsDate: only results reviews, never crypto, the holder's date wins", () => {
  const today = "2026-11-04";
  assertEquals(wantsEarningsDate({ kind: "earnings" }, "equity", today), true);
  assertEquals(wantsEarningsDate({ kind: "earnings" }, "crypto", today), false);
  assertEquals(wantsEarningsDate({ kind: "date", date: "2027-01-01" }, "equity", today), false);
  assertEquals(
    wantsEarningsDate(
      { kind: "earnings", date: "2026-12-01", dateFrom: "holder" },
      "equity",
      today,
    ),
    false,
  );
  // A holder's date that has passed is looked up again.
  assertEquals(
    wantsEarningsDate(
      { kind: "earnings", date: "2026-10-01", dateFrom: "holder" },
      "equity",
      today,
    ),
    true,
  );
});

Deno.test("wantsEarningsDate: a near market estimate is refreshed, a far one isn't", () => {
  const today = "2026-11-04";
  const est = (date: string) =>
    ({ kind: "earnings", date, dateFrom: "market", estimate: true }) as const;
  assertEquals(wantsEarningsDate(est("2026-11-20"), "equity", today), true);
  assertEquals(wantsEarningsDate(est("2027-02-02"), "equity", today), false);
  assertEquals(
    wantsEarningsDate(
      { kind: "earnings", date: "2026-11-12", dateFrom: "market" },
      "equity",
      today,
    ),
    false,
  );
});

Deno.test("withEarningsDate: writes the market's date, null when unchanged", () => {
  assertEquals(
    withEarningsDate({ kind: "earnings", note: "Q3" }, { date: "2027-02-02", estimate: true }),
    {
      kind: "earnings",
      note: "Q3",
      date: "2027-02-02",
      dateFrom: "market",
      estimate: true,
    },
  );
  assertEquals(
    withEarningsDate(
      { kind: "earnings", date: "2027-02-02", dateFrom: "market", estimate: true },
      { date: "2027-02-02", estimate: true },
    ),
    null,
  );
  assertEquals(withEarningsDate({ kind: "earnings" }, null), null);
});

const earningsBody = (pad: string) =>
  JSON.stringify({
    quoteSummary: {
      result: [{
        calendarEvents: {
          earnings: {
            earningsDate: [{ fmt: "2027-02-02" }],
            isEarningsDateEstimate: true,
            pad,
          },
        },
      }],
    },
  });

function installYahooFetch(crumb: string, calendar: string) {
  const originalFetch = globalThis.fetch;
  globalThis.fetch = ((input: Request | URL | string) => {
    const url = String(input);
    if (url.startsWith("https://fc.yahoo.com")) {
      return Promise.resolve(
        new Response("", { headers: { "set-cookie": "fixture=one; Path=/" } }),
      );
    }
    if (url.includes("/v1/test/getcrumb")) return Promise.resolve(new Response(crumb));
    if (url.includes("/v10/finance/quoteSummary/")) return Promise.resolve(new Response(calendar));
    return Promise.reject(new Error(`unexpected fetch ${url}`));
  }) as typeof fetch;
  return originalFetch;
}

Deno.test("fetchEarningsDates accepts exact crumb and calendar response ceilings", async () => {
  const baseLength = new TextEncoder().encode(earningsBody("")).length;
  const calendar = earningsBody("x".repeat(YAHOO_EARNINGS_RESPONSE_LIMIT - baseLength));
  assertEquals(new TextEncoder().encode(calendar).length, YAHOO_EARNINGS_RESPONSE_LIMIT);
  const originalFetch = installYahooFetch("x".repeat(YAHOO_CRUMB_RESPONSE_LIMIT), calendar);
  try {
    const result = await fetchEarningsDates(["AAPL"], "2026-11-04");
    assertEquals(result.failed, false);
    assertEquals(result.dates.get("AAPL"), { date: "2027-02-02", estimate: true });
  } finally {
    globalThis.fetch = originalFetch;
  }
});

Deno.test("fetchEarningsDates refuses one byte over the calendar response ceiling", async () => {
  const baseLength = new TextEncoder().encode(earningsBody("")).length;
  const calendar = earningsBody("x".repeat(YAHOO_EARNINGS_RESPONSE_LIMIT - baseLength + 1));
  const originalFetch = installYahooFetch("crumb", calendar);
  try {
    const result = await fetchEarningsDates(["AAPL"], "2026-11-04");
    assertEquals(result.failed, true);
    assertEquals(result.dates.size, 0);
  } finally {
    globalThis.fetch = originalFetch;
  }
});

Deno.test("fetchEarningsDates refuses one byte over the crumb response ceiling", async () => {
  const originalFetch = installYahooFetch("x".repeat(YAHOO_CRUMB_RESPONSE_LIMIT + 1), earningsBody(""));
  try {
    const result = await fetchEarningsDates(["AAPL"], "2026-11-04");
    assertEquals(result.failed, true);
    assertEquals(result.dates.size, 0);
  } finally {
    globalThis.fetch = originalFetch;
  }
});
