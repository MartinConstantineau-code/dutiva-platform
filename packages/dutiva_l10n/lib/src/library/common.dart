part of '../../library.dart';

/// The app, its shell, its notices and settings.
abstract final class LibraryCommon {
  // The product's name in each language (ADR-0028, open question 2).
  static const appName = Msg('Dutiva Library', 'Bibliothèque Dutiva');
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

  // The testing build (ADR-0028, decision 1): no project yet, so every
  // item is kept on this device only. Never dismissed.
  static const testingNotice = Msg(
    // [FR self-authored]
    'Testing build: there’s no account yet, so what you keep stays on this device only, encrypted. Nothing is sent anywhere.',
    'Version d’essai : il n’y a pas encore de compte, donc ce que vous gardez reste sur cet appareil seulement, chiffré. Rien n’est envoyé nulle part.',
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
    'Your library is open in another window. Close it there, or use it here.',
    'Votre bibliothèque est ouverte dans une autre fenêtre. Fermez-la là-bas ou utilisez-la ici.',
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
  static const themeSystem = Msg('Match this device', 'Comme cet appareil'); // [FR self-authored]
  static const themeLight = Msg('Light', 'Clair'); // [FR self-authored]
  static const themeDark = Msg('Dark', 'Sombre'); // [FR self-authored]
  static const language = Msg('Language', 'Langue'); // [FR self-authored]
  static const languageSystem = Msg(
    'Match this device',
    'Comme cet appareil',
  ); // [FR self-authored]
  static const storage = Msg('On this device', 'Sur cet appareil'); // [FR self-authored]
  static const storageLine = Msg('{items} · {size}', '{items} · {size}'); // [FR self-authored]
  // What shelf@2 stores for the library, as the core counts it.
  static const storedLine = Msg(
    'Using {stored} here after compression and duplicates kept once',
    'Occupe {stored} ici après compression et doublons gardés une seule fois',
  ); // [FR self-authored]
  // The person's agreement, once, to keep a PNG as its pixels (ADR-0029,
  // decision 4): shown only where the device repacks images.
  static const pngPixels = Msg(
    'Keep PNG images as their pixels',
    'Garder les images PNG sous forme de pixels',
  ); // [FR self-authored]
  static const pngPixelsBody = Msg(
    'Takes less space. A copy you save shows the same image, but may not be the same file byte for byte.',
    "Prend moins de place. Une copie enregistrée montre la même image, mais n'est peut-être pas le même fichier octet pour octet.",
  ); // [FR self-authored]
  static const itemOne = Msg('{n} item', '{n} élément'); // [FR self-authored]
  static const itemMany = Msg('{n} items', '{n} éléments'); // [FR self-authored]
  static const aboutKey = Msg('Your key', 'Votre clé'); // [FR self-authored]
  static const lowStimulationHint = Msg(
    // [FR self-authored]
    'Fewer colours and no motion or splashes.',
    'Moins de couleurs, sans mouvement ni éclaboussure.',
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
  static const cancel = Msg('Cancel', 'Annuler'); // [FR self-authored]
  static const save = Msg('Save', 'Enregistrer'); // [FR self-authored]
  static const saved = Msg('Saved', 'Enregistré'); // [FR self-authored]
  static const close = Msg('Close', 'Fermer'); // [FR self-authored]
}
