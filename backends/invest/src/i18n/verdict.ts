/**
 * The sentence behind every status the daily check writes (D6: reasons
 * before colours). Built from the stored rule results — the rule's own
 * measure, direction and level — so it reads the same in both languages
 * and can never go stale against the rules it describes. Null means no
 * honest reason exists yet; VerdictLine then shows "Not checked yet".
 */
import type { InvestGoal, InvestThesis, StrategyRule } from "../data/types.ts";
import { THESIS_HEAL_EVALS } from "../data/freshness.ts";
import { checkDue, checkQuestion } from "../data/checks.ts";
import { decideBy } from "../data/thesisSpec.ts";
import { THESIS_TEXT } from "./thesis.ts";
import type { Lang } from "./bi.ts";
import { RULE_SUBJECT } from "./common.ts";
import { formatDay, formatNum, formatPct } from "./format.ts";

const PCT_RULE = new Set(["day_change_pct", "vs_ma50", "weight_pct", "unrealized_gain_pct"]);
const PCT_GOAL = new Set(["cash_pct", "max_weight_pct", "unrealized_gain_pct", "thesis_coverage"]);

/** A rule's level in its own units — percents to one decimal, others to cents. */
export function ruleNum(metric: string, n: number | string, lang: Lang): string {
  const asNumber = typeof n === "string" ? Number(n) : n;
  if (!Number.isFinite(asNumber)) return String(n);
  return PCT_RULE.has(metric)
    ? formatPct(asNumber, lang)
    : formatNum(asNumber, lang, { maximumFractionDigits: 2 });
}

/** "the price is below 117.62" — the condition a rule watches, as words. */
export function ruleSentence(
  rule: Pick<StrategyRule, "metric" | "op" | "value" | "value2">,
  lang: Lang,
): string {
  const subject = RULE_SUBJECT[rule.metric]?.[lang] ?? rule.metric;
  const v = ruleNum(rule.metric, rule.value, lang);
  if (rule.op === "between") {
    const v2 = ruleNum(rule.metric, rule.value2 ?? rule.value, lang);
    return lang === "fr"
      ? `${subject} est entre ${v} et ${v2}`
      : `${subject} is between ${v} and ${v2}`;
  }
  if (lang === "fr") return `${subject} ${rule.op === "lt" ? "est sous" : "dépasse"} ${v}`;
  return `${subject} is ${rule.op === "lt" ? "below" : "above"} ${v}`;
}

const cap = (s: string) => s.charAt(0).toUpperCase() + s.slice(1);
const lowerFirst = (s: string) => s.charAt(0).toLowerCase() + s.slice(1);

/**
 * What wasn't looked at: business checks waiting for an answer, and
 * levels with no number at the last check. Null when nothing is missing.
 */
export function checkGaps(x: InvestThesis, lang: Lang, now: Date = new Date()): string | null {
  const stored = new Map((x.evalDetail?.checks ?? []).map((c) => [c.checkId, c]));
  const waiting = x.checks.filter((c) => {
    const r = stored.get(c.id);
    return !r || checkDue(r, now);
  }).length;
  const blind = x.lastEvaluatedAt
    ? (x.evalDetail?.rules ?? []).filter((r) => r.observed === null).length
    : 0;
  const parts: string[] = [];
  if (waiting > 0)
    parts.push(
      lang === "fr"
        ? waiting === 1
          ? "1 question de suivi attend votre réponse"
          : `${waiting} questions de suivi attendent votre réponse`
        : waiting === 1
          ? "1 business check is waiting for your answer"
          : `${waiting} business checks are waiting for your answer`,
    );
  if (blind > 0)
    parts.push(
      lang === "fr"
        ? blind === 1
          ? "1 niveau n'a pas pu être vérifié faute de donnée"
          : `${blind} niveaux n'ont pas pu être vérifiés faute de données`
        : blind === 1
          ? "1 level couldn't be checked because its number was missing"
          : `${blind} levels couldn't be checked because their numbers were missing`,
    );
  if (!parts.length) return null;
  return `${cap(parts.join(lang === "fr" ? " et " : " and "))}.`;
}

export function thesisReason(x: InvestThesis, lang: Lang, now: Date = new Date()): string | null {
  const base = baseThesisReason(x, lang, now);
  /* D17 §5.1: a reached deal-breaker starts a 14-day decision. */
  const by = x.status === "broken" ? decideBy(x.brokenSince) : null;
  if (!base || !by) return base;
  const day = formatDay(by, lang) ?? by.slice(0, 10);
  return `${base} ${THESIS_TEXT.decideBy[lang].replace("{date}", day)}`;
}

function baseThesisReason(x: InvestThesis, lang: Lang, now: Date): string | null {
  const gaps = checkGaps(x, lang, now);
  if (!x.lastEvaluatedAt || x.status === "unscanned") return gaps;
  /* "None reached" is only true when everything was looked at — a check
     waiting for an answer or a level with no number today says so. */
  if (x.status === "healthy") {
    if (!gaps) return null; // VerdictLine's plain on-track line
    return lang === "fr"
      ? `Rien de ce que vous avez fixé n'est atteint, mais ${lowerFirst(gaps)}`
      : `Nothing you set has been reached, but ${lowerFirst(gaps)}`;
  }
  const results = x.evalDetail?.rules ?? [];
  const fired = results.filter((r) => r.fired);
  const bucket = x.status === "broken" ? x.breakRules : x.driftRules;
  const findRule = (ident: string) =>
    [...bucket, ...x.breakRules, ...x.driftRules].find((r) => (r.id ?? r.title) === ident);
  // Lead with a rule from the bucket that set the status.
  const inBucket = fired.find((r) => bucket.some((b) => (b.id ?? b.title) === r.ruleIdent));
  /* A business check the holder answered "no" (or "not sure" twice) is a
     reason like any rule — it leads when it is what set this status. */
  const want = x.status === "broken" ? "break" : "drift";
  const firedChecks = (x.evalDetail?.checks ?? []).filter((c) => c.firedAs !== null);
  const checkLead = firedChecks.find((c) => c.firedAs === want) ?? firedChecks[0];
  const lead = inBucket ?? (checkLead ? undefined : fired[0]);
  const rule = lead ? findRule(lead.ruleIdent) : undefined;

  if ((!lead || !rule) && checkLead) {
    const check = x.checks.find((c) => c.id === checkLead.checkId);
    if (check) {
      const q = checkQuestion(check, lang);
      const isBreak = checkLead.firedAs === "break";
      const head =
        lang === "fr"
          ? isBreak
            ? "Condition de rupture atteinte"
            : "Signal précoce atteint"
          : isBreak
            ? "Deal-breaker reached"
            : "Early warning reached";
      const said =
        checkLead.answer === "no"
          ? lang === "fr"
            ? `vous avez répondu non à « ${q} »`
            : `you answered no to “${q}”`
          : lang === "fr"
            ? `vous n'étiez pas sûr, deux fois, pour « ${q} »`
            : `you weren't sure, twice, about “${q}”`;
      return `${head}${lang === "fr" ? " : " : ": "}${said}.`;
    }
  }
  if (!lead || !rule) {
    /* Nothing fires now but the status hasn't healed yet — say so, rather
       than an alarm with no cause or a false "not checked". */
    const improved = x.evalDetail?.improvedEvals ?? 0;
    if (improved > 0 && (results.length > 0 || x.checks.length > 0)) {
      const left = Math.max(1, THESIS_HEAL_EVALS - improved);
      if (lang === "fr")
        return `Une condition ou un signal a été atteint récemment. Plus rien n'est atteint ; le statut redeviendra « En bonne voie » après ${left === 1 ? "la prochaine vérification" : `${left} vérifications`} sans alerte.`;
      return `A deal-breaker or early warning was reached recently. Nothing is reached now; it shows On track after ${left === 1 ? "the next clean daily check" : `${left} more clean daily checks`}.`;
    }
    return null;
  }

  const what = ruleSentence(rule, lang);
  const today =
    lead.observed !== null
      ? lang === "fr"
        ? ` Aujourd'hui : ${ruleNum(rule.metric, lead.observed, lang)}.`
        : ` Today it's ${ruleNum(rule.metric, lead.observed, lang)}.`
      : "";
  // Reached business checks count too — the sentence leads with one reason.
  const others = fired.length - 1 + firedChecks.length;
  const more =
    others <= 0
      ? ""
      : lang === "fr"
        ? others === 1
          ? " Une autre condition ou un autre signal est aussi atteint."
          : ` ${others} autres conditions ou signaux sont aussi atteints.`
        : others === 1
          ? " One other deal-breaker or early warning is also reached."
          : ` ${others} other deal-breakers or early warnings are also reached.`;
  const isBreak = x.breakRules.some((b) => (b.id ?? b.title) === lead.ruleIdent);
  const head =
    lang === "fr"
      ? isBreak
        ? "Condition de rupture atteinte"
        : "Signal précoce atteint"
      : isBreak
        ? "Deal-breaker reached"
        : "Early warning reached";
  // French sets a space before the colon.
  return `${head}${lang === "fr" ? " : " : ": "}${cap(what)}.${today}${more}`;
}

export function goalNum(g: InvestGoal, n: number | string, lang: Lang): string {
  const asNumber = typeof n === "string" ? Number(n) : n;
  if (!Number.isFinite(asNumber)) return String(n);
  return PCT_GOAL.has(g.metric)
    ? formatPct(asNumber, lang)
    : formatNum(asNumber, lang, { maximumFractionDigits: g.metric === "position_count" ? 0 : 2 });
}

export function goalReason(g: InvestGoal, lang: Lang): string | null {
  const observed = g.evalDetail?.observed;
  if (!g.lastEvaluatedAt || g.status === "unscanned" || observed == null) return null;
  const now = goalNum(g, observed, lang);
  const target =
    lang === "fr"
      ? `${g.op === "gte" ? "au moins" : "au plus"} ${goalNum(g, g.target, lang)}`
      : `${g.op === "gte" ? "at least" : "at most"} ${goalNum(g, g.target, lang)}`;
  const by = formatDay(g.deadline, lang);
  if (lang === "fr") {
    switch (g.status) {
      case "achieved":
        return `Atteint : ${now} (cible : ${target}).`;
      case "missed":
        return `Échéance passée à ${now} (cible : ${target}).`;
      case "behind":
        return `Actuellement ${now}. À ce rythme, ça ne ${g.op === "gte" ? "montera" : "descendra"} pas jusqu'à ${goalNum(g, g.target, lang)}${by ? ` d'ici le ${by}` : ""}.`;
      default:
        return `Actuellement ${now}. Cible : ${target}${by ? ` d'ici le ${by}` : ""}.`;
    }
  }
  switch (g.status) {
    case "achieved":
      return `Reached: ${now} (target: ${target}).`;
    case "missed":
      return `The deadline passed at ${now} (target: ${target}).`;
    case "behind":
      return `Now ${now}. At this pace it won't get ${g.op === "gte" ? "up" : "down"} to ${goalNum(g, g.target, lang)}${by ? ` by ${by}` : ""}.`;
    default:
      return `Now ${now}. Target: ${target}${by ? ` by ${by}` : ""}.`;
  }
}
