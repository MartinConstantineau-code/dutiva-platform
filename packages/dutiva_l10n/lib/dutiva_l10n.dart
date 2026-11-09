/// Dutiva localization: every user-facing string as an `{ en, fr }` pair.
///
/// French marked `[FR self-authored]` was written here, not from an
/// approved handoff; it needs review before release.
library;

import 'package:flutter/widgets.dart';

/// One string in both languages.
@immutable
class Msg {
  const Msg(this.en, this.fr);
  final String en;
  final String fr;

  String of(Locale locale) => locale.languageCode == 'fr' ? fr : en;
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
