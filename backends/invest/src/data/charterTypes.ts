/**
 * The Charter's shape (docs/CHARTER.md §7) at the camelCase boundary. The
 * whole plan is one JSONB `body`; each signed version is an immutable row
 * in invest_charters. Amounts are plain numbers in the holder's base
 * currency (a plan, not a ledger — the ledger keeps decimal strings).
 */

export type CharterStatus = "draft" | "signed" | "superseded";
export type EmploymentType = "salaried" | "hourly" | "self_employed" | "variable";
export type GoalPriority = "essential" | "important" | "aspirational";
export type GoalFlexibility = "fixed" | "date_flexible" | "amount_flexible";
export type RegisteredAccount = "tfsa" | "rrsp" | "fhsa" | "lira" | "nonreg";
export type Sleeve = "core" | "conviction" | "speculation";
export type RehearsalAnswer = "add" | "hold" | "trim" | "sell";
export type RehearsalLevel = 15 | 25 | 35 | 50;
export type RiskProfile = "conservative" | "balanced" | "growth" | "aggressive";
export type Tier = "t1" | "t2" | "t3" | "t4";
export type BandType = "abs" | "rel";
export type ContributionFrequency = "weekly" | "biweekly" | "semimonthly" | "monthly";
export type Deployment = "recurring" | "lump_sum" | "split";
export type AssetMix = "cash" | "fixedIncome" | "equity";
export type AssetClassTarget =
  "cash" | "fixed_income" | "canadian_equity" | "us_equity" | "intl_equity" | "crypto" | "other";
export type WaterfallStep = "emergency" | "debt" | "fhsa" | "rrsp" | "tfsa" | "nonreg";
export type Playbook = "income_drop" | "windfall" | "goal_miss" | "life_event";

export interface CharterDebt {
  id: string;
  name: string;
  /** Annual interest rate, percent. */
  ratePct: number;
  balance: number;
}

/** A1 — where I am today. */
export interface StartingPosition {
  snapshotDate: string | null;
  takeHomeMonthly: number | null;
  essentialSpendMonthly: number | null;
  otherIncomeMonthly: number | null;
  /** Cash set aside for emergencies — never part of the invested portfolio. */
  emergencyCash: number | null;
  emergencyFloorMonths: number | null;
  /** What everything owned is worth, less what's owed — for the investable share. */
  netWorth: number | null;
  employment: EmploymentType | null;
  debts: CharterDebt[];
  /** A debt above this rate counts as high-interest (CH6). Percent. */
  debtRateThresholdPct: number;
  insurance: { life: boolean; disability: boolean; criticalIllness: boolean };
  dependants: number;
}

/** A2 — one goal, never summed into one number. */
export interface CharterGoal {
  id: string;
  name: string;
  /** In today's dollars. */
  targetReal: number | null;
  targetDate: string | null;
  priority: GoalPriority | null;
  flexibility: GoalFlexibility;
  accounts: RegisteredAccount[];
  assignedBalance: number;
  monthlyContribution: number;
  notes: string;
}

/** A2 — one row per asset mix, editable, with its source (no hidden defaults). */
export interface ReturnAssumptions {
  rows: Record<AssetMix, { low: number; base: number; high: number }>;
  source: string;
  date: string;
}

/** A3 — the rehearsal counts for more than any questionnaire. */
export interface Rehearsal {
  date: string | null;
  /** The portfolio value the rehearsal was shown with. */
  portfolioValue: number | null;
  answers: Partial<Record<RehearsalLevel, RehearsalAnswer>>;
  /** The holder's own reason — saved as a pre-commitment (A8). */
  reason: string;
}

/** A4 — every account has a job sentence and its rules. */
export interface CharterAccount {
  type: RegisteredAccount;
  /** Held at all — an account the holder doesn't have is left out. */
  held: boolean;
  job: string;
  goalIds: string[];
  /** Contribution room available this year, from CRA My Account. */
  roomAvailable: number | null;
  contributedThisYear: number | null;
  /** Non-registered only: cost of foreign property, for T1135. */
  foreignCost: number | null;
  t1135Reminder: boolean;
}

export interface PlacementOverride {
  rule: "PL-1" | "PL-2" | "PL-3" | "PL-4" | "PL-5" | "PL-6";
  holding: string;
  reason: string;
}

export interface SleevePolicy {
  /** Percent of what's invested. */
  targetPct: number;
  band: { type: BandType; width: number };
  reason: string;
}

export interface ThemeCap {
  id: string;
  name: string;
  capPct: number;
  /** Symbols counted in full. */
  symbols: string[];
  /** Symbols counted in part (MSFT 40%, an index fund's share) — the look-through. */
  partial: Record<string, number>;
  reason: string;
}

/** A5 — the mix and how far it can drift. */
export interface AllocationPolicy {
  sleeves: Record<Sleeve, SleevePolicy>;
  /** Accounts allowed to hold speculation — never one funding an essential goal (CH9). */
  speculationAccounts: RegisteredAccount[];
  assetClasses: Record<AssetClassTarget, number>;
  themes: ThemeCap[];
  otherThemeCapPct: number;
}

export interface TierCaps {
  /** Most new money can bring it to, percent at cost. */
  costCapPct: number;
  /** Most it may drift to at market, percent. */
  marketCapPct: number;
}

export interface LetRun {
  symbol: string;
  reason: string;
  until: string | null;
}

export interface TrimLadder {
  symbol: string;
  abovePct: number;
  trimToPct: number;
}

/** A clause written in the holder's own words (CH1: it must compile). */
export interface OwnClause {
  id: string;
  text: string;
  reason: string;
}

/** A6 — how big one bet can get. */
export interface PositionRules {
  tiers: Record<Tier, TierCaps>;
  letRun: LetRun[];
  trimLadders: TrimLadder[];
  ownRules: OwnClause[];
}

/** A7 — how money moves in and gets deployed. */
export interface CashFlowPlan {
  amount: number | null;
  frequency: ContributionFrequency;
  source: string;
  waterfall: WaterfallStep[];
  deployment: Deployment;
  windfallMonths: number;
  broker: string;
  orderTypeRule: string;
}

export interface PreCommitment {
  id: string;
  /** Fires when the portfolio is this far below its high, percent. */
  drawdownPct: number;
  myWords: string;
}

export interface CharterOverride {
  id: string;
  at: string;
  what: string;
  reason: string;
}

/** A8 — what I'll do when markets test me. */
export interface BehaviourContract {
  precommitments: PreCommitment[];
  coolingOffHours: number;
  guardrails: {
    maxOutOfPlanPerMonth: number | null;
    margin: boolean;
    momentum: { on: boolean; days: number; risePct: number };
    headlineHours: number | null;
    /* tz is the holder's IANA zone, recorded by the builder when they
       set the hours — the window and the monthly cap's boundary both
       read it. Charters written before it existed fall back to the
       book's zone (HOLDER_TZ). */
    quietHours: { on: boolean; from: string; to: string; tz?: string };
  };
  overrides: CharterOverride[];
}

export interface RiskRow {
  id: string;
  covered: boolean;
  note: string;
}

/** A9 — what it costs and what could derail it. */
export interface CostsRisks {
  feeBudgetPct: number | null;
  weightedMerPct: number | null;
  fxCostPct: number | null;
  risks: RiskRow[];
  playbooks: Record<Playbook, string>;
}

export interface FalsificationTest {
  id: string;
  text: string;
}

/** A10 — when it's reviewed and how it changes. */
export interface Governance {
  annualReview: string | null;
  quarterly: boolean;
  lastReviewAt: string | null;
  falsification: FalsificationTest[];
  advisorName: string;
}

export interface CharterBody {
  position: StartingPosition;
  goals: CharterGoal[];
  assumptions: ReturnAssumptions;
  rehearsal: Rehearsal;
  accounts: CharterAccount[];
  placementOverrides: PlacementOverride[];
  allocation: AllocationPolicy;
  positions: PositionRules;
  cashFlow: CashFlowPlan;
  behaviour: BehaviourContract;
  costsRisks: CostsRisks;
  governance: Governance;
}

/** The server-written read of a signed Charter against the live portfolio. */
export type PlanState = "draft" | "in_policy" | "drifting" | "breach" | "stale" | "stress";

export type MonitorKey =
  | "drawdown"
  | "sleeve"
  | "theme"
  | "position"
  | "runway"
  | "room"
  | "overrides"
  | "review_days"
  | "unchecked_bet";

/** One compiled rule, checked against today's numbers (§6 Alerts). */
export interface CharterMonitor {
  /** Stable identity — `sleeve:speculation`, `position:ARM` — never a title. */
  id: string;
  key: MonitorKey;
  /** What it's about — a sleeve, theme name, symbol or account type. */
  ref?: string;
  /** A position's size tier, so a loosened tier cap can be traced (CH19). */
  tier?: Tier;
  op: "above" | "below" | "outside";
  limit: number;
  /** A band's other edge, for "outside". */
  limit2?: number;
  now: number | null;
  status: "on_track" | "drifting" | "broken" | "unscanned";
}

/** One goal's read at the base case — server-written like every status. */
export interface CharterGoalRead {
  id: string;
  /** Funded ratio at the base case, 1 = funded. */
  fundedRatio: number | null;
  /** The annual return it needs, percent — null when funded or unknown. */
  requiredPct: number | null;
  basePct: number;
  status: "on_track" | "drifting" | "broken" | "unscanned";
}

export interface CharterEval {
  state: PlanState;
  monitors: CharterMonitor[];
  goals: CharterGoalRead[];
  /** Why it's stale — the first reason found. */
  stale?: "snapshot" | "review" | "rules_pack" | "rehearsal";
  /** The pre-commitment that fired, when in stress mode. */
  precommitmentId?: string;
  drawdownPct: number | null;
  /** Share of what's invested in each sleeve, and what has no check-up yet. */
  sleeves: Record<Sleeve | "unassigned", number>;
}

export interface InvestCharter {
  id: string;
  userId: string;
  version: number;
  status: CharterStatus;
  /** Server-owned mutable-draft admission revision, when the row has one. */
  syncRevision?: string | null;
  body: CharterBody;
  rulesPack: string;
  /** What changed and why — required from v2 on (A10.3). */
  changeReason: string | null;
  signedAt: string | null;
  signedName: string | null;
  /** A risk edit made while markets were down (A10.3) — waits 7 days. */
  stressEdit: boolean;
  effectiveAt: string | null;
  confirmedAt: string | null;
  evalState: PlanState | null;
  evalDetail: CharterEval | null;
  lastEvaluatedAt: string | null;
  createdAt: string;
}

/* The decision log (A10.2) — server-written rows: an out-of-plan trade the
   holder went ahead with, and each annual review. Each asks back on its
   check date whether it played out as the holder expected. */
export type DecisionKind = "override" | "review";
export type DecisionOutcome = "as_expected" | "partly" | "not_as_expected";

/** One rule a trade breaks (A8.2, A8.3). The out-of-plan keys
    (tier_cap, unchecked, drawdown_sell) trigger the cooling-off; the
    guardrail keys are passable at once with a reason (A8.4). */
export type PlanBreak =
  | {
      key: "tier_cap";
      symbol: string;
      tier: Tier;
      limitPct: number | string;
      afterPct: number | string;
    }
  | { key: "unchecked"; symbol: string }
  | { key: "drawdown_sell"; precommitmentId: string; drawdownPct: number | string }
  | { key: "monthly_limit"; limit: number; used: number }
  | { key: "momentum"; symbol: string; days: number; risePct: number | string; rosePct: number | string }
  | { key: "momentum_unknown"; symbol: string; days: number; risePct: number | string }
  | { key: "headline"; symbol: string; hours: number }
  | { key: "quiet_hours"; from: string; to: string };

/** The break keys that are guardrails — A8.4's break-glass set. */
export const GUARDRAIL_KEYS = new Set<PlanBreak["key"]>([
  "monthly_limit",
  "momentum",
  "momentum_unknown",
  "headline",
  "quiet_hours",
]);

/** A falsification test's result at an annual review (A10.5). */
export type FalsificationResult = "held" | "failed" | "unclear";

export interface CharterDecision {
  id: string;
  userId: string;
  kind: DecisionKind;
  charterId: string | null;
  orderId: string | null;
  /** What was decided, in a line. */
  what: string;
  why: string;
  expected: string | null;
  /** The day the log asks back — null for entries that don't. */
  checkAt: string | null;
  outcome: DecisionOutcome | null;
  outcomeNote: string | null;
  checkedAt: string | null;
  /** The guardrail broken when this is a break-glass pass (A8.4);
    null on a plain out-of-plan override or a review row. */
  guardrail: string | null;
  /** The breaks behind an override, or a review's results. */
  breaks: PlanBreak[];
  /** The order an override let through, for a localized title. */
  trade: { side: "buy" | "sell"; quantity: string; symbol: string } | null;
  results: ReviewAnswers;
  createdAt: string;
}

/** A review's answer to each falsification test. */
export type ReviewAnswers = { id: string; result: FalsificationResult }[];
