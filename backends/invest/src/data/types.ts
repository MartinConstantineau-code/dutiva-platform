/** Domain objects at the data-layer boundary — camelCase per ENGINE.md. */
import type { PlanBreak } from "./charterTypes.ts";

export type ReadResult<T> =
  | { ok: true; data: T }
  /* `detail` carries a server's structured extras (a clause conflict's
     before/after) that the flat message can't hold. */
  | { ok: false; error: { code: string; message: string; detail?: unknown } };

export type AssetClass = "equity" | "etf" | "crypto" | "bond" | "cash" | "other";
export type AccountKind = "paper" | "live" | "external";
export type AccountStatus = "active" | "archived";
export type Cadence = "manual" | "daily" | "weekly" | "monthly";
export type SignalKind = "screen" | "insight" | "alert" | "thesis" | "goal" | "scan";
export type TriageStatus = "new" | "acknowledged" | "dismissed";
export type OrderSide = "buy" | "sell";
export type OrderMode = "paper" | "live";
export type OrderType = "market" | "limit";
export type OrderStatus = "draft" | "queued" | "executed" | "cancelled" | "failed" | "expired";
export type ThesisStatus = "healthy" | "drifting" | "broken" | "unscanned";
export type ThesisIntent = "core" | "growth" | "income" | "speculative" | "hedge";
export type GoalStatus = "on_track" | "behind" | "achieved" | "missed" | "unscanned";
export type GoalMetric =
  | "book_value"
  | "cash_pct"
  | "max_weight_pct"
  | "unrealized_gain_pct"
  | "thesis_coverage"
  | "position_count";
export type GoalOp = "gte" | "lte";
export type ScanTheme = "economy" | "policy" | "sector" | "currency" | "geopolitical" | "company";
export type ScanDirection = "tailwind" | "headwind" | "monitor";
export type MemoryKind = "preference" | "plan" | "fact" | "philosophy";
export type MemorySource = "manual" | "tally";
export type CashEventKind = "deposit" | "withdrawal" | "dividend";
export type RecurringCadence = "weekly" | "monthly";
export type NewsKind = "event" | "news" | "view" | "move" | "filing";
export type RunStatus = "ok" | "partial" | "failed";
export type SuggestionStatus = "pending" | "accepted" | "dismissed" | "expired";
export type AccessRole = "client" | "admin";

export interface BilingualLine {
  lineEn: string;
  lineFr: string;
}

export interface InvestAccount {
  id: string;
  userId: string;
  name: string;
  kind: AccountKind;
  baseCurrency: string;
  cashBalance: string; // fixed-precision decimal
  status: AccountStatus;
  createdAt: string;
}

export interface InvestPosition {
  id: string;
  userId: string;
  accountId: string;
  assetClass: AssetClass;
  symbol: string;
  quantity: string;
  avgCost: string;
  currency: string;
  targetWeightPct: string | null;
  lastPrice: string | null;
  lastPriceAt: string | null;
  createdAt: string;
}

export interface MarketSnapshot {
  assetClass: AssetClass;
  symbol: string;
  price: string;
  asOf: string;
  prevClose: string | null;
  ma50: string | null;
  ma200: string | null;
  rsi14: string | null;
  return7d: string | null;
  return30d: string | null;
  vol30d: string | null;
  week52High: string | null;
  week52Low: string | null;
  fundamentals: Record<string, unknown> | null;
  closes30d: string[];
  source: string; // 'coingecko' | 'yahoo' | 'manual'
  quoteName: string | null;
  userId: string | null; // set on 'manual' rows only
}

export interface StrategyScope {
  watchlist: boolean;
  symbols: string[];
}

export interface StrategyNotify {
  inApp: boolean;
}

export type RuleMetric =
  | "day_change_pct"
  | "vs_ma50"
  | "price"
  | "value_floor"
  | "weight_pct"
  | "unrealized_gain_pct"
  | "cash_above";
export type RuleOp = "lt" | "gt" | "between";

export interface RuleBase {
  id?: string;
  metric: RuleMetric;
  op: RuleOp;
  value: number | string;
  value2?: number | string;
  title: string;
}

export interface SignalRule extends RuleBase {
  type: "signal";
  severity: "insight" | "alert";
}

export interface OrderProposalRule extends RuleBase {
  type: "order_proposal";
  side: OrderSide;
  qty: number;
  qtyUnit: "shares" | "percent_of_position" | "currency";
}

export type StrategyRule = SignalRule | OrderProposalRule;

export interface InvestStrategy {
  id: string;
  userId: string;
  name: string;
  description: string;
  rules: StrategyRule[];
  enabled: boolean;
  cadence: Cadence;
  scope: StrategyScope;
  notify: StrategyNotify;
  multiMatch: "each" | "summary";
  template: string; // 'tpl:*' | 'ai-draft' | ''
  lastEvaluatedAt: string | null;
  createdAt: string;
}

export interface InvestSignal {
  id: string;
  userId: string;
  kind: SignalKind;
  status: TriageStatus;
  symbol: string | null;
  assetClass: AssetClass | null;
  strategyId: string | null;
  ruleId: string | null;
  title: string;
  body: string | null;
  titleFr: string | null;
  bodyFr: string | null;
  score: number | null;
  evalDetail: Record<string, unknown> | null;
  dismissedAt: string | null;
  inFeed: boolean;
  createdAt: string;
}

export interface InvestOrder {
  id: string;
  userId: string;
  accountId: string;
  assetClass: AssetClass;
  symbol: string;
  side: OrderSide;
  quantity: string;
  mode: OrderMode;
  orderType: OrderType;
  limitPrice: string | null;
  status: OrderStatus;
  signalId: string | null;
  ruleId: string | null;
  strategyId: string | null;
  requestedPrice: string | null;
  executedPrice: string | null;
  executedAt: string | null;
  note: string | null;
  error: string | null;
  createdAt: string;
  /** What the Charter flagged — set by execute-order once a reason is given (A8.2). */
  outOfPlan?: PlanBreak[] | null;
  overrideReason?: string | null;
  overrideExpected?: string | null;
  /** The day the cooling-off ends — the trade can be recorded from then. */
  coolingUntil?: string | null;
}

export interface OrderFill {
  id: string;
  orderId: string;
  userId: string;
  /** Null only on rows written before the column carried a side. */
  side: "buy" | "sell" | null;
  quantity: string;
  price: string;
  /** Execution-time quote currency; null only on rows written before it was preserved. */
  currency: string | null;
  avgCostAtFill: string | null;
  filledAt: string;
  /** The instrument the fill traded. */
  accountId?: string | null;
  assetClass?: AssetClass | null;
  symbol?: string | null;
}

/**
 * Snapshot indexes key `${assetClass}:${symbol}` — the same ticker under two
 * classes (equity "ETH" vs crypto "ETH") is two instruments, never one mark.
 */
export const snapKey = (assetClass: string, symbol: string) => `${assetClass}:${symbol}`;

/**
 * Class-keyed snapshot index from raw rows. The holder's manual mark wins
 * over a feed row for the same assetClass:symbol whatever the row order —
 * the same rule the server's loadBook applies.
 */
export function snapIndex(rows: MarketSnapshot[]): Map<string, MarketSnapshot> {
  const out = new Map<string, MarketSnapshot>();
  for (const s of rows) {
    const k = snapKey(s.assetClass, s.symbol);
    const prev = out.get(k);
    if (prev && prev.source === "manual" && s.source !== "manual") continue;
    out.set(k, s);
  }
  return out;
}

/**
 * Class-exact lookup when a class is known — another class's mark is not this
 * instrument's mark. Without a class (scope-level scans), any class's row
 * answers.
 */
export function findSnapshot(
  snaps: Map<string, MarketSnapshot>,
  symbol: string,
  assetClass?: string | null,
): MarketSnapshot | null {
  if (assetClass) return snaps.get(snapKey(assetClass, symbol)) ?? null;
  for (const s of snaps.values()) if (s.symbol === symbol) return s;
  return null;
}

export interface WarningDetail {
  code:
    | "no_paper_account"
    | "fx_missing"
    | "fx_stale"
    | "no_snapshot"
    | "no_mark"
    | "qty_unresolvable"
    | "sell_nothing_held"
    | "qty_clamped"
    | "book_metric_proposal"
    | string;
  symbol?: string;
  detail?: string;
}

export interface InvestBotRun {
  id: string;
  userId: string;
  strategyId: string | null;
  symbolsScanned: string[];
  ruleHits: Record<string, number>;
  warningDetails: WarningDetail[];
  durationMs: number;
  summary: string;
  status: RunStatus;
  createdAt: string;
}

export interface SwotQuadrant {
  strengths: string[];
  weaknesses: string[];
  opportunities: string[];
  threats: string[];
  sourceRefs?: string[];
}

export interface EvalRuleResult {
  ruleIdent: string;
  title: string;
  fired: boolean;
  observed: string | number | null;
}

/**
 * A business check (D15): a deal-breaker or early warning written as a
 * yes-or-no question the holder answers — "yes" means the reason still
 * holds. Asked every `cadenceDays` (a quarter by default).
 */
export interface BusinessCheck {
  id: string;
  bucket: "break" | "drift";
  question: string;
  /** The same question in French, when Tally drafted both. */
  questionFr?: string | null;
  cadenceDays?: number;
  addedAt: string;
  /* Trigger structure (D17, THESIS-PRINCIPLES §5.2). The question is what
     the holder is asked; these say what it measures. */
  /** The condition in words: "Gross margin below 47% for 2 quarters in a row". */
  label?: string | null;
  labelFr?: string | null;
  driverId?: string | null;
  metric?: string | null;
  operator?: TriggerOperator | null;
  threshold?: number | string | null;
  unit?: string | null;
  persistence?: TriggerPersistence | null;
  source?: TriggerSource | null;
  checkOn?: TriggerCheckOn | null;
  /** For checkOn "date": the day it is asked. */
  checkOnDate?: string | null;
}

export type TriggerOperator = "<" | "<=" | ">" | ">=" | "=";
export type TriggerPersistence =
  "single_event" | "2_consecutive_quarters" | "3_months" | "1_quarter";
export type TriggerSource =
  | "earnings_release"
  | "earnings_guidance"
  | "filing"
  | "on_chain"
  | "etf_flows"
  | "company_announcement"
  | "news";
export type TriggerCheckOn = "earnings" | "monthly" | "event" | "date";

export type Archetype =
  | "compounder"
  | "cyclical"
  | "priced_for_perfection"
  | "milestone"
  | "cash_option"
  | "crypto_network"
  | "index";
export type DriverCategory =
  "growth" | "quality" | "durability" | "balance_sheet" | "execution" | "external";

/** Something that has to go right (D17 §2.4) — each one linked to a trigger. */
export interface ThesisDriver {
  id: string;
  text: string;
  textFr?: string | null;
  category: DriverCategory;
  /** A milestone's date — a milestone bet needs at least one (L9, D23). */
  checkpointDate?: string | null;
}

export interface ExpectedDrawdown {
  minPct: number;
  maxPct: number;
}

export interface NextReview {
  kind: "earnings" | "date" | "event";
  date?: string | null;
  note?: string | null;
  /** Who set the date (D29): the holder's always wins over market data. */
  dateFrom?: "holder" | "market" | null;
  /** The market's date is the company's expected day, not yet confirmed. */
  estimate?: boolean | null;
}

/** The answers behind "I still agree" (D17 §7.2). */
export interface ThesisReview {
  at: string;
  driversChanged: boolean;
  wouldBuyToday: boolean;
  sizeOutsideRole: boolean;
  note?: string | null;
}

export type CheckAnswerValue = "yes" | "no" | "unsure";

export interface CheckAnswer {
  id: string;
  userId: string;
  thesisId: string;
  checkId: string;
  answer: CheckAnswerValue;
  createdAt: string;
}

/** One check's standing at an evaluation — written by the server. */
export interface EvalCheckResult {
  checkId: string;
  answer: CheckAnswerValue | null;
  answeredAt: string | null;
  /** Which bucket it reached: its own on "no", early warning on two "not sure". */
  firedAs: "break" | "drift" | null;
  dueAt: string;
}

/* Audit trail beside the filed artifact — written by a DB trigger so
   every writer lands in one log; detail carries field names that moved
   and their prior values. */
export type ThesisEventKind =
  "filed" | "edited" | "rewritten" | "reaffirmed" | "evaluated" | "deleted" | "answered";

export interface InvestThesisEvent {
  id: string;
  userId: string;
  thesisId: string;
  assetClass: string;
  symbol: string;
  kind: ThesisEventKind;
  detail: {
    fields?: string[];
    prev?: {
      thesis?: string;
      intent?: ThesisIntent;
      breakRules?: StrategyRule[];
      driftRules?: StrategyRule[];
      swot?: SwotQuadrant;
      checks?: BusinessCheck[];
      drivers?: ThesisDriver[];
    };
    /* 'rewritten' events (P8): why the holder changed an Off track one. */
    reason?: string | null;
    status?: { from?: ThesisStatus | null; to?: ThesisStatus | null };
    intent?: ThesisIntent;
    thesis?: string;
    breakRules?: StrategyRule[];
    driftRules?: StrategyRule[];
    /* 'answered' events. */
    checkId?: string;
    answer?: CheckAnswerValue;
    question?: string;
  };
  createdAt: string;
}

export interface InvestThesis {
  id: string;
  userId: string;
  assetClass: AssetClass;
  symbol: string;
  thesis: string;
  /** The same reason in French; null until drafted or after the English is edited. */
  thesisFr?: string | null;
  intent: ThesisIntent;
  breakRules: StrategyRule[];
  driftRules: StrategyRule[];
  /** Business checks (D15) — questions the holder answers. */
  checks: BusinessCheck[];
  /* The thesis structure (D17). Absent on check-ups written before it. */
  archetype?: Archetype | null;
  drivers?: ThesisDriver[];
  expectedDrawdown?: ExpectedDrawdown | null;
  nextReview?: NextReview | null;
  notBettingOn?: string | null;
  /** When a deal-breaker last reached — the 14-day decision runs from here. */
  brokenSince?: string | null;
  lastReview?: ThesisReview | null;
  status: ThesisStatus;
  evalDetail: {
    rules?: EvalRuleResult[];
    checks?: EvalCheckResult[];
    improvedEvals?: number;
    lineEn?: string;
    lineFr?: string;
  } | null;
  lastEvaluatedAt: string | null;
  swot: SwotQuadrant | null;
  reaffirmedAt: string | null;
  createdAt: string;
}

export interface InvestGoal {
  id: string;
  userId: string;
  title: string;
  metric: GoalMetric;
  op: GoalOp;
  target: string;
  baseline: string | null;
  deadline: string | null;
  status: GoalStatus;
  evalDetail: {
    observed?: string | number;
    lineEn?: string;
    lineFr?: string;
  } | null;
  lastEvaluatedAt: string | null;
  createdAt: string;
}

export interface InvestScanItem {
  id: string;
  userId: string;
  theme: ScanTheme;
  direction: ScanDirection;
  symbols: string[];
  note: string | null;
  lastReviewedAt: string | null;
  createdAt: string;
}

export interface InvestMemory {
  id: string;
  userId: string;
  kind: MemoryKind;
  symbol: string | null;
  source: MemorySource;
  text: string;
  createdAt: string;
}

export interface InvestWatchItem {
  id: string;
  userId: string;
  assetClass: AssetClass;
  symbol: string;
  createdAt: string;
}

export interface InvestNewsItem {
  id: string;
  symbol: string; // '' = general market
  title: string;
  url: string;
  source: string | null;
  publishedAt: string | null;
  viaTheme: string | null;
  kind: NewsKind | null;
}

export interface NewsSourceMute {
  userId: string;
  source: string;
  createdAt: string;
}

export interface InvestBookSnapshot {
  id: string;
  userId: string;
  accountId: string | null;
  value: string;
  currency: string;
  markDate: string;
  createdAt: string;
}

export interface InvestBenchmarkMark {
  symbol: string;
  markDate: string;
  close: string;
}

export interface InvestUserProfile {
  userId: string;
  risk: string | null;
  horizon: string | null;
  goal: string | null;
  mandate: string | null;
  planObjective: string | null;
  planNotes: string | null;
  planReviewedAt: string | null;
}

export interface InvestCashEvent {
  id: string;
  userId: string;
  accountId: string;
  kind: CashEventKind;
  amount: string;
  currency: string;
  balanceAfter: string;
  note: string | null;
  createdAt: string;
}

export interface RecurringContribution {
  id: string;
  userId: string;
  accountId: string;
  amount: string;
  cadence: RecurringCadence;
  nextRunOn: string;
  /** Day of month a monthly schedule targets (clamped in short months). */
  anchorDay?: number | null;
  enabled: boolean;
  createdAt: string;
}

export interface StressShock {
  match: "ALL" | string; // 'ALL' or a symbol
  pct: number; // percent points, e.g. -20
  kind?: "price" | "fx";
}

export interface StressScenario {
  id: string;
  userId: string;
  name: string;
  shocks: StressShock[];
  createdAt: string;
}

export type SuggestionKind =
  | "strategy"
  | "rule_add"
  | "scope_add"
  | "rule_tune"
  | "thesis"
  | "goal"
  | "scan"
  | "swot"
  | "profile"
  | "memory"
  | "recurring"
  | "stress_scenario"
  | "order_cross"
  | "exit_proposal"
  | "extraction"
  | "watchlist"
  | "cash"
  | "order"
  /* CHARTER.md §5 — a clause Tally drafted for the holder's draft
     Charter; accept patches the draft only. */
  | "charter_clause"
  | "idea";

export interface AgentSuggestion {
  id: string;
  userId: string;
  kind: SuggestionKind;
  title: string;
  titleFr: string | null;
  payload: Record<string, unknown>;
  dedupeKey: string;
  status: SuggestionStatus;
  resolvedAt: string | null;
  createdAt: string;
}

/** Where Tally runs (invest-ai model-status) — names and places, no endpoints. */
export interface ModelStatus {
  consent: boolean;
  rungs: {
    route: string;
    rung: number;
    model: string;
    where: "dutiva" | "canada" | "cloud";
    requiresConsent: boolean;
    /** Would answer for this holder today. */
    active: boolean;
  }[];
  last: { route: string; model: string; where: "dutiva" | "canada" | "cloud"; at: string } | null;
  /** Staff only (ADR-0006): daily cost by route, month against the
      ceilings, open notices. Aggregates — no holder ids, no bodies. */
  spend?: {
    daily: {
      day: string;
      route: string;
      ccy: string;
      cost: number;
      unknownCalls: number;
      unpricedCalls: number;
    }[];
    month: {
      providerId: string;
      spend: number | null;
      ccy: string;
      verdict: string;
      ceiling: number | null;
      unknownCalls: number;
      unpricedCalls: number;
      /** The SQL sum failed — shown as unreadable, never 0. */
      unreadable?: boolean;
    }[];
    /** "2026-11" — America/Toronto, the calendar the founder reads. */
    monthKey: string;
    notices: { kind: string; providerId: string; detail: Record<string, unknown>; at: string }[];
  };
}

/** A check-up draft's rules as the holder left them in review. */
export interface SuggestionEdits {
  breakRules?: StrategyRule[];
  driftRules?: StrategyRule[];
  checks?: BusinessCheck[];
  /* A Charter clause whose draft moved since Tally wrote it — the
     difference was shown; the second accept carries the hash of the
     version the holder confirmed, never a bare boolean. */
  confirmChanged?: string;
  /* A flagged Charter clause — the flag kinds the card showed and the
     holder confirmed. The server recomputes the flags and asks again
     when its list isn't covered (D40). */
  confirmFlags?: string[];
}

export interface ChatThread {
  id: string;
  userId: string;
  title: string | null;
  /** Set when the holder closed the thread — it leaves the tab row but
      stays recoverable in the manager. */
  closedAt: string | null;
  createdAt: string;
  updatedAt: string;
}

export interface ChatMessage {
  id: string;
  threadId: string;
  userId: string;
  role: "user" | "assistant" | "system";
  content: string;
  action: Record<string, unknown> | null;
  actionUndone: boolean;
  sources: string[] | null;
  reasoning: string | null;
  feedback: "up" | "down" | null;
  /** Serving route stamped at write time — { provider, model, where }. */
  meta: { provider?: string; model?: string; where?: string } | null;
  createdAt: string;
}

export interface ChatAttachment {
  id: string;
  userId: string;
  messageId: string | null;
  storageKey: string;
  mime: string;
  sizeBytes: number;
  extractionStatus: "pending" | "done" | "failed";
  createdAt: string;
}

export interface Profile {
  userId: string;
  languageDefault: Lang;
  themeDefault: "dark" | "light" | null;
  prefs: {
    tallyChartReads?: boolean;
    cloudConsent?: boolean;
    notifications?: { inApp?: boolean };
    [key: string]: unknown;
  };
}

export type Lang = "en" | "fr";

export type InviteRequestStatus = "new" | "invited" | "declined";

/** Someone who asked for an invite on the public page (D32). */
export interface InviteRequest {
  id: string;
  email: string;
  lang: "en" | "fr";
  note: string | null;
  status: InviteRequestStatus;
  createdAt: string;
}

export interface AccessGrant {
  userId: string;
  role: AccessRole;
}
