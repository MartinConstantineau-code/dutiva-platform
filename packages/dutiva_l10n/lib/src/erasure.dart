// Account-erasure recovery, the same state in every product. All French is
// [FR self-authored].

import 'msg.dart';

abstract final class ErasureText {
  /// The auth account is gone and the server owns the remaining storage
  /// cleanup. Never used before that state is established.
  static const serverFinishing = Msg(
    'Your account is closed. Some files still need to be deleted on the server. Dutiva will keep working on that; you do not need to try again.',
    'Votre compte est fermé. Certains fichiers doivent encore être supprimés du serveur. Dutiva poursuivra ce travail ; vous n’avez pas à réessayer.',
  ); // [FR self-authored]
}
