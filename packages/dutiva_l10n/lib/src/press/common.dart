part of '../../press.dart';

/// The app, its shell, signing in, the door and settings.
abstract final class PressCommon {
  static const appName = Msg('Dutiva Press', 'Dutiva Presse'); // [FR self-authored]

  // The five destinations.
  static const desk = Msg('Desk', 'Bureau'); // [FR self-authored]
  static const plan = Msg('Plan', 'Plan'); // [FR self-authored]
  static const studio = Msg('Studio', 'Studio'); // [FR self-authored]
  static const media = Msg('Media', 'Médias'); // [FR self-authored]
  static const signal = Msg('Signal', 'Échos'); // [FR self-authored]

  // Signing in.
  static const signInTitle = Msg(
    'Sign in to Dutiva Press',
    'Connexion à Dutiva Presse',
  ); // [FR self-authored]
  static const signInIntro = Msg(
    // [FR self-authored]
    'We will email you a 6-digit code. No password needed.',
    'Nous vous enverrons un code à 6 chiffres par courriel. Aucun mot de passe.',
  );
  static const email = Msg('Work email', 'Courriel professionnel'); // [FR self-authored]
  static const sendCode = Msg('Email me a code', 'M’envoyer un code'); // [FR self-authored]
  static const codeTitle = Msg('Check your email', 'Vérifiez vos courriels'); // [FR self-authored]
  static const codeIntro = Msg(
    'Enter the 6-digit code we sent to {email}.',
    'Entrez le code à 6 chiffres envoyé à {email}.',
  ); // [FR self-authored]
  static const code = Msg('Code', 'Code'); // [FR self-authored]
  static const verify = Msg('Sign in', 'Se connecter'); // [FR self-authored]
  static const otherEmail = Msg(
    'Use another email',
    'Utiliser un autre courriel',
  ); // [FR self-authored]
  static const badEmail = Msg(
    'Enter a valid email.',
    'Entrez un courriel valide.',
  ); // [FR self-authored]
  static const badCode = Msg(
    'That code did not work. Check it, or ask for a new one.',
    'Ce code n’a pas fonctionné. Vérifiez-le ou demandez-en un nouveau.',
  ); // [FR self-authored]
  static const tooMany = Msg(
    'Too many tries. Wait a minute, then try again.',
    'Trop d’essais. Attendez une minute, puis réessayez.',
  ); // [FR self-authored]
  static const offline = Msg(
    'You are offline. Connect, then try again.',
    'Vous êtes hors ligne. Connectez-vous, puis réessayez.',
  ); // [FR self-authored]
  static const serverError = Msg(
    'Something went wrong on our side. Try again in a moment.',
    'Un problème est survenu de notre côté. Réessayez dans un moment.',
  ); // [FR self-authored]
  static const notConfigured = Msg(
    'This build has no server set, so it cannot open a desk.',
    'Cette version n’a pas de serveur configuré : elle ne peut pas ouvrir de bureau.',
  ); // [FR self-authored]
  static const openElsewhere = Msg(
    'Dutiva Press is open in another window or tab. Use it here instead, and that one steps aside.',
    'Dutiva Presse est ouvert dans une autre fenêtre ou un autre onglet. Utilisez-le plutôt ici, et l’autre cède sa place.',
  ); // [FR self-authored]
  static const useHere = Msg('Use it here', 'L’utiliser ici'); // [FR self-authored]
  static const storeError = Msg(
    'This device’s copy could not be opened.',
    'La copie de cet appareil n’a pas pu être ouverte.',
  ); // [FR self-authored]

  // The testing build: no server set, so a stand-in on this device opens
  // instead, signed in and empty (never a demo).
  static const testingNotice = Msg(
    // [FR self-authored]
    'Testing build: there’s no server yet, so nothing you do here is saved or sent.',
    'Version d’essai : il n’y a pas encore de serveur, donc rien de ce que vous faites ici n’est enregistré ni envoyé.',
  );
  static const testingUnavailable = Msg(
    // [FR self-authored]
    'Not available in this testing build: it needs the server.',
    'Non disponible dans cette version d’essai : il faut le serveur.',
  );

  // The door.
  static const doorTitle = Msg(
    'Your organization’s desk',
    'Le bureau de votre organisation',
  ); // [FR self-authored]
  static const doorIntro = Msg(
    // [FR self-authored]
    'Name your organization to open its press desk. You can invite your team afterwards.',
    'Nommez votre organisation pour ouvrir son bureau de presse. Vous pourrez inviter votre équipe ensuite.',
  );
  static const orgName = Msg('Organization name', 'Nom de l’organisation'); // [FR self-authored]
  static const createOrg = Msg('Open the desk', 'Ouvrir le bureau'); // [FR self-authored]
  static const signOut = Msg('Sign out', 'Se déconnecter'); // [FR self-authored]
  static const signOutNote = Msg(
    // [FR self-authored]
    'Signing out erases this device’s copy of the desk, changes not yet sent included.',
    'La déconnexion efface la copie du bureau sur cet appareil, y compris les changements pas encore envoyés.',
  );

  // Settings.
  static const settings = Msg('Settings', 'Paramètres'); // [FR self-authored]
  static const organization = Msg('Organization', 'Organisation'); // [FR self-authored]
  static const switchOrg = Msg(
    'Work in this organization',
    'Travailler dans cette organisation',
  ); // [FR self-authored]
  static const leave = Msg(
    'Leave the organization',
    'Quitter l’organisation',
  ); // [FR self-authored]
  static const leaveAsk = Msg('Leave {name}?', 'Quitter {name}?'); // [FR self-authored]
  static const leaveBody = Msg(
    // [FR self-authored]
    'You will no longer see its desk, and its copy leaves this device. An admin can invite you again.',
    'Vous ne verrez plus son bureau, et sa copie quitte cet appareil. Un administrateur peut vous inviter de nouveau.',
  );
  static const stay = Msg('Stay', 'Rester'); // [FR self-authored]
  static const lastOwner = Msg(
    // [FR self-authored]
    'You are its only owner, so you cannot leave it yet.',
    'Vous en êtes le seul propriétaire : vous ne pouvez pas encore la quitter.',
  );
  static const language = Msg('Language', 'Langue'); // [FR self-authored]
  static const theme = Msg('Theme', 'Thème'); // [FR self-authored]
  static const themeSystem = Msg('System', 'Système'); // [FR self-authored]
  static const themeLight = Msg('Light', 'Clair'); // [FR self-authored]
  static const themeDark = Msg('Dark', 'Sombre'); // [FR self-authored]
  static const syncNow = Msg('Sync now', 'Synchroniser'); // [FR self-authored]
  static const syncFailed = Msg(
    'Not synced yet. Your changes are kept on this device.',
    'Pas encore synchronisé. Vos changements sont gardés sur cet appareil.',
  ); // [FR self-authored]

  // What each sensory and access setting does in Press.
  static const lowStimulationHint = Msg(
    'Taps and clicks leave no ripple, and nothing casts a shadow.',
    'Les touches et les clics ne laissent aucune onde, et rien ne projette d’ombre.',
  ); // [FR self-authored]
  static const reduceMotionHint = Msg(
    'Screens change at once, with no movement.',
    'Les écrans changent aussitôt, sans mouvement.',
  ); // [FR self-authored]
  static const hideCountsHint = Msg(
    'The Desk shows no numbers.',
    'Le Bureau n’affiche aucun chiffre.',
  ); // [FR self-authored]
  static const focusModeHint = Msg(
    'The Desk shows only what is coming up.',
    'Le Bureau n’affiche que ce qui s’en vient.',
  ); // [FR self-authored]

  // Shared words.
  static const save = Msg('Save', 'Enregistrer'); // [FR self-authored]
  static const add = Msg('Add', 'Ajouter'); // [FR self-authored]
  static const cancel = Msg('Cancel', 'Annuler'); // [FR self-authored]
  static const english = Msg('English', 'Anglais'); // [FR self-authored]
  static const french = Msg('French', 'Français'); // [FR self-authored]
  static const none = Msg('None', 'Aucun'); // [FR self-authored]
  static const pickDate = Msg('Choose a date', 'Choisir une date'); // [FR self-authored]
  static const clearDate = Msg('Clear the date', 'Effacer la date'); // [FR self-authored]
  static const pending = Msg('Not sent yet', 'Pas encore envoyé'); // [FR self-authored]
  static const refused = Msg(
    'Refused by the server',
    'Refusé par le serveur',
  ); // [FR self-authored]
  static const failed = Msg(
    'That did not go through. Try again.',
    'Cela n’a pas fonctionné. Réessayez.',
  ); // [FR self-authored]

  /// The standing line: the desk records, people publish.
  static const recordsNote = Msg(
    // [FR self-authored]
    'Press keeps your desk’s record. It never sends, posts or publishes for you.',
    'Presse tient le registre de votre bureau. Elle n’envoie, ne publie et ne diffuse jamais rien à votre place.',
  );
}
