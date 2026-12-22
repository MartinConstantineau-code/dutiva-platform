import 'msg.dart';

/// Every app's words for a window of any size (the desktop audit,
/// 2026-11-30): the find box, a typed date, the rail's settings.
abstract final class FrameText {
  // [FR self-authored]
  static const find = Msg('Find', 'Trouver');
  // [FR self-authored]
  static const findBox = Msg('Find and go', 'Trouver et y aller');
  // [FR self-authored]
  static const findEmpty = Msg('Nothing matches.', 'Rien ne correspond.');
  // [FR self-authored]
  static const findPlace = Msg('Page', 'Page');

  // A date typed or picked.
  // [FR self-authored]
  static const dateHint = Msg('YYYY-MM-DD', 'AAAA-MM-JJ');
  // [FR self-authored]
  static const datePick = Msg('Pick a date', 'Choisir une date');
  // [FR self-authored]
  static const dateClear = Msg('Clear the date', 'Effacer la date');
  static const dateInvalid = Msg(
    // [FR self-authored]
    'Not a date. Type it as YYYY-MM-DD.',
    'Ce n’est pas une date. Tapez-la sous la forme AAAA-MM-JJ.',
  );

  // [FR self-authored]
  static const settings = Msg('Settings', 'Paramètres');

  /// The browser or deployment cannot run the web core; nothing in the
  /// encrypted copy was found corrupt or erased.
  // [FR self-authored]
  static const browserCopyUnsupported = Msg(
    'This browser can’t run the app in this setup. Nothing was erased. Try reloading, or use a current browser.',
    'Ce navigateur ne peut pas exécuter l’application dans cette configuration. Rien n’a été effacé. Rechargez ou essayez un navigateur actuel.',
  );

  /// The browser's encrypted copy could not open; recovery is a choice.
  // [FR self-authored]
  static const browserCopyNotOpened = Msg(
    'This browser’s encrypted copy couldn’t be opened. If reloading doesn’t open it, you can start fresh. Anything not yet sent to the server, or kept only on this device, will be lost.',
    'La copie chiffrée de ce navigateur n’a pas pu être ouverte. Si le rechargement ne l’ouvre pas, vous pouvez repartir à neuf. Tout ce qui n’a pas encore été envoyé au serveur, ou qui est conservé seulement sur cet appareil, sera perdu.',
  );

  /// Confirmed recovery when the browser's encrypted copy cannot open.
  // [FR self-authored]
  static const startFreshBrowser = Msg(
    'Start fresh on this browser',
    'Repartir à neuf sur ce navigateur',
  );
  // [FR self-authored]
  static const startFreshBrowserBody = Msg(
    'Starting fresh erases only this browser’s encrypted copy. Anything that has not reached the product’s server, or is kept only on this device, will be lost. You can then sign in or use the app again.',
    'Repartir à neuf efface seulement la copie chiffrée de ce navigateur. Tout ce qui n’a pas atteint le serveur du produit, ou qui est conservé seulement sur cet appareil, sera perdu. Vous pourrez ensuite vous reconnecter ou utiliser l’application de nouveau.',
  );
  // [FR self-authored]
  static const startFreshBrowserFailed = Msg(
    'Starting fresh did not finish. Try again. If it still does not work, use another browser or device and keep anything you cannot lose.',
    'Repartir à neuf n’a pas abouti. Réessayez. Si cela ne fonctionne toujours pas, utilisez un autre navigateur ou appareil et conservez ce que vous ne pouvez pas perdre.',
  );

  /// The device's encrypted copy could not open; recovery is a choice.
  // [FR self-authored]
  static const deviceCopyNotOpened = Msg(
    'This device’s encrypted copy couldn’t be opened. If restarting the app doesn’t open it, you can start fresh. Anything not yet sent to the server, or kept only on this device, will not be in the new copy.',
    'La copie chiffrée de cet appareil n’a pas pu être ouverte. Si le redémarrage de l’application ne l’ouvre pas, vous pouvez repartir à neuf. Tout ce qui n’a pas encore été envoyé au serveur, ou qui est conservé seulement sur cet appareil, ne sera pas dans la nouvelle copie.',
  );

  /// The platform key store could not be read or written, or its key
  /// material is malformed. This is not proof that the encrypted copy is
  /// corrupt, so the words never pair it with destructive vault recovery.
  // [FR self-authored]
  static const keyStoreNotUsed = Msg(
    'This device’s key store couldn’t be used. The encrypted copy was not touched. Unlock or start the key store, then reopen the app; starting fresh cannot repair the key store.',
    'Le trousseau de cet appareil n’a pas pu être utilisé. La copie chiffrée n’a pas été touchée. Déverrouillez ou démarrez le trousseau, puis rouvrez l’application; repartir à neuf ne répare pas le trousseau.',
  );

  /// Confirmed recovery when the device's encrypted copy cannot open.
  // [FR self-authored]
  static const startFreshDevice = Msg(
    'Start fresh on this device',
    'Repartir à neuf sur cet appareil',
  );
  // [FR self-authored]
  static const startFreshDeviceBody = Msg(
    'Starting fresh moves aside only this device’s unreadable encrypted copy and opens a new empty copy. Anything that has not reached the product’s server, or is kept only on this device, will not be in the new copy. The moved copy stays on this device; the app does not open it again.',
    'Repartir à neuf met de côté seulement la copie chiffrée illisible de cet appareil et ouvre une nouvelle copie vide. Tout ce qui n’a pas atteint le serveur du produit, ou qui est conservé seulement sur cet appareil, ne sera pas dans la nouvelle copie. La copie mise de côté reste sur cet appareil; l’application ne l’ouvre plus.',
  );
  // [FR self-authored]
  static const startFreshDeviceFailed = Msg(
    'Starting fresh did not finish. Try again. If it still does not work, do not remove the app or its data if anything on this device cannot be lost.',
    'Repartir à neuf n’a pas abouti. Réessayez. Si cela ne fonctionne toujours pas, ne supprimez ni l’application ni ses données si vous ne pouvez pas perdre ce qui se trouve sur cet appareil.',
  );
  // [FR self-authored]
  static const cancel = Msg('Cancel', 'Annuler');

  /// A browser vault write failed; the open tab still holds the changes.
  // [FR self-authored]
  static const browserCopyNotSaved = Msg(
    'This browser couldn’t save the latest copy. Your changes are still available in this open tab. The app keeps trying; keep it open, and export or copy anything you can’t lose before closing.',
    'Ce navigateur n’a pas pu enregistrer la dernière copie. Vos changements restent disponibles dans cet onglet ouvert. L’application continue d’essayer; gardez-le ouvert, puis exportez ou copiez ce que vous ne pouvez pas perdre avant de le fermer.',
  );
}

/// The app lock in every app, worded for the device it runs on: a phone's
/// Face ID, fingerprint or passcode, or a computer's own sign-in (Windows
/// Hello, Touch ID, a passkey) through the browser.
abstract final class LockText {
  static const switchPhone = Msg(
    // [FR self-authored]
    'Lock with Face ID, fingerprint or passcode',
    'Verrouiller avec Face ID, l’empreinte ou le code',
  );
  static const switchComputer = Msg(
    // [FR self-authored]
    'Lock with this device’s sign-in',
    'Verrouiller avec la connexion de cet appareil',
  );
  static const hintComputer = Msg(
    // [FR self-authored]
    'Windows Hello, Touch ID or a passkey, asked when the app opens and when you come back to it. Your device checks it; the app never sees it.',
    'Windows Hello, Touch ID ou une clé d’accès, demandés à l’ouverture et à votre retour dans l’application. Votre appareil les vérifie; l’application ne les voit jamais.',
  );

  /// Before the browser asks: what it will ask, so its window is no surprise.
  static const beforeTitle = Msg(
    // [FR self-authored]
    'Lock the app on this device?',
    'Verrouiller l’application sur cet appareil?',
  );
  static const beforeBody = Msg(
    // [FR self-authored]
    'Your browser will ask to save a passkey for this app on this device, then to confirm it’s you with Windows Hello, Touch ID or your phone. After that the app asks the same way each time it opens. You can turn the lock off here at any time.',
    'Votre navigateur vous demandera d’enregistrer une clé d’accès pour cette application sur cet appareil, puis de confirmer que c’est bien vous avec Windows Hello, Touch ID ou votre téléphone. Ensuite, l’application le demande de la même façon à chaque ouverture. Vous pouvez désactiver le verrou ici en tout temps.',
  );
  // [FR self-authored]
  static const beforeGo = Msg('Continue', 'Continuer');
  // [FR self-authored]
  static const beforeNot = Msg('Not now', 'Pas maintenant');
}
