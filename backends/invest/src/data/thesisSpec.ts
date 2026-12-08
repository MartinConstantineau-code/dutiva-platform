/**
 * The investment thesis principles (docs/THESIS-PRINCIPLES.md, D17) as
 * code: archetype defaults, role caps, the lint rules and the lifecycle.
 * One module for the editor, the server's accept path and Tally's draft
 * checks, so "is this check-up ready?" has one answer everywhere.
 *
 * Lint returns rule IDs and counts, never wording — the surfaces say them
 * in both languages (src/i18n/thesisLint.ts); the server and the draft
 * gate use the IDs.
 */
import type {
  Archetype,
  BusinessCheck,
  DriverCategory,
  ExpectedDrawdown,
  NextReview,
  StrategyRule,
  ThesisDriver,
  ThesisIntent,
  ThesisStatus,
  TriggerOperator,
  TriggerPersistence,
  TriggerSource,
} from "./types.ts";

export const ARCHETYPES: Archetype[] = [
  "compounder",
  "cyclical",
  "priced_for_perfection",
  "milestone",
  "cash_option",
  "crypto_network",
  "index",
];

/** §4 defaults — starting points the holder tunes. */
export const ARCHETYPE_DEFAULTS: Record<
  Archetype,
  { drawdown: ExpectedDrawdown; role: ThesisIntent; categories: DriverCategory[] }
> = {
  compounder: {
    drawdown: { minPct: 20, maxPct: 35 },
    role: "core",
    categories: ["growth", "quality", "durability"],
  },
  cyclical: {
    drawdown: { minPct: 30, maxPct: 50 },
    role: "growth",
    categories: ["growth", "quality", "external"],
  },
  priced_for_perfection: {
    drawdown: { minPct: 40, maxPct: 60 },
    role: "growth",
    categories: ["growth", "execution", "durability"],
  },
  milestone: {
    drawdown: { minPct: 50, maxPct: 80 },
    role: "speculative",
    categories: ["execution", "balance_sheet"],
  },
  cash_option: {
    drawdown: { minPct: 50, maxPct: 80 },
    role: "speculative",
    categories: ["balance_sheet", "growth", "quality"],
  },
  crypto_network: {
    drawdown: { minPct: 60, maxPct: 85 },
    role: "speculative",
    categories: ["growth", "durability", "external"],
  },
  index: {
    drawdown: { minPct: 20, maxPct: 35 },
    role: "core",
    categories: ["quality", "durability"],
  },
};

export const DRIVER_CATEGORIES: DriverCategory[] = [
  "growth",
  "quality",
  "durability",
  "balance_sheet",
  "execution",
  "external",
];
export const TRIGGER_OPERATORS: TriggerOperator[] = ["<", "<=", ">", ">=", "="];
export const TRIGGER_PERSISTENCE: TriggerPersistence[] = [
  "single_event",
  "1_quarter",
  "2_consecutive_quarters",
  "3_months",
];
export const TRIGGER_SOURCES: TriggerSource[] = [
  "earnings_release",
  "earnings_guidance",
  "filing",
  "company_announcement",
  "on_chain",
  "etf_flows",
  "news",
];

/** §6 — the most one position should weigh, by role (percent of portfolio). */
export const ROLE_CAP_PCT: Record<ThesisIntent, number> = {
  core: 15,
  growth: 8,
  income: 15,
  speculative: 4,
  hedge: 10,
};

/** A broken check-up's decision window (§5.1). */
export const DECIDE_DAYS = 14;

export type LintId =
  "L1" | "L2" | "L3" | "L4" | "L5" | "L6" | "L7" | "L8" | "L9" | "L13" | "L14" | "L18" | "L19";

export interface LintFinding {
  id: LintId;
  severity: "error" | "warn";
  /** How many things it counts (drivers, triggers, words) — for the sentence. */
  count?: number;
}

export interface ThesisShape {
  archetype?: Archetype | null;
  intent?: ThesisIntent | null;
  thesis?: string | null;
  drivers?: ThesisDriver[] | null;
  checks?: BusinessCheck[] | null;
  breakRules?: StrategyRule[] | null;
  driftRules?: StrategyRule[] | null;
  expectedDrawdown?: ExpectedDrawdown | null;
  nextReview?: NextReview | null;
  notBettingOn?: string | null;
}

const words = (s: string | null | undefined) => (s ?? "").split(/\s+/).filter(Boolean).length;

/* L6: the stock's own price, market value or valuation as what a trigger
   measures (D24) — not a price inside the business: what an acquisition
   cost, or what flash memory sells for, is a business fact. */
const PRICE_WORDS =
  /\b(share price|stock price|price target|target price|market cap(?:itali[sz]ation)?|valuation|p\/e|forward p\/e|price[- ]to[- ](?:earnings|sales|book)|cours de l'action|cours boursier|capitalisation boursière)\b/i;
/** A measure that is the price itself: "Price", "The price falls below 160", "Cours". */
const PRICE_ITSELF = /^(?:the |its |le |son )?(?:price|prix|cours)\b(?!\s+(?:of|de|du|des|d')\b)/i;
const priceTrigger = (c: BusinessCheck) =>
  PRICE_WORDS.test(triggerText(c)) ||
  [c.metric, c.label].some((s) => !!s && PRICE_ITSELF.test(s.trim()));
/* L19: vague words that need a number beside them. */
const VAGUE =
  /\b(significant(?:ly)?|strong(?:ly)?|slows?|slowing|weak(?:ens|ening)?|meaningful(?:ly)?|substantial(?:ly)?)\b/i;
const hasNumber = (s: string) => /\d/.test(s);

/** Text a trigger is judged on: what it measures, else its words. */
const triggerText = (c: BusinessCheck) =>
  [c.metric, c.label, c.question].filter((x): x is string => !!x && !!x.trim()).join(" ");

export function lintThesis(x: ThesisShape, now: Date = new Date()): LintFinding[] {
  const out: LintFinding[] = [];
  const drivers = x.drivers ?? [];
  const checks = x.checks ?? [];
  const breaks = checks.filter((c) => c.bucket === "break");
  const drifts = checks.filter((c) => c.bucket === "drift");

  if (!x.archetype || !x.intent) out.push({ id: "L1", severity: "error" });
  const n = words(x.thesis);
  if (n < 60 || n > 120) out.push({ id: "L2", severity: "warn", count: n });
  if (drivers.length < 2 || drivers.length > 4)
    out.push({ id: "L3", severity: "error", count: drivers.length });
  const driverIds = new Set(drivers.map((d) => d.id));
  const unlinkedDrivers = drivers.filter((d) => !checks.some((c) => c.driverId === d.id)).length;
  const orphanTriggers = checks.filter((c) => !c.driverId || !driverIds.has(c.driverId)).length;
  if (drivers.length && (unlinkedDrivers || orphanTriggers))
    out.push({ id: "L4", severity: "error", count: unlinkedDrivers + orphanTriggers });
  const incomplete = checks.filter(
    (c) =>
      !c.metric?.trim() ||
      !c.operator ||
      c.threshold === null ||
      c.threshold === undefined ||
      String(c.threshold).trim() === "" ||
      !c.source,
  ).length;
  if (incomplete) out.push({ id: "L5", severity: "error", count: incomplete });
  const priced =
    (x.breakRules?.length ?? 0) + (x.driftRules?.length ?? 0) + checks.filter(priceTrigger).length;
  if (priced) out.push({ id: "L6", severity: "error", count: priced });
  if (breaks.length < 1 || breaks.length > 3 || drifts.length < 2 || drifts.length > 5)
    out.push({ id: "L7", severity: "error" });
  const dd = x.expectedDrawdown;
  if (
    !dd ||
    !Number.isFinite(dd.minPct) ||
    !Number.isFinite(dd.maxPct) ||
    dd.minPct < 0 ||
    dd.maxPct > 100 ||
    dd.minPct > dd.maxPct
  )
    out.push({ id: "L8", severity: "error" });
  /* L9 (D23): a milestone bet needs its milestones dated — at least one
     driver with a date to check it by. Drivers that aren't milestones
     (margins, contracts, partners) don't take a date. */
  if (x.archetype === "milestone" && drivers.length > 0 && !drivers.some((d) => d.checkpointDate))
    out.push({ id: "L9", severity: "error" });
  if (x.archetype === "cash_option" && !x.notBettingOn?.trim())
    out.push({ id: "L13", severity: "error" });
  const nr = x.nextReview;
  const due = nr?.date ? Date.parse(nr.date) : NaN;
  if (!nr || (nr.kind === "date" && !(due > now.getTime())) || (nr.date && !(due > now.getTime())))
    out.push({ id: "L18", severity: "warn" });
  const vague = checks.filter((c) => {
    const t = triggerText(c);
    return VAGUE.test(t) && !hasNumber(`${t} ${c.threshold ?? ""}`);
  }).length;
  if (vague) out.push({ id: "L19", severity: "warn", count: vague });
  return out;
}

export const lintErrors = (f: LintFinding[]) => f.filter((x) => x.severity === "error");

/**
 * L14: a trigger that has reached (answered "no") was removed or had its
 * threshold, operator or persistence changed. Returns the ids; a change
 * to any of them needs a logged rewrite reason.
 */
export function loosenedFired(
  before: BusinessCheck[],
  after: BusinessCheck[],
  firedIds: Set<string>,
): string[] {
  const next = new Map(after.map((c) => [c.id, c]));
  return before
    .filter((c) => firedIds.has(c.id))
    .filter((c) => {
      const n = next.get(c.id);
      return (
        !n ||
        String(n.threshold ?? "") !== String(c.threshold ?? "") ||
        (n.operator ?? "") !== (c.operator ?? "") ||
        (n.persistence ?? "") !== (c.persistence ?? "") ||
        n.bucket !== c.bucket
      );
    })
    .map((c) => c.id);
}

export type ThesisState = "draft" | "active" | "watch" | "broken" | "unchecked";

/**
 * §7.1 onto the one status scale (D4): a check-up failing an error-level
 * rule is a Draft ("Not ready") whatever its stored verdict; otherwise the
 * server's verdict names the state.
 */
export function thesisState(
  x: ThesisShape & { status: ThesisStatus },
  findings: LintFinding[] = lintThesis(x),
): ThesisState {
  if (lintErrors(findings).length) return "draft";
  switch (x.status) {
    case "broken":
      return "broken";
    case "drifting":
      return "watch";
    case "healthy":
      return "active";
    default:
      return "unchecked";
  }
}

/** The day a broken check-up's decision is due, or null. */
export function decideBy(brokenSince: string | null | undefined): string | null {
  const t = brokenSince ? Date.parse(brokenSince) : NaN;
  return Number.isFinite(t) ? new Date(t + DECIDE_DAYS * 86_400_000).toISOString() : null;
}

/** Drivers as stored: text required, a known category, at most 4, ids minted. */
export function normalizeDrivers(raw: unknown): ThesisDriver[] {
  if (!Array.isArray(raw)) return [];
  const out: ThesisDriver[] = [];
  for (const item of raw) {
    if (!item || typeof item !== "object") continue;
    const o = item as Record<string, unknown>;
    const text = typeof o.text === "string" ? o.text.trim().slice(0, 240) : "";
    if (!text) continue;
    const category = DRIVER_CATEGORIES.includes(o.category as DriverCategory)
      ? (o.category as DriverCategory)
      : "growth";
    const date =
      typeof o.checkpointDate === "string" && !Number.isNaN(Date.parse(o.checkpointDate))
        ? o.checkpointDate.slice(0, 10)
        : null;
    const fr = typeof o.textFr === "string" ? o.textFr.trim().slice(0, 240) : "";
    out.push({
      id: typeof o.id === "string" && o.id.trim() ? o.id.trim() : crypto.randomUUID(),
      text,
      ...(fr ? { textFr: fr } : {}),
      category,
      ...(date ? { checkpointDate: date } : {}),
    });
    if (out.length >= 4) break;
  }
  return out;
}

export function normalizeDrawdown(raw: unknown): ExpectedDrawdown | null {
  if (!raw || typeof raw !== "object") return null;
  const o = raw as Record<string, unknown>;
  const min = Number(o.minPct ?? o.min_pct);
  const max = Number(o.maxPct ?? o.max_pct);
  if (!Number.isFinite(min) || !Number.isFinite(max) || min < 0 || max > 100 || min > max)
    return null;
  return { minPct: Math.round(min), maxPct: Math.round(max) };
}

export function normalizeNextReview(raw: unknown): NextReview | null {
  if (!raw || typeof raw !== "object") return null;
  const o = raw as Record<string, unknown>;
  const kind = ["earnings", "date", "event"].includes(String(o.kind))
    ? (String(o.kind) as NextReview["kind"])
    : null;
  if (!kind) return null;
  const date =
    typeof o.date === "string" && !Number.isNaN(Date.parse(o.date)) ? o.date.slice(0, 10) : null;
  const note = typeof o.note === "string" ? o.note.trim().slice(0, 120) : "";
  const dateFrom = o.dateFrom === "holder" || o.dateFrom === "market" ? o.dateFrom : null;
  return {
    kind,
    ...(date ? { date } : {}),
    ...(note ? { note } : {}),
    ...(date && dateFrom ? { dateFrom } : {}),
    ...(date && dateFrom === "market" && o.estimate === true ? { estimate: true } : {}),
  };
}

export const isArchetype = (v: unknown): v is Archetype => ARCHETYPES.includes(v as Archetype);
