import { assertEquals } from "jsr:@std/assert";
import {
  guidanceExcerpt,
  htmlToText,
  normalizeGuidanceAtoms,
} from "../../../src/data/guidance.ts";
import { secDocumentCandidates } from "./secGuidance.ts";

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
