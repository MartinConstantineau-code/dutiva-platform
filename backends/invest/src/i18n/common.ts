import { defineMessages, type Bi } from "./bi.ts";
import type { AssetClass, RuleMetric, ThesisIntent } from "../data/types.ts";

/** Asset-class picker labels — shared by the manage forms, watchlist,
    positions table, and the thesis form. */
export const ASSET_CLASS_LABEL: Record<AssetClass, Bi> = {
  equity: { en: "Equity", fr: "Action" },
  etf: { en: "ETF", fr: "FNB" },
  crypto: { en: "Crypto", fr: "Crypto" },
  bond: { en: "Bond", fr: "Obligation" },
  cash: { en: "Cash", fr: "Espèces" },
  other: { en: "Other", fr: "Autre" },
};

export const ASSET_CLASSES = Object.keys(ASSET_CLASS_LABEL) as AssetClass[];

/** Thesis intent — why the position earns its place. */
export const INTENT_LABEL: Record<ThesisIntent, Bi> = {
  core: { en: "Core", fr: "Base" },
  growth: { en: "Growth", fr: "Croissance" },
  income: { en: "Income", fr: "Revenu" },
  speculative: { en: "Speculative", fr: "Spéculative" },
  hedge: { en: "Hedge", fr: "Couverture" },
};

/** Everything that renders inside a StatusChip — order/goal/thesis/signal
    statuses, signal kinds, ledger kinds, and a few ad-hoc states. Keys stay
    the raw enum; only the displayed word is localized.

    Everything the daily check scores shares ONE scale (docs/EXPERIENCE.md
    D4): On track · Needs a look · Off track · Not checked yet — the words
    describe the check, never whether an investment is good. */
export const STATUS_LABEL: Record<string, Bi> = {
  healthy: { en: "On track", fr: "En bonne voie" },
  on_track: { en: "On track", fr: "En bonne voie" },
  achieved: { en: "Reached", fr: "Atteint" },
  executed: { en: "Done", fr: "Faite" },
  accepted: { en: "Accepted", fr: "Acceptée" },
  tailwind: { en: "Tailwind", fr: "Vent favorable" },
  deposit: { en: "Deposit", fr: "Dépôt" },
  dividend: { en: "Dividend", fr: "Dividende" },
  drifting: { en: "Needs a look", fr: "À revoir" },
  behind: { en: "Needs a look", fr: "À revoir" },
  expired: { en: "Expired", fr: "Expiré" },
  stale: { en: "Stale", fr: "Périmé" },
  broken: { en: "Off track", fr: "Hors de cible" },
  missed: { en: "Off track", fr: "Hors de cible" },
  withdrawal: { en: "Withdrawal", fr: "Retrait" },
  failed: { en: "Failed", fr: "Échoué" },
  headwind: { en: "Headwind", fr: "Vent contraire" },
  queued: { en: "Approved", fr: "Approuvée" },
  acknowledged: { en: "Acknowledged", fr: "Pris en compte" },
  monitor: { en: "Monitor", fr: "Surveiller" },
  draft: { en: "To review", fr: "À revoir" },
  new: { en: "New", fr: "Nouveau" },
  pending: { en: "Pending", fr: "En attente" },
  /* Rendered instead of a status the daily check hasn't written yet —
     lastEvaluatedAt null means it has never been scored. */
  unscanned: { en: "Not checked yet", fr: "Pas encore vérifié" },
  /* A check-up failing an error-level rule (D17): reads on the
     not-checked bucket, named for what it is. */
  not_ready: { en: "Not ready", fr: "Pas prêt" },
  /* Questions only, none answered yet: the holder moves it, not the check. */
  awaiting: { en: "Waiting for your answers", fr: "En attente de vos réponses" },
  /* A Charter not signed yet (D33). */
  unsigned: { en: "Draft", fr: "Brouillon" },
  live: { en: "Live", fr: "Actif" },
  cancelled: { en: "Cancelled", fr: "Annulé" },
  dismissed: { en: "Dismissed", fr: "Rejetée" },
  archived: { en: "Archived", fr: "Archivé" },
  active: { en: "Active", fr: "Actif" },
  paper: { en: "Paper", fr: "Papier" },
  external: { en: "External", fr: "Externe" },
  ok: { en: "OK", fr: "OK" },
  partial: { en: "Partial", fr: "Partiel" },
  /* Signal kinds — chip says what the item IS. */
  screen: { en: "Screen", fr: "Filtrage" },
  insight: { en: "Insight", fr: "Observation" },
  alert: { en: "Alert", fr: "Alerte" },
  thesis: { en: "Reason", fr: "Raison" },
  goal: { en: "Goal", fr: "Objectif" },
  scan: { en: "Topic", fr: "Sujet" },
};

/** Unknown stored enums render as themselves rather than crashing t(). */
export const statusLabel = (k: string): Bi => STATUS_LABEL[k] ?? { en: k, fr: k };
export const classLabel = (c: string): Bi => ASSET_CLASS_LABEL[c as AssetClass] ?? { en: c, fr: c };

/** Chrome, nav, gates and legal — the shared message catalogue. */
export const common = defineMessages({
  appName: { en: "Dutiva Invest", fr: "Dutiva Placements" },
  // The five destinations and their tabs (docs/EXPERIENCE.md D3, §4).
  brief: { en: "Today", fr: "Aujourd'hui" },
  book: { en: "Portfolio", fr: "Portefeuille" },
  intelligence: { en: "Check-ups", fr: "Suivi" },
  tally: { en: "Tally", fr: "Tally" },
  strategies: { en: "Alerts", fr: "Alertes" },
  tabHoldings: { en: "Holdings", fr: "Placements" },
  tabGoals: { en: "Goals", fr: "Objectifs" },
  tabTopics: { en: "Topics", fr: "Sujets" },
  orders: { en: "Trades", fr: "Opérations" },
  overview: { en: "Overview", fr: "Aperçu" },
  mainNav: { en: "Main", fr: "Principal" },
  skipToMain: { en: "Skip to the page", fr: "Aller au contenu de la page" },
  you: { en: "You", fr: "Vous" },
  terms: { en: "Terms", fr: "Conditions" },
  privacy: { en: "Privacy", fr: "Confidentialité" },
  risk: { en: "Risk", fr: "Risques" },
  support: { en: "Support", fr: "Aide" },
  signOut: { en: "Sign out", fr: "Se déconnecter" },
  dark: { en: "Dark", fr: "Sombre" },
  light: { en: "Light", fr: "Clair" },
  tagline: {
    en: "Your portfolio in one place, checked every day, with Tally to help.",
    fr: "Votre portefeuille au même endroit, vérifié chaque jour, avec Tally pour vous aider.",
  },
  signInTitle: { en: "Sign in", fr: "Connexion" },
  signInBody: {
    en: "Enter your email to receive a sign-in code. Access is invite-only.",
    fr: "Entrez votre courriel pour recevoir un code. L'accès est sur invitation seulement.",
  },
  email: { en: "Email", fr: "Courriel" },
  sendCode: { en: "Send code", fr: "Envoyer le code" },
  code: { en: "Code", fr: "Code" },
  verify: { en: "Verify", fr: "Vérifier" },
  codeSentTo: { en: "Code sent to {email}.", fr: "Code envoyé à {email}." },
  changeEmail: { en: "Use a different email", fr: "Utiliser un autre courriel" },
  resendCode: { en: "Send a new code", fr: "Envoyer un nouveau code" },
  codeResent: { en: "A new code is on its way.", fr: "Un nouveau code est en route." },
  accessRequired: { en: "Access required", fr: "Accès requis" },
  accessRequiredBody: {
    en: "This app is invite-only. Your account has no access grant yet — ask the owner to add one.",
    fr: "Cette application est sur invitation seulement. Votre compte n'a pas encore d'accès — demandez au propriétaire de l'ajouter.",
  },
  accessCheckFailed: { en: "Access check failed", fr: "La vérification d'accès a échoué" },
  accessCheckFailedBody: {
    en: "The access grant couldn't be read — check the connection and try again.",
    fr: "L'accès n'a pas pu être vérifié — vérifiez la connexion et réessayez.",
  },
  retry: { en: "Retry", fr: "Réessayer" },
  askForInvite: { en: "No invite yet? Ask for one", fr: "Pas d'invitation ? Demandez-en une" },
  disclaimer: {
    en: "Informational and educational tooling — not investment advice. Dutiva is not a registered dealer or adviser.",
    fr: "Outil d'information et d'éducation — ce n'est pas un conseil en placement. Dutiva n'est pas un courtier ni un conseiller inscrit.",
  },
  loading: { en: "Loading", fr: "Chargement" },
  back: { en: "Back", fr: "Retour" },
  notFoundTitle: { en: "Page not found", fr: "Page introuvable" },
  notFoundBody: {
    en: "Nothing lives at this address. It may have moved, or the link is mistyped.",
    fr: "Rien ne se trouve à cette adresse. La page a peut-être été déplacée, ou le lien est mal saisi.",
  },
  goHome: { en: "Go to Today", fr: "Aller à Aujourd'hui" },
  cancel: { en: "Cancel", fr: "Annuler" },
  // Shared feedback (components/feedback.tsx, EXPERIENCE.md D7).
  undo: { en: "Undo", fr: "Annuler" },
  dismissNotice: { en: "Close this notice", fr: "Fermer cet avis" },
  removed: { en: "Removed: {name}", fr: "Retiré : {name}" },
  executeTitle: {
    en: "Record this trade as done?",
    fr: "Enregistrer cette opération comme faite ?",
  },
  executeBody: {
    en: "{side} {qty} {symbol} at {price}. Your cash and holdings will update. This can't be undone.",
    fr: "{side} {qty} {symbol} à {price}. Vos liquidités et vos placements seront mis à jour. Impossible d'annuler.",
  },
  executeConfirm: { en: "Record as done", fr: "Enregistrer comme faite" },
  priceNotSet: { en: "the price you enter", fr: "le prix indiqué" },

  /* Shared building blocks (components/blocks.tsx, DetailDrawer,
     SentenceRule, GuidedFlow — docs/EXPERIENCE.md §2). */
  groupNeedsLook: { en: "Needs a look", fr: "À revoir" },
  groupNotChecked: { en: "Not checked yet", fr: "Pas encore vérifié" },
  groupAwaiting: { en: "Waiting for your answers", fr: "En attente de vos réponses" },
  groupToFinish: { en: "To finish", fr: "À terminer" },
  groupOnTrack: { en: "On track", fr: "En bonne voie" },
  showOther: { en: "Show the other one", fr: "Afficher l'autre" },
  showOthers: { en: "Show the other {n}", fr: "Afficher les {n} autres" },
  showFewer: { en: "Show fewer", fr: "Afficher moins" },
  /* ValueTrend (D20, D21): the value over its daily checks. */
  trendAria: {
    en: "Portfolio value over the last {n} daily checks, from {from} to {to}",
    fr: "Valeur du portefeuille sur les {n} dernières vérifications, de {from} à {to}",
  },
  trendRange: { en: "Low {low} · high {high}", fr: "Bas {low} · haut {high}" },
  verdictOk: {
    en: "None of your deal-breakers or early warnings has been reached.",
    fr: "Aucune de vos conditions de rupture ni de vos signaux précoces n'a été atteinte.",
  },
  verdictAwaiting: {
    en: "Answer its questions to get a first status — the daily check can't answer them for you.",
    fr: "Répondez à ses questions pour obtenir un premier statut — la vérification quotidienne ne peut pas y répondre à votre place.",
  },
  verdictNotChecked: {
    en: "The daily check hasn't looked at this yet.",
    fr: "La vérification quotidienne ne l'a pas encore examiné.",
  },
  close: { en: "Close", fr: "Fermer" },
  more: { en: "More", fr: "Plus" },
  next: { en: "Next", fr: "Suivant" },
  stepOf: { en: "Step {n} of {total}", fr: "Étape {n} sur {total}" },
  askTally: { en: "Ask Tally about this", fr: "Demander à Tally" },
  askTallyInstead: { en: "Ask Tally instead", fr: "Demander plutôt à Tally" },
  ruleBreak: { en: "Reconsider if", fr: "Revoir si" },
  ruleDrift: { en: "Warn me early if", fr: "M'avertir tôt si" },
  ruleAlert: { en: "Tell me when", fr: "Prévenez-moi quand" },
  ruleBelow: { en: "falls below", fr: "passe sous" },
  ruleAbove: { en: "goes above", fr: "dépasse" },
  ruleMeasure: { en: "What to watch", fr: "Ce qu'on surveille" },
  ruleDirection: { en: "Direction", fr: "Sens" },
  ruleLevel: { en: "Level", fr: "Niveau" },
  ruleToday: { en: "Today it's {x}.", fr: "Aujourd'hui : {x}." },
  ruleNotTrue: { en: "Not true today.", fr: "Pas vrai aujourd'hui." },
  ruleAlreadyTrue: {
    en: "This is already true today, so it would go off right away. Choose a different level.",
    fr: "C'est déjà vrai aujourd'hui : l'alerte se déclencherait tout de suite. Choisissez un autre niveau.",
  },
  ruleNoToday: {
    en: "Today's number isn't known yet.",
    fr: "Le chiffre d'aujourd'hui n'est pas encore connu.",
  },
  language: { en: "Language", fr: "Langue" },
  themeToggle: { en: "Toggle theme", fr: "Changer de thème" },
  toLight: { en: "Switch to light theme", fr: "Passer au thème clair" },
  toDark: { en: "Switch to dark theme", fr: "Passer au thème sombre" },
  pendingReviews: { en: "need you", fr: "vous attendent" },
  /* The bell (D31): everything waiting except the questions. */
  notifications: { en: "Notifications", fr: "Notifications" },
  noticesOne: { en: "{n} waiting", fr: "{n} en attente" },
  notices: { en: "{n} waiting", fr: "{n} en attente" },
  noticeOff: { en: "Off track", fr: "Hors de cible" },
  noticeLook: { en: "Needs a look", fr: "À regarder" },
  noticeWaiting: { en: "Waiting for your OK", fr: "En attente de votre accord" },
  noticesNoneTitle: { en: "You're all caught up", fr: "Tout est à jour" },
  noticesNoneBody: {
    en: "An alert, a holding far from its size, a trade or a suggestion from Tally shows up here. Questions wait on Today.",
    fr: "Une alerte, un placement loin de sa taille, une opération ou une suggestion de Tally s'affiche ici. Les questions attendent dans Aujourd'hui.",
  },
  questionsBadgeOne: { en: "{n} question waiting", fr: "{n} question en attente" },
  questionsBadge: { en: "{n} questions waiting", fr: "{n} questions en attente" },
  updateReady: { en: "New version — reload", fr: "Nouvelle version — recharger" },
  remove: { en: "remove", fr: "retirer" },
  delete: { en: "Remove", fr: "Retirer" },

  /* Market headlines — shared by every surface that renders the feed.
     Kind badges say what the story IS, not whether it matters. */
  newsKindEvent: { en: "Event", fr: "Événement" },
  newsKindView: { en: "Analysis", fr: "Analyse" },
  newsKindMove: { en: "Price move", fr: "Mouvement de cours" },
  newsKindFiling: { en: "Filing", fr: "Dépôt" },
  newsToday: { en: "Today", fr: "Aujourd'hui" },
  newsYesterday: { en: "Yesterday", fr: "Hier" },
  newsUndated: { en: "Undated", fr: "Non datées" },
  newsMoreOne: { en: "{n} more headline — show", fr: "{n} autre manchette — afficher" },
  newsMore: { en: "{n} more headlines — show", fr: "{n} autres manchettes — afficher" },
  newsLess: { en: "Show fewer headlines", fr: "Réduire les manchettes" },
  newsMute: { en: "Hide {source} headlines", fr: "Masquer les manchettes de {source}" },
  /* The per-story "⋯" menu and its note (D18). */
  newsRowMore: { en: "More for this story", fr: "Plus pour cette manchette" },
  newsHidNote: {
    en: "{source} headlines are hidden.",
    fr: "Les manchettes de {source} sont masquées.",
  },
  newsNoBusiness: {
    en: "No stories about the business right now.",
    fr: "Aucune manchette sur l'entreprise pour l'instant.",
  },
  newsPriceMoves: { en: "Price moves", fr: "Mouvements de cours" },
  newsPriceMovesNote: {
    en: "Stories mostly about the price. Your check-up watches the business.",
    fr: "Des manchettes surtout sur le cours. Votre suivi surveille l'entreprise.",
  },
  newsPriceShowOne: { en: "Show 1 price story", fr: "Afficher 1 manchette sur le cours" },
  newsPriceShow: { en: "Show {n} price stories", fr: "Afficher {n} manchettes sur le cours" },
  newsMuted: { en: "Muted:", fr: "Masquées :" },
  newsManageMutes: { en: "Manage on You", fr: "Gérer dans Vous" },
  newsPaywalledHiddenOne: {
    en: "{n} subscription-only headline hidden — show",
    fr: "{n} manchette de source payante masquée — afficher",
  },
  newsPaywalledHidden: {
    en: "{n} subscription-only headlines hidden — show",
    fr: "{n} manchettes de sources payantes masquées — afficher",
  },
  newsPaywalledShown: {
    en: "Subscription-only sources shown — hide",
    fr: "Sources payantes affichées — masquer",
  },
  newsPaywalledSources: {
    en: "Subscription-only sources: {sources}",
    fr: "Sources payantes : {sources}",
  },
  newsViaTheme: { en: "via {theme}", fr: "via {theme}" },
  newsThirdParty: {
    en: "Headlines from other sites, word for word. Dutiva doesn't choose them.",
    fr: "Manchettes d'autres sites, telles quelles. Dutiva ne les choisit pas.",
  },
});

/** What a rule watches, as the blank in a SentenceRule ("Reconsider if
    ___ falls below …"). Keys are the stored RuleMetric values. */
export const RULE_SUBJECT: Record<RuleMetric, Bi> = {
  price: { en: "the price", fr: "le cours" },
  day_change_pct: { en: "today's change", fr: "la variation du jour" },
  vs_ma50: {
    en: "the price compared with its 50-day average",
    fr: "le cours par rapport à sa moyenne sur 50 jours",
  },
  value_floor: { en: "what I hold is worth", fr: "la valeur de ce que je détiens" },
  weight_pct: { en: "its share of my portfolio", fr: "sa part de mon portefeuille" },
  unrealized_gain_pct: {
    en: "my gain or loss since I bought",
    fr: "mon gain ou ma perte depuis l'achat",
  },
  cash_above: { en: "my cash", fr: "mes liquidités" },
};
