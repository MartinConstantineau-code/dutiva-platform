/**
 * The Charter, run against the live portfolio (docs/CHARTER.md §3, §6):
 * every compiled number and rule becomes a monitor with today's value,
 * and the monitors together set the plan state. The daily check runs this
 * server-side and writes the result; the UI renders what it wrote, and
 * the dev seed runs the same function.
 *
 * Language-free: monitors carry keys and numbers; the surfaces say them.
 */
import type {
  CharterOverride,
  PreCommitment,
  CharterBody,
  CharterEval,
  CharterMonitor,
  InvestCharter,
  PlanState,
  Sleeve,
} from "./charterTypes.ts";
import {
  blendedReturnExact,
  emergencyRunway,
  fundedRatioExact,
  goalMix,
  requiredReturnExact,
  riskRead,
} from "./charterMath.ts";
import { reviewClock } from "./charterLog.ts";
import { compileClause, sleeveOf, tierOf, SLEEVES } from "./charterRules.ts";
import { RULES_PACK, rulesPackStale, type RulesPack } from "./rulesPack.ts";
import type { Archetype, ThesisIntent, ThesisStatus } from "./types.ts";
import { decAdd, decCmp, decDiv, decMul, decPercent, decSub, decimalText } from "./fx.ts";

/** A band or cap counts as close once this share of it is used (§3 Drifting). */
export const NEAR_SHARE = 0.8;
/** A1 goes stale after this many days (A1 rules). */
export const SNAPSHOT_STALE_DAYS = 180;
/** A risk edit made this far below the high waits (A10.3). */
export const STRESS_EDIT_DRAWDOWN_PCT = 15;
export const STRESS_EDIT_WAIT_DAYS = 7;

const DAY = 86_400_000;

export interface HeldPosition {
  symbol: string;
  /** Market value in the base currency; null when it can't be priced. */
  valueBase: number | string | null;
  /** What was paid for it, base currency — the cost cap reads this (A6). */
  costBase?: number | string | null;
}

export interface LiveBet {
  symbol: string;
  role: ThesisIntent | null;
  archetype: Archetype | null;
  status: ThesisStatus | null;
}

export interface EvalInput {
  body: CharterBody;
  positions: HeldPosition[];
  bets: LiveBet[];
  /** Daily portfolio values, oldest first. */
  history: (number | string)[];
  /** When this version was signed — the review clock starts here. */
  signedAt: string | null;
  /** The whole portfolio, cash included. Holding and theme shares read
      against it — the same "share of your portfolio" every page shows. */
  portfolioValue?: number | string | null;
  now?: Date;
  pack?: RulesPack;
  /** Out-of-plan trades logged to the decision log (A8.2) — they count
      with the ones written in A8. */
  overrides?: CharterOverride[];
  /** The newest review in the decision log — it may sit in a version still waiting. */
  reviewedAt?: string | null;
}

/** The deepest pre-commitment the drawdown has reached — stress mode's
    trigger, and what an out-of-plan sell is checked against (A8.1, A8.2). */
export function firedPrecommitment(
  body: CharterBody,
  drawdownPct: number | string | null,
): PreCommitment | null {
  const drawdown = exactText(drawdownPct);
  if (drawdown === null) return null;
  const ladder = [...body.behaviour.precommitments].sort((a, b) => exactCmp(b.drawdownPct, a.drawdownPct));
  return ladder.find((c) => exactCmp(drawdown, c.drawdownPct) >= 0) ?? null;
}

const exactText = (v: number | string | null | undefined): string | null =>
  v === null || v === undefined ? null : decimalText(v);
const exactNumber = (v: string | null): number | null => v === null ? null : Number(v);
const exactCmp = (a: string | number, b: string | number): number => decCmp(a, b);

export function drawdownFromHighExact(history: (number | string)[]): string | null {
  const vals = history
    .map((v) => exactText(v))
    .filter((v): v is string => v !== null && exactCmp(v, 0) > 0);
  if (vals.length < 2) return null;
  const high = vals.reduce((a, b) => exactCmp(a, b) >= 0 ? a : b);
  const last = vals[vals.length - 1];
  const down = decPercent(decSub(high, last), high);
  return exactCmp(down, 0) < 0 ? "0" : down;
}

/** Percent below the highest value seen, compared in fixed decimal. */
export function drawdownFromHigh(history: (number | string)[]): number | null {
  return exactNumber(drawdownFromHighExact(history));
}

/** A sleeve's band edges, percent of what's invested. */
export function bandEdges(body: CharterBody, s: Sleeve): [number, number] {
  const p = body.allocation.sleeves[s];
  const target = String(p.targetPct);
  const half = p.band.type === "abs"
    ? String(p.band.width)
    : decDiv(decMul(target, String(p.band.width)), "100");
  return [
    Number(exactCmp(decSub(target, half), 0) < 0 ? "0" : decSub(target, half)),
    Number(exactCmp(decAdd(target, half), 100) > 0 ? "100" : decAdd(target, half)),
  ];
}

const upperExact = (now: string | null, limit: number): CharterMonitor["status"] =>
  now === null
    ? "unscanned"
    : exactCmp(now, limit) > 0
      ? "broken"
      : exactCmp(now, decMul(String(limit), String(NEAR_SHARE))) >= 0
        ? "drifting"
        : "on_track";
const lowerExact = (now: string | null, limit: number): CharterMonitor["status"] =>
  now === null ? "unscanned" : exactCmp(now, limit) < 0 ? "broken" : "on_track";
const exactPct = (part: string, whole: string): string | null =>
  exactCmp(whole, 0) > 0 ? decPercent(part, whole) : null;
const exactMax0 = (v: string) => exactCmp(v, 0) < 0 ? "0" : v;
const exactMin100 = (v: string) => exactCmp(v, 100) > 0 ? "100" : v;

export function evaluateCharter(input: EvalInput): CharterEval {
  const now = input.now ?? new Date();
  const pack = input.pack ?? RULES_PACK;
  const { body } = input;
  const monitors: CharterMonitor[] = [];
  const valued = input.positions.map((p) => ({
    ...p,
    exactValue: exactText(p.valueBase),
  })).filter((p) => p.exactValue !== null && exactCmp(p.exactValue, 0) > 0);
  const investedExact = valued.reduce((sum, p) => decAdd(sum, p.exactValue!), "0");
  const valueOfExact = (symbol: string) =>
    valued
      .filter((p) => p.symbol.toUpperCase() === symbol.toUpperCase())
      .reduce((sum, p) => decAdd(sum, p.exactValue!), "0");
  /** Share of what's invested — the sleeves add up to 100% of it. */
  const weightExact = (symbol: string) => exactPct(valueOfExact(symbol), investedExact);
  /** Share of the whole portfolio — what holdings and themes are capped on. */
  const portfolioExact = exactText(input.portfolioValue);
  const wholeExact = portfolioExact !== null && exactCmp(portfolioExact, 0) > 0
    ? portfolioExact
    : investedExact;
  const shareExact = (symbol: string) => exactPct(valueOfExact(symbol), wholeExact);
  const priced = valued;
  const betOf = (symbol: string) =>
    input.bets.find((b) => b.symbol.toUpperCase() === symbol.toUpperCase()) ?? null;
  // One entry per holding, as the holder spelled it; matching ignores case.
  const held = [
    ...new Map(priced.map((p) => [p.symbol.toUpperCase(), p.symbol] as const)).values(),
  ];

  // Sleeves — the check-up's role puts each holding in one (A5.1).
  const sleevesExact: Record<Sleeve | "unassigned", string> = {
    core: "0",
    conviction: "0",
    speculation: "0",
    unassigned: "0",
  };
  for (const sym of held) {
    const w = weightExact(sym) ?? "0";
    const sleeve = sleeveOf(betOf(sym)?.role);
    const key = sleeve ?? "unassigned";
    sleevesExact[key] = decAdd(sleevesExact[key], w);
  }
  const sleeves: CharterEval["sleeves"] = {
    core: Number(sleevesExact.core),
    conviction: Number(sleevesExact.conviction),
    speculation: Number(sleevesExact.speculation),
    unassigned: Number(sleevesExact.unassigned),
  };
  for (const s of SLEEVES) {
    const policy = body.allocation.sleeves[s];
    const target = String(policy.targetPct);
    const width = String(policy.band.width);
    const halfWidth = policy.band.type === "abs" ? width : decDiv(decMul(target, width), "100");
    const loExact = exactMax0(decSub(target, halfWidth));
    const hiExact = exactMin100(decAdd(target, halfWidth));
    const lo = Number(loExact);
    const hi = Number(hiExact);
    const nowExact = exactCmp(investedExact, 0) > 0 ? sleevesExact[s] : null;
    const half = decCmp(hiExact, loExact) === 0 ? "1" : decDiv(decSub(hiExact, loExact), "2");
    const dev = nowExact === null
      ? "0"
      : exactCmp(nowExact, target) >= 0
        ? decSub(nowExact, target)
        : decSub(target, nowExact);
    monitors.push({
      id: `sleeve:${s}`,
      key: "sleeve",
      ref: s,
      op: "outside",
      limit: lo,
      limit2: hi,
      now: exactNumber(nowExact),
      status:
        nowExact === null
          ? "unscanned"
          : exactCmp(nowExact, loExact) < 0 || exactCmp(nowExact, hiExact) > 0
            ? "broken"
            : exactCmp(dev, decMul(half, String(NEAR_SHARE))) >= 0
              ? "drifting"
              : "on_track",
    });
  }

  // Themes — measured by bet, not by ticker; partial weights are the look-through (A5.3).
  for (const t of body.allocation.themes) {
    let exposure = "0";
    for (const sym of t.symbols) exposure = decAdd(exposure, shareExact(sym) ?? "0");
    for (const [sym, part] of Object.entries(t.partial)) {
      exposure = decAdd(exposure, decMul(shareExact(sym) ?? "0", String(part)));
    }
    const nowExact = exactCmp(investedExact, 0) > 0 ? exposure : null;
    monitors.push({
      id: `theme:${t.id}`,
      key: "theme",
      ref: t.name,
      op: "above",
      limit: t.capPct,
      now: exactNumber(nowExact),
      status: upperExact(nowExact, t.capPct),
    });
  }

  // Positions — the kind of bet sets the tier, the tier sets the cap (A6).
  for (const sym of held) {
    const bet = betOf(sym);
    const tier = tierOf(bet?.archetype ?? null, bet?.role ?? null);
    const cap = body.positions.tiers[tier].marketCapPct;
    const run = body.positions.letRun.find(
      (l) =>
        l.symbol.toUpperCase() === sym.toUpperCase() &&
        l.reason.trim() &&
        (!l.until || Date.parse(l.until) > now.getTime()),
    );
    const w = shareExact(sym);
    if (run) continue; // a written decision to let it run, not drift nobody chose
    monitors.push({
      id: `position:${sym.toUpperCase()}`,
      key: "position",
      ref: sym,
      tier,
      op: "above",
      limit: cap,
      now: exactNumber(w),
      status: upperExact(w, cap),
    });
  }

  // The holder's own rules that compile to something measurable (CH1).
  for (const c of body.positions.ownRules) {
    const r = compileClause(c.text);
    if (r.kind !== "rule") continue;
    let nowVal: number | null = null;
    if (r.subject === "position") {
      const shares = held.map((s) => shareExact(s)).filter((v): v is string => v !== null);
      nowVal = shares.length ? Number(shares.reduce((a, b) => exactCmp(a, b) >= 0 ? a : b)) : null;
    } else if (r.subject.startsWith("sleeve:")) {
      const key = r.subject.slice(7) as Sleeve;
      nowVal = exactCmp(investedExact, 0) > 0 ? Number(sleevesExact[key]) : null;
    } else if (r.subject === "runway") nowVal = emergencyRunway(body.position);
    else continue;
    monitors.push({
      id: `own:${c.id}`,
      key: r.subject === "runway" ? "runway" : r.subject === "position" ? "position" : "sleeve",
      ref: c.text,
      op: r.limit === "max" ? "above" : "below",
      limit: r.value,
      now: nowVal,
      status: r.limit === "max" ? upperExact(exactText(nowVal), r.value) : lowerExact(exactText(nowVal), r.value),
    });
  }

  // Emergency runway, from the holder's own A1 numbers.
  const floor = body.position.emergencyFloorMonths;
  if (floor !== null) {
    const runway = emergencyRunway(body.position);
    monitors.push({
      id: "runway",
      key: "runway",
      op: "below",
      limit: floor,
      now: runway,
      status: lowerExact(exactText(runway), floor),
    });
  }

  // Registered room (CH12).
  for (const a of body.accounts) {
    if (!a.held || a.type === "nonreg" || a.roomAvailable === null || a.roomAvailable <= 0)
      continue;
    const contributed = exactText(a.contributedThisYear);
    const room = exactText(a.roomAvailable);
    const usedExact = contributed === null || room === null ? null : exactPct(contributed, room);
    const used = exactNumber(usedExact);
    monitors.push({
      id: `room:${a.type}`,
      key: "room",
      ref: a.type,
      op: "above",
      limit: 100,
      now: used,
      status:
        usedExact === null
          ? "unscanned"
          : exactCmp(usedExact, 100) > 0
            ? "broken"
            : exactCmp(usedExact, 90) >= 0
              ? "drifting"
              : "on_track",
    });
  }

  // Overrides in the last 12 months (A8.4 — 3 starts a review).
  const yearAgo = now.getTime() - 365 * DAY;
  const overrides = [...body.behaviour.overrides, ...(input.overrides ?? [])].filter(
    (o) => Date.parse(o.at) > yearAgo,
  ).length;
  monitors.push({
    id: "overrides",
    key: "overrides",
    op: "above",
    limit: 2,
    now: overrides,
    status: overrides > 2 ? "broken" : overrides === 2 ? "drifting" : "on_track",
  });

  // Conviction and speculation bets need a checked check-up (CH20).
  const unchecked = held.filter((sym) => {
    const bet = betOf(sym);
    const s = sleeveOf(bet?.role);
    return (s === "conviction" || s === "speculation") && bet?.status !== "healthy";
  }).length;
  if (held.length)
    monitors.push({
      id: "unchecked_bet",
      key: "unchecked_bet",
      op: "above",
      limit: 0,
      now: unchecked,
      status: unchecked > 0 ? "drifting" : "on_track",
    });

  // Days since the last review.
  const clock = reviewClock(body, input.signedAt, input.reviewedAt ?? null);
  const since = clock.last;
  const days = since ? Math.floor((now.getTime() - Date.parse(since)) / DAY) : null;
  monitors.push({
    id: "review_days",
    key: "review_days",
    op: "above",
    limit: 365,
    now: days,
    status: days === null ? "unscanned" : days > 365 ? "broken" : "on_track",
  });

  // Drawdown — the trigger for the holder's own words (A8.1).
  const drawdownExact = drawdownFromHighExact(input.history);
  const drawdownPct = exactNumber(drawdownExact);
  const risk = riskRead(body, exactCmp(investedExact, 0) > 0 ? investedExact : null, now);
  const ladder = [...body.behaviour.precommitments].sort((a, b) => exactCmp(a.drawdownPct, b.drawdownPct));
  const firstTrigger = ladder[0]?.drawdownPct ?? risk.bindingPct ?? null;
  if (firstTrigger !== null)
    monitors.push({
      id: "drawdown",
      key: "drawdown",
      op: "above",
      limit: firstTrigger,
      now: drawdownPct,
      status:
        drawdownPct === null
          ? "unscanned"
          : exactCmp(drawdownExact!, firstTrigger) >= 0
            ? "broken"
            : exactCmp(drawdownExact!, decMul(String(firstTrigger), String(NEAR_SHARE))) >= 0
              ? "drifting"
              : "on_track",
    });
  const fired = drawdownExact === null
    ? null
    : [...body.behaviour.precommitments]
      .sort((a, b) => exactCmp(b.drawdownPct, a.drawdownPct))
      .find((c) => exactCmp(drawdownExact, c.drawdownPct) >= 0) ?? null;

  // Stale — the snapshot, the review date, the rules pack, the rehearsal.
  let stale: CharterEval["stale"];
  const snap = body.position.snapshotDate ? Date.parse(body.position.snapshotDate) : null;
  if (snap !== null && now.getTime() - snap > SNAPSHOT_STALE_DAYS * DAY) stale = "snapshot";
  else if (Number.isFinite(clock.next) && clock.next + DAY < now.getTime()) stale = "review";
  else if (rulesPackStale(pack, now)) stale = "rules_pack";
  else if (body.rehearsal.date && now.getTime() - Date.parse(body.rehearsal.date) > 365 * DAY)
    stale = "rehearsal";

  const broken = monitors.some((m) => m.status === "broken" && m.key !== "drawdown");
  const drifting = monitors.some((m) => m.status === "drifting");
  const state: PlanState = fired
    ? "stress"
    : broken
      ? "breach"
      : drifting
        ? "drifting"
        : stale
          ? "stale"
          : "in_policy";
  // Each goal at the base case: on track when covered, needs a look when
  // only the high case gets there, off track past it (CH7's own test).
  const profile = risk.profile ?? "balanced";
  const goals = body.goals.map((g) => {
    const r = requiredReturnExact(g, now);
    const mix = goalMix(g, profile, now);
    const basePctExact = blendedReturnExact(mix, body.assumptions, "base");
    const highPctExact = blendedReturnExact(mix, body.assumptions, "high");
    const status: CharterEval["goals"][number]["status"] =
      r.kind === "unknown" || basePctExact === null || highPctExact === null
        ? "unscanned"
        : r.kind === "funded" || (r.kind === "rate" && exactCmp(r.pct, basePctExact) <= 0)
          ? "on_track"
          : r.kind === "rate" && exactCmp(r.pct, highPctExact) <= 0
            ? "drifting"
            : "broken";
    const fundedExact = basePctExact === null ? null : fundedRatioExact(g, basePctExact, now);
    return {
      id: g.id,
      fundedRatio: exactNumber(fundedExact),
      requiredPct: r.kind === "rate" ? Number(r.pct) : null,
      basePct: basePctExact === null ? NaN : Number(basePctExact),
      status,
    };
  });

  return {
    state,
    monitors,
    goals,
    stale,
    precommitmentId: fired?.id,
    drawdownPct,
    sleeves,
  };
}

/**
 * The version in force: the newest signed one, unless it's a stress edit
 * still waiting out its days or its re-confirmation — then the version
 * before it stays in force (it isn't superseded until the confirm).
 */
export function activeCharter(rows: InvestCharter[]): InvestCharter | null {
  return (
    rows
      .filter((r) => r.status === "signed" && (!r.stressEdit || r.confirmedAt))
      .sort((a, b) => b.version - a.version)[0] ?? null
  );
}

/** A stress edit signed but not yet in force. */
export function waitingCharter(rows: InvestCharter[]): InvestCharter | null {
  return rows.find((r) => r.status === "signed" && r.stressEdit && !r.confirmedAt) ?? null;
}

/** The wait is over — the holder may now re-confirm. */
export const waitOver = (r: InvestCharter, now: Date = new Date()) =>
  !r.effectiveAt || Date.parse(r.effectiveAt) <= now.getTime();

/** A10.3 — is this change a risk edit made under stress? */
export function isStressEdit(
  before: CharterBody | null,
  after: CharterBody,
  drawdownPct: number | string | null,
  dayDropPct: number | string | null = null,
): boolean {
  if (!before) return false;
  const drawdown = exactText(drawdownPct);
  const dayDrop = exactText(dayDropPct);
  const underStress = (drawdown !== null && exactCmp(drawdown, STRESS_EDIT_DRAWDOWN_PCT) > 0) ||
    (dayDrop !== null && exactCmp(dayDrop, 5) >= 0);
  if (!underStress) return false;
  return riskChanged(before, after);
}

/** Did the change raise or lower risk? Raising the emergency floor never counts. */
export function riskChanged(before: CharterBody, after: CharterBody): boolean {
  const same = (a: unknown, b: unknown) => JSON.stringify(a) === JSON.stringify(b);
  return (
    !same(before.allocation.sleeves, after.allocation.sleeves) ||
    !same(before.allocation.assetClasses, after.allocation.assetClasses) ||
    !same(before.allocation.themes, after.allocation.themes) ||
    !same(before.positions.tiers, after.positions.tiers) ||
    !same(before.rehearsal.answers, after.rehearsal.answers) ||
    (after.position.emergencyFloorMonths ?? 0) < (before.position.emergencyFloorMonths ?? 0)
  );
}
