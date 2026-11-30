part of '../../ops.dart';

/// The app, its shell, signing in, the door and settings.
abstract final class OpsCommon {
  static const appName = Msg('Dutiva Ops', 'Dutiva Opérations'); // [FR self-authored]

  // The five destinations (ADR-0023, decision 3).
  static const home = Msg('Home', 'Accueil'); // [FR self-authored]
  static const relationships = Msg('Relationships', 'Relations'); // [FR self-authored]
  static const work = Msg('Work', 'Travail'); // [FR self-authored]
  static const records = Msg('Records', 'Dossiers'); // [FR self-authored]
  static const entities = Msg('Entities', 'Entités'); // [FR self-authored]

  // Signing in.
  static const signInTitle = Msg(
    'Sign in to Dutiva Ops',
    'Connexion à Dutiva Opérations',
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
    'This build has no server set, so it cannot open an organization’s records.',
    'Cette version n’a pas de serveur configuré : elle ne peut pas ouvrir les dossiers d’une organisation.',
  ); // [FR self-authored]
  static const openElsewhere = Msg(
    'Dutiva Ops is open in another window or tab. Use it here instead, and that one steps aside.',
    'Dutiva Opérations est ouvert dans une autre fenêtre ou un autre onglet. Utilisez-le plutôt ici, et l’autre cède sa place.',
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
  static const doorTitle = Msg('Your organization', 'Votre organisation'); // [FR self-authored]
  static const doorIntro = Msg(
    // [FR self-authored]
    'Name your organization to open its records. You will be its owner, and can invite your team afterwards.',
    'Nommez votre organisation pour ouvrir ses dossiers. Vous en serez le propriétaire et pourrez inviter votre équipe ensuite.',
  );
  static const orgName = Msg('Organization name', 'Nom de l’organisation'); // [FR self-authored]
  static const createOrg = Msg(
    'Create the organization',
    'Créer l’organisation',
  ); // [FR self-authored]
  static const signOut = Msg('Sign out', 'Se déconnecter'); // [FR self-authored]
  static const signOutNote = Msg(
    // [FR self-authored]
    'Signing out erases this device’s copy of the records, changes not yet sent included.',
    'La déconnexion efface la copie des dossiers sur cet appareil, y compris les changements pas encore envoyés.',
  );

  // An access window that has passed.
  static const expiredTitle = Msg(
    'Your access has ended',
    'Votre accès a pris fin',
  ); // [FR self-authored]
  static const expiredBody = Msg(
    // [FR self-authored]
    'Your access to {name} ended on {day}. An owner or admin can extend it. You can also leave the organization.',
    'Votre accès à {name} a pris fin le {day}. Un propriétaire ou un administrateur peut le prolonger. Vous pouvez aussi quitter l’organisation.',
  );
  static const expiredBodyNoDay = Msg(
    // [FR self-authored]
    'Your access to {name} has ended. An owner or admin can extend it. You can also leave the organization.',
    'Votre accès à {name} a pris fin. Un propriétaire ou un administrateur peut le prolonger. Vous pouvez aussi quitter l’organisation.',
  );
  static const checkAgain = Msg('Check again', 'Vérifier de nouveau'); // [FR self-authored]

  // Settings.
  static const settings = Msg('Settings', 'Paramètres'); // [FR self-authored]
  static const organization = Msg('Organization', 'Organisation'); // [FR self-authored]
  static const yourRole = Msg('Your role: {role}', 'Votre rôle : {role}'); // [FR self-authored]
  static const yourModules = Msg(
    'Your modules: {modules}',
    'Vos modules : {modules}',
  ); // [FR self-authored]
  static const accessUntil = Msg(
    'Your access ends on {day}.',
    'Votre accès prend fin le {day}.',
  ); // [FR self-authored]
  static const switchOrg = Msg(
    'Work in this organization',
    'Travailler dans cette organisation',
  ); // [FR self-authored]
  static const expiredOrg = Msg('Access ended', 'Accès terminé'); // [FR self-authored]
  static const leave = Msg(
    'Leave the organization',
    'Quitter l’organisation',
  ); // [FR self-authored]
  static const leaveAsk = Msg('Leave {name}?', 'Quitter {name}?'); // [FR self-authored]
  static const leaveBody = Msg(
    // [FR self-authored]
    'You will no longer see its records, and their copy leaves this device. An owner or admin can invite you again.',
    'Vous ne verrez plus ses dossiers, et leur copie quitte cet appareil. Un propriétaire ou un administrateur peut vous inviter de nouveau.',
  );
  static const stay = Msg('Stay', 'Rester'); // [FR self-authored]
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

  // What each sensory and access setting does in Ops.
  static const lowStimulationHint = Msg(
    'Taps and clicks leave no ripple, and nothing casts a shadow.',
    'Les touches et les clics ne laissent aucune onde, et rien ne projette d’ombre.',
  ); // [FR self-authored]
  static const reduceMotionHint = Msg(
    'Screens change at once, with no movement.',
    'Les écrans changent aussitôt, sans mouvement.',
  ); // [FR self-authored]
  static const hideCountsHint = Msg(
    'Home shows no numbers.',
    'L’accueil n’affiche aucun chiffre.',
  ); // [FR self-authored]
  static const focusModeHint = Msg(
    'Home shows only what is due and what waits on you.',
    'L’accueil n’affiche que ce qui est dû et ce qui vous attend.',
  ); // [FR self-authored]

  // Shared words.
  static const save = Msg('Save', 'Enregistrer'); // [FR self-authored]
  static const add = Msg('Add', 'Ajouter'); // [FR self-authored]
  static const cancel = Msg('Cancel', 'Annuler'); // [FR self-authored]
  static const confirm = Msg('Confirm', 'Confirmer'); // [FR self-authored]
  static const edit = Msg('Edit', 'Modifier'); // [FR self-authored]
  static const none = Msg('None', 'Aucun'); // [FR self-authored]
  static const all = Msg('All', 'Tout'); // [FR self-authored]
  static const you = Msg('You', 'Vous'); // [FR self-authored]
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
  static const saved = Msg('Saved.', 'Enregistré.'); // [FR self-authored]
  static const readOnly = Msg(
    'You can read this, not change it.',
    'Vous pouvez consulter ceci, mais pas le modifier.',
  ); // [FR self-authored]
  static const notesEn = Msg('Notes (English)', 'Notes (anglais)'); // [FR self-authored]
  static const notesFr = Msg('Notes (French)', 'Notes (français)'); // [FR self-authored]
  static const currency = Msg('Currency (CAD, USD…)', 'Devise (CAD, USD…)'); // [FR self-authored]
  static const someone = Msg('A team member', 'Un membre de l’équipe'); // [FR self-authored]
  static const showMore = Msg('Show all {n}', 'Afficher les {n}'); // [FR self-authored]

  /// The standing line: Ops keeps the record, people act.
  static const recordsNote = Msg(
    // [FR self-authored]
    'Ops keeps your organization’s records. It never sends, files or signs anything for you.',
    'Opérations tient les dossiers de votre organisation. Il n’envoie, ne dépose et ne signe jamais rien à votre place.',
  );
}

/// The seven roles, as the server names them.
abstract final class OpsRoles {
  static const names = {
    'owner': Msg('Owner', 'Propriétaire'), // [FR self-authored]
    'admin': Msg('Admin', 'Administrateur'), // [FR self-authored]
    'manager': Msg('Manager', 'Gestionnaire'), // [FR self-authored]
    'professional': Msg('Professional', 'Professionnel'), // [FR self-authored]
    'member': Msg('Member', 'Membre'), // [FR self-authored]
    'consultant': Msg('Consultant', 'Consultant'), // [FR self-authored]
    'viewer': Msg('Viewer', 'Lecteur'), // [FR self-authored]
  };
}

/// The five modules, as the server names them.
abstract final class OpsModules {
  static const names = {
    'relationships': Msg('Relationships', 'Relations'), // [FR self-authored]
    'work': Msg('Work', 'Travail'), // [FR self-authored]
    'records': Msg('Records', 'Dossiers'), // [FR self-authored]
    'finance': Msg('Finance', 'Finances'), // [FR self-authored]
    'governance': Msg('Governance', 'Gouvernance'), // [FR self-authored]
  };
}

/// The team, its roles and invitations (owners and admins).
abstract final class OpsTeam {
  static const title = Msg('Team', 'Équipe'); // [FR self-authored]
  static const onlyManagers = Msg(
    'Owners and admins manage the team.',
    'Les propriétaires et les administrateurs gèrent l’équipe.',
  ); // [FR self-authored]
  static const joined = Msg('Joined {day}', 'Membre depuis le {day}'); // [FR self-authored]
  static const until = Msg('Until {day}', 'Jusqu’au {day}'); // [FR self-authored]
  static const member = Msg('Team member', 'Membre de l’équipe'); // [FR self-authored]
  static const role = Msg('Role', 'Rôle'); // [FR self-authored]
  static const modules = Msg(
    'Modules a consultant reaches',
    'Modules accessibles au consultant',
  ); // [FR self-authored]
  static const modulesNote = Msg(
    // [FR self-authored]
    'A consultant reads and drafts only in these modules, and never deletes.',
    'Un consultant ne lit et ne rédige que dans ces modules, et ne supprime jamais.',
  );
  static const expires = Msg('Access ends on', 'Fin de l’accès le'); // [FR self-authored]
  static const expiresNote = Msg(
    'Leave it blank for access with no end.',
    'Laissez vide pour un accès sans fin.',
  ); // [FR self-authored]
  static const remove = Msg('Remove from the team', 'Retirer de l’équipe'); // [FR self-authored]
  static const removeAsk = Msg(
    'Remove this person?',
    'Retirer cette personne?',
  ); // [FR self-authored]
  static const removeBody = Msg(
    // [FR self-authored]
    'They will no longer reach the organization’s records. You can invite them again.',
    'Elle n’aura plus accès aux dossiers de l’organisation. Vous pourrez l’inviter de nouveau.',
  );
  static const invitations = Msg('Invitations', 'Invitations'); // [FR self-authored]
  static const noInvitations = Msg(
    'No invitation waiting.',
    'Aucune invitation en attente.',
  ); // [FR self-authored]
  static const invite = Msg('Invite someone', 'Inviter quelqu’un'); // [FR self-authored]
  static const inviteEmail = Msg('Their email', 'Son courriel'); // [FR self-authored]
  static const sendInvite = Msg('Invite', 'Inviter'); // [FR self-authored]
  static const inviteNote = Msg(
    // [FR self-authored]
    'Ops sends nothing: your own mail opens with a note for them. They sign in with this email and the invitation waits for them.',
    'Opérations n’envoie rien : votre propre messagerie s’ouvre avec un mot pour cette personne. Elle se connecte avec ce courriel et l’invitation l’attend.',
  );
  static const invited = Msg(
    'Invited. Send them the note from your mail.',
    'Invitation créée. Envoyez-lui le mot depuis votre messagerie.',
  ); // [FR self-authored]
  static const writeAgain = Msg(
    'Write to them again',
    'Lui écrire de nouveau',
  ); // [FR self-authored]
  static const withdraw = Msg('Withdraw', 'Retirer'); // [FR self-authored]
  static const noName = Msg('No name given', 'Aucun nom donné'); // [FR self-authored]
  static const audit = Msg('Audit trail', 'Journal d’audit'); // [FR self-authored]
  static const noAudit = Msg(
    'Nothing in the trail yet.',
    'Rien au journal pour l’instant.',
  ); // [FR self-authored]
  static const actions = {
    'insert': Msg('Added', 'Ajout'), // [FR self-authored]
    'update': Msg('Changed', 'Modification'), // [FR self-authored]
    'delete': Msg('Deleted', 'Suppression'), // [FR self-authored]
    'export': Msg('Exported', 'Exportation'), // [FR self-authored]
  };
}

/// The organization's profile and the name the member goes by (Settings).
abstract final class OpsProfile {
  static const edit = Msg('Edit the organization', 'Modifier l’organisation'); // [FR self-authored]
  static const name = Msg('Name', 'Nom'); // [FR self-authored]
  static const legalName = Msg('Legal name', 'Raison sociale'); // [FR self-authored]
  static const legalNameNote = Msg(
    'As registered, if it differs from the name.',
    'Telle qu’enregistrée, si elle diffère du nom.',
  ); // [FR self-authored]
  static const country = Msg('Country', 'Pays'); // [FR self-authored]
  static const countryNote = Msg(
    'Its two letters, like CA.',
    'Ses deux lettres, comme CA.',
  ); // [FR self-authored]
  static const language = Msg('Language it works in', 'Langue de travail'); // [FR self-authored]
  static const languages = {
    'en': Msg('English', 'Anglais'), // [FR self-authored]
    'fr': Msg('French', 'Français'), // [FR self-authored]
  };
  static const saved = Msg('Saved.', 'Enregistré.'); // [FR self-authored]
  static const yourName = Msg(
    'Your name on the team',
    'Votre nom dans l’équipe',
  ); // [FR self-authored]
  static const yourNameNote = Msg(
    // [FR self-authored]
    'Your team sees it beside your role. Left blank, they see the email you sign in with.',
    'Votre équipe le voit à côté de votre rôle. S’il est vide, elle voit le courriel avec lequel vous vous connectez.',
  );
  static const onlyManagers = Msg(
    'Owners and admins edit the organization.',
    'Les propriétaires et les administrateurs modifient l’organisation.',
  ); // [FR self-authored]
}

/// Taking your data and leaving (self-serve: nothing waits on anyone).
abstract final class OpsExport {
  static const title = Msg('Your data', 'Vos données'); // [FR self-authored]
  static const note = Msg(
    // [FR self-authored]
    'Take everything you reach in this organization, as this device holds it: one JSON file, or one CSV file per kind of record. The audit trail notes that you did.',
    'Emportez tout ce que vous atteignez dans cette organisation, tel que cet appareil le garde : un fichier JSON, ou un fichier CSV par type de dossier. Le journal d’audit note que vous l’avez fait.',
  );
  static const json = Msg('Export as JSON', 'Exporter en JSON'); // [FR self-authored]
  static const csv = Msg(
    'Export as spreadsheets (CSV)',
    'Exporter en tableurs (CSV)',
  ); // [FR self-authored]
  static const subject = Msg(
    'Dutiva Ops: {org}',
    'Dutiva Opérations : {org}',
  ); // [FR self-authored]
  static const nothing = Msg(
    'Nothing to export yet.',
    'Rien à exporter pour l’instant.',
  ); // [FR self-authored]
}

/// Deleting a record.
abstract final class OpsDelete {
  static const action = Msg('Delete', 'Supprimer'); // [FR self-authored]
  static const ask = Msg('Delete this?', 'Supprimer ceci?'); // [FR self-authored]
  static const body = Msg(
    'It leaves the records for everyone in the organization.',
    'Il quitte les dossiers pour tous les membres de l’organisation.',
  ); // [FR self-authored]
}
