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
    'We’ll email you a 6-digit code. No password needed.',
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
    'That code didn’t work. Check it, or ask for a new one.',
    'Ce code n’a pas fonctionné. Vérifiez-le ou demandez-en un nouveau.',
  ); // [FR self-authored]
  static const tooMany = Msg(
    'Too many tries. Wait a minute, then try again.',
    'Trop d’essais. Attendez une minute, puis réessayez.',
  ); // [FR self-authored]
  static const offline = Msg(
    'You’re offline. Connect, then try again.',
    'Vous êtes hors ligne. Connectez-vous, puis réessayez.',
  ); // [FR self-authored]
  static const serverError = Msg(
    'Something went wrong on our side. Try again in a moment.',
    'Un problème est survenu de notre côté. Réessayez dans un moment.',
  ); // [FR self-authored]
  static const notConfigured = Msg(
    'This build has no server set, so it can’t open a desk.',
    'Cette version n’a pas de serveur configuré : elle ne peut pas ouvrir de bureau.',
  ); // [FR self-authored]
  static const openElsewhere = Msg(
    'Dutiva Press is open in another window or tab. Close it there and it opens here.',
    'Dutiva Presse est ouverte dans une autre fenêtre ou un autre onglet. Fermez-la là-bas et elle s’ouvrira ici.',
  ); // [FR self-authored]
  static const useHere = Msg('Use it here', 'L’utiliser ici'); // [FR self-authored]
  static const storeError = Msg(
    'This device’s copy couldn’t be opened.',
    'La copie de cet appareil n’a pas pu être ouverte.',
  ); // [FR self-authored]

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

  // The team, export and account erasure.
  static const team = Msg('Team', 'Équipe'); // [FR self-authored]
  static const teamIntro = Msg(
    'Invite someone by email; they join when they sign in with that address.',
    'Invitez une personne par courriel; elle se joint à l’équipe en se connectant avec cette adresse.',
  ); // [FR self-authored]
  static const inviteEmail = Msg('Their email', 'Son courriel'); // [FR self-authored]
  static const inviteRole = Msg('Role', 'Rôle'); // [FR self-authored]
  static const invite = Msg('Invite', 'Inviter'); // [FR self-authored]
  static const invited = Msg('Invited', 'Invitée'); // [FR self-authored]
  static const withdraw = Msg('Withdraw', 'Retirer'); // [FR self-authored]
  static const remove = Msg('Remove', 'Retirer'); // [FR self-authored]
  static const owner = Msg('Owner', 'Propriétaire'); // [FR self-authored]
  static const admin = Msg('Admin', 'Administrateur'); // [FR self-authored]
  static const member = Msg('Member', 'Membre'); // [FR self-authored]
  static const teamOffline = Msg(
    'The team could not be read. Connect, then try again.',
    'L’équipe n’a pas pu être lue. Connectez-vous, puis réessayez.',
  ); // [FR self-authored]
  static const website = Msg(
    'Organization website',
    'Site Web de l’organisation',
  ); // [FR self-authored]
  static const websiteNote = Msg(
    'Paige uses its domain to tell a citation from a bare mention in AI answers.',
    'Paige utilise son domaine pour distinguer une citation d’une simple mention dans les réponses d’IA.',
  ); // [FR self-authored]
  static const exportData = Msg('Export your data', 'Exporter vos données'); // [FR self-authored]
  static const exportBody = Msg(
    'A copy of everything you may read in this organization, as this device holds it. Sync first for the latest copy.',
    'Une copie de tout ce que vous pouvez lire dans cette organisation, telle que cet appareil la conserve. Synchronisez d’abord pour la plus récente copie.',
  ); // [FR self-authored]
  static const exportNow = Msg('Save the copy', 'Enregistrer la copie'); // [FR self-authored]
  static const exported = Msg(
    'The copy was saved.',
    'La copie a été enregistrée.',
  ); // [FR self-authored]
  static const deleteAccount = Msg(
    'Delete your Press account',
    'Supprimer votre compte Presse',
  ); // [FR self-authored]
  static const deleteAccountAsk = Msg(
    'Delete your Press account?',
    'Supprimer votre compte Presse?',
  ); // [FR self-authored]
  static const deleteAccountBody = Msg(
    // [FR self-authored]
    'Your sign-in, conversations, files, invitations and memberships are erased. The organizations’ desk records stay with them. This cannot be undone.',
    'Votre connexion, vos conversations, fichiers, invitations et adhésions sont effacés. Les dossiers de presse des organisations leur appartiennent et demeurent. Cette action est irréversible.',
  );
  static const deleteAccountNote = Msg(
    'Export first if you need a copy. The last owner of a team must name another owner first.',
    'Exportez d’abord si vous avez besoin d’une copie. Le dernier propriétaire d’une équipe doit d’abord nommer un autre propriétaire.',
  ); // [FR self-authored]
  static const help = Msg('Help', 'Aide'); // [FR self-authored]
  static const helpBody = Msg(
    'Questions about Press? Write to support@dutiva.ca. You never need to talk to anyone to use Dutiva Press.',
    'Des questions sur Presse? Écrivez à support@dutiva.ca. Vous n’avez jamais besoin de parler à quelqu’un pour utiliser Dutiva Presse.',
  ); // [FR self-authored]
  static const emailSupport = Msg('Email support', 'Écrire au soutien'); // [FR self-authored]
  static const closeOrganization = Msg(
    'Close the organization',
    'Fermer l’organisation',
  ); // [FR self-authored]
  static const closeOrganizationAsk = Msg('Close {name}?', 'Fermer {name}?'); // [FR self-authored]
  static const closeOrganizationBody = Msg(
    'It closes to everyone at once. The server purges every record and file after 30 days unless an owner keeps it first. Type its exact name to close it.',
    'Elle se ferme à tous aussitôt. Le serveur purge tous les dossiers et fichiers après 30 jours, à moins qu’un propriétaire la conserve avant. Tapez son nom exact pour la fermer.',
  ); // [FR self-authored]
  static const typeOrganizationName = Msg(
    'Type the organization’s name',
    'Tapez le nom de l’organisation',
  ); // [FR self-authored]
  static const closingOrganization = Msg(
    'Closing soon',
    'Fermeture prochaine',
  ); // [FR self-authored]
  static const closingOrganizationBody = Msg(
    'This organization is closed to new work. Export what you need; an owner can keep it before the 30 days run out.',
    'Cette organisation est fermée au nouveau travail. Exportez ce dont vous avez besoin; un propriétaire peut la conserver avant la fin des 30 jours.',
  ); // [FR self-authored]
  static const keepOrganization = Msg(
    'Keep the organization',
    'Conserver l’organisation',
  ); // [FR self-authored]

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
    'You’ll no longer see its desk, and its copy leaves this device. An admin can invite you again.',
    'Vous ne verrez plus son bureau, et sa copie quitte cet appareil. Un administrateur peut vous inviter de nouveau.',
  );
  static const stay = Msg('Stay', 'Rester'); // [FR self-authored]
  static const lastOwner = Msg(
    // [FR self-authored]
    'You’re its only owner, so you can’t leave it yet.',
    'Personne d’autre n’en est propriétaire : vous ne pouvez pas encore la quitter.',
  );
  static const language = Msg('Language', 'Langue'); // [FR self-authored]
  static const theme = Msg('Theme', 'Thème'); // [FR self-authored]
  static const themeSystem = Msg('Device', 'Appareil'); // [FR self-authored]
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
    'The Desk shows only what’s coming up.',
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
    'That didn’t go through. Try again.',
    'Cela n’a pas fonctionné. Réessayez.',
  ); // [FR self-authored]
  static const conflict = Msg(
    // [FR self-authored]
    'Dutiva has a newer version of this record.',
    'Dutiva a une version plus récente de ce dossier.',
  );
  static const useServerVersion = Msg(
    // [FR self-authored]
    'Use Dutiva’s version',
    'Utiliser la version de Dutiva',
  );
  static const tryDeviceChange = Msg(
    // [FR self-authored]
    'Try this device’s change again',
    'Réessayer le changement de cet appareil',
  );
  static const useServerVersionBody = Msg(
    // [FR self-authored]
    'The version already accepted by Dutiva replaces the conflicting change on this device, or removes it if Dutiva no longer has that record.',
    'La version déjà acceptée par Dutiva remplace le changement en conflit sur cet appareil, ou le supprime si Dutiva n’a plus ce dossier.',
  );
  static const tryDeviceChangeBody = Msg(
    // [FR self-authored]
    'Dutiva is asked to apply this device’s change over the newer version it has. If the change was a deletion, the record is deleted again.',
    'Dutiva est invité à appliquer le changement de cet appareil plutôt que la version plus récente qu’il détient. Si le changement était une suppression, le dossier est supprimé de nouveau.',
  );

  /// The standing line: the desk records, people publish.
  static const recordsNote = Msg(
    // [FR self-authored]
    'Press keeps your desk’s record. It never sends, posts or publishes for you.',
    'Presse tient le registre de votre bureau. Elle n’envoie, ne publie et ne diffuse jamais rien à votre place.',
  );
}
