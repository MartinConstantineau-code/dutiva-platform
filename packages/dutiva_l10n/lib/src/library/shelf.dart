part of '../../library.dart';

/// The shelf: browsing, adding, an item, its viewers, collections, search
/// and Recently deleted.
abstract final class LibraryShelf {
  // Kinds (ADR-0028, decision 4).
  static const all = Msg('All', 'Tout'); // [FR self-authored]
  static const kinds = <String, Msg>{
    'document': Msg('Documents', 'Documents'), // [FR self-authored]
    'book': Msg('Books', 'Livres'), // [FR self-authored]
    'video': Msg('Videos', 'Vidéos'), // [FR self-authored]
    'audio': Msg('Audio', 'Audio'), // [FR self-authored]
    'image': Msg('Images', 'Images'), // [FR self-authored]
    'other': Msg('Other', 'Autres'), // [FR self-authored]
  };
  static const kindOne = <String, Msg>{
    'document': Msg('Document', 'Document'), // [FR self-authored]
    'book': Msg('Book', 'Livre'), // [FR self-authored]
    'video': Msg('Video', 'Vidéo'), // [FR self-authored]
    'audio': Msg('Audio', 'Audio'), // [FR self-authored]
    'image': Msg('Image', 'Image'), // [FR self-authored]
    'other': Msg('Other file', 'Autre fichier'), // [FR self-authored]
  };

  // Sorting.
  static const sort = Msg('Sort', 'Trier'); // [FR self-authored]
  static const sortAdded = Msg('Newest first', 'Plus récents d’abord'); // [FR self-authored]
  static const sortTitle = Msg('By title', 'Par titre'); // [FR self-authored]
  static const sortOpened = Msg('Recently opened', 'Ouverts récemment'); // [FR self-authored]

  // An empty shelf.
  static const emptyTitle = Msg(
    'Nothing here yet',
    'Rien ici pour l’instant',
  ); // [FR self-authored]
  static const emptyBody = Msg(
    // [FR self-authored]
    'Add documents, books, films, music or photos you own. Each is encrypted on this device before it’s kept.',
    'Ajoutez des documents, des livres, des films, de la musique ou des photos qui vous appartiennent. Chacun est chiffré sur cet appareil avant d’être gardé.',
  );
  static const emptyKind = Msg(
    'Nothing of this kind yet.',
    'Rien de ce type pour l’instant.',
  ); // [FR self-authored]

  // Adding.
  static const add = Msg('Add files', 'Ajouter des fichiers'); // [FR self-authored]
  static const adding = Msg('Encrypting {name}', 'Chiffrement de {name}'); // [FR self-authored]
  static const addedOne = Msg('{n} file added', '{n} fichier ajouté'); // [FR self-authored]
  static const addedMany = Msg('{n} files added', '{n} fichiers ajoutés'); // [FR self-authored]
  static const addFailed = Msg(
    '{name} wasn’t added: {why}',
    '{name} n’a pas été ajouté : {why}',
  ); // [FR self-authored]

  // An item.
  static const open = Msg('Open', 'Ouvrir'); // [FR self-authored]
  static const details = Msg('Details', 'Détails'); // [FR self-authored]
  static const edit = Msg('Edit', 'Modifier'); // [FR self-authored]
  static const title = Msg('Title', 'Titre'); // [FR self-authored]
  static const author = Msg('Author', 'Auteur ou autrice'); // [FR self-authored]
  static const tags = Msg('Tags', 'Étiquettes'); // [FR self-authored]
  static const tagsHint = Msg(
    'Separate tags with commas',
    'Séparez les étiquettes par des virgules',
  ); // [FR self-authored]
  static const notes = Msg('Notes', 'Notes'); // [FR self-authored]
  static const file = Msg('File', 'Fichier'); // [FR self-authored]
  static const type = Msg('Type', 'Type'); // [FR self-authored]
  static const size = Msg('Size', 'Taille'); // [FR self-authored]
  static const added = Msg('Added', 'Ajouté'); // [FR self-authored]
  static const pages = Msg('Pages', 'Pages'); // [FR self-authored]
  static const kept = Msg('Stored', 'Gardé'); // [FR self-authored]
  static const keptDevice = Msg(
    'On this device only, encrypted',
    'Sur cet appareil seulement, chiffré',
  ); // [FR self-authored]
  // Endpoint-neutral encrypted sync (ADR-0028, decision 7); the endpoint may
  // be Dutiva-hosted or member-controlled.
  static const keptSynced = Msg(
    'With encrypted sync',
    'Avec la synchronisation chiffrée',
  ); // [FR self-authored]
  static const moveToSynced = Msg(
    'Keep with encrypted sync',
    'Garder avec la synchronisation chiffrée',
  ); // [FR self-authored]
  // The `own` place (ADR-0028, decision 14): the person's own server.
  static const keptOwn = Msg(
    'On your own server, encrypted',
    'Sur votre propre serveur, chiffré',
  ); // [FR self-authored]
  static const moveToOwn = Msg(
    'Keep on your server',
    'Garder sur votre serveur',
  ); // [FR self-authored]
  static const moveToDevice = Msg(
    'Keep on this device only',
    'Garder sur cet appareil seulement',
  ); // [FR self-authored]
  static const movedPlace = Msg(
    'Moved — it will sync on its own.',
    'Déplacé — la synchronisation se fera d’elle-même.',
  ); // [FR self-authored]
  static const leftOff = Msg('Left off', 'Reprendre à'); // [FR self-authored]
  static const percentThrough = Msg('{n} % through', '{n} % parcouru'); // [FR self-authored]
  static const saveCopy = Msg('Save a copy', 'Enregistrer une copie'); // [FR self-authored]
  static const copySaved = Msg('Copy saved', 'Copie enregistrée'); // [FR self-authored]
  static const inCollections = Msg('In collections', 'Dans les collections'); // [FR self-authored]
  static const delete = Msg('Delete', 'Supprimer'); // [FR self-authored]
  static const deleted = Msg(
    'Moved to Recently deleted',
    'Déplacé dans Supprimés récemment',
  ); // [FR self-authored]
  static const undo = Msg('Undo', 'Annuler'); // [FR self-authored]

  // Viewers and players.
  static const preparing = Msg('Opening', 'Ouverture'); // [FR self-authored]
  static const cantOpen = Msg(
    'This device can’t open this file',
    'Cet appareil ne peut pas ouvrir ce fichier',
  ); // [FR self-authored]
  static const cantOpenBody = Msg(
    // [FR self-authored]
    'It stays kept and encrypted here, and you can find it by its title. Save a copy to open it in another app.',
    'Il reste gardé et chiffré ici, et vous pouvez le trouver par son titre. Enregistrez une copie pour l’ouvrir dans une autre application.',
  );
  static const unreadable = Msg(
    // [FR self-authored]
    'This file’s encrypted copy doesn’t open. It may have been changed or removed outside the app.',
    'La copie chiffrée de ce fichier ne s’ouvre pas. Elle a peut-être été modifiée ou supprimée hors de l’application.',
  );
  static const chapterOf = Msg(
    'Chapter {n} of {total}',
    'Chapitre {n} sur {total}',
  ); // [FR self-authored]
  static const previous = Msg('Previous', 'Précédent'); // [FR self-authored]
  static const next = Msg('Next', 'Suivant'); // [FR self-authored]
  static const contents = Msg('Contents', 'Table des matières'); // [FR self-authored]
  static const play = Msg('Play', 'Lire'); // [FR self-authored]
  static const pause = Msg('Pause', 'Pause'); // [FR self-authored]
  static const back10 = Msg('Back 10 seconds', 'Reculer de 10 secondes'); // [FR self-authored]
  static const forward10 = Msg(
    'Forward 10 seconds',
    'Avancer de 10 secondes',
  ); // [FR self-authored]
  static const pageOf = Msg('Page {n} of {total}', 'Page {n} sur {total}'); // [FR self-authored]

  // Collections.
  static const newCollection = Msg('New collection', 'Nouvelle collection'); // [FR self-authored]
  static const name = Msg('Name', 'Nom'); // [FR self-authored]
  static const rename = Msg('Rename', 'Renommer'); // [FR self-authored]
  static const deleteCollection = Msg(
    'Delete collection',
    'Supprimer la collection',
  ); // [FR self-authored]
  static const deleteCollectionBody = Msg(
    // [FR self-authored]
    'Delete “{name}”? Its items stay in your library.',
    'Supprimer « {name} »? Ses éléments restent dans votre bibliothèque.',
  );
  static const noCollectionsTitle = Msg(
    'No collections yet',
    'Aucune collection pour l’instant',
  ); // [FR self-authored]
  static const noCollectionsBody = Msg(
    // [FR self-authored]
    'A collection holds items of any kind: a trip’s photos, its tickets and its films together.',
    'Une collection réunit des éléments de tous les types : les photos d’un voyage, ses billets et ses films ensemble.',
  );
  static const emptyCollection = Msg(
    // [FR self-authored]
    'Nothing in this collection yet. Add items from their details.',
    'Rien dans cette collection pour l’instant. Ajoutez des éléments depuis leurs détails.',
  );

  // Search (ADR-0028, decision 5).
  static const searchHint = Msg(
    'Titles, tags, notes and words inside files',
    'Titres, étiquettes, notes et mots dans les fichiers',
  ); // [FR self-authored]
  static const searchLocal = Msg(
    // [FR self-authored]
    'Search runs on this device. What you type and what it finds stay here.',
    'La recherche se fait sur cet appareil. Ce que vous tapez et ce qu’elle trouve restent ici.',
  );
  static const noMatches = Msg('Nothing matches', 'Aucun résultat'); // [FR self-authored]

  // Recently deleted (ADR-0028, decision 4).
  static const recentlyDeleted = Msg(
    'Recently deleted',
    'Supprimés récemment',
  ); // [FR self-authored]
  static const deletedIntro = Msg(
    // [FR self-authored]
    'Items stay here for 30 days, then they’re removed for good.',
    'Les éléments restent ici 30 jours, puis ils sont supprimés définitivement.',
  );
  static const nothingDeleted = Msg('Nothing deleted', 'Rien de supprimé'); // [FR self-authored]
  static const removedOn = Msg(
    'Removed for good on {date}',
    'Supprimé définitivement le {date}',
  ); // [FR self-authored]
  static const restore = Msg('Restore', 'Restaurer'); // [FR self-authored]
  static const restored = Msg('Restored', 'Restauré'); // [FR self-authored]
  static const deleteForever = Msg(
    'Delete forever',
    'Supprimer définitivement',
  ); // [FR self-authored]
  static const deleteForeverBody = Msg(
    // [FR self-authored]
    'Delete “{title}” for good? It can’t be brought back.',
    'Supprimer « {title} » définitivement? Il ne pourra pas être récupéré.',
  );

  // Hosted device revocation.
  static const revokeDevice = Msg('Revoke device', 'Révoquer l’appareil'); // [FR self-authored]
  static const revokeDeviceTitle = Msg('Revoke {name}?', 'Révoquer {name}?'); // [FR self-authored]
  static const revokeDeviceBody = Msg(
    // [FR self-authored]
    'Revoking stops this registration from syncing or using hosted storage. Files already on the device are not erased, its sign-in is not revoked, and the shared library key does not change.',
    'La révocation empêche cet enregistrement de se synchroniser ou d’utiliser le stockage hébergé. Les fichiers déjà présents sur l’appareil ne sont pas effacés, sa connexion n’est pas révoquée et la clé partagée de la bibliothèque ne change pas.',
  );
  static const revokeDeviceConfirm = Msg(
    'Revoke registration',
    'Révoquer l’enregistrement',
  ); // [FR self-authored]
  static const deviceRegistrationRevoked = Msg(
    'Device registration revoked',
    'Enregistrement de l’appareil révoqué',
  ); // [FR self-authored]
}
