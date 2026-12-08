import { assertEquals } from "jsr:@std/assert";
import { earningsFromSummary, wantsEarningsDate, withEarningsDate } from "./earnings.ts";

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
