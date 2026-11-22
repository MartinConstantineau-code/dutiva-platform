import 'dart:io';

import 'package:dutiva_invest/strings.dart';
import 'package:dutiva_l10n/invest.dart';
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
  test('the app writes in Invest’s shared vocabulary', () {
    final pairs = selfAuthored();
    expect(pairs, isNotEmpty);
    for (final (en, fr) in pairs) {
      expect(bannedIn(en, french: false), isEmpty, reason: en);
      expect(bannedIn(fr, french: true), isEmpty, reason: fr);
      expect(placeholders(fr), placeholders(en), reason: en);
    }
  });

  test('sign-in, legal and status words come from the ported catalogue', () {
    expect(S.disclaimer, InvestCommon.disclaimer);
    // The body is the app's own now: it promises a link, not a code.
    expect(S.signInTitle, InvestCommon.signInTitle);
    expect(S.deposit, statusLabel('deposit'));
  });
}
