// What an assistant says, at once and with no model, to a message that is
// only a greeting, a thank-you or a goodbye [FR self-authored]
// (ADR-0018, amended 2026-11-28). The same words for every assistant, so
// none names itself. Two of each, taken in turn, so it doesn't sound
// canned.

import 'msg.dart';

/// The instant replies, by kind.
abstract final class QuickReplyText {
  static const hello = [
    Msg('Hi! What’s on your mind?', 'Bonjour! À quoi pensez-vous?'),
    Msg('Hello! How can I help?', 'Bonjour! Comment puis-je vous aider?'),
  ];
  static const thanks = [
    Msg('You’re welcome!', 'De rien!'),
    Msg(
      'Anytime. I’m here if you need anything else.',
      'Avec plaisir. Je suis là si vous avez besoin d’autre chose.',
    ),
  ];
  static const bye = [
    Msg(
      'Take care! I’m here whenever you need me.',
      'Prenez soin de vous! Je suis là quand vous en aurez besoin.',
    ),
    Msg('Bye for now. Come back anytime.', 'À bientôt. Revenez quand vous voulez.'),
  ];
}
