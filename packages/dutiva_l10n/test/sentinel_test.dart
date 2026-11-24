import 'dart:io';

import 'package:dutiva_l10n/sentinel.dart';
import 'package:flutter_test/flutter_test.dart';

import 'invest_test.dart' show msgPairsIn, placeholders;

/// Every pair in Sentinel's catalogue files.
List<(String, String)> _pairs() => [
  for (final f in Directory('lib/src/sentinel').listSync().whereType<File>())
    ...msgPairsIn(f.readAsStringSync()),
];

final _emoji = RegExp(r'[\u{1F000}-\u{1FAFF}\u{2600}-\u{27BF}]', unicode: true);

/// What Sentinel never says (docs/FACTS.md in dutiva-canada/cyber-security):
/// a clean board is "nothing detected", never safe, secure or compliant.
final _claims = RegExp(
  r'\byou are safe\b|\b(is|are) (safe|secure|protected)\b|\bno vulnerabilities\b|'
  r'\bcompliant\b|\bcertified\b|\b24/7\b|\bauto-?remediat|\bunder attack\b|'
  r'\bvous êtes en sécurité\b|\bconforme\b|\bcertifié',
  caseSensitive: false,
);

void main() {
  final pairs = _pairs();

  test(
    'every pair has both languages, the same placeholders, no straight apostrophe in French',
    () {
      expect(pairs.length, greaterThan(300));
      for (final (en, fr) in pairs) {
        expect(en.trim(), isNotEmpty, reason: fr);
        expect(fr.trim(), isNotEmpty, reason: en);
        expect(placeholders(fr), placeholders(en), reason: en);
        expect(fr, isNot(contains("'")), reason: fr);
      }
    },
  );

  test('no emoji and no unhedged claim, in either language', () {
    for (final (en, fr) in pairs) {
      for (final s in [en, fr]) {
        expect(_emoji.hasMatch(s), isFalse, reason: s);
        expect(_claims.hasMatch(s), isFalse, reason: s);
      }
    }
  });

  test('every refusal the core names has words (error.rs, InvalidSentinel)', () {
    final error = File('../../core/dutiva-core/src/error.rs').readAsStringSync();
    final doc = error.substring(
      error.indexOf('A Sentinel change its rules refuse'),
      error.indexOf('InvalidSentinel(String)'),
    );
    final codes = {
      for (final m in RegExp('`([a-z_]+)`').allMatches(doc))
        if (!m.group(1)!.endsWith('.rs')) m.group(1)!,
    }..removeAll({'not_sentinel', 'not_signed_in', 'bad_organization', 'not_a_member'});
    expect(codes, isNotEmpty);
    for (final c in codes) {
      expect(SentinelRules.codes, contains(c), reason: c);
    }
  });

  test('the five destinations and the name', () {
    expect(SentinelCommon.appName.fr, 'Dutiva Sentinel');
    expect(
      [
        SentinelCommon.watch,
        SentinelCommon.estate,
        SentinelCommon.findings,
        SentinelCommon.intel,
        SentinelCommon.standing,
      ].map((m) => m.fr).toSet(),
      hasLength(5),
    );
  });
}
