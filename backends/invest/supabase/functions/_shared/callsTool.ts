/**
 * read_calls — Tally's read of the holder's own calls (dutiva-platform
 * ADR-0036), registered at the internal tier only (toolExec.ts). Reads the
 * live rows the sweep wrote, owner-scoped; the figures it returns are the
 * only levels and sizes the reply may quote.
 */
import type { SupabaseClient } from "jsr:@supabase/supabase-js@2";
import type { ToolExecutor } from "./tools.ts";

const MAX_CALLS = 25;

interface CallRow {
  symbol: string;
  asset_class: string;
  stance: string;
  reasons: { code: string; value?: unknown; limit?: unknown }[];
  entry: {
    n: number;
    level: number | string;
    basis: string;
    when: string;
    open: boolean;
    amountBase: number | string;
    quantity: number | string;
  }[];
  exit: {
    trailingLine: number | string | null;
    referenceHigh: number | string | null;
    normalDropPct: number | string;
    trimAbovePct: number | string;
    trimToPct: number | string;
    letRun: boolean;
    reviewDate: string | null;
  } | null;
  size: {
    budgetBase: number | string;
    bound: string;
    tier: string;
    sellQuantity: number | string | null;
  };
  placement: {
    accountId: string | null;
    accountType: string | null;
    rule: string | null;
    prefers: string | null;
    listingCurrency: string;
    conversion: boolean;
    orderable?: boolean;
  };
  defaults_used: boolean;
  missing: string[];
  sleeve: string | null;
  benchmark_symbol: string | null;
  benchmark_mark: number | string | null;
  benchmark_mark_text?: string | null;
  mark: number | string | null;
  mark_text?: string | null;
  mark_as_of: string | null;
  issued_at: string;
}

/* Citation tolerance is a guard, not arithmetic: the model sees the exact
   decimal text in `data`; this numeric set only recognizes the same figure
   when it is quoted back with ordinary rounding. */
const nums = (xs: unknown[]): number[] =>
  xs.map((x) => (typeof x === "number" || typeof x === "string" ? Number(x) : NaN)).filter(
    Number.isFinite,
  );

export function shapeCall(r: CallRow, accountName: (id: string | null) => string | null) {
  const mark = r.mark_text ?? r.mark;
  const data = {
    symbol: r.symbol,
    stance: r.stance,
    reasons: r.reasons,
    close: mark,
    closeDate: r.mark_as_of,
    entry: r.entry.map((t) => ({
      tranche: t.n,
      level: t.level,
      basis: t.basis,
      when: t.when,
      open: t.open,
      amount: t.amountBase,
      quantity: t.quantity,
    })),
    exit: r.exit,
    size: r.size,
    account: {
      name: accountName(r.placement.accountId),
      type: r.placement.accountType,
      rule: r.placement.rule,
      wouldPrefer: r.placement.prefers,
      currency: r.placement.listingCurrency,
      convertFirst: r.placement.conversion,
      /* A tracked-only account: the holder places it at their broker. */
      investCanDraft: r.placement.orderable ?? true,
    },
    benchmark: r.benchmark_symbol
      ? {
          sleeve: r.sleeve,
          symbol: r.benchmark_symbol,
          closeAtIssue: r.benchmark_mark_text ?? r.benchmark_mark,
        }
      : null,
    usingDefaultCaps: r.defaults_used,
    missing: r.missing,
    issued: r.issued_at.slice(0, 10),
  };
  const figures = nums([
    mark,
    ...r.entry.flatMap((t) => [t.level, t.amountBase, t.quantity]),
    r.exit?.trailingLine,
    r.exit?.referenceHigh,
    r.exit?.normalDropPct,
    r.exit?.trimAbovePct,
    r.exit?.trimToPct,
    r.size.budgetBase,
    r.size.sellQuantity,
    r.benchmark_mark_text ?? r.benchmark_mark,
    ...r.reasons.flatMap((x) => [x.value, x.limit]),
  ]);
  return { data, figures };
}

export function callsExecutor(deps: { sb: SupabaseClient; userId: string }): ToolExecutor {
  return async (args) => {
    const symbol = typeof args.symbol === "string" ? args.symbol : null;
    let q = deps.sb
      .from("invest_calls")
      .select(
        "symbol, asset_class, stance, reasons, entry, exit, size, placement, sleeve, benchmark_symbol, benchmark_mark, benchmark_mark_text:benchmark_mark::text, defaults_used, missing, mark, mark_text:mark::text, mark_as_of, issued_at",
      )
      .eq("user_id", deps.userId)
      .is("superseded_at", null)
      .order("symbol")
      .limit(MAX_CALLS);
    if (symbol) q = q.eq("symbol", symbol);
    const [{ data, error }, { data: accounts }] = await Promise.all([
      q,
      deps.sb.from("invest_accounts").select("id, name").eq("user_id", deps.userId),
    ]);
    const id = `calls:${symbol ?? "all"}`;
    if (error) return { id, ok: false, reason: "read_failed" };
    const rows = (data ?? []) as unknown as CallRow[];
    if (rows.length === 0) {
      return {
        id,
        ok: true,
        data: {
          note: symbol
            ? `no call for ${symbol}: it isn't held, watched or checked, or the sweep hasn't run since`
            : "no calls yet: the overnight sweep writes them",
        },
      };
    }
    const names = new Map(
      ((accounts ?? []) as { id: string; name: string }[]).map((a) => [a.id, a.name]),
    );
    const shaped = rows.map((r) => shapeCall(r, (a) => (a ? (names.get(a) ?? null) : null)));
    return {
      id,
      ok: true,
      data: shaped.map((s) => s.data),
      figures: shaped.flatMap((s) => s.figures),
    };
  };
}
