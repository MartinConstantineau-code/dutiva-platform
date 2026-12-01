// A conversation with an assistant, the same in every app (the Advisor
// audit, 2026-11-30): copying a reply, a reply that stopped too soon, and
// what the keyboard does in the box.

import 'msg.dart';

abstract final class ConversationText {
  // [FR self-authored]
  static const copy = Msg('Copy', 'Copier');
  // [FR self-authored]
  static const copied = Msg('Copied', 'Copié');
  // [FR self-authored]
  static const cutShort = Msg(
    'This answer stopped before it was finished.',
    'Cette réponse s’est arrêtée avant la fin.',
  );
  // [FR self-authored]
  static const keepGoing = Msg('Continue', 'Continuer');

  /// Sent as the person's next words when they ask for the rest.
  static const keepGoingAsk = Msg(
    // [FR self-authored]
    'Please continue where you stopped.',
    'Veuillez continuer là où la réponse s’est arrêtée.',
  );

  /// Under the box on a computer.
  static const enterSends = Msg(
    // [FR self-authored]
    'Enter sends · Shift+Enter adds a line',
    'Entrée envoie · Maj+Entrée ajoute une ligne',
  );

  /// Dutiva's own model, in "Where it thinks", while the cloud AI is off.
  static const cloudOff = Msg(
    // [FR self-authored]
    'Off for now: Dutiva’s cloud AI isn’t answering yet.',
    'Désactivé pour l’instant : l’IA infonuagique de Dutiva ne répond pas encore.',
  );
}
