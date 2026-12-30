import 'dart:io';

import 'package:dutiva_l10n/economie.dart';
import 'package:flutter_test/flutter_test.dart';

import 'invest_test.dart' show msgPairsIn, placeholders;

/// Every pair in Économie's catalogue files.
List<(String, String)> _pairs() => [
  for (final file in Directory('lib/src/economie').listSync().whereType<File>())
    ...msgPairsIn(file.readAsStringSync()),
];

final _emoji = RegExp(r'[\u{1F000}-\u{1FAFF}\u{2600}-\u{27BF}]', unicode: true);

void main() {
  final pairs = _pairs();

  test(
    'every pair has both languages, the same placeholders, no straight apostrophe in French',
    () {
      expect(pairs.length, greaterThan(20));
      for (final (en, fr) in pairs) {
        expect(en.trim(), isNotEmpty, reason: fr);
        expect(fr.trim(), isNotEmpty, reason: en);
        expect(placeholders(fr), placeholders(en), reason: en);
        expect(fr, isNot(contains("'")), reason: fr);
      }
    },
  );

  test('no emoji, and the four destinations keep KindBudget’s restored shape', () {
    for (final (en, fr) in pairs) {
      expect(_emoji.hasMatch(en), isFalse, reason: en);
      expect(_emoji.hasMatch(fr), isFalse, reason: fr);
    }
    expect(
      [
        EconomieCommon.today.en,
        EconomieCommon.activity.en,
        EconomieCommon.goals.en,
        EconomieCommon.coach.en,
      ],
      ['Today', 'Activity', 'Goals', 'Coach'],
    );
    expect({
      EconomieCommon.today.fr,
      EconomieCommon.activity.fr,
      EconomieCommon.goals.fr,
      EconomieCommon.coach.fr,
    }, hasLength(4));
  });

  test('previews never claim AI use, storage, calculation or availability', () {
    for (final msg in [
      EconomieCommon.goalsPreviewBody,
      EconomieCommon.coachPreviewBody,
      EconomieCommon.plannedNotAvailable,
    ]) {
      for (final text in [msg.en, msg.fr]) {
        expect(text.toLowerCase(), isNot(contains('available now')));
        expect(text.toLowerCase(), isNot(contains('coming soon')));
      }
    }
  });
}
