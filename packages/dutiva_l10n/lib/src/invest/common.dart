// Ported from the Invest web app (dutiva-canada/invest, commit d5d0d4e),
// src/i18n/common.ts `common`: chrome, sign-in, legal and shared feedback.
// Authored French from the web app, not self-authored here. Keep in step
// with the web catalogue; change a string there and here together.

part of '../../invest.dart';

/// Invest's shared message catalogue (the web app's `common`).
abstract final class InvestCommon {
  static const appName = Msg('Dutiva Invest', 'Dutiva Placements');
  static const brief = Msg('Today', 'Aujourd\'hui');
  static const book = Msg('Portfolio', 'Portefeuille');
  static const intelligence = Msg('Check-ups', 'Suivi');
  static const tally = Msg('Tally', 'Tally');
  static const strategies = Msg('Alerts', 'Alertes');
  static const tabHoldings = Msg('Holdings', 'Placements');
  static const tabGoals = Msg('Goals', 'Objectifs');
  static const tabTopics = Msg('Topics', 'Sujets');
  static const orders = Msg('Trades', 'Opérations');
  static const overview = Msg('Overview', 'Aperçu');
  static const mainNav = Msg('Main', 'Principal');
  static const skipToMain = Msg('Skip to the page', 'Aller au contenu de la page');
  static const you = Msg('You', 'Vous');
  static const terms = Msg('Terms', 'Conditions');
  static const privacy = Msg('Privacy', 'Confidentialité');
  static const risk = Msg('Risk', 'Risques');
  static const support = Msg('Support', 'Aide');
  static const signOut = Msg('Sign out', 'Se déconnecter');
  static const dark = Msg('Dark', 'Sombre');
  static const light = Msg('Light', 'Clair');
  static const tagline = Msg(
    'Your portfolio in one place, checked every day, with Tally to help.',
    'Votre portefeuille au même endroit, vérifié chaque jour, avec Tally pour vous aider.',
  );
  static const signInTitle = Msg('Sign in', 'Connexion');
  static const signInBody = Msg(
    'Enter your email to receive a sign-in code. Access is invite-only.',
    'Entrez votre courriel pour recevoir un code. L\'accès est sur invitation seulement.',
  );
  static const email = Msg('Email', 'Courriel');
  static const sendCode = Msg('Send code', 'Envoyer le code');
  static const code = Msg('Code', 'Code');
  static const verify = Msg('Verify', 'Vérifier');
  static const codeSentTo = Msg('Code sent to {email}.', 'Code envoyé à {email}.');
  static const changeEmail = Msg('Use a different email', 'Utiliser un autre courriel');
  static const resendCode = Msg('Send a new code', 'Envoyer un nouveau code');
  static const codeResent = Msg('A new code is on its way.', 'Un nouveau code est en route.');
  static const accessRequired = Msg('Access required', 'Accès requis');
  static const accessRequiredBody = Msg(
    'This app is invite-only. Your account has no access grant yet — ask the owner to add one.',
    'Cette application est sur invitation seulement. Votre compte n\'a pas encore d\'accès — demandez au propriétaire de l\'ajouter.',
  );
  static const accessCheckFailed = Msg('Access check failed', 'La vérification d\'accès a échoué');
  static const accessCheckFailedBody = Msg(
    'The access grant couldn\'t be read — check the connection and try again.',
    'L\'accès n\'a pas pu être vérifié — vérifiez la connexion et réessayez.',
  );
  static const retry = Msg('Retry', 'Réessayer');
  static const askForInvite = Msg(
    'No invite yet? Ask for one',
    'Pas d\'invitation ? Demandez-en une',
  );
  static const disclaimer = Msg(
    'Informational and educational tooling — not investment advice. Dutiva is not a registered dealer or adviser.',
    'Outil d\'information et d\'éducation — ce n\'est pas un conseil en placement. Dutiva n\'est pas un courtier ni un conseiller inscrit.',
  );
  static const loading = Msg('Loading', 'Chargement');
  static const back = Msg('Back', 'Retour');
  static const notFoundTitle = Msg('Page not found', 'Page introuvable');
  static const notFoundBody = Msg(
    'Nothing lives at this address. It may have moved, or the link is mistyped.',
    'Rien ne se trouve à cette adresse. La page a peut-être été déplacée, ou le lien est mal saisi.',
  );
  static const goHome = Msg('Go to Today', 'Aller à Aujourd\'hui');
  static const cancel = Msg('Cancel', 'Annuler');
  static const undo = Msg('Undo', 'Annuler');
  static const dismissNotice = Msg('Close this notice', 'Fermer cet avis');
  static const removed = Msg('Removed: {name}', 'Retiré : {name}');
  static const executeTitle = Msg(
    'Record this trade as done?',
    'Enregistrer cette opération comme faite ?',
  );
  static const executeBody = Msg(
    '{side} {qty} {symbol} at {price}. Your cash and holdings will update. This can\'t be undone.',
    '{side} {qty} {symbol} à {price}. Vos liquidités et vos placements seront mis à jour. Impossible d\'annuler.',
  );
  static const executeConfirm = Msg('Record as done', 'Enregistrer comme faite');
  static const priceNotSet = Msg('the price you enter', 'le prix indiqué');
  static const groupNeedsLook = Msg('Needs a look', 'À revoir');
  static const groupNotChecked = Msg('Not checked yet', 'Pas encore vérifié');
  static const groupAwaiting = Msg('Waiting for your answers', 'En attente de vos réponses');
  static const groupToFinish = Msg('To finish', 'À terminer');
  static const groupOnTrack = Msg('On track', 'En bonne voie');
  static const showOther = Msg('Show the other one', 'Afficher l\'autre');
  static const showOthers = Msg('Show the other {n}', 'Afficher les {n} autres');
  static const showFewer = Msg('Show fewer', 'Afficher moins');
  static const trendAria = Msg(
    'Portfolio value over the last {n} daily checks, from {from} to {to}',
    'Valeur du portefeuille sur les {n} dernières vérifications, de {from} à {to}',
  );
  static const trendRange = Msg('Low {low} · high {high}', 'Bas {low} · haut {high}');
  static const verdictOk = Msg(
    'None of your deal-breakers or early warnings has been reached.',
    'Aucune de vos conditions de rupture ni de vos signaux précoces n\'a été atteinte.',
  );
  static const verdictAwaiting = Msg(
    'Answer its questions to get a first status — the daily check can\'t answer them for you.',
    'Répondez à ses questions pour obtenir un premier statut — la vérification quotidienne ne peut pas y répondre à votre place.',
  );
  static const verdictNotChecked = Msg(
    'The daily check hasn\'t looked at this yet.',
    'La vérification quotidienne ne l\'a pas encore examiné.',
  );
  static const close = Msg('Close', 'Fermer');
  static const more = Msg('More', 'Plus');
  static const next = Msg('Next', 'Suivant');
  static const stepOf = Msg('Step {n} of {total}', 'Étape {n} sur {total}');
  static const askTally = Msg('Ask Tally about this', 'Demander à Tally');
  static const askTallyInstead = Msg('Ask Tally instead', 'Demander plutôt à Tally');
  static const ruleBreak = Msg('Reconsider if', 'Revoir si');
  static const ruleDrift = Msg('Warn me early if', 'M\'avertir tôt si');
  static const ruleAlert = Msg('Tell me when', 'Prévenez-moi quand');
  static const ruleBelow = Msg('falls below', 'passe sous');
  static const ruleAbove = Msg('goes above', 'dépasse');
  static const ruleMeasure = Msg('What to watch', 'Ce qu\'on surveille');
  static const ruleDirection = Msg('Direction', 'Sens');
  static const ruleLevel = Msg('Level', 'Niveau');
  static const ruleToday = Msg('Today it\'s {x}.', 'Aujourd\'hui : {x}.');
  static const ruleNotTrue = Msg('Not true today.', 'Pas vrai aujourd\'hui.');
  static const ruleAlreadyTrue = Msg(
    'This is already true today, so it would go off right away. Choose a different level.',
    'C\'est déjà vrai aujourd\'hui : l\'alerte se déclencherait tout de suite. Choisissez un autre niveau.',
  );
  static const ruleNoToday = Msg(
    'Today\'s number isn\'t known yet.',
    'Le chiffre d\'aujourd\'hui n\'est pas encore connu.',
  );
  static const language = Msg('Language', 'Langue');
  static const themeToggle = Msg('Toggle theme', 'Changer de thème');
  static const toLight = Msg('Switch to light theme', 'Passer au thème clair');
  static const toDark = Msg('Switch to dark theme', 'Passer au thème sombre');
  static const pendingReviews = Msg('need you', 'vous attendent');
  static const notifications = Msg('Notifications', 'Notifications');
  static const noticesOne = Msg('{n} waiting', '{n} en attente');
  static const notices = Msg('{n} waiting', '{n} en attente');
  static const noticeOff = Msg('Off track', 'Hors de cible');
  static const noticeLook = Msg('Needs a look', 'À regarder');
  static const noticeWaiting = Msg('Waiting for your OK', 'En attente de votre accord');
  static const noticesNoneTitle = Msg('You\'re all caught up', 'Tout est à jour');
  static const noticesNoneBody = Msg(
    'An alert, a holding far from its size, a trade or a suggestion from Tally shows up here. Questions wait on Today.',
    'Une alerte, un placement loin de sa taille, une opération ou une suggestion de Tally s\'affiche ici. Les questions attendent dans Aujourd\'hui.',
  );
  static const questionsBadgeOne = Msg('{n} question waiting', '{n} question en attente');
  static const questionsBadge = Msg('{n} questions waiting', '{n} questions en attente');
  static const updateReady = Msg('New version — reload', 'Nouvelle version — recharger');
  static const remove = Msg('remove', 'retirer');
  static const delete = Msg('Remove', 'Retirer');
  static const newsKindEvent = Msg('Event', 'Événement');
  static const newsKindView = Msg('Analysis', 'Analyse');
  static const newsKindMove = Msg('Price move', 'Mouvement de cours');
  static const newsKindFiling = Msg('Filing', 'Dépôt');
  static const newsToday = Msg('Today', 'Aujourd\'hui');
  static const newsYesterday = Msg('Yesterday', 'Hier');
  static const newsUndated = Msg('Undated', 'Non datées');
  static const newsMoreOne = Msg('{n} more headline — show', '{n} autre manchette — afficher');
  static const newsMore = Msg('{n} more headlines — show', '{n} autres manchettes — afficher');
  static const newsLess = Msg('Show fewer headlines', 'Réduire les manchettes');
  static const newsMute = Msg('Hide {source} headlines', 'Masquer les manchettes de {source}');
  static const newsRowMore = Msg('More for this story', 'Plus pour cette manchette');
  static const newsHidNote = Msg(
    '{source} headlines are hidden.',
    'Les manchettes de {source} sont masquées.',
  );
  static const newsNoBusiness = Msg(
    'No stories about the business right now.',
    'Aucune manchette sur l\'entreprise pour l\'instant.',
  );
  static const newsPriceMoves = Msg('Price moves', 'Mouvements de cours');
  static const newsPriceMovesNote = Msg(
    'Stories mostly about the price. Your check-up watches the business.',
    'Des manchettes surtout sur le cours. Votre suivi surveille l\'entreprise.',
  );
  static const newsPriceShowOne = Msg('Show 1 price story', 'Afficher 1 manchette sur le cours');
  static const newsPriceShow = Msg(
    'Show {n} price stories',
    'Afficher {n} manchettes sur le cours',
  );
  static const newsMuted = Msg('Muted:', 'Masquées :');
  static const newsManageMutes = Msg('Manage on You', 'Gérer dans Vous');
  static const newsPaywalledHiddenOne = Msg(
    '{n} subscription-only headline hidden — show',
    '{n} manchette de source payante masquée — afficher',
  );
  static const newsPaywalledHidden = Msg(
    '{n} subscription-only headlines hidden — show',
    '{n} manchettes de sources payantes masquées — afficher',
  );
  static const newsPaywalledShown = Msg(
    'Subscription-only sources shown — hide',
    'Sources payantes affichées — masquer',
  );
  static const newsPaywalledSources = Msg(
    'Subscription-only sources: {sources}',
    'Sources payantes : {sources}',
  );
  static const newsViaTheme = Msg('via {theme}', 'via {theme}');
  static const newsThirdParty = Msg(
    'Headlines from other sites, word for word. Dutiva doesn\'t choose them.',
    'Manchettes d\'autres sites, telles quelles. Dutiva ne les choisit pas.',
  );
}
