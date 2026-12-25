/**
 * context.ts — what a chat turn reads. Pure shaping of loader output into
 * the CONTEXT block and the figures a reply may cite; the edge and the
 * model eval both call it, so a candidate is scored on what production
 * sends. No DB access lives here.
 */
import { collectContextFigure } from "./chat.ts";

/** Round a context figure to `dp` decimals; null for anything not finite. */
export function ctxRound(v: unknown, dp: number): number | null {
  if (v === null || v === undefined || v === "") return null;
  const n = Number(v);
  return Number.isFinite(n) ? Number(n.toFixed(dp)) : null;
}

/** Money and prices: cents at or above 1, four places below (crypto, pennies). */
function ctxMoney(v: unknown): number | null {
  const n = ctxRound(v, 6);
  return n === null ? null : ctxRound(n, Math.abs(n) >= 1 ? 2 : 4);
}

/**
 * Stored statuses in the words the app shows (D4) — the model repeats
 * what it reads, so "drifting" in the context is "drifting" in the reply.
 */
const STATUS_WORD: Record<string, string> = {
  healthy: "on track",
  on_track: "on track",
  achieved: "reached",
  drifting: "take a look",
  behind: "take a look",
  broken: "off track",
  missed: "missed",
  unscanned: "not checked yet",
};

export function statusWord(status: unknown): string {
  return STATUS_WORD[String(status)] ?? "not checked yet";
}

/** A goal's metric as words, with the unit its target is written in. */
const GOAL_MEASURE: Record<string, [string, string]> = {
  book_value: ["portfolio value", ""],
  cash_pct: ["cash as a share of the portfolio", "%"],
  max_weight_pct: ["the largest holding's share", "%"],
  unrealized_gain_pct: ["gain on what was paid", "%"],
  thesis_coverage: ["holdings with a check-up", "%"],
  position_count: ["number of holdings", ""],
};

/** Loose input rows — the edge passes loader output, the eval a fixture. */
interface CtxRule {
  title?: unknown;
  ruleIdent?: unknown;
  id?: unknown;
}
export interface ChatContextInput {
  marked: {
    totalValue: unknown;
    cashTotal: unknown;
    positions: {
      symbol: string;
      name?: string | null;
      quantity?: unknown;
      avgCost?: unknown;
      avgCostCcy?: string | null;
      price?: unknown;
      priceCcy?: string | null;
      valueBase?: unknown;
      weightPct?: unknown;
      unrealizedGainPct?: unknown;
    }[];
  };
  baseCurrency?: string;
  watchlist?: string[];
  alerts?: { id: string; name: string; enabled: boolean; rules?: CtxRule[] }[];
  checkups?: {
    id: string;
    symbol: string;
    status: string;
    thesis?: string | null;
    thesisFr?: string | null;
    breakRules?: CtxRule[];
    driftRules?: CtxRule[];
    checks?: { id?: string; bucket?: string; question?: string }[];
    evalDetail?: {
      rules?: { ruleIdent?: string; title?: string; fired?: boolean; observed?: number | string | null }[];
      checks?: { checkId?: string; answer?: string | null }[];
    } | null;
  }[];
  goals?: {
    id: string;
    title: string;
    status: string;
    metric: string;
    op: string;
    target: unknown;
    deadline?: string | null;
    evalDetail?: { observed?: number | string } | null;
  }[];
  recentAlerts?: { title: string; symbol?: string | null; observed?: unknown; at: string }[];
  holder?: Record<string, unknown> | null;
  memories?: { kind: string; symbol?: string | null; text: string }[];
}

const clipText = (v: unknown, n: number): string | undefined => {
  const t = typeof v === "string" ? v.trim() : "";
  return t ? (t.length > n ? `${t.slice(0, n - 1)}…` : t) : undefined;
};

/**
 * The CONTEXT block a chat turn reads, and the figures a reply may cite.
 * One builder for the edge and the model eval, so a candidate is scored on
 * what production sends. Figures arrive rounded the way the app shows them
 * (percents to one decimal, money to cents) and statuses in the app's words;
 * the number set keeps both raw and rounded forms plus the counts a reply
 * naturally states ("you hold 2 funds").
 */
export function shapeChatContext(input: ChatContextInput): {
  ctx: Record<string, unknown>;
  numbers: Set<string>;
} {
  const numbers = new Set<string>();
  const add = (v: unknown) => {
    if (v === null || v === undefined) return;
    collectContextFigure(numbers, v);
    collectContextFigure(numbers, ctxRound(v, 1));
  };
  const m = input.marked;
  add(m.totalValue);
  add(m.cashTotal);
  const positions = m.positions.map((p) => {
    for (const v of [
      p.valueBase,
      p.weightPct,
      p.unrealizedGainPct,
      p.avgCost,
      p.price,
      p.quantity,
    ]) {
      add(v);
    }
    return {
      symbol: p.symbol,
      name: p.name ?? null,
      quantity: ctxRound(p.quantity, 4),
      avgCost: ctxMoney(p.avgCost),
      avgCostCcy: p.avgCostCcy ?? null,
      price: ctxMoney(p.price),
      priceCcy: p.priceCcy ?? null,
      value: ctxMoney(p.valueBase),
      sharePct: ctxRound(p.weightPct, 1),
      gainPct: ctxRound(p.unrealizedGainPct, 1),
    };
  });
  /* A rule's result from the last daily check, matched by its ident. */
  const ruleView = (
    rules: CtxRule[] | undefined,
    results: { ruleIdent?: string; title?: string; fired?: boolean; observed?: number | string | null }[],
  ) =>
    (rules ?? []).slice(0, 3).map((r) => {
      const ident = String(r.ruleIdent ?? r.id ?? "");
      const res =
        results.find((x) => ident && x.ruleIdent === ident) ??
        results.find((x) => x.title === r.title);
      add(res?.observed);
      return {
        watches: clipText(r.title, 80) ?? "",
        ...(res ? { hit: !!res.fired, now: ctxRound(res.observed, 1) } : {}),
      };
    });
  const checkups = (input.checkups ?? []).map((t) => {
    const results = t.evalDetail?.rules ?? [];
    /* Business checks (D15): the holder's own questions and last answer
       — Tally can refer to them, never answer them. The prompt budget
       can't carry every question at ~160 chars each: deal-breakers lead,
       three shown, a count for what stays on the card. */
    const shownChecks = t.checks?.length
      ? [
          ...t.checks.filter((c) => c.bucket === "break"),
          ...t.checks.filter((c) => c.bucket !== "break"),
        ].slice(0, 3)
      : [];
    return {
      id: t.id,
      symbol: t.symbol,
      status: statusWord(t.status),
      reason: clipText(t.thesis, 240),
      reasonFr: clipText(t.thesisFr, 240),
      dealBreakers: ruleView(t.breakRules, results),
      earlyWarnings: ruleView(t.driftRules, results),
      ...(shownChecks.length
        ? {
            businessChecks: shownChecks.map((c) => ({
              asks: clipText(c.question, 160) ?? "",
              kind: c.bucket === "drift" ? "early warning" : "deal-breaker",
              answer:
                (t.evalDetail?.checks ?? []).find((r) => r.checkId === c.id)?.answer ??
                "not answered",
            })),
            ...((t.checks?.length ?? 0) > shownChecks.length
              ? { moreChecks: (t.checks?.length ?? 0) - shownChecks.length }
              : {}),
          }
        : {}),
    };
  });
  const goals = (input.goals ?? []).map((g) => {
    add(g.target);
    add(g.evalDetail?.observed);
    /* "by December 31" — the day is a date, not a claim. */
    const day = /^\d{4}-\d{2}-(\d{2})/.exec(g.deadline ?? "")?.[1];
    if (day) add(Number(day));
    const [measures, unit] = GOAL_MEASURE[g.metric] ?? [g.metric, ""];
    const now = ctxRound(g.evalDetail?.observed, 1);
    return {
      id: g.id,
      title: g.title,
      status: statusWord(g.status),
      measures,
      target: `${g.op === "lte" ? "at most" : "at least"} ${ctxRound(g.target, 2)}${unit}`,
      now: now === null ? null : `${now}${unit}`,
      deadline: g.deadline ?? null,
    };
  });
  const alerts = (input.alerts ?? []).map((s) => ({
    id: s.id,
    name: s.name,
    on: s.enabled,
    watches: (s.rules ?? [])
      .slice(0, 3)
      .map((r) => clipText(r.title, 80))
      .filter(Boolean),
  }));
  const recentAlerts = (input.recentAlerts ?? []).slice(0, 8).map((a) => {
    add(a.observed);
    return {
      title: clipText(a.title, 80),
      symbol: a.symbol ?? undefined,
      now: ctxRound(a.observed, 1),
      at: a.at.slice(0, 10),
    };
  });
  const watchlist = (input.watchlist ?? []).slice(0, 30);
  const counts = {
    holdings: positions.length,
    watching: watchlist.length,
    checkups: checkups.length,
    goals: goals.length,
    alerts: alerts.length,
    alertsOn: alerts.filter((a) => a.on).length,
    needALook: [...checkups, ...goals].filter((x) => x.status === "take a look").length,
    offTrack: [...checkups, ...goals].filter((x) => x.status === "off track").length,
  };
  for (const n of Object.values(counts)) add(n);
  const holder: Record<string, string> = {};
  for (const k of ["risk", "horizon", "goal", "mandate"]) {
    const v = clipText(input.holder?.[k], 300);
    if (v) holder[k] = v;
  }
  const ctx: Record<string, unknown> = {
    portfolio: {
      currency: input.baseCurrency ?? "CAD",
      totalValue: ctxMoney(m.totalValue),
      cash: ctxMoney(m.cashTotal),
      holdings: positions,
    },
    counts,
    watchlist,
    checkups,
    goals,
    alerts,
    recentAlerts,
    ...(Object.keys(holder).length ? { holder } : {}),
    memories: (input.memories ?? []).slice(0, 15).map((x) => ({
      kind: x.kind,
      symbol: x.symbol ?? undefined,
      text: String(x.text).slice(0, 300),
    })),
  };
  return { ctx, numbers };
}

/** A digest item's link to the portfolio, in the app's words (D4). */
export function digestLinkWord(link: string | undefined): string | undefined {
  if (!link) return undefined;
  const m = /^thesis:(\w+)$/.exec(link);
  if (m) return `check-up ${statusWord(m[1])}`;
  const words: Record<string, string> = {
    position: "you own it",
    watch: "you follow it",
    scan: "a topic you follow",
  };
  return words[link];
}
