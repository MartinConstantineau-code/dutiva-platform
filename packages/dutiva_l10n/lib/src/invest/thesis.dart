// Ported from the Invest web app (dutiva-canada/invest): the investment
// thesis principles in words (src/i18n/thesis.ts: kinds of bet, what a
// driver is about, how a check is measured, each finding as a fix-it
// line) and Check-ups' words for drivers, the normal drop, the next
// review, history, goals and topics (src/surfaces/intelligence/
// messages.ts). Authored French from the web app unless marked
// [FR self-authored]. Keep in step with the web catalogue.

part of '../../invest.dart';

/// A check-up's structure: the kind of bet, what must go right, the
/// normal drop, the next review, what isn't bet on, how each business
/// check is measured, what's left to finish, and its history; then the
/// goal and topic forms.
abstract final class InvestThesis {
  // ── kinds of bet ───────────────────────────────────────────────────
  static const archetype = <String, Msg>{
    'compounder': Msg('Steady compounder', 'Valeur de fond'),
    'cyclical': Msg('Cyclical supplier', 'Fournisseur cyclique'),
    'priced_for_perfection': Msg('Priced for perfection', 'Croissance chère'),
    'milestone': Msg('Milestone bet', 'Pari sur des étapes'),
    'cash_option': Msg('Cash-backed option', 'Option adossée à l’encaisse'),
    'crypto_network': Msg('Crypto network', 'Réseau crypto'),
    'index': Msg('Index or ETF', 'Indice ou FNB'),
  };
  static const archetypeHint = <String, Msg>{
    'compounder': Msg(
      'Profitable and durable, built to hold for years.',
      'Rentable et durable, à garder des années.',
    ),
    'cyclical': Msg(
      'Profitable, but rides an industry’s spending cycle.',
      'Rentable, mais suit le cycle de dépenses d’une industrie.',
    ),
    'priced_for_perfection': Msg(
      'A strong business whose price assumes years of flawless growth.',
      'Une bonne entreprise dont le prix suppose des années de croissance sans faute.',
    ),
    'milestone': Msg(
      'Worth depends on hitting dated milestones, not on earnings yet.',
      'Sa valeur dépend d’étapes datées, pas encore des profits.',
    ),
    'cash_option': Msg(
      'Mostly cash on the balance sheet; the business is an option on top.',
      'Surtout de l’encaisse; l’entreprise est une option en plus.',
    ),
    'crypto_network': Msg(
      'No earnings; value comes from how much the network is used.',
      'Pas de profits; la valeur vient de l’usage du réseau.',
    ),
    'index': Msg(
      'A reason for an exposure, not one company.',
      'Une raison d’avoir une exposition, pas une entreprise.',
    ),
  };

  // ── what a driver is about ─────────────────────────────────────────
  static const category = <String, Msg>{
    'growth': Msg('Growth', 'Croissance'),
    'quality': Msg('Quality', 'Qualité'),
    'durability': Msg('Durability', 'Durabilité'),
    'balance_sheet': Msg('Balance sheet', 'Bilan'),
    'execution': Msg('Execution', 'Exécution'),
    'external': Msg('Outside forces', 'Facteurs externes'),
  };

  // ── how a check is measured ────────────────────────────────────────
  static const operators = <String, Msg>{
    '<': Msg('below', 'sous'),
    '<=': Msg('at or below', 'égal ou sous'),
    '>': Msg('above', 'au-dessus de'),
    '>=': Msg('at or above', 'égal ou au-dessus de'),
    '=': Msg('equal to', 'égal à'),
  };
  static const persistence = <String, Msg>{
    'single_event': Msg('once is enough', 'une seule fois suffit'),
    '1_quarter': Msg('for a quarter', 'pendant un trimestre'),
    '2_consecutive_quarters': Msg('2 quarters in a row', '2 trimestres de suite'),
    '3_months': Msg('for 3 months', 'pendant 3 mois'),
  };
  static const source = <String, Msg>{
    'earnings_release': Msg('Results report', 'Rapport de résultats'),
    'earnings_guidance': Msg('Management’s outlook', 'Prévisions de la direction'),
    'filing': Msg('Official filing', 'Document officiel'),
    'company_announcement': Msg('Company announcement', 'Annonce de l’entreprise'),
    'on_chain': Msg('On-chain data', 'Données de la chaîne'),
    'etf_flows': Msg('ETF flows', 'Flux des FNB'),
    'news': Msg('News', 'Nouvelles'),
  };

  // ── what's left to finish: each finding as one fix-it line ─────────
  static const finding = <String, Msg>{
    'L1': Msg(
      'Say what kind of bet this is and its role.',
      'Dites quel genre de pari c’est et son rôle.',
    ),
    'L2': Msg(
      'Write “Why I own it” in 60 to 120 words (it has {n}).',
      'Écrivez « Pourquoi je le détiens » en 60 à 120 mots (il en a {n}).',
    ),
    'L3': Msg(
      'Name 2 to 4 things that must go right (you have {n}).',
      'Nommez 2 à 4 choses qui doivent bien aller (vous en avez {n}).',
    ),
    'L4': Msg(
      'Link each thing that must go right to a deal-breaker or early warning, and each of those to one of them ({n} to link).',
      'Reliez chaque chose qui doit bien aller à une condition ou un signal, et chacun de ceux-ci à l’une d’elles ({n} à relier).',
    ),
    'L5': Msg(
      'Give each deal-breaker and early warning what it measures, a level and a source ({n} missing).',
      'Donnez à chaque condition et signal ce qu’il mesure, un niveau et une source ({n} incomplets).',
    ),
    'L6': Msg(
      'Take out price-based rules ({n}): they belong in Alerts, not in why you own it.',
      'Retirez les règles fondées sur le prix ({n}) : elles vont dans Alertes, pas dans votre raison.',
    ),
    'L7': Msg(
      'Have 1 to 3 deal-breakers and 2 to 5 early warnings.',
      'Prévoyez 1 à 3 conditions de rupture et 2 à 5 signaux précoces.',
    ),
    'L8': Msg(
      'Say how big a drop you’d consider normal.',
      'Dites quelle baisse vous trouveriez normale.',
    ),
    'L9': Msg(
      'Give at least one milestone a date to check it by.',
      'Donnez une date à au moins une étape.',
    ),
    'L13': Msg('Say what you’re not betting on.', 'Dites sur quoi vous ne misez pas.'),
    'L14': Msg(
      'A reached deal-breaker or warning was changed without a reason.',
      'Une condition ou un signal atteint a été changé sans raison.',
    ),
    'L18': Msg(
      'Set the next review, on a day still ahead.',
      'Fixez la prochaine révision, à une date à venir.',
    ),
    'L19': Msg(
      'Put a number beside vague words like “strong” or “slows” ({n}).',
      'Mettez un chiffre à côté des mots vagues comme « fort » ou « ralentit » ({n}).',
    ),
  };

  // ── the facts on a check-up ────────────────────────────────────────
  static const kindOfBet = Msg('Kind of bet', 'Genre de pari');
  static const drawdown = Msg('A normal drop', 'Une baisse normale');
  static const drawdownValue = Msg('{min}–{max}% from a high', '{min} à {max} % depuis un sommet');
  static const nextReview = Msg('Next review', 'Prochaine révision');
  static const reviewKind = <String, Msg>{
    'earnings': Msg('Next results report', 'Prochain rapport de résultats'),
    'date': Msg('On a date', 'À une date'),
    'event': Msg('An event', 'Un événement'),
  };
  static const reviewExpected = Msg(
    'expected, from market data',
    'prévue, selon les données de marché',
  );
  static const reviewConfirmed = Msg('from market data', 'selon les données de marché');
  static const notBettingOn = Msg('Not betting on', 'Je ne mise pas sur');
  static const drivers = Msg('What must go right', 'Ce qui doit bien aller');
  static const toFinish = Msg('To finish this check-up', 'Pour terminer ce suivi');
  static const suggestions = Msg('Worth fixing', 'À améliorer');
  static const notReadyLine = Msg(
    '{n} items to finish before it can be checked.',
    '{n} éléments à terminer avant de pouvoir le vérifier.',
  );
  static const notReadyLineOne = Msg(
    '1 item to finish before it can be checked.',
    '1 élément à terminer avant de pouvoir le vérifier.',
  );
  static const notSet = Msg('Not set', 'Non défini');
  static const fact = Msg('{label}: {value}', '{label} : {value}'); // [FR self-authored]
  static const checkBy = Msg('check by {date}', 'à vérifier d’ici le {date}');

  // ── the check-up form ──────────────────────────────────────────────
  static const choose = Msg('Choose…', 'Choisir…');
  static const wordCount = Msg('{n} words — aim for 60 to 120.', '{n} mots — visez 60 à 120.');
  static const drawdownFrom = Msg('Normal drop, from (%)', 'Baisse normale, de (%)');
  static const drawdownTo = Msg('Normal drop, to (%)', 'Baisse normale, à (%)');
  static const drawdownHint = Msg(
    'A fall inside this range is normal for this holding — not a reason to act on its own.',
    'Une baisse dans cette fourchette est normale pour ce placement — pas une raison d’agir à elle seule.',
  );
  static const drawdownInvalid = Msg(
    'Give two whole percents from 0 to 100, the smaller one first, or leave both blank.',
    'Indiquez deux pourcentages entiers de 0 à 100, le plus petit d’abord, ou laissez les deux vides.',
  ); // [FR self-authored]
  static const notBettingHint = Msg(
    'For example: China sales growing',
    'Par exemple : la croissance des ventes en Chine',
  );
  static const notBettingInvalid = Msg(
    'Keep it under 600 characters.',
    'Gardez-le sous 600 caractères.',
  ); // [FR self-authored]
  static const reviewOn = Msg('Review date', 'Date de révision');
  static const resultsOn = Msg('Results date', 'Date des résultats');
  static const resultsHint = Msg(
    'Optional — the daily check fills it in from market data. A date you set wins.',
    'Facultatif — la vérification quotidienne la remplit à partir des données de marché. Une date que vous indiquez a priorité.',
  );
  static const driversIntro = Msg(
    '2 to 4 things that must go right. Each deal-breaker and early warning tests one of them.',
    '2 à 4 choses qui doivent bien aller. Chaque condition et signal en vérifie une.',
  );
  static const driverText = Msg('In your words', 'En vos mots');
  static const driverHint = Msg(
    'For example: AI chip-factory spending keeps growing through 2027',
    'Par exemple : les dépenses en usines de puces pour l’IA continuent de croître jusqu’en 2027',
  );
  static const driverCategory = Msg('Kind', 'Genre');
  static const driverDate = Msg(
    'Check by (only if this is a milestone)',
    'À vérifier d’ici (seulement si c’est une étape)',
  );
  static const driverAdd = Msg('Add what must go right', 'Ajouter ce qui doit bien aller');
  static const driverRemove = Msg('Remove this one', 'Retirer celle-ci'); // [FR self-authored]
  static const driversMax = Msg('A check-up holds up to 4.', 'Un suivi en contient jusqu’à 4.');
  static const driverInvalid = Msg(
    'Write each thing that must go right in 240 characters or less.',
    'Écrivez chaque chose qui doit bien aller en 240 caractères ou moins.',
  ); // [FR self-authored]
  static const dateInvalid = Msg(
    'One of the dates doesn’t read as a day.',
    'L’une des dates ne se lit pas comme un jour.',
  ); // [FR self-authored]

  // ── a business check's measure ─────────────────────────────────────
  static const editCheck = Msg('Edit the question', 'Modifier la question'); // [FR self-authored]
  static const askGroup = Msg('The question', 'La question');
  static const measureGroup = Msg('How it’s measured', 'Comment on le mesure');
  static const noDrivers = Msg(
    'Add what must go right to the check-up first — each deal-breaker and warning tests one of them.',
    'Ajoutez d’abord ce qui doit bien aller au suivi — chaque condition et signal en vérifie une.',
  );
  static const unitHint = Msg('e.g. %', 'ex. %');
  static const readsAs = Msg('Reads as: {what}', 'Se lit : {what}');
  static const ownWords = Msg(
    'Name it in your own words (optional)',
    'La nommer en vos mots (facultatif)',
  );
  static const ownWordsHint = Msg(
    'For example: Gross margin below 47% for 2 quarters in a row',
    'Par exemple : marge brute sous 47 % deux trimestres de suite',
  );
  static const tests = Msg('What it tests', 'Ce qu’il vérifie');
  static const metric = Msg('What it measures', 'Ce qu’il mesure');
  static const metricHint = Msg('Gross margin', 'Marge brute');
  static const direction = Msg('Direction', 'Sens');
  static const level = Msg('Level', 'Niveau');
  static const unit = Msg('Unit', 'Unité');
  static const howLong = Msg('How long', 'Pendant combien de temps');
  static const whereReported = Msg('Where it’s reported', 'Où c’est publié');
  static const priceNote = Msg(
    'These watch the business, never the price. Price rules live in Alerts.',
    'Ceux-ci suivent l’entreprise, jamais le prix. Les règles de prix vivent dans Alertes.',
  );
  static const measureTooLong = Msg(
    'Keep what it measures under 120 characters, the level under 40 and the unit under 24.',
    'Gardez ce qu’il mesure sous 120 caractères, le niveau sous 40 et l’unité sous 24.',
  ); // [FR self-authored]
  static const checkSaved = Msg('Question saved.', 'Question enregistrée.'); // [FR self-authored]

  // ── history ────────────────────────────────────────────────────────
  static const history = Msg('History', 'Historique');
  static const historyTitle = Msg(
    'History of {symbol}',
    'Historique de {symbol}',
  ); // [FR self-authored]
  static const histLoading = Msg('Loading history…', 'Chargement de l’historique…');
  static const histError = Msg('History didn’t load', 'L’historique n’a pas chargé');
  static const histEmpty = Msg('No history yet', 'Pas encore d’historique');
  static const histKind = <String, Msg>{
    'filed': Msg('Added', 'Ajoutée'),
    'edited': Msg('Edited', 'Modifiée'),
    'rewritten': Msg('Rewrote', 'Réécrit'),
    'reaffirmed': Msg('Still agreed', 'Toujours d’accord'),
    'evaluated': Msg('Checked again', 'Vérifiée de nouveau'),
    'deleted': Msg('Deleted', 'Supprimée'),
    'answered': Msg('Answered', 'Répondu'),
  };
  static const histField = <String, Msg>{
    'thesis': Msg('reason', 'raison'),
    'intent': Msg('role', 'rôle'),
    // The old price rules: "price" keeps them apart from the checks.
    'breakRules': Msg('price deal-breakers', 'conditions de rupture de prix'),
    'driftRules': Msg('price warnings', 'signaux de prix'),
    'checks': Msg('check-up questions', 'questions de suivi'),
    'archetype': Msg('kind of bet', 'type de pari'),
    'drivers': Msg('what must go right', 'ce qui doit bien aller'),
    'expectedDrawdown': Msg('normal drop', 'baisse normale'),
    'nextReview': Msg('next review', 'prochaine revue'),
    'notBettingOn': Msg('what I’m not counting on', 'ce sur quoi je ne compte pas'),
    'swot': Msg('strengths & risks', 'forces et risques'),
  };
  static const histFieldOther = Msg('details', 'détails');
  static const histAnsweredA = Msg('Answered “{a}”', 'Répondu « {a} »');
  static const histFiledAs = Msg('Added as {role}', 'Ajoutée comme {role}');
  static const histWhy = Msg('Why: {reason}', 'Pourquoi : {reason}');
  static const histSaves = Msg('{n} saves', '{n} enregistrements');
  static const histAddedOne = Msg('Added “{name}”', 'Ajouté « {name} »');
  static const histAddedMany = Msg('Added {n}', '{n} ajoutés');
  static const histRemovedOne = Msg('Removed “{name}”', 'Retiré « {name} »');
  static const histRemovedMany = Msg('Removed {n}', '{n} retirés');
  static const histChangedOne = Msg('Changed “{name}”', 'Modifié « {name} »');
  static const histChangedMany = Msg('Changed {n}', '{n} modifiés');
  static const histClose = Msg('Close', 'Fermer'); // [FR self-authored]

  // ── goals ──────────────────────────────────────────────────────────
  static const goalAdd = Msg('Add a goal', 'Ajouter un objectif'); // [FR self-authored]
  static const goalEdit = Msg('Edit the goal', 'Modifier l’objectif'); // [FR self-authored]
  static const goalsNone = Msg(
    'A goal is a target for your whole portfolio, like keeping 5% in cash. Example: “Portfolio worth at least \$50,000 by December.”',
    'Un objectif est une cible pour tout votre portefeuille, comme garder 5 % en liquidités. Exemple : « Un portefeuille d’au moins 50 000 \$ d’ici décembre. »',
  );
  static const goalName = Msg('Goal name', 'Nom de l’objectif');
  static const goalWhat = Msg('What do you want to track?', 'Que voulez-vous suivre?');
  static const goalTarget = Msg('What’s your target?', 'Quelle est votre cible?');
  static const goalAtLeast = Msg('At least', 'Au moins');
  static const goalAtMost = Msg('At most', 'Au plus');
  static const goalWhen = Msg('By when?', 'Pour quand?');
  static const goalWhenHint = Msg(
    'Optional. Without a date, the goal never counts as late.',
    'Facultatif. Sans date, l’objectif n’est jamais en retard.',
  );
  static const goalPctNote = Msg(
    'In percent: 5 means 5%.',
    'En pourcentage : 5 veut dire 5 %.',
  ); // [FR self-authored]
  static const goalTitleInvalid = Msg(
    'Give the goal a name, up to 200 characters.',
    'Donnez un nom à l’objectif, jusqu’à 200 caractères.',
  ); // [FR self-authored]
  static const goalTargetInvalid = Msg(
    'Write the target as a number, like 10 or 50000.',
    'Écrivez la cible en chiffres, comme 10 ou 50000.',
  ); // [FR self-authored]
  static const goalSaved = Msg(
    'Saved. The daily check measures this goal from now on.',
    'Enregistré. La vérification quotidienne mesure cet objectif à partir de maintenant.',
  );
  static const goalDelete = Msg('Remove this goal', 'Retirer cet objectif');
  static const goalDeleteAsk = Msg('Remove “{name}”?', 'Retirer « {name} »?'); // [FR self-authored]
  static const goalDeleteBody = Msg(
    'The daily check stops measuring it.',
    'La vérification quotidienne cesse de le mesurer.',
  ); // [FR self-authored]
  static const goalDeleted = Msg('Goal removed.', 'Objectif retiré.'); // [FR self-authored]

  // ── topics ─────────────────────────────────────────────────────────
  static const topicsPurpose = Msg(
    'Things happening in the world that could affect what you own.',
    'Ce qui se passe dans le monde et pourrait toucher vos placements.',
  );
  static const topicsNone = Msg(
    'A topic is something outside your holdings that could move them, like interest rates or the US dollar. Headlines about it show up here.',
    'Un sujet est quelque chose d’extérieur à vos placements qui pourrait les faire bouger, comme les taux d’intérêt ou le dollar américain. Les manchettes à ce sujet s’affichent ici.',
  );
  static const topicStaleOne = Msg(
    '{n} hasn’t been looked at in over 45 days.',
    '{n} n’a pas été revu depuis plus de 45 jours.',
  );
  static const topicStale = Msg(
    '{n} haven’t been looked at in over 45 days.',
    '{n} n’ont pas été revus depuis plus de 45 jours.',
  );
  static const topicAdd = Msg('Add a topic', 'Ajouter un sujet'); // [FR self-authored]
  static const topicEdit = Msg('Edit the topic', 'Modifier le sujet'); // [FR self-authored]
  static const topicKind = Msg('What kind of topic is it?', 'De quel type de sujet s’agit-il?');
  static const topicEffect = Msg('How could it affect you?', 'Comment pourrait-il vous toucher?');
  static const topicNote = Msg('In a few words', 'En quelques mots'); // [FR self-authored]
  static const topicNoteHint = Msg(
    'For example: The Canadian dollar',
    'Par exemple : le dollar canadien',
  ); // [FR self-authored]
  static const topicHoldings = Msg(
    'Which holdings does it touch?',
    'Quels placements touche-t-il?',
  );
  static const topicHoldingsHint = Msg(
    'Optional. Leave all unticked for your whole portfolio.',
    'Facultatif. Ne cochez rien pour tout votre portefeuille.',
  );
  static const topicNoteInvalid = Msg(
    'Keep it under 200 characters.',
    'Gardez-le sous 200 caractères.',
  ); // [FR self-authored]
  static const topicSaved = Msg(
    'Saved. Headlines about this topic show up here after the daily check.',
    'Enregistré. Les manchettes sur ce sujet s’affichent ici après la vérification quotidienne.',
  );
  static const topicLooked = Msg('Mark as looked at', 'Marquer comme revu'); // [FR self-authored]
  static const topicLookedDone = Msg(
    'Marked as looked at today.',
    'Marqué comme revu aujourd’hui.',
  ); // [FR self-authored]
  static const topicLastLooked = Msg('looked at {day}', 'revu le {day}'); // [FR self-authored]
  static const topicDelete = Msg('Remove this topic', 'Retirer ce sujet'); // [FR self-authored]
  static const topicDeleteAsk = Msg(
    'Remove this topic?',
    'Retirer ce sujet?',
  ); // [FR self-authored]
  static const topicDeleteBody = Msg(
    'Headlines about it stop showing up here.',
    'Les manchettes à ce sujet cessent de s’afficher ici.',
  ); // [FR self-authored]
  static const topicDeleted = Msg('Topic removed.', 'Sujet retiré.'); // [FR self-authored]
}
