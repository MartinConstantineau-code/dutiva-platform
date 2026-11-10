// Ported from the Invest web app (dutiva-canada/invest, commit d5d0d4e),
// src/i18n/vocabulary.ts. The source is Invest's docs/EXPERIENCE.md, section 4.

part of '../../invest.dart';

/// A word that never reaches the screen, and what to say instead. Code
/// identifiers keep their names (thesis, sweep, strategy); this list is
/// about what a holder reads.
class BannedTerm {
  BannedTerm._(this.pattern, this.french, this.say);

  /// Case-insensitive, whole word.
  final RegExp pattern;
  final bool french;
  final String say;
}

BannedTerm _en(String p, String say) =>
    BannedTerm._(RegExp('\\b($p)\\b', caseSensitive: false), false, say);

// \b is ASCII-only, so accented letters need explicit word edges.
BannedTerm _fr(String p, String say) => BannedTerm._(
  RegExp('(^|[^\\p{L}])($p)(?=\$|[^\\p{L}])', caseSensitive: false, unicode: true),
  true,
  say,
);

final List<BannedTerm> investBannedTerms = [
  _en('thesis|theses', 'why I own it'),
  _en('verdicts?', 'status / check'),
  _en('break rules?', 'deal-breaker'),
  _en('drift rules?', 'early warning'),
  _en('sweeps?', 'daily check'),
  _en('reaffirm(ed)?', 'I still agree'),
  _en('swot', 'strengths & risks'),
  _en('scan board', 'topics I follow'),
  _en('strateg(y|ies)', 'alert(s)'),
  _en('rule sets?', 'alert'),
  _en('triage', 'needs a look'),
  _en('unrealized', 'gain or loss since you bought'),
  _en('p&l', 'gain or loss'),
  _en('wt', 'share of your portfolio'),
  _en('avg cost|cost basis|basis', 'what you paid (average)'),
  _en('healthy|drifting|broken|unscanned', 'on track / needs a look / off track / not checked yet'),
  _en('book', 'portfolio'),
  _en('intelligence', 'check-ups'),
  _fr('thèses?', 'pourquoi je le détiens'),
  _fr('verdicts?', 'statut / vérification'),
  _fr('balayages?', 'vérification quotidienne'),
  _fr('reconfirmer|reconfirmé', "je suis toujours d'accord"),
  _fr('ffpm|ffom|swot', 'forces et risques'),
  _fr('stratégies?', 'alerte(s)'),
  _fr('livre', 'portefeuille'),
  _fr('veille', 'suivi'),
  _fr('marques?', 'cours / évaluation'),
  _fr(
    'saine|brisée|dérive|non analysée',
    'en bonne voie / à revoir / hors de cible / pas encore vérifié',
  ),
  _fr('non réalisée?', "gain ou perte depuis l'achat"),
];

/// Every banned term in [text], for the given language.
List<BannedTerm> bannedIn(String text, {required bool french}) =>
    investBannedTerms.where((b) => b.french == french && b.pattern.hasMatch(text)).toList();
