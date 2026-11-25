part of '../../library.dart';

/// The core's refusals (`InvalidShelf`, `shelf.rs`) in words.
abstract final class LibraryRules {
  static const codes = <String, Msg>{
    'too_large': Msg(
      // [FR self-authored]
      'This file is over 16 GB, the most this device keeps.',
      'Ce fichier dépasse 16 Go, le maximum que cet appareil garde.',
    ),
    'empty_file': Msg('This file is empty.', 'Ce fichier est vide.'), // [FR self-authored]
    'no_import': Msg(
      'That file was no longer being added.',
      'Ce fichier n’était plus en cours d’ajout.',
    ), // [FR self-authored]
    'out_of_order': Msg(
      'That file was read out of order. Add it again.',
      'Ce fichier a été lu dans le désordre. Ajoutez-le de nouveau.',
    ), // [FR self-authored]
    'incomplete': Msg(
      'That file wasn’t read to the end. Add it again.',
      'Ce fichier n’a pas été lu jusqu’au bout. Ajoutez-le de nouveau.',
    ), // [FR self-authored]
    'not_found': Msg(
      'That’s no longer in your library.',
      'Cet élément n’est plus dans votre bibliothèque.',
    ), // [FR self-authored]
    'unreadable': Msg(
      // [FR self-authored]
      'This file’s encrypted copy doesn’t open. It may have been changed or removed outside the app.',
      'La copie chiffrée de ce fichier ne s’ouvre pas. Elle a peut-être été modifiée ou supprimée hors de l’application.',
    ),
    'wrong_key': Msg(
      // [FR self-authored]
      'This device’s key no longer opens your library. Nothing was changed.',
      'La clé de cet appareil n’ouvre plus votre bibliothèque. Rien n’a été modifié.',
    ),
    'blank_title': Msg('Add a title.', 'Ajoutez un titre.'), // [FR self-authored]
    'too_long': Msg('That is too long.', 'C’est trop long.'), // [FR self-authored]
    'too_many_tags': Msg(
      'An item can have up to 20 tags.',
      'Un élément peut avoir jusqu’à 20 étiquettes.',
    ), // [FR self-authored]
    'bad_kind': Msg(
      'That isn’t a kind of item.',
      'Ce n’est pas un type d’élément.',
    ), // [FR self-authored]
    'bad_sort': Msg(
      'That isn’t a way to sort.',
      'Ce n’est pas une façon de trier.',
    ), // [FR self-authored]
    'blank_name': Msg('Add a name.', 'Ajoutez un nom.'), // [FR self-authored]
    'name_taken': Msg(
      'A collection already has that name.',
      'Une collection porte déjà ce nom.',
    ), // [FR self-authored]
    'not_streamable': Msg(
      // [FR self-authored]
      'This file can’t play as a stream here; it opens whole instead.',
      'Ce fichier ne peut pas être lu en continu ici; il s’ouvre en entier.',
    ),
    'no_stream': Msg(
      // [FR self-authored]
      'This file stopped playing. Open it again.',
      'La lecture de ce fichier s’est arrêtée. Ouvrez-le de nouveau.',
    ),
    'not_deleted': Msg(
      'That item isn’t in Recently deleted.',
      'Cet élément n’est pas dans Supprimés récemment.',
    ), // [FR self-authored]
  };
}
