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
  static const dataControls = Msg('Data controls', 'Contrôles des données'); // [FR self-authored]
  static const dataControlsPending = Msg(
    'Backup, restore, export and erase controls are part of Wave R1, but their screens are not built yet.',
    'Les contrôles de sauvegarde, de restauration, d’exportation et d’effacement font partie de la vague R1, mais leurs écrans ne sont pas encore construits.',
  ); // [FR self-authored]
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

  static const recentEntries = Msg('Recent entries', 'Opérations récentes'); // [FR self-authored]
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

  static const failed = Msg(
    'Something went wrong. Try again.',
    'Un problème est survenu. Réessayez.',
  ); // [FR self-authored]
}
