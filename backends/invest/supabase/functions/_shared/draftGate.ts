/**
 * draftGate.ts — the check-up draft's reviewer flags as one pure function,
 * for the model eval (eval-model.ts) and the training corpus (lib.ts).
 *
 * It mirrors the flag chain in invest-ai `fileDraft`: symbol confusion, a
 * fabricated source tail, unverified figures, no evaluable rules, rule
 * sanity (dead, already true, implausible, wrong direction), prose that
 * names a level no rule holds, a portfolio-weight deal-breaker, advice
 * wording, a long draft, unrounded figures, a bare '$', no French,
 * boilerplate. The
 * edge applies them to a live card; here they score a model or reject a
 * training sample. Keep the two in step.
 */
import {
  countAdviceWording,
  countBareCurrency,
  countBoilerplate,
  countCheckWording,
  maskTriggerLevels,
  proseLevels,
  countPortfolioBreaks,
  countProseRuleMismatch,
  countUnrounded,
  countUnverifiedFigures,
  extractReplyJson,
  isLongDraft,
  leadingTickerMismatch,
  stripCitedSourceTail,
} from "./chat.ts";
import { compareOp } from "../../../src/data/rules.ts";
import { decimalText } from "../../../src/data/fx.ts";
import { lintErrors, lintThesis, type ThesisShape } from "../../../src/data/thesisSpec.ts";

export interface DraftSpec {
  kind: string;
  input: Record<string, unknown>;
  /** Metric values at filing, for the already-true rule check. */
  observe?: Record<string, number>;
}

const RULE_METRICS = new Set([
  "day_change_pct",
  "vs_ma50",
  "price",
  "value_floor",
  "weight_pct",
  "unrealized_gain_pct",
  "cash_above",
]);
const RULE_OPS = new Set(["lt", "gt", "between"]);
const PCT_MAX: Record<string, number> = { day_change_pct: 60, vs_ma50: 150, weight_pct: 100 };
const INVERTED_PCT = new Set(["day_change_pct", "vs_ma50", "unrealized_gain_pct"]);

export interface DraftScore {
  /** True when the reply carried a `fields` object at all. */
  hasFields: boolean;
  fields: Record<string, unknown>;
  /** The prose the card would persist (fileDraft's outer/inner choice). */
  thesis: string;
  thesisFr: string;
  /** The symbol the model wrote, uppercased ("" when absent). */
  draftSym: string;
  words: number;
  unverified: number;
  /** Reviewer flags, in fileDraft's severity order. */
  flags: string[];
}

export function draftFlags(spec: DraftSpec, text: string): DraftScore {
  const { kind, input } = spec;
  const thesisKind = kind === "draft-thesis";
  const parsed = extractReplyJson(text) as {
    text?: unknown;
    fields?: Record<string, unknown>;
  } | null;
  const fields = parsed?.fields && typeof parsed.fields === "object" ? parsed.fields : {};
  const outer = String(parsed?.text ?? fields.text ?? "").trim();
  const inner = String(fields.thesis ?? fields.note ?? "").trim();
  const rawThesis =
    thesisKind && outer.length > Math.max(inner.length * 1.4, 120) ? outer : inner || outer;
  const stripped = stripCitedSourceTail(rawThesis);
  const thesis = stripped.cited ? stripped.text : rawThesis;
  const thesisFr = thesisKind
    ? stripCitedSourceTail(String(fields.thesisFr ?? "")).text.trim()
    : "";
  const flags: string[] = [];

  const asked = String(input.symbol ?? input.ticker ?? "")
    .trim()
    .toUpperCase();
  const draftSym = String(fields.symbol ?? fields.ticker ?? "")
    .trim()
    .toUpperCase();
  const foreign =
    draftSym && asked && draftSym !== asked
      ? draftSym
      : leadingTickerMismatch(
          draftSym || asked,
          thesis,
          typeof input.name === "string" ? input.name : null,
        );
  if (foreign) flags.push(`symbol_confusion:${foreign}`);
  if (stripped.cited) flags.push(`unverified_source:${stripped.cited}`);

  const ctxNums =
    input.context && typeof input.context === "object"
      ? Object.values(input.context as Record<string, unknown>)
          .map((v) => Number(v))
          .filter((n) => Number.isFinite(n))
      : [];
  const unverified =
    thesisKind && ctxNums.length
      ? countUnverifiedFigures(maskTriggerLevels(thesis, proseLevels(fields)), ctxNums)
      : 0;
  if (unverified > 0) flags.push(`unverified_figures:${unverified}`);

  const evaluable = (rs: unknown) => Array.isArray(rs) && rs.length > 0;
  if (
    thesisKind &&
    !evaluable(fields.breakRules) &&
    !evaluable(fields.driftRules) &&
    !evaluable(fields.checks)
  ) {
    flags.push("no_evaluable_rules");
  }
  let dead = 0;
  let tripped = 0;
  let implausible = 0;
  let inverted = 0;
  let priceRules = 0;
  for (const rs of [fields.breakRules, fields.driftRules]) {
    if (!Array.isArray(rs)) continue;
    for (const rr of rs as Record<string, unknown>[]) {
      const metric = String(rr?.metric ?? "");
      const op = String(rr?.op ?? "");
      const value = decimalText(rr?.value);
      const value2 = rr?.value2 === undefined ? undefined : decimalText(rr?.value2);
      if (
        !RULE_METRICS.has(metric) ||
        !RULE_OPS.has(op) ||
        value === null ||
        !String(rr?.title ?? "").trim() ||
        (op === "between" && (value2 === undefined || value2 === null))
      ) {
        dead++;
        continue;
      }
      const obs = spec.observe?.[metric];
      if (typeof obs === "number" && compareOp(obs, op as "lt" | "gt" | "between", value, value2 ?? undefined)) {
        tripped++;
        continue;
      }
      priceRules++;
      const bound = PCT_MAX[metric];
      const valueNum = Number(value);
      if (bound !== undefined && Math.abs(valueNum) > bound) implausible++;
      if (metric === "unrealized_gain_pct" && valueNum < -100) implausible++;
      if (op === "gt" && valueNum > 0 && INVERTED_PCT.has(metric)) inverted++;
    }
  }
  if (dead + tripped + implausible + inverted > 0) {
    flags.push(
      `rule_sanity:${[
        dead ? `${dead} dead` : "",
        tripped ? `${tripped} already true` : "",
        implausible ? `${implausible} implausible` : "",
        inverted ? `${inverted} wrong direction` : "",
      ]
        .filter(Boolean)
        .join(", ")}`,
    );
  }
  /* The prose and the triggers must say the same thing (D17). */
  if (thesisKind) {
    const disagree = countProseRuleMismatch(thesis, proseLevels(fields));
    if (disagree > 0) flags.push(`rules_disagree:${disagree}`);
    const portfolio = countPortfolioBreaks(fields.breakRules);
    if (portfolio > 0) flags.push(`portfolio_deal_breaker:${portfolio}`);
    const wording = countCheckWording(fields.checks);
    if (wording > 0) flags.push(`check_wording:${wording}`);
    // L6: number rules leave the check-up for Alerts at accept.
    if (priceRules > 0) flags.push(`price_rules_moved:${priceRules}`);
    const notReady = lintErrors(lintThesis(fields as ThesisShape)).map((f) => f.id);
    if (notReady.length) flags.push(`not_ready:${notReady.join(",")}`);
  }
  /* D11: short, rounded, no advice, both languages. */
  if (thesisKind) {
    const advice = countAdviceWording(`${thesis} ${thesisFr}`);
    if (advice > 0) flags.push(`advice_wording:${advice}`);
    if (isLongDraft(thesis) || isLongDraft(thesisFr)) flags.push("long_draft");
    const unrounded = countUnrounded(`${thesis} ${thesisFr}`);
    if (unrounded > 0) flags.push(`unrounded:${unrounded}`);
    const bare = countBareCurrency(thesis);
    if (bare > 0) flags.push(`bare_currency:${bare}`);
    if (thesis && !thesisFr) flags.push("no_french");
    const boiler = countBoilerplate(thesis);
    if (boiler > 0) flags.push(`boilerplate:${boiler}`);
  }
  return {
    hasFields: Object.keys(fields).length > 0,
    fields,
    thesis,
    thesisFr,
    draftSym,
    words: thesis.split(/\s+/).filter(Boolean).length,
    unverified,
    flags,
  };
}
