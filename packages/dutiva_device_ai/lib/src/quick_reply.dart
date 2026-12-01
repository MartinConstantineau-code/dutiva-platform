// An answer with no model, for a message that needs none: only a
// greeting, a thank-you or a goodbye, in English or French (ADR-0018,
// amended 2026-11-28). The core has already built the turn, after its
// crisis check, and files this reply like any other; anything else, even
// "thanks, and one more thing", goes to the model.

import 'package:dutiva_l10n/dutiva_l10n.dart';

import 'device_ai_types.dart';

const _hello = {
  'hi',
  'hello',
  'hey',
  'hiya',
  'hi there',
  'hello there',
  'hey there',
  'yo',
  'good morning',
  'good afternoon',
  'good evening',
  'morning',
  'bonjour',
  'bonsoir',
  'salut',
  'allo',
  'coucou',
  'bon matin',
  'bonjour a vous',
};

const _thanks = {
  'thanks',
  'thank you',
  'thanks a lot',
  'thank you so much',
  'thanks so much',
  'many thanks',
  'thx',
  'ty',
  'cheers',
  'thanks again',
  'thank you very much',
  'merci',
  'merci beaucoup',
  'merci bien',
  'merci encore',
  'mille mercis',
};

const _bye = {
  'bye',
  'goodbye',
  'bye bye',
  'good night',
  'goodnight',
  'see you',
  'see you later',
  'see ya',
  'later',
  'talk later',
  'talk to you later',
  'night',
  'au revoir',
  'bonne nuit',
  'a plus',
  'a plus tard',
  'a bientot',
  'bonne soiree',
  'bonne journee',
  'a la prochaine',
};

/// The words alone: lower case, no accents, punctuation or emoji, one
/// space between words.
String _bare(String s) {
  const from = 'àâäáãçéèêëíìîïñóòôöõúùûüýÿ’';
  const to = 'aaaaaceeeeiiiinooooouuuuyy\'';
  final b = StringBuffer();
  for (final r in s.toLowerCase().runes) {
    final c = String.fromCharCode(r);
    final i = from.indexOf(c);
    final d = i >= 0 ? to[i] : c;
    final code = d.codeUnitAt(0);
    final word = (code >= 0x61 && code <= 0x7a) || (code >= 0x30 && code <= 0x39);
    b.write(word ? d : ' ');
  }
  return b.toString().trim().split(RegExp(r'\s+')).where((w) => w.isNotEmpty).join(' ');
}

/// The instant reply to a turn's last line, or null when the model should
/// answer. Which of a kind's words: taken in turn by how long the
/// conversation is.
String? quickReply(List<DeviceLine> lines, String lang) {
  if (lines.isEmpty || lines.last.role != 'user') return null;
  final said = _bare(lines.last.content);
  if (said.isEmpty || said.length > 24) return null;
  final kind = _hello.contains(said)
      ? QuickReplyText.hello
      : _thanks.contains(said)
      ? QuickReplyText.thanks
      : _bye.contains(said)
      ? QuickReplyText.bye
      : null;
  if (kind == null) return null;
  final turns = lines.where((l) => l.role == 'user').length;
  return kind[turns % kind.length].forLanguage(lang);
}
