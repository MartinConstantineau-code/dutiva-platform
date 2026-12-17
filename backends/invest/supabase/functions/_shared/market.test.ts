import { assert, assertEquals } from "jsr:@std/assert";
import {
  annualizedVol,
  fetchQuote,
  MARKET_RESPONSE_LIMIT,
  benchmarkBackfillRows,
  benchmarkRowsForSync,
  dailyStats,
  markFresh,
  parseJsonDecimals,
  priceString,
  quoteFromChart,
  quoteTime,
  rsi,
} from "./market.ts";

const rising = Array.from({ length: 260 }, (_, i) => i + 1); // 1..260, every day up
const falling = [...rising].reverse();

Deno.test("rsi is 100 on a monotonic rally, ~0 on a monotonic slide", () => {
  assertEquals(rsi(rising), "100");
  const down = rsi(falling);
  assert(down !== null && Number(down) < 5);
  // Flat tape has no directional edge — 50, not 100.
  assertEquals(rsi(new Array(30).fill(100)), "50");
  assertEquals(rsi([1, 2, 3]), null); // too short for the period
});

Deno.test("annualizedVol is null on a short series, positive on real tape", () => {
  assertEquals(annualizedVol([1, 2, 3]), null);
  const v = annualizedVol(rising);
  assert(v !== null && Number(v) > 0);
  // A flat tape has zero volatility.
  assertEquals(annualizedVol(new Array(40).fill(100)), "0");
});

Deno.test("dailyStats derives every snapshot column from the close series", () => {
  const s = dailyStats(rising);
  assertEquals(s.prevClose, "259");
  assertEquals(s.ma50, "235.5"); // mean of 211..260
  assertEquals(s.ma200, "160.5"); // mean of 61..260
  assertEquals(s.rsi14, "100");
  assertEquals(s.return7d, "2.77"); // 260 vs 253
  assertEquals(s.return30d, "13.04"); // 260 vs 230
  assertEquals(s.week52High, "260");
  assertEquals(s.week52Low, "1");
  assertEquals(s.closes30d.length, 30);
  assertEquals(s.closes30d[29], "260");
});

Deno.test("moving averages round the exact decimal mean, not its binary floating error", () => {
  const closes = [
    956.12734, 102384.16, 603081.9, 496.73965, 630420.27, 257883.69,
    28121.218, 9568.3369, 706625.99, 2222.3655, 68824.143, 51115.89,
    510947.32, 476.46869, 13282.637, 762.63201, 83456.97, 6421.7928,
    4602.1794, 4658.5197, 67.9478, 8482.3348, 207.99749, 39596.748,
    1146.0616, 4977.9686, 268.23529, 990.25751, 32890.442, 792915.79,
    5268.0976, 606994.48, 535.21898, 3596.68, 851.08139, 8966.8394,
    905.22861, 98680.472, 910981.0, 64376.949, 5374.3466, 230638.53,
    721144.09, 494.0861, 857.42004, 38213.021, 5693.9068, 514.06212,
    8385.141, 411.04878,
  ];
  // The exact mean is 133614.69665, so the four-decimal half-away result
  // is ...67. Binary floating summation lands just below the half and
  // used to emit ...66.
  assertEquals(dailyStats(closes).ma50, "133614.6967");
});

Deno.test("dailyStats degrades on a short series rather than fabricating", () => {
  const s = dailyStats([10, 11, 12]);
  assertEquals(s.prevClose, "11");
  assertEquals(s.ma50, null);
  assertEquals(s.ma200, null);
  assertEquals(s.rsi14, null);
  assertEquals(s.return30d, null);
  assertEquals(s.closes30d, ["10", "11", "12"]);
});

Deno.test("markFresh honours the ttl gate", () => {
  const now = new Date("2026-01-01T12:00:00Z");
  assert(markFresh("2026-01-01T07:00:00Z", now, 6 * 3_600_000));
  assert(!markFresh("2026-01-01T05:59:00Z", now, 6 * 3_600_000));
  assert(!markFresh(null, now, 6 * 3_600_000));
});

Deno.test("quoteTime keeps the market's own timestamp, falls back to now", () => {
  const now = new Date("2026-11-01T19:00:00Z");
  // Friday 2026-10-30 20:00 UTC close, read on Sunday — stays Friday.
  assertEquals(quoteTime(1793390400, now), "2026-10-30T20:00:00.000Z");
  assertEquals(quoteTime(undefined, now), now.toISOString());
  assertEquals(quoteTime("x", now), now.toISOString());
  // A timestamp from the future is not trusted.
  assertEquals(quoteTime(now.getTime() / 1000 + 3600, now), now.toISOString());
});

Deno.test("dailyStats keeps significant figures on sub-cent assets", () => {
  const closes = Array.from({ length: 60 }, (_, i) => 0.00001234 + i * 1e-9);
  const s = dailyStats(closes);
  assert(s.prevClose !== "0" && Number(s.prevClose) > 0);
  assertEquals(s.prevClose, "0.000012398");
  assertEquals(s.week52Low, "0.00001234");
  assert(s.ma50 !== null && Number(s.ma50) > 0);
  assert(s.closes30d.every((c) => Number(c) > 0));
  // ordinary prices keep at least 4dp, 8 significant figures
  assertEquals(priceString(123.456789), "123.45679");
  assertEquals(priceString(259), "259");
});

Deno.test("feed parsing preserves decimal digits and strings exactly", () => {
  const precise = "123.123456789012345678901234567";
  const parsed = parseJsonDecimals(
    `{"chart":{"result":[{"meta":{"regularMarketPrice":${precise},"currency":"USD","shortName":"ABC123"},"timestamp":[1793390400],"indicators":{"quote":[{"close":[${precise}]}]}}]}}`,
  );
  const q = quoteFromChart("ABC", parsed);
  assertEquals(q?.price, precise);
  assertEquals(q?.history?.[0].close, precise);
  assertEquals(q?.name, "ABC123");
});

Deno.test("quoteFromChart prefers the quote's own previous close", () => {
  const chart = (meta: Record<string, unknown>, close: (number | null)[]) => ({
    chart: { result: [{ meta, indicators: { quote: [{ close }] } }] },
  });
  // Pre-open: no partial bar yet, so closes[n-2] is two sessions back.
  const q = quoteFromChart(
    "SHOP.TO",
    chart({ regularMarketPrice: 105, currency: "CAD", previousClose: 104 }, [100, 102, 104]),
  );
  assertEquals(q?.prevClose, "104");
  assertEquals(q?.stats?.prevClose, "104");
  // chartPreviousClose on range=1y is a year old — never used.
  const noMeta = quoteFromChart(
    "X",
    chart({ regularMarketPrice: 105, chartPreviousClose: 50 }, [100, 102, 104]),
  );
  assertEquals(noMeta?.prevClose, "102");
  // No series still carries the quote-level close.
  const bare = quoteFromChart("X", chart({ regularMarketPrice: 10, previousClose: 9.5 }, []));
  assertEquals(bare?.stats, undefined);
  assertEquals(bare?.prevClose, "9.5");
  assertEquals(quoteFromChart("X", { chart: { result: [] } }), null);
});

Deno.test("quoteFromChart keeps closes aligned with their trading dates", () => {
  const ts = (day: string) => Date.parse(`${day}T14:30:00Z`) / 1000;
  const q = quoteFromChart("XEQT.TO", {
    chart: {
      result: [{
        meta: { regularMarketPrice: 12, currency: "CAD" },
        timestamp: [ts("2026-11-13"), ts("2026-11-16"), ts("2026-11-17")],
        indicators: { quote: [{ close: [10, null, 12] }] },
      }],
    },
  });
  assertEquals(q?.history, [
    { date: "2026-11-13", close: "10" },
    { date: "2026-11-17", close: "12" },
  ]);
  assertEquals(q?.stats?.closes30d, ["10", "12"]);
});

Deno.test("quoteFromChart keeps a longer benchmark history out of one-year technicals", () => {
  const closes = Array.from({ length: 300 }, (_, i) => i + 1);
  const start = Date.parse("2025-01-01T14:30:00Z") / 1000;
  const q = quoteFromChart("XEQT.TO", {
    chart: {
      result: [{
        meta: { regularMarketPrice: 300, currency: "CAD" },
        timestamp: closes.map((_, i) => start + i * 86_400),
        indicators: { quote: [{ close: closes }] },
      }],
    },
  });
  assertEquals(q?.history?.length, 300);
  assertEquals(q?.stats?.week52Low, "49");
  assertEquals(q?.stats?.week52High, "300");
});

Deno.test("benchmark sync writes nothing when the mark was not verified", () => {
  const rows = benchmarkRowsForSync(
    "XEQT.TO",
    "44.21",
    [{ date: "2026-11-17", close: "44" }],
    false,
    new Date("2026-11-18T07:45:00Z"),
  );
  assertEquals(rows, []);
});

Deno.test("benchmark backfill carries the newest prior close through weekends", () => {
  const rows = benchmarkBackfillRows(
    "XEQT.TO",
    [
      { date: "2026-11-13", close: "10" },
      { date: "2026-11-16", close: "11" },
    ],
    new Date("2026-11-18T07:45:00Z"),
  );
  assertEquals(rows, [
    { symbol: "XEQT.TO", mark_date: "2026-11-14", close: "10" },
    { symbol: "XEQT.TO", mark_date: "2026-11-15", close: "10" },
    { symbol: "XEQT.TO", mark_date: "2026-11-16", close: "10" },
    { symbol: "XEQT.TO", mark_date: "2026-11-17", close: "11" },
  ]);
});

const chartBody = (pad: string) =>
  JSON.stringify({
    chart: {
      result: [{
        meta: {
          regularMarketPrice: 123.45,
          currency: "USD",
          regularMarketTime: Math.floor(Date.now() / 1000),
          shortName: "Fixture",
          pad,
        },
        timestamp: [Math.floor(Date.now() / 1000)],
        indicators: { quote: [{ close: [123.45] }] },
      }],
    },
  });

Deno.test("fetchQuote accepts exactly the market response ceiling and refuses one byte more", async () => {
  const originalFetch = globalThis.fetch;
  const baseLength = new TextEncoder().encode(chartBody("")).length;
  const exact = chartBody("x".repeat(MARKET_RESPONSE_LIMIT - baseLength));
  assertEquals(new TextEncoder().encode(exact).length, MARKET_RESPONSE_LIMIT);
  const over = chartBody("x".repeat(MARKET_RESPONSE_LIMIT - baseLength + 1));
  try {
    globalThis.fetch = (() => Promise.resolve(new Response(exact))) as typeof fetch;
    assertEquals((await fetchQuote("FIX", "equity"))?.price, "123.45");
    globalThis.fetch = (() => Promise.resolve(new Response(over))) as typeof fetch;
    assertEquals(await fetchQuote("FIX", "equity"), null);
  } finally {
    globalThis.fetch = originalFetch;
  }
});

Deno.test("fetchQuote refuses an oversized CoinGecko response before parsing", async () => {
  const originalFetch = globalThis.fetch;
  const over = JSON.stringify({ bitcoin: { usd: 50000, pad: "x".repeat(MARKET_RESPONSE_LIMIT) } });
  let calls = 0;
  let sawTimeoutSignal = false;
  try {
    globalThis.fetch = ((_input: unknown, init?: RequestInit) => {
      calls += 1;
      sawTimeoutSignal = init?.signal instanceof AbortSignal;
      return Promise.resolve(new Response(over));
    }) as typeof fetch;
    assertEquals(await fetchQuote("BTC", "crypto"), null);
    assertEquals(calls, 1);
    assertEquals(sawTimeoutSignal, true);
  } finally {
    globalThis.fetch = originalFetch;
  }
});
