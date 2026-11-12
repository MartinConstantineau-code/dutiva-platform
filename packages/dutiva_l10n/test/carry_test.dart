import 'dart:io';

import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:dutiva_l10n/invest.dart';
import 'package:dutiva_l10n/wellness.dart';
import 'package:flutter_test/flutter_test.dart';

import 'invest_test.dart' show msgPairsIn, placeholders;

void main() {
  final pairs = msgPairsIn(File('lib/src/carry.dart').readAsStringSync());

  test('the carry words are complete and shared by every app', () {
    expect(pairs, hasLength(12));
    for (final (en, fr) in pairs) {
      expect(fr.trim(), isNotEmpty, reason: en);
      expect(placeholders(fr), placeholders(en), reason: en);
      expect(fr, isNot(contains("'")), reason: fr);
    }
  });

  test('they meet both products’ copy rules', () {
    for (final (en, fr) in pairs) {
      expect(wellnessBannedIn(en), isNull, reason: en);
      expect(wellnessBannedIn(fr), isNull, reason: fr);
      expect(bannedIn(en, french: false), isEmpty, reason: en);
      expect(bannedIn(fr, french: true), isEmpty, reason: fr);
    }
  });

  test('the send sheet names where it goes; the receive screen says nothing is kept yet', () {
    expect(CarryText.sendWhere.en, contains('{other}'));
    expect(CarryText.sendBody.en, contains('{app}'));
    expect(CarryText.receiveBody.en, contains('Nothing is kept until you say so'));
    expect(CarryText.receiveBody.fr, contains('Rien n’est gardé sans votre accord'));
  });
}
