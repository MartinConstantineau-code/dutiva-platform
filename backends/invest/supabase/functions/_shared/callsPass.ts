/**
 * The calls pass (dutiva-platform docs/adr/0036-invest-calls.md): the
 * internal tier only — the caller decides. Builds each symbol's call from
 * the marked book (src/data/calls.ts) and keeps one live row per symbol in
 * invest_calls: an unchanged call is left alone, a changed one supersedes
 * the old row so the history of what was called stays, and a symbol the
 * holder no longer owns, watches or checks has its call retired.
 */
import type { SupabaseClient } from "jsr:@supabase/supabase-js@2";
import type { BookMark } from "../../../src/data/bookkeeping.ts";
import {
  type Call,
  type CallAccount,
  callFingerprint,
  computeCalls,
} from "../../../src/data/calls.ts";
import { activeCharter } from "../../../src/data/charterEval.ts";
import { type FxRates, fxRate } from "../../../src/data/fx.ts";
import type {
  AssetClass,
  InvestAccount,
  InvestThesis,
  MarketSnapshot,
} from "../../../src/data/types.ts";
import { findSnapshot } from "../../../src/data/types.ts";
import { loadCharters } from "./charter.ts";

export interface CallsPassInput {
  marked: BookMark;
  accounts: InvestAccount[];
  watchSymbols: Map<string, string>;
  snapshots: Map<string, MarketSnapshot>;
  theses: InvestThesis[];
  fxRates: FxRates;
  base: string;
  now: Date;
}

const n = (s: string | null | undefined): number | null => {
  if (s === null || s === undefined) return null;
  const v = Number(s);
  return Number.isFinite(v) ? v : null;
};

/** The pure part: the book as the engine reads it, then its calls. */
export function buildCalls(
  input: CallsPassInput,
  charter: ReturnType<typeof activeCharter>,
): Call[] {
  const rate = (ccy: string): number | null => n(fxRate(ccy, input.base, input.fxRates));
  const accounts: CallAccount[] = input.accounts.map((a) => {
    const r = rate(a.baseCurrency);
    const cash = n(a.cashBalance);
    return {
      id: a.id,
      name: a.name,
      kind: a.kind,
      currency: a.baseCurrency,
      cashBase: r === null || cash === null ? null : cash * r,
      active: a.status === "active",
    };
  });
  return computeCalls({
    positions: input.marked.positions.map((m) => ({
      symbol: m.position.symbol,
      assetClass: m.position.assetClass,
      quantity: n(m.position.quantity) ?? 0,
      avgCost: n(m.position.avgCost) ?? 0,
      currency: m.position.currency,
      accountId: m.position.accountId,
      createdAt: m.position.createdAt,
      valueBase: n(m.valueBase),
      costBase: n(m.costBase),
    })),
    watch: [...input.watchSymbols].map(([symbol, cls]) => ({
      symbol,
      assetClass: cls as AssetClass,
    })),
    snapshots: input.snapshots,
    findSnapshot: (s, c) => findSnapshot(input.snapshots, s, c),
    theses: input.theses,
    accounts,
    totalValueBase: n(input.marked.totalValue),
    baseCurrency: input.base,
    charter: charter?.body ?? null,
    /* The drop window (A8, ADR-0013): no new entries while it is open. */
    waitOpen: charter?.evalState === "stress",
    fxToBase: rate,
    now: input.now,
  });
}

export async function callsPass(
  sb: SupabaseClient,
  userId: string,
  input: CallsPassInput,
): Promise<{ written: number; kept: number; retired: number; calls: Call[] }> {
  const charter = activeCharter(await loadCharters(sb, userId));
  const calls = buildCalls(input, charter);

  const { data: live, error } = await sb
    .from("invest_calls")
    .select("id, symbol, asset_class, fingerprint")
    .eq("user_id", userId)
    .is("superseded_at", null);
  if (error) throw new Error(`invest_calls:${error.message}`);
  type LiveRow = { id: string; symbol: string; asset_class: string; fingerprint: string };
  const liveBy = new Map<string, LiveRow>();
  for (const r of (live ?? []) as unknown as LiveRow[]) {
    liveBy.set(`${r.asset_class}:${r.symbol}`, r);
  }

  const at = input.now.toISOString();
  const retire = (id: string) =>
    sb.from("invest_calls").update({ superseded_at: at }).eq("id", id).is("superseded_at", null);

  let written = 0;
  let kept = 0;
  let retired = 0;
  const seen = new Set<string>();
  for (const c of calls) {
    const key = `${c.assetClass}:${c.symbol}`;
    seen.add(key);
    const fingerprint = callFingerprint(c);
    const prev = liveBy.get(key);
    if (prev && prev.fingerprint === fingerprint) {
      kept++;
      continue;
    }
    if (prev) await retire(prev.id);
    const { error: insertErr } = await sb.from("invest_calls").insert({
      user_id: userId,
      symbol: c.symbol,
      asset_class: c.assetClass,
      stance: c.stance,
      reasons: c.reasons,
      entry: c.entry,
      exit: c.exit,
      size: c.size,
      placement: c.placement,
      sleeve: c.benchmark?.sleeve ?? null,
      benchmark_symbol: c.benchmark?.symbol ?? null,
      benchmark_mark: c.benchmark?.mark ?? null,
      defaults_used: c.defaultsUsed,
      missing: c.missing,
      mark: c.mark,
      mark_as_of: c.asOf ? c.asOf.slice(0, 10) : null,
      fingerprint,
      issued_at: at,
    });
    if (!insertErr) written++;
  }
  for (const [key, row] of liveBy) {
    if (seen.has(key)) continue;
    await retire(row.id);
    retired++;
  }
  return { written, kept, retired, calls };
}
