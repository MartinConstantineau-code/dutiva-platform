import 'dart:io';

import 'package:dutiva_l10n/wellness.dart';
import 'package:flutter_test/flutter_test.dart';

import 'invest_test.dart' show msgPairsIn, placeholders;

/// Every `Msg` literal in the Wellness catalogue, by file.
final files = {
  'common': msgPairsIn(File('lib/src/wellness/common.dart').readAsStringSync()),
  'memories': msgPairsIn(File('lib/src/wellness/memories.dart').readAsStringSync()),
  'today': msgPairsIn(File('lib/src/wellness/today.dart').readAsStringSync()),
};

/// The two standing notices name what the product is not ("not ...
/// treatment", "not a therapist"); the copy rule's words are allowed there.
final notices = {WellnessCommon.disclaimer.en, WellnessCommon.miraDisclaimer.en};

void main() {
  test('the catalogue keeps every ported entry', () {
    expect(files['common'], hasLength(46));
    expect(files['memories'], hasLength(21));
    expect(files['today'], hasLength(32)); // portal.ts, the check-in on Today
  });

  test('the check-in has five words a scale and seven prompts, as the web', () {
    expect(WellnessToday.moodWords, hasLength(5));
    expect(WellnessToday.energyWords, hasLength(5));
    expect(WellnessToday.prompts, hasLength(7));
  });

  test('the day’s prompt is the web’s dailyIndex, turning over at local midnight', () {
    // 10 November 2026 is day 20,767 since 1970-01-01: 20,767 mod 7 is 5.
    expect(dailyIndex(7, DateTime(2026, 11, 10, 0, 1)), 5);
    expect(dailyIndex(7, DateTime(2026, 11, 10, 23, 59)), 5);
    expect(dailyIndex(7, DateTime(2026, 11, 11, 0, 1)), 6);
    expect(dailyIndex(0, DateTime(2026, 11, 10)), 0);
  });

  test('every pair has both languages and the same placeholders', () {
    for (final (en, fr) in files.values.expand((p) => p)) {
      expect(en.trim(), isNotEmpty);
      expect(fr.trim(), isNotEmpty, reason: en);
      expect(placeholders(fr), placeholders(en), reason: en);
    }
  });

  test('no string uses a word the copy rule bans, in either language', () {
    for (final (en, fr) in files.values.expand((p) => p)) {
      if (notices.contains(en)) continue;
      expect(wellnessBannedIn(en), isNull, reason: en);
      expect(wellnessBannedIn(fr), isNull, reason: fr);
    }
  });

  test('the notices carry the same hedges in English and French', () {
    const d = WellnessCommon.disclaimer;
    for (final (en, fr) in [
      ('self-tracking', 'autosurveillance'),
      ('does not provide', 'n’offre ni'),
      ('diagnosis', 'diagnostic'),
      ('not a crisis service', 'pas un service de crise'),
    ]) {
      expect(d.en, contains(en));
      expect(d.fr, contains(fr));
    }
    const m = WellnessCommon.miraDisclaimer;
    expect(m.en, contains('not a therapist'));
    expect(m.fr, contains('pas un·e thérapeute'));
    expect(m.en, contains('9-8-8'));
    expect(m.fr, contains('9-8-8'));
  });

  test('French uses the typographic apostrophe, as the web does', () {
    for (final (_, fr) in files.values.expand((p) => p)) {
      expect(fr, isNot(contains("'")), reason: fr);
    }
  });

  test('the banned list catches what it is meant to, and only that', () {
    expect(wellnessBannedIn('Keep your streak going'), isNotNull);
    expect(wellnessBannedIn('We monitor your mood'), isNotNull);
    expect(wellnessBannedIn('Une série de 5 jours'), isNotNull);
    expect(wellnessBannedIn('Vous êtes en retard'), isNotNull);
    expect(wellnessBannedIn('A habit you kept'), isNull);
    expect(wellnessBannedIn('Un outil d’autosurveillance'), isNull);
  });

  test('a sign-in failure reads as a sentence, never the server text', () {
    expect(wellnessSignInError('otp_expired', verifying: true), WellnessCommon.codeFailed);
    expect(wellnessSignInError('signup_disabled', verifying: false), WellnessCommon.inviteBody);
    expect(
      wellnessSignInError('email_address_invalid', verifying: false),
      WellnessCommon.invalidEmail,
    );
    expect(wellnessSignInError('boom', verifying: false), WellnessCommon.sendFailed);
    expect(wellnessSignInError(null, verifying: true), WellnessCommon.codeFailed);
  });
}
