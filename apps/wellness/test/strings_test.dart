import 'dart:io';

import 'package:dutiva_l10n/wellness.dart';
import 'package:dutiva_wellness/guide_screen.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fake_core.dart';

/// The `Msg('en', 'fr')` literals in lib/strings.dart, unescaped.
List<(String, String)> selfAuthored() {
  const lit = r"'((?:[^'\\]|\\.)*)'";
  final source = File('lib/strings.dart').readAsStringSync();
  String unescape(String s) => s.replaceAll(r"\'", "'");
  return [
    for (final m in RegExp('Msg\\(\\s*$lit,\\s*$lit,?\\s*\\)').allMatches(source))
      (unescape(m.group(1)!), unescape(m.group(2)!)),
  ];
}

Set<String> placeholders(String s) =>
    RegExp(r'\{(\w+)\}').allMatches(s).map((m) => m.group(1)!).toSet();

void main() {
  test('the app’s own words keep Wellness’s copy rule', () {
    final pairs = selfAuthored();
    expect(pairs, hasLength(188)); // ADR-0009's feed adds its strings (tabs, actions, moments, ends) // ADR-0010 adds fifty-one in all: Home, the five places, Journey, reading, Mira's corner, Circles and Listeners; then the vault open in another window and a plain share refusal; then ADR-0034's word when Mira leaves a suggestion (one; the switches are shared now); the scan structure adds ten; the overflow menus' accessible name adds one
    for (final (en, fr) in pairs) {
      expect(wellnessBannedIn(en), isNull, reason: en);
      expect(wellnessBannedIn(fr), isNull, reason: fr);
      expect(placeholders(fr), placeholders(en), reason: en);
      // The web's typography: curly apostrophes, never a straight one.
      expect(en, isNot(contains("'")), reason: en);
      expect(fr, isNot(contains("'")), reason: fr);
    }
  });

  test('nothing here claims more than the web does', () {
    for (final (en, _) in selfAuthored()) {
      for (final word in ['therap', 'diagnos', 'heal', 'track', 'score', 'progress']) {
        expect(en.toLowerCase(), isNot(contains(word)), reason: en);
      }
    }
  });

  test('the field guide counts sections in the right number', () {
    final one = [FakeCore.line('a', 's1', 'letter', 'x'), FakeCore.line('b', 's1', 'move', 'y')];
    expect(guideCountLine(one)?.en, '2 lines in 1 section');
    expect(guideCountLine(one)?.fr, '2 lignes dans 1 section');
    final two = [...one, FakeCore.line('c', 's2', 'move', 'z')];
    expect(guideCountLine(two)?.en, '3 lines across 2 sections');
  });

  test('the field guide hides its count when the member hides all counts', () {
    final one = [FakeCore.line('a', 's1', 'letter', 'x'), FakeCore.line('b', 's1', 'move', 'y')];
    expect(guideCountLine(one, hideCounts: true), isNull);
    expect(guideCountLine(const [], hideCounts: true), isNull);
  });
}
