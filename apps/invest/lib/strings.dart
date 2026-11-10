// Invest's user-facing strings, as { en, fr } pairs.
// French is [FR self-authored] throughout this file: review before release.

import 'package:dutiva_l10n/dutiva_l10n.dart';

abstract final class S {
  static const appName = Msg('Dutiva Invest', 'Dutiva Invest');

  // Sign-in
  static const signInTitle = Msg('Sign in', 'Connexion');
  static const signInBody = Msg(
    'Invest is invite-only. Enter the email your invitation went to and we will send a sign-in code.',
    'Invest est sur invitation. Entrez le courriel qui a reçu votre invitation; nous y enverrons un code de connexion.',
  );
  static const email = Msg('Email', 'Courriel');
  static const sendCode = Msg('Send code', 'Envoyer le code');
  static const codeSent = Msg(
    'If {email} has an invitation, a 6-digit code is on its way.',
    'Si {email} a une invitation, un code à 6 chiffres est en route.',
  );
  static const code = Msg('6-digit code', 'Code à 6 chiffres');
  static const verify = Msg('Sign in', 'Se connecter');
  static const otherEmail = Msg('Use another email', 'Utiliser un autre courriel');

  // Ledger
  static const ledgerTitle = Msg('Cash', 'Encaisse');
  static const ledgerFootnote = Msg(
    'This records cash you moved elsewhere. Dutiva does not move money.',
    'Ceci consigne l’argent que vous avez déplacé ailleurs. Dutiva ne déplace pas d’argent.',
  );
  static const noAccounts = Msg(
    'No accounts on this device yet. Accounts are added on the web for now; sync to bring them here.',
    'Aucun compte sur cet appareil pour l’instant. Les comptes s’ajoutent sur le Web; synchronisez pour les voir ici.',
  );
  static const pickAccount = Msg('Choose an account', 'Choisissez un compte');
  static const balance = Msg('Balance', 'Solde');
  static const afterPending = Msg(
    '{amount} after {count} pending',
    '{amount} après {count} en attente',
  );
  static const noEntries = Msg('No cash entries yet.', 'Aucun mouvement pour l’instant.');
  static const balanceAfter = Msg('Balance {amount}', 'Solde {amount}');
  static const totalCash = Msg('Cash across all accounts', 'Encaisse de tous les comptes');
  static const totalAccounts = Msg('{count} accounts', '{count} comptes');

  static const previewBanner = Msg(
    'Preview: sample accounts on this device only. Nothing syncs.',
    'Aperçu : comptes fictifs sur cet appareil seulement. Rien ne se synchronise.',
  );

  // Cancelling a pending entry
  static const cancelEntry = Msg('Cancel entry', 'Annuler le mouvement');
  static const cancelEntryBody = Msg(
    'This entry has not left this device yet. Cancel it?',
    'Ce mouvement n’a pas encore quitté cet appareil. L’annuler?',
  );
  static const keepEntry = Msg('Keep', 'Garder');
  static const entryCancelled = Msg('Entry cancelled.', 'Mouvement annulé.');

  // Settings
  static const settings = Msg('Settings', 'Paramètres');
  static const appearance = Msg('Appearance', 'Apparence');
  static const followSystem = Msg('System', 'Système');
  static const light = Msg('Light', 'Clair');
  static const dark = Msg('Dark', 'Sombre');
  static const language = Msg('Language', 'Langue');
  // Language names stay in their own language.
  static const english = Msg('English', 'English');
  static const french = Msg('Français', 'Français');
  static const coreVersion = Msg('Dutiva core {version}', 'Noyau Dutiva {version}');

  // Recording
  static const record = Msg('Record cash', 'Inscrire un mouvement');
  static const deposit = Msg('Deposit', 'Dépôt');
  static const withdrawal = Msg('Withdrawal', 'Retrait');
  static const dividend = Msg('Dividend', 'Dividende');
  static const amount = Msg('Amount', 'Montant');
  static const note = Msg('Note (optional)', 'Note (facultative)');
  static const save = Msg('Record', 'Inscrire');
  static const cancel = Msg('Cancel', 'Annuler');
  static const pending = Msg('Waiting to sync', 'En attente de synchronisation');
  static const rejected = Msg('Not recorded: {reason}', 'Non inscrit : {reason}');
  static const dismiss = Msg('Dismiss', 'Retirer');

  // Sync
  static const syncNow = Msg('Sync', 'Synchroniser');
  static const syncing = Msg('Syncing…', 'Synchronisation…');
  static const neverSynced = Msg('Not synced yet', 'Pas encore synchronisé');
  static const syncedJustNow = Msg('Synced just now', 'Synchronisé à l’instant');
  static const syncedMinutes = Msg('Synced {n} min ago', 'Synchronisé il y a {n} min');
  static const syncedAt = Msg('Synced {time}', 'Synchronisé {time}');

  // Account
  static const signOut = Msg('Sign out', 'Se déconnecter');
  static const signedInAs = Msg('Signed in as {email}', 'Connecté en tant que {email}');
  static const signOutConfirm = Msg(
    'Signing out erases this device’s copy of your book.',
    'La déconnexion efface la copie de votre registre sur cet appareil.',
  );
  static const signOutPendingOne = Msg(
    'Signing out erases this device’s copy of your book, including 1 entry not yet synced. It will not reach the server.',
    'La déconnexion efface la copie de votre registre sur cet appareil, y compris 1 mouvement pas encore synchronisé. Il n’atteindra pas le serveur.',
  );
  static const signOutPending = Msg(
    'Signing out erases this device’s copy of your book, including {count} entries not yet synced. They will not reach the server.',
    'La déconnexion efface la copie de votre registre sur cet appareil, y compris {count} mouvements pas encore synchronisés. Ils n’atteindront pas le serveur.',
  );

  // Failures
  static const errInvalidAmount = Msg(
    'Enter an amount above zero with at most two decimals.',
    'Entrez un montant supérieur à zéro, avec au plus deux décimales.',
  );
  static const errOverdraft = Msg(
    'That is more than the cash in this account, pending entries included.',
    'C’est plus que l’encaisse du compte, mouvements en attente compris.',
  );
  static const errAlreadySent = Msg(
    'This entry may already have reached the server, so it can’t be cancelled here. Once it syncs, record the opposite move to undo it.',
    'Ce mouvement a peut-être déjà atteint le serveur; il ne peut donc pas être annulé ici. Une fois synchronisé, inscrivez le mouvement inverse pour l’annuler.',
  );
  static const errAccount = Msg(
    'This account is no longer in your book.',
    'Ce compte ne fait plus partie de votre registre.',
  );
  static const errOffline = Msg(
    'Offline. Entries stay on this device and sync when you are back online.',
    'Hors ligne. Les mouvements restent sur cet appareil et se synchroniseront au retour de la connexion.',
  );
  static const errSignedOut = Msg(
    'Your session ended. Sign in again; nothing on this device is lost.',
    'Votre session a pris fin. Reconnectez-vous; rien n’est perdu sur cet appareil.',
  );
  static const errCode = Msg(
    'That code is wrong or has expired. Request a new one.',
    'Ce code est erroné ou expiré. Demandez-en un nouveau.',
  );
  static const errRateLimited = Msg(
    'Too many tries. Wait a minute, then try again.',
    'Trop d’essais. Attendez une minute, puis réessayez.',
  );
  static const errServer = Msg(
    'The server did not answer as expected. Your entries are kept; try again shortly.',
    'Le serveur n’a pas répondu comme prévu. Vos mouvements sont conservés; réessayez sous peu.',
  );
  static const errStore = Msg(
    'This device’s copy could not be opened. Sign out and in again to rebuild it.',
    'La copie de cet appareil n’a pas pu être ouverte. Déconnectez-vous puis reconnectez-vous pour la reconstruire.',
  );
  static const opening = Msg(
    'Waiting for this device’s key store. If your system asks to unlock it, do so to open your book.',
    'En attente du trousseau de cet appareil. Si votre système demande de le déverrouiller, faites-le pour ouvrir votre registre.',
  );
  static const errConfig = Msg(
    'This build has no server address. Build with --dart-define=SUPABASE_URL and SUPABASE_ANON_KEY.',
    'Cette version n’a pas d’adresse de serveur. Compilez avec --dart-define=SUPABASE_URL et SUPABASE_ANON_KEY.',
  );
}
