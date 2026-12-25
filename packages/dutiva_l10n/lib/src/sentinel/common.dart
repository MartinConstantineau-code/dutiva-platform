part of '../../sentinel.dart';

/// The app, its shell, signing in, the door and settings.
abstract final class SentinelCommon {
  // The product's name is a name: the same in both languages.
  static const appName = Msg('Dutiva Sentinel', 'Dutiva Sentinel');

  // The five destinations.
  static const watch = Msg('Watch', 'Veille'); // [FR self-authored]
  static const estate = Msg('Estate', 'Parc'); // [FR self-authored]
  static const findings = Msg('Findings', 'Constats'); // [FR self-authored]
  static const intel = Msg('Intel', 'Menaces'); // [FR self-authored]
  static const standing = Msg('Standing', 'Bilan'); // [FR self-authored]

  // Signing in.
  static const signInTitle = Msg(
    'Sign in to Dutiva Sentinel',
    'Connexion à Dutiva Sentinel',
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
  static const linkExpired = Msg(
    'That sign-in link was already used or ran out. Ask for a new code.',
    'Ce lien de connexion a déjà été utilisé ou a expiré. Demandez un nouveau code.',
  ); // [FR self-authored]
  static const badLink = Msg(
    'That sign-in link could not be used. Ask for a new code.',
    'Ce lien de connexion n’a pas pu être utilisé. Demandez un nouveau code.',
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
    'This build has no server set, so it can’t open an estate.',
    'Cette version n’a pas de serveur configuré : elle ne peut pas ouvrir de parc.',
  ); // [FR self-authored]
  static const openElsewhere = Msg(
    'Dutiva Sentinel is open in another window or tab. Close it there and it opens here.',
    'Dutiva Sentinel est ouverte dans une autre fenêtre ou un autre onglet. Fermez-la là-bas et elle s’ouvrira ici.',
  ); // [FR self-authored]
  static const useHere = Msg('Use it here', 'L’utiliser ici'); // [FR self-authored]
  static const storeError = Msg(
    'This device’s copy couldn’t be opened.',
    'La copie de cet appareil n’a pas pu être ouverte.',
  ); // [FR self-authored]

  // The door.
  static const doorTitle = Msg(
    'Name your organization',
    'Nommez votre organisation',
  ); // [FR self-authored]
  static const doorIntro = Msg(
    // [FR self-authored]
    'Sentinel keeps the register of what your organization owns and checks it on a schedule. You’ll be its owner, and you can invite your team.',
    'Sentinel tient le registre de ce que possède votre organisation et le vérifie selon un horaire. Elle vous appartiendra et vous pourrez inviter votre équipe.',
  );
  static const orgName = Msg('Organization name', 'Nom de l’organisation'); // [FR self-authored]
  static const createOrg = Msg(
    'Create the organization',
    'Créer l’organisation',
  ); // [FR self-authored]
  static const signOut = Msg('Sign out', 'Se déconnecter'); // [FR self-authored]

  // Shared words.
  static const save = Msg('Save', 'Enregistrer'); // [FR self-authored]
  static const cancel = Msg('Cancel', 'Annuler'); // [FR self-authored]
  static const copyWhat = Msg('Copy {what}', 'Copier {what}'); // [FR self-authored]
  static const copied = Msg('Copied', 'Copié'); // [FR self-authored]
  static const add = Msg('Add', 'Ajouter'); // [FR self-authored]
  static const delete = Msg('Delete', 'Supprimer'); // [FR self-authored]
  static const failed = Msg(
    'That didn’t go through. Try again.',
    'Cela n’a pas fonctionné. Réessayez.',
  ); // [FR self-authored]
  static const pending = Msg(
    'Waiting to sync',
    'En attente de synchronisation',
  ); // [FR self-authored]
  static const refused = Msg(
    'Not accepted by the server',
    'Refusé par le serveur',
  ); // [FR self-authored]
  static const syncFailed = Msg(
    'Not synced. Your changes are kept on this device.',
    'Non synchronisé. Vos changements sont gardés sur cet appareil.',
  ); // [FR self-authored]
  static const syncNow = Msg('Sync now', 'Synchroniser'); // [FR self-authored]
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
  static const none = Msg('None', 'Aucun'); // [FR self-authored]
  static const settings = Msg('Settings', 'Paramètres'); // [FR self-authored]
  static const adminOnly = Msg(
    'Only an owner or admin can change this.',
    'Seul un propriétaire ou un administrateur peut changer ceci.',
  ); // [FR self-authored]
  static const deleteAsk = Msg('Delete this?', 'Supprimer ceci?'); // [FR self-authored]
  static const deleteBody = Msg(
    'It’s removed for everyone in the organization.',
    'Il est retiré pour tout le monde dans l’organisation.',
  ); // [FR self-authored]
  static const disclaimer = Msg(
    // [FR self-authored]
    'Sentinel is an informational tool. It detects and reports within the checks that ran; it does not guarantee security. Finding nothing never means there is nothing there.',
    'Sentinel est un outil d’information. Il détecte et signale dans les limites des vérifications effectuées; il ne garantit pas la sécurité. Ne rien trouver ne veut jamais dire qu’il n’y a rien.',
  );
}

/// Settings: the person's choices, the team, the organization.
abstract final class SentinelSettings {
  static const title = Msg('Settings', 'Paramètres'); // [FR self-authored]
  static const language = Msg('Language', 'Langue'); // [FR self-authored]
  static const systemLanguage = Msg('Device', 'Appareil'); // [FR self-authored]
  static const theme = Msg('Theme', 'Thème'); // [FR self-authored]
  static const themeSystem = Msg('Device', 'Appareil'); // [FR self-authored]
  static const themeLight = Msg('Light', 'Clair'); // [FR self-authored]
  static const themeDark = Msg('Dark', 'Sombre'); // [FR self-authored]
  static const organization = Msg('Organization', 'Organisation'); // [FR self-authored]
  static const switchOrg = Msg(
    'Switch organization',
    'Changer d’organisation',
  ); // [FR self-authored]
  static const role = Msg('Your role: {role}', 'Votre rôle : {role}'); // [FR self-authored]
  static const roles = {
    'owner': Msg('Owner', 'Propriétaire'), // [FR self-authored]
    'admin': Msg('Admin', 'Administrateur'), // [FR self-authored]
    'member': Msg('Member', 'Membre'), // [FR self-authored]
  };
  static const team = Msg('Team', 'Équipe'); // [FR self-authored]
  static const invite = Msg('Invite', 'Inviter'); // [FR self-authored]
  static const inviteEmail = Msg('Their email', 'Son courriel'); // [FR self-authored]
  static const inviteRole = Msg('Role', 'Rôle'); // [FR self-authored]
  static const invited = Msg('Invited: {email}', 'Invitation : {email}'); // [FR self-authored]
  static const withdraw = Msg('Withdraw', 'Retirer'); // [FR self-authored]
  static const remove = Msg('Remove from the team', 'Retirer de l’équipe'); // [FR self-authored]
  static const teamOffline = Msg(
    'The team list comes from the server. Connect to see it.',
    'La liste de l’équipe vient du serveur. Connectez-vous pour la voir.',
  ); // [FR self-authored]
  static const ceiling = Msg(
    'How far probes may go',
    'Jusqu’où les sondes peuvent aller',
  ); // [FR self-authored]
  static const ceilingIntro = Msg(
    // [FR self-authored]
    'The most any check may do to a verified asset. Each asset can be held lower.',
    'Le maximum qu’une vérification peut faire sur un actif vérifié. Chaque actif peut être limité davantage.',
  );
  static const tiers = {
    0: Msg(
      'Passive only: public records, no contact',
      'Passif seulement : registres publics, aucun contact',
    ), // [FR self-authored]
    1: Msg(
      'Fetch: what a browser does',
      'Lecture : ce que fait un navigateur',
    ), // [FR self-authored]
    2: Msg(
      'Port check: connect to declared ports',
      'Ports : connexion aux ports déclarés',
    ), // [FR self-authored]
  };
  static const exportData = Msg('Export the estate', 'Exporter le parc'); // [FR self-authored]
  static const exportBody = Msg(
    'Everything this device holds for the organization, as JSON.',
    'Tout ce que cet appareil garde pour l’organisation, en JSON.',
  ); // [FR self-authored]
  static const exported = Msg('Saved.', 'Enregistré.'); // [FR self-authored]
  static const managedAuditExport = Msg(
    'Export managed-audit evidence',
    'Exporter les preuves d’audit de la protection gérée',
  ); // [FR self-authored]
  static const managedAuditExportBody = Msg(
    // [FR self-authored]
    'Online. Sentinel downloads the organization’s hash-chained managed-authority audit pages, verifies every page, row hash and chain link, then saves them as JSON. The evidence records database outcomes only; it is not proof of network delivery, execution, rollback or uninstall.',
    'En ligne. Sentinel télécharge les pages d’audit d’autorisation gérée de l’organisation avec leur chaîne de hachage, vérifie chaque page, chaque hachage de ligne et chaque lien de la chaîne, puis les enregistre en JSON. Ces preuves ne concernent que les résultats consignés dans la base de données; elles ne prouvent ni la transmission réseau, ni l’exécution, ni la restauration, ni la désinstallation.',
  );
  static const managedExecutionPause = Msg(
    'Emergency managed execution pause',
    'Pause d’urgence de l’exécution gérée',
  ); // [FR self-authored]
  static const managedExecutionPauseBody = Msg(
    // [FR self-authored]
    'Online. Pausing is database authority only: it can refuse future managed command admission, but it does not prove that any device stopped, rolled back, received a network message or executed work.',
    'En ligne. La pause est seulement une autorisation consignée dans la base de données : elle peut refuser l’admission future de commandes gérées, mais elle ne prouve pas qu’un appareil s’est arrêté, a été restauré, a reçu un message réseau ou a exécuté du travail.',
  );
  static const managedExecutionPausedState = Msg(
    'Managed command admission is paused.',
    'L’admission des commandes gérées est en pause.',
  ); // [FR self-authored]
  static const managedExecutionRunningState = Msg(
    'Managed command admission is not paused.',
    'L’admission des commandes gérées n’est pas en pause.',
  ); // [FR self-authored]
  static const managedExecutionPausedAt = Msg(
    'First paused at {when} UTC.',
    'Première mise en pause à {when} UTC.',
  ); // [FR self-authored]
  static const managedExecutionPauseAction = Msg(
    'Pause managed command admission',
    'Suspendre l’admission des commandes gérées',
  ); // [FR self-authored]
  static const managedExecutionResumeAction = Msg(
    'Resume managed command admission',
    'Reprendre l’admission des commandes gérées',
  ); // [FR self-authored]
  static const managedExecutionPauseAsk = Msg(
    'Pause managed command admission?',
    'Suspendre l’admission des commandes gérées?',
  ); // [FR self-authored]
  static const managedExecutionPauseAskBody = Msg(
    // [FR self-authored]
    'Future managed command admission can be refused. This is not proof that any device stops, rolls back, receives a network message or executes work.',
    'L’admission future des commandes gérées peut être refusée. Cela ne prouve pas qu’un appareil s’arrête, est restauré, reçoit un message réseau ou exécute du travail.',
  );
  static const managedExecutionResumeAsk = Msg(
    'Resume managed command admission?',
    'Reprendre l’admission des commandes gérées?',
  ); // [FR self-authored]
  static const managedExecutionResumeAskBody = Msg(
    // [FR self-authored]
    'Managed command admission can proceed again under the existing approval and authority rules. This is not proof that any device will receive or execute work.',
    'L’admission des commandes gérées peut reprendre selon les règles d’approbation et d’autorisation existantes. Cela ne prouve pas qu’un appareil recevra ou exécutera du travail.',
  );
  static const managedExecutionUnavailable = Msg(
    'The pause state could not be read. Connect and try again.',
    'L’état de la pause n’a pas pu être lu. Connectez-vous et réessayez.',
  ); // [FR self-authored]
  static const leave = Msg(
    'Leave the organization',
    'Quitter l’organisation',
  ); // [FR self-authored]
  static const leaveAsk = Msg('Leave {name}?', 'Quitter {name}?'); // [FR self-authored]
  static const leaveBody = Msg(
    'The estate stays with the organization. Your own memories and conversations in it are deleted.',
    'Le parc reste à l’organisation. Vos propres souvenirs et conversations qui s’y rattachent sont supprimés.',
  ); // [FR self-authored]
  static const deleteOrg = Msg(
    'Delete the organization',
    'Supprimer l’organisation',
  ); // [FR self-authored]
  static const deleteOrgBody = Msg(
    'Type its name. It is closed to new work now and is deleted 30 days from now, with everything in it, unless an owner cancels. Export what you need first.',
    'Tapez son nom. Elle n’accepte plus de nouveau travail maintenant et sera supprimée dans 30 jours, avec tout son contenu, à moins qu’une personne propriétaire n’annule. Exportez d’abord ce dont vous avez besoin.',
  ); // [FR self-authored]
  static const deletionPending = Msg(
    'Deletion requested on {when}; the organization is closed to new work and deletion happens 30 days later.',
    'Suppression demandée le {when}; elle n’accepte plus de nouveau travail, et la suppression a lieu 30 jours plus tard.',
  ); // [FR self-authored]
  static const keep = Msg('Cancel the deletion', 'Annuler la suppression'); // [FR self-authored]
  static const about = Msg('About', 'À propos'); // [FR self-authored]
  static const access = Msg(
    'Display and accessibility',
    'Affichage et accessibilité',
  ); // [FR self-authored]
  static const memories = Msg(
    'What Vigil remembers',
    'Ce dont Vigil se souvient',
  ); // [FR self-authored]
  static const memoriesIntro = Msg(
    // [FR self-authored]
    'Yours only. Vigil reads them on Dutiva to shape his answers; they never hide a finding.',
    'À vous seulement. Vigil les lit sur Dutiva pour nuancer ses réponses; ils ne cachent jamais un constat.',
  );
  static const memoriesEmpty = Msg(
    'Nothing kept yet.',
    'Rien de gardé encore.',
  ); // [FR self-authored]
  static const memoryKinds = {
    'context': Msg('Context', 'Contexte'), // [FR self-authored]
    'preference': Msg('Preference', 'Préférence'), // [FR self-authored]
    'decision': Msg('Decision', 'Décision'), // [FR self-authored]
    'exception': Msg('Known exception', 'Exception connue'), // [FR self-authored]
  };
  static const memoryText = Msg('What to remember', 'Quoi retenir'); // [FR self-authored]
  static const remember = Msg('Remember', 'Retenir'); // [FR self-authored]
  static const deleteAccount = Msg(
    'Delete my account',
    'Supprimer mon compte',
  ); // [FR self-authored]
  static const deleteAccountAsk = Msg(
    'Delete your account?',
    'Supprimer votre compte?',
  ); // [FR self-authored]
  static const deleteAccountBody = Msg(
    // [FR self-authored]
    'Your account, your memberships and your own conversations and memories are deleted, and this device is signed out. Each organization’s estate stays with the organization. This can’t be undone.',
    'Votre compte, vos adhésions, vos propres conversations et souvenirs sont supprimés, et cet appareil est déconnecté. Le parc de chaque organisation reste à l’organisation. C’est irréversible.',
  );
  static const lowStimulationHint = Msg(
    'Taps and clicks leave no ripple, and nothing casts a shadow.',
    'Les touches et les clics ne laissent aucune onde, et rien ne projette d’ombre.',
  ); // [FR self-authored]
  static const reduceMotionHint = Msg(
    'Screens change at once, with no movement.',
    'Les écrans changent aussitôt, sans mouvement.',
  ); // [FR self-authored]
  static const hideCountsHint = Msg(
    'Watch leaves out the day’s counts; the findings stay where they are.',
    'La veille omet les décomptes du jour; les constats restent où ils sont.',
  ); // [FR self-authored]
  static const focusModeHint = Msg(
    'Watch shows the score and the triage queue only.',
    'La veille montre seulement le score et la file de tri.',
  ); // [FR self-authored]
}
