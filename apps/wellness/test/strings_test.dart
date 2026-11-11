import 'dart:io';

import 'package:dutiva_l10n/wellness.dart';
import 'package:flutter_test/flutter_test.dart';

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
    expect(pairs, hasLength(27));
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
}
