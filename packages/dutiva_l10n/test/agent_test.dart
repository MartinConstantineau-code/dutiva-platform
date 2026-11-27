import 'dart:io';

import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:flutter_test/flutter_test.dart';

import 'invest_test.dart' show msgPairsIn, placeholders;

void main() {
  final pairs = msgPairsIn(File('lib/src/agent.dart').readAsStringSync());

  test('the assistant words are complete, in both languages, the same placeholders', () {
    expect(pairs.length, greaterThan(30));
    for (final (en, fr) in pairs) {
      expect(en.trim(), isNotEmpty, reason: fr);
      expect(fr.trim(), isNotEmpty, reason: en);
      expect(placeholders(fr), placeholders(en), reason: en);
      expect(fr, isNot(contains("'")), reason: fr);
    }
  });

  test('no choice is sold harder than another (ADR-0034, decision 9)', () {
    final pushy = RegExp(
      r'\b(recommended|best|smart|unlock|supercharge|let AI|autopilot)\b|recommandé|intelligent',
      caseSensitive: false,
    );
    for (final (en, fr) in pairs) {
      expect(pushy.hasMatch(en), isFalse, reason: en);
      expect(pushy.hasMatch(fr), isFalse, reason: fr);
    }
    // The level that prepares promises nothing changes without approval.
    expect(AgentText.prepareBody.en, contains('Nothing changes until you approve'));
    expect(AgentText.prepareBody.fr, contains('Rien ne change sans votre accord'));
  });
}
