import { assertEquals } from "jsr:@std/assert";
import {
  guidanceExcerpt,
  htmlToText,
  normalizeGuidanceAtoms,
} from "../../../src/data/guidance.ts";
import {
  GUIDANCE_EXTRACTION_VERSION,
  secDocumentCandidates,
} from "./secGuidance.ts";
import { guidanceDocumentDbRow } from "./guidanceDocuments.ts";
import {
  articleMatchesTicker,
  canadianBaseSymbol,
  globeNewswireSearchResults,
  issuerNameMatches,
} from "./canadianGuidance.ts";

const now = new Date("2026-12-15T12:00:00Z");

Deno.test("htmlToText and guidanceExcerpt keep explicit numeric operating guidance", () => {
  const html =
    `<html><style>x{}</style><p>Forward-looking statements involve risk.</p>
    <p>We expect fiscal 2027 revenue growth of 12% to 14% and operating margin of about 31%.</p>
    <p>Actual results may differ materially.</p></html>`;
  const excerpt = guidanceExcerpt(htmlToText(html));
  assertEquals(excerpt?.includes("12% to 14%"), true);
  assertEquals(excerpt?.includes("operating margin"), true);
});

Deno.test("guidanceExcerpt rejects forward-looking boilerplate without numeric guidance", () => {
  const text =
    "This report contains forward-looking statements. We expect actual results may differ materially because of risks and uncertainties.";
  assertEquals(guidanceExcerpt(htmlToText(text)), null);
});

Deno.test("SEC document candidates prefer earnings release exhibits", () => {
  const ranked = secDocumentCandidates(
    [
      "index.html",
      "R1.htm",
      "aapl-20261102.htm",
      "a8-kex991q4202609262026.htm",
      "a8-kex231financing.htm",
    ],
    "aapl-20261102.htm",
  );
  assertEquals(ranked[0], "a8-kex991q4202609262026.htm");
  assertEquals(ranked.includes("index.html"), false);
  assertEquals(ranked.includes("R1.htm"), false);
});

Deno.test("model-proposed guidance atoms are validated against citations and excerpt numbers", () => {
  const source = new Map([
    ["guidance:AAPL:1", "We expect fiscal 2027 revenue growth of 12% to 14%."],
  ]);
  const atom = {
    kind: "guidance",
    metric: "revenue_growth",
    horizonYears: 1,
    direction: "neutral",
    value: 12,
    unit: "pct",
    asOf: "2026-12-01T00:00:00Z",
    sourceIds: ["guidance:AAPL:1"],
    independence: "company",
    confidence: "medium",
  };
  const accepted = normalizeGuidanceAtoms(
    [atom],
    ["guidance:AAPL:1"],
    source,
    now,
  );
  assertEquals(accepted.length, 1);
  assertEquals(
    normalizeGuidanceAtoms(
      [{ ...atom, value: 18 }],
      ["guidance:AAPL:1"],
      source,
      now,
    ).length,
    0,
  );
  assertEquals(
    normalizeGuidanceAtoms(
      [{ ...atom, independence: "market" }],
      ["guidance:AAPL:1"],
      source,
      now,
    ).length,
    0,
  );
  assertEquals(
    normalizeGuidanceAtoms(
      [{ ...atom, sourceIds: ["news:1"] }],
      ["guidance:AAPL:1", "news:1"],
      source,
      now,
    ).length,
    0,
  );
});

Deno.test("guidance atom ranges are accepted when every endpoint is in the excerpt", () => {
  const source = new Map([
    [
      "guidance:MSFT:1",
      "We expect revenue growth of 12% to 14% for the fiscal year.",
    ],
  ]);
  const atom = {
    kind: "guidance",
    metric: "revenue_growth",
    horizonYears: 1,
    direction: "neutral",
    value: null,
    unit: "pct",
    range: { low: 12, base: 13, high: 14 },
    asOf: "2026-12-01T00:00:00Z",
    sourceIds: ["guidance:MSFT:1"],
    independence: "company",
    confidence: "medium",
  };
  assertEquals(
    normalizeGuidanceAtoms([atom], ["guidance:MSFT:1"], source, now).length,
    1,
  );
});

Deno.test("guidance document rows carry source and extractor provenance", () => {
  const row = guidanceDocumentDbRow({
    id: "guidance:AAPL:1",
    symbol: "AAPL",
    source: "sec_edgar",
    extractorVersion: GUIDANCE_EXTRACTION_VERSION,
    title: "SEC 8-K guidance exhibit, 2026-12-01",
    url: "https://www.sec.gov/example.htm",
    publishedAt: "2026-12-01T00:00:00Z",
    excerpt: "We expect fiscal 2027 revenue growth of 12% to 14%.",
  });
  assertEquals(row.extractor_version, "guidance_excerpt_v1");
  assertEquals(row.asset_class, "equity");
  assertEquals(row.source, "sec_edgar");
});

Deno.test("GlobeNewswire search parsing extracts only result cards", () => {
  const html =
    `<ul><li class="row"><div class="date-source"><span>Oct 06, 2025</span></div>
    <div class="mainLink"><a href="/news-release/2025/10/06/3162108/0/en/example.html">Primaris REIT raises guidance</a></div></li>
    <li class="row"><div class="mainLink"><a href="/noise">Noise without date</a></div></li></ul>`;
  const rows = globeNewswireSearchResults(html);
  assertEquals(rows.length, 1);
  assertEquals(rows[0]?.title, "Primaris REIT raises guidance");
  assertEquals(
    rows[0]?.url,
    "https://rss.globenewswire.com/news-release/2025/10/06/3162108/0/en/example.html",
  );
});

Deno.test("Canadian guidance matching requires exact normalized ticker and issuer source", () => {
  assertEquals(canadianBaseSymbol("PMZ-UN.TO"), "PMZ-UN");
  assertEquals(canadianBaseSymbol("AAPL"), null);
  const html = '<meta name="ticker" content="TSX:PMZ.UN,TSX:PMZ-UN" />';
  assertEquals(articleMatchesTicker(html, "PMZ-UN"), true);
  assertEquals(articleMatchesTicker(html, "PMZ"), false);
  assertEquals(
    articleMatchesTicker(
      '<meta name="ticker" content="NYSE:PMZ-UN" />',
      "PMZ-UN",
    ),
    false,
  );
  assertEquals(
    issuerNameMatches(
      "Primaris Real Estate Investment Trust",
      "Primaris REIT",
    ),
    true,
  );
  assertEquals(
    issuerNameMatches("Hagens Berman Sobol Shapiro LLP", "Primaris REIT"),
    false,
  );
});

Deno.test("guidanceExcerpt rejects macroeconomic commentary as company guidance", () => {
  const text =
    "TD Economics expects that unemployment will decline over the coming quarters, supported by an improvement in economic growth of 2%.";
  assertEquals(guidanceExcerpt(htmlToText(text)), null);
});

Deno.test("guidanceExcerpt keeps numeric operating bullets after an explicit outlook lead", () => {
  const html = `<p>For the fourth quarter of 2026, we expect:</p>
    <p>Revenue to grow at a low-thirties percentage rate on a year-over-year basis;</p>
    <p>Operating expenses as a percentage of revenue to be 29% to 30%;</p>`;
  const excerpt = guidanceExcerpt(htmlToText(html));
  assertEquals(excerpt?.includes("we expect"), true);
  assertEquals(excerpt?.includes("29% to 30%"), true);
});

Deno.test("guidanceExcerpt does not treat narrative expectations as a bullet-list lead", () => {
  const text =
    "We expect another year of predictable growth, supported by strong utilization of our assets. " +
    "Growth will be supported by roughly $18 billion of secured growth projects.";
  assertEquals(guidanceExcerpt(htmlToText(text)), null);
});

Deno.test("guidanceExcerpt accepts an outlook lead naming the operating metric", () => {
  const text =
    "For the fourth quarter of 2026, we expect revenue as follows. " +
    "Revenue to be $2.0 billion to $2.2 billion.";
  const excerpt = guidanceExcerpt(htmlToText(text));
  assertEquals(excerpt?.includes("we expect revenue"), true);
  assertEquals(excerpt?.includes("$2.0 billion"), true);
});
