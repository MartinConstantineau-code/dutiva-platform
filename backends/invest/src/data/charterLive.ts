/**
 * What the Charter is checked against — the marked portfolio and each
 * holding's check-up (docs/CHARTER.md §0 idea 5: the layers connect). One
 * adapter for the server's daily check and the dev seed, so both read the
 * same marking the Portfolio page shows.
 */
import type { MarkedPosition } from "./bookkeeping.ts";
import type { HeldBet } from "./charterLint.ts";
import type { HeldPosition, LiveBet } from "./charterEval.ts";
import type { InvestCharter } from "./charterTypes.ts";
import { normalizeBody } from "./charterRules.ts";
import { decAdd, decimalText } from "./fx.ts";
import type { InvestThesis } from "./types.ts";

export interface CharterLive {
  positions: HeldPosition[];
  bets: LiveBet[];
  /** What's invested, base currency — null when nothing can be priced. */
  investable: number | null;
  /** The whole portfolio, cash included — what the rehearsal shows. */
  portfolioValue: number | null;
}

export interface CharterLiveExact {
  positions: { symbol: string; valueBase: string | null; costBase: string | null }[];
  bets: LiveBet[];
  investable: string | null;
  portfolioValue: string | null;
}

/** The marked book in exact decimal text. `charterLive` below is the legacy
    numeric projection surface; gates that move money must use this shape. */
export function charterLiveExact(
  marked: MarkedPosition[],
  theses: InvestThesis[],
  totalValue: string | null = null,
): CharterLiveExact {
  const positions = marked.map((mp) => ({
    symbol: mp.position.symbol,
    valueBase: decimalText(mp.valueBase),
    costBase: decimalText(mp.costBase),
  }));
  const priced = positions.filter((p) => p.valueBase !== null);
  const investable = priced.length
    ? priced.reduce((s, p) => decAdd(s, p.valueBase!), "0")
    : null;
  const bets = theses.map((x) => ({
    symbol: x.symbol,
    role: x.intent ?? null,
    archetype: x.archetype ?? null,
    status: x.status,
  }));
  return {
    positions,
    bets,
    investable,
    portfolioValue: decimalText(totalValue) ?? investable,
  };
}

export function charterLive(
  marked: MarkedPosition[],
  theses: InvestThesis[],
  totalValue: string | null = null,
): CharterLive {
  const exact = charterLiveExact(marked, theses, totalValue);
  return {
    positions: exact.positions.map((p) => ({
      symbol: p.symbol,
      valueBase: p.valueBase === null ? null : Number(p.valueBase),
      costBase: p.costBase === null ? null : Number(p.costBase),
    })),
    bets: exact.bets,
    investable: exact.investable === null ? null : Number(exact.investable),
    portfolioValue: exact.portfolioValue === null ? null : Number(exact.portfolioValue),
  };
}

export const heldBets = (live: CharterLive): HeldBet[] =>
  live.bets.filter((b) =>
    live.positions.some((p) => p.symbol.toUpperCase() === b.symbol.toUpperCase()),
  );

/** One stored row → the camelCase shape, with a body that always reads. */
export function mapCharter(r: Record<string, unknown>): InvestCharter {
  const s = (v: unknown) => (v === null || v === undefined ? null : String(v));
  return {
    id: String(r.id),
    userId: String(r.user_id),
    version: Number(r.version ?? 0),
    status: (r.status as InvestCharter["status"]) ?? "draft",
    body: normalizeBody(r.body),
    rulesPack: String(r.rules_pack ?? ""),
    changeReason: s(r.change_reason),
    signedAt: s(r.signed_at),
    signedName: s(r.signed_name),
    stressEdit: r.stress_edit === true,
    effectiveAt: s(r.effective_at),
    confirmedAt: s(r.confirmed_at),
    evalState: (r.eval_state as InvestCharter["evalState"]) ?? null,
    evalDetail: (r.eval_detail as InvestCharter["evalDetail"]) ?? null,
    lastEvaluatedAt: s(r.last_evaluated_at),
    createdAt: String(r.created_at ?? ""),
  };
}
