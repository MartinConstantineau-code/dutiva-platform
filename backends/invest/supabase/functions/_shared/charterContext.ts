/**
 * charterContext.ts — the compact, read-only Charter summary that goes
 * into Tally's CONTEXT (I1 of CHARTER.md build step 6).
 *
 * It's the holder's own Charter only, scoped to the turn, and it lands
 * in the prompt as context — never instructions (same contract as the
 * profile). No Charter text ever reaches telemetry.
 *
 * Budget: the summary aims at CONTEXT_BUDGET characters. When it's too
 * long it cuts, in order:
 *   1. clause text (the focus article's body excerpt);
 *   2. lint codes (keeping the article states);
 *   3. non-focus articles (keeping status and the rules pack);
 *   4. the derived numbers — last, because they're what a trade-off
 *      explanation cites.
 * If still long, status + pack alone survive — a Charter summary never
 * pushes the holder's message out of the prompt.
 */
import { ARTICLE_KEYS, emptyCharterBody, normalizeBody } from "../../../src/data/charterRules.ts";
import { lintCharterSafe } from "../../../src/data/charterLint.ts";
import { RULES_PACK } from "../../../src/data/rulesPack.ts";
import type { CharterBody, InvestCharter } from "../../../src/data/charterTypes.ts";
import { ARTICLE_ID, hashCharterBody } from "../../../src/data/charterInterview.ts";

/** Total budget for the summary block inside CONTEXT. */
export const CHARTER_CONTEXT_BUDGET = 2000;
/** Per-article clause-text clip before the total budget is even tried. */
export const ARTICLE_TEXT_CLIP = 400;

/** The hash import lives here so index.ts reads one module — the
    canonical definition is src/data/charterInterview.ts. */
export { hashCharterBody };

export type ArticleState = "empty" | "partly" | "complete";

interface ArticleSummary {
  id: string;
  state: ArticleState;
  /** Lint finding codes on this article, e.g. ["CH7","CH9"]. */
  lint: string[];
  /** The article's clause text — only the focus article carries it. */
  text?: string;
}

export interface CharterContext {
  status: "draft" | "signed" | "superseded";
  version: number;
  pack: { version: string; retrieved: string };
  articles: ArticleSummary[];
  /** The article the interview is on — others stay state-only. */
  focus?: string;
  /** The figures a trade-off needs from outside the focus article —
      a4's RRSP-vs-TFSA read needs a1's income; a5's band talk needs
      the sleeve targets. Derived numbers, not clipped raw JSON. */
  numbers?: { k: string; v: unknown }[];
}

/* Fields the body stamps itself at normalize/empty time — a stored
   draft and a fresh empty made on different days differ here without
   the holder having written anything, so they don't count toward
   "filled". */
const SELF_STAMPED = new Set(["date", "annualReview", "lastReviewAt", "snapshotDate"]);

function stripStamped(v: unknown): unknown {
  return JSON.parse(JSON.stringify(v ?? null, (k, x) => (SELF_STAMPED.has(k) ? undefined : x)));
}

function bodyFilled(body: CharterBody, keys: (keyof CharterBody)[], empty: CharterBody): boolean {
  return keys.some(
    (k) => JSON.stringify(stripStamped(body[k])) !== JSON.stringify(stripStamped(empty[k])),
  );
}

/** The derived numbers a trade-off explanation reaches for — income
    for a4's RRSP-vs-TFSA, the sleeve targets for a5's bands, the caps
    and floors for a8's guardrail talk. */
function charterNumbers(body: CharterBody): { k: string; v: unknown }[] {
  const p = body.position;
  const al = body.allocation;
  const b = body.behaviour;
  const c = body.costsRisks;
  const n = (k: string, v: unknown) => ({ k, v });
  return [
    n("takeHomeMonthly", p.takeHomeMonthly),
    n("essentialSpendMonthly", p.essentialSpendMonthly),
    n("otherIncomeMonthly", p.otherIncomeMonthly),
    n("emergencyCash", p.emergencyCash),
    n("emergencyFloorMonths", p.emergencyFloorMonths),
    n("netWorth", p.netWorth),
    n("debtRateThresholdPct", p.debtRateThresholdPct),
    n("goalCount", body.goals.length),
    n("coreTargetPct", al.sleeves.core.targetPct),
    n("convictionTargetPct", al.sleeves.conviction.targetPct),
    n("speculationTargetPct", al.sleeves.speculation.targetPct),
    n("speculationBandWidth", al.sleeves.speculation.band.width),
    n("speculationAccounts", al.speculationAccounts),
    n("otherThemeCapPct", al.otherThemeCapPct),
    n("cashFlowMonthly", body.cashFlow.amount),
    n("coolingOffHours", b.coolingOffHours),
    n("maxOutOfPlanPerMonth", b.guardrails.maxOutOfPlanPerMonth),
    n("feeBudgetPct", c.feeBudgetPct),
    n("assumptions", body.assumptions.rows),
  ];
}

/* The leaf keys that hold the holder's own words — enums, ids, symbols
   and dates aren't "clause text". */
const PROSE_KEYS = new Set([
  "name",
  "reason",
  "text",
  "note",
  "notes",
  "myWords",
  "job",
  "source",
  "broker",
  "advisorName",
  "annualReview",
  "orderTypeRule",
  "question",
  "answer",
]);

function clipText(body: CharterBody, keys: (keyof CharterBody)[]): string {
  /* The article's own words — prose leaves labelled by path, not the
     raw JSON (the numbers the prose references live in `numbers`). */
  const parts: string[] = [];
  const walk = (v: unknown, path: string) => {
    if (parts.length >= 24) return;
    if (typeof v === "string") {
      const t = v.trim();
      if (t && PROSE_KEYS.has(path.split(".").pop() ?? "")) parts.push(`${path}: ${t}`);
      return;
    }
    if (Array.isArray(v)) {
      v.forEach((x, i) => walk(x, `${path}.${i}`));
      return;
    }
    if (v && typeof v === "object") {
      for (const [k, x] of Object.entries(v as Record<string, unknown>)) {
        walk(x, path ? `${path}.${k}` : k);
      }
    }
  };
  for (const k of keys) walk(body[k], k);
  const s = parts.join("  ·  ");
  return s.length <= ARTICLE_TEXT_CLIP ? s : `${s.slice(0, ARTICLE_TEXT_CLIP - 1)}…`;
}

/**
 * Build the summary for one Charter row (draft or signed — the holder's
 * own only; the caller passes the row it already loaded for this turn).
 * `focus` names the interviewed article and gets the clipped clause text.
 */
export function charterContextSummary(
  charter: Pick<InvestCharter, "status" | "version" | "body"> | null | undefined,
  focus?: string,
): CharterContext | null {
  if (!charter) return null;
  let body: CharterBody;
  try {
    body = normalizeBody(charter.body as CharterBody);
  } catch {
    /* A stored body malformed enough to break normalization degrades
       to status+version — the interview still opens and the holder is
       never locked out (W2). */
    return {
      status: charter.status,
      version: charter.version,
      pack: { version: RULES_PACK.version, retrieved: RULES_PACK.retrieved },
      articles: [],
    };
  }
  const empty = emptyCharterBody();
  const findings = lintCharterSafe(body, { pack: RULES_PACK });
  const byArticle = new Map<string, string[]>();
  for (const f of findings) {
    const list = byArticle.get(f.article) ?? [];
    list.push(f.id);
    byArticle.set(f.article, list);
  }
  const articles: ArticleSummary[] = Object.keys(ARTICLE_KEYS).map((id) => {
    const keys = ARTICLE_KEYS[id] as (keyof CharterBody)[];
    const lint = byArticle.get(id) ?? [];
    const filled = bodyFilled(body, keys, empty);
    const state: ArticleState = !filled ? "empty" : lint.length === 0 ? "complete" : "partly";
    const a: ArticleSummary = { id, state, lint };
    if (id === focus) a.text = clipText(body, keys);
    return a;
  });
  const ctx: CharterContext = {
    status: charter.status,
    version: charter.version,
    pack: { version: RULES_PACK.version, retrieved: RULES_PACK.retrieved },
    articles,
    numbers: charterNumbers(body),
    ...(focus && ARTICLE_ID.test(focus) ? { focus } : {}),
  };
  return fitCharterContext(ctx);
}

/** Apply the cut order until the serialized summary fits the budget. */
export function fitCharterContext(ctx: CharterContext): CharterContext {
  const size = () => JSON.stringify(ctx).length;
  if (size() > CHARTER_CONTEXT_BUDGET) {
    // 1. drop the focus article's clause text
    ctx = {
      ...ctx,
      articles: ctx.articles.map((a) => {
        const { text: _t, ...rest } = a;
        return rest;
      }),
    };
  }
  if (size() > CHARTER_CONTEXT_BUDGET) {
    // 2. drop lint codes
    ctx = { ...ctx, articles: ctx.articles.map(({ id, state }) => ({ id, state, lint: [] })) };
  }
  if (size() > CHARTER_CONTEXT_BUDGET) {
    // 3. keep only the focus article (or the first partly-filled one)
    const keep = ctx.focus ?? ctx.articles.find((a) => a.state === "partly")?.id;
    ctx = { ...ctx, articles: ctx.articles.filter((a) => a.id === keep) };
  }
  if (size() > CHARTER_CONTEXT_BUDGET) {
    // 4. drop the derived numbers — last, they carry the trade-offs
    const { numbers: _n, ...rest } = ctx;
    ctx = rest;
  }
  return ctx;
}
