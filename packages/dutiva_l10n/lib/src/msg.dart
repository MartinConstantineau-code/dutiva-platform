// The en/fr pair and its plural rule, in plain Dart: no Flutter import, so
// tool/gen_strings.dart can read the catalogues from the Dart VM and write
// them out for native clients.

/// One string in both languages.
class Msg {
  const Msg(this.en, this.fr);
  final String en;
  final String fr;

  /// `fr` for any French language code, `en` for everything else.
  String forLanguage(String languageCode) => languageCode == 'fr' ? fr : en;

  @override
  bool operator ==(Object other) => other is Msg && other.en == en && other.fr == fr;

  @override
  int get hashCode => Object.hash(en, fr);

  @override
  String toString() => 'Msg($en | $fr)';
}

/// Count-dependent copy: English is singular only at 1, French below 2
/// ("0 règle", "1 règle", "2 règles"). Fill `{n}` with `Translate.tf`.
/// Native resources follow the same rule: Android's and Apple's French
/// `one` category is 0 and 1.
Msg plural(num n, Msg one, Msg other) =>
    Msg(n == 1 ? one.en : other.en, n.abs() < 2 ? one.fr : other.fr);
