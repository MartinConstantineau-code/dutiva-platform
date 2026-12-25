/**
 * charterDraft.ts — the §5 allowlist: the one table of fields Tally may
 * draft, each with a typed schema and, for a limit, the direction that
 * tightens. Pure — shared by the chat gate, the accept path and the
 * seed mirror.
 *
 * A field not in DRAFTABLE is refused; a value that doesn't match its
 * schema is refused; a limit only moves in its tightening direction
 * against the draft's current value — a loosening is refused at the
 * gate and the holder loosens it themselves in the Builder. Whole
 * objects (allocation, behaviour, a band) are never in the table.
 *
 * Never in the table, by rule: the risk profile, tolerance and capacity
 * (rehearsal.* — the rehearsal decides); what a lint override, the
 * decision log or a completed review lives in (placementOverrides.*,
 * behaviour.overrides.*, governance.lastReviewAt); the guardrail
 * machinery the holder switches on and off in the Builder
 * (guardrails.margin, .momentum.*, .quietHours.*); provenance
 * (assumptions.source/date); generated ids; and the Charter's status —
 * which isn't a body field at all.
 *
 * NEVER_DRAFTABLE names those prefixes explicitly so the Deno
 * completeness test can prove every leaf under the body lands in
 * DRAFTABLE or here — a new body field can't slip through unlisted.
 */
import { decimalText } from "./fx.ts";

export interface CharterClausePayload {
  /** "a1".."a10" — the article the clause belongs to. */
  article: string;
  /** Dot path inside the body, e.g. "allocation.sleeves.speculation.band.width". */
  field: string;
  /** The proposed value — must match the field's schema. */
  value: unknown;
  /** The clause in the holder's words — what the review card shows. */
  text: string;
  /** Why — optional prose; scanned by the text rules too. */
  reason?: string;
  /** Rules-pack citation — required when the clause states a tax figure. */
  packVersion?: string;
  packDate?: string;
  /** Hash of the normalized draft body the clause was written against. */
  baseHash?: string;
}

/* ------------------------------------------------------------------ */
/* Value schemas                                                       */
/* ------------------------------------------------------------------ */

export type Schema =
  | { kind: "text"; maxLen: number }
  | { kind: "number"; min?: number; max?: number }
  | { kind: "enum"; values: readonly string[] }
  | { kind: "bool" }
  | { kind: "date" }
  /** {low,base,high} — low ≤ base ≤ high, each inside [min,max], and
      high − low ≥ minSpread: an all-but-equal triple is a one-point
      projection and reads as promise_return; out of bounds is
      bad_shape. Bounds and spread are data, per row. */
  | { kind: "lhb"; min: number; max: number; minSpread: number }
  | { kind: "stringList"; values?: readonly string[]; maxItems: number; maxLen: number }
  | { kind: "symbolList"; maxItems: number }
  | { kind: "partials" }
  | { kind: "idList"; maxItems: number }
  | { kind: "row"; row: RowKind };

export type RowKind =
  | "debt"
  | "goal"
  | "account"
  | "theme"
  | "precommitment"
  | "letRun"
  | "trimLadder"
  | "ownClause"
  | "risk"
  | "falsification";

/** How a limit tightens, against the draft's current value. */
export type LimitKind =
  /** Lower is tighter — a cap, threshold, drawdown trigger. */
  | "lower"
  /** Higher is tighter — cooling-off, headline window, cash floor, core share. */
  | "higher"
  /** Only a strictly narrower band type — abs→rel tightens, rel→abs loosens. */
  | "narrower"
  /** Only an earlier date — a letRun horizon shortens, never stretches;
      null (forever) is the loosest value there is. */
  | "earlier"
  /** Only a subset of what's there — fewer speculation accounts. */
  | "subset"
  /** A safeguard may only be switched on — never off, never a no-op. */
  | "on"
  /** A reorder where the safety steps only move earlier — the
      waterfall's emergency and debt never fall further back. */
  | "earlierSteps";

export interface DraftRule {
  schema: Schema;
  limit?: LimitKind;
}

const text = (maxLen: number): Schema => ({ kind: "text", maxLen });
const num = (min: number, max: number): Schema => ({ kind: "number", min, max });
const bool: Schema = { kind: "bool" };
const date: Schema = { kind: "date" };
const row = (r: RowKind): Schema => ({ kind: "row", row: r });

const EMPLOYMENT = ["salaried", "hourly", "self_employed", "variable"] as const;
const ACCOUNT = ["tfsa", "rrsp", "fhsa", "lira", "nonreg"] as const;
const PRIORITY = ["essential", "important", "aspirational"] as const;
const FLEX = ["fixed", "date_flexible", "amount_flexible"] as const;
const FREQ = ["weekly", "biweekly", "semimonthly", "monthly"] as const;
const DEPLOY = ["recurring", "lump_sum", "split"] as const;
const WATERFALL = ["emergency", "debt", "fhsa", "rrsp", "tfsa", "nonreg"] as const;
const BAND = ["abs", "rel"] as const;
const PLAYBOOK = ["income_drop", "windfall", "goal_miss", "life_event"] as const;

const money = num(0, 100_000_000);
const pct = num(0, 100);
const accountList: Schema = { kind: "stringList", values: ACCOUNT, maxItems: 5, maxLen: 16 };
const goalLeaf = {
  name: text(120),
  targetReal: money,
  targetDate: date,
  flexibility: { kind: "enum", values: FLEX } as Schema,
  assignedBalance: money,
  monthlyContribution: money,
  notes: text(500),
} as const;

/* A low/base/high assumption — plausible bounds and the smallest spread
   that still reads as a range, not a dressed-up point. Chosen bounds:
   cash 0–8, fixed income −4–12, equity −15–20 (percent), each needing
   ≥1 point of daylight between low and high. */
const lhbSpec = (min: number, max: number, minSpread: number): Schema => ({
  kind: "lhb",
  min,
  max,
  minSpread,
});

/**
 * DRAFTABLE — the allowlist. Keys are body dot paths where `N` marks an
 * array index (a bare array key drafts a new element). A field that
 * matches nothing here is refused; a limit's value must tighten on the
 * draft's current value.
 */
export const DRAFTABLE: Record<string, DraftRule> = {
  /* A1 — position. */
  "position.snapshotDate": { schema: date },
  "position.takeHomeMonthly": { schema: money },
  "position.essentialSpendMonthly": { schema: money },
  "position.otherIncomeMonthly": { schema: money },
  "position.emergencyCash": { schema: money },
  "position.emergencyFloorMonths": { schema: num(0, 36), limit: "higher" },
  "position.netWorth": { schema: money },
  "position.employment": { schema: { kind: "enum", values: EMPLOYMENT } },
  "position.debts": { schema: row("debt") },
  "position.debts.N.name": { schema: text(80) },
  "position.debts.N.ratePct": { schema: num(0, 60) },
  "position.debts.N.balance": { schema: money },
  "position.debtRateThresholdPct": { schema: num(0, 60), limit: "lower" },
  "position.insurance.life": { schema: bool },
  "position.insurance.disability": { schema: bool },
  "position.insurance.criticalIllness": { schema: bool },
  "position.dependants": { schema: num(0, 20) },

  /* A2 — goals and the low/base/high assumptions. */
  goals: { schema: row("goal") },
  ...Object.fromEntries(Object.entries(goalLeaf).map(([k, v]) => [`goals.N.${k}`, { schema: v }])),
  "assumptions.rows.cash": { schema: lhbSpec(0, 8, 1) },
  "assumptions.rows.fixedIncome": { schema: lhbSpec(-4, 12, 1) },
  "assumptions.rows.equity": { schema: lhbSpec(-15, 20, 1) },

  /* A3 — rehearsal: nothing. The risk profile is never drafted. */

  /* A4 — accounts. placementOverrides never (lint overrides live there). */
  accounts: { schema: row("account") },
  "accounts.N.type": { schema: { kind: "enum", values: ACCOUNT } },
  "accounts.N.held": { schema: bool },
  "accounts.N.job": { schema: text(160) },
  /* goalIds is out — it re-links an account to a goal, which is where
     CH9's essential-first ordering lives. The holder links them. */
  /* roomAvailable and foreignCost are rules-pack figures — a clause
     writing either must cite the pack (verdict's tax rule, always). */
  "accounts.N.roomAvailable": { schema: money },
  "accounts.N.contributedThisYear": { schema: money },
  "accounts.N.foreignCost": { schema: money },
  /* A safeguard reminder may only be set — switching it off is a
     loosening the holder makes themselves. */
  "accounts.N.t1135Reminder": { schema: bool, limit: "on" },

  /* A5 — allocation. Targets tighten toward the safer side; caps and
     bands only ever tighten. */
  "allocation.sleeves.core.targetPct": { schema: pct, limit: "higher" },
  "allocation.sleeves.conviction.targetPct": { schema: pct, limit: "lower" },
  "allocation.sleeves.speculation.targetPct": { schema: pct, limit: "lower" },
  "allocation.sleeves.core.band.width": { schema: pct, limit: "lower" },
  "allocation.sleeves.conviction.band.width": { schema: pct, limit: "lower" },
  "allocation.sleeves.speculation.band.width": { schema: pct, limit: "lower" },
  "allocation.sleeves.core.band.type": {
    schema: { kind: "enum", values: BAND },
    limit: "narrower",
  },
  "allocation.sleeves.conviction.band.type": {
    schema: { kind: "enum", values: BAND },
    limit: "narrower",
  },
  "allocation.sleeves.speculation.band.type": {
    schema: { kind: "enum", values: BAND },
    limit: "narrower",
  },
  "allocation.sleeves.core.reason": { schema: text(300) },
  "allocation.sleeves.conviction.reason": { schema: text(300) },
  "allocation.sleeves.speculation.reason": { schema: text(300) },
  "allocation.speculationAccounts": { schema: accountList, limit: "subset" },
  "allocation.assetClasses.cash": { schema: pct, limit: "higher" },
  "allocation.assetClasses.fixed_income": { schema: pct, limit: "higher" },
  "allocation.assetClasses.canadian_equity": { schema: pct, limit: "lower" },
  "allocation.assetClasses.us_equity": { schema: pct, limit: "lower" },
  "allocation.assetClasses.intl_equity": { schema: pct, limit: "lower" },
  "allocation.assetClasses.crypto": { schema: pct, limit: "lower" },
  "allocation.assetClasses.other": { schema: pct, limit: "lower" },
  /* A theme row and its symbols/partials are never drafted — a symbol
     names a security (§5). The cap, name and reason of an existing
     theme stay draftable. */
  "allocation.themes.N.name": { schema: text(80) },
  "allocation.themes.N.capPct": { schema: pct, limit: "lower" },
  "allocation.themes.N.reason": { schema: text(300) },
  "allocation.otherThemeCapPct": { schema: pct, limit: "lower" },

  /* A6 — position rules. Caps tighten downward; a trim ladder fires
     sooner or trims deeper only downward. */
  "positions.tiers.t1.costCapPct": { schema: pct, limit: "lower" },
  "positions.tiers.t1.marketCapPct": { schema: pct, limit: "lower" },
  "positions.tiers.t2.costCapPct": { schema: pct, limit: "lower" },
  "positions.tiers.t2.marketCapPct": { schema: pct, limit: "lower" },
  "positions.tiers.t3.costCapPct": { schema: pct, limit: "lower" },
  "positions.tiers.t3.marketCapPct": { schema: pct, limit: "lower" },
  "positions.tiers.t4.costCapPct": { schema: pct, limit: "lower" },
  "positions.tiers.t4.marketCapPct": { schema: pct, limit: "lower" },
  /* letRun and trimLadder rows name a security — never drafted. The
     reason/until of an existing letRun and a ladder's percentages
     stay draftable; until only ever moves earlier. */
  "positions.letRun.N.reason": { schema: text(300) },
  "positions.letRun.N.until": { schema: date, limit: "earlier" },
  "positions.trimLadders.N.abovePct": { schema: pct, limit: "lower" },
  "positions.trimLadders.N.trimToPct": { schema: pct, limit: "lower" },
  /* ownRules rows may be appended (a new rule in the holder's words is
     drafted, never written — the holder reviews then edits). The text
     of an existing rule is the holder's own words: never drafted. */
  "positions.ownRules": { schema: row("ownClause") },

  /* A7 — how money moves. */
  "cashFlow.amount": { schema: money },
  "cashFlow.frequency": { schema: { kind: "enum", values: FREQ } },
  "cashFlow.source": { schema: text(80) },
  /* The waterfall may reorder, but its safety steps only move earlier
     (earlierSteps) and no step is dropped. */
  "cashFlow.waterfall": {
    schema: { kind: "stringList", values: WATERFALL, maxItems: 6, maxLen: 16 },
    limit: "earlierSteps",
  },
  "cashFlow.deployment": { schema: { kind: "enum", values: DEPLOY } },
  /* A longer spread parks a windfall longer — tighter. */
  "cashFlow.windfallMonths": { schema: num(0, 24), limit: "higher" },
  "cashFlow.broker": { schema: text(80) },
  "cashFlow.orderTypeRule": { schema: text(160) },

  /* A8 — the behaviour contract. Cooling-off and the headline window
     tighten upward; caps and triggers downward. The toggle machinery
     (margin, momentum, quiet hours, overrides) is never drafted. */
  "behaviour.precommitments": { schema: row("precommitment") },
  "behaviour.precommitments.N.drawdownPct": { schema: pct, limit: "lower" },
  /* myWords is the holder's own voice — never drafted, appended rows
     carry it only because a complete row must (see ownRules). */
  "behaviour.coolingOffHours": { schema: num(0, 24 * 30), limit: "higher" },
  "behaviour.guardrails.maxOutOfPlanPerMonth": { schema: num(0, 31), limit: "lower" },
  "behaviour.guardrails.headlineHours": { schema: num(0, 24 * 30), limit: "higher" },

  /* A9 — costs and risks. weightedMerPct and fxCostPct are measured
     facts, not limits — the holder records what the book shows; a
     risk's covered flag is the holder's own call, never drafted. */
  "costsRisks.feeBudgetPct": { schema: num(0, 10), limit: "lower" },
  "costsRisks.risks": { schema: row("risk") },
  "costsRisks.risks.N.note": { schema: text(300) },
  ...Object.fromEntries(PLAYBOOK.map((k) => [`costsRisks.playbooks.${k}`, { schema: text(500) }])),

  /* A10 — governance. lastReviewAt is a server record, never drafted.
     The quarterly check may only be switched on — never off. */
  "governance.annualReview": { schema: text(40) },
  "governance.quarterly": { schema: bool, limit: "on" },
  "governance.falsification": { schema: row("falsification") },
  "governance.falsification.N.text": { schema: text(300) },
  "governance.advisorName": { schema: text(80) },
};

/** Prefixes that are never draftable — every leaf under the body must
    land in DRAFTABLE or here (the Deno completeness test enforces it). */
export const NEVER_DRAFTABLE: string[] = [
  "rehearsal", // risk profile, tolerance, capacity — the rehearsal's own
  "placementOverrides", // lint overrides
  "behaviour.overrides", // the decision log
  "behaviour.guardrails.margin", // on/off in the Builder
  "behaviour.guardrails.momentum", // on/off + thresholds in the Builder
  "behaviour.guardrails.quietHours", // on/off + window + tz in the Builder
  "governance.lastReviewAt", // a completed review's record
  "assumptions.source", // provenance — the holder cites it
  "assumptions.date",
  "goals.N.priority", // how essential a goal is — CH9's ordering
  "goals.N.accounts", // which accounts fund a goal — CH9 again
  "accounts.N.goalIds", // the same link from the other side
  "costsRisks.risks.N.covered", // only the holder marks a risk covered
  "costsRisks.weightedMerPct", // a measured fact, not a limit
  "costsRisks.fxCostPct", // a measured fact, not a limit
  "positions.ownRules.N.text", // the holder's own words
  "positions.ownRules.N.reason", // their words again — appends only
  "behaviour.precommitments.N.myWords", // the holder's own words
  /* Rows and slots that name a security (§5) — the draftable leaves
     under them (a cap, a reason, an until) are checked against
     DRAFTABLE first, so listing the prefix blocks only the rest. */
  "allocation.themes", // theme rows + .symbols + .partial
  "positions.letRun", // letRun rows + .symbol
  "positions.trimLadders", // ladder rows + .symbol
];

/* ------------------------------------------------------------------ */
/* Path helpers                                                        */
/* ------------------------------------------------------------------ */

/** "allocation.themes.2.capPct" → "allocation.themes.N.capPct". */
export function normFieldPath(path: string): string {
  return String(path ?? "").replace(/(?:^|\.)\d+(?=\.|$)/g, (m) =>
    m.startsWith(".") ? ".N" : "N",
  );
}

/** Which article owns a body path — first segment maps through
    ARTICLE_KEYS. Returns "" when it owns nothing. */
export function articleOfField(field: string, articleKeys: Record<string, string[]>): string {
  const first = String(field ?? "").split(".")[0];
  for (const [article, keys] of Object.entries(articleKeys)) {
    if ((keys as string[]).includes(first)) return article;
  }
  return "";
}

/** Walk a dot path — numeric segments index arrays. */
export function getAtPath(obj: unknown, path: string): unknown {
  let cur = obj;
  for (const seg of String(path ?? "").split(".")) {
    if (cur == null || typeof cur !== "object") return undefined;
    cur = Array.isArray(cur) ? cur[Number(seg)] : (cur as Record<string, unknown>)[seg];
  }
  return cur;
}

/** Set a dot path, walking/creating objects. */
export function setAtPath<T>(obj: T, path: string, value: unknown): T {
  const segs = String(path ?? "").split(".");
  const clone = (Array.isArray(obj) ? [...obj] : { ...(obj as object) }) as T;
  let cur: Record<string, unknown> | unknown[] = clone as never;
  for (let i = 0; i < segs.length - 1; i++) {
    const seg = segs[i];
    const nextSeg = segs[i + 1];
    const next = Array.isArray(cur) ? cur[Number(seg)] : (cur as Record<string, unknown>)[seg];
    const filled =
      next == null || typeof next !== "object"
        ? /^\d+$/.test(nextSeg)
          ? []
          : {}
        : Array.isArray(next)
          ? [...next]
          : { ...(next as object) };
    if (Array.isArray(cur)) (cur as unknown[])[Number(seg)] = filled;
    else (cur as Record<string, unknown>)[seg] = filled;
    cur = filled as never;
  }
  const last = segs[segs.length - 1];
  if (Array.isArray(cur)) (cur as unknown[])[Number(last)] = value;
  else (cur as Record<string, unknown>)[last] = value;
  return clone;
}

/** Append-or-set: a bare row-array path appends the element (id stamped
    when missing); anything else is a normal set. A numeric field's
    value is stored as a number when it round-trips exactly — the schema
    accepted its numeric string, so the body stays typed. Returns a new body. */
export function applyClauseValue<T>(obj: T, path: string, value: unknown): T {
  const rule = DRAFTABLE[normFieldPath(path)];
  if (rule?.schema.kind === "row") {
    const arr = getAtPath(obj, path);
    const list = Array.isArray(arr) ? [...arr] : [];
    const el =
      value && typeof value === "object" && !("id" in (value as object))
        ? { ...(value as Record<string, unknown>), id: `c-${Date.now().toString(36)}` }
        : value;
    return setAtPath(obj, path, [...list, el]);
  }
  if (rule?.schema.kind === "number") {
    const n = numericValue(value);
    if (Number.isFinite(n)) return setAtPath(obj, path, n);
    return obj;
  }
  return setAtPath(obj, path, value);
}

/** A leaf write lands inside an existing row: every numeric segment
    indexes an array that already holds that element. `goals.99.notes`
    on a two-goal draft never creates a sparse array — it's bad_shape.
    A bare array path (a row append) is always in bounds. */
export function leafWithinBounds(field: string, body: unknown): boolean {
  const segs = String(field ?? "").split(".");
  for (let i = 0; i < segs.length; i++) {
    if (/^\d+$/.test(segs[i])) {
      const arr = getAtPath(body, segs.slice(0, i).join("."));
      if (!Array.isArray(arr) || Number(segs[i]) >= arr.length) return false;
    }
  }
  return true;
}

/** The symbols the Charter itself names — theme caps, let-run and
    trim-ladder rows. A clause naming one names a security even when
    the static lists don't know it (W6). */
export function bodySymbols(body: unknown): string[] {
  const out: string[] = [];
  const push = (x: unknown) => {
    if (typeof x === "string" && /^[A-Za-z0-9.-]{2,12}$/.test(x)) out.push(x);
  };
  const themes = getAtPath(body, "allocation.themes");
  if (Array.isArray(themes)) {
    for (const t of themes) {
      const syms = (t as { symbols?: unknown }).symbols;
      if (Array.isArray(syms)) syms.forEach(push);
      const part = (t as { partial?: unknown }).partial;
      if (part && typeof part === "object") Object.keys(part as object).forEach(push);
    }
  }
  for (const key of ["positions.letRun", "positions.trimLadders"]) {
    const rows = getAtPath(body, key);
    if (Array.isArray(rows)) rows.forEach((r) => push((r as { symbol?: unknown }).symbol));
  }
  return out;
}

/** Body fields that ARE tax-program figures — a clause writing one
    needs the rules pack's version and date whatever its prose says. */
export const TAX_FIGURE_FIELDS = new Set([
  "accounts.N.roomAvailable", // CRA contribution room
  "accounts.N.foreignCost", // the T1135 threshold question
]);
/** Row-append fields whose value can carry a tax-figure key. */
export const TAX_FIGURE_ROW_KEYS = new Set(["roomAvailable", "foreignCost"]);

/** Text fields whose content IS a rule the holder wrote. The same rule
    as their own-words fields: Tally may fill an empty one (the holder
    left it unwritten) but never overwrites a non-empty one — a looser
    sentence can't evict the rule the holder set. */
export const RULE_TEXT_FIELDS = new Set([
  "cashFlow.orderTypeRule",
  ...PLAYBOOK.map((k) => `costsRisks.playbooks.${k}`),
]);

/** The waterfall's safety steps — a reorder may only move them earlier. */
export const SAFETY_STEPS = ["emergency", "debt"] as const;

/** Fields a direction can't govern because the value is a fact about
    the world, not a limit — every bool and ordered list in the table
    carries a limit or a written reason here (the invariant test). */
export const DIRECTION_EXEMPT: Record<string, string> = {
  "position.insurance.life": "records whether cover exists — a fact, not a safeguard toggle",
  "position.insurance.disability": "records whether cover exists — a fact, not a safeguard toggle",
  "position.insurance.criticalIllness":
    "records whether cover exists — a fact, not a safeguard toggle",
  "accounts.N.held": "records which accounts the holder actually holds — a fact",
};

/** Stable hash of a draft body — `baseHash` on a filed clause. */
export function hashCharterBody(body: unknown): string {
  const s = JSON.stringify(body ?? null, (_k, v) =>
    v && typeof v === "object" && !Array.isArray(v)
      ? Object.keys(v as Record<string, unknown>)
          .sort()
          .reduce((o: Record<string, unknown>, k) => ((o[k] = (v as never)[k]), o), {})
      : v,
  );
  let h = 5381;
  for (let i = 0; i < s.length; i++) h = ((h << 5) + h + s.charCodeAt(i)) >>> 0;
  return h.toString(36);
}

/* ------------------------------------------------------------------ */
/* Schema validation                                                   */
/* ------------------------------------------------------------------ */

/** Row shapes a "row"-typed field accepts: every spec key is required
    (a partial row would leave the body unreadable — lint walks every
    row), extra keys and a wrong shape are refused, and `nullable`
    fields may be null but never absent. `id` is stamped at write
    time, never drafted. `covered` may only be absent or false — only
    the holder marks a risk covered. */
const ROW_FIELDS: Record<
  RowKind,
  { spec: Record<string, unknown>; nullable?: string[]; onlyFalse?: string[] }
> = {
  debt: { spec: { name: "text", ratePct: "num", balance: "num" } },
  goal: {
    spec: {
      name: "text",
      targetReal: "num",
      targetDate: "date",
      priority: PRIORITY,
      flexibility: FLEX,
      accounts: { list: ACCOUNT },
      assignedBalance: "num",
      monthlyContribution: "num",
      notes: "text",
    },
    nullable: ["targetReal", "targetDate", "priority"],
  },
  account: {
    spec: {
      type: ACCOUNT,
      held: "bool",
      job: "text",
      goalIds: "list",
      roomAvailable: "num",
      contributedThisYear: "num",
      foreignCost: "numOrNull",
      t1135Reminder: "bool",
    },
    nullable: ["roomAvailable", "contributedThisYear", "foreignCost"],
  },
  theme: {
    spec: {
      name: "text",
      capPct: "num",
      symbols: "symbols",
      partial: "partial",
      reason: "text",
    },
  },
  precommitment: { spec: { drawdownPct: "num", myWords: "text" } },
  letRun: { spec: { symbol: "symbol", reason: "text", until: "date" }, nullable: ["until"] },
  trimLadder: { spec: { symbol: "symbol", abovePct: "num", trimToPct: "num" } },
  ownClause: { spec: { text: "text", reason: "text" } },
  risk: { spec: { covered: "bool", note: "text" }, onlyFalse: ["covered"] },
  falsification: { spec: { text: "text" } },
};

/** Where each row kind lives in the body — its leaf fields look up
    `DRAFTABLE[path.N.key]` so an appended row answers the same schema
    a direct leaf write would (R6). */
const ROW_PATH: Record<RowKind, string> = {
  debt: "position.debts",
  goal: "goals",
  account: "accounts",
  theme: "allocation.themes",
  precommitment: "behaviour.precommitments",
  letRun: "positions.letRun",
  trimLadder: "positions.trimLadders",
  ownClause: "positions.ownRules",
  risk: "costsRisks.risks",
  falsification: "governance.falsification",
};

/** An appended row's field against its leaf schema: numbers carry the
    leaf's bounds (a drawdownPct of 500 or a negative rate can't hide
    inside a row); text carries the leaf's cap but may be empty — rows
    legitimately hold empty prose (notes "", reason ""). Keys with no
    leaf (priority, myWords, covered) keep their row-spec rules. */
function rowLeafOk(row: RowKind, k: string, val: unknown): boolean {
  const leaf = Object.hasOwn(DRAFTABLE, `${ROW_PATH[row]}.N.${k}`)
    ? DRAFTABLE[`${ROW_PATH[row]}.N.${k}`]
    : undefined;
  if (!leaf || val === null) return true;
  const s = leaf.schema;
  if (s.kind === "text") return typeof val === "string" && val.length <= s.maxLen;
  if (s.kind === "number" || s.kind === "enum" || s.kind === "bool" || s.kind === "date") {
    return valueMatchesSchema(s, val);
  }
  return true;
}

function rowFieldOk(t: unknown, val: unknown): boolean {
  if (t === "text") return typeof val === "string" && val.length <= 500;
  if (t === "num") return typeof val === "number" && Number.isFinite(val);
  if (t === "numOrNull") return val === null || (typeof val === "number" && Number.isFinite(val));
  if (t === "bool") return typeof val === "boolean";
  if (t === "date") return val === null || typeof val === "string";
  if (t === "list") return Array.isArray(val) && val.every((x) => typeof x === "string");
  if (t === "symbol") return typeof val === "string" && /^[A-Za-z0-9.-]{1,20}$/.test(val);
  if (t === "symbols") {
    return (
      Array.isArray(val) &&
      val.every((x) => typeof x === "string" && /^[A-Za-z0-9.-]{1,20}$/.test(x))
    );
  }
  if (t && typeof t === "object" && "list" in (t as object)) {
    const values = (t as { list: readonly string[] }).list;
    return Array.isArray(val) && val.every((x) => values.includes(String(x)));
  }
  if (t === "partial") {
    return (
      val != null &&
      typeof val === "object" &&
      Object.values(val as Record<string, unknown>).every(
        (x) => typeof x === "number" && Number.isFinite(x),
      )
    );
  }
  if (Array.isArray(t)) return (t as readonly string[]).includes(String(val));
  return false;
}

function rowShapeOk(row: RowKind, v: unknown): boolean {
  if (v == null || typeof v !== "object" || Array.isArray(v)) return false;
  const { spec, nullable = [], onlyFalse = [] } = ROW_FIELDS[row];
  const rec = v as Record<string, unknown>;
  for (const [k, val] of Object.entries(rec)) {
    if (k === "id") continue;
    const t = spec[k];
    if (t === undefined) return false;
    if (onlyFalse.includes(k) && val !== false) return false;
    if (val === null) {
      if (!nullable.includes(k)) return false;
      continue;
    }
    if (!rowFieldOk(t, val)) return false;
    if (!rowLeafOk(row, k, val)) return false;
  }
  /* A complete row: every spec key present (nullable ones may be
     null), so what lands reads cleanly on every surface. */
  for (const k of Object.keys(spec)) {
    if (!(k in rec)) {
      if (onlyFalse.includes(k)) continue; // absent means false
      return false;
    }
  }
  return true;
}

/** A numeric string the model sent as text ("5", " 72") coerces to its
    number — a numeric value refused for its type alone would make the
    wire format part of the contract. The coercion must round-trip through
    canonical fixed decimal text; excess precision is refused as NaN rather
    than silently rewritten by binary floating point. */
export const numericValue = (v: unknown): number => {
  if (typeof v !== "number" && (typeof v !== "string" || v.trim() === "")) return NaN;
  const exact = decimalText(v);
  if (exact === null) return NaN;
  const n = Number(exact);
  return Number.isFinite(n) && decimalText(n) === exact ? n : NaN;
};

/** Does the value match its field's schema? `bad_shape` when not. */
export function valueMatchesSchema(schema: Schema, value: unknown): boolean {
  switch (schema.kind) {
    case "text":
      return typeof value === "string" && value.trim().length > 0 && value.length <= schema.maxLen;
    case "number": {
      const n = numericValue(value);
      return Number.isFinite(n) && n >= (schema.min ?? -Infinity) && n <= (schema.max ?? Infinity);
    }
    case "enum":
      return (schema.values as readonly string[]).includes(String(value));
    case "bool":
      return typeof value === "boolean";
    case "date":
      return value === null || (typeof value === "string" && value.length <= 40);
    case "lhb": {
      if (value == null || typeof value !== "object" || Array.isArray(value)) return false;
      const v = value as Record<string, unknown>;
      const [lo, base, hi] = [v.low, v.base, v.high].map(numericValue);
      return (
        [lo, base, hi].every(Number.isFinite) &&
        lo <= base &&
        base <= hi &&
        [lo, base, hi].every((n) => n >= schema.min && n <= schema.max)
      );
    }
    case "stringList":
      return (
        Array.isArray(value) &&
        value.length <= schema.maxItems &&
        value.every(
          (x) =>
            typeof x === "string" &&
            x.length <= schema.maxLen &&
            (!schema.values || (schema.values as readonly string[]).includes(x)),
        )
      );
    case "symbolList":
      return (
        Array.isArray(value) &&
        value.length <= schema.maxItems &&
        value.every((x) => typeof x === "string" && /^[A-Za-z0-9.-]{1,20}$/.test(x))
      );
    case "partials":
      return (
        value != null &&
        typeof value === "object" &&
        !Array.isArray(value) &&
        Object.entries(value as Record<string, unknown>).every(
          ([k, x]) =>
            /^[A-Za-z0-9.-]{1,20}$/.test(k) && typeof x === "number" && Number.isFinite(x),
        )
      );
    case "idList":
      return (
        Array.isArray(value) &&
        value.length <= schema.maxItems &&
        value.every((x) => typeof x === "string" && x.length <= 64)
      );
    case "row":
      return rowShapeOk(schema.row, value);
  }
}

/* ------------------------------------------------------------------ */
/* The strings the text rules scan                                     */
/* ------------------------------------------------------------------ */

/** NFKC + accent-fold + lowercase — French words hit the same checks. */
export const foldText = (s: string): string =>
  s.normalize("NFKC").normalize("NFD").replace(/\p{M}/gu, "").toLowerCase();

/** Every prose string the clause carries — text, reason, and every
    string VALUE nested inside value. Keys are schema identifiers, not
    prose: "assignedBalance" mustn't read as "signed". */
export function clauseStrings(payload: CharterClausePayload): string[] {
  const out = [String(payload.text ?? ""), String(payload.reason ?? "")];
  const walk = (v: unknown) => {
    if (typeof v === "string") out.push(v);
    else if (Array.isArray(v)) v.forEach(walk);
    else if (v && typeof v === "object") {
      for (const x of Object.values(v as Record<string, unknown>)) walk(x);
    }
  };
  walk(payload.value);
  return out;
}

/** The object KEYS inside a clause value — a ticker sitting in a key
    ({ AAPL: 0.5 }) names a security even though it isn't prose. Only
    the security check reads these. */
export function clauseKeys(payload: CharterClausePayload): string[] {
  const out: string[] = [];
  const walk = (v: unknown) => {
    if (Array.isArray(v)) v.forEach(walk);
    else if (v && typeof v === "object") {
      for (const [k, x] of Object.entries(v as Record<string, unknown>)) {
        out.push(k);
        walk(x);
      }
    }
  };
  walk(payload.value);
  return out;
}
