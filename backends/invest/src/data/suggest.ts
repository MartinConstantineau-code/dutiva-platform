/**
 * The deterministic suggestion pass (ENGINE.md §pass 4). One suppression+rank
 * pass exits the planner; dedupe keys are stable identities, never titles.
 */
import {
  SUGGEST_DISMISS_SUPPRESS_DAYS,
  SUGGEST_KIND_COOLDOWN_DISMISS_RATIO,
  SUGGEST_KIND_COOLDOWN_THRESHOLD,
  SUGGEST_KIND_COOLDOWN_WINDOW_DAYS,
  SUGGEST_RANK_TOP_N,
  SUGGEST_REGEN_MIN_HOURS,
} from "./freshness.ts";
import { ruleSig } from "./rules.ts";
import type { AgentSuggestion, StrategyRule, SuggestionKind } from "./types.ts";

export interface Candidate {
  kind: SuggestionKind;
  title: string;
  titleFr: string;
  payload: Record<string, unknown>;
}

function hash(s: string): string {
  // FNV-1a 32-bit — content hash for dedupe keys, stable across runs.
  let h = 0x811c9dc5;
  for (let i = 0; i < s.length; i++) {
    h ^= s.charCodeAt(i);
    h = Math.imul(h, 0x01000193) >>> 0;
  }
  return h.toString(16);
}

/** Dedupe key per kind — stable identities, never free text. */
export function suggestionDedupeKey(c: Candidate): string {
  const p = c.payload;
  switch (c.kind) {
    case "strategy":
      return `strategy:${hash(String(p.name ?? c.title))}`;
    case "rule_add": {
      // Model-shaped payloads can arrive without a rule — key on what's there, never throw.
      const rule = p.rule;
      const sig =
        rule && typeof rule === "object" ? ruleSig(rule as StrategyRule) : hash(String(rule));
      return `rule_add:${p.strategyId}:${sig}`;
    }
    case "scope_add": {
      const symbols = Array.isArray(p.symbols) ? p.symbols.map(String) : [];
      return `scope_add:${p.strategyId}:${[...symbols].sort().join(",")}`;
    }
    case "rule_tune":
      return `rule_tune:${p.strategyId}:${p.ruleIdent}:${p.reason}`;
    case "thesis":
      return `thesis:${p.assetClass}:${p.symbol}`;
    case "goal":
      return `goal:${p.metric}:${p.op}`;
    case "scan":
      return `scan:${p.theme}:${p.direction}`;
    case "swot":
      return `swot:${p.thesisId}`;
    case "profile":
      // Chat-filed rows carry a real profile slot; engine warning cards
      // carry code+(detail|symbol) — either way the key names a stable identity.
      return `profile:${p.slot ?? `${p.code ?? ""}:${p.detail ?? p.symbol ?? ""}`}`;
    case "memory":
      return `memory:${p.kind}:${p.symbol ?? ""}:${hash(String(p.text))}`;
    case "recurring":
      return `recurring:${p.accountId}:${p.cadence}:${p.amount}`;
    case "stress_scenario":
      return `stress_scenario:${hash(JSON.stringify(p.shocks))}`;
    case "order_cross":
      return `order_cross:${p.orderId}`;
    case "exit_proposal":
      return `exit_proposal:${p.thesisId}`;
    case "extraction":
      return `extraction:${p.attachmentId}`;
    case "watchlist":
      return `watchlist:${p.assetClass}:${p.symbol}`;
    case "cash":
      return `cash:${p.accountId}:${p.kind}:${p.amount}`;
    case "order":
      return `order:${p.accountId}:${p.symbol}:${p.side}:${p.quantity}`;
    case "charter_clause":
      return `charter_clause:${p.article}:${p.field}`;
    case "idea":
      return `idea:${p.assetClass}:${p.symbol}`;
  }
}

export interface ExistingSuggestion {
  dedupeKey: string;
  kind: SuggestionKind;
  status: "pending" | "accepted" | "dismissed" | "expired";
  resolvedAt: string | null;
}

export interface RankedSuggestion {
  kind: SuggestionKind;
  title: string;
  titleFr: string;
  payload: Record<string, unknown>;
  dedupeKey: string;
}

export interface PlannerInput {
  candidates: Candidate[];
  existing: ExistingSuggestion[];
  now: Date;
  /** Internal tier gets order-proposal-bearing kinds; external never does. */
  internal: boolean;
}

/* Any kind whose payload names a trade — the external register never
   emits directed posture (ENGINE.md §pass 4). */
const ORDER_BEARING: ReadonlySet<SuggestionKind> = new Set([
  "exit_proposal",
  "order",
  "order_cross",
]);

/**
 * One suppression+rank pass:
 *  - pending rows hold their dedupe key;
 *  - a dismissed key stays suppressed SUGGEST_DISMISS_SUPPRESS_DAYS;
 *  - a kind cools down with ≥THRESHOLD resolves in 90d and ≥80% dismissals;
 *  - top SUGGEST_RANK_TOP_N file.
 */
export function planSuggestions(input: PlannerInput): RankedSuggestion[] {
  const { candidates, existing, now, internal } = input;

  const pendingKeys = new Set(
    existing.filter((e) => e.status === "pending").map((e) => e.dedupeKey),
  );
  const suppressUntil = new Map<string, number>();
  for (const e of existing) {
    if (e.status !== "dismissed" || !e.resolvedAt) continue;
    const until = new Date(e.resolvedAt).getTime() + SUGGEST_DISMISS_SUPPRESS_DAYS * 86_400_000;
    suppressUntil.set(e.dedupeKey, Math.max(suppressUntil.get(e.dedupeKey) ?? 0, until));
  }

  // kind cooldown: chronically dismissed kinds stop filing for a while
  const cooledKinds = new Set<SuggestionKind>();
  const windowStart = now.getTime() - SUGGEST_KIND_COOLDOWN_WINDOW_DAYS * 86_400_000;
  const byKind = new Map<SuggestionKind, { resolved: number; dismissed: number; last: number }>();
  for (const e of existing) {
    if (!e.resolvedAt) continue;
    const at = new Date(e.resolvedAt).getTime();
    if (at < windowStart) continue;
    const agg = byKind.get(e.kind) ?? { resolved: 0, dismissed: 0, last: 0 };
    agg.resolved += 1;
    if (e.status === "dismissed") agg.dismissed += 1;
    agg.last = Math.max(agg.last, at);
    byKind.set(e.kind, agg);
  }
  for (const [kind, agg] of byKind) {
    const insideWindow = now.getTime() - agg.last < SUGGEST_DISMISS_SUPPRESS_DAYS * 86_400_000;
    if (
      insideWindow &&
      agg.resolved >= SUGGEST_KIND_COOLDOWN_THRESHOLD &&
      agg.dismissed / agg.resolved >= SUGGEST_KIND_COOLDOWN_DISMISS_RATIO
    ) {
      cooledKinds.add(kind);
    }
  }

  const out: RankedSuggestion[] = [];
  const seen = new Set<string>();
  for (const c of candidates) {
    if (!internal && ORDER_BEARING.has(c.kind)) continue;
    const key = suggestionDedupeKey(c);
    if (seen.has(key) || pendingKeys.has(key) || cooledKinds.has(c.kind)) continue;
    const until = suppressUntil.get(key);
    if (until !== undefined && until > now.getTime()) continue;
    seen.add(key);
    out.push({
      kind: c.kind,
      title: c.title,
      titleFr: c.titleFr,
      payload: c.payload,
      dedupeKey: key,
    });
  }
  return out.slice(0, SUGGEST_RANK_TOP_N);
}

/** The planner regenerates at most every SUGGEST_REGEN_MIN_HOURS. */
export function regenDue(lastRunAt: string | null, now: Date): boolean {
  if (!lastRunAt) return true;
  return now.getTime() - new Date(lastRunAt).getTime() >= SUGGEST_REGEN_MIN_HOURS * 3_600_000;
}

/**
 * A dead premise expires a still-pending row (healed thesis, settled order),
 * freeing the dedupe key without counting as a dismissal.
 */
export function deadPremiseKeys(
  pending: Pick<AgentSuggestion, "id" | "kind" | "payload" | "dedupeKey">[],
  alive: {
    thesisIds: Set<string>;
    orderIds: Set<string>;
    attachmentIds?: Set<string>;
    /** `${code}:${detail ?? symbol}` for every warning the sweep still sees. */
    warningKeys?: Set<string>;
  },
): string[] {
  const dead: string[] = [];
  for (const s of pending) {
    const p = s.payload;
    if (
      (s.kind === "exit_proposal" || s.kind === "swot") &&
      p.thesisId &&
      !alive.thesisIds.has(String(p.thesisId))
    ) {
      dead.push(s.id);
    }
    if (s.kind === "order_cross" && p.orderId && !alive.orderIds.has(String(p.orderId))) {
      dead.push(s.id);
    }
    if (
      s.kind === "extraction" &&
      alive.attachmentIds &&
      p.attachmentId &&
      !alive.attachmentIds.has(String(p.attachmentId))
    ) {
      dead.push(s.id);
    }
    /* Engine warning cards expire when the condition heals — a no_mark that
       prices next sweep frees its slot without counting as a dismissal. */
    if (s.kind === "profile" && p.code && alive.warningKeys) {
      const key = `${p.code}:${p.detail ?? p.symbol ?? ""}`;
      if (!alive.warningKeys.has(key)) dead.push(s.id);
    }
  }
  return dead;
}
