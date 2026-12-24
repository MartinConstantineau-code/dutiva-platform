// Calls on the holder's own book (dutiva-platform ADR-0036). Every string
// here is self-authored for the native app in both languages.

part of '../../invest.dart';

/// What the calls surface says. Calls are internal-tier only and always
/// the server's: these words introduce them, never invent one.
abstract final class InvestCallCopy {
  static const title = Msg('Calls', 'Positions à prendre'); // [FR self-authored]
  static const thisWeek = Msg(
    'This week’s calls',
    'Les appels de la semaine',
  ); // [FR self-authored]
  static const trackRecord = Msg('Track record', 'Bilan'); // [FR self-authored]
  static const openTrackRecord = Msg('See the track record', 'Voir le bilan'); // [FR self-authored]
  static const none = Msg('No calls yet', 'Aucun appel pour l’instant'); // [FR self-authored]
  static const noneBody = Msg(
    'When the daily check has enough of your plan, its calls appear here.',
    'Quand la vérification quotidienne connaît assez votre plan, ses appels apparaissent ici.',
  ); // [FR self-authored]
  static const serverLine = Msg(
    'For your own book, from your own plan. Invest suggests; you decide.',
    'Pour votre propre portefeuille, selon votre propre plan. Invest propose; vous décidez.',
  ); // [FR self-authored]
  static const defaults = Msg(
    'Default plan rules were used because no Charter is signed.',
    'Les règles par défaut ont été utilisées parce qu’aucune charte n’est signée.',
  ); // [FR self-authored]
  static const missing = Msg('Missing: {items}', 'Manquant : {items}'); // [FR self-authored]
  static const missingPrice = Msg('Price', 'Cours'); // [FR self-authored]
  static const missingFx = Msg('Exchange rate', 'Taux de change'); // [FR self-authored]
  static const missingMa50 = Msg('50-day average', 'Moyenne sur 50 jours'); // [FR self-authored]
  static const missingMa200 = Msg('200-day average', 'Moyenne sur 200 jours'); // [FR self-authored]
  static const missingEstimates = Msg(
    'Public estimates',
    'Estimations publiques',
  ); // [FR self-authored]
  static const missingUnknown = Msg(
    'Some market data',
    'Certaines données de marché',
  ); // [FR self-authored]

  static const stanceBuy = Msg('Buy', 'Acheter'); // [FR self-authored]
  static const stanceAdd = Msg('Add', 'Ajouter'); // [FR self-authored]
  static const stanceHold = Msg('Hold', 'Conserver'); // [FR self-authored]
  static const stanceWait = Msg('Wait', 'Attendre'); // [FR self-authored]
  static const stanceTrim = Msg('Trim', 'Réduire'); // [FR self-authored]
  static const stanceExit = Msg('Exit', 'Sortir'); // [FR self-authored]

  static const entry = Msg('Entry plan', 'Plan d’entrée'); // [FR self-authored]
  static const exitPlan = Msg('Exit plan', 'Plan de sortie'); // [FR self-authored]
  static const size = Msg('Size', 'Taille'); // [FR self-authored]
  static const account = Msg('Account', 'Compte'); // [FR self-authored]
  static const reasons = Msg('Why', 'Pourquoi'); // [FR self-authored]
  static const trancheOpen = Msg('open', 'ouverte'); // [FR self-authored]
  static const trancheWaiting = Msg('waiting', 'en attente'); // [FR self-authored]
  static const trancheLine = Msg(
    'Tranche {n}: {qty} at {level} · {state}',
    'Tranche {n} : {qty} à {level} · {state}',
  ); // [FR self-authored]
  static const trailingLine = Msg(
    'Trailing line {price}',
    'Ligne de suivi {price}',
  ); // [FR self-authored]
  static const trimLine = Msg(
    'Trim above {above}, back to {to}',
    'Réduire au-dessus de {above}, jusqu’à {to}',
  ); // [FR self-authored]
  static const reviewDate = Msg('Review {date}', 'Révision {date}'); // [FR self-authored]
  static const taxEstimate = Msg(
    'Estimated capital gain/loss: {amount}',
    'Gain ou perte en capital estimé : {amount}',
  ); // [FR self-authored]
  static const superficialLossWindow = Msg(
    'Superficial-loss window: {start} to {end}',
    'Période de perte apparente : du {start} au {end}',
  ); // [FR self-authored]
  static const budget = Msg('Up to {amount}', 'Jusqu’à {amount}'); // [FR self-authored]
  static const sellQty = Msg('Sell {qty}', 'Vendre {qty}'); // [FR self-authored]
  static const conversion = Msg(
    'Currency conversion needed first',
    'Conversion de devise nécessaire d’abord',
  ); // [FR self-authored]
  static const notOrderable = Msg(
    'Tracked only — no order can be drafted there',
    'Suivi seulement — aucune opération ne peut y être rédigée',
  ); // [FR self-authored]
  static const benchmark = Msg(
    'Benchmark {symbol}',
    'Indice de référence {symbol}',
  ); // [FR self-authored]

  static const horizon = Msg('{n} months', '{n} mois'); // [FR self-authored]
  static const scoreLine = Msg(
    '{symbol}: {symbolReturn} · benchmark {benchmarkReturn} · versus doing nothing {excess}',
    '{symbol} : {symbolReturn} · indice {benchmarkReturn} · par rapport à ne rien faire {excess}',
  ); // [FR self-authored]
  static const totals = Msg('Totals', 'Totaux'); // [FR self-authored]
  static const byStance = Msg('By stance', 'Par position'); // [FR self-authored]
  static const byRule = Msg('By rule', 'Par règle'); // [FR self-authored]
  static const totalLineOne = Msg(
    '{name}: {count} measured, {excess} on average against doing nothing',
    '{name} : {count} mesuré, {excess} en moyenne par rapport à l’inaction',
  ); // [FR self-authored]
  static const totalLine = Msg(
    '{name}: {count} measured, {excess} on average against doing nothing',
    '{name} : {count} mesurés, {excess} en moyenne par rapport à l’inaction',
  ); // [FR self-authored]
  static const noScore = Msg('Not measured yet', 'Pas encore mesuré'); // [FR self-authored]

  static const reasonNoThesis = Msg('No thesis yet', 'Pas encore de thèse'); // [FR self-authored]
  static const reasonThesisUnchecked = Msg(
    'The thesis is not checked',
    'La thèse n’est pas vérifiée',
  ); // [FR self-authored]
  static const reasonThesisDrifting = Msg(
    'The thesis is drifting',
    'La thèse dérive',
  ); // [FR self-authored]
  static const reasonThesisBroken = Msg(
    'The thesis is broken',
    'La thèse est rompue',
  ); // [FR self-authored]
  static const reasonReviewAfterEarnings = Msg(
    'Review it after earnings',
    'La revoir après les résultats',
  ); // [FR self-authored]
  static const reasonEarningsSoon = Msg(
    'Earnings are close',
    'Les résultats approchent',
  ); // [FR self-authored]
  static const reasonPlanWait = Msg(
    'Your behaviour plan says to wait',
    'Votre plan de conduite demande d’attendre',
  ); // [FR self-authored]
  static const reasonAtCostCap = Msg(
    'The cost cap is reached',
    'Le plafond de coût est atteint',
  ); // [FR self-authored]
  static const reasonNoBudget = Msg(
    'No room in the plan or cash available',
    'Aucune marge dans le plan ni liquidités disponibles',
  ); // [FR self-authored]
  static const reasonNoAccount = Msg(
    'No suitable account',
    'Aucun compte approprié',
  ); // [FR self-authored]
  static const reasonMissingData = Msg(
    'Some needed data is missing',
    'Certaines données nécessaires manquent',
  ); // [FR self-authored]
  static const reasonExpectationsStretched = Msg(
    'Market expectations look stretched',
    'Les attentes du marché semblent tendues',
  ); // [FR self-authored]
  static const reasonExpectationsSupportive = Msg(
    'Evidence supports the expectations',
    'Les données soutiennent les attentes',
  ); // [FR self-authored]
  static const reasonUptrend = Msg(
    'The price is in an uptrend',
    'Le cours est en tendance haussière',
  ); // [FR self-authored]
  static const reasonDowntrend = Msg(
    'The price is in a downtrend',
    'Le cours est en tendance baissière',
  ); // [FR self-authored]
  static const reasonStretched = Msg(
    'The price is stretched',
    'Le cours est tendu',
  ); // [FR self-authored]
  static const reasonEntryOpen = Msg(
    'An entry level is open',
    'Un niveau d’entrée est ouvert',
  ); // [FR self-authored]
  static const reasonEntryWaiting = Msg(
    'The entry levels have not been reached',
    'Les niveaux d’entrée n’ont pas été atteints',
  ); // [FR self-authored]
  static const reasonBelowTrailing = Msg(
    'It closed below the trailing line',
    'Il a clôturé sous la ligne de suivi',
  ); // [FR self-authored]
  static const reasonOverCap = Msg(
    'It is over the market cap',
    'Il dépasse le plafond de marché',
  ); // [FR self-authored]
  static const reasonTrimLadder = Msg(
    'It is time to trim part of it',
    'Il est temps d’en réduire une partie',
  ); // [FR self-authored]
  static const reasonTrendBreak = Msg(
    'The trend broke while the thesis drifts',
    'La tendance s’est rompue pendant que la thèse dérive',
  ); // [FR self-authored]
  static const reasonReviewDue = Msg(
    'A review is due',
    'Une révision est due',
  ); // [FR self-authored]
  static const reasonNoCharter = Msg(
    'No Charter is signed',
    'Aucune charte n’est signée',
  ); // [FR self-authored]
  static const reasonUnknown = Msg(
    'The server’s reason is not named yet',
    'La raison du serveur n’est pas encore nommée',
  ); // [FR self-authored]
  static const ideaProveWrong = Msg(
    'What would prove it wrong',
    'Ce qui la réfuterait',
  ); // [FR self-authored]
  static const ideaSources = Msg('Sources', 'Sources'); // [FR self-authored]
  static const askIdeas = Msg(
    'Ask Tally for ideas',
    'Demander des idées à Tally',
  ); // [FR self-authored]
  static const ideasAsked = Msg(
    'Tally is researching. Ideas arrive in the review inbox.',
    'Tally recherche. Les idées arrivent dans la boîte de révision.',
  ); // [FR self-authored]
  static const themes = Msg('Research themes', 'Thèmes de recherche'); // [FR self-authored]
  static const editThemes = Msg('Edit themes', 'Modifier les thèmes'); // [FR self-authored]
  static const themesHelp = Msg(
    'One theme per line. Tally starts from these when it researches ideas.',
    'Un thème par ligne. Tally part de ceux-ci pour rechercher des idées.',
  ); // [FR self-authored]
  static const saveThemes = Msg('Save themes', 'Enregistrer les thèmes'); // [FR self-authored]
  static const cancel = Msg('Cancel', 'Annuler'); // [FR self-authored]
  static const invalidThemes = Msg(
    'Keep one to eight themes, each at least two characters.',
    'Gardez de un à huit thèmes, chacun d’au moins deux caractères.',
  ); // [FR self-authored]

  static const calibrationTitle = Msg(
    'Expectation calibration',
    'Calibrage des attentes',
  ); // [FR self-authored]
  static const calibrationHelp = Msg(
    'Research-only measurement of expectation models. It does not change calls, and low counts are not evidence of benefit.',
    'Mesure réservée à la recherche sur les modèles d’attentes. Elle ne change aucun appel, et de petits échantillons ne prouvent aucun avantage.',
  ); // [FR self-authored]
  static const calibrationNone = Msg(
    'No calibration report has been generated yet.',
    'Aucun rapport de calibrage n’a encore été généré.',
  ); // [FR self-authored]
  static const calibrationUnavailable = Msg(
    'The calibration report could not be read.',
    'Le rapport de calibrage n’a pas pu être lu.',
  ); // [FR self-authored]
  static const calibrationInvalid = Msg(
    'The calibration report was malformed, so it is hidden.',
    'Le rapport de calibrage était mal formé, donc il est masqué.',
  ); // [FR self-authored]
  static const calibrationAsOf = Msg(
    'Data for {date} · generated at {time}',
    'Données au {date} · généré le {time}',
  ); // [FR self-authored]
  static const calibrationSummary = Msg(
    '{snapshots}\u00A0snapshots · {outcomes}\u00A0outcomes · {matched}\u00A0matched · {unmatched}\u00A0unmatched',
    '{snapshots}\u00A0instantanés · {outcomes}\u00A0résultats · {matched}\u00A0rattachés · {unmatched}\u00A0non\u00A0rattachés',
  ); // [FR self-authored]
  static const calibrationCoverage = Msg(
    'Model coverage',
    'Couverture des modèles',
  ); // [FR self-authored]
  static const calibrationCoverageLine = Msg(
    '{model} ({version}): {assessed}/{total}\u00A0assessed\u00A0({coverage})',
    '{model} ({version}) : {assessed}/{total}\u00A0évalués\u00A0({coverage})',
  ); // [FR self-authored]
  static const calibrationOutcomes = Msg(
    'Outcome buckets',
    'Regroupements de résultats',
  ); // [FR self-authored]
  static const calibrationBucketAssessment = Msg(
    '{gap} · {confidence} · {horizon}',
    '{gap} · {confidence} · {horizon}',
  ); // [FR self-authored]
  static const calibrationBucketCounts = Msg(
    '{count}\u00A0measurements · {symbols}\u00A0symbols · {benchmarked}\u00A0benchmarked',
    '{count}\u00A0mesures · {symbols}\u00A0titres · {benchmarked}\u00A0avec\u00A0indice',
  ); // [FR self-authored]
  static const calibrationBucketMeanReturns = Msg(
    'Mean symbol return\u00A0{symbolMean} · benchmark\u00A0{benchmarkMean}',
    'Rendement moyen du titre\u00A0{symbolMean} · indice\u00A0{benchmarkMean}',
  ); // [FR self-authored]
  static const calibrationBucketReturns = Msg(
    'Mean excess\u00A0{excess} · FX-adjusted mean excess\u00A0{fx} from\u00A0{fxCount}\u00A0measurements',
    'Excédent moyen\u00A0{excess} · excédent moyen ajusté au change\u00A0{fx} sur\u00A0{fxCount}\u00A0mesures',
  ); // [FR self-authored]
  static const calibrationLimitations = Msg('Limitations', 'Limites'); // [FR self-authored]

  static const calibrationModelShallow = Msg(
    'First-pass expectations',
    'Attentes de premier niveau',
  ); // [FR self-authored]
  static const calibrationModelDeepGap = Msg(
    'Deep expectation gap',
    'Écart approfondi des attentes',
  ); // [FR self-authored]
  static const calibrationModelReverseImplied = Msg(
    'Reverse-implied cash flow',
    'Flux de trésorerie déduits du cours',
  ); // [FR self-authored]
  static const calibrationModelBank = Msg(
    'Bank residual income',
    'Revenu résiduel des banques',
  ); // [FR self-authored]
  static const calibrationModelInsurer = Msg(
    'Insurer residual income',
    'Revenu résiduel des assureurs',
  ); // [FR self-authored]
  static const calibrationModelReit = Msg(
    'REIT distribution',
    'Distribution des FPI',
  ); // [FR self-authored]
  static const calibrationModelCyclical = Msg(
    'Cyclical normalized earnings',
    'Bénéfices normalisés des cycliques',
  ); // [FR self-authored]
  static const calibrationModelUnknown = Msg(
    'Another model',
    'Un autre modèle',
  ); // [FR self-authored]

  static const gapFavorable = Msg('Favorable', 'Favorable'); // [FR self-authored]
  static const gapBalanced = Msg('Balanced', 'Équilibré'); // [FR self-authored]
  static const gapFragile = Msg('Fragile', 'Fragile'); // [FR self-authored]
  static const gapUnknown = Msg('Unknown', 'Inconnu'); // [FR self-authored]

  static const confidenceLow = Msg('low confidence', 'confiance faible'); // [FR self-authored]
  static const confidenceMedium = Msg(
    'medium confidence',
    'confiance moyenne',
  ); // [FR self-authored]
  static const confidenceHigh = Msg('high confidence', 'confiance élevée'); // [FR self-authored]
  static const confidenceUnscored = Msg('unscored', 'sans score'); // [FR self-authored]
  static const confidenceUnknown = Msg(
    'unknown confidence',
    'confiance inconnue',
  ); // [FR self-authored]

  static const limitResearchOnly = Msg(
    'Research only — never activation.',
    'Réservé à la recherche — jamais une activation.',
  ); // [FR self-authored]
  static const limitLowCounts = Msg(
    'Low counts are not statistically significant.',
    'De petits échantillons ne sont pas statistiquement significatifs.',
  ); // [FR self-authored]
  static const limitSurvivorship = Msg(
    'Survivorship, corporate actions and costs are not modeled.',
    'Le biais des survivants, les opérations sur titres et les coûts ne sont pas modélisés.',
  ); // [FR self-authored]
  static const limitFxMissing = Msg(
    'FX-adjusted returns are missing when dated FX is missing.',
    'Les rendements ajustés au change manquent lorsque le taux de change daté manque.',
  ); // [FR self-authored]
  static const limitConversion = Msg(
    'Deep-gap cash conversion is not yet calibrated.',
    'La conversion en trésorerie de l’écart approfondi n’est pas encore calibrée.',
  ); // [FR self-authored]
  static const limitShallowUnscored = Msg(
    'First-pass expectations have no confidence score.',
    'Les attentes de premier niveau n’ont pas de score de confiance.',
  ); // [FR self-authored]
  static const limitShapeNoGap = Msg(
    'Business-shape models have no expectation-gap bucket yet.',
    'Les modèles par forme d’entreprise n’ont pas encore de regroupement par écart d’attentes.',
  ); // [FR self-authored]
  static const limitUnknown = Msg(
    'Another measurement limitation.',
    'Une autre limite de mesure.',
  ); // [FR self-authored]
}

/// The bilingual label for a server placement account-type key. Unknown
/// keys stay hidden rather than leaking machine text onto the card.
Msg? investCallAccountType(String code) => switch (code) {
  'tfsa' => InvestCharterArticles.tfsa,
  'rrsp' => InvestCharterArticles.rrsp,
  'fhsa' => InvestCharterArticles.fhsa,
  'lira' => InvestCharterArticles.lira,
  'nonreg' => InvestCharterArticles.nonreg,
  _ => null,
};

/// The holder-facing words for one missing input a server call names.
Msg investCallMissingLabel(String code) => switch (code) {
  'price' => InvestCallCopy.missingPrice,
  'fx' => InvestCallCopy.missingFx,
  'ma50' => InvestCallCopy.missingMa50,
  'ma200' => InvestCallCopy.missingMa200,
  'estimates' => InvestCallCopy.missingEstimates,
  _ => InvestCallCopy.missingUnknown,
};

/// The holder-facing words for a server's call reason code.
Msg investCallReason(String code) => switch (code) {
  'no_thesis' => InvestCallCopy.reasonNoThesis,
  'thesis_unchecked' => InvestCallCopy.reasonThesisUnchecked,
  'thesis_drifting' => InvestCallCopy.reasonThesisDrifting,
  'thesis_broken' => InvestCallCopy.reasonThesisBroken,
  'review_after_earnings' => InvestCallCopy.reasonReviewAfterEarnings,
  'earnings_soon' => InvestCallCopy.reasonEarningsSoon,
  'plan_wait' => InvestCallCopy.reasonPlanWait,
  'at_cost_cap' => InvestCallCopy.reasonAtCostCap,
  'no_budget' => InvestCallCopy.reasonNoBudget,
  'no_account' => InvestCallCopy.reasonNoAccount,
  'missing_data' => InvestCallCopy.reasonMissingData,
  'expectations_stretched' => InvestCallCopy.reasonExpectationsStretched,
  'expectations_supportive' => InvestCallCopy.reasonExpectationsSupportive,
  'uptrend' => InvestCallCopy.reasonUptrend,
  'downtrend' => InvestCallCopy.reasonDowntrend,
  'stretched' => InvestCallCopy.reasonStretched,
  'entry_open' => InvestCallCopy.reasonEntryOpen,
  'entry_waiting' => InvestCallCopy.reasonEntryWaiting,
  'below_trailing_line' => InvestCallCopy.reasonBelowTrailing,
  'over_market_cap' => InvestCallCopy.reasonOverCap,
  'trim_ladder' => InvestCallCopy.reasonTrimLadder,
  'trend_break' => InvestCallCopy.reasonTrendBreak,
  'review_due' => InvestCallCopy.reasonReviewDue,
  'no_charter' => InvestCallCopy.reasonNoCharter,
  _ => InvestCallCopy.reasonUnknown,
};

/// The holder-facing stance word for a server's call stance.
Msg investCallStance(String stance) => switch (stance) {
  'buy' => InvestCallCopy.stanceBuy,
  'add' => InvestCallCopy.stanceAdd,
  'hold' => InvestCallCopy.stanceHold,
  'wait' => InvestCallCopy.stanceWait,
  'trim' => InvestCallCopy.stanceTrim,
  'exit' => InvestCallCopy.stanceExit,
  _ => InvestCallCopy.stanceHold,
};

/// Human-readable names for calibration model keys. Unknown keys never render
/// as machine text in the internal inspection surface.
Msg investCalibrationModelLabel(String key) => switch (key) {
  'shallow' => InvestCallCopy.calibrationModelShallow,
  'deep_gap' => InvestCallCopy.calibrationModelDeepGap,
  'reverse_implied' => InvestCallCopy.calibrationModelReverseImplied,
  'bank_residual_income' => InvestCallCopy.calibrationModelBank,
  'insurer_residual_income' => InvestCallCopy.calibrationModelInsurer,
  'reit_distribution' => InvestCallCopy.calibrationModelReit,
  'cyclical_normalized_earnings' => InvestCallCopy.calibrationModelCyclical,
  _ => InvestCallCopy.calibrationModelUnknown,
};

/// Human-readable expectation-gap labels for calibration rows.
Msg investCalibrationGapLabel(String key) => switch (key) {
  'favorable' => InvestCallCopy.gapFavorable,
  'balanced' => InvestCallCopy.gapBalanced,
  'fragile' => InvestCallCopy.gapFragile,
  _ => InvestCallCopy.gapUnknown,
};

/// Human-readable confidence labels for calibration rows.
Msg investCalibrationConfidenceLabel(String key) => switch (key) {
  'low' => InvestCallCopy.confidenceLow,
  'medium' => InvestCallCopy.confidenceMedium,
  'high' => InvestCallCopy.confidenceHigh,
  'unscored' => InvestCallCopy.confidenceUnscored,
  _ => InvestCallCopy.confidenceUnknown,
};

/// Human-readable calibration limitation text; new server keys degrade to a
/// generic warning rather than exposing snake_case machine text.
Msg investCalibrationLimitationLabel(String key) => switch (key) {
  'research_only_not_activation' => InvestCallCopy.limitResearchOnly,
  'low_counts_are_not_statistically_significant' => InvestCallCopy.limitLowCounts,
  'survivorship_corporate_actions_and_costs_unmodeled' => InvestCallCopy.limitSurvivorship,
  'fx_adjusted_returns_missing_when_dated_fx_missing' => InvestCallCopy.limitFxMissing,
  'deep_gap_uses_uncalibrated_cash_flow_conversion' => InvestCallCopy.limitConversion,
  'shallow_gap_confidence_is_unscored' => InvestCallCopy.limitShallowUnscored,
  'shape_models_have_no_gap_bucket' => InvestCallCopy.limitShapeNoGap,
  _ => InvestCallCopy.limitUnknown,
};
