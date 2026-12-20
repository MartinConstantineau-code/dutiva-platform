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
      'Adding that file stopped. Add it again.',
      'L’ajout de ce fichier s’est arrêté. Ajoutez-le de nouveau.',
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
    'incompatible_devices': Msg(
      // [FR self-authored]
      'This library’s key does not match every registered device, or a device registration is damaged. On a new device, use your recovery code or transfer the library from a device that already has it before turning on sync.',
      'La clé de cette bibliothèque ne correspond pas à tous les appareils enregistrés, ou l’enregistrement d’un appareil est endommagé. Sur un nouvel appareil, utilisez votre code de récupération ou transférez la bibliothèque depuis un appareil qui l’a déjà avant d’activer la synchronisation.',
    ),
    'wrong_key': Msg(
      // [FR self-authored]
      'This device’s key no longer opens your library. Nothing was changed.',
      'La clé de cet appareil n’ouvre plus votre bibliothèque. Rien n’a été modifié.',
    ),
    'blank_title': Msg('Add a title.', 'Ajoutez un titre.'), // [FR self-authored]
    'too_long': Msg('That’s too long.', 'C’est trop long.'), // [FR self-authored]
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
    // The `own` place (ADR-0028, decision 14).
    'bad_place': Msg(
      'That isn’t a place an item can be kept.',
      'Ce n’est pas un endroit où un élément peut être gardé.',
    ), // [FR self-authored]
    'not_own': Msg(
      'That part of the file isn’t kept on your own server.',
      'Cette partie du fichier n’est pas gardée sur votre propre serveur.',
    ), // [FR self-authored]
    'bad_name': Msg(
      'Your server doesn’t accept that name.',
      'Votre serveur n’accepte pas ce nom.',
    ), // [FR self-authored]
    'not_library': Msg(
      'This isn’t a Dutiva library.',
      'Ce n’est pas une bibliothèque Dutiva.',
    ), // [FR self-authored]
    'not_supported': Msg(
      'This item’s older format can’t be kept on your own server.',
      'L’ancien format de cet élément ne peut pas être gardé sur votre serveur.',
    ), // [FR self-authored]
    'bad_code': Msg(
      'That code doesn’t check out. Check every group and try again.',
      'Ce code ne correspond pas. Vérifiez chaque groupe et réessayez.',
    ), // [FR self-authored]
    'bad_transfer': Msg(
      'That transfer code doesn’t open for this device. Check it against the invitation and try again.',
      'Ce code de transfert ne s’ouvre pas pour cet appareil. Vérifiez-le avec l’invitation et réessayez.',
    ), // [FR self-authored]
    'no_transfer': Msg(
      'This device’s invitation expired. Show a new one and use it again.',
      'L’invitation de cet appareil a expiré. Affichez-en une nouvelle et utilisez-la de nouveau.',
    ), // [FR self-authored]
    'not_empty': Msg(
      'This device already holds a library. Its key can’t be replaced here.',
      'Cet appareil contient déjà une bibliothèque. Sa clé ne peut pas être remplacée ici.',
    ), // [FR self-authored]
    'busy': Msg(
      'Library is finishing other work. Try again in a moment.',
      'La bibliothèque termine un autre travail. Réessayez dans un instant.',
    ), // [FR self-authored]
    'bad_label': Msg(
      'Name this device first.',
      'Nommez d’abord cet appareil.',
    ), // [FR self-authored]
    'device_conflict': Msg(
      'This device already has another name in Library.',
      'Cet appareil porte déjà un autre nom dans la bibliothèque.',
    ), // [FR self-authored]
    'device_not_registered': Msg(
      'Finish this device’s setup before syncing.',
      'Terminez la configuration de cet appareil avant la synchronisation.',
    ), // [FR self-authored]
    'large_upload_waits': Msg(
      'Files over 100 MB wait for Wi-Fi or another unmetered connection unless large uploads are allowed on metered networks.',
      'Les fichiers de plus de 100 Mo attendent le Wi-Fi ou une autre connexion non mesurée, sauf si leur envoi est autorisé sur les connexions mesurées.',
    ), // [FR self-authored]
    'invalid_device': Msg(
      'That device is no longer available. Sync again and try again.',
      'Cet appareil n’est plus disponible. Synchronisez de nouveau et réessayez.',
    ), // [FR self-authored]
  };

  /// The person's own server's refusals (`Rejected`, `shelf_s3.rs`) in
  /// words: what it answered, plainly.
  static const rejected = <String, Msg>{
    'device_revoked': Msg(
      'That device was removed. Sync again before changing it.',
      'Cet appareil a été retiré. Synchronisez de nouveau avant de le modifier.',
    ), // [FR self-authored]
    'bad_address': Msg(
      'That server setup isn’t valid — check the address, bucket and folder.',
      'Cette configuration de serveur n’est pas valide — vérifiez l’adresse, le compartiment et le dossier.',
    ), // [FR self-authored]
    'not_private': Msg(
      'http:// only reaches a server on your own network. Use https:// anywhere else.',
      'http:// n’atteint qu’un serveur de votre propre réseau. Ailleurs, utilisez https://.',
    ), // [FR self-authored]
    'empty_key': Msg(
      'Enter both the access key and the secret key.',
      'Entrez la clé d’accès et la clé secrète.',
    ), // [FR self-authored]
    'not_set': Msg(
      'Set up your own storage first.',
      'Configurez d’abord votre propre stockage.',
    ), // [FR self-authored]
    'no_bucket': Msg(
      'The server answered, but it has no bucket by that name.',
      'Le serveur a répondu, mais il n’a pas de compartiment de ce nom.',
    ), // [FR self-authored]
    'wrong_key': Msg(
      'The server refused the key — check the access key and its secret.',
      'Le serveur a refusé la clé — vérifiez la clé d’accès et son secret.',
    ), // [FR self-authored]
    'not_found': Msg(
      'The server no longer has that part of the file.',
      'Le serveur n’a plus cette partie du fichier.',
    ), // [FR self-authored]
    'rate_limited': Msg(
      'The server asked to slow down — try again in a moment.',
      'Le serveur a demandé de ralentir — réessayez dans un moment.',
    ), // [FR self-authored]
    'no_space': Msg('The server is full.', 'Le serveur est plein.'), // [FR self-authored]
    'quota_exceeded': Msg(
      'Your synced library is full. Keep this file on this device only, or try again after synced storage is freed.',
      'Votre bibliothèque synchronisée est pleine. Gardez ce fichier seulement sur cet appareil, ou réessayez lorsque de l’espace synchronisé sera libéré.',
    ), // [FR self-authored]
    'different_account': Msg(
      'This library belongs to another Dutiva account. Nothing was erased or changed.',
      'Cette bibliothèque appartient à un autre compte Dutiva. Rien n’a été effacé ni modifié.',
    ), // [FR self-authored]
  };

  /// A refusal with a status the app doesn't name (`remote_<status>`).
  static const rejectedRemote = Msg(
    'The server refused that request.',
    'Le serveur a refusé cette demande.',
  ); // [FR self-authored]
}
