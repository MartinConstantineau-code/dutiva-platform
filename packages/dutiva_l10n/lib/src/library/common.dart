part of '../../library.dart';

/// The app, its shell, its notices and settings.
abstract final class LibraryCommon {
  // The product's name in each language (ADR-0028, open question 2).
  static const appName = Msg('Dutiva Library', 'Dutiva Bibliothèque');
  static const tagline = Msg(
    // [FR self-authored]
    'Your own files, encrypted',
    'Vos propres fichiers, chiffrés',
  );

  // The four places.
  static const library = Msg('Library', 'Bibliothèque'); // [FR self-authored]
  static const collections = Msg('Collections', 'Collections'); // [FR self-authored]
  static const search = Msg('Search', 'Recherche'); // [FR self-authored]
  static const settings = Msg('Settings', 'Paramètres'); // [FR self-authored]

  // The testing build (ADR-0028, decision 1): no Dutiva account or copy
  // yet. `own` storage is the person's server, and the notice must not
  // pretend otherwise. Never dismissed.
  static const testingNotice = Msg(
    // [FR self-authored]
    'Testing build: there’s no account yet. What you keep is encrypted on this device and isn’t sent to Dutiva; it leaves this device only if you set up your own storage server.',
    'Version d’essai : il n’y a pas encore de compte. Ce que vous gardez est chiffré sur cet appareil et n’est pas envoyé à Dutiva; il ne quitte cet appareil que si vous configurez votre propre serveur de stockage.',
  );

  // Opening.
  static const storeError = Msg(
    // [FR self-authored]
    'Your library couldn’t be opened on this device.',
    'Votre bibliothèque n’a pas pu être ouverte sur cet appareil.',
  );
  static const wrongKey = Msg(
    // [FR self-authored]
    'This device’s key no longer opens your library. Nothing was changed.',
    'La clé de cet appareil n’ouvre plus votre bibliothèque. Rien n’a été modifié.',
  );
  static const openElsewhere = Msg(
    // [FR self-authored]
    'Your library is open in another window or tab. Close it there and it opens here.',
    'Votre bibliothèque est ouverte dans une autre fenêtre ou un autre onglet. Fermez-la là-bas et elle s’ouvrira ici.',
  );
  static const useHere = Msg('Use it here', 'L’utiliser ici'); // [FR self-authored]

  // The key, said before the first item is kept (ADR-0028, decision 3).
  static const keyTitle = Msg(
    'Before you add anything',
    'Avant d’ajouter quoi que ce soit',
  ); // [FR self-authored]
  static const keyBody = Msg(
    // [FR self-authored]
    'Every file is encrypted on this device with your library key. Dutiva can’t open your files or reset that key. Keep the recovery code: if every device and the code are lost, the files kept here are lost.',
    'Chaque fichier est chiffré ici avec votre clé de bibliothèque. Dutiva ne peut ni ouvrir vos fichiers ni la réinitialiser. Gardez le code de récupération : si tous les appareils et ce code sont perdus, vos fichiers le sont aussi.',
  );
  static const keyWeb = Msg(
    // [FR self-authored]
    'In a browser, what you keep is limited by the space the browser gives this site. Clearing the site’s data removes it, and unless the app is installed, the browser may remove it on its own when the device runs short of space.',
    'Dans un navigateur, ce que vous gardez est limité par l’espace que le navigateur accorde à ce site. Effacer les données du site le supprime et, si l’application n’est pas installée, le navigateur peut le supprimer de lui-même quand l’appareil manque d’espace.',
  );
  // Settings, in a browser that hasn't promised to keep the library.
  static const notKept = Msg(
    // [FR self-authored]
    'This browser may remove your library when space runs low',
    'Ce navigateur peut supprimer votre bibliothèque quand l’espace manque',
  );
  static const notKeptBody = Msg(
    // [FR self-authored]
    'Install the app from the browser’s menu so the browser keeps it, and save a copy of anything you can’t lose.',
    'Installez l’application depuis le menu du navigateur pour qu’il la garde, et enregistrez une copie de ce que vous ne pouvez pas perdre.',
  );
  static const fileCleanupFailed = Msg(
    // [FR self-authored]
    'Some encrypted files could not be removed yet',
    'Certains fichiers chiffrés n’ont pas encore pu être supprimés',
  );
  static const fileCleanupFailedBody = Msg(
    // [FR self-authored]
    'The item is no longer in your library. Library will try to remove its encrypted files again when it maintains its files; you do not need to delete it again.',
    'L’élément ne se trouve plus dans votre bibliothèque. La bibliothèque essaiera de supprimer ses fichiers chiffrés de nouveau lors de l’entretien de ses fichiers; vous n’avez pas à le supprimer de nouveau.',
  );
  static const keyAgree = Msg('I understand', 'Je comprends'); // [FR self-authored]

  // Recovery and device transfer (ADR-0028, decision 3).
  static const recoveryCode = Msg('Recovery code', 'Code de récupération'); // [FR self-authored]
  static const recoveryIntro = Msg(
    'Anyone who reads it can open your library. Print it or keep it in a password manager; never send it to Dutiva or keep it in a file here.',
    'Toute personne qui peut le lire peut ouvrir votre bibliothèque. Imprimez-le ou gardez-le dans un gestionnaire de mots de passe; ne l’envoyez jamais à Dutiva et ne le gardez pas dans un fichier ici.',
  ); // [FR self-authored]
  static const showRecovery = Msg(
    'Show recovery code',
    'Afficher le code de récupération',
  ); // [FR self-authored]
  static const useRecovery = Msg(
    'Use a recovery code',
    'Utiliser un code de récupération',
  ); // [FR self-authored]
  static const useRecoveryBody = Msg(
    'Use this in an empty library, or when opening after this device lost its key. It replaces the empty library’s key; it never rewraps files another key made.',
    'Utilisez-le dans une bibliothèque vide, ou à l’ouverture après que cet appareil a perdu sa clé. Il remplace la clé de la bibliothèque vide; il ne rechiffre jamais les fichiers créés avec une autre clé.',
  ); // [FR self-authored]
  static const recover = Msg('Recover', 'Récupérer'); // [FR self-authored]
  static const recoveryDone = Msg(
    'This device now uses the recovery key.',
    'Cet appareil utilise maintenant la clé de récupération.',
  ); // [FR self-authored]
  static const copy = Msg('Copy', 'Copier'); // [FR self-authored]
  static const copied = Msg('Copied', 'Copié'); // [FR self-authored]
  static const keyActions = Msg(
    'Recovery code and adding a device',
    'Code de récupération et ajout d’un appareil',
  ); // [FR self-authored]
  static const addDevice = Msg('Add a device', 'Ajouter un appareil'); // [FR self-authored]
  static const transferIntro = Msg(
    'The key moves wrapped for the new device only. Scan or paste the codes with the two devices; nothing goes through Dutiva, and neither transfer code carries the key unwrapped. Compare the invitation check before making the transfer code, and the transfer check before accepting it. The device being set up starts empty: transfer never rewraps files already on it.',
    'La clé est transférée sous forme scellée pour le nouvel appareil seulement. Numérisez ou collez les codes avec les deux appareils; rien ne passe par Dutiva et aucun code de transfert ne transporte la clé en clair. Comparez la vérification de l’invitation avant de créer le code de transfert, puis celle du transfert avant de l’accepter. L’appareil à configurer commence vide : le transfert ne rechiffre jamais les fichiers qui s’y trouvent déjà.',
  ); // [FR self-authored]
  static const sendTransfer = Msg('This device has it', 'Cet appareil l’a'); // [FR self-authored]
  static const receiveTransfer = Msg(
    'Set up this device',
    'Configurer cet appareil',
  ); // [FR self-authored]
  static const startTransfer = Msg(
    'Show this device’s invitation',
    'Afficher l’invitation de cet appareil',
  ); // [FR self-authored]
  static const newInvitation = Msg(
    'Show a new invitation',
    'Afficher une nouvelle invitation',
  ); // [FR self-authored]
  static const scanInvitation = Msg(
    'Scan or paste the new device’s invitation',
    'Numérisez ou collez l’invitation du nouvel appareil',
  ); // [FR self-authored]
  static const invitationLabel = Msg('Invitation code', 'Code d’invitation'); // [FR self-authored]
  static const replyLabel = Msg('Transfer code', 'Code de transfert'); // [FR self-authored]
  static const makeTransfer = Msg(
    'Make the transfer code',
    'Créer le code de transfert',
  ); // [FR self-authored]
  static const acceptTransfer = Msg(
    'Accept the transfer',
    'Accepter le transfert',
  ); // [FR self-authored]
  static const transferReady = Msg(
    'Let the other device scan or copy this code, then compare the transfer check on both devices.',
    'Laissez l’autre appareil numériser ou copier ce code, puis comparez la vérification du transfert sur les deux appareils.',
  ); // [FR self-authored]
  static const invitationReady = Msg(
    'Let the device that already has your library scan this invitation. If it is copied, compare the invitation check on both devices before continuing.',
    'Laissez l’appareil qui a déjà votre bibliothèque numériser cette invitation. Si elle est copiée, comparez la vérification de l’invitation sur les deux appareils avant de continuer.',
  ); // [FR self-authored]
  static const invitationCheck = Msg(
    'Invitation check: {code}',
    'Vérification de l’invitation : {code}',
  ); // [FR self-authored]
  static const invitationMatches = Msg(
    'The invitation check matches on both devices',
    'La vérification de l’invitation correspond sur les deux appareils',
  ); // [FR self-authored]
  static const transferCheck = Msg(
    'Transfer check: {code}',
    'Vérification du transfert : {code}',
  ); // [FR self-authored]
  static const transferMatches = Msg(
    'The transfer check matches on both devices',
    'La vérification du transfert correspond sur les deux appareils',
  ); // [FR self-authored]
  static const scanCode = Msg('Scan a code', 'Numériser un code'); // [FR self-authored]
  static const cameraUnavailable = Msg(
    'The camera couldn’t be opened. Paste the code instead.',
    'La caméra n’a pas pu être ouverte. Collez plutôt le code.',
  ); // [FR self-authored]
  static const transferDone = Msg(
    'This device now uses the same library key.',
    'Cet appareil utilise maintenant la même clé de bibliothèque.',
  ); // [FR self-authored]

  // First-run restore and object-only backup.
  static const firstRunTitle = Msg(
    'Start this device',
    'Configurer cet appareil',
  ); // [FR self-authored]
  static const firstRunBody = Msg(
    'Start with an empty encrypted library, or restore one from a backup in your own storage. Restore needs your recovery code and that storage’s credentials.',
    'Commencez avec une bibliothèque chiffrée vide, ou restaurez-en une depuis une copie dans votre propre stockage. La restauration demande votre code de récupération et les identifiants de ce stockage.',
  ); // [FR self-authored]
  static const startEmpty = Msg('Start empty', 'Commencer vide'); // [FR self-authored]
  static const restoreBackup = Msg('Restore a backup', 'Restaurer une copie'); // [FR self-authored]
  static const restoreAccessBody = Msg(
    'The backup opens only with your recovery code. Storage credentials are used in memory to download it; they are not restored with the library.',
    'La copie ne s’ouvre qu’avec votre code de récupération. Les identifiants de stockage servent en mémoire à la télécharger; ils ne sont pas restaurés avec la bibliothèque.',
  ); // [FR self-authored]
  static const findBackups = Msg('Find backups', 'Chercher les copies'); // [FR self-authored]
  static const noBackups = Msg(
    'No complete backup was found there.',
    'Aucune copie complète n’a été trouvée à cet endroit.',
  ); // [FR self-authored]
  static const backupLine = Msg(
    '{date} · {files} · {size}',
    '{date} · {files} · {size}',
  ); // [FR self-authored]
  static const backupFileOne = Msg('{n} file', '{n} fichier'); // [FR self-authored]
  static const backupFileMany = Msg('{n} files', '{n} fichiers'); // [FR self-authored]
  static const restoreSelected = Msg(
    'Restore this backup',
    'Restaurer cette copie',
  ); // [FR self-authored]
  static const restoringBackup = Msg(
    'Restoring… {done} of {total}',
    'Restauration… {done} sur {total}',
  ); // [FR self-authored]
  static const backup = Msg('Backup', 'Copie de secours'); // [FR self-authored]
  static const backupHint = Msg(
    'Keep an encrypted point-in-time copy in your own storage',
    'Gardez une copie chiffrée à un moment donné dans votre propre stockage',
  ); // [FR self-authored]
  static const backupNeedsOwn = Msg(
    'Set up your own storage before backing up.',
    'Configurez votre propre stockage avant de faire une copie.',
  ); // [FR self-authored]
  static const backupNow = Msg('Back up now', 'Copier maintenant'); // [FR self-authored]
  static const backupResume = Msg('Resume backup', 'Reprendre la copie'); // [FR self-authored]
  static const backupCancel = Msg('Cancel backup', 'Annuler la copie'); // [FR self-authored]
  static const backupCancelBody = Msg(
    'Cancel this incomplete backup and remove its unfinished encrypted objects? Complete backups are not removed.',
    'Annuler cette copie incomplète et supprimer ses objets chiffrés non terminés? Les copies complètes ne sont pas supprimées.',
  ); // [FR self-authored]
  static const backupProgress = Msg(
    '{done} of {total} encrypted parts',
    '{done} sur {total} parties chiffrées',
  ); // [FR self-authored]
  static const backupNone = Msg(
    'No complete backup yet.',
    'Pas encore de copie complète.',
  ); // [FR self-authored]
  static const backupBody = Msg(
    'A backup copies only encrypted files and records. Your storage password, Dutiva session and device registration are not in it; after restoring, you enter those again. On a replacement device, choose Restore a backup before starting empty. Unfinished encrypted objects left for more than a day may be removed when this page opens; that cleanup never removes a complete backup.',
    'Une copie ne contient que des fichiers et des enregistrements chiffrés. Votre mot de passe de stockage, votre session Dutiva et l’enregistrement de l’appareil n’y sont pas; après restauration, vous les entrez de nouveau. Sur un appareil de remplacement, choisissez Restaurer une copie avant de commencer vide. Les objets chiffrés non terminés laissés depuis plus d’un jour peuvent être supprimés à l’ouverture de cette page; ce nettoyage ne supprime jamais une copie complète.',
  ); // [FR self-authored]
  static const backupDone = Msg('Backup complete.', 'Copie terminée.'); // [FR self-authored]
  static const backupBusy = Msg(
    'A backup is already running.',
    'Une copie est déjà en cours.',
  ); // [FR self-authored]

  static const backupChanged = Msg(
    'Your storage location changed while this backup was incomplete. Enter the original location again to resume or cancel it.',
    'Votre emplacement de stockage a changé pendant que cette copie était incomplète. Entrez de nouveau l’emplacement d’origine pour la reprendre ou l’annuler.',
  ); // [FR self-authored]
  static const backupAlreadyComplete = Msg(
    'That backup is already complete; it is not removed as an incomplete one.',
    'Cette copie est déjà complète; elle n’est pas supprimée comme une copie incomplète.',
  ); // [FR self-authored]
  static const backupNotFound = Msg(
    'That backup or unfinished backup was not found.',
    'Cette copie ou cette copie non terminée n’a pas été trouvée.',
  ); // [FR self-authored]
  static const backupUnreadable = Msg(
    'That encrypted backup or one of its files does not check out. Nothing unreadable was restored.',
    'Cette copie chiffrée ou l’un de ses fichiers ne correspond pas. Rien d’illisible n’a été restauré.',
  ); // [FR self-authored]
  static const backupCancelIncomplete = Msg(
    'Some unfinished backup objects could not be removed. Check the storage connection and try cancelling again.',
    'Certains objets de copie non terminés n’ont pas pu être supprimés. Vérifiez la connexion au stockage et réessayez d’annuler.',
  ); // [FR self-authored]
  static const backupRestoreNotEmpty = Msg(
    'Restore is only offered before this device has a library. Nothing was overwritten.',
    'La restauration n’est proposée qu’avant que cet appareil ait une bibliothèque. Rien n’a été remplacé.',
  ); // [FR self-authored]

  // Dutiva-hosted encrypted sync. It is optional; local-only use and the
  // person's own server remain first-class (ADR-0028).
  static const hostedSync = Msg('Dutiva sync', 'Synchronisation Dutiva'); // [FR self-authored]
  static const hostedSyncHint = Msg(
    'Sign in to keep encrypted copies on your other devices',
    'Connectez-vous pour garder des copies chiffrées sur vos autres appareils',
  ); // [FR self-authored]
  static const hostedIntro = Msg(
    'Files are encrypted on this device before they sync. Dutiva cannot open them or reset your library key.',
    'Les fichiers sont chiffrés sur cet appareil avant la synchronisation. Dutiva ne peut ni les ouvrir ni réinitialiser votre clé de bibliothèque.',
  ); // [FR self-authored]
  static const hostedChoice = Msg(
    'Nothing uploads by itself. Choose Dutiva sync only for each item you want on your other devices.',
    'Aucun fichier n’est téléversé automatiquement. Choisissez la synchronisation Dutiva seulement pour chaque élément voulu sur vos autres appareils.',
  ); // [FR self-authored]
  static const email = Msg('Email', 'Courriel'); // [FR self-authored]
  static const sendCode = Msg('Email me a code', 'M’envoyer un code'); // [FR self-authored]
  static const codeTitle = Msg(
    'Check your email',
    'Consultez votre courriel',
  ); // [FR self-authored]
  static const codeIntro = Msg(
    'Enter the 6-digit code sent to {email}.',
    'Entrez le code à 6 chiffres envoyé à {email}.',
  ); // [FR self-authored]
  static const code = Msg('Code', 'Code'); // [FR self-authored]
  static const otherEmail = Msg(
    'Use another email',
    'Utiliser un autre courriel',
  ); // [FR self-authored]
  static const deviceName = Msg('This device’s name', 'Nom de cet appareil'); // [FR self-authored]
  static const deviceNameHint = Msg(
    'Shown only to you on your devices',
    'Montré seulement à vous sur vos appareils',
  ); // [FR self-authored]
  static const thisDevice = Msg('This device', 'Cet appareil'); // [FR self-authored]
  static const activateHosted = Msg(
    'Turn on encrypted sync',
    'Activer la synchronisation chiffrée',
  ); // [FR self-authored]
  static const finishHostedSetup = Msg(
    'Finish this device’s setup',
    'Terminer la configuration de cet appareil',
  ); // [FR self-authored]
  static const hostedOn = Msg(
    'Encrypted sync is on',
    'La synchronisation chiffrée est active',
  ); // [FR self-authored]
  static const hostedStorage = Msg('Synced storage', 'Stockage synchronisé'); // [FR self-authored]
  static const hostedStorageLine = Msg(
    '{used} of {allowance}',
    '{used} sur {allowance}',
  ); // [FR self-authored]
  static const hostedMetadataLine = Msg(
    'Encrypted records measured separately: {metadata}',
    'Enregistrements chiffrés mesurés séparément : {metadata}',
  ); // [FR self-authored]
  static const hostedStorageUnavailable = Msg(
    'Synced storage can’t be read right now. Try again shortly.',
    'Le stockage synchronisé ne peut pas être lu pour le moment. Réessayez dans un moment.',
  ); // [FR self-authored]
  static const hostedSignedIn = Msg(
    'Signed in as {email}',
    'Session ouverte avec {email}',
  ); // [FR self-authored]
  static const hostedDeviceLine = Msg(
    'This device: {label}',
    'Cet appareil : {label}',
  ); // [FR self-authored]
  static const hostedPending = Msg(
    'This device’s setup is not finished yet',
    'La configuration de cet appareil n’est pas encore terminée',
  ); // [FR self-authored]
  static const hostedPendingBody = Msg(
    'Library will finish it with the same encrypted device registration. Nothing is registered twice.',
    'La bibliothèque la terminera avec le même enregistrement chiffré de l’appareil. Rien n’est enregistré deux fois.',
  ); // [FR self-authored]
  static const hostedSyncDone = Msg(
    'Encrypted sync is up to date.',
    'La synchronisation chiffrée est à jour.',
  ); // [FR self-authored]
  static const hostedSyncWaiting = Msg(
    'Some encrypted files are still waiting to sync.',
    'Certains fichiers chiffrés attendent encore la synchronisation.',
  ); // [FR self-authored]
  static const hostedLargeWaiting = Msg(
    'Large files are waiting for Wi-Fi or another unmetered connection.',
    'Des fichiers volumineux attendent le Wi-Fi ou une autre connexion non mesurée.',
  ); // [FR self-authored]
  static const hostedDevicesTitle = Msg(
    'Devices with this library',
    'Appareils avec cette bibliothèque',
  ); // [FR self-authored]
  static const hostedDeviceRevoked = Msg('Revoked', 'Retiré'); // [FR self-authored]
  static const hostedDevicesError = Msg(
    'The device list could not be read.',
    'La liste des appareils n’a pas pu être lue.',
  ); // [FR self-authored]
  static const hostedSignOut = Msg('Sign out', 'Fermer la session'); // [FR self-authored]
  static const hostedSignOutTitle = Msg(
    'Sign out of Dutiva sync?',
    'Fermer la session de synchronisation Dutiva?',
  ); // [FR self-authored]
  static const hostedSignOutBody = Msg(
    'Nothing in this library is deleted. It has {device} on this device only, {own} in your own storage and {synced} in encrypted Dutiva sync; {waiting} sync or cleanup steps are waiting and continue after you sign in again.',
    'Rien dans cette bibliothèque n’est supprimé. Elle contient {device} seulement sur cet appareil, {own} dans votre propre stockage et {synced} dans la synchronisation chiffrée Dutiva; {waiting} étapes de synchronisation ou de nettoyage attendent et reprennent après votre prochaine connexion.',
  ); // [FR self-authored]
  static const hostedSignOutDone = Msg(
    'Signed out. This library stayed on this device.',
    'Session fermée. Cette bibliothèque est restée sur cet appareil.',
  ); // [FR self-authored]
  static const hostedErase = Msg(
    'Delete account and library',
    'Supprimer le compte et la bibliothèque',
  ); // [FR self-authored]
  static const hostedEraseTitle = Msg(
    'Delete the Library account?',
    'Supprimer le compte Bibliothèque?',
  ); // [FR self-authored]
  static const hostedEraseBody = Msg(
    'This erases your Library account, encrypted Dutiva sync, every library file Library keeps on this device and this device’s key. The library has {device} on this device only, {own} in your own storage and {synced} in encrypted Dutiva sync. Copies already in your own storage or on another device are not deleted there. Copies you exported or opened outside Library are not deleted. This cannot be undone.',
    'Ceci supprime votre compte Bibliothèque, la synchronisation chiffrée Dutiva, chaque fichier de bibliothèque que Bibliothèque conserve sur cet appareil et la clé de cet appareil. La bibliothèque contient {device} seulement sur cet appareil, {own} dans votre propre stockage et {synced} dans la synchronisation chiffrée Dutiva. Les copies déjà dans votre propre stockage ou sur un autre appareil n’y sont pas supprimées. Les copies que vous avez exportées ou ouvertes hors de Bibliothèque ne sont pas supprimées. Cette action est irréversible.',
  ); // [FR self-authored]
  static const hostedEraseDone = Msg(
    'Your Library account and this device’s library are erased.',
    'Votre compte Bibliothèque et la bibliothèque de cet appareil sont supprimés.',
  ); // [FR self-authored]
  static const hostedEraseServerFinishing = Msg(
    'This device’s library is erased. Dutiva is finishing server cleanup; you do not need to try again.',
    'La bibliothèque de cet appareil est supprimée. Dutiva termine le nettoyage du serveur; vous n’avez pas à réessayer.',
  ); // [FR self-authored]
  static const hostedEraseDeviceFinishing = Msg(
    'Account erasure started. Some cleanup on this device could not finish; Library will keep cleaning encrypted files it can reach on this device.',
    'La suppression du compte a commencé. Une partie du nettoyage sur cet appareil n’a pas pu se terminer; la bibliothèque continuera de nettoyer les fichiers chiffrés qu’elle peut atteindre sur cet appareil.',
  ); // [FR self-authored]
  static const itemCountNone = Msg('no items', 'aucun élément'); // [FR self-authored]
  static const badEmail = Msg(
    'Enter a valid email.',
    'Entrez un courriel valide.',
  ); // [FR self-authored]
  static const badSignInCode = Msg(
    'That code didn’t work. Check it, or ask for a new one.',
    'Ce code n’a pas fonctionné. Vérifiez-le ou demandez-en un nouveau.',
  ); // [FR self-authored]
  static const tooMany = Msg(
    'Too many tries. Wait a little, then try again.',
    'Trop d’essais. Attendez un peu, puis réessayez.',
  ); // [FR self-authored]
  static const sessionEnded = Msg(
    'Your session has ended — sign in again.',
    'Votre session est terminée — connectez-vous à nouveau.',
  ); // [FR self-authored]

  // Portable encrypted sync through a member-controlled endpoint. Pairing
  // authorizes endpoint access only; the library key still moves only through
  // the recovery or device-transfer ceremonies.
  static const portableSync = Msg(
    'Portable sync',
    'Synchronisation portable',
  ); // [FR self-authored]
  static const portableSyncHint = Msg(
    'Pair this device with a sync endpoint you control',
    'Jumelez cet appareil avec un point de synchronisation que vous contrôlez',
  ); // [FR self-authored]
  static const portableIntro = Msg(
    'Files are encrypted on this device before they sync. Pairing authorizes only the endpoint; it does not move your library key. Use your recovery code or device transfer for the key.',
    'Les fichiers sont chiffrés sur cet appareil avant la synchronisation. Le jumelage autorise seulement le point de synchronisation; il ne déplace pas votre clé de bibliothèque. Utilisez votre code de récupération ou le transfert d’appareil pour la clé.',
  ); // [FR self-authored]
  static const portableFirstRun = Msg(
    'Pair portable sync',
    'Jumeler la synchronisation portable',
  ); // [FR self-authored]
  static const portableEndpoint = Msg(
    'Endpoint address',
    'Adresse du point de synchronisation',
  ); // [FR self-authored]
  static const portableEndpointHint = Msg(
    'https://… or http:// only on this device',
    'https://… ou http:// seulement sur cet appareil',
  ); // [FR self-authored]
  static const portableEndpointInvalid = Msg(
    'Portable sync cannot use that endpoint address',
    'La synchronisation portable ne peut pas utiliser cette adresse de point de synchronisation',
  ); // [FR self-authored]
  static const portableChangeEndpoint = Msg(
    'Use a different endpoint',
    'Utiliser un autre point de synchronisation',
  ); // [FR self-authored]
  static const portableUseEndpoint = Msg(
    'Use this endpoint',
    'Utiliser ce point de synchronisation',
  ); // [FR self-authored]
  static const portableEndpointChangeBody = Msg(
    'Changing the endpoint before pairing abandons any unfinished pairing attempt at the old endpoint. You may need a new pairing code.',
    'Changer de point de synchronisation avant le jumelage abandonne toute tentative inachevée auprès de l’ancien point. Vous pourriez avoir besoin d’un nouveau code de jumelage.',
  ); // [FR self-authored]
  static const pairingCode = Msg('Pairing code', 'Code de jumelage'); // [FR self-authored]
  static const pairingCodeHint = Msg(
    'Starts with DLP1- and is used once',
    'Commence par DLP1- et s’utilise une fois',
  ); // [FR self-authored]
  static const pairDevice = Msg('Pair this device', 'Jumeler cet appareil'); // [FR self-authored]
  static const finishPortableSetup = Msg(
    'Finish portable setup',
    'Terminer la configuration portable',
  ); // [FR self-authored]
  static const portableOn = Msg(
    'Portable sync is paired',
    'La synchronisation portable est jumelée',
  ); // [FR self-authored]
  static const portablePending = Msg(
    'This device’s portable setup is not finished yet',
    'La configuration portable de cet appareil n’est pas encore terminée',
  ); // [FR self-authored]
  static const portablePendingBody = Msg(
    'Finish it with the same encrypted device registration. Nothing is registered twice.',
    'Terminez-la avec le même enregistrement chiffré de l’appareil. Rien n’est enregistré deux fois.',
  ); // [FR self-authored]
  static const portableKeyFirst = Msg(
    'If this library already exists on another device, use its recovery code or device transfer before finishing',
    'Si cette bibliothèque existe déjà sur un autre appareil, utilisez son code de récupération ou le transfert d’appareil avant de terminer',
  ); // [FR self-authored]
  static const useLibraryKeyFirst = Msg(
    'Use the library key first',
    'Utiliser d’abord la clé de bibliothèque',
  ); // [FR self-authored]
  static const portablePairingRefused = Msg(
    'That pairing code did not work. Check it, or use a fresh one.',
    'Ce code de jumelage n’a pas fonctionné. Vérifiez-le ou utilisez-en un nouveau.',
  ); // [FR self-authored]
  static const portableIncompatible = Msg(
    'This library key does not match the devices already paired at that endpoint. Use the recovery code or device transfer for the matching library first.',
    'Cette clé de bibliothèque ne correspond pas aux appareils déjà jumelés à ce point de synchronisation. Utilisez d’abord le code de récupération ou le transfert d’appareil de la bibliothèque correspondante.',
  ); // [FR self-authored]
  static const portableSetupIncomplete = Msg(
    'Portable pairing did not finish. Nothing was registered twice; you can try again.',
    'Le jumelage portable n’a pas abouti. Rien n’a été enregistré deux fois; vous pouvez réessayer.',
  ); // [FR self-authored]
  static const portableAccessEnded = Msg(
    'Portable endpoint access ended — pair this device again.',
    'L’accès portable au point de synchronisation est terminé — jumelez à nouveau cet appareil.',
  ); // [FR self-authored]
  static const portableRenewal = Msg(
    'Endpoint access renews automatically during sync. If access has ended, pair again with a fresh pairing code.',
    'L’accès au point de synchronisation se renouvelle automatiquement pendant la synchronisation. S’il est terminé, jumelez à nouveau avec un nouveau code de jumelage.',
  ); // [FR self-authored]
  static const portableRecoveryBody = Msg(
    'Recovery pairs a replacement endpoint device and never moves your library key. After access returns, review devices and revoke any device you no longer use or any credential that may be compromised.',
    'La récupération jumelle un appareil de remplacement au point de synchronisation et ne déplace jamais votre clé de bibliothèque. Quand l’accès revient, examinez les appareils et révoquez ceux que vous n’utilisez plus ou tout identifiant qui pourrait être compromis.',
  ); // [FR self-authored]

  // Settings.
  static const appearance = Msg('Appearance', 'Apparence'); // [FR self-authored]
  static const themeSystem = Msg('Device', 'Appareil'); // [FR self-authored]
  static const themeLight = Msg('Light', 'Clair'); // [FR self-authored]
  static const themeDark = Msg('Dark', 'Sombre'); // [FR self-authored]
  static const language = Msg('Language', 'Langue'); // [FR self-authored]
  static const languageSystem = Msg('Device', 'Appareil'); // [FR self-authored]
  static const storage = Msg('Storage', 'Stockage'); // [FR self-authored]
  static const storageLine = Msg('{items} · {size}', '{items} · {size}'); // [FR self-authored]
  // What shelf@2 stores for the library, as the core counts it. It may be
  // on this device, the person's own server, or both.
  static const storedLine = Msg(
    'Takes up {stored} after compression; duplicates stored once',
    'Occupe {stored} après compression; doublons gardés une seule fois',
  ); // [FR self-authored]
  // The person's agreement, once, to keep a PNG as its pixels (ADR-0029,
  // decision 4): shown only where the device repacks images.
  static const pngPixels = Msg(
    'Store PNG images in less space',
    'Garder les images PNG dans moins d’espace',
  ); // [FR self-authored]
  static const pngPixelsBody = Msg(
    'Takes less space. A copy you save shows the same image, but may not be the same file byte for byte.',
    'Prend moins de place. Une copie enregistrée montre la même image, mais n’est peut-être pas le même fichier octet pour octet.',
  ); // [FR self-authored]
  static const largeUploadsOnMetered = Msg(
    'Large files on metered networks',
    'Fichiers volumineux sur connexion mesurée',
  ); // [FR self-authored]
  static const largeUploadsOnMeteredBody = Msg(
    'Files over 100 MB wait for Wi-Fi or another unmetered connection while this is off.',
    'Les fichiers de plus de 100 Mo attendent le Wi-Fi ou une autre connexion non mesurée lorsque ce réglage est désactivé.',
  ); // [FR self-authored]
  static const itemOne = Msg('{n} item', '{n} élément'); // [FR self-authored]
  static const itemMany = Msg('{n} items', '{n} éléments'); // [FR self-authored]
  static const aboutKey = Msg('Your key', 'Votre clé'); // [FR self-authored]

  // Your own storage (ADR-0028, decision 14): a storage server the
  // person runs — MinIO, Garage, a NAS's S3 service, or a rented bucket.
  // Everything is sealed on this device first, nothing needs a Dutiva
  // account, and Dutiva can't recover what only their server holds.
  static const ownStorage = Msg('Your own storage', 'Votre propre stockage'); // [FR self-authored]
  static const ownStorageHint = Msg(
    'Keep files on a server you run, encrypted as they are here',
    'Gardez des fichiers sur un serveur qui vous appartient, chiffrés comme ici',
  ); // [FR self-authored]
  static const ownIntro = Msg(
    'Keep files on a storage server you run — MinIO, Garage, a NAS or a bucket you rent. Everything is encrypted on this device first, so the server only ever holds sealed copies, and nothing needs a Dutiva account. Dutiva can’t recover what only your server holds.',
    'Gardez des fichiers sur un serveur de stockage qui vous appartient — MinIO, Garage, un NAS ou un compartiment loué. Tout est chiffré sur cet appareil d’abord, donc le serveur ne détient jamais que des copies scellées, et rien n’exige de compte Dutiva. Dutiva ne peut pas récupérer ce que seul votre serveur détient.',
  ); // [FR self-authored]
  static const ownIntroWeb = Msg(
    'Keep files on a storage server you run — MinIO, Garage, a NAS or a bucket you rent. Everything is encrypted on this device first, so the server only ever holds sealed copies, and nothing needs a Dutiva account. A browser needs https://, and the server must allow this site (CORS). Dutiva can’t recover what only your server holds.',
    'Gardez des fichiers sur un serveur de stockage qui vous appartient — MinIO, Garage, un NAS ou un compartiment loué. Tout est chiffré sur cet appareil d’abord, donc le serveur ne détient jamais que des copies scellées, et rien n’exige de compte Dutiva. Un navigateur exige https:// et le serveur doit autoriser ce site (CORS). Dutiva ne peut pas récupérer ce que seul votre serveur détient.',
  ); // [FR self-authored]
  static const ownUrl = Msg('Server address', 'Adresse du serveur'); // [FR self-authored]
  static const ownUrlHint = Msg(
    'https://… or http:// on your own network',
    'https://… ou http:// sur votre propre réseau',
  ); // [FR self-authored]
  static const ownUrlHintWeb = Msg(
    'https://… — a browser cannot use http://',
    'https://… — un navigateur ne peut pas utiliser http://',
  ); // [FR self-authored]
  static const ownBucket = Msg('Bucket', 'Compartiment'); // [FR self-authored]
  static const ownPrefix = Msg('Folder', 'Dossier'); // [FR self-authored]
  static const ownPrefixHint = Msg(
    'Optional — a folder inside the bucket',
    'Facultatif — un dossier dans le compartiment',
  ); // [FR self-authored]
  static const ownRegion = Msg('Region', 'Région'); // [FR self-authored]
  static const ownRegionHint = Msg(
    'Optional — us-east-1 works for MinIO and Garage',
    'Facultatif — us-east-1 convient à MinIO et Garage',
  ); // [FR self-authored]
  static const ownKeyId = Msg('Access key', 'Clé d’accès'); // [FR self-authored]
  static const ownSecret = Msg('Secret key', 'Clé secrète'); // [FR self-authored]
  static const ownSecretKept = Msg(
    'A key is already kept — enter it again if the server, bucket, folder or access key changes',
    'Une clé est déjà gardée — saisissez-la de nouveau si le serveur, le compartiment, le dossier ou la clé d’accès change',
  ); // [FR self-authored]
  static const ownByDefault = Msg(
    'Keep new files on your server',
    'Garder les nouveaux fichiers sur votre serveur',
  ); // [FR self-authored]
  static const ownByDefaultBody = Msg(
    'Each item can still be moved back from its details.',
    'Chaque élément peut toujours être ramené depuis ses détails.',
  ); // [FR self-authored]
  static const ownTest = Msg('Test the connection', 'Tester la connexion'); // [FR self-authored]
  static const ownTestOk = Msg(
    'Connected — your server answered.',
    'Connexion réussie — votre serveur a répondu.',
  ); // [FR self-authored]
  static const ownSync = Msg('Sync', 'Synchronisation'); // [FR self-authored]
  static const ownSyncBody = Msg(
    'Changes sync on their own when the app opens and after each change.',
    'La synchronisation se fait d’elle-même à l’ouverture de l’application et après chaque changement.',
  ); // [FR self-authored]
  static const ownSyncNow = Msg('Sync now', 'Synchroniser maintenant'); // [FR self-authored]
  static const ownSyncDone = Msg(
    '{sent} sent · {got} received · {removed} removed',
    '{sent} envoyés · {got} reçus · {removed} supprimés',
  ); // [FR self-authored]
  static const ownForget = Msg('Forget this server', 'Oublier ce serveur'); // [FR self-authored]
  static const ownForgetBody = Msg(
    'The app forgets the address and the key. Sealed copies on the server stay; nothing new is sent. Items already here stay.',
    'L’application oublie l’adresse et la clé. Les copies scellées sur le serveur restent; rien de nouveau n’est envoyé. Les éléments déjà ici restent.',
  ); // [FR self-authored]
  static const lowStimulationHint = Msg(
    // [FR self-authored]
    'Fewer colours, no motion and no ripples.',
    'Moins de couleurs, sans mouvement ni ondulation.',
  );
  static const reduceMotionHint = Msg(
    // [FR self-authored]
    'Screens change without sliding.',
    'Les écrans changent sans glisser.',
  );
  static const failed = Msg(
    'That didn’t work. Try again.',
    'Ça n’a pas fonctionné. Réessayez.',
  ); // [FR self-authored]
  // No connection — the product's server or the person's own (`Offline`).
  static const offline = Msg(
    'No connection right now; it will try again on its own.',
    'Pas de connexion pour l’instant; une nouvelle tentative se fera d’elle-même.',
  ); // [FR self-authored]
  static const cancel = Msg('Cancel', 'Annuler'); // [FR self-authored]
  static const save = Msg('Save', 'Enregistrer'); // [FR self-authored]
  static const saved = Msg('Saved', 'Enregistré'); // [FR self-authored]
  static const close = Msg('Close', 'Fermer'); // [FR self-authored]
}
