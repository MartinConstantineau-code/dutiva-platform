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
    'Every file is encrypted on this device with a key that never leaves it. Dutiva can’t open your files and can’t reset that key. If this device or its key is lost, so are the files kept here.',
    'Chaque fichier est chiffré sur cet appareil avec une clé qui ne le quitte jamais. Dutiva ne peut pas ouvrir vos fichiers ni réinitialiser cette clé. Si cet appareil ou sa clé est perdu, les fichiers gardés ici le sont aussi.',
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
  static const keyAgree = Msg('I understand', 'Je comprends'); // [FR self-authored]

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
    'A key is already kept — enter a new one only to change it',
    'Une clé est déjà gardée — saisissez-en une nouvelle seulement pour la changer',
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
