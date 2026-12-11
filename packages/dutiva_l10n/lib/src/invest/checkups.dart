// Ported from the Invest web app (dutiva-canada/invest): Check-ups' words
// (src/surfaces/intelligence/messages.ts), the roles (src/i18n/common.ts
// INTENT_LABEL), the reason sentences (src/i18n/verdict.ts thesisReason,
// goalReason, checkGaps, written there in code) and "Decide by"
// (src/i18n/thesis.ts). Authored French from the web app unless marked
// [FR self-authored]. Keep in step with the web catalogue.

part of '../../invest.dart';

/// What Check-ups says: each holding's reason, its business checks,
/// goals, topics, alert rules and alerts.
abstract final class InvestCheckups {
  // ── the screen (native-only lines are self-authored) ───────────────
  static const intro = Msg(
    'One standing reason per holding, written down before the market tests it, so a scary day can be checked against a calm one.',
    'Une raison durable par placement, écrite avant que le marché la mette à l’épreuve, pour qu’une journée inquiétante se compare à une journée calme.',
  ); // [FR self-authored]
  static const none = Msg(
    'No check-ups yet. Write the first one: why you own a holding, in your words.',
    'Aucun suivi pour l’instant. Rédigez le premier : pourquoi vous détenez un placement, dans vos mots.',
  ); // [FR self-authored]
  static const offline = Msg(
    'Answers go to the daily check right away, so they need a connection. Try again once you’re online.',
    'Les réponses vont tout de suite à la vérification quotidienne : il faut une connexion. Réessayez une fois en ligne.',
  ); // [FR self-authored]
  static const notHeld = Msg('Not held now', 'Pas détenu en ce moment'); // [FR self-authored]
  static const role = Msg('Role: {role}', 'Rôle : {role}'); // [FR self-authored]
  static const goals = Msg(
    'Goals: what the money is for',
    'Objectifs : à quoi sert l’argent',
  ); // [FR self-authored]
  static const goalsNote = Msg(
    'The daily check writes each goal’s status. A goal says what the money is for; it’s never a score of you.',
    'La vérification quotidienne écrit le statut de chaque objectif. Un objectif dit à quoi sert l’argent; ce n’est jamais une note sur vous.',
  ); // [FR self-authored]
  static const topics = Msg('Topics', 'Sujets'); // [FR self-authored]
  static const alerts = Msg('Alerts', 'Alertes'); // [FR self-authored]
  static const alertsNone = Msg(
    'Nothing waiting. Alerts come only from your alert rules.',
    'Rien en attente. Les alertes viennent seulement de vos règles d’alerte.',
  ); // [FR self-authored]
  static const seen = Msg('Seen', 'Vu'); // [FR self-authored]
  static const dismiss = Msg('Dismiss', 'Écarter');
  static const rules = Msg('Your alert rules', 'Vos règles d’alerte'); // [FR self-authored]
  static const ruleOff = Msg('Off', 'Désactivée'); // [FR self-authored]
  static const ruleLastRun = Msg(
    'Last ran {day}',
    'Dernière exécution le {day}',
  ); // [FR self-authored]
  static const ruleNeverRan = Msg('Hasn’t run yet', 'Pas encore exécutée'); // [FR self-authored]
  static const rulesNote = Msg(
    'Each rule runs on its schedule and raises an alert here when one of its conditions is met.',
    'Chaque règle s’exécute à son rythme et crée une alerte ici quand l’une de ses conditions est remplie.',
  ); // [FR self-authored]
  static const rulesNone = Msg(
    'No alert rules yet.',
    'Aucune règle d’alerte pour l’instant.',
  ); // [FR self-authored]
  static const cadence = <String, Msg>{
    'manual': Msg('When you run it', 'Quand vous l’exécutez'), // [FR self-authored]
    'daily': Msg('Every day', 'Chaque jour'), // [FR self-authored]
    'weekly': Msg('Every week', 'Chaque semaine'), // [FR self-authored]
    'monthly': Msg('Every month', 'Chaque mois'), // [FR self-authored]
  };
  static const heldTitle = Msg(
    'Holdings by check-up',
    'Placements par suivi',
  ); // [FR self-authored]
  static const noCheckup = Msg('No check-ups yet', 'Pas encore de suivi'); // [FR self-authored]
  static const openCheckups = Msg('Open Check-ups', 'Ouvrir le suivi'); // [FR self-authored]

  // ── holdings triage (the web's D42 redesign) ───────────────────────
  static const startWith = Msg('Start with {name}.', 'Commencez par {name}.');
  static const nothingNeedsYou = Msg(
    'Nothing needs you right now.',
    'Rien n’a besoin de vous pour l’instant.',
  );
  static const positionsNeedYouOne = Msg(
    '{n} position needs you.',
    '{n} placement a besoin de vous.',
  );
  static const positionsNeedYou = Msg(
    '{n} positions need you.',
    '{n} placements ont besoin de vous.',
  );
  static const sumNothingNeeds = Msg(
    'Everything is either checked or waiting on the daily check.',
    'Tout est vérifié ou attend la vérification quotidienne.',
  ); // [FR self-authored]
  static const asOf = Msg(
    'Checked {when}. These are your own reasons, checked for you — not advice.',
    'Vérifié {when}. Ce sont vos propres raisons, vérifiées pour vous — pas un conseil.',
  );
  static const asOfNever = Msg(
    'The daily check hasn’t looked at these yet. Your own reasons, checked for you — not advice.',
    'La vérification quotidienne ne les a pas encore examinés. Vos propres raisons, vérifiées pour vous — pas un conseil.',
  );
  static const allPositions = Msg('All', 'Tout');
  static const needsYou = Msg('Needs you', 'À traiter');
  static const waitingOnApp = Msg('Waiting', 'En attente');
  static const onTrackCard = Msg('On track', 'En bonne voie');
  static const searchPositions = Msg(
    'Search company or ticker',
    'Chercher une société ou un symbole',
  );
  static const positionsMatchAll = Msg(
    'All {n} positions match',
    'Les {n} placements correspondent',
  );
  static const positionsMatch = Msg(
    '{shown} of {total} positions match',
    '{shown} placements sur {total} correspondent',
  );
  static const useCompactRows = Msg('Use compact rows', 'Utiliser des lignes compactes');
  static const useComfortableRows = Msg('Use comfortable rows', 'Utiliser des lignes confortables');
  static const groupNeedsYouDesc = Msg(
    'Review, finish, or answer — the next step first.',
    'Réviser, terminer ou répondre — la prochaine étape d’abord.',
  );
  static const groupWaitingApp = Msg('Waiting on the app', 'En attente de l’application');
  static const groupWaitingAppDesc = Msg('Not checked yet.', 'Pas encore vérifié.');
  static const groupOnTrackDesc = Msg(
    'No deal-breaker or early warning reached.',
    'Aucune condition de rupture ni signal précoce atteint.',
  );
  static const showOneMoreNeed = Msg(
    'Show 1 more position that needs you',
    'Afficher 1 autre placement à traiter',
  );
  static const showMoreNeeds = Msg(
    'Show {n} more positions that need you',
    'Afficher {n} autres placements à traiter',
  );
  static const showFewerPositions = Msg('Show fewer positions', 'Afficher moins de placements');
  static const noPositionsHere = Msg(
    'No positions here match.',
    'Aucun placement ne correspond ici.',
  );
  static const noPositionsMatch = Msg('No positions match.', 'Aucun placement ne correspond.');
  static const tryDifferentSearch = Msg(
    'Try a different search or show everything.',
    'Essayez une autre recherche ou affichez tout.',
  );
  static const positionsCountOne = Msg('{n} position', '{n} placement');
  static const positionsCount = Msg('{n} positions', '{n} placements');
  static const positionCol = Msg('Position', 'Placement');
  static const shareSinceCol = Msg('Share · since bought', 'Part · depuis l’achat');
  static const checkupCol = Msg('Check-up', 'Suivi');
  static const roleCol = Msg('Role', 'Rôle');
  static const nextStepCol = Msg('Next step', 'Prochaine étape');
  static const notHeldWatch = Msg(
    'Not held — on your watchlist',
    'Non détenu — liste de surveillance',
  );
  static const reviewRow = Msg('Review', 'Revoir');
  static const openRow = Msg('Open', 'Ouvrir');
  static const finishRow = Msg('Finish', 'Terminer');
  static const answerRow = Msg('Answer', 'Répondre');
  static const uncoveredOne = Msg(
    '{n} holding has no reason yet.',
    '{n} placement n’a pas encore de raison.',
  );
  static const uncovered = Msg(
    '{n} holdings have no reason yet.',
    '{n} placements n’ont pas encore de raison.',
  );

  // ── writing a check-up [FR self-authored] ──────────────────────────
  static const write = Msg('Write a check-up', 'Rédiger un suivi');
  static const edit = Msg('Edit', 'Modifier');
  static const editTitle = Msg('Edit the check-up for {symbol}', 'Modifier le suivi de {symbol}');
  static const withoutOne = Msg('Holdings without a check-up', 'Placements sans suivi');
  static const thesisLabel = Msg('Why you own it', 'Pourquoi vous le détenez');
  static const thesisHint = Msg(
    'What has to stay true for you to keep it, in a few sentences.',
    'Ce qui doit rester vrai pour que vous le gardiez, en quelques phrases.',
  );
  static const roleLabel = Msg('Its role in the portfolio', 'Son rôle dans le portefeuille');
  static const thesisInvalid = Msg(
    'Write why you own it, in 4,000 characters or fewer.',
    'Écrivez pourquoi vous le détenez, en 4 000 caractères ou moins.',
  );
  static const exists = Msg(
    'That holding already has a check-up. Edit that one instead.',
    'Ce placement a déjà un suivi. Modifiez plutôt celui-là.',
  );
  static const newNote = Msg(
    'It reads “Not checked yet” until the next daily check. Add its questions once it’s saved.',
    'Il indique « Pas encore vérifié » jusqu’à la prochaine vérification quotidienne. Ajoutez ses questions une fois qu’il est enregistré.',
  );
  static const saveIt = Msg('Save', 'Enregistrer');
  static const saved = Msg('Check-up saved.', 'Suivi enregistré.');
  static const deleteCheckup = Msg('Delete the check-up', 'Supprimer le suivi');
  static const deleteAsk = Msg(
    'Delete the check-up for {symbol}?',
    'Supprimer le suivi de {symbol}?',
  );
  static const deleteBody = Msg(
    'Its questions go with it. What it said stays in its history.',
    'Ses questions partent avec lui. Ce qu’il disait reste dans son historique.',
  );
  static const deleted = Msg('Check-up deleted.', 'Suivi supprimé.');
  static const writeOffline = Msg(
    'Saving needs a connection. Try again once you’re online.',
    'Il faut une connexion pour enregistrer. Réessayez une fois en ligne.',
  );
  static const reasonSave = Msg('Save with this reason', 'Enregistrer avec cette raison');

  // ── alert rules [FR self-authored] ─────────────────────────────────
  static const ruleAdd = Msg('Add an alert rule', 'Ajouter une règle d’alerte');
  static const ruleEdit = Msg('Edit the alert rule', 'Modifier la règle d’alerte');
  static const ruleName = Msg('Name', 'Nom');
  static const ruleNameHint = Msg(
    'For example: Big daily drop',
    'Par exemple : Forte baisse du jour',
  );
  static const ruleNameInvalid = Msg(
    'Name it in 200 characters or fewer.',
    'Nommez-la en 200 caractères ou moins.',
  );
  static const ruleWhen = Msg('Alert me when', 'M’alerter quand');

  /// What a condition measures, as the server's rule model names them.
  static const ruleWhat = <String, Msg>{
    'day_change_pct': Msg('Today’s move', 'Variation du jour'),
    'vs_ma50': Msg(
      'Price against its 50-day average',
      'Prix par rapport à sa moyenne sur 50 jours',
    ),
    'price': Msg('Price', 'Prix'),
    'value_floor': Msg('Holding’s value', 'Valeur du placement'),
    'weight_pct': Msg('Share of the portfolio', 'Part du portefeuille'),
    'unrealized_gain_pct': Msg('Gain since you bought', 'Gain depuis l’achat'),
    'cash_above': Msg('Cash across accounts', 'Encaisse de tous les comptes'),
  };
  static const ruleOp = <String, Msg>{
    'lt': Msg('is below', 'est sous'),
    'gt': Msg('is above', 'dépasse'),
    'between': Msg('is between', 'est entre'),
  };
  static const ruleValue = Msg('Value', 'Valeur');
  static const ruleValue2 = Msg('And', 'Et');
  static const rulePctNote = Msg('In percent: 5 means 5%.', 'En pourcentage : 5 veut dire 5 %.');
  static const ruleValueInvalid = Msg(
    'Write each value as a number, like 5 or −2.5.',
    'Écrivez chaque valeur en chiffres, comme 5 ou −2,5.',
  );
  static const ruleTitleLt = Msg('{what} below {x}', '{what} sous {x}');
  static const ruleTitleGt = Msg('{what} above {x}', '{what} au-dessus de {x}');
  static const ruleTitleBetween = Msg('{what} between {x} and {y}', '{what} entre {x} et {y}');
  static const ruleConditionAdd = Msg('Add a condition', 'Ajouter une condition');
  static const ruleConditionRemove = Msg('Remove this condition', 'Retirer cette condition');
  static const ruleConditionsMax = Msg(
    'A rule holds up to {n} conditions.',
    'Une règle contient jusqu’à {n} conditions.',
  );
  static const ruleWatch = Msg('Holdings it watches', 'Placements surveillés');
  static const ruleWatchAll = Msg(
    'Everything you hold and watch',
    'Tout ce que vous détenez et surveillez',
  );
  static const ruleSymbols = Msg(
    'Tickers, separated by commas',
    'Symboles, séparés par des virgules',
  );
  static const ruleSymbolsMore = Msg(
    'More tickers (leave blank for none)',
    'Autres symboles (laissez vide pour aucun)',
  );
  static const ruleScopeInvalid = Msg(
    'Name at least one ticker, or watch everything you hold.',
    'Indiquez au moins un symbole, ou surveillez tout ce que vous détenez.',
  );
  static const ruleHowOften = Msg('How often it runs', 'Fréquence d’exécution');
  static const ruleOn = Msg('On', 'Activée');
  static const ruleSaved = Msg('Alert rule saved.', 'Règle d’alerte enregistrée.');
  static const ruleDelete = Msg('Delete the rule', 'Supprimer la règle');
  static const ruleDeleteAsk = Msg('Delete “{name}”?', 'Supprimer « {name} »?');
  static const ruleDeleteBody = Msg(
    'The alerts it already raised stay.',
    'Les alertes qu’elle a déjà créées restent.',
  );
  static const ruleDeleted = Msg('Alert rule deleted.', 'Règle d’alerte supprimée.');
  static const ruleLocked = Msg(
    'This rule also drafts orders, so its conditions can’t be changed here. You can turn it on or off, or delete it.',
    'Cette règle prépare aussi des ordres : ses conditions ne se modifient pas ici. Vous pouvez l’activer, la désactiver ou la supprimer.',
  );

  // ── roles ──────────────────────────────────────────────────────────
  static const intent = <String, Msg>{
    'core': Msg('Core', 'Base'),
    'growth': Msg('Growth', 'Croissance'),
    'income': Msg('Income', 'Revenu'),
    'speculative': Msg('Speculative', 'Spéculative'),
    'hedge': Msg('Hedge', 'Couverture'),
  };

  // ── business checks ────────────────────────────────────────────────
  static const checks = Msg('Check-up questions', 'Questions de suivi');
  static const tagBreak = Msg('Deal-breaker', 'Condition de rupture');
  static const tagDrift = Msg('Early warning', 'Signal précoce');
  static const ansYes = Msg('Yes, still true', 'Oui, toujours vrai');
  static const ansNo = Msg('No', 'Non');
  static const ansUnsure = Msg('Not sure yet', 'Je ne sais pas encore');
  static const answerWord = <String, Msg>{
    'yes': Msg('Yes', 'Oui'),
    'no': Msg('No', 'Non'),
    'unsure': Msg('Not sure yet', 'je ne sais pas encore'),
  };
  static const unsureNote = Msg(
    '“Not sure yet” is a fine answer. It’s kept as not sure, and the question comes back in two weeks.',
    '« Je ne sais pas encore » est une bonne réponse. Elle est gardée telle quelle, et la question revient dans deux semaines.',
  ); // [FR self-authored]
  static const notYet = Msg('Not answered yet', 'Pas encore répondu');
  static const dueAgain = Msg(
    'Time to answer again · last “{a}”',
    'À répondre de nouveau · dernière : « {a} »',
  );
  static const lastNext = Msg(
    '“{a}” on {day} · next {date}',
    '« {a} » le {day} · prochaine le {date}',
  ); // [FR self-authored]
  static const reached = Msg('Reached', 'Atteint');
  static const waitingCount = Msg(
    '{n} of {total} waiting for your answer',
    '{n} sur {total} attendent votre réponse',
  );
  static const allAnswered = Msg('All answered for now', 'Toutes répondues pour l’instant');
  static const attnOne = Msg(
    '1 check-up question is waiting for your answer.',
    '1 question de suivi attend votre réponse.',
  );
  static const attnMany = Msg(
    '{n} check-up questions are waiting for your answer.',
    '{n} questions de suivi attendent votre réponse.',
  );
  static const answerSaved = Msg('Answer saved.', 'Réponse enregistrée.');
  static const add = Msg('Add a question', 'Ajouter une question'); // [FR self-authored]
  static const questionLabel = Msg(
    'Your question (yes means the reason still holds)',
    'Votre question (oui veut dire que la raison tient toujours)',
  );
  static const questionHint = Msg(
    'For example: Do its managers still expect next year to grow?',
    'Par exemple : Ses dirigeants s’attendent-ils encore à une croissance l’an prochain?',
  );
  static const kindLabel = Msg('If the answer is no', 'Si la réponse est non');
  static const kindBreak = Msg('Reconsider (deal-breaker)', 'Revoir (condition de rupture)');
  static const kindDrift = Msg('Warn me early (early warning)', 'M’avertir tôt (signal précoce)');
  static const save = Msg('Add it', 'L’ajouter');
  static const max = Msg(
    'A check-up holds up to {n} check-up questions.',
    'Un suivi contient jusqu’à {n} questions de suivi.',
  );
  static const questionInvalid = Msg(
    'Write the question in 200 characters or fewer.',
    'Écrivez la question en 200 caractères ou moins.',
  ); // [FR self-authored]
  static const remove = Msg('Remove', 'Retirer');
  static const removeAsk = Msg('Remove this check?', 'Retirer cette question?');
  static const reasonLabel = Msg(
    'Why are you changing it? (kept in History)',
    'Pourquoi le changez-vous? (gardé dans l’historique)',
  );
  static const reasonHint = Msg(
    'A deal-breaker has been reached. Changing the check-up now is a rewrite, so the reason is logged.',
    'Une condition de rupture est atteinte. Changer le suivi maintenant est une réécriture, alors la raison est notée.',
  );
  static const cancel = Msg('Cancel', 'Annuler');

  // ── reasons (verdict.ts) ───────────────────────────────────────────
  static const gapsOne = Msg(
    '1 check-up question is waiting for your answer.',
    '1 question de suivi attend votre réponse.',
  );
  static const gapsMany = Msg(
    '{n} check-up questions are waiting for your answer.',
    '{n} questions de suivi attendent votre réponse.',
  );
  static const okButOne = Msg(
    'Nothing you set has been reached, but 1 check-up question is waiting for your answer.',
    'Rien de ce que vous avez fixé n’est atteint, mais 1 question de suivi attend votre réponse.',
  );
  static const okButMany = Msg(
    'Nothing you set has been reached, but {n} check-up questions are waiting for your answer.',
    'Rien de ce que vous avez fixé n’est atteint, mais {n} questions de suivi attendent votre réponse.',
  );
  static const reachedBreakNo = Msg(
    'Deal-breaker reached: you answered no to “{q}”.',
    'Condition de rupture atteinte : vous avez répondu non à « {q} ».',
  );
  static const reachedDriftNo = Msg(
    'Early warning reached: you answered no to “{q}”.',
    'Signal précoce atteint : vous avez répondu non à « {q} ».',
  );
  static const reachedBreakUnsure = Msg(
    'Deal-breaker reached: you weren’t sure, twice, about “{q}”.',
    'Condition de rupture atteinte : vous avez répondu « je ne sais pas encore » deux fois pour « {q} ».',
  );
  static const reachedDriftUnsure = Msg(
    'Early warning reached: you weren’t sure, twice, about “{q}”.',
    'Signal précoce atteint : vous avez répondu « je ne sais pas encore » deux fois pour « {q} ».',
  );
  static const healingOne = Msg(
    'A deal-breaker or early warning was reached recently. Nothing is reached now; it shows On track after the next clean daily check.',
    'Une condition ou un signal a été atteint récemment. Plus rien n’est atteint; le statut redeviendra « En bonne voie » après la prochaine vérification sans alerte.',
  );
  static const healingMany = Msg(
    'A deal-breaker or early warning was reached recently. Nothing is reached now; it shows On track after {n} more clean daily checks.',
    'Une condition ou un signal a été atteint récemment. Plus rien n’est atteint; le statut redeviendra « En bonne voie » après {n} vérifications sans alerte.',
  );
  static const decideBy = Msg(
    'Decide by {date}: sell, or rewrite this check-up with a reason.',
    'Décidez d’ici le {date} : vendre, ou réécrire ce suivi avec une raison.',
  );

  // ── goals (verdict.ts goalReason) ──────────────────────────────────
  static const metric = <String, Msg>{
    'book_value': Msg('Portfolio value', 'Valeur du portefeuille'),
    'cash_pct': Msg('Share in cash', 'Part en liquidités'),
    'max_weight_pct': Msg('Largest holding’s share', 'Part du plus gros placement'),
    'unrealized_gain_pct': Msg('Gain or loss since you bought', 'Gain ou perte depuis l’achat'),
    'thesis_coverage': Msg('Holdings with a reason', 'Placements avec une raison'),
    'position_count': Msg('Number of holdings', 'Nombre de placements'),
  };
  static const atLeast = Msg('at least {x}', 'au moins {x}');
  static const atMost = Msg('at most {x}', 'au plus {x}');
  static const goalAchieved = Msg(
    'Reached: {now} (target: {target}).',
    'Atteint : {now} (cible : {target}).',
  );
  static const goalMissed = Msg(
    'Deadline passed. It ended at {now} (target: {target}).',
    'Échéance passée. Résultat final : {now} (cible : {target}).',
  );
  static const goalBehindUp = Msg(
    'Now {now}. At this pace it won’t get up to {x}.',
    'Actuellement {now}. À ce rythme, ça ne montera pas jusqu’à {x}.',
  );
  static const goalBehindUpBy = Msg(
    'Now {now}. At this pace it won’t get up to {x} by {by}.',
    'Actuellement {now}. À ce rythme, ça ne montera pas jusqu’à {x} d’ici le {by}.',
  );
  static const goalBehindDown = Msg(
    'Now {now}. At this pace it won’t get down to {x}.',
    'Actuellement {now}. À ce rythme, ça ne descendra pas jusqu’à {x}.',
  );
  static const goalBehindDownBy = Msg(
    'Now {now}. At this pace it won’t get down to {x} by {by}.',
    'Actuellement {now}. À ce rythme, ça ne descendra pas jusqu’à {x} d’ici le {by}.',
  );
  static const goalNow = Msg(
    'Now {now}. Target: {target}.',
    'Actuellement {now}. Cible : {target}.',
  );
  static const goalNowBy = Msg(
    'Now {now}. Target: {target} by {by}.',
    'Actuellement {now}. Cible : {target} d’ici le {by}.',
  );

  // ── topics ─────────────────────────────────────────────────────────
  static const theme = <String, Msg>{
    'economy': Msg('Economy', 'Économie'),
    'policy': Msg('Government policy', 'Politiques publiques'),
    'sector': Msg('Industry', 'Secteur'),
    'currency': Msg('Currency', 'Devises'),
    'geopolitical': Msg('World events', 'Événements mondiaux'),
    'company': Msg('Company', 'Société'),
  };
  static const direction = <String, Msg>{
    'tailwind': Msg('Could help', 'Pourrait aider'),
    'headwind': Msg('Could hurt', 'Pourrait nuire'),
    'monitor': Msg('Keep an eye on', 'À surveiller'),
  };
  static const wholePortfolio = Msg('whole portfolio', 'tout le portefeuille');
}
