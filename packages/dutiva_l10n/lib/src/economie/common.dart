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
    'No accounts yet. Account setup arrives in the next implementation step.',
    'Aucun compte encore. La configuration des comptes arrive à la prochaine étape de mise en œuvre.',
  ); // [FR self-authored]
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

  static const failed = Msg(
    'Something went wrong. Try again.',
    'Un problème est survenu. Réessayez.',
  ); // [FR self-authored]
}
