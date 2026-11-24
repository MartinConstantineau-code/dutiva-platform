import 'dart:io';

import 'package:dutiva_l10n/careers.dart';
import 'package:flutter_test/flutter_test.dart';

import 'invest_test.dart' show msgPairsIn, placeholders;

/// Every pair in Careers' catalogue files.
List<(String, String)> _pairs() => [
  for (final f in Directory('lib/src/careers').listSync().whereType<File>())
    ...msgPairsIn(f.readAsStringSync()),
];

final _emoji = RegExp(r'[\u{1F000}-\u{1FAFF}\u{2600}-\u{27BF}]', unicode: true);

/// What Careers never says (Dutiva Web's fact sheet): no promised outcome,
/// no guarantee, nothing that says the AI decides.
final _claims = RegExp(
  r'\bguarantee|\byou will (be hired|get the job)\b|\bget hired\b|\bAI decides\b|'
  r'\bgaranti|\bvous serez embauch',
  caseSensitive: false,
);

void main() {
  final pairs = _pairs();

  test(
    'every pair has both languages, the same placeholders, no straight apostrophe in French',
    () {
      expect(pairs.length, greaterThan(150));
      for (final (en, fr) in pairs) {
        expect(en.trim(), isNotEmpty, reason: fr);
        expect(fr.trim(), isNotEmpty, reason: en);
        expect(placeholders(fr), placeholders(en), reason: en);
        expect(fr, isNot(contains("'")), reason: fr);
      }
    },
  );

  test('no emoji and no promised outcome, in either language', () {
    for (final (en, fr) in pairs) {
      for (final s in [en, fr]) {
        expect(_emoji.hasMatch(s), isFalse, reason: s);
        expect(_claims.hasMatch(s), isFalse, reason: s);
      }
    }
  });

  test('every refusal the core names has words (error.rs, InvalidCareers)', () {
    final error = File('../../core/dutiva-core/src/error.rs').readAsStringSync();
    final doc = error.substring(
      error.indexOf("A candidate's change the Careers rules refuse"),
      error.indexOf('InvalidCareers(String)'),
    );
    final codes = {
      for (final m in RegExp('`([a-z_]+)`').allMatches(doc))
        if (!m.group(1)!.endsWith('.rs')) m.group(1)!,
    }..remove('not_careers');
    expect(codes, isNotEmpty);
    for (final c in codes) {
      expect(CareersRules.codes, contains(c), reason: c);
    }
  });

  test('both sides of an application use the same status words', () {
    for (final s in ['submitted', 'interview', 'rejected', 'withdrawn']) {
      expect(CareersBoard.status(s).en, isNot(s));
    }
    expect(CareersCommon.appName.fr, 'Dutiva Carrières');
  });
}
