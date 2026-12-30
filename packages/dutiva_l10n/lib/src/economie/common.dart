part of '../../economie.dart';

/// The app, its shell, first screens and settings.
abstract final class EconomieCommon {
  // The product's name is a name: the same in both languages.
  static const appName = Msg('Dutiva Économie', 'Dutiva Économie');

  // The four destinations.
  static const today = Msg('Today', 'Aujourd’hui'); // [FR self-authored]
  static const activity = Msg('Activity', 'Activité'); // [FR self-authored]
  static const goals = Msg('Goals', 'Objectifs'); // [FR self-authored]
  static const coach = Msg('Coach', 'Coach'); // [FR self-authored]

  static const settings = Msg('Settings', 'Réglages'); // [FR self-authored]
  static const settingsAndData = Msg(
    'Settings and data',
    'Réglages et données',
  ); // [FR self-authored]
  static const opening = Msg(
    'Opening your private ledger…',
    'Ouverture de votre registre privé…',
  ); // [FR self-authored]
  static const openingFailed = Msg(
    'Économie could not open its private ledger on this device.',
    'Économie n’a pas pu ouvrir son registre privé sur cet appareil.',
  ); // [FR self-authored]
  static const retry = Msg('Try again', 'Réessayer'); // [FR self-authored]
  static const openElsewhere = Msg(
    'Dutiva Économie is open in another window or tab. Close it there and it opens here.',
    'Dutiva Économie est ouverte dans une autre fenêtre ou un autre onglet. Fermez-la là-bas et elle s’ouvrira ici.',
  ); // [FR self-authored]
  static const useHere = Msg('Use it here', 'L’utiliser ici'); // [FR self-authored]

  static const localFirstTitle = Msg(
    'Private and local-first',
    'Privé et local d’abord',
  ); // [FR self-authored]
  static const localFirstBody = Msg(
    'Your money record stays on this device. Économie does not connect to your bank or use a Dutiva account.',
    'Votre registre d’argent reste sur cet appareil. Économie ne se connecte ni à votre banque ni à un compte Dutiva.',
  ); // [FR self-authored]

  static const trackedCash = Msg('Tracked cash', 'Comptant suivi'); // [FR self-authored]
  static const manualCashHint = Msg(
    'This is the cash position you have recorded yourself. It is not live bank truth or a safe-to-spend answer.',
    'Voici la position de comptant que vous avez vous-même inscrite. Ce n’est ni la vérité bancaire en direct ni une réponse sur ce que vous pouvez dépenser sans risque.',
  ); // [FR self-authored]
  static const noAccountsYet = Msg(
    'No accounts yet. Open setup when you are ready to add one.',
    'Aucun compte encore. Ouvrez la configuration quand vous serez prêt à en ajouter un.',
  ); // [FR self-authored]
  static const openSetup = Msg('Open setup', 'Ouvrir la configuration'); // [FR self-authored]
  static const cashUnavailable = Msg(
    'Tracked cash is not available yet.',
    'Le comptant suivi n’est pas encore disponible.',
  ); // [FR self-authored]

  static const activityIntro = Msg(
    'Your exact money history will appear here.',
    'Votre historique exact d’argent apparaîtra ici.',
  ); // [FR self-authored]
  static const activityShellBody = Msg(
    'The ledger connection is ready, but transaction search, summaries and management screens are still being built.',
    'La connexion du registre est prête, mais la recherche, les sommaires et les écrans de gestion des opérations sont encore en construction.',
  ); // [FR self-authored]

  static const plannedNotAvailable = Msg(
    'Planned — not available yet',
    'Prévu — pas encore disponible',
  ); // [FR self-authored]
  static const goalsPreviewTitle = Msg(
    'Goals will live here',
    'Les objectifs seront ici',
  ); // [FR self-authored]
  static const goalsPreviewBody = Msg(
    'Savings goals, debt payoff and planning tools are planned for this place. This preview does not calculate or store anything.',
    'Les objectifs d’épargne, le remboursement des dettes et les outils de planification sont prévus ici. Cet aperçu ne calcule ni ne conserve rien.',
  ); // [FR self-authored]
  static const coachPreviewTitle = Msg(
    'Coach will live here',
    'Coach sera ici',
  ); // [FR self-authored]
  static const coachPreviewBody = Msg(
    'Coach chat, voice, receipt and screen help are planned for this place. This preview does not use AI or look at your money.',
    'Le clavardage Coach, la voix, les reçus et l’aide à l’écran sont prévus ici. Cet aperçu n’utilise pas d’IA et ne consulte pas votre argent.',
  ); // [FR self-authored]

  static const appearance = Msg('Appearance', 'Apparence'); // [FR self-authored]
  static const access = Msg('Comfort and access', 'Confort et accès'); // [FR self-authored]
  static const lowStimulationHint = Msg(
    'Quiets motion, emphasis and visual noise across Économie.',
    'Réduit le mouvement, l’emphase et le bruit visuel dans Économie.',
  ); // [FR self-authored]
  static const reduceMotionHint = Msg(
    'Reduces animation even when the device does not ask for it.',
    'Réduit les animations même si l’appareil ne le demande pas.',
  ); // [FR self-authored]
  static const hideCountsHint = Msg(
    'Turns money amounts and entry counts into bullets in summaries and lists. Exact forms still show what you type.',
    'Transforme les montants et les décomptes en puces dans les sommaires et les listes. Les formulaires exacts montrent toujours ce que vous tapez.',
  ); // [FR self-authored]
  static const focusModeHint = Msg(
    'Keeps exact ledger totals close and leaves pace and optional interpretation detail out.',
    'Garde les totaux exacts du registre visibles et omet le rythme et les interprétations facultatives.',
  ); // [FR self-authored]
  static const dataControls = Msg('Data controls', 'Contrôles des données'); // [FR self-authored]
  static const system = Msg('System', 'Système'); // [FR self-authored]
  static const light = Msg('Light', 'Clair'); // [FR self-authored]
  static const dark = Msg('Dark', 'Sombre'); // [FR self-authored]
  static const language = Msg('Language', 'Langue'); // [FR self-authored]
  static const theme = Msg('Theme', 'Thème'); // [FR self-authored]

  // Calm accent palettes.
  static const palette = Msg('Accent colour', 'Couleur d’accent'); // [FR self-authored]
  static const paletteForest = Msg('Soft Sage', 'Sauge douce'); // [FR self-authored]
  static const paletteNavy = Msg('Cool Mist', 'Brume froide'); // [FR self-authored]
  static const paletteGold = Msg('Warm Sand', 'Sable chaud'); // [FR self-authored]
  static const paletteClay = Msg('Sunset Clay', 'Argile chaude'); // [FR self-authored]

  // First-run setup.
  static const setupTitle = Msg('First setup', 'Première configuration'); // [FR self-authored]
  static const setupStep = Msg('Step {step} of 3', 'Étape {step} de 3'); // [FR self-authored]
  static const skipSetup = Msg('Skip setup', 'Sauter la configuration'); // [FR self-authored]
  static const continueButton = Msg('Continue', 'Continuer'); // [FR self-authored]
  static const back = Msg('Back', 'Retour'); // [FR self-authored]
  static const finishSetup = Msg('Finish setup', 'Terminer la configuration'); // [FR self-authored]
  static const setupWelcomeTitle = Msg(
    'A calm money record that stays with you',
    'Un registre d’argent calme qui reste avec vous',
  ); // [FR self-authored]
  static const setupWelcomeBody = Msg(
    'Économie keeps your money record on this device. It does not connect to your bank, and it does not need a Dutiva account.',
    'Économie conserve votre registre d’argent sur cet appareil. Il ne se connecte pas à votre banque et n’a pas besoin d’un compte Dutiva.',
  ); // [FR self-authored]
  static const setupAppearanceBody = Msg(
    'Choose the look that feels easiest right now. You can change every choice later.',
    'Choisissez l’apparence qui semble la plus facile en ce moment. Vous pourrez changer chaque choix plus tard.',
  ); // [FR self-authored]
  static const lowStimulation = Msg(
    'Low-stimulation mode',
    'Mode peu stimulant',
  ); // [FR self-authored]
  static const reduceMotion = Msg('Reduce motion', 'Réduire le mouvement'); // [FR self-authored]
  static const accountStepTitle = Msg(
    'Your first account',
    'Votre premier compte',
  ); // [FR self-authored]
  static const accountStepBody = Msg(
    'Add one real account and the balance you have confirmed yourself. You can add more later.',
    'Ajoutez un vrai compte et le solde que vous avez vous-même confirmé. Vous pourrez en ajouter d’autres plus tard.',
  ); // [FR self-authored]
  static const accountName = Msg('Account name', 'Nom du compte'); // [FR self-authored]
  static const accountNameHint = Msg('Everyday account', 'Compte quotidien'); // [FR self-authored]
  static const openingBalance = Msg('Current balance', 'Solde actuel'); // [FR self-authored]
  static const creditLimit = Msg('Credit limit', 'Limite de crédit'); // [FR self-authored]
  static const creditCardBalanceHint = Msg(
    'For a credit card, enter the amount you owe as a positive number.',
    'Pour une carte de crédit, inscrivez le montant dû comme un nombre positif.',
  ); // [FR self-authored]
  static const amountHint = Msg('0.00', '0,00'); // [FR self-authored]
  static const accountType = Msg('Account type', 'Type de compte'); // [FR self-authored]
  static const cadFirstHint = Msg(
    'Amounts are in Canadian dollars in this first version.',
    'Les montants sont en dollars canadiens dans cette première version.',
  ); // [FR self-authored]
  static const typeChequing = Msg('Chequing', 'Compte chèques'); // [FR self-authored]
  static const typeSavings = Msg('Savings', 'Épargne'); // [FR self-authored]
  static const typeCash = Msg('Cash', 'Comptant'); // [FR self-authored]
  static const typeCreditCard = Msg('Credit card', 'Carte de crédit'); // [FR self-authored]
  static const bucketsStepTitle = Msg(
    'Buckets and income',
    'Enveloppes et revenu',
  ); // [FR self-authored]
  static const starterBuckets = Msg(
    'Starter buckets',
    'Enveloppes de départ',
  ); // [FR self-authored]
  static const bucketsStepBody = Msg(
    'These starter buckets are only suggestions. Keep the ones you want, change their monthly limits, or leave them out.',
    'Ces enveloppes de départ sont seulement des suggestions. Gardez celles que vous voulez, changez leurs limites mensuelles ou laissez-les de côté.',
  ); // [FR self-authored]
  static const monthlyLimit = Msg('Monthly limit', 'Limite mensuelle'); // [FR self-authored]
  static const bucketEssentials = Msg(
    'Essentials & Bills',
    'Essentiels et factures',
  ); // [FR self-authored]
  static const bucketGroceries = Msg(
    'Groceries & Food',
    'Épicerie et alimentation',
  ); // [FR self-authored]
  static const bucketFun = Msg('Fun & Dopamine', 'Plaisir et dopamine'); // [FR self-authored]
  static const bucketHealth = Msg('Health & Care', 'Santé et soins'); // [FR self-authored]
  static const bucketBuffer = Msg('Flexible Buffer', 'Réserve flexible'); // [FR self-authored]
  static const incomeTitle = Msg(
    'Optional monthly income',
    'Revenu mensuel facultatif',
  ); // [FR self-authored]
  static const incomeBody = Msg(
    'If money usually arrives monthly, Économie can remember it as a repeating income rule. Leave this empty if that does not fit.',
    'Si l’argent arrive habituellement chaque mois, Économie peut s’en souvenir comme une règle de revenu répétée. Laissez vide si cela ne convient pas.',
  ); // [FR self-authored]
  static const incomeAmount = Msg(
    'Monthly income amount',
    'Montant du revenu mensuel',
  ); // [FR self-authored]
  static const incomeDay = Msg('Payday day of month', 'Jour de paie du mois'); // [FR self-authored]
  static const incomeDayHint = Msg('1', '1'); // [FR self-authored]
  static const defaultIncomeTitle = Msg('Income', 'Revenu'); // [FR self-authored]
  static const invalidAccountName = Msg(
    'Enter an account name.',
    'Inscrivez le nom du compte.',
  ); // [FR self-authored]
  static const invalidAmount = Msg(
    'Enter an exact amount, like 1200.50.',
    'Inscrivez un montant exact, comme 1200,50.',
  ); // [FR self-authored]
  static const invalidDay = Msg(
    'Enter a day from 1 to 31.',
    'Inscrivez un jour de 1 à 31.',
  ); // [FR self-authored]
  static const setupFailed = Msg(
    'Setup could not finish. Review the information and try again.',
    'La configuration n’a pas pu aboutir. Vérifiez les renseignements et réessayez.',
  ); // [FR self-authored]
  static const timezoneUnavailable = Msg(
    'Économie could not identify this device’s calendar timezone, so it cannot safely save dated money records yet.',
    'Économie n’a pas pu reconnaître le fuseau horaire de cet appareil : elle ne peut pas encore conserver des opérations datées de façon sûre.',
  ); // [FR self-authored]

  // Ledger entry and management.
  static const save = Msg('Save', 'Enregistrer'); // [FR self-authored]
  static const cancel = Msg('Cancel', 'Annuler'); // [FR self-authored]
  static const delete = Msg('Delete', 'Supprimer'); // [FR self-authored]
  static const close = Msg('Close', 'Fermer'); // [FR self-authored]
  static const archived = Msg('Archived', 'Archivé'); // [FR self-authored]

  static const addEntry = Msg('Add entry', 'Ajouter une opération'); // [FR self-authored]
  static const quickEntry = Msg('Quick entry', 'Saisie rapide'); // [FR self-authored]
  static const editEntry = Msg('Edit entry', 'Modifier l’opération'); // [FR self-authored]
  static const entryType = Msg('Entry type', 'Type d’opération'); // [FR self-authored]
  static const expense = Msg('Expense', 'Dépense'); // [FR self-authored]
  static const refund = Msg('Refund', 'Remboursement'); // [FR self-authored]
  static const income = Msg('Income', 'Revenu'); // [FR self-authored]
  static const transfer = Msg('Transfer', 'Transfert'); // [FR self-authored]
  static const title = Msg('Title', 'Titre'); // [FR self-authored]
  static const entryTitleHint = Msg(
    'Groceries, pay, transfer…',
    'Épicerie, paie, transfert…',
  ); // [FR self-authored]
  static const amount = Msg('Amount', 'Montant'); // [FR self-authored]
  static const amountExpressionHint = Msg(
    '42.50 or 20 + 2.50',
    '42,50 ou 20 + 2,50',
  ); // [FR self-authored]
  static const amountHelpers = Msg('Amount helpers', 'Aides au montant'); // [FR self-authored]
  static const splitHalf = Msg('Split in 2', 'Diviser en 2'); // [FR self-authored]
  static const plusTen = Msg('Add 10%', 'Ajouter 10 %'); // [FR self-authored]
  static const tip15 = Msg('Tip 15%', 'Pourboire 15 %'); // [FR self-authored]
  static const plusTwenty = Msg('Add 20%', 'Ajouter 20 %'); // [FR self-authored]
  static const account = Msg('Account', 'Compte'); // [FR self-authored]
  static const bucket = Msg('Bucket', 'Enveloppe'); // [FR self-authored]
  static const noBucketsYet = Msg(
    'No buckets yet. Create one before adding expenses or refunds.',
    'Aucune enveloppe encore. Créez-en une avant d’ajouter des dépenses ou remboursements.',
  ); // [FR self-authored]
  static const transferTo = Msg('Transfer to', 'Transférer vers'); // [FR self-authored]
  static const mood = Msg(
    'How did this spend feel?',
    'Comment cette dépense vous a-t-elle semblé?',
  ); // [FR self-authored]
  static const moodPlanned = Msg('Planned', 'Prévue'); // [FR self-authored]
  static const moodEssential = Msg('Essential', 'Essentielle'); // [FR self-authored]
  static const moodTreat = Msg('Treat', 'Gâterie'); // [FR self-authored]
  static const moodImpulse = Msg('Impulse', 'Impulsion'); // [FR self-authored]
  static const moreDetails = Msg('More details', 'Plus de détails'); // [FR self-authored]
  static const hideDetails = Msg('Hide details', 'Masquer les détails'); // [FR self-authored]
  static const date = Msg('Date', 'Date'); // [FR self-authored]
  static const exactTime = Msg('Exact time', 'Heure exacte'); // [FR self-authored]
  static const note = Msg('Note', 'Note'); // [FR self-authored]
  static const preTaxIncome = Msg(
    'This is pre-tax income',
    'C’est un revenu avant impôt',
  ); // [FR self-authored]
  static const taxDeductible = Msg(
    'Review this expense for tax',
    'Examiner cette dépense aux fins d’impôt',
  ); // [FR self-authored]
  static const taxCategory = Msg('Tax grouping', 'Groupement fiscal'); // [FR self-authored]
  static const saveEntry = Msg('Save entry', 'Enregistrer l’opération'); // [FR self-authored]
  static const invalidEntry = Msg(
    'Review the entry. An exact positive amount and the needed account or bucket are required.',
    'Vérifiez l’opération. Un montant positif exact et le compte ou l’enveloppe requis sont nécessaires.',
  ); // [FR self-authored]
  static const sameDayNeedsExactTime = Msg(
    'This account was checked today. Turn on exact time, or choose another date, so Économie knows whether this entry belongs before or after that check.',
    'Ce compte a été vérifié aujourd’hui. Activez l’heure exacte, ou choisissez une autre date, pour qu’Économie sache si cette opération appartient avant ou après cette vérification.',
  ); // [FR self-authored]
  static const entrySaveFailed = Msg(
    'Économie could not save this entry. Review the account and bucket choices, then try again.',
    'Économie n’a pas pu enregistrer cette opération. Vérifiez le compte et l’enveloppe, puis réessayez.',
  ); // [FR self-authored]
  static const roundingTitle = Msg(
    'This needs rounding',
    'Ceci doit être arrondi',
  ); // [FR self-authored]
  static const roundingBody = Msg(
    'The exact result is {exact}, which does not fit Canadian cents. Use {rounded}, rounded half-up?',
    'Le résultat exact est {exact}, ce qui ne correspond pas aux cents canadiens. Utiliser {rounded}, arrondi au demi cent supérieur?',
  ); // [FR self-authored]
  static const useRounded = Msg(
    'Use rounded amount',
    'Utiliser le montant arrondi',
  ); // [FR self-authored]
  static const deleteEntry = Msg('Delete entry', 'Supprimer l’opération'); // [FR self-authored]
  static const deleteEntryTitle = Msg(
    'Delete this entry?',
    'Supprimer cette opération?',
  ); // [FR self-authored]
  static const deleteEntryBody = Msg(
    'Économie keeps an exact reversal trail instead of silently changing history. The entry disappears from the normal list after you confirm.',
    'Économie conserve une trace exacte de renversement au lieu de changer l’historique silencieusement. L’opération disparaît de la liste normale après confirmation.',
  ); // [FR self-authored]

  static const accounts = Msg('Accounts', 'Comptes'); // [FR self-authored]
  static const addAccount = Msg('Add account', 'Ajouter un compte'); // [FR self-authored]
  static const editAccount = Msg('Edit account', 'Modifier le compte'); // [FR self-authored]
  static const archiveAccount = Msg('Archive account', 'Archiver le compte'); // [FR self-authored]
  static const archiveAccountBody = Msg(
    'Archived accounts stay in history but are hidden from everyday choices. Archive this account?',
    'Les comptes archivés restent dans l’historique, mais sont masqués des choix quotidiens. Archiver ce compte?',
  ); // [FR self-authored]
  static const restoreAccount = Msg('Restore account', 'Restaurer le compte'); // [FR self-authored]
  static const accountSaveFailed = Msg(
    'Économie could not save this account. Review the information and try again.',
    'Économie n’a pas pu enregistrer ce compte. Vérifiez les renseignements et réessayez.',
  ); // [FR self-authored]
  static const balance = Msg('Balance', 'Solde'); // [FR self-authored]

  static const buckets = Msg('Buckets', 'Enveloppes'); // [FR self-authored]
  static const manageBuckets = Msg('Manage buckets', 'Gérer les enveloppes'); // [FR self-authored]
  static const addBucket = Msg('Add bucket', 'Ajouter une enveloppe'); // [FR self-authored]
  static const editBucket = Msg('Edit bucket', 'Modifier l’enveloppe'); // [FR self-authored]
  static const bucketName = Msg('Bucket name', 'Nom de l’enveloppe'); // [FR self-authored]
  static const bucketNameHint = Msg('Groceries', 'Épicerie'); // [FR self-authored]
  static const uncategorized = Msg('Uncategorized', 'Non classé'); // [FR self-authored]
  static const bucketIcon = Msg('Bucket icon', 'Icône de l’enveloppe'); // [FR self-authored]
  static const bucketColor = Msg('Bucket colour', 'Couleur de l’enveloppe'); // [FR self-authored]
  static const archiveBucket = Msg('Archive bucket', 'Archiver l’enveloppe'); // [FR self-authored]
  static const archiveBucketBody = Msg(
    'Archived buckets stay in history but are hidden from everyday choices. Archive this bucket?',
    'Les enveloppes archivées restent dans l’historique, mais sont masquées des choix quotidiens. Archiver cette enveloppe?',
  ); // [FR self-authored]
  static const restoreBucket = Msg('Restore bucket', 'Restaurer l’enveloppe'); // [FR self-authored]
  static const bucketSaveFailed = Msg(
    'Économie could not save this bucket. Review the information and try again.',
    'Économie n’a pas pu enregistrer cette enveloppe. Vérifiez les renseignements et réessayez.',
  ); // [FR self-authored]
  static const iconCategory = Msg('General', 'Générale'); // [FR self-authored]
  static const iconHome = Msg('Home', 'Maison'); // [FR self-authored]
  static const iconGroceries = Msg('Groceries', 'Épicerie'); // [FR self-authored]
  static const iconSparkles = Msg('Sparkles', 'Étincelles'); // [FR self-authored]
  static const iconHeart = Msg('Heart', 'Cœur'); // [FR self-authored]
  static const iconUmbrella = Msg('Buffer', 'Réserve'); // [FR self-authored]
  static const colorSage = Msg('Sage', 'Sauge'); // [FR self-authored]
  static const colorHoney = Msg('Honey', 'Miel'); // [FR self-authored]
  static const colorLavender = Msg('Lavender', 'Lavande'); // [FR self-authored]
  static const colorTerracotta = Msg('Terracotta', 'Terre cuite'); // [FR self-authored]

  static const transactionHistory = Msg('History', 'Historique'); // [FR self-authored]
  static const loadMore = Msg('Load more', 'Charger plus'); // [FR self-authored]
  static const historyLoadFailed = Msg(
    'Économie could not load this part of the history. Try again.',
    'Économie n’a pas pu charger cette partie de l’historique. Réessayez.',
  ); // [FR self-authored]
  static const noTransactionsYet = Msg(
    'No entries yet',
    'Aucune opération encore',
  ); // [FR self-authored]
  static const noTransactionsBody = Msg(
    'Add an expense, refund, income or transfer and your exact record starts here.',
    'Ajoutez une dépense, un remboursement, un revenu ou un transfert et votre registre exact commencera ici.',
  ); // [FR self-authored]
  static const entryCorrectionNote = Msg(
    'Editing applies only the exact balance correction needed. Account, entry type and transfer direction stay fixed; delete and recreate the entry if those need to change.',
    'La modification applique seulement la correction exacte de solde nécessaire. Le compte, le type d’opération et le sens du transfert ne changent pas; supprimez puis recréez l’opération si ceux-ci doivent changer.',
  ); // [FR self-authored]
  static const reconciliationAdjustment = Msg(
    'Reconciliation correction',
    'Correction de rapprochement',
  ); // [FR self-authored]

  static const activityFacts = Msg('Activity facts', 'Faits d’activité'); // [FR self-authored]
  static const thisMonth = Msg('This month', 'Ce mois-ci'); // [FR self-authored]
  static const spentLabel = Msg('Spent', 'Dépensé'); // [FR self-authored]
  static const refundsLabel = Msg('Refunds', 'Remboursements'); // [FR self-authored]
  static const netSpendingLabel = Msg('Net spending', 'Dépenses nettes'); // [FR self-authored]
  static const incomeLabel = Msg('Income', 'Revenu'); // [FR self-authored]
  static const entriesLabel = Msg('Entries: {count}', 'Opérations : {count}'); // [FR self-authored]
  static const topBucketsThisMonth = Msg(
    'Top buckets this month',
    'Principales enveloppes ce mois-ci',
  ); // [FR self-authored]
  static const spendingByFeeling = Msg(
    'Spending by feeling',
    'Dépenses selon le ressenti',
  ); // [FR self-authored]
  static const monthlyRecord = Msg('Monthly record', 'Relevé mensuel'); // [FR self-authored]
  static const detailedFacts = Msg('Detailed facts', 'Faits détaillés'); // [FR self-authored]
  static const paceTitle = Msg('Deterministic pace', 'Rythme déterministe'); // [FR self-authored]
  static const paceCurrentBody = Msg(
    '{current} net so far; {previous} in the previous {days} days.',
    '{current} net jusqu’ici; {previous} pendant les {days} jours précédents.',
  ); // [FR self-authored]
  static const paceProjectedBody = Msg(
    'At exactly this pace, the month lands near {amount}. This is arithmetic from the entries shown, not a prediction or permission to spend.',
    'À exactement ce rythme, le mois se terminerait près de {amount}. C’est un calcul à partir des opérations affichées, ni une prédiction ni une permission de dépenser.',
  ); // [FR self-authored]
  static const paceEvidenceBody = Msg(
    'Evidence: {currentStart} to {currentEnd}, compared with {previousStart} to {previousEnd}.',
    'Preuve : du {currentStart} au {currentEnd}, comparativement au {previousStart} au {previousEnd}.',
  ); // [FR self-authored]
  static const noActivityFactsYet = Msg(
    'Not enough activity yet',
    'Pas encore assez d’activité',
  ); // [FR self-authored]
  static const noActivityFactsBody = Msg(
    'Add entries and Économie will show exact totals and pace evidence here.',
    'Ajoutez des opérations et Économie affichera ici les totaux exacts et la preuve du rythme.',
  ); // [FR self-authored]
  static const activityFactsFailed = Msg(
    'Économie could not calculate the activity facts. Try again.',
    'Économie n’a pas pu calculer les faits d’activité. Réessayez.',
  ); // [FR self-authored]
  static const searchHistoryHint = Msg(
    'Search title or note',
    'Rechercher un titre ou une note',
  ); // [FR self-authored]
  static const filterHistory = Msg('Filter history', 'Filtrer l’historique'); // [FR self-authored]
  static const activeFilters = Msg(
    '{count} filters on',
    '{count} filtres actifs',
  ); // [FR self-authored]
  static const allTypes = Msg('All types', 'Tous les types'); // [FR self-authored]
  static const allAccounts = Msg('All accounts', 'Tous les comptes'); // [FR self-authored]
  static const allBuckets = Msg('All buckets', 'Toutes les enveloppes'); // [FR self-authored]
  static const anyMood = Msg('Any feeling', 'Tout ressenti'); // [FR self-authored]
  static const noFeelingRecorded = Msg(
    'No feeling recorded',
    'Aucun ressenti inscrit',
  ); // [FR self-authored]
  static const taxAny = Msg('Any tax state', 'Tout état fiscal'); // [FR self-authored]
  static const taxFlaggedOnly = Msg(
    'Flagged for tax review',
    'Marquées pour examen fiscal',
  ); // [FR self-authored]
  static const taxUnflaggedOnly = Msg(
    'Not flagged for tax review',
    'Non marquées pour examen fiscal',
  ); // [FR self-authored]
  static const startDate = Msg('Start date', 'Date de début'); // [FR self-authored]
  static const endDate = Msg('End date', 'Date de fin'); // [FR self-authored]
  static const clearFilters = Msg('Clear filters', 'Effacer les filtres'); // [FR self-authored]
  static const done = Msg('Done', 'Terminé'); // [FR self-authored]
  static const noMatchingEntries = Msg(
    'No entries match these filters.',
    'Aucune opération ne correspond à ces filtres.',
  ); // [FR self-authored]
  static const invalidDateRange = Msg(
    'Enter dates as YYYY-MM-DD, with the start on or before the end.',
    'Inscrivez les dates sous la forme AAAA-MM-JJ, avec le début avant ou à la fin.',
  ); // [FR self-authored]

  static const monthlyBudget = Msg('Monthly budget', 'Budget mensuel'); // [FR self-authored]
  static const editMonthlyLimit = Msg(
    'Edit monthly limit',
    'Modifier la limite mensuelle',
  ); // [FR self-authored]
  static const effectiveMonth = Msg(
    'Effective month',
    'Mois d’entrée en vigueur',
  ); // [FR self-authored]
  static const monthHint = Msg('YYYY-MM', 'AAAA-MM'); // [FR self-authored]
  static const invalidMonth = Msg(
    'Enter a month as YYYY-MM.',
    'Inscrivez un mois sous la forme AAAA-MM.',
  ); // [FR self-authored]
  static const noBudgetRow = Msg(
    'No monthly plan row yet',
    'Aucune ligne de plan mensuel encore',
  ); // [FR self-authored]
  static const noMonthlyLimit = Msg(
    'No monthly limit; spending is still tracked',
    'Aucune limite mensuelle; les dépenses sont quand même suivies',
  ); // [FR self-authored]
  static const explicitZeroLimit = Msg(
    'Explicit zero: nothing is planned here this month',
    'Zéro explicite: rien n’est prévu ici ce mois-ci',
  ); // [FR self-authored]
  static const budgetUsedOf = Msg(
    '{used} used of {limit}',
    '{used} utilisés sur {limit}',
  ); // [FR self-authored]
  static const exactMonthlyLimit = Msg(
    'Exact monthly limit',
    'Limite mensuelle exacte',
  ); // [FR self-authored]
  static const unlimitedThisMonth = Msg(
    'No limit from this month onward',
    'Aucune limite à compter de ce mois',
  ); // [FR self-authored]
  static const limitAppliesForward = Msg(
    'This exact change applies from the chosen month onward. Earlier months stay unchanged.',
    'Ce changement exact s’applique à compter du mois choisi. Les mois précédents ne changent pas.',
  ); // [FR self-authored]
  static const saveMonthlyLimit = Msg(
    'Save monthly limit',
    'Enregistrer la limite mensuelle',
  ); // [FR self-authored]
  static const budgetSaveFailed = Msg(
    'Économie could not save this monthly limit. Review the month and amount, then try again.',
    'Économie n’a pas pu enregistrer cette limite mensuelle. Vérifiez le mois et le montant, puis réessayez.',
  ); // [FR self-authored]
  static const moveBudgetRoom = Msg(
    'Move budget room',
    'Déplacer de la marge budgétaire',
  ); // [FR self-authored]
  static const moveBudgetRoomTitle = Msg(
    'Move room between buckets',
    'Déplacer de la marge entre enveloppes',
  ); // [FR self-authored]
  static const moveBudgetRoomBody = Msg(
    'Move exact monthly room from one bucket to another. Both buckets must already have explicit limits for that month. Neither month nor spending history is rewritten.',
    'Déplacez une marge mensuelle exacte d’une enveloppe vers une autre. Les deux enveloppes doivent déjà avoir des limites explicites pour ce mois. Ni le mois ni l’historique des dépenses ne sont réécrits.',
  ); // [FR self-authored]
  static const fromBucket = Msg('From bucket', 'Depuis l’enveloppe'); // [FR self-authored]
  static const toBucket = Msg('To bucket', 'Vers l’enveloppe'); // [FR self-authored]
  static const roomAmount = Msg('Amount to move', 'Montant à déplacer'); // [FR self-authored]
  static const moveRoom = Msg('Move room', 'Déplacer la marge'); // [FR self-authored]
  static const moveRoomFailed = Msg(
    'Économie could not move this budget room. Both buckets need explicit limits, and the amount cannot be more than the source has.',
    'Économie n’a pas pu déplacer cette marge budgétaire. Les deux enveloppes doivent avoir des limites explicites, et le montant ne peut pas dépasser celui de la source.',
  ); // [FR self-authored]

  static const recurring = Msg('Recurring', 'Récurrent'); // [FR self-authored]
  static const recurringItems = Msg('Recurring items', 'Éléments récurrents'); // [FR self-authored]
  static const addRecurring = Msg(
    'Add recurring item',
    'Ajouter un élément récurrent',
  ); // [FR self-authored]
  static const editRecurring = Msg(
    'Edit recurring item',
    'Modifier l’élément récurrent',
  ); // [FR self-authored]
  static const noRecurringYet = Msg(
    'No recurring items yet',
    'Aucun élément récurrent encore',
  ); // [FR self-authored]
  static const noRecurringBody = Msg(
    'Add pay, rent, subscriptions or other exact repeats here. Automatic items only save exact entries you reviewed in advance.',
    'Ajoutez ici la paie, le loyer, les abonnements ou d’autres répétitions exactes. Les éléments automatiques enregistrent seulement des opérations exactes approuvées à l’avance.',
  ); // [FR self-authored]
  static const cadence = Msg('Repeats', 'Répétition'); // [FR self-authored]
  static const cadenceWeekly = Msg('Every week', 'Chaque semaine'); // [FR self-authored]
  static const cadenceBiweekly = Msg('Every two weeks', 'Aux deux semaines'); // [FR self-authored]
  static const cadenceSemiMonthly = Msg(
    'Twice a month',
    'Deux fois par mois',
  ); // [FR self-authored]
  static const cadenceMonthly = Msg('Every month', 'Chaque mois'); // [FR self-authored]
  static const nextDue = Msg('Next due', 'Prochaine échéance'); // [FR self-authored]
  static const automaticSaving = Msg(
    'Save exact occurrences automatically',
    'Enregistrer automatiquement les occurrences exactes',
  ); // [FR self-authored]
  static const automaticSavingHint = Msg(
    'When off, due items wait here for you to log or skip them.',
    'Lorsque cette option est désactivée, les éléments dus attendent ici que vous les enregistriez ou les sautiez.',
  ); // [FR self-authored]
  static const automatic = Msg('Automatic', 'Automatique'); // [FR self-authored]
  static const manualReview = Msg(
    'Review before saving',
    'Révision avant enregistrement',
  ); // [FR self-authored]
  static const paused = Msg('Paused', 'En pause'); // [FR self-authored]
  static const pause = Msg('Pause', 'Mettre en pause'); // [FR self-authored]
  static const resume = Msg('Resume', 'Reprendre'); // [FR self-authored]
  static const accountOptional = Msg(
    'Account (optional)',
    'Compte (facultatif)',
  ); // [FR self-authored]
  static const noAccountEffect = Msg(
    'No account effect',
    'Aucun effet sur un compte',
  ); // [FR self-authored]
  static const saveRecurring = Msg(
    'Save recurring item',
    'Enregistrer l’élément récurrent',
  ); // [FR self-authored]
  static const recurringSaveFailed = Msg(
    'Économie could not save this recurring item. Review the amount, date, account and bucket, then try again.',
    'Économie n’a pas pu enregistrer cet élément récurrent. Vérifiez le montant, la date, le compte et l’enveloppe, puis réessayez.',
  ); // [FR self-authored]
  static const archiveRecurring = Msg(
    'Archive recurring item',
    'Archiver l’élément récurrent',
  ); // [FR self-authored]
  static const archiveRecurringBody = Msg(
    'Future occurrences stop and past entries stay unchanged. Archive this recurring item?',
    'Les occurrences futures cessent et les opérations passées ne changent pas. Archiver cet élément récurrent?',
  ); // [FR self-authored]
  static const restoreRecurring = Msg(
    'Restore recurring item',
    'Restaurer l’élément récurrent',
  ); // [FR self-authored]
  static const dueNow = Msg('Due now', 'Dû maintenant'); // [FR self-authored]
  static const dueReviewBody = Msg(
    'These exact repeats need your decision before history changes.',
    'Ces répétitions exactes ont besoin de votre décision avant que l’historique change.',
  ); // [FR self-authored]
  static const logNow = Msg('Log now', 'Enregistrer'); // [FR self-authored]
  static const skipNow = Msg('Skip this time', 'Sauter cette fois'); // [FR self-authored]
  static const reviewNeeded = Msg('Review needed', 'Révision nécessaire'); // [FR self-authored]
  static const reviewDependencyHint = Msg(
    'The linked account or bucket is missing, archived or no longer matches this item. Fix it, then log or skip this occurrence.',
    'Le compte ou l’enveloppe lié est manquant, archivé ou ne correspond plus à cet élément. Corrigez-le, puis enregistrez ou sautez cette occurrence.',
  ); // [FR self-authored]
  static const reviewAccountMissing = Msg(
    'The linked account is missing.',
    'Le compte lié est manquant.',
  ); // [FR self-authored]
  static const reviewAccountArchived = Msg(
    'The linked account is archived.',
    'Le compte lié est archivé.',
  ); // [FR self-authored]
  static const reviewBucketMissing = Msg(
    'The linked bucket is missing.',
    'L’enveloppe liée est manquante.',
  ); // [FR self-authored]
  static const reviewBucketArchived = Msg(
    'The linked bucket is archived.',
    'L’enveloppe liée est archivée.',
  ); // [FR self-authored]
  static const reviewCurrencyMismatch = Msg(
    'The linked account or bucket no longer uses the same currency.',
    'Le compte ou l’enveloppe lié n’utilise plus la même devise.',
  ); // [FR self-authored]
  static const reviewBalanceOutOfBounds = Msg(
    'Saving this occurrence would push the account outside the exact range Économie can safely represent.',
    'L’enregistrement de cette occurrence pousserait le compte hors de la plage exacte qu’Économie peut représenter de façon sûre.',
  ); // [FR self-authored]
  static const reviewOrderingAmbiguous = Msg(
    'This repeat is date-only, and the account was checked on that same date. Économie cannot know whether it belongs before or after the check. Add it manually with exact time if it really happened, or skip this occurrence.',
    'Cette répétition n’a qu’une date, et le compte a été vérifié à cette même date. Économie ne peut pas savoir si elle appartient avant ou après la vérification. Ajoutez-la manuellement avec l’heure exacte si elle a vraiment eu lieu, ou sautez cette occurrence.',
  ); // [FR self-authored]
  static const occurrenceActionFailed = Msg(
    'Économie could not update that occurrence. The recurring item may have changed; review it and try again.',
    'Économie n’a pas pu mettre à jour cette occurrence. L’élément récurrent a peut-être changé; vérifiez-le et réessayez.',
  ); // [FR self-authored]

  static const checkAccount = Msg('Check this account', 'Vérifier ce compte'); // [FR self-authored]
  static const checkAccountTitle = Msg(
    'Check against reality',
    'Vérifier avec la réalité',
  ); // [FR self-authored]
  static const checkAccountBody = Msg(
    'Enter the balance you actually see right now. Économie records one exact correction from this moment forward; it does not rewrite old entries.',
    'Inscrivez le solde que vous voyez réellement maintenant. Économie enregistre une correction exacte à partir de ce moment; il ne réécrit pas les anciennes opérations.',
  ); // [FR self-authored]
  static const observedBalance = Msg('Observed balance', 'Solde observé'); // [FR self-authored]
  static const saveCheck = Msg('Save check', 'Enregistrer la vérification'); // [FR self-authored]
  static const checkSaveFailed = Msg(
    'Économie could not save this account check. Review the amount and try again.',
    'Économie n’a pas pu enregistrer cette vérification du compte. Vérifiez le montant et réessayez.',
  ); // [FR self-authored]
  static const checkMatched = Msg(
    'The ledger already matched that balance.',
    'Le registre correspondait déjà à ce solde.',
  ); // [FR self-authored]
  static const checkAdjusted = Msg(
    'Économie applied an exact correction of {difference}.',
    'Économie a appliqué une correction exacte de {difference}.',
  ); // [FR self-authored]
  static const checkHistory = Msg(
    'Check history',
    'Historique des vérifications',
  ); // [FR self-authored]
  static const noCheckHistory = Msg(
    'No checks recorded yet.',
    'Aucune vérification enregistrée encore.',
  ); // [FR self-authored]
  static const ledgerWas = Msg('Ledger was', 'Le registre était'); // [FR self-authored]
  static const observedWas = Msg('Observed was', 'Le solde observé était'); // [FR self-authored]
  static const exactDifference = Msg('Difference', 'Différence'); // [FR self-authored]

  static const backupIntro = Msg(
    'Backups are encrypted with your passphrase. Économie cannot recover a forgotten passphrase.',
    'Les copies sont chiffrées avec votre phrase secrète. Économie ne peut pas récupérer une phrase secrète oubliée.',
  ); // [FR self-authored]
  static const createEncryptedBackup = Msg(
    'Create encrypted backup',
    'Créer une copie chiffrée',
  ); // [FR self-authored]
  static const backupPassphrase = Msg(
    'Backup passphrase',
    'Phrase secrète de la copie',
  ); // [FR self-authored]
  static const confirmPassphrase = Msg(
    'Confirm passphrase',
    'Confirmer la phrase secrète',
  ); // [FR self-authored]
  static const passphraseRule = Msg(
    'Use at least 12 characters. Write it down somewhere safe before saving the backup.',
    'Utilisez au moins 12 caractères. Notez-la en lieu sûr avant d’enregistrer la copie.',
  ); // [FR self-authored]
  static const passphraseMismatch = Msg(
    'The two passphrases do not match.',
    'Les deux phrases secrètes ne correspondent pas.',
  ); // [FR self-authored]
  static const createBackup = Msg('Create backup', 'Créer la copie'); // [FR self-authored]
  static const backupCreated = Msg(
    'The backup file was finished and Économie recorded the result.',
    'Le fichier de copie a été terminé et Économie a enregistré le résultat.',
  ); // [FR self-authored]
  static const backupCreateFailed = Msg(
    'Économie could not create or finish this backup. Nothing was silently saved.',
    'Économie n’a pas pu créer ou terminer cette copie. Rien n’a été enregistré silencieusement.',
  ); // [FR self-authored]
  static const artifactOutcomeUnknown = Msg(
    'This device cannot say what happened to the file. Choose the true result so Économie’s receipt is accurate.',
    'Cet appareil ne peut pas dire ce qui est arrivé au fichier. Choisissez le vrai résultat pour que le reçu d’Économie soit exact.',
  ); // [FR self-authored]
  static const artifactWasSaved = Msg('It was saved', 'Il a été enregistré'); // [FR self-authored]
  static const artifactWasShared = Msg('It was shared', 'Il a été partagé'); // [FR self-authored]
  static const artifactWasDiscarded = Msg(
    'I discarded it',
    'Je l’ai abandonné',
  ); // [FR self-authored]
  static const artifactDidFail = Msg('It failed', 'Cela a échoué'); // [FR self-authored]
  static const artifactDiscarded = Msg(
    'The generated file was discarded and Économie recorded that choice.',
    'Le fichier généré a été abandonné et Économie a enregistré ce choix.',
  ); // [FR self-authored]
  static const restoreEncryptedBackup = Msg(
    'Restore encrypted backup',
    'Restaurer une copie chiffrée',
  ); // [FR self-authored]
  static const chooseBackupFile = Msg(
    'Choose backup file',
    'Choisir le fichier de copie',
  ); // [FR self-authored]
  static const backupFileChosen = Msg(
    'File chosen: {name}',
    'Fichier choisi : {name}',
  ); // [FR self-authored]
  static const reviewBackup = Msg('Review backup', 'Examiner la copie'); // [FR self-authored]
  static const restoreNow = Msg('Restore now', 'Restaurer maintenant'); // [FR self-authored]
  static const backupFreshTarget = Msg(
    'This backup can become the ledger on this device.',
    'Cette copie peut devenir le registre sur cet appareil.',
  ); // [FR self-authored]
  static const backupSameVault = Msg(
    'This backup belongs to this same ledger. Matching rows are not duplicated.',
    'Cette copie appartient à ce même registre. Les lignes identiques ne sont pas dupliquées.',
  ); // [FR self-authored]
  static const backupDifferentVault = Msg(
    'This backup comes from a different ledger. Restoring merges it into the ledger already here without adopting the other identity.',
    'Cette copie provient d’un registre différent. La restauration la fusionne dans le registre déjà ici sans adopter l’autre identité.',
  ); // [FR self-authored]
  static const backupPreviewCounts = Msg(
    'Rows that can be added: {insertable}. Rows already identical: {identical}. Conflicting rows: {conflicting}. Rows blocked because they were deleted here: {tombstoned}.',
    'Lignes pouvant être ajoutées : {insertable}. Lignes déjà identiques : {identical}. Lignes en conflit : {conflicting}. Lignes bloquées parce qu’elles ont été supprimées ici : {tombstoned}.',
  ); // [FR self-authored]
  static const backupConflictsStop = Msg(
    'Conflicting rows stop the whole restore. Export or review the conflict before trying again.',
    'Les lignes en conflit arrêtent toute la restauration. Exportez ou examinez le conflit avant de réessayer.',
  ); // [FR self-authored]
  static const confirmMergeBackup = Msg(
    'I understand this merges another ledger into the data already on this device.',
    'Je comprends que cela fusionne un autre registre dans les données déjà sur cet appareil.',
  ); // [FR self-authored]
  static const restoreComplete = Msg(
    'Restore finished. Économie reloaded the ledger without duplicating matching rows.',
    'La restauration est terminée. Économie a rechargé le registre sans dupliquer les lignes identiques.',
  ); // [FR self-authored]
  static const restoreFailed = Msg(
    'Économie could not restore this backup. Check the file and passphrase; nothing partial was written.',
    'Économie n’a pas pu restaurer cette copie. Vérifiez le fichier et la phrase secrète; rien de partiel n’a été écrit.',
  ); // [FR self-authored]
  static const csvExportTitle = Msg('Exact CSV export', 'Export CSV exact'); // [FR self-authored]
  static const csvExportBody = Msg(
    'Create a human-readable exact CSV for the dates you choose. Empty dates include everything.',
    'Créez un CSV exact lisible pour les dates choisies. Des dates vides incluent tout.',
  ); // [FR self-authored]
  static const startDateOptional = Msg(
    'Start date (optional)',
    'Date de début (facultative)',
  ); // [FR self-authored]
  static const endDateOptional = Msg(
    'End date (optional)',
    'Date de fin (facultative)',
  ); // [FR self-authored]
  static const dateHint = Msg('YYYY-MM-DD', 'AAAA-MM-JJ'); // [FR self-authored]
  static const createCsv = Msg('Create CSV', 'Créer le CSV'); // [FR self-authored]
  static const csvCreated = Msg(
    'The CSV file was finished and Économie recorded the result.',
    'Le fichier CSV a été terminé et Économie a enregistré le résultat.',
  ); // [FR self-authored]
  static const csvCreateFailed = Msg(
    'Économie could not create or finish this CSV. Check the dates and try again.',
    'Économie n’a pas pu créer ou terminer ce CSV. Vérifiez les dates et réessayez.',
  ); // [FR self-authored]
  static const eraseLocalData = Msg(
    'Erase local data',
    'Effacer les données locales',
  ); // [FR self-authored]
  static const eraseLocalBody = Msg(
    'This permanently erases the ledger contents in this app on this device, including the local encrypted vault and the secret key kept by the app. Backup files you already saved are separate. Setup is offered again; other device preferences stay in place. This cannot be undone.',
    'Cela efface définitivement le contenu du registre dans cette app sur cet appareil, y compris le coffre chiffré local et la clé secrète conservée par l’app. Les copies déjà enregistrées sont séparées. La configuration est proposée de nouveau; les autres préférences de l’appareil restent en place. Cela ne peut pas être annulé.',
  ); // [FR self-authored]
  static const eraseLocalConfirm = Msg(
    'Erase permanently',
    'Effacer définitivement',
  ); // [FR self-authored]
  static const eraseComplete = Msg(
    'Local ledger data was erased. Setup is available again.',
    'Les données locales du registre ont été effacées. La configuration est de nouveau disponible.',
  ); // [FR self-authored]
  static const eraseFailed = Msg(
    'Économie could not erase the local ledger. Try again.',
    'Économie n’a pas pu effacer le registre local. Réessayez.',
  ); // [FR self-authored]
  static const artifactHistory = Msg(
    'File history',
    'Historique des fichiers',
  ); // [FR self-authored]
  static const noArtifactHistory = Msg(
    'No backup or export files have been created yet.',
    'Aucun fichier de copie ou d’export n’a encore été créé.',
  ); // [FR self-authored]
  static const artifactGenerated = Msg('generated', 'généré'); // [FR self-authored]
  static const artifactSaved = Msg('saved', 'enregistré'); // [FR self-authored]
  static const artifactShared = Msg('shared', 'partagé'); // [FR self-authored]
  static const artifactDiscardedEvent = Msg('discarded', 'abandonné'); // [FR self-authored]
  static const artifactSaveFailedEvent = Msg(
    'save failed',
    'enregistrement échoué',
  ); // [FR self-authored]
  static const artifactBackupKind = Msg('backup', 'copie'); // [FR self-authored]
  static const artifactCsvKind = Msg('CSV export', 'export CSV'); // [FR self-authored]

  static const aiInsights = Msg('AI insights', 'Interprétations par IA'); // [FR self-authored]
  static const aiInsightsBody = Msg(
    'Optional AI can write a careful interpretation beside the exact activity facts. Économie does not use a Dutiva-hosted AI service, and the AI never changes your ledger.',
    'Une IA facultative peut rédiger une interprétation prudente à côté des faits exacts. Économie n’utilise pas de service d’IA hébergé par Dutiva, et l’IA ne modifie jamais votre registre.',
  ); // [FR self-authored]
  static const aiDeviceUnavailable = Msg(
    'On-device AI is not available in Wave R1 because the device capability evidence is not ready.',
    'L’IA sur l’appareil n’est pas disponible dans la vague R1 parce que la preuve de capacité de l’appareil n’est pas prête.',
  ); // [FR self-authored]
  static const aiEndpointMode = Msg(
    'Your own endpoint',
    'Votre propre point d’accès',
  ); // [FR self-authored]
  static const aiEndpointBody = Msg(
    'Enter an OpenAI-compatible endpoint you choose and control access to that can return structured JSON answers. The address, model and optional key stay encrypted on this device and are never sent to Dutiva.',
    'Entrez un point d’accès compatible OpenAI que vous choisissez et dont vous contrôlez l’accès, capable de retourner des réponses JSON structurées. L’adresse, le modèle et la clé facultative restent chiffrés sur cet appareil et ne sont jamais envoyés à Dutiva.',
  ); // [FR self-authored]
  static const endpointAddress = Msg(
    'Endpoint address',
    'Adresse du point d’accès',
  ); // [FR self-authored]
  static const endpointModel = Msg('Model name', 'Nom du modèle'); // [FR self-authored]
  static const endpointKey = Msg(
    'Endpoint key (optional)',
    'Clé du point d’accès (facultative)',
  ); // [FR self-authored]
  static const endpointKeyHelp = Msg(
    'Leave the key blank to keep the one already saved for the same endpoint. Changing or clearing the endpoint removes the saved key; changing it also requires consent again.',
    'Laissez la clé vide pour conserver celle déjà enregistrée pour le même point d’accès. Changer ou effacer le point d’accès supprime la clé enregistrée; le changer exige aussi un nouveau consentement.',
  ); // [FR self-authored]
  static const saveEndpoint = Msg(
    'Save endpoint',
    'Enregistrer le point d’accès',
  ); // [FR self-authored]
  static const clearEndpoint = Msg(
    'Clear endpoint',
    'Effacer le point d’accès',
  ); // [FR self-authored]
  static const clearEndpointConfirm = Msg(
    'This removes the endpoint address, model and saved key from this device. Consent is revoked separately if you choose.',
    'Cela supprime l’adresse, le modèle et la clé enregistrée de cet appareil. Le consentement est retiré séparément si vous le choisissez.',
  ); // [FR self-authored]
  static const endpointSaved = Msg(
    'Endpoint saved on this device.',
    'Point d’accès enregistré sur cet appareil.',
  ); // [FR self-authored]
  static const endpointSaveFailed = Msg(
    'Économie could not save this endpoint. Check the address and model name.',
    'Économie n’a pas pu enregistrer ce point d’accès. Vérifiez l’adresse et le nom du modèle.',
  ); // [FR self-authored]
  static const endpointCleared = Msg(
    'Endpoint and saved key cleared from this device.',
    'Point d’accès et clé enregistrée effacés de cet appareil.',
  ); // [FR self-authored]
  static const endpointClearFailed = Msg(
    'Économie could not clear the endpoint. Try again.',
    'Économie n’a pas pu effacer le point d’accès. Réessayez.',
  ); // [FR self-authored]
  static const endpointPrivateLabel = Msg(
    'Private or local network',
    'Réseau privé ou local',
  ); // [FR self-authored]
  static const endpointCloudLabel = Msg(
    'Outside this device',
    'À l’extérieur de cet appareil',
  ); // [FR self-authored]
  static const endpointCredentialSaved = Msg(
    'A key is saved for this endpoint.',
    'Une clé est enregistrée pour ce point d’accès.',
  ); // [FR self-authored]
  static const endpointNoCredential = Msg(
    'No key is saved for this endpoint.',
    'Aucune clé n’est enregistrée pour ce point d’accès.',
  ); // [FR self-authored]
  static const consentEndpoint = Msg(
    'Allow AI interpretations with this endpoint',
    'Autoriser les interprétations par IA avec ce point d’accès',
  ); // [FR self-authored]
  static const revokeAiConsent = Msg(
    'Withdraw consent',
    'Retirer le consentement',
  ); // [FR self-authored]
  static const aiConsentGiven = Msg(
    'Consent is on. You can withdraw it at any time.',
    'Le consentement est actif. Vous pouvez le retirer en tout temps.',
  ); // [FR self-authored]
  static const aiConsentOff = Msg(
    'Consent is off. No AI request is sent.',
    'Le consentement est désactivé. Aucune demande d’IA n’est envoyée.',
  ); // [FR self-authored]
  static const aiConsentFailed = Msg(
    'Économie could not save the consent choice. Try again.',
    'Économie n’a pas pu enregistrer le choix de consentement. Réessayez.',
  ); // [FR self-authored]
  static const aiDataDisclosureTitle = Msg(
    'What may be sent',
    'Ce qui peut être envoyé',
  ); // [FR self-authored]
  static const aiDataDisclosureBody = Msg(
    'When you explicitly ask for an interpretation, the request can include qualitative totals, trends, budget positions, bucket names, and relevant transaction titles, notes, types, feelings and tax-review flags. Exact amount and date fields stay on this device and are shown separately. If the endpoint is outside this device, the included details leave this device and go to {endpoint}.',
    'Lorsque vous demandez explicitement une interprétation, la demande peut inclure les totaux qualitatifs, tendances, positions budgétaires, noms d’enveloppes et les titres, notes, types, sentiments et indicateurs fiscaux pertinents des opérations. Les champs de montant et de date exacts restent sur cet appareil et sont affichés séparément. Si le point d’accès est à l’extérieur de cet appareil, les détails inclus quittent cet appareil et sont envoyés à {endpoint}.',
  ); // [FR self-authored]
  static const aiNoAutomaticUse = Msg(
    'Nothing is sent automatically. The AI cannot add, change or delete ledger entries.',
    'Rien n’est envoyé automatiquement. L’IA ne peut pas ajouter, modifier ni supprimer des opérations.',
  ); // [FR self-authored]
  static const understandAiConsent = Msg(
    'I understand and allow it',
    'Je comprends et je l’autorise',
  ); // [FR self-authored]
  static const aiAuditCount = Msg(
    'Validated interpretations recorded locally: {count}',
    'Interprétations validées enregistrées localement : {count}',
  ); // [FR self-authored]
  static const writeAiInterpretation = Msg(
    'Write AI interpretation',
    'Rédiger une interprétation par IA',
  ); // [FR self-authored]
  static const aiWorking = Msg(
    'Writing a careful interpretation…',
    'Rédaction d’une interprétation prudente…',
  ); // [FR self-authored]
  static const aiNeedsSetupTitle = Msg(
    'AI interpretation is not ready',
    'L’interprétation par IA n’est pas prête',
  ); // [FR self-authored]
  static const aiNeedsSetupBody = Msg(
    'Configure your own endpoint and consent in Settings. The exact facts above remain available without AI.',
    'Configurez votre propre point d’accès et le consentement dans Réglages. Les faits exacts ci-dessus restent disponibles sans IA.',
  ); // [FR self-authored]
  static const aiNeedsConsentBody = Msg(
    'Consent is off, so no AI request is sent. The exact facts above remain available.',
    'Le consentement est désactivé; aucune demande d’IA n’est envoyée. Les faits exacts ci-dessus restent disponibles.',
  ); // [FR self-authored]
  static const aiNeedsActivityBody = Msg(
    'Add at least one income, expense or refund entry before asking for an interpretation. Exact entry facts remain available without AI.',
    'Ajoutez au moins une entrée de revenu, dépense ou remboursement avant de demander une interprétation. Les faits exacts des entrées restent disponibles sans IA.',
  ); // [FR self-authored]
  static const aiProvisionalTitle = Msg(
    'Provisional, not permission to spend',
    'Provisoire, pas une permission de dépenser',
  ); // [FR self-authored]
  static const aiProvisionalBody = Msg(
    'This is uncertain because bills, debts, savings goals, tax set-asides, bank truth and reconciliation freshness may be missing. It is not exact safe-to-spend, bank truth, investment advice or a reason for automatic action.',
    'Ceci est incertain parce que les factures, dettes, objectifs d’épargne, sommes mises de côté pour impôts, la réalité bancaire et la fraîcheur du rapprochement peuvent manquer. Ce n’est ni un montant exact disponible, ni la réalité bancaire, ni un conseil de placement, ni une raison d’action automatique.',
  ); // [FR self-authored]
  static const paceProjectionLabel = Msg(
    'Arithmetic month-end pace',
    'Rythme arithmétique de fin de mois',
  ); // [FR self-authored]
  static const exactFactsBesideAi = Msg(
    'Exact facts beside this interpretation',
    'Faits exacts à côté de cette interprétation',
  ); // [FR self-authored]
  static const aiEvidenceLabel = Msg('Evidence', 'Preuve'); // [FR self-authored]
  static const aiModelLabel = Msg(
    'Model {model} at {endpoint}',
    'Modèle {model} à {endpoint}',
  ); // [FR self-authored]
  static const aiStanceInsufficient = Msg(
    'Not enough evidence for even a broad money position.',
    'Pas assez de preuves même pour une position financière générale.',
  ); // [FR self-authored]
  static const aiStanceCautious = Msg(
    'The evidence suggests a cautious money position.',
    'Les preuves suggèrent une position financière prudente.',
  ); // [FR self-authored]
  static const aiStancePressure = Msg(
    'The evidence suggests spending pressure.',
    'Les preuves suggèrent une pression de dépenses.',
  ); // [FR self-authored]
  static const aiStanceComfortable = Msg(
    'The evidence suggests relative room, still with important missing information.',
    'Les preuves suggèrent une marge relative, avec des informations importantes qui peuvent encore manquer.',
  ); // [FR self-authored]
  static const aiStaleBody = Msg(
    'The app refreshed after this interpretation, so the old wording is hidden because it may be out of date. Write a new interpretation when you want one.',
    'L’application a été actualisée après cette interprétation, donc l’ancien texte est masqué parce qu’il peut être périmé. Rédigez une nouvelle interprétation lorsque vous le souhaitez.',
  ); // [FR self-authored]
  static const aiGenerationFailed = Msg(
    'Économie could not produce a safe AI interpretation. The exact activity facts above are still available.',
    'Économie n’a pas pu produire une interprétation par IA sûre. Les faits exacts d’activité ci-dessus restent disponibles.',
  ); // [FR self-authored]

  static const failed = Msg(
    'Something went wrong. Try again.',
    'Un problème est survenu. Réessayez.',
  ); // [FR self-authored]
}
