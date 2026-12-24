/**
 * The Charter's starting values and its links to the other layers
 * (docs/CHARTER.md §0 idea 5): which sleeve a check-up's role puts a
 * holding in, which size tier its kind of bet sets, and the clause
 * compiler that turns the holder's own sentences into rules (CH1, CH3).
 *
 * Defaults are templates to edit, never advice — the holder signs them.
 */
import type { Archetype, ThesisIntent } from "./types.ts";
import { decimalText } from "./fx.ts";
import type {
  CharterAccount,
  CharterBody,
  RegisteredAccount,
  Sleeve,
  Tier,
  TierCaps,
} from "./charterTypes.ts";

export const SLEEVES: Sleeve[] = ["core", "conviction", "speculation"];
export const TIERS: Tier[] = ["t1", "t2", "t3", "t4"];
export const ACCOUNT_TYPES: RegisteredAccount[] = ["tfsa", "rrsp", "fhsa", "lira", "nonreg"];

/** A6 defaults — percent at cost and at market. */
export const DEFAULT_TIERS: Record<Tier, TierCaps> = {
  t1: { costCapPct: 10, marketCapPct: 15 },
  t2: { costCapPct: 6, marketCapPct: 10 },
  t3: { costCapPct: 3, marketCapPct: 6 },
  t4: { costCapPct: 1.5, marketCapPct: 4 },
};

/** A6 — the thesis "kind of bet" sets the tier (same labels as the dropdown). */
export const ARCHETYPE_TIER: Record<Archetype, Tier> = {
  compounder: "t1",
  index: "t1",
  cyclical: "t2",
  priced_for_perfection: "t2",
  cash_option: "t3",
  crypto_network: "t3",
  milestone: "t4",
};

/** Without a kind of bet, the role stands in. */
const ROLE_TIER: Record<ThesisIntent, Tier> = {
  core: "t1",
  income: "t1",
  growth: "t2",
  hedge: "t2",
  speculative: "t4",
};

export function tierOf(archetype: Archetype | null | undefined, role: ThesisIntent | null): Tier {
  if (archetype) return ARCHETYPE_TIER[archetype];
  return role ? ROLE_TIER[role] : "t2";
}

/** A5.1 — the check-up's role puts the holding in a sleeve. */
export function sleeveOf(role: ThesisIntent | null | undefined): Sleeve | null {
  if (!role) return null;
  if (role === "core") return "core";
  if (role === "speculative") return "speculation";
  return "conviction";
}

const ACCOUNT_DEFAULT: Record<RegisteredAccount, string> = {
  tfsa: "",
  rrsp: "",
  fhsa: "",
  lira: "",
  nonreg: "",
};

const account = (type: RegisteredAccount): CharterAccount => ({
  type,
  held: false,
  job: ACCOUNT_DEFAULT[type],
  goalIds: [],
  roomAvailable: null,
  contributedThisYear: null,
  foreignCost: null,
  t1135Reminder: false,
});

/** The first review falls in January, when the rules pack refreshes (A10.1). */
function nextJanuary(now: Date): string {
  return `${now.getFullYear() + 1}-01-15`;
}

/** A blank Charter with the spec's defaults filled in — every one editable. */
export function emptyCharterBody(now: Date = new Date()): CharterBody {
  return {
    position: {
      snapshotDate: null,
      takeHomeMonthly: null,
      essentialSpendMonthly: null,
      otherIncomeMonthly: null,
      emergencyCash: null,
      emergencyFloorMonths: null,
      netWorth: null,
      employment: null,
      debts: [],
      debtRateThresholdPct: 8,
      insurance: { life: false, disability: false, criticalIllness: false },
      dependants: 0,
    },
    goals: [],
    // Starting values to check against FP Canada's current Projection
    // Assumption Guidelines — shown on every projection, never hidden.
    assumptions: {
      rows: {
        cash: { low: 1.4, base: 2.4, high: 3.4 },
        fixedIncome: { low: 2.4, base: 3.4, high: 4.4 },
        equity: { low: 4.6, base: 6.6, high: 8.6 },
      },
      source:
        "FP Canada Projection Assumption Guidelines (starting values — check the current year)",
      date: now.toISOString().slice(0, 10),
    },
    rehearsal: { date: null, portfolioValue: null, answers: {}, reason: "" },
    accounts: (["tfsa", "rrsp", "fhsa", "lira", "nonreg"] as RegisteredAccount[]).map(account),
    placementOverrides: [],
    allocation: {
      sleeves: {
        core: { targetPct: 65, band: { type: "abs", width: 5 }, reason: "" },
        conviction: { targetPct: 25, band: { type: "abs", width: 5 }, reason: "" },
        speculation: { targetPct: 10, band: { type: "rel", width: 25 }, reason: "" },
      },
      speculationAccounts: ["tfsa", "nonreg"],
      assetClasses: {
        cash: 5,
        fixed_income: 10,
        canadian_equity: 20,
        us_equity: 45,
        intl_equity: 10,
        crypto: 5,
        other: 5,
      },
      themes: [],
      otherThemeCapPct: 15,
    },
    positions: { tiers: structuredClone(DEFAULT_TIERS), letRun: [], trimLadders: [], ownRules: [] },
    cashFlow: {
      amount: null,
      frequency: "biweekly",
      source: "",
      waterfall: ["emergency", "debt", "fhsa", "rrsp", "tfsa", "nonreg"],
      deployment: "recurring",
      windfallMonths: 6,
      broker: "",
      orderTypeRule: "",
    },
    behaviour: {
      precommitments: [],
      coolingOffHours: 48,
      guardrails: {
        maxOutOfPlanPerMonth: 2,
        margin: false,
        momentum: { on: true, days: 5, risePct: 20 },
        headlineHours: 24,
        quietHours: { on: false, from: "23:00", to: "07:00" },
      },
      overrides: [],
    },
    costsRisks: {
      feeBudgetPct: null,
      weightedMerPct: null,
      fxCostPct: null,
      risks: [
        "market",
        "inflation",
        "cash_needed",
        "job_loss",
        "disability",
        "death",
        "concentration",
        "platform",
      ].map((id) => ({ id, covered: false, note: "" })),
      playbooks: { income_drop: "", windfall: "", goal_miss: "", life_event: "" },
    },
    governance: {
      annualReview: nextJanuary(now),
      quarterly: true,
      lastReviewAt: null,
      falsification: [],
      advisorName: "",
    },
  };
}

/**
 * Fills anything a stored body is missing with the defaults, so a body
 * written before a field existed still reads (the same normalising the
 * check-up structure does).
 */
export function normalizeBody(raw: unknown, now: Date = new Date()): CharterBody {
  const base = emptyCharterBody(now);
  if (!raw || typeof raw !== "object") return base;
  const r = raw as Partial<CharterBody>;
  const merge = <T extends object>(d: T, v: unknown): T =>
    v && typeof v === "object" && !Array.isArray(v) ? { ...d, ...(v as Partial<T>) } : d;
  return {
    position: {
      ...merge(base.position, r.position),
      insurance: merge(base.position.insurance, r.position?.insurance),
      debts: Array.isArray(r.position?.debts) ? r.position.debts : [],
    },
    goals: Array.isArray(r.goals) ? r.goals : [],
    assumptions: merge(base.assumptions, r.assumptions),
    rehearsal: merge(base.rehearsal, r.rehearsal),
    accounts: base.accounts.map(
      (d) => ({ ...d, ...(r.accounts ?? []).find((a) => a.type === d.type) }) as CharterAccount,
    ),
    placementOverrides: Array.isArray(r.placementOverrides) ? r.placementOverrides : [],
    allocation: {
      ...merge(base.allocation, r.allocation),
      sleeves: merge(base.allocation.sleeves, r.allocation?.sleeves),
      assetClasses: merge(base.allocation.assetClasses, r.allocation?.assetClasses),
      themes: Array.isArray(r.allocation?.themes) ? r.allocation.themes : [],
    },
    positions: {
      ...merge(base.positions, r.positions),
      tiers: merge(base.positions.tiers, r.positions?.tiers),
    },
    cashFlow: merge(base.cashFlow, r.cashFlow),
    behaviour: {
      ...merge(base.behaviour, r.behaviour),
      guardrails: merge(base.behaviour.guardrails, r.behaviour?.guardrails),
    },
    costsRisks: {
      ...merge(base.costsRisks, r.costsRisks),
      playbooks: merge(base.costsRisks.playbooks, r.costsRisks?.playbooks),
    },
    governance: merge(base.governance, r.governance),
  };
}

/* ---------- The clause compiler (CH1, CH3) ---------- */

export type ClauseSubject =
  | "position"
  | "sleeve:core"
  | "sleeve:conviction"
  | "sleeve:speculation"
  | "cash"
  | "theme"
  | "runway"
  | "trades"
  | "review";
export type ClauseUnit = "pct" | "money" | "months" | "days" | "count";

export type CompiledClause =
  | { kind: "rule"; subject: ClauseSubject; limit: "max" | "min"; value: number; unit: ClauseUnit }
  | { kind: "reason" }
  | { kind: "none"; missing: "number" | "unit" | "subject" | "text" };

const UNIT_OF: Record<ClauseSubject, ClauseUnit> = {
  position: "pct",
  "sleeve:core": "pct",
  "sleeve:conviction": "pct",
  "sleeve:speculation": "pct",
  cash: "pct",
  theme: "pct",
  runway: "months",
  trades: "count",
  review: "days",
};

const SUBJECTS: [RegExp, ClauseSubject][] = [
  [/sp[ée]culat/i, "sleeve:speculation"],
  [/conviction/i, "sleeve:conviction"],
  [/\bcore\b|\bnoyau\b|\bbase\b/i, "sleeve:core"],
  [/emergenc|urgence|runway|coussin/i, "runway"],
  [/\btrades?\b|op[ée]rations?|transactions?|overrides?|d[ée]rogations?/i, "trades"],
  [/\breview|r[ée]vision|revue/i, "review"],
  [/\bth[eè]mes?\b|\bsector|secteur/i, "theme"],
  [/\bcash\b|liquidit|encaisse/i, "cash"],
  [/holding|position|stock|share|titre|placement|action|ticker|name/i, "position"],
];

/**
 * Compiles one sentence into a rule, a reason, or nothing. A rule needs a
 * subject the app can measure, a number and a unit ("No single holding
 * above 12%"); a sentence starting "Because…" is a reason. Anything else
 * ("invest for the long term") doesn't compile (CH1).
 */
export function compileClause(text: string): CompiledClause {
  const s = text.trim();
  if (!s) return { kind: "none", missing: "text" };
  if (/^(because|since|parce que|car|puisque)\b/i.test(s)) return { kind: "reason" };
  const num =
    /(-?\$?\s?\d[\d\s,]*(?:[.,]\d+)?)\s*(%|percent|pour\s?cent|\$|months?|mois|days?|jours?|trades?|op[ée]rations?|times|fois)?/i.exec(
      s,
    );
  if (!num) return { kind: "none", missing: "number" };
  const subject = SUBJECTS.find(([re]) => re.test(s))?.[1];
  if (!subject) return { kind: "none", missing: "subject" };
  const raw = num[1];
  const cleaned = raw
    .replace(/[$\s]/g, "")
    .replace(/,(?=\d{3}\b)/g, "")
    .replace(",", ".");
  const exact = decimalText(cleaned);
  const numeric = exact === null ? NaN : Number(exact);
  const value = Number.isFinite(numeric) && decimalText(numeric) === exact ? numeric : NaN;
  const word = (num[2] ?? "").toLowerCase();
  const unit: ClauseUnit | null = /%|percent|pour/.test(word)
    ? "pct"
    : word === "$" || raw.includes("$")
      ? "money"
      : /^month|^mois/.test(word)
        ? "months"
        : /^day|^jour/.test(word)
          ? "days"
          : /trade|op[ée]ration|times|fois/.test(word)
            ? "count"
            : null;
  // Trades are counted, so the count needs no unit word of its own.
  const shown = unit ?? (subject === "trades" ? "count" : null);
  if (shown === null || shown !== UNIT_OF[subject] || !Number.isFinite(value))
    return { kind: "none", missing: "unit" };
  const min =
    /at least|minimum|\bmin\b|au moins|never .*(below|under)|not .*(below|under)|jamais .*(sous|moins)|pas .*(sous|moins)/i.test(
      s,
    );
  return { kind: "rule", subject, limit: min ? "min" : "max", value, unit: shown };
}

/** Which part of the body each article writes (docs/CHARTER.md §2). */
export const ARTICLE_KEYS: Record<string, (keyof CharterBody)[]> = {
  a1: ["position"],
  a2: ["goals", "assumptions"],
  a3: ["rehearsal"],
  a4: ["accounts", "placementOverrides"],
  a5: ["allocation"],
  a6: ["positions"],
  a7: ["cashFlow"],
  a8: ["behaviour"],
  a9: ["costsRisks"],
  a10: ["governance"],
};

/** The articles a new version changed — the version history's diff. */
export function changedArticles(before: CharterBody, after: CharterBody): string[] {
  return Object.entries(ARTICLE_KEYS)
    .filter(([, keys]) => keys.some((k) => JSON.stringify(before[k]) !== JSON.stringify(after[k])))
    .map(([id]) => id);
}
