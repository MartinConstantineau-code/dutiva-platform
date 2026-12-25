// Ported from the Invest web app (dutiva-canada/invest): Trades' words
// (src/surfaces/trades/messages.ts), the out-of-plan protocol and the
// guardrails (docs/CHARTER.md A8.2–A8.4, D34), and the portfolio tools
// (src/surfaces/portfolio/messages.ts). Authored French from the web app
// unless marked [FR self-authored]. Keep in step with the web catalogue.

part of '../../invest.dart';

/// What Trades says: every trade from draft to done, the Charter's pause,
/// the watchlist, recurring contributions and "what if prices moved?".
abstract final class InvestTrades {
  // ── the screen ─────────────────────────────────────────────────────
  static const title = Msg('Trades', 'Opérations'); // [FR self-authored]
  static const subLine = Msg(
    'Trades waiting for you. Nothing happens on its own.',
    'Opérations en attente. Rien ne se fait tout seul.',
  );
  static const waiting = Msg('Waiting for your OK', 'En attente de votre accord');
  static const approved = Msg('Approved, not done yet', 'Approuvées, pas encore faites');
  static const done = Msg('Done', 'Faites');
  static const closed = Msg('Closed', 'Fermées');
  static const sumWaitingOne = Msg(
    '{n} trade is waiting for your OK.',
    '{n} opération attend votre accord.',
  );
  static const sumWaiting = Msg(
    '{n} trades are waiting for your OK.',
    '{n} opérations attendent votre accord.',
  );
  static const sumEndingOne = Msg('{n} ends soon.', '{n} se termine bientôt.');
  static const sumEnding = Msg('{n} end soon.', '{n} se terminent bientôt.');
  static const sumQueuedOne = Msg(
    '{n} approved trade is ready when you are.',
    '{n} opération approuvée est prête quand vous l’êtes.',
  );
  static const sumQueued = Msg(
    '{n} approved trades are ready when you are.',
    '{n} opérations approuvées sont prêtes quand vous l’êtes.',
  );
  static const sumNothing = Msg('Nothing is waiting for you.', 'Rien ne vous attend.');
  static const showAll = Msg('Show all {n}', 'Tout afficher ({n})');
  static const empty = Msg('No trades', 'Aucune opération');
  static const emptyBody = Msg(
    'Trades from your alerts and Tally wait here for you to review.',
    'Les opérations de vos alertes et de Tally attendent ici que vous les revoyiez.',
  );
  static const review = Msg('Review', 'Revoir');
  static const open = Msg('Open', 'Ouvrir');

  // ── one trade ──────────────────────────────────────────────────────
  static const buyName = Msg('Buy {qty} {name}', 'Acheter {qty} {name}'); // [FR self-authored]
  static const sellName = Msg('Sell {qty} {name}', 'Vendre {qty} {name}'); // [FR self-authored]
  static const approve = Msg('Approve for later', 'Approuver pour plus tard');
  static const execute = Msg('I made this trade', 'J’ai fait cette opération');
  static const confirmLive = Msg('Record real trade', 'Enregistrer l’opération réelle');
  static const confirmPractice = Msg(
    'Record practice trade',
    'Enregistrer l’opération simulée',
  ); // [FR self-authored]
  static const confirmBody = Msg(
    '{name} at {price}. This records it in your portfolio; it doesn’t place anything at your broker.',
    '{name} à {price}. Ceci l’inscrit dans votre portefeuille; rien n’est passé chez votre courtier.',
  ); // [FR self-authored]
  static const confirmBodyAsked = Msg(
    '{name} at the price asked. This records it in your portfolio; it doesn’t place anything at your broker.',
    '{name} au prix demandé. Ceci l’inscrit dans votre portefeuille; rien n’est passé chez votre courtier.',
  ); // [FR self-authored]
  static const sleepOnIt = Msg('Sleep on it', 'Prendre le temps d’y penser'); // [FR self-authored]
  static const sleptOn = Msg(
    'It waits here. Nothing happens on its own.',
    'Elle attend ici. Rien ne se fait tout seul.',
  ); // [FR self-authored]
  static const recorded = Msg(
    'Recorded. Your portfolio is up to date.',
    'Enregistrée. Votre portefeuille est à jour.',
  ); // [FR self-authored]
  static const approvedNote = Msg(
    'Approved. It waits until you record it.',
    'Approuvée. Elle attend que vous l’enregistriez.',
  ); // [FR self-authored]
  static const cancelTrade = Msg('Cancel this trade', 'Annuler cette opération');
  static const cancelBody = Msg(
    'It moves to Closed. Nothing was placed at your broker.',
    'Elle passe dans Fermées. Rien n’a été passé chez votre courtier.',
  ); // [FR self-authored]
  static const keepTrade = Msg('Keep it', 'La garder'); // [FR self-authored]
  static const cancelled = Msg('Trade cancelled: {name}', 'Opération annulée : {name}');
  static const humanOnly = Msg(
    'Only you can make a trade, at your broker. The app suggests, you decide.',
    'Une opération ne se fait que par vous, chez votre courtier. L’application propose, vous décidez.',
  );
  static const fills = Msg('How it went through', 'Comment elle s’est faite');
  static const fillPrice = Msg('Price you got', 'Prix obtenu');
  static const fillPriceHint = Msg(
    'Leave empty to use the price asked.',
    'Laissez vide pour utiliser le prix demandé.',
  );
  static const priceAsked = Msg('Price asked', 'Prix demandé');
  static const limitPrice = Msg('Price limit', 'Prix limite'); // [FR self-authored]
  static const qty = Msg('How many', 'Combien');
  static const vwap = Msg('Average price', 'Prix moyen');
  static const account = Msg('Account', 'Compte'); // [FR self-authored]
  static const modePaper = Msg('practice', 'simulée');
  static const modeLive = Msg('real', 'réelle');
  static const typeMarket = Msg('market price', 'prix du marché');
  static const typeLimit = Msg('price limit', 'prix limite');
  static const expiring = Msg('ends soon', 'expire bientôt');
  static const expiringLine = Msg(
    'It ends soon if you don’t act on it.',
    'Elle se termine bientôt si vous ne faites rien.',
  );
  static const ago = Msg('drafted {when}', 'préparée {when}');
  static const fromAlert = Msg(
    'Your alert “{name}” suggested this trade.',
    'Votre alerte « {name} » a proposé cette opération.',
  );
  static const fromAlertUnknown = Msg(
    'One of your alerts suggested this trade.',
    'Une de vos alertes a proposé cette opération.',
  );
  static const noteImport = Msg(
    'A past trade you added.',
    'Une opération passée que vous avez ajoutée.',
  );
  static const noteRebalance = Msg(
    'Drafted to move this back toward {pct} of your portfolio.',
    'Préparée pour revenir vers {pct} de votre portefeuille.',
  );
  static const fromYou = Msg(
    'A trade drafted for you to review.',
    'Une opération préparée pour vous.',
  );
  static const failed = Msg(
    'It didn’t go through: {step}. Nothing changed in your portfolio.',
    'Elle n’est pas passée : {step}. Rien n’a changé dans votre portefeuille.',
  ); // [FR self-authored]
  static const offline = Msg(
    'Trades go to the server right away, so they need a connection. Try again once you’re online.',
    'Les opérations vont tout de suite au serveur : il faut une connexion. Réessayez une fois en ligne.',
  ); // [FR self-authored]

  // ── drafting one ───────────────────────────────────────────────────
  static const draftTrade = Msg('Draft a trade', 'Préparer une opération'); // [FR self-authored]
  static const draftHint = Msg(
    'It waits for your OK. Nothing happens at your broker.',
    'Elle attend votre accord. Rien ne se passe chez votre courtier.',
  ); // [FR self-authored]
  static const symbol = Msg('Ticker', 'Symbole'); // [FR self-authored]
  static const symbolHint = Msg('For example XEQT.TO', 'Par exemple XEQT.TO'); // [FR self-authored]
  static const assetClass = Msg('Kind', 'Type'); // [FR self-authored]
  static const classStock = Msg('Stock', 'Action'); // [FR self-authored]
  static const classFund = Msg('Fund (ETF)', 'Fonds (FNB)'); // [FR self-authored]
  static const classCrypto = Msg('Crypto', 'Crypto'); // [FR self-authored]
  static const classBond = Msg('Bond', 'Obligation'); // [FR self-authored]
  static const side = Msg('Buy or sell', 'Achat ou vente'); // [FR self-authored]
  static const sideBuy = Msg('Buy', 'Achat'); // [FR self-authored]
  static const sideSell = Msg('Sell', 'Vente'); // [FR self-authored]
  static const mode = Msg('Real or practice', 'Réelle ou simulée'); // [FR self-authored]
  static const modeLiveLabel = Msg('Real', 'Réelle'); // [FR self-authored]
  static const modePaperLabel = Msg('Practice', 'Simulée'); // [FR self-authored]
  static const orderType = Msg('Price', 'Prix'); // [FR self-authored]
  static const typeMarketLabel = Msg('Market', 'Marché'); // [FR self-authored]
  static const typeLimitLabel = Msg('Limit', 'Limite'); // [FR self-authored]
  static const noteField = Msg('Note (optional)', 'Note (facultatif)'); // [FR self-authored]
  static const save = Msg('Save', 'Enregistrer'); // [FR self-authored]
  static const cancel = Msg('Cancel', 'Annuler'); // [FR self-authored]
  static const drafted = Msg(
    'Drafted. It waits for your OK.',
    'Préparée. Elle attend votre accord.',
  ); // [FR self-authored]

  // ── recording something already done ──────────────────────────────
  static const recordSomething = Msg(
    'Record something done',
    'Inscrire quelque chose de fait',
  ); // [FR self-authored]
  static const pastTrade = Msg('A past trade', 'Une opération passée'); // [FR self-authored]
  static const pastTradeHint = Msg(
    'A trade you already made at your broker.',
    'Une opération déjà faite chez votre courtier.',
  ); // [FR self-authored]
  static const filledOn = Msg(
    'Day (YYYY-MM-DD, empty for today)',
    'Jour (AAAA-MM-JJ, vide pour aujourd’hui)',
  ); // [FR self-authored]
  static const price = Msg('Price per unit', 'Prix par unité'); // [FR self-authored]
  static const dividend = Msg('A dividend', 'Un dividende'); // [FR self-authored]
  static const dividendAmount = Msg('Amount paid', 'Montant versé'); // [FR self-authored]
  static const split = Msg('A split', 'Un fractionnement'); // [FR self-authored]
  static const splitRatio = Msg(
    'New units for each one held (2 for 2-for-1, 0.1 for 1-for-10)',
    'Nouvelles unités pour chacune détenue (2 pour 2 pour 1, 0,1 pour 1 pour 10)',
  ); // [FR self-authored]
  static const holding = Msg('Holding', 'Placement'); // [FR self-authored]
  static const noHoldings = Msg(
    'Nothing held yet. A dividend or split is recorded on a holding.',
    'Aucun placement pour l’instant. Un dividende ou un fractionnement s’inscrit sur un placement.',
  ); // [FR self-authored]
  static const recordedSomething = Msg('Recorded.', 'Inscrit.'); // [FR self-authored]

  // ── the Charter's pause (A8.2, D34) ────────────────────────────────
  static const outOfPlanFlag = Msg('Outside your plan', 'Hors de votre plan');
  static const oopTitle = Msg(
    'This trade is outside your plan',
    'Cette opération sort de votre plan',
  );
  static const oopTier = Msg(
    '{name} would be {after} of your portfolio. Your Charter lets new money take it to {limit}.',
    '{name} représenterait {after} de votre portefeuille. Votre charte permet d’y investir jusqu’à {limit}.',
  );
  static const oopUnchecked = Msg(
    '{name} has no check-up that’s on track.',
    '{name} n’a pas de suivi en bonne voie.',
  );
  static const oopDrawdown = Msg(
    'Your portfolio is {pct} below its high — you wrote down what you’d do at this drop.',
    'Votre portefeuille est à {pct} sous son sommet — vous avez écrit ce que vous feriez à cette baisse.',
  );
  static const oopWords = Msg('In your own words', 'Dans vos propres mots');
  static const oopReason = Msg(
    'Why go ahead anyway? At least {n} words.',
    'Pourquoi aller de l’avant quand même? Au moins {n} mots.',
  );
  static const oopCount = Msg('{n} of {min} words', '{n} mots sur {min}');
  static const oopExpected = Msg(
    'What do you expect to happen? (optional)',
    'À quoi vous attendez-vous? (facultatif)',
  );
  static const oopStart = Msg(
    'Start the wait, then decide',
    'Commencer l’attente, puis décider',
  ); // [FR self-authored]
  static const oopStartHint = Msg(
    'Your Charter asks for a pause on trades outside the plan. Nothing happens until you come back and record it.',
    'Votre charte demande une pause pour les opérations hors plan. Rien ne se passe avant que vous reveniez l’enregistrer.',
  );
  static const oopWaiting = Msg(
    'You can record this trade from {date}. Come back then — or cancel it.',
    'Vous pourrez enregistrer cette opération à partir du {date}. Revenez à ce moment — ou annulez-la.',
  );
  static const oopReady = Msg(
    'Your wait is over. Recording it now logs it in your Charter as an out-of-plan trade.',
    'Votre attente est terminée. L’enregistrer maintenant l’inscrit dans votre charte comme opération hors plan.',
  );
  static const oopYourReason = Msg('Your reason', 'Votre raison');
  static const oopStarted = Msg(
    'Your wait has started. You can record this trade from {date}.',
    'Votre attente a commencé. Vous pourrez enregistrer cette opération à partir du {date}.',
  );
  static const glassTitle = Msg(
    'You set this rule. Going ahead anyway is fine; tell yourself why.',
    'Vous avez posé cette règle. Aller de l’avant quand même se peut — dites-vous pourquoi.',
  );
  static const glassMonthly = Msg(
    'You’ve already made {used} out-of-plan trades this month — your Charter caps them at {limit}.',
    'Vous avez déjà fait {used} opérations hors plan ce mois-ci — votre charte les plafonne à {limit}.',
  );
  static const glassMomentum = Msg(
    '{name} is up {rose} in {days} days — you set a rule against buying right after a run like that.',
    '{name} a monté de {rose} en {days} jours — vous avez posé une règle contre l’achat juste après une envolée pareille.',
  );
  static const glassMomentumUnknown = Msg(
    'No recent price history for {name} — your momentum rule can’t be checked, so the trade waits.',
    'Pas d’historique de prix récent pour {name} — votre règle sur l’élan ne peut pas être vérifiée, donc l’opération attend.',
  );
  static const glassHeadline = Msg(
    'News about {name} landed within the last {h} hours — you set a rule against trading on fresh headlines.',
    'Une nouvelle sur {name} est sortie dans les dernières {h} heures — vous avez posé une règle contre les opérations sur nouvelle fraîche.',
  );
  static const glassQuiet = Msg(
    'It’s between {from} and {to} — your quiet hours.',
    'Il est entre {from} et {to} — vos heures de calme.',
  );
  static const glassLogged = Msg(
    'Going ahead logs it in your Charter’s decision log — it counts like an out-of-plan trade.',
    'Aller de l’avant l’inscrit au journal de décisions de votre charte — ça compte comme une opération hors plan.',
  );
  static const glassGo = Msg('Go ahead anyway', 'Aller de l’avant quand même');

  // ── the watchlist ──────────────────────────────────────────────────
  static const watchlist = Msg('Watchlist', 'Liste de surveillance'); // [FR self-authored]
  static const watchlistEmpty = Msg(
    'Nothing watched. Add a ticker to see its price here.',
    'Rien en suivi. Ajoutez un symbole pour voir son prix ici.',
  ); // [FR self-authored]
  static const watchAdd = Msg('Watch a ticker', 'Suivre un symbole'); // [FR self-authored]
  static const watchRemove = Msg(
    'Stop watching {name}',
    'Ne plus suivre {name}',
  ); // [FR self-authored]
  static const held = Msg('Held', 'Détenu'); // [FR self-authored]
  static const noPrice = Msg('No price yet', 'Pas encore de prix'); // [FR self-authored]

  // ── row sync ───────────────────────────────────────────────────────
  static const rowRefused = Msg(
    'The server didn’t keep this {place}: {reason}',
    'Le serveur n’a pas gardé ce changement ({place}) : {reason}',
  ); // [FR self-authored]
  static const rowRefusedWatchlist = Msg(
    'watchlist change',
    'changement de suivi',
  ); // [FR self-authored]
  static const rowRefusedRecurring = Msg(
    'recurring contribution change',
    'changement de cotisation récurrente',
  ); // [FR self-authored]
  static const rowRefusedScenario = Msg(
    'saved “what if” change',
    'changement d’« et si » gardé',
  ); // [FR self-authored]
  static const rowRefusedDismiss = Msg('Dismiss', 'Retirer'); // [FR self-authored]

  // ── recurring contributions ────────────────────────────────────────
  static const recurring = Msg(
    'Recurring contributions',
    'Cotisations récurrentes',
  ); // [FR self-authored]
  static const recurringEmpty = Msg(
    'None set. A recurring contribution adds cash to an account on its day.',
    'Aucune. Une cotisation récurrente ajoute de l’argent à un compte à sa date.',
  ); // [FR self-authored]
  static const recurringAdd = Msg(
    'Add a contribution',
    'Ajouter une cotisation',
  ); // [FR self-authored]
  static const recurringLine = Msg(
    '{amount} {cadence}, next on {date}',
    '{amount} {cadence}, prochaine le {date}',
  ); // [FR self-authored]
  static const weekly = Msg('every week', 'chaque semaine'); // [FR self-authored]
  static const monthly = Msg('every month', 'chaque mois'); // [FR self-authored]
  static const weeklyLabel = Msg('Weekly', 'Hebdomadaire'); // [FR self-authored]
  static const monthlyLabel = Msg('Monthly', 'Mensuelle'); // [FR self-authored]
  static const amount = Msg('Amount', 'Montant'); // [FR self-authored]
  static const firstDay = Msg(
    'First day (YYYY-MM-DD, empty for today)',
    'Premier jour (AAAA-MM-JJ, vide pour aujourd’hui)',
  ); // [FR self-authored]
  static const nextDay = Msg(
    'Next day (YYYY-MM-DD, empty to keep it)',
    'Prochain jour (AAAA-MM-JJ, vide pour le garder)',
  ); // [FR self-authored]
  static const paused = Msg('Paused', 'En pause'); // [FR self-authored]
  static const recurringOn = Msg('On', 'Active'); // [FR self-authored]
  static const recurringStop = Msg(
    'Stop this contribution',
    'Arrêter cette cotisation',
  ); // [FR self-authored]

  // ── what if prices moved? ──────────────────────────────────────────
  static const whatIf = Msg(
    'What if prices moved?',
    'Et si les prix bougeaient?',
  ); // [FR self-authored]
  static const whatIfHint = Msg(
    'Replayed on this device on your last prices. Nothing is sent, and nothing changes.',
    'Rejoué sur cet appareil avec vos derniers prix. Rien n’est envoyé, et rien ne change.',
  ); // [FR self-authored]
  static const presetAll = Msg('Everything {pct}', 'Tout {pct}'); // [FR self-authored]
  static const whatIfResult = Msg(
    'Your portfolio would go from {before} to {after} ({change}).',
    'Votre portefeuille passerait de {before} à {after} ({change}).',
  ); // [FR self-authored]
  static const whatIfUnknown = Msg(
    'Some prices or exchange rates are missing, so there’s no total.',
    'Il manque des prix ou des taux de change : pas de total.',
  ); // [FR self-authored]
  static const saveScenario = Msg(
    'Keep this “what if”',
    'Garder ce « et si »',
  ); // [FR self-authored]
  static const scenarioName = Msg('Name', 'Nom'); // [FR self-authored]
  static const scenarios = Msg('Kept “what ifs”', '« Et si » gardés'); // [FR self-authored]
  static const scenarioRun = Msg('Run {name}', 'Lancer {name}'); // [FR self-authored]
  static const scenarioForget = Msg('Forget {name}', 'Oublier {name}'); // [FR self-authored]

  // ── this year's gains ──────────────────────────────────────────────
  static const gains = Msg(
    'This year’s gains on sales',
    'Gains de l’année sur les ventes',
  ); // [FR self-authored]
  static const gainsHint = Msg(
    'Each sale against what a unit had cost, as a CSV for your records or your accountant. The year follows this device’s current time zone; check it before relying on the export.',
    'Chaque vente par rapport au coût d’une unité, en CSV pour vos dossiers ou votre comptable. L’année suit le fuseau horaire actuel de cet appareil. Vérifiez-le avant d’utiliser l’export.',
  ); // [FR self-authored]
  static const gainsExport = Msg('Share the CSV', 'Partager le CSV'); // [FR self-authored]
  static const gainsNone = Msg(
    'No sales recorded this year.',
    'Aucune vente inscrite cette année.',
  ); // [FR self-authored]
  static const gainsZoneDevice = Msg(
    'Year zone: this device',
    'Fuseau de l’année : cet appareil',
  ); // [FR self-authored]
  static const gainsZoneNamed = Msg(
    'Year zone: {zone}',
    'Fuseau de l’année : {zone}',
  ); // [FR self-authored]
  static const gainsZoneTitle = Msg(
    'Which zone chooses the year',
    'Quel fuseau choisit l’année',
  ); // [FR self-authored]
  static const gainsZoneBody = Msg(
    'A sale counts in the year it happens in one IANA time zone. This device’s zone is the default. Name another, for example America/Toronto, when your records or your accountant follow it. The choice applies to this export only and is never stored.',
    'Une vente compte dans l’année où elle a lieu dans un fuseau horaire IANA. Celui de cet appareil est le défaut. Nommez-en un autre, par exemple America/Toronto, si vos dossiers ou votre comptable le suivent. Le choix vaut pour cet export seulement et n’est jamais conservé.',
  ); // [FR self-authored]
  static const gainsZoneField = Msg('IANA time zone', 'Fuseau horaire IANA'); // [FR self-authored]
  static const gainsZoneUseDevice = Msg(
    'Use this device',
    'Utiliser cet appareil',
  ); // [FR self-authored]
  static const gainsZoneUseNamed = Msg('Use this zone', 'Utiliser ce fuseau'); // [FR self-authored]
  static const gainsZoneInvalid = Msg(
    'This zone name is not recognized; the export was not shared.',
    'Ce nom de fuseau n’est pas reconnu. L’export n’a pas été partagé.',
  ); // [FR self-authored]
}
