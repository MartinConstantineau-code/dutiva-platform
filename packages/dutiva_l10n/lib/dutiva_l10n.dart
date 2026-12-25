/// Dutiva localization: every user-facing string as an `{ en, fr }` pair,
/// and money and dates formatted the same way in every app.
///
/// Product catalogues sit beside this library (`invest.dart`,
/// `wellness.dart`). French
/// written in the native apps, not ported from an approved catalogue, is
/// marked `[FR self-authored]` where it is defined; it needs review before
/// release.
library;

import 'package:flutter/widgets.dart';

import 'src/msg.dart';

export 'src/access.dart';
export 'src/agent.dart';
export 'src/carry.dart';
export 'src/device_setup.dart';
export 'src/door.dart';
export 'src/erasure.dart';
export 'src/format.dart';
export 'src/conversation.dart';
export 'src/frame.dart';
export 'src/install.dart';
export 'src/memory_model.dart';
export 'src/msg.dart';
export 'src/quick_reply.dart';

/// A [Msg] read in a Flutter locale.
extension MsgLocale on Msg {
  String of(Locale locale) => forLanguage(locale.languageCode);
}

/// The languages every Dutiva app ships.
const supportedLocales = [Locale('en', 'CA'), Locale('fr', 'CA')];

/// Reads a [Msg] in the current locale: `context.t(msg)`.
extension Translate on BuildContext {
  String t(Msg m) => m.of(Localizations.localeOf(this));

  /// Fills `{name}` placeholders.
  String tf(Msg m, Map<String, String> values) =>
      values.entries.fold(t(m), (s, e) => s.replaceAll('{${e.key}}', e.value));

  bool get isFrench => Localizations.localeOf(this).languageCode == 'fr';
}
