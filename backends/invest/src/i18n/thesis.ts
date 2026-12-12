/**
 * The investment thesis principles (D17) in words — archetypes, driver
 * categories, trigger fields, and each lint finding as a plain fix-it
 * line (never a rule ID on screen). Shared by Check-ups and the Tally
 * review drawer.
 */
import type {
  Archetype,
  BusinessCheck,
  DriverCategory,
  TriggerOperator,
  TriggerPersistence,
  TriggerSource,
} from "../data/types.ts";
import type { LintFinding, LintId } from "../data/thesisSpec.ts";
import type { Bi } from "./bi.ts";

export const ARCHETYPE_LABEL: Record<Archetype, Bi> = {
  compounder: { en: "Steady compounder", fr: "Valeur de fond" },
  cyclical: { en: "Cyclical supplier", fr: "Fournisseur cyclique" },
  priced_for_perfection: { en: "Priced for perfection", fr: "Croissance chère" },
  milestone: { en: "Milestone bet", fr: "Pari sur des étapes" },
  cash_option: { en: "Cash-backed option", fr: "Option adossée à l'encaisse" },
  crypto_network: { en: "Crypto network", fr: "Réseau crypto" },
  index: { en: "Index or ETF", fr: "Indice ou FNB" },
};

export const ARCHETYPE_HINT: Record<Archetype, Bi> = {
  compounder: {
    en: "Profitable and durable, built to hold for years.",
    fr: "Rentable et durable, à garder des années.",
  },
  cyclical: {
    en: "Profitable, but rides an industry's spending cycle.",
    fr: "Rentable, mais suit le cycle de dépenses d'une industrie.",
  },
  priced_for_perfection: {
    en: "A strong business whose price assumes years of flawless growth.",
    fr: "Une bonne entreprise dont le prix suppose des années de croissance sans faute.",
  },
  milestone: {
    en: "Worth depends on hitting dated milestones, not on earnings yet.",
    fr: "Sa valeur dépend d'étapes datées, pas encore des profits.",
  },
  cash_option: {
    en: "Mostly cash on the balance sheet; the business is an option on top.",
    fr: "Surtout de l'encaisse; l'entreprise est une option en plus.",
  },
  crypto_network: {
    en: "No earnings; value comes from how much the network is used.",
    fr: "Pas de profits; la valeur vient de l'usage du réseau.",
  },
  index: {
    en: "A reason for an exposure, not one company.",
    fr: "Une raison d'avoir une exposition, pas une entreprise.",
  },
};

export const CATEGORY_LABEL: Record<DriverCategory, Bi> = {
  growth: { en: "Growth", fr: "Croissance" },
  quality: { en: "Quality", fr: "Qualité" },
  durability: { en: "Durability", fr: "Durabilité" },
  balance_sheet: { en: "Balance sheet", fr: "Bilan" },
  execution: { en: "Execution", fr: "Exécution" },
  external: { en: "Outside forces", fr: "Facteurs externes" },
};

export const OPERATOR_LABEL: Record<TriggerOperator, Bi> = {
  "<": { en: "below", fr: "sous" },
  "<=": { en: "at or below", fr: "égal ou sous" },
  ">": { en: "above", fr: "au-dessus de" },
  ">=": { en: "at or above", fr: "égal ou au-dessus de" },
  "=": { en: "equal to", fr: "égal à" },
};

export const PERSISTENCE_LABEL: Record<TriggerPersistence, Bi> = {
  single_event: { en: "once is enough", fr: "une seule fois suffit" },
  "1_quarter": { en: "for a quarter", fr: "pendant un trimestre" },
  "2_consecutive_quarters": { en: "2 quarters in a row", fr: "2 trimestres de suite" },
  "3_months": { en: "for 3 months", fr: "pendant 3 mois" },
};

export const SOURCE_LABEL: Record<TriggerSource, Bi> = {
  earnings_release: { en: "Results report", fr: "Rapport de résultats" },
  earnings_guidance: { en: "Management's outlook", fr: "Prévisions de la direction" },
  filing: { en: "Official filing", fr: "Document officiel" },
  company_announcement: { en: "Company announcement", fr: "Annonce de l'entreprise" },
  on_chain: { en: "On-chain data", fr: "Données de la chaîne" },
  etf_flows: { en: "ETF flows", fr: "Flux des FNB" },
  news: { en: "News", fr: "Nouvelles" },
};

/** Each finding as one fix-it line. `{n}` is the count it carries. */
const LINT_TEXT: Record<LintId, Bi> = {
  L1: {
    en: "Say what kind of bet this is and its role.",
    fr: "Dites quel genre de pari c'est et son rôle.",
  },
  L2: {
    en: "Write “Why I own it” in 60 to 120 words (it has {n}).",
    fr: "Écrivez « Pourquoi je le détiens » en 60 à 120 mots (il en a {n}).",
  },
  L3: {
    en: "Name 2 to 4 things that must go right (you have {n}).",
    fr: "Nommez 2 à 4 choses qui doivent bien aller (vous en avez {n}).",
  },
  L4: {
    en: "Link each thing that must go right to a deal-breaker or early warning, and each of those to one of them ({n} to link).",
    fr: "Reliez chaque chose qui doit bien aller à une condition ou un signal, et chacun de ceux-ci à l'une d'elles ({n} à relier).",
  },
  L5: {
    en: "Give each deal-breaker and early warning what it measures, a level and a source ({n} missing).",
    fr: "Donnez à chaque condition et signal ce qu'il mesure, un niveau et une source ({n} incomplets).",
  },
  L6: {
    en: "Take out price-based rules ({n}): they belong in Alerts, not in why you own it.",
    fr: "Retirez les règles fondées sur le prix ({n}) : elles vont dans Alertes, pas dans votre raison.",
  },
  L7: {
    en: "Have 1 to 3 deal-breakers and 2 to 5 early warnings.",
    fr: "Prévoyez 1 à 3 conditions de rupture et 2 à 5 signaux précoces.",
  },
  L8: {
    en: "Say how big a drop you'd consider normal.",
    fr: "Dites quelle baisse vous trouveriez normale.",
  },
  L9: {
    en: "Give at least one milestone a date to check it by.",
    fr: "Donnez une date à au moins une étape.",
  },
  L13: {
    en: "Say what you're not betting on.",
    fr: "Dites sur quoi vous ne misez pas.",
  },
  L14: {
    en: "A reached deal-breaker or warning was changed without a reason.",
    fr: "Une condition ou un signal atteint a été changé sans raison.",
  },
  L18: {
    en: "Set the next review, on a day still ahead.",
    fr: "Fixez la prochaine révision, à une date à venir.",
  },
  L19: {
    en: "Put a number beside vague words like “strong” or “slows” ({n}).",
    fr: "Mettez un chiffre à côté des mots vagues comme « fort » ou « ralentit » ({n}).",
  },
};

export function lintText(f: LintFinding, t: (b: Bi) => string): string {
  return t(LINT_TEXT[f.id]).replace("{n}", String(f.count ?? 0));
}

/* Each finding as a few words, for a list row's "Left to finish" line —
   the drawer's checklist keeps the full fix-it sentence. */
const LINT_SHORT: Record<LintId, Bi> = {
  L1: { en: "kind of bet and role", fr: "genre de pari et rôle" },
  L2: { en: "why I own it", fr: "pourquoi je le détiens" },
  L3: { en: "what must go right", fr: "ce qui doit bien aller" },
  L4: { en: "what each check watches", fr: "ce que surveille chaque question" },
  L5: { en: "levels and sources", fr: "niveaux et sources" },
  L6: { en: "price rules to move to Alerts", fr: "règles de prix à déplacer dans Alertes" },
  L7: { en: "deal-breakers and warnings", fr: "conditions et signaux" },
  L8: { en: "a normal drop", fr: "une baisse normale" },
  L9: { en: "a milestone date", fr: "une date d'étape" },
  L13: { en: "what you're not betting on", fr: "ce sur quoi vous ne misez pas" },
  L14: { en: "a reason for a change", fr: "la raison d'un changement" },
  L18: { en: "next review", fr: "prochaine révision" },
  L19: { en: "numbers for vague words", fr: "chiffres pour les mots vagues" },
};

/** "Left to finish: kind of bet and role · a normal drop" */
export function leftToFinish(findings: LintFinding[], t: (b: Bi) => string): string {
  const what = findings.map((f) => t(LINT_SHORT[f.id]));
  return t(THESIS_TEXT.leftToFinish).replace("{what}", what.join(" · "));
}

export const THESIS_TEXT = {
  archetype: { en: "Kind of bet", fr: "Genre de pari" },
  role: { en: "Role", fr: "Rôle" },
  drawdown: { en: "A normal drop", fr: "Une baisse normale" },
  drawdownValue: { en: "{min}–{max}% from a high", fr: "{min} à {max} % depuis un sommet" },
  nextReview: { en: "Next review", fr: "Prochaine révision" },
  reviewEarnings: { en: "Next results report", fr: "Prochain rapport de résultats" },
  reviewDate: { en: "On a date", fr: "À une date" },
  reviewEvent: { en: "An event", fr: "Un événement" },
  /* D29: where a results date came from, when it came from market data. */
  reviewExpected: { en: "expected, from market data", fr: "prévue, selon les données de marché" },
  reviewConfirmed: { en: "from market data", fr: "selon les données de marché" },
  notBettingOn: { en: "Not betting on", fr: "Je ne mise pas sur" },
  drivers: { en: "What must go right", fr: "Ce qui doit bien aller" },
  notReady: { en: "Not ready", fr: "Pas prêt" },
  toFinish: { en: "To finish this check-up", fr: "Pour terminer ce suivi" },
  suggestions: { en: "Worth fixing", fr: "À améliorer" },
  decideBy: {
    en: "Decide by {date}: sell, or rewrite this check-up with a reason.",
    fr: "Décidez d'ici le {date} : vendre, ou réécrire ce suivi avec une raison.",
  },
  /* Follows the "Not ready" chip, so it doesn't repeat it. */
  notReadyLine: {
    en: "{n} items to finish before it can be checked.",
    fr: "{n} éléments à terminer avant de pouvoir le vérifier.",
  },
  notReadyLineOne: {
    en: "1 item to finish before it can be checked.",
    fr: "1 élément à terminer avant de pouvoir le vérifier.",
  },
  /* A required fact left empty, in "Why I own it" (D18). */
  notSet: { en: "Not set", fr: "Non défini" },
  /* The drawer's primary action while Not ready — opens the list. */
  finishItems: { en: "Finish {n} items", fr: "Terminer {n} éléments" },
  finishItemsOne: { en: "Finish 1 item", fr: "Terminer 1 élément" },
  leftToFinish: { en: "Left to finish: {what}", fr: "Reste à terminer : {what}" },
} satisfies Record<string, Bi>;

/* A level's unit: the saved one, else a "%" the check's own condition
   writes after that number ("below 47%") — drafts sometimes leave the
   unit out, and "below 47" alone reads as nothing. */
function levelUnit(c: BusinessCheck): string {
  const u = c.unit?.trim();
  if (u) return u;
  const n = String(c.threshold).replace(/[.*+?^${}()|[\]\\]/g, "\\$&");
  const words = `${c.label ?? ""} ${c.labelFr ?? ""} ${c.question}`;
  return new RegExp(`(^|[^\\d.])${n}\\s?%`).test(words) ? "%" : "";
}

/** "Gross margin below 47% · 2 quarters in a row · Results report" */
export function triggerDetail(c: BusinessCheck, t: (b: Bi) => string) {
  const parts: string[] = [];
  if (c.metric) {
    const unit = levelUnit(c);
    const level =
      c.threshold !== null && c.threshold !== undefined && c.operator
        ? ` ${t(OPERATOR_LABEL[c.operator])} ${c.threshold}${unit === "%" ? "%" : unit ? ` ${unit}` : ""}`
        : "";
    parts.push(`${c.metric}${level}`);
  }
  if (c.persistence && c.persistence !== "single_event")
    parts.push(t(PERSISTENCE_LABEL[c.persistence]));
  if (c.source) parts.push(t(SOURCE_LABEL[c.source]));
  return parts.join(" · ");
}
