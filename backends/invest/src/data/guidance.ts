/**
 * Official-guidance evidence extraction support. The model may propose
 * guidance atoms only from cited official document rows; deterministic code
 * validates shape, citation, independence, horizon, units, and whether the
 * numeric value is actually present in the supplied excerpt. Invalid atoms
 * are dropped before they reach review payloads or snapshots.
 */
import { type EvidenceAtom, validateEvidenceAtom } from "./evidenceAtoms.ts";

const GUIDANCE_KIND = "guidance" as const;
const MAX_GUIDANCE_HORIZON_YEARS = 5;

const isRecord = (v: unknown): v is Record<string, unknown> =>
  v !== null && typeof v === "object" && !Array.isArray(v);
const finite = (v: unknown): v is number =>
  typeof v === "number" && Number.isFinite(v);

/** Small HTML-to-text normalizer for filing exhibits. It deliberately keeps
    words and numbers, not tables or layout fidelity. */
export function htmlToText(html: string): string {
  return html
    .replace(/<script[\s\S]*?<\/script>/gi, " ")
    .replace(/<style[\s\S]*?<\/style>/gi, " ")
    .replace(/<\/(?:p|div|tr|li|h[1-6])>/gi, ". ")
    .replace(/<br\s*\/?>/gi, ". ")
    .replace(/<[^>]+>/g, " ")
    .replace(/&#0?39;|&apos;/gi, "'")
    .replace(/&#0?34;|&quot;/gi, '"')
    .replace(/&#8216;|&#8217;/gi, "'")
    .replace(/&#8220;|&#8221;/gi, '"')
    .replace(/&#8212;|&#8211;/gi, "—")
    .replace(/&middot;/gi, ". ")
    .replace(/&[lr]dquo;/gi, '"')
    .replace(/&[lr]squo;/gi, "'")
    .replace(/&ndash;|&mdash;/gi, "—")
    .replace(/&nbsp;/gi, " ")
    .replace(/&amp;/gi, "&")
    .replace(/&#(x?[0-9a-f]+);/gi, (_, n) => {
      const code = n.toLowerCase().startsWith("x")
        ? parseInt(n.slice(1), 16)
        : Number(n);
      return Number.isFinite(code) && code > 0 && code <= 0x10ffff
        ? String.fromCodePoint(code)
        : " ";
    })
    .replace(/[•●▪]/g, ". ")
    .replace(/(?:\.\s*){2,}/g, ". ")
    .replace(/\s+/g, " ")
    .trim();
}

function sentences(text: string): string[] {
  return text
    .split(/(?<=[.!?])\s+(?=[A-Z0-9“"'])/)
    .map((s) => s.trim())
    .filter((s) => s.length >= 30);
}

const GUIDANCE_WORDS =
  /\b(?:we\s+(?:now\s+)?expect|expects?|anticipates?|forecast(?:s|ing)?|projects?\s+(?:[^.]{0,25}\s+)?(?:revenue|sales|eps|earnings|margin|cash\s+flow|growth)|targets?\s+(?:revenue|sales|eps|earnings|margin|cash\s+flow)|guidance\s+(?:of|for|now|is|calls?)|outlook\s+(?:of|for|is|calls?))\b/i;
const OPERATING_METRIC_WORDS =
  /\b(?:revenue|sales|eps|earnings\s+per\s+share|margin|cash\s+flow|capex|capital\s+expenditures?|backlog|bookings|growth)\b/i;
const NUMERIC_GUIDANCE =
  /(?:\d+(?:\.\d+)?\s*(?:%|percent|percentage\s+points?)|\$\s*\d+(?:\.\d+)?\s*(?:billion|million|thousand)?|\b\d+(?:\.\d+)?\s*(?:billion|million)\b)/i;
const DISCLAIMER_WORDS =
  /\bforward-looking\s+statements?|safe\s+harbor|private\s+securities\s+litigation\s+reform\s+act|actual\s+results\s+(?:may|could)\s+differ\b/i;
const MACROECONOMIC_COMMENTARY =
  /\b(?:unemployment|inflation|gdp|interest\s+rates?|economic\s+growth|economy|recession|consumer\s+spending)\b/i;

/** Extract only sentences that look like explicit numeric operating guidance.
    Returns null when the document merely contains forward-looking boilerplate. */
export function guidanceExcerpt(text: string, maxChars = 1800): string | null {
  const picked: string[] = [];
  let pendingLead: string | null = null;
  let guidanceListWindow = 0;
  for (const sentence of sentences(text)) {
    const clean = !DISCLAIMER_WORDS.test(sentence) &&
      !MACROECONOMIC_COMMENTARY.test(sentence);
    const directGuidance = clean &&
      GUIDANCE_WORDS.test(sentence) &&
      OPERATING_METRIC_WORDS.test(sentence) &&
      NUMERIC_GUIDANCE.test(sentence);
    const guidanceLead = clean &&
      GUIDANCE_WORDS.test(sentence) &&
      /(?:expect|guidance|outlook|forecast|project)/i.test(sentence) &&
      /(?::|as follows)\.?\s*$/i.test(sentence) &&
      !NUMERIC_GUIDANCE.test(sentence);
    if (directGuidance) {
      if (pendingLead && !picked.includes(pendingLead)) {
        picked.push(pendingLead);
      }
      pendingLead = null;
      guidanceListWindow = 0;
      picked.push(sentence);
    } else if (guidanceLead) {
      /* A later forward-looking boilerplate sentence can also say "expect".
         Once numeric guidance has been captured, do not append another bare
         lead; it would contaminate the excerpt rather than add evidence. */
      if (!picked.length) {
        pendingLead = sentence;
        guidanceListWindow = 4;
      }
    } else if (
      pendingLead !== null &&
      guidanceListWindow > 0 &&
      clean &&
      OPERATING_METRIC_WORDS.test(sentence) &&
      NUMERIC_GUIDANCE.test(sentence)
    ) {
      if (!picked.includes(pendingLead)) picked.push(pendingLead);
      pendingLead = null;
      guidanceListWindow = 0;
      picked.push(sentence);
    }
    if (guidanceListWindow > 0) {
      guidanceListWindow -= 1;
      if (guidanceListWindow === 0 && pendingLead !== null && !picked.length) {
        pendingLead = null;
      }
    }
    if (picked.length >= 5) break;
  }
  const usable = picked.filter((sentence) =>
    OPERATING_METRIC_WORDS.test(sentence) && NUMERIC_GUIDANCE.test(sentence)
  );
  if (!usable.length) return null;
  const out = picked.join(" ").replace(/\s+/g, " ").trim();
  return out.length > maxChars
    ? `${out.slice(0, maxChars - 1).trimEnd()}…`
    : out;
}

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
  "bank",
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
    release or filer name. A missing quote name fails closed. */
export function issuerNameMatches(author: string, quoteName: string): boolean {
  const authorKeys = new Set(nameKeys(author));
  return nameKeys(quoteName).some((word) => authorKeys.has(word));
}

function numberAppears(n: number, text: string): boolean {
  if (!Number.isFinite(n)) return false;
  const rounded = Math.abs(n) < 10
    ? n.toFixed(1).replace(/\.0$/, "")
    : String(Math.round(n * 10) / 10);
  const candidates = new Set([
    String(n),
    rounded,
    String(Math.round(n)),
    n.toFixed(1).replace(/\.0$/, ""),
    n.toFixed(2).replace(/0+$/, "").replace(/\.$/, ""),
  ]);
  return [...candidates].some((raw) => {
    if (!raw || raw === "NaN") return false;
    const escaped = raw.replace(/[.*+?^${}()|[\]\\]/g, "\\$&");
    return new RegExp(`(?<![\\d.])${escaped}(?![\\d.])`).test(text);
  });
}

function numericValues(atom: Partial<EvidenceAtom>): number[] {
  const out: number[] = [];
  if (finite(atom.value)) out.push(atom.value);
  if (isRecord(atom.range)) {
    for (const key of ["low", "base", "high"] as const) {
      const value = atom.range[key];
      if (finite(value)) out.push(value);
    }
  }
  return out;
}

/** Validate model-proposed guidance atoms. `sourceTextById` must contain the
    exact excerpts supplied to the model for guidance source ids; percentage
    atoms with numbers absent from those excerpts are rejected. */
export function normalizeGuidanceAtoms(
  raw: unknown,
  citedSourceIds: readonly string[],
  sourceTextById: ReadonlyMap<string, string>,
  now = new Date(),
): EvidenceAtom[] {
  if (!Array.isArray(raw)) return [];
  const atoms: EvidenceAtom[] = [];
  for (const item of raw.slice(0, 8)) {
    if (!isRecord(item) || item.kind !== GUIDANCE_KIND) continue;
    const atom = item as unknown as EvidenceAtom;
    if (atom.independence !== "company") continue;
    if (
      !finite(atom.horizonYears) || atom.horizonYears <= 0 ||
      atom.horizonYears > MAX_GUIDANCE_HORIZON_YEARS
    ) {
      continue;
    }
    const guidanceSourceIds = Array.isArray(atom.sourceIds)
      ? atom.sourceIds.filter((id) => id.startsWith("guidance:"))
      : [];
    if (!guidanceSourceIds.length) continue;
    const validation = validateEvidenceAtom(atom, citedSourceIds, now);
    if (!validation.valid) continue;
    const text = guidanceSourceIds.map((id) => sourceTextById.get(id) ?? "")
      .join("\n");
    if (text) {
      let numbersVerified = true;
      if (finite(atom.value) && !numberAppears(atom.value, text)) {
        numbersVerified = false;
      }
      if (isRecord(atom.range)) {
        const low = atom.range.low;
        const base = atom.range.base;
        const high = atom.range.high;
        /* A base equal to the midpoint is deterministic arithmetic, not an
           invented number; endpoints themselves must still be explicit. */
        const baseAllowed = finite(low) && finite(high) && finite(base) &&
          (numberAppears(base, text) ||
            Math.abs(base - (low + high) / 2) < 0.005);
        if (
          !finite(low) || !finite(high) || !finite(base) ||
          !numberAppears(low, text) || !numberAppears(high, text) ||
          !baseAllowed
        ) {
          numbersVerified = false;
        }
      }
      if (!numbersVerified && numericValues(atom).length) continue;
    }
    atoms.push(atom);
  }
  return atoms;
}
