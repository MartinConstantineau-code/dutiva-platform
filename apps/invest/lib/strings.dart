// Invest's user-facing strings, as { en, fr } pairs. Screens read every
// string through S.
//
// Where the web app already says the same thing, S points at the ported
// catalogue (package:dutiva_l10n/invest.dart), whose French is authored.
// What the watch says too points at InvestLedger, in the same package, so
// tool/gen_strings.dart can write it out for native clients. The rest is
// native-only: the sync queue, cancelling, the device's copy. That French,
// InvestLedger's included, is [FR self-authored]: review before release.
//
// Words follow Invest's shared vocabulary (docs/EXPERIENCE.md, section 4):
// "portfolio", never "book". test/strings_test.dart enforces it.

import 'package:dutiva_l10n/invest.dart';

abstract final class S {
  // The app lock [FR self-authored].
  static const lockSwitch = Msg(
    'Lock with Face ID, fingerprint or passcode',
    'Verrouiller avec Face ID, l’empreinte ou le code',
  );
  static const lockHint = Msg(
    'Asked when the app opens and when you come back to it. Your device checks it; the app never sees it.',
    'Demandé à l’ouverture et à votre retour dans l’application. Votre appareil le vérifie; l’application ne le voit jamais.',
  );
  static const locked = Msg('Dutiva Invest is locked', 'Dutiva Placements est verrouillée');
  static const unlock = Msg('Unlock', 'Déverrouiller');
  static const unlockReason = Msg('Unlock Dutiva Invest', 'Déverrouiller Dutiva Placements');

  static const appName = InvestCommon.appName;

  // The five destinations, in the web's words where it has them.
  static const todayTab = InvestCommon.brief;
  // The bottom bar has five narrow destinations; French uses the standard
  // abbreviation there while titles and wide navigation keep the full word.
  static const todayNav = Msg('Today', 'Auj.'); // [FR self-authored]
  static const portfolioTab = InvestCommon.book;
  static const checkupsTab = InvestCommon.intelligence;
  static const tallyTab = InvestCommon.tally;
  static const youTab = Msg('Your plan', 'Votre plan'); // [FR self-authored]

  // Today and the money check-in (ADR-0013) [FR self-authored]. French
  // feelings are nouns, so they read the same for anyone.
  static const checkinKicker = Msg('Before the numbers', 'Avant les chiffres');
  static const checkinQuestion = Msg(
    'How do you feel about money today?',
    'Comment vous sentez-vous face à l’argent aujourd’hui?',
  );
  static const checkinHint = Msg(
    'One tap. It only changes how Today looks for you, and it stays on this device.',
    'Un seul geste. Il change seulement l’affichage d’Aujourd’hui pour vous, et il reste sur cet appareil.',
  );
  static const feelSettled = Msg('Settled', 'Au calme');
  static const feelUneasy = Msg('A bit uneasy', 'Un peu d’inquiétude');
  static const feelAnxious = Msg('Anxious', 'De l’anxiété');
  static const feelSkip = Msg('Skip for today', 'Passer pour aujourd’hui');
  static const replySettled = Msg(
    'Good. Here is today, as usual.',
    'Bien. Voici votre journée, comme d’habitude.',
  );
  static const replyUneasy = Msg(
    'Noted. Your plan is unchanged, and anything else can wait.',
    'C’est noté. Votre plan n’a pas changé, et le reste peut attendre.',
  );
  static const replyAnxious = Msg(
    'Thanks for saying so. Amounts are hidden today, and nothing needs a decision today. Your plan is unchanged.',
    'Merci de le dire. Les montants sont masqués aujourd’hui, et rien n’exige une décision aujourd’hui. Votre plan n’a pas changé.',
  );
  static const replySkipped = Msg('Skipped for today.', 'Passé pour aujourd’hui.');
  static const showAmountsAnyway = Msg('Show amounts anyway', 'Afficher les montants quand même');
  static const changeAnswer = Msg('Change my answer', 'Changer ma réponse');
  static const amountHidden = Msg('Amount hidden', 'Montant masqué');
  static const agentQuestionBodyInvest = Msg(
    'You can change this at any time in Your plan.',
    'Vous pouvez changer ce choix en tout temps dans Votre plan.',
  );
  static const nextStepKicker = Msg('Your one next step', 'Votre prochaine étape');
  static const nextStepWaitingOne = Msg(
    'One item is waiting for your approval in Tally.',
    'Un élément attend votre approbation dans Tally.',
  );
  static const nextStepWaitingSome = Msg(
    'Some items are waiting for your approval in Tally.',
    'Des éléments attendent votre approbation dans Tally.',
  );
  static const nextStepWaiting = Msg(
    '{n} items are waiting for your approval in Tally.',
    '{n} éléments attendent votre approbation dans Tally.',
  );
  static const openTally = Msg('Open Tally', 'Ouvrir Tally');
  static const nextStepChecksOne = Msg(
    '1 check-up question is ready today. Answer it below.',
    '1 question de suivi est prête aujourd’hui. Répondez-y ci-dessous.',
  );
  static const nextStepChecksMany = Msg(
    '{n} check-up questions are ready today. Start with the first one below.',
    '{n} questions de suivi sont prêtes aujourd’hui. Commencez par la première ci-dessous.',
  );
  static const nextStepChecksSome = Msg(
    'Some check-up questions are ready today. Start with the first one below.',
    'Des questions de suivi sont prêtes aujourd’hui. Commencez par la première ci-dessous.',
  );
  static const nextStepNone = Msg(
    'Nothing needs your attention today.',
    'Rien n’a besoin de votre attention aujourd’hui.',
  );
  static const nextStepDoneToday = Msg(
    'Nothing else needs your attention today.',
    'Rien d’autre n’a besoin de votre attention aujourd’hui.',
  );
  static const nextStepRestTomorrow = Msg(
    'The remaining questions can wait until tomorrow.',
    'Les autres questions peuvent attendre demain.',
  );
  static const caughtUp = Msg(
    'Everything here is done. This list ends here.',
    'Tout est terminé ici. Cette liste s’arrête ici.',
  );
  static const referenceTitle = Msg('Portfolio reference', 'Référence du portefeuille');
  // Today's questions: the small daily budget of business checks, oldest
  // first, answered in place [FR self-authored].
  static const questionsKicker = Msg('Questions for you', 'Questions pour vous');
  static const questionsProgress = Msg(
    'Question {n} of {total} today',
    'Question {n} sur {total} aujourd’hui',
  );
  static const questionsProgressWords = Msg(
    'One question at a time today',
    'Une question à la fois aujourd’hui',
  );
  static const questionsLater = Msg(
    '{n} more can wait until tomorrow.',
    '{n} autres peuvent attendre demain.',
  );
  static const questionsLaterWords = Msg(
    'More can wait until tomorrow.',
    'D’autres peuvent attendre demain.',
  );
  static const checksWaitingSome = Msg(
    'Some check-up questions are waiting for your answer.',
    'Des questions de suivi attendent votre réponse.',
  );
  static const questionsDoneToday = Msg(
    'That’s enough for today. The rest can wait until tomorrow.',
    'C’est assez pour aujourd’hui. Les autres peuvent attendre demain.',
  );
  // Headlines (phase 7). The web's words where it has them; the rest is
  // native only [FR self-authored].
  static const newsManage = Msg('Manage in Your plan', 'Gérer dans Votre plan');
  static const newsShowPaywalled = Msg(
    'Show subscription-only sources',
    'Afficher les sources payantes',
  );
  static const newsShowPaywalledHint = Msg(
    'For sources you subscribe to. On this device only.',
    'Pour les sources payantes auxquelles vous avez accès. Sur cet appareil seulement.',
  );

  // Tally [FR self-authored].
  static const tallyIntro = Msg(
    'Tally proposes; you decide. Her drafts wait here until you say yes.',
    'Tally propose; vous décidez. Ses ébauches attendent ici votre accord.',
  );

  // Where Tally thinks (ADR-0015, ADR-0018) [FR self-authored].
  static const brainTitle = Msg('Where Tally thinks', 'Où Tally réfléchit');
  static const brainIntro = Msg(
    'Choose where Tally’s answers are written. This choice is for this device only.',
    'Choisissez où les réponses de Tally sont écrites. Ce choix vaut pour cet appareil seulement.',
  );
  static const brainDutiva = Msg('Dutiva', 'Dutiva');
  static const brainDutivaHint = Msg(
    'Dutiva’s servers. Live quotes and news, and your conversations on every device.',
    'Les serveurs de Dutiva. Cours en direct et nouvelles, et vos conversations sur tous vos appareils.',
  );
  static const brainDevice = Msg('This device', 'Cet appareil');
  static const brainDeviceHint = Msg(
    'A model on this phone or computer. Nothing you type leaves it.',
    'Un modèle sur ce téléphone ou cet ordinateur. Rien de ce que vous tapez n’en sort.',
  );
  static const brainDeviceNone = Msg(
    'Not available on this device yet.',
    'Pas encore offert sur cet appareil.',
  );
  static const brainOwn = Msg('Your own model', 'Votre propre modèle');
  static const brainOwnHint = Msg(
    'On your computer or home network, or a provider with your own key.',
    'Sur votre ordinateur ou votre réseau, ou chez un fournisseur avec votre propre clé.',
  );
  static const brainLocalNote = Msg(
    'With this device or your own model, conversations stay on this device only, and Tally sees your portfolio as of the last sync, without live quotes or news. Her answers aren’t checked by Dutiva’s servers. Informational, not investment advice, on every model.',
    'Avec cet appareil ou votre propre modèle, les conversations restent sur cet appareil seulement, et Tally voit votre portefeuille à la dernière synchronisation, sans cours en direct ni nouvelles. Ses réponses ne sont pas vérifiées par les serveurs de Dutiva. Information, pas conseil en placement, avec tout modèle.',
  );
  static const deviceSetupTitle = Msg('A model on this device', 'Un modèle sur cet appareil');
  static const deviceBuiltInReady = Msg(
    '{name} is ready on this device.',
    '{name} est prêt sur cet appareil.',
  );
  static const deviceBuiltInGet = Msg('Get {name}', 'Obtenir {name}');
  static const deviceBuiltInGetting = Msg(
    '{name} is getting ready. It can take a few minutes.',
    '{name} se prépare. Cela peut prendre quelques minutes.',
  );
  static const deviceGemmaReady = Msg('{name} is on this device.', '{name} est sur cet appareil.');
  static const deviceGemmaGet = Msg('Download {name} ({size})', 'Télécharger {name} ({size})');
  static const deviceGemmaHint = Msg(
    'Google’s open model, downloaded once from Hugging Face and kept on this device. Use Wi-Fi: it’s large.',
    'Le modèle ouvert de Google, téléchargé une fois depuis Hugging Face et gardé sur cet appareil. Utilisez le Wi-Fi : il est volumineux.',
  );
  static const deviceGemmaToken = Msg(
    'Your Hugging Face token (optional)',
    'Votre jeton Hugging Face (facultatif)',
  );
  static const deviceGemmaTokenHint = Msg(
    'Only needed if Hugging Face asks for it. Sent only to Hugging Face, never kept.',
    'Nécessaire seulement si Hugging Face le demande. Envoyé seulement à Hugging Face, jamais gardé.',
  );
  static const deviceGemmaRemove = Msg('Remove {name}', 'Retirer {name}');
  static const deviceGemmaRemoveAsk = Msg(
    'Remove {name} from this device? If Tally thinks here, choose another place for her to think. Your conversations stay.',
    'Retirer {name} de cet appareil? Si Tally réfléchit ici, choisissez un autre endroit où elle réfléchira. Vos conversations restent.',
  );
  static const deviceGemmaWifiOnly = Msg(
    'Download on Wi-Fi only',
    'Télécharger en Wi-Fi seulement',
  );
  static const deviceGemmaDownloading = Msg(
    'Downloading: {done} of {total}',
    'Téléchargement : {done} sur {total}',
  );
  static const deviceGemmaWaiting = Msg(
    'Waiting for Wi-Fi or a connection. It picks up where it left off.',
    'En attente du Wi-Fi ou d’une connexion. Le téléchargement reprendra là où il s’est arrêté.',
  );
  static const deviceGemmaChecking = Msg(
    'Checking the download…',
    'Vérification du téléchargement…',
  );
  static const deviceGemmaStop = Msg('Stop the download', 'Arrêter le téléchargement');
  static const deviceGemmaNoMemory = Msg(
    'This device has less memory than {name} needs.',
    'Cet appareil a moins de mémoire que ce dont {name} a besoin.',
  );
  static const deviceGemmaNoRoom = Msg(
    'This device needs more free space to download {name}.',
    'Cet appareil doit avoir plus d’espace libre pour télécharger {name}.',
  );
  static const deviceShareModels = Msg(
    'Share downloaded models with my other Dutiva apps',
    'Partager les modèles téléchargés avec mes autres applications Dutiva',
  ); // [FR self-authored]
  static const deviceShareModelsHint = Msg(
    'One copy of each model on this device: a download in one Dutiva app is used by the others. Only public model files are shared — never your conversations or anything about you.',
    'Une copie de chaque modèle sur cet appareil : un téléchargement dans une application Dutiva est utilisé par les autres. Seuls les fichiers publics des modèles sont partagés — jamais vos conversations ni rien à votre sujet.',
  ); // [FR self-authored]
  static const deviceGemmaShared = Msg(
    '{name} ({size}) is on this device, also used by {apps}.',
    '{name} ({size}) est sur cet appareil, utilisé aussi par {apps}.',
  ); // [FR self-authored]
  static const deviceGemmaKept = Msg(
    'Still used by {apps}; it stays until you remove it there.',
    'Toujours utilisé par {apps}; il reste jusqu’à ce que vous l’y retiriez.',
  ); // [FR self-authored]
  static const gigabytes = Msg('{n} GB', '{n} Go');
  static const deviceGemmaFailed = Msg(
    'The download stopped. Try again: it picks up where it left off.',
    'Le téléchargement s’est arrêté. Réessayez : il reprend là où il s’est arrêté.',
  );
  static const deviceGemmaNeedsAccess = Msg(
    'Hugging Face asks for access. Add your token, then try again.',
    'Hugging Face demande un accès. Ajoutez votre jeton, puis réessayez.',
  );
  static const ownAddress = Msg('Address', 'Adresse');
  static const ownAddressHint = Msg(
    'http://localhost:11434 or https://openrouter.ai/api/v1',
    'http://localhost:11434 ou https://openrouter.ai/api/v1',
  );
  static const ownKey = Msg('Key (if it needs one)', 'Clé (si elle en demande une)');
  static const ownKeyKept = Msg(
    'A key is kept on this device. Leave empty to keep it.',
    'Une clé est gardée sur cet appareil. Laissez vide pour la garder.',
  );
  static const ownModel = Msg('Model', 'Modèle');
  static const ownIntro = Msg(
    'A model you run or a provider you choose. Dutiva’s servers don’t check its answers. It sees what Tally sees on this device: your portfolio as of the last sync, the Charter’s read, and the memories you let her read.',
    'Un modèle que vous faites tourner ou un fournisseur que vous choisissez. Les serveurs de Dutiva ne vérifient pas ses réponses. Il voit ce que Tally voit sur cet appareil : votre portefeuille à la dernière synchronisation, la lecture de la charte, et les souvenirs que vous la laissez lire.',
  );
  static const ownFind = Msg('Find it for me', 'Le trouver pour moi');
  static const ownFinding = Msg('Looking…', 'Recherche…');
  static const ownFound = Msg('Found {model} at {address}.', '{model} trouvé à {address}.');
  static const ownAdvanced = Msg('Advanced', 'Avancé');
  static const ownNoneFound = Msg(
    'No model found on this device or network. Start Ollama or LM Studio, or type its address under Advanced.',
    'Aucun modèle trouvé sur cet appareil ou ce réseau. Lancez Ollama ou LM Studio, ou tapez son adresse sous Avancé.',
  );
  static const ownSave = Msg('Use this model', 'Utiliser ce modèle');
  static const ownForget = Msg('Forget this model', 'Oublier ce modèle');
  static const ownCloudNote = Msg(
    'This is a cloud provider: what you type to Tally goes to it, under its terms, with your key. Your key stays on this device and goes only to that address.',
    'C’est un fournisseur infonuagique : ce que vous écrivez à Tally lui est envoyé, selon ses conditions, avec votre clé. Votre clé reste sur cet appareil et ne va qu’à cette adresse.',
  );
  static const ownLocalNote = Msg(
    'A model on your own computer or network. Ollama or LM Studio must allow this site (Ollama: OLLAMA_ORIGINS).',
    'Un modèle sur votre ordinateur ou votre réseau. Ollama ou LM Studio doit autoriser ce site (Ollama : OLLAMA_ORIGINS).',
  );
  static const ownSaved = Msg(
    'Tally now uses your model.',
    'Tally utilise maintenant votre modèle.',
  );
  static const onDevice = Msg('On this device', 'Sur cet appareil');
  static const onDeviceReadOnly = Msg(
    'This conversation is kept on this device. To continue it, have Tally think on this device or on your own model.',
    'Cette conversation est gardée sur cet appareil. Pour la poursuivre, faites réfléchir Tally sur cet appareil ou sur votre propre modèle.',
  );
  static const forgetConversation = Msg('Delete this conversation', 'Supprimer cette conversation');
  static const proposalMemory = Msg('Keep in memory: {value}', 'Garder en mémoire : {value}');
  static const proposalWatch = Msg('Watch {value}', 'Suivre {value}');
  static const proposalKeep = Msg('Keep', 'Garder');
  static const proposalAdd = Msg('Add to watchlist', 'Ajouter à la liste de surveillance');
  static const proposalDismiss = Msg('Not now', 'Pas maintenant');
  static const proposalKept = Msg('Kept.', 'Gardé.');
  static const proposalDismissed = Msg('Set aside.', 'Mis de côté.');
  static const errNotPrivate = Msg(
    'An http address must be on your own computer or network. Use https for a provider.',
    'Une adresse http doit être sur votre ordinateur ou votre réseau. Utilisez https pour un fournisseur.',
  );
  static const errBadAddress = Msg(
    'That isn’t an address Tally can use.',
    'Ce n’est pas une adresse que Tally peut utiliser.',
  );
  static const errNeedsKey = Msg(
    'That model asks for a key. Add yours, then try again.',
    'Ce modèle demande une clé. Ajoutez la vôtre, puis réessayez.',
  );
  static const errOwnUnreachable = Msg(
    'Your model didn’t answer. Check that it’s running and allows this app.',
    'Votre modèle n’a pas répondu. Vérifiez qu’il fonctionne et qu’il autorise cette application.',
  );
  static const errOwnMissing = Msg(
    'Your model isn’t there under that name.',
    'Votre modèle n’est pas là sous ce nom.',
  );
  // Your plan: steadying (ADR-0013) [FR self-authored].
  static const steadyTitle = Msg('Steadying', 'Garder le cap');
  static const steadyHint = Msg(
    'Set these on a calm day; Invest follows them on a hard one.',
    'Réglez-les un jour calme; Placements les suit les jours difficiles.',
  );
  static const steadyCheckin = Msg('Daily check-in on Today', 'Question du jour sur Aujourd’hui');
  static const steadyCheckinHint = Msg(
    'How do you feel about money today? One tap, and you can skip it.',
    'Comment vous sentez-vous face à l’argent aujourd’hui? Un seul geste, et vous pouvez passer.',
  );
  static const steadyHide = Msg('Hide dollar amounts', 'Masquer les montants');
  static const steadyHideHint = Msg(
    'Every day, show states and counts instead of amounts.',
    'Chaque jour, afficher les états et les nombres plutôt que les montants.',
  );
  static const steadyPrivacy = Msg(
    'Your answers stay on this device. They’re never sent to another Dutiva app, and no one at Dutiva reads them.',
    'Vos réponses restent sur cet appareil. Elles ne sont jamais envoyées à une autre application Dutiva, et personne chez Dutiva ne les lit.',
  );
  static const forgetFeelings = Msg('Delete my check-ins', 'Supprimer mes réponses');
  static const forgetFeelingsBody = Msg(
    'Every answer on this device is deleted. Your settings stay.',
    'Toutes les réponses sur cet appareil sont supprimées. Vos réglages restent.',
  );
  static const forgetFeelingsDone = Msg(
    'Your check-ins are deleted.',
    'Vos réponses sont supprimées.',
  );
  static const delete = Msg('Delete', 'Supprimer');
  static const yourData = Msg('Your data', 'Vos données'); // [FR self-authored]
  static const exportHint = Msg(
    'A copy of everything Dutiva Invest keeps for you, as one file: your portfolio, trades, check-ups and their answers, your Charter, Tally’s conversations and what stays on this device.',
    'Une copie de tout ce que Dutiva Placements garde pour vous, en un fichier : votre portefeuille, vos opérations, vos suivis et leurs réponses, votre charte, les conversations avec Tally et ce qui reste sur cet appareil.',
  ); // [FR self-authored]
  static const exportAction = Msg('Get a copy', 'Obtenir une copie'); // [FR self-authored]
  static const eraseHint = Msg(
    'Erasing your account deletes it and everything in it from Dutiva Invest. Your other Dutiva apps aren’t touched.',
    'Effacer votre compte le supprime de Dutiva Placements, avec tout son contenu. Vos autres applications Dutiva ne sont pas touchées.',
  ); // [FR self-authored]
  static const eraseTitle = Msg('Erase my account', 'Effacer mon compte'); // [FR self-authored]
  static const eraseBody = Msg(
    'Your account, portfolio, trades, check-ups, Charter, conversations and memories are deleted for good, then this device forgets them. This can’t be undone. Get a copy first if you want one.',
    'Votre compte, portefeuille, opérations, suivis, charte, conversations et mémos sont supprimés pour de bon, puis cet appareil les oublie. C’est irréversible. Obtenez d’abord une copie si vous en voulez une.',
  ); // [FR self-authored]
  static const eraseConfirm = Msg('Erase everything', 'Tout effacer'); // [FR self-authored]
  static const account = Msg('Account', 'Compte'); // [FR self-authored]

  // Trade summaries when counts are hidden [FR self-authored].
  static const tradesWaitingSome = Msg(
    'Some trades are waiting for your review.',
    'Certaines opérations attendent votre examen.',
  );
  static const tradesWaitingSomeEnding = Msg(
    'Some trades are waiting for your review; some end soon.',
    'Certaines opérations attendent votre examen; certaines se terminent bientôt.',
  );
  static const tradesQueuedSome = Msg(
    'Some approved trades are queued.',
    'Certaines opérations approuvées sont en file.',
  );

  // Display and accessibility hints specific to Invest [FR self-authored].
  static const accessLowStimulationHint = Msg(
    'Quiets tap effects and shadows.',
    'Apaise les effets de toucher et les ombres.',
  );
  static const accessReduceMotionHint = Msg(
    'Stills movement across Invest.',
    'Immobilise les animations dans Placements.',
  );
  static const accessHideCountsHint = Msg(
    'Uses words instead of counts where Invest can.',
    'Utilise des mots au lieu des chiffres lorsque Placements le peut.',
  );
  static const accessFocusModeHint = Msg(
    'Keeps Today to what needs your answer; reference waits until you open it.',
    'Garde Aujourd’hui à ce qui attend votre réponse; la référence attend que vous l’ouvriez.',
  );

  // The scan structure every tab shares: a page is organized chunks,
  // never one endless scroll [FR self-authored].
  static const showAll = Msg('Show all', 'Tout afficher');
  static const showAllItems = Msg('Show all {n}', 'Tout afficher ({n})');
  static const sectionApp = Msg('The app', 'L’application');
  static const sumNeedsLookOne = Msg('{n} needs a look', '{n} à regarder');
  static const sumNeedsLook = Msg('{n} need a look', '{n} à regarder');
  static const sumAlertsOne = Msg('{n} alert waiting', '{n} alerte en attente');
  static const sumAlerts = Msg('{n} alerts waiting', '{n} alertes en attente');
  static const sumRulesOne = Msg('{n} rule on', '{n} règle active');
  static const sumRules = Msg('{n} rules on', '{n} règles actives');
  static const summaryCalm = Msg(
    'Nothing needs your attention — everything is quiet.',
    'Rien n’a besoin de votre attention — tout est calme.',
  );

  // The running build told against the server's [FR self-authored].
  static const buildStamp = Msg('Build {stamp}', 'Compilation {stamp}');
  static const updateReady = Msg(
    'A newer version is ready — tap to reload',
    'Une nouvelle version est prête — touchez pour recharger',
  );

  // The emailed code, for when the link cannot reach the app — a scanner
  // can burn a single-use link by looking at it, never a code typed by hand
  // [FR self-authored].
  static const signInCode = Msg(
    'The 6-digit code in the email',
    'Le code à 6 chiffres dans le courriel',
  );
  static const signInWithCode = Msg('Sign in with the code', 'Connexion avec le code');
  static const wrongCode = Msg(
    "That code didn’t work — check it, or send a new email.",
    'Ce code n’a pas fonctionné — vérifiez-le ou envoyez un nouveau courriel.',
  );

  // Tally's first-use question, folded after its first showing
  // [FR self-authored].
  static const agentChoose = Msg('Choose', 'Choisir');

  /// Invest docs/FACTS.md: informational and educational, not investment
  /// advice, not a registered dealer or adviser.
  static const disclaimer = InvestCommon.disclaimer;

  // Sign-in: an emailed link, no code [FR self-authored]
  static const signInTitle = InvestCommon.signInTitle;
  static const signInBody = Msg(
    'Enter your email and we’ll send you a sign-in link. Access is invite-only.',
    'Entrez votre courriel et nous vous enverrons un lien de connexion. L’accès est sur invitation seulement.',
  );
  static const email = InvestCommon.email;
  static const sendLink = Msg('Email me a link', 'M’envoyer un lien');
  static const checkEmail = Msg('Check your email', 'Consultez vos courriels');
  static const linkSent = Msg(
    'We sent a sign-in link to {email}. Open it to sign in. It works once, within an hour.',
    'Nous avons envoyé un lien de connexion à {email}. Ouvrez-le pour vous connecter. Il ne sert qu’une fois, dans l’heure qui suit.',
  );
  static const linkSentHint = Msg(
    'Nothing yet? Look in your spam folder. A few links can be sent per hour.',
    'Rien encore? Regardez dans vos indésirables. Quelques liens seulement peuvent être envoyés par heure.',
  );
  static const resendLink = Msg('Send a new link', 'Envoyer un nouveau lien');
  static const linkResent = Msg('A new link is on its way.', 'Un nouveau lien est en route.');
  static const otherEmail = InvestCommon.changeEmail;
  static const linkExpired = Msg(
    'That sign-in link was already used or has expired. Send yourself a new one.',
    'Ce lien de connexion a déjà servi ou a expiré. Envoyez-vous-en un nouveau.',
  );
  static const badLink = Msg(
    'That sign-in link didn’t work. Send yourself a new one.',
    'Ce lien de connexion n’a pas fonctionné. Envoyez-vous-en un nouveau.',
  );
  static const linkRateLimited = Msg(
    'Only a few sign-in links can be sent per hour. Use the last one, or try again later.',
    'Seuls quelques liens de connexion peuvent être envoyés par heure. Utilisez le dernier, ou réessayez plus tard.',
  );

  // Ledger [FR self-authored]
  static const ledgerTitle = InvestLedger.cash;
  static const ledgerFootnote = Msg(
    'This records cash you moved elsewhere. Dutiva doesn’t move money.',
    'Ceci consigne l’argent que vous avez déplacé ailleurs. Dutiva ne déplace pas d’argent.',
  );
  static const noAccounts = Msg(
    'No accounts yet. Add the ones you keep at your broker to record their cash and trades here.',
    'Aucun compte pour l’instant. Ajoutez ceux que vous avez chez votre courtier pour y consigner l’argent et les opérations.',
  );
  static const addAccount = Msg('Add an account', 'Ajouter un compte');
  static const accountName = Msg('Name', 'Nom');
  static const accountNameHint = Msg(
    'For example: TFSA at my bank',
    'Par exemple : CELI à ma banque',
  );
  static const accountNameInvalid = Msg(
    'Name it in 80 characters or fewer.',
    'Nommez-le en 80 caractères ou moins.',
  );
  static const accountKind = Msg('Kind', 'Type');
  static const kindExternal = Msg('At a broker', 'Chez un courtier');
  static const practice = Msg('Practice', 'Pour s’exercer');
  static const accountCurrency = Msg('Currency', 'Devise');
  static const accountNote = Msg(
    'It starts with no cash. Record a deposit to bring in its balance. A practice account holds no real money.',
    'Il commence sans argent. Inscrivez un dépôt pour y reporter son solde. Un compte pour s’exercer ne contient pas d’argent réel.',
  );
  static const accountAdded = Msg('Account added.', 'Compte ajouté.');
  static const renameAccount = Msg('Rename', 'Renommer');
  static const renameTitle = Msg('Rename the account', 'Renommer le compte');
  static const accountRenamed = Msg('Account renamed.', 'Compte renommé.');
  static const accountSave = Msg('Save', 'Enregistrer');
  static const accountOffline = Msg(
    'Saving an account needs a connection. Try again once you’re online.',
    'Il faut une connexion pour enregistrer un compte. Réessayez une fois en ligne.',
  );
  static const pickAccount = Msg('Choose an account', 'Choisissez un compte');
  static const balance = Msg('Balance', 'Solde');
  static const afterPending = InvestLedger.afterPending;
  static const noEntries = Msg('No cash entries yet.', 'Aucun mouvement pour l’instant.');
  static const balanceAfter = Msg('Balance {amount}', 'Solde {amount}');
  static const totalCash = Msg('Cash across all accounts', 'Encaisse de tous les comptes');
  static const totalAccountsOne = InvestLedger.accountsOne;
  static const totalAccounts = InvestLedger.accounts;

  static const previewBanner = InvestLedger.preview;

  // Cancelling a pending entry [FR self-authored]
  static const cancelEntry = InvestLedger.cancelEntry;
  static const cancelEntryBody = Msg(
    'This entry hasn’t left this device yet. Cancel it?',
    'Ce mouvement n’a pas encore quitté cet appareil. L’annuler?',
  );
  static const keepEntry = Msg('Keep', 'Garder');
  static const entryCancelled = Msg('Entry cancelled.', 'Mouvement annulé.');

  // Settings
  static const settings = Msg('Settings', 'Paramètres'); // [FR self-authored]
  static const appearance = Msg('Appearance', 'Apparence'); // [FR self-authored]
  static const followSystem = Msg('Device', 'Appareil'); // [FR self-authored]
  static const light = InvestCommon.light;
  static const dark = InvestCommon.dark;
  static const language = InvestCommon.language;
  // Language names stay in their own language.
  static const english = Msg('English', 'English');
  static const french = Msg('Français', 'Français');
  static const displayPreferences = Msg(
    'Display preferences',
    'Préférences d’affichage',
  ); // [FR self-authored]
  static const densityFocus = Msg('Focus', 'Compact'); // [FR self-authored]
  static const densityComfortable = Msg('Comfortable', 'Confortable'); // [FR self-authored]
  static const densityDetailed = Msg('Detailed', 'Détaillé'); // [FR self-authored]
  static const showHoldingPerformance = Msg(
    'Show investment performance',
    'Afficher la performance des placements',
  ); // [FR self-authored]
  static const showHoldingAllocation = Msg(
    'Show portfolio allocation',
    'Afficher la répartition du portefeuille',
  ); // [FR self-authored]
  static const showHoldingGuidance = Msg(
    'Show investment guidance',
    'Afficher l’orientation des placements',
  ); // [FR self-authored]
  static const livePreview = Msg('Live preview', 'Aperçu en direct'); // [FR self-authored]
  static const coreVersion = InvestLedger.coreVersion;

  // Recording [FR self-authored, except the kinds and Cancel]
  static const record = Msg('Record cash', 'Inscrire un mouvement');
  static final deposit = statusLabel('deposit');
  static final withdrawal = statusLabel('withdrawal');
  static final dividend = statusLabel('dividend');
  static const amount = Msg('Amount', 'Montant');
  static const note = Msg('Note (optional)', 'Note (facultative)');
  static const save = Msg('Record', 'Inscrire');
  static const cancel = InvestCommon.cancel;
  static const pending = InvestLedger.waiting;
  static const rejected = Msg('Not recorded: {reason}', 'Non inscrit : {reason}');
  static const dismiss = Msg('Dismiss', 'Retirer');

  // Sync [FR self-authored]
  static const syncNow = Msg('Sync', 'Synchroniser');
  static const syncing = Msg('Syncing…', 'Synchronisation…');
  static const neverSynced = Msg('Not synced yet', 'Pas encore synchronisé');
  static const syncedJustNow = Msg('Synced just now', 'Synchronisé à l’instant');
  static const syncedMinutes = Msg('Synced {n} min ago', 'Synchronisé il y a {n} min');
  static const syncedAt = Msg('Synced {time}', 'Synchronisé {time}');

  // Account [FR self-authored, except Sign out]
  static const signOut = InvestCommon.signOut;
  static const signedInAs = Msg('Signed in as {email}', 'Session ouverte avec {email}');
  static const signOutConfirm = Msg(
    'Signing out erases this device’s copy of your portfolio.',
    'La déconnexion efface la copie de votre portefeuille sur cet appareil.',
  );
  static const signOutPendingOne = Msg(
    'Signing out erases this device’s copy of your portfolio, including 1 entry not yet synced. It won’t reach the server.',
    'La déconnexion efface la copie de votre portefeuille sur cet appareil, y compris 1 mouvement pas encore synchronisé. Il n’atteindra pas le serveur.',
  );
  static const signOutPending = Msg(
    'Signing out erases this device’s copy of your portfolio, including {count} entries not yet synced. They won’t reach the server.',
    'La déconnexion efface la copie de votre portefeuille sur cet appareil, y compris {count} mouvements pas encore synchronisés. Ils n’atteindront pas le serveur.',
  );

  // Memories: the web's words (InvestMemoryText, InvestCommon) where it
  // has them.
  static const memories = InvestMemoryText.memories;
  static const memoriesHint = InvestMemoryText.memoriesHint;
  static const noMemories = InvestMemoryText.noMemories;
  static const addMemory = InvestMemoryText.addMemoryOpen;
  static const memoryInput = InvestMemoryText.memoryInput;
  static const memoryExample = InvestMemoryText.memoryExample;
  static const sourceManual = InvestMemoryText.sourceManual;
  static const sourceTally = InvestMemoryText.sourceTally;
  static const accept = InvestMemoryText.accept;
  static const decline = InvestMemoryText.dismiss;
  static const memoriesWaiting = InvestCommon.noticeWaiting;
  static const memoriesWaitingCount = InvestCommon.notices;
  static const removeMemory = InvestCommon.delete;
  static const removed = InvestCommon.removed;
  static const undo = InvestCommon.undo;

  /// The kinds the Invest app offers, in the web's words; the core's others
  /// read as themselves if a memory arrives with one.
  static const memoryKinds = {
    'fact': InvestMemoryText.kindFact,
    'preference': InvestMemoryText.kindPreference,
    'plan': InvestMemoryText.kindPlan,
    'philosophy': InvestMemoryText.kindPhilosophy,
  };
  static const kindPreferenceLabel = InvestMemoryText.kindPreference;
  static const otherMemoryKinds = {
    'goal': Msg('Goal', 'Objectif'), // [FR self-authored]
    'pattern': Msg('Pattern', 'Tendance'), // [FR self-authored]
    'event': InvestCommon.newsKindEvent,
  };

  // Memories, native only [FR self-authored].
  static const stillTrueTitle = Msg('Still true?', 'Toujours vrai?');
  static const stillTrue = Msg('Still true', 'Toujours vrai');
  static const noLonger = Msg('Not anymore', 'Plus maintenant');
  static const editMemory = Msg('Edit memory', 'Modifier le souvenir');
  static const saveMemory = Msg('Save', 'Enregistrer');
  static const tallyMayRead = Msg('Tally can read this', 'Tally peut le lire');
  static const tallyMayReadHint = Msg(
    'Tally keeps it in mind when you ask. Turn it off to keep it for yourself.',
    'Tally en tient compte quand vous lui posez une question. Désactivez-le pour le garder pour vous.',
  );
  static const deviceOnly = Msg('Keep on this device only', 'Garder sur cet appareil seulement');
  static const deviceOnlyHint = Msg(
    'It never syncs, and Tally never reads it.',
    'Il ne se synchronise jamais, et Tally ne le lit jamais.',
  );
  static const notReadable = Msg('Tally can’t read this', 'Tally ne peut pas le lire');
  static const syncPending = Msg('Waiting to sync', 'En attente de synchronisation');
  static const syncRejected = Msg('Sync needs review', 'Synchronisation à vérifier');
  static const syncHeld = Msg(
    'Review needed before sync',
    'Vérification nécessaire avant synchronisation',
  );
  static const syncRetry = Msg('Review and sync again', 'Vérifier et synchroniser à nouveau');
  static const onThisDevice = Msg('On this device only', 'Sur cet appareil seulement');
  static const revokeAll = Msg(
    'Stop Tally reading all memories',
    'Empêcher Tally de lire tous les souvenirs',
  );
  static const revokeAllBody = Msg(
    'Tally will stop reading every memory you keep. You can turn each one back on.',
    'Tally cessera de lire chacun de vos souvenirs. Vous pourrez les réactiver un par un.',
  );
  static const revokeAllDone = Msg(
    'Tally no longer reads your memories.',
    'Tally ne lit plus vos souvenirs.',
  );

  // Failures the device itself reports [FR self-authored]. A refusal from
  // the server reads from the ported catalogue (failures.dart).
  static const errInvalidAmount = Msg(
    'Enter an amount above zero with at most two decimals.',
    'Entrez un montant supérieur à zéro, avec au plus deux décimales.',
  );
  static const errOverdraft = InvestLedger.errOverdraft;
  static const errAlreadySent = InvestLedger.errAlreadySent;
  static const errAccount = Msg(
    'This account is no longer on this device.',
    'Ce compte n’est plus sur cet appareil.',
  );
  static const errMemory = Msg(
    'Write something, in 4,000 characters or fewer.',
    'Écrivez quelque chose, en 4 000 caractères ou moins.',
  );
  static const errMemoryGone = Msg(
    'This memory was removed, maybe on another device.',
    'Ce souvenir a été retiré, peut-être sur un autre appareil.',
  );
  static const errOffline = Msg(
    'Offline. Entries stay on this device and sync when you’re back online.',
    'Hors ligne. Les mouvements restent sur cet appareil et se synchroniseront au retour de la connexion.',
  );
  static const errSignedOut = Msg(
    'Your session ended. Sign in again; nothing on this device is lost.',
    'Votre session a pris fin. Reconnectez-vous; rien n’est perdu sur cet appareil.',
  );
  static const errServer = Msg(
    'The server didn’t answer as expected. Your entries are kept; try again shortly.',
    'Le serveur n’a pas répondu comme prévu. Vos mouvements sont conservés; réessayez sous peu.',
  );
  static const errStore = Msg(
    'This device’s copy couldn’t be opened. If reloading doesn’t open it, start fresh on this device.',
    'La copie de cet appareil n’a pas pu être ouverte. Si le rechargement ne l’ouvre pas, repartez à neuf sur cet appareil.',
  ); // [FR self-authored]
  static const startFresh = Msg(
    'Start fresh on this device',
    'Repartir à neuf sur cet appareil',
  ); // [FR self-authored]
  static const vaultPasskeyConfirm = Msg(
    'Your browser will ask you to save a passkey. After two unlocks, a compatible passkey can protect this browser’s saved copy of your portfolio. If you lose that passkey, you can recover only what has synced.',
    'Votre navigateur vous demandera d’enregistrer une clé d’accès. Après deux déverrouillages, une clé compatible peut protéger la copie de votre portefeuille enregistrée dans ce navigateur. Si vous perdez cette clé, seules les données synchronisées pourront être récupérées.',
  ); // [FR self-authored]
  static const vaultPasskeyPending = Msg(
    'A compatible passkey protects the saved copy after two unlocks. Without that support, the passkey locks only the app screen.',
    'Une clé d’accès compatible protège la copie enregistrée après deux déverrouillages. Sans cette prise en charge, la clé verrouille seulement l’écran de l’application.',
  ); // [FR self-authored]
  static const vaultPasskeySealed = Msg(
    'Your passkey protects the copy saved in this browser.',
    'Votre clé d’accès protège la copie enregistrée dans ce navigateur.',
  ); // [FR self-authored]
  static const vaultPasskeyStillOn = Msg(
    'The lock is still on. Unlock with the passkey to turn it off.',
    'Le verrou est toujours activé. Déverrouillez avec la clé d’accès pour le désactiver.',
  ); // [FR self-authored]
  static const startFreshBody = Msg(
    'Starting fresh erases only this device’s copy. Entries not yet synced will not reach the server; everything already synced returns after you sign in again.',
    'Repartir à neuf efface seulement la copie sur cet appareil. Les mouvements pas encore synchronisés n’atteindront pas le serveur; tout ce qui est déjà synchronisé revient après la reconnexion.',
  ); // [FR self-authored]
  static const opening = Msg(
    'Waiting for this device’s key store. If your system asks to unlock it, do so to open your portfolio.',
    'En attente du trousseau de cet appareil. Si votre système demande de le déverrouiller, faites-le pour ouvrir votre portefeuille.',
  );
  static const errOpenElsewhere = Msg(
    'Dutiva Invest is open in another window or tab. Close it there and it opens here.',
    'Dutiva Placements est ouverte dans une autre fenêtre ou un autre onglet. Fermez-la là-bas et elle s’ouvrira ici.',
  ); // [FR self-authored]
  static const useHere = Msg('Use it here', 'L’utiliser ici'); // [FR self-authored]

  static const errConfig = Msg(
    'This build has no server address. Build with --dart-define=SUPABASE_URL and SUPABASE_ANON_KEY.',
    'Cette version n’a pas d’adresse de serveur. Compilez avec --dart-define=SUPABASE_URL et SUPABASE_ANON_KEY.',
  );
}
