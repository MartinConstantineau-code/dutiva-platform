// Expectation-gap research copy for internal idea review cards. These
// words explain dated inputs and assumptions; they never turn the rough
// shadow model into fair value, a target, or proof.

part of '../../invest.dart';

/// What an idea card says about market expectations and evidence inputs.
abstract final class InvestExpectations {
  static const market = Msg('Market expectations', 'Attentes du marché'); // [FR self-authored]
  static const marketHint = Msg(
    'What the price may already assume, from public estimates.',
    'Ce que le cours peut déjà prévoir, selon les estimations publiques.',
  ); // [FR self-authored]
  static const inputsLine = Msg(
    'Forward P/E {pe} · EPS growth {eps} · revenue growth {revenue}',
    'C/B prévisionnel {pe} · croissance du BPA {eps} · croissance du chiffre d’affaires {revenue}',
  ); // [FR self-authored]
  static const revisionLine = Msg(
    'EPS revision over 30 days: {revision}',
    'Révision du BPA sur 30 jours : {revision}',
  ); // [FR self-authored]
  static const gap = Msg('Expectation gap', 'Écart des attentes'); // [FR self-authored]
  static const missing = Msg('Estimates missing', 'Estimations manquantes'); // [FR self-authored]
  static const asOf = Msg('As of {date}', 'En date du {date}'); // [FR self-authored]

  static const implied = Msg(
    'Price-implied requirement',
    'Exigence implicite du cours',
  ); // [FR self-authored]
  static const impliedHint = Msg(
    'A rough translation of price into required cash-flow growth — not fair value or a target.',
    'Une traduction approximative du cours en croissance exigée des flux de trésorerie — ni juste valeur ni cible.',
  ); // [FR self-authored]
  static const requiredGrowth = Msg(
    'Required owner cash-flow growth',
    'Croissance exigée des flux de trésorerie',
  ); // [FR self-authored]
  static const sensitivity = Msg('Sensitivity range', 'Plage de sensibilité'); // [FR self-authored]
  static const horizonYears = Msg('{n} years', '{n} ans'); // [FR self-authored]
  static const assumptions = Msg(
    'Assumptions: {discount} discount · {terminal} terminal growth',
    'Hypothèses : actualisation {discount} · croissance terminale {terminal}',
  ); // [FR self-authored]
  static const shape = Msg('Business shape', 'Type d’entreprise'); // [FR self-authored]
  static const status = Msg('Status', 'Statut'); // [FR self-authored]
  static const confidence = Msg('Confidence', 'Confiance'); // [FR self-authored]

  static const bankImplied = Msg(
    'Bank price-implied requirement',
    'Exigence bancaire implicite du cours',
  ); // [FR self-authored]
  static const bankImpliedHint = Msg(
    'A rough residual-income translation of price into required return on equity — not fair value, a target, or proof.',
    'Une traduction approximative par revenu résiduel du cours en rendement des capitaux propres exigé — ni juste valeur, ni cible, ni preuve.',
  ); // [FR self-authored]
  static const requiredReturnOnEquity = Msg(
    'Required return on equity',
    'Rendement des capitaux propres exigé',
  ); // [FR self-authored]
  static const currentReturnOnEquity = Msg(
    'Current return on equity',
    'Rendement actuel des capitaux propres',
  ); // [FR self-authored]
  static const priceToBook = Msg('Price/book', 'Cours/valeur comptable'); // [FR self-authored]
  static const bookValuePerShare = Msg(
    'Book value per share',
    'Valeur comptable par action',
  ); // [FR self-authored]
  static const bankAssumptions = Msg(
    'Assumptions: {cost} cost of equity · {growth} book compounding',
    'Hypothèses : coût des capitaux propres {cost} · croissance de la valeur comptable {growth}',
  ); // [FR self-authored]
  static const bookValueAsOf = Msg(
    'Book value as of {date}',
    'Valeur comptable en date du {date}',
  ); // [FR self-authored]
  static const insurerImplied = Msg(
    'Insurer price-implied requirement',
    'Exigence implicite du cours pour un assureur',
  ); // [FR self-authored]
  static const insurerImpliedHint = Msg(
    'A rough insurer residual-income translation of price into required return on equity — not proof about underwriting, reserves, investments, or capital.',
    'Une traduction approximative du cours, propre aux assureurs et fondée sur le revenu résiduel, en rendement des capitaux propres exigé — pas une preuve sur la souscription, les réserves, les placements ou le capital.',
  ); // [FR self-authored]
  static const insurerAssumptions = Msg(
    'Assumptions: {cost} cost of equity · {growth} book compounding',
    'Hypothèses : coût des capitaux propres {cost} · croissance de la valeur comptable {growth}',
  ); // [FR self-authored]
  static const statusSupported = Msg('Model supported', 'Modèle adapté'); // [FR self-authored]

  static const reitImplied = Msg(
    'REIT price-implied requirement',
    'Exigence implicite du cours pour une FPI',
  ); // [FR self-authored]
  static const reitImpliedHint = Msg(
    'A rough translation of distribution yield into required perpetual distribution growth — not FFO/AFFO evidence, payout safety, fair value, or a target.',
    'Une traduction approximative du rendement des distributions en croissance perpétuelle exigée — ni données sur les FFO/AFFO, ni sécurité du versement, ni juste valeur, ni cible.',
  ); // [FR self-authored]
  static const requiredDistributionGrowth = Msg(
    'Required distribution growth: {value}',
    'Croissance exigée des distributions : {value}',
  ); // [FR self-authored]
  static const distributionYield = Msg(
    'Distribution yield: {value}',
    'Rendement des distributions : {value}',
  ); // [FR self-authored]
  static const reitAssumptions = Msg(
    'Assumptions: {cost} cost of equity · perpetual constant growth',
    'Hypothèses : coût des capitaux propres {cost} · croissance constante perpétuelle',
  ); // [FR self-authored]

  static const cyclicalImplied = Msg(
    'Cyclical price-implied requirement',
    'Exigence implicite du cours pour une cyclique',
  ); // [FR self-authored]
  static const cyclicalImpliedHint = Msg(
    'A rough translation of market value over normalized multi-year accounting earnings into required perpetual normalized-earnings growth — not cash-flow evidence, proof of a full cycle, fair value, or a target.',
    'Une traduction approximative de la valeur boursière par rapport aux bénéfices comptables normalisés sur plusieurs années en croissance perpétuelle exigée des bénéfices normalisés — ni données sur les flux de trésorerie, ni preuve d’un cycle complet, ni juste valeur, ni cible.',
  ); // [FR self-authored]
  static const requiredNormalizedEarningsGrowth = Msg(
    'Required normalized-earnings growth: {value}',
    'Croissance exigée des bénéfices normalisés : {value}',
  ); // [FR self-authored]
  static const normalizedEarnings = Msg(
    'Normalized earnings: {value}',
    'Bénéfices normalisés : {value}',
  ); // [FR self-authored]
  static const normalizedPriceToEarnings = Msg(
    'Normalized price/earnings ratio: {value}',
    'Ratio cours/bénéfices normalisés : {value}',
  ); // [FR self-authored]
  static const normalizedEarningsYears = Msg(
    'Years of visible earnings: {n}',
    'Années de bénéfices visibles : {n}',
  ); // [FR self-authored]
  static const cyclicalAssumptions = Msg(
    'Assumptions: {cost} cost of equity · perpetual constant growth',
    'Hypothèses : coût des capitaux propres {cost} · croissance constante perpétuelle',
  ); // [FR self-authored]

  static const deepGap = Msg(
    'Deep expectation gap',
    'Écart d’attentes approfondi',
  ); // [FR self-authored]
  static const deepGapHint = Msg(
    'A low-confidence shadow comparison translating revenue growth through explicit margin and cash-conversion scenarios — not proof, a probability, or advice.',
    'Une comparaison exploratoire à confiance faible traduisant la croissance du chiffre d’affaires au moyen de scénarios explicites de marge et de conversion en trésorerie — ni preuve, ni probabilité, ni conseil.',
  ); // [FR self-authored]
  static const evidenceRange = Msg('Evidence range', 'Plage des données'); // [FR self-authored]
  static const evidenceBase = Msg(
    'Evidence base',
    'Niveau central des données',
  ); // [FR self-authored]
  static const differenceFromRequirement = Msg(
    'Difference from requirement: {delta} percentage points',
    'Écart par rapport à l’exigence : {delta} points de pourcentage',
  ); // [FR self-authored]
  static const uncertaintyMargin = Msg(
    'Uncertainty margin: {margin} percentage points',
    'Marge d’incertitude : {margin} points de pourcentage',
  ); // [FR self-authored]
  static const revenueGrowthInputs = Msg(
    'Revenue-growth inputs: {n}',
    'Données de croissance du chiffre d’affaires : {n}',
  ); // [FR self-authored]
  static const nextYearConsensusRevenueInput = Msg(
    'Next-year consensus revenue growth: {value}',
    'Croissance du chiffre d’affaires attendue l’an prochain : {value}',
  ); // [FR self-authored]
  static const trailingRevenueInput = Msg(
    'Twelve-month revenue growth: {value}',
    'Croissance du chiffre d’affaires sur douze mois : {value}',
  ); // [FR self-authored]
  static const latestAnnualRevenueInput = Msg(
    'Latest annual revenue growth: {value}',
    'Croissance du chiffre d’affaires de la dernière année : {value}',
  ); // [FR self-authored]
  static const conversionInputValues = Msg(
    'Cash-economics inputs: free-cash-flow margin {fcf} · operating margin {operating} · cash conversion {conversion}',
    'Données d’économie de trésorerie : marge de flux de trésorerie disponibles {fcf} · marge d’exploitation {operating} · conversion en trésorerie {conversion}',
  ); // [FR self-authored]
  static const conversionScenarioValues = Msg(
    'Cautious five-year compression: margin down {margin} · cash conversion down {conversion}',
    'Compression prudente sur cinq ans : marge en baisse de {margin} · conversion en trésorerie en baisse de {conversion}',
  ); // [FR self-authored]
  static const deepConversionAssumptions = Msg(
    'Assumptions: base margins and cash conversion stay stable; the cautious case compresses them over five years; one-year evidence is repeated for five years; uncertainty is at least ±5 percentage points.',
    'Hypothèses : les marges et la conversion en trésorerie de base restent stables; le cas prudent les comprime sur cinq ans; les données d’un an sont répétées pendant cinq ans; l’incertitude est d’au moins ±5 points de pourcentage.',
  ); // [FR self-authored]
  static const statusAssessed = Msg('Assessed', 'Évalué'); // [FR self-authored]
  static const statusInsufficientEvidence = Msg(
    'Insufficient evidence',
    'Données insuffisantes',
  ); // [FR self-authored]

  static const evidenceInputs = Msg('Evidence inputs', 'Données probantes'); // [FR self-authored]
  static const evidenceHint = Msg(
    'Dated facts only — signs do not prove required cash-flow growth or a complete gap.',
    'Faits datés seulement — les signes ne prouvent ni la croissance des flux de trésorerie exigée ni un écart complet.',
  ); // [FR self-authored]
  static const atomHorizonOne = Msg('{n} year', '{n} an'); // [FR self-authored]
  static const atomHorizonMany = Msg('{n} years', '{n} ans'); // [FR self-authored]

  static const gapFavorable = Msg('Evidence ahead', 'Données en avance'); // [FR self-authored]
  static const gapFragile = Msg('Expectations stretched', 'Attentes tendues'); // [FR self-authored]
  static const gapBalanced = Msg('Roughly balanced', 'À peu près équilibré'); // [FR self-authored]
  static const gapUnknown = Msg('Unknown', 'Inconnu'); // [FR self-authored]

  static const confidenceLow = Msg('Low', 'Faible'); // [FR self-authored]
  static const confidenceMedium = Msg('Medium', 'Moyenne'); // [FR self-authored]
  static const confidenceHigh = Msg('High', 'Élevée'); // [FR self-authored]

  static const shapeOperating = Msg(
    'Operating company',
    'Entreprise exploitante',
  ); // [FR self-authored]
  static const shapeBank = Msg('Bank', 'Banque'); // [FR self-authored]
  static const shapeInsurer = Msg('Insurer', 'Assureur'); // [FR self-authored]
  static const shapeFinancial = Msg(
    'Financial services',
    'Services financiers',
  ); // [FR self-authored]
  static const shapeReit = Msg('REIT', 'FPI'); // [FR self-authored]
  static const shapeAssetOwner = Msg('Asset owner', 'Propriétaire d’actifs'); // [FR self-authored]
  static const shapeCyclical = Msg('Deep cyclical', 'Cyclique profonde'); // [FR self-authored]
  static const shapeBiotech = Msg(
    'Milestone biotech',
    'Biotechnologie par jalons',
  ); // [FR self-authored]
  static const shapeEtf = Msg('ETF or index', 'FNB ou indice'); // [FR self-authored]
  static const shapeUnknown = Msg('Unknown shape', 'Type inconnu'); // [FR self-authored]

  static const statusCashGenerative = Msg(
    'Cash generative',
    'Génératrice de trésorerie',
  ); // [FR self-authored]
  static const statusUnsupported = Msg(
    'Model unsupported',
    'Modèle non adapté',
  ); // [FR self-authored]
  static const statusUnknown = Msg('Unknown', 'Inconnu'); // [FR self-authored]

  static const metricRevenueGrowth = Msg(
    'Revenue growth',
    'Croissance du chiffre d’affaires',
  ); // [FR self-authored]
  static const metricEpsGrowth = Msg('EPS growth', 'Croissance du BPA'); // [FR self-authored]
  static const metricMargin = Msg('Margin', 'Marge'); // [FR self-authored]
  static const metricCashConversion = Msg(
    'Cash conversion',
    'Conversion en trésorerie',
  ); // [FR self-authored]
  static const metricOwnerCashFlowGrowth = Msg(
    'Owner cash-flow growth',
    'Croissance des flux de trésorerie',
  ); // [FR self-authored]

  static const kindConsensus = Msg('Consensus', 'Consensus'); // [FR self-authored]
  static const kindRevision = Msg(
    'Estimate revision',
    'Révision des estimations',
  ); // [FR self-authored]
  static const kindHistory = Msg('Realized history', 'Historique réalisé'); // [FR self-authored]
  static const kindGuidance = Msg(
    'Company guidance',
    'Prévisions de la société',
  ); // [FR self-authored]
  static const kindRisk = Msg('Risk context', 'Contexte de risque'); // [FR self-authored]
  static const kindGuidanceConsensus = Msg(
    'Guidance vs consensus',
    'Prévisions contre consensus',
  ); // [FR self-authored]

  static const directionSupports = Msg('Positive sign', 'Signe positif'); // [FR self-authored]
  static const directionContradicts = Msg('Negative sign', 'Signe négatif'); // [FR self-authored]
  static const directionNeutral = Msg('Neutral sign', 'Signe neutre'); // [FR self-authored]
}

Msg investExpectationGapLabel(String code) => switch (code) {
  'favorable' => InvestExpectations.gapFavorable,
  'fragile' => InvestExpectations.gapFragile,
  'balanced' => InvestExpectations.gapBalanced,
  _ => InvestExpectations.gapUnknown,
};

Msg investEvidenceConfidenceLabel(String code) => switch (code) {
  'high' => InvestExpectations.confidenceHigh,
  'medium' => InvestExpectations.confidenceMedium,
  _ => InvestExpectations.confidenceLow,
};

Msg investBusinessShapeLabel(String code) => switch (code) {
  'operating_company' => InvestExpectations.shapeOperating,
  'bank' => InvestExpectations.shapeBank,
  'insurer' => InvestExpectations.shapeInsurer,
  'financial_services' => InvestExpectations.shapeFinancial,
  'reit' => InvestExpectations.shapeReit,
  'asset_owner' => InvestExpectations.shapeAssetOwner,
  'deep_cyclical' => InvestExpectations.shapeCyclical,
  'milestone_biotech' => InvestExpectations.shapeBiotech,
  'etf_index' => InvestExpectations.shapeEtf,
  _ => InvestExpectations.shapeUnknown,
};

Msg investImpliedStatusLabel(String code) => switch (code) {
  'cash_generative' => InvestExpectations.statusCashGenerative,
  'unsupported' => InvestExpectations.statusUnsupported,
  _ => InvestExpectations.statusUnknown,
};

Msg investBankImpliedStatusLabel(String code) => switch (code) {
  'supported' => InvestExpectations.statusSupported,
  'unsupported' => InvestExpectations.statusUnsupported,
  _ => InvestExpectations.statusUnknown,
};

Msg investDeepGapStatusLabel(String code) => switch (code) {
  'assessed' => InvestExpectations.statusAssessed,
  'insufficient_evidence' => InvestExpectations.statusInsufficientEvidence,
  'unsupported' => InvestExpectations.statusUnsupported,
  _ => InvestExpectations.statusUnknown,
};

Msg investInsurerImpliedStatusLabel(String code) => switch (code) {
  'supported' => InvestExpectations.statusSupported,
  'unsupported' => InvestExpectations.statusUnsupported,
  _ => InvestExpectations.statusUnknown,
};

Msg investReitImpliedStatusLabel(String code) => switch (code) {
  'supported' => InvestExpectations.statusSupported,
  'unsupported' => InvestExpectations.statusUnsupported,
  _ => InvestExpectations.statusUnknown,
};

Msg investCyclicalImpliedStatusLabel(String code) => switch (code) {
  'supported' => InvestExpectations.statusSupported,
  'unsupported' => InvestExpectations.statusUnsupported,
  _ => InvestExpectations.statusUnknown,
};

Msg investEvidenceMetricLabel(String code) => switch (code) {
  'revenue_growth' => InvestExpectations.metricRevenueGrowth,
  'eps_growth' => InvestExpectations.metricEpsGrowth,
  'margin' => InvestExpectations.metricMargin,
  'cash_conversion' => InvestExpectations.metricCashConversion,
  'owner_cash_flow_growth' => InvestExpectations.metricOwnerCashFlowGrowth,
  _ => InvestExpectations.gapUnknown,
};

Msg investEvidenceKindLabel(String code) => switch (code) {
  'consensus' => InvestExpectations.kindConsensus,
  'revision' => InvestExpectations.kindRevision,
  'history' => InvestExpectations.kindHistory,
  'guidance' => InvestExpectations.kindGuidance,
  'guidance_vs_consensus' => InvestExpectations.kindGuidanceConsensus,
  'risk' => InvestExpectations.kindRisk,
  _ => InvestExpectations.gapUnknown,
};

Msg investEvidenceDirectionLabel(String code) => switch (code) {
  'supports' => InvestExpectations.directionSupports,
  'contradicts' => InvestExpectations.directionContradicts,
  _ => InvestExpectations.directionNeutral,
};
