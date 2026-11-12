// Carrying one memory between Dutiva apps (ADR-0002), in the words every
// app shares [FR self-authored]. `{app}` is this app's name, `{other}` the
// app the member is likely sending to, `{assistant}` this app's assistant.

import 'msg.dart';

/// The send sheet and the receive screen, the same words in every app.
abstract final class CarryText {
  static const send = Msg('Send to another app', 'Envoyer vers une autre application');
  static const sendTitle = Msg('Send this memory', 'Envoyer ce souvenir');
  static const sendBody = Msg(
    'Only these words leave {app}, as plain text, through your device’s share sheet. Nothing else goes with them: not your account, not where they came from.',
    'Seuls ces mots quittent {app}, en texte brut, par le menu de partage de votre appareil. Rien d’autre ne les accompagne : ni votre compte, ni leur provenance.',
  );
  static const sendWhere = Msg(
    'To keep them in {other}, choose {other} next. It shows you the words and asks before keeping anything.',
    'Pour les garder dans {other}, choisissez {other} ensuite. L’application vous montre les mots et vous demande avant de garder quoi que ce soit.',
  );
  static const sendGo = Msg('Choose where to send', 'Choisir où l’envoyer');
  static const receiveTitle = Msg('Keep this?', 'Garder ceci ?');
  static const receiveBody = Msg(
    'This was shared with {app}. Read it, change it if you like, and keep it as a memory, or let it go. Nothing is kept until you say so.',
    'Ceci a été partagé avec {app}. Lisez-le, modifiez-le au besoin, et gardez-le comme souvenir, ou laissez-le. Rien n’est gardé sans votre accord.',
  );
  static const receiveAssistant = Msg(
    '{assistant} won’t read it until you allow it.',
    '{assistant} ne le lira pas tant que vous ne l’aurez pas permis.',
  );
  static const receiveTooLong = Msg(
    'Too long to keep: a memory holds 4,000 characters at most.',
    'Trop long pour être gardé : un souvenir compte au plus 4 000 caractères.',
  );
  static const keep = Msg('Keep it', 'Le garder');
  static const letGo = Msg('Let it go', 'Le laisser');
  static const kept = Msg('Kept', 'Gardé');
}
