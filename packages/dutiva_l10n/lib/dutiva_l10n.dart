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

export 'src/format.dart';

/// One string in both languages.
@immutable
class Msg {
  const Msg(this.en, this.fr);
  final String en;
  final String fr;

  String of(Locale locale) => locale.languageCode == 'fr' ? fr : en;

  @override
  bool operator ==(Object other) => other is Msg && other.en == en && other.fr == fr;

  @override
  int get hashCode => Object.hash(en, fr);

  @override
  String toString() => 'Msg($en | $fr)';
}

/// Count-dependent copy: English is singular only at 1, French below 2
/// ("0 règle", "1 règle", "2 règles"). Fill `{n}` with [Translate.tf].
Msg plural(num n, Msg one, Msg other) =>
    Msg(n == 1 ? one.en : other.en, n.abs() < 2 ? one.fr : other.fr);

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
