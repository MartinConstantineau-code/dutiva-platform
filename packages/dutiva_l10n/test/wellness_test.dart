import 'dart:io';

import 'package:dutiva_l10n/wellness.dart';
import 'package:flutter_test/flutter_test.dart';

import 'invest_test.dart' show msgPairsIn, placeholders;

/// Every `Msg` literal in the Wellness catalogue, by file.
final files = {
  'common': msgPairsIn(File('lib/src/wellness/common.dart').readAsStringSync()),
  'access': msgPairsIn(File('lib/src/wellness/access.dart').readAsStringSync()),
  'memories': msgPairsIn(File('lib/src/wellness/memories.dart').readAsStringSync()),
  'today': msgPairsIn(File('lib/src/wellness/today.dart').readAsStringSync()),
  'mira': msgPairsIn(File('lib/src/wellness/mira.dart').readAsStringSync()),
  'guide': msgPairsIn(File('lib/src/wellness/guide.dart').readAsStringSync()),
  'practice': msgPairsIn(File('lib/src/wellness/practice.dart').readAsStringSync()),
  'community': msgPairsIn(File('lib/src/wellness/community.dart').readAsStringSync()),
  'record': msgPairsIn(File('lib/src/wellness/record.dart').readAsStringSync()),
  'reminders': msgPairsIn(File('lib/src/wellness/reminders.dart').readAsStringSync()),
  'story': msgPairsIn(File('lib/src/wellness/story.dart').readAsStringSync()),
  'voice': msgPairsIn(File('lib/src/wellness/voice.dart').readAsStringSync()),
  'mind': msgPairsIn(File('lib/src/wellness/mind.dart').readAsStringSync()),
};

/// The standing notices name what the product is not ("not ...
/// treatment", "not a therapist"); the copy rule's words are allowed there.
final notices = {
  WellnessCommon.disclaimer.en,
  WellnessCommon.miraDisclaimer.en,
  // The community rules name what members must not tell each other to do.
  WellnessCommunity.rules.en,
  // The library's footnote names what the shelf is not ("not therapy,
  // diagnosis or treatment"), as the disclaimer does.
  WellnessLibrary.footnote.en,
};

/// Staff-only copy on the review desk, the web's own words: "the passages
/// behind each draft" means the source text, not a member falling behind.
/// The copy rule is for what members read.
final staffOnly = {WellnessReview.intro.en, WellnessReview.evidence.en};

/// Your record names the member's own facts, in the web's words: a
/// treatment they receive is theirs to file. The copy rule is for how the
/// product speaks about the member, not the kinds of fact they keep.
final recordFacts = {
  WellnessRecord.intro.en,
  WellnessRecord.kinds['treatment']!.en,
  WellnessProviderNote.kinds['treatment']!.en,
};

void main() {
  test('the catalogue keeps every ported entry', () {
    expect(
      files['common'],
      hasLength(51),
    ); // the sign-in bar's words and the email placeholder (landing.ts, portal.ts)
    // S5: the sensory & access panel and its worded forms; the panel's
    // title, the six names and two shared hints are every app's now
    // (`AccessText`, ADR-0017), so Wellness keeps its own five.
    expect(files['access'], hasLength(5));
    expect(files['memories'], hasLength(25));
    expect(files['today'], hasLength(109)); // portal.ts, the check-in on Today; S2a adds the Not sure yet affordance and the sensory-load words; S2c adds Mira's reflection label; S2d adds the per-entry visibility choice; S5 adds the glance's worded forms; journal, check-in/day-mode and habit/tick sync states add the pending, refused and conflict explanations
    expect(files['mira'], hasLength(66)); // portal.ts, Mira's conversation; the crisis turn's words (ADR-0005); S3d adds the Discuss-with-Mira seeds; S4 adds the reflection's seed; S5 adds the photo line's worded form; the header's More menu; Android's bubble
    expect(files['guide'], hasLength(151)); // guide.ts (starters included) and footer_care; guide sync states add the pending, refused and conflict explanations
    expect(files['practice'], hasLength(166)); // portal.ts: arrival, pauses, exercises, paths, library, knowledge; S5 adds the paths card's worded forms; S6 adds box breathing
    expect(files['community'], hasLength(148)); // community.ts (the rules, one literal since 2026-12-01; ADR-0007 adds the adult declaration)
    expect(files['record'], hasLength(53)); // portal.ts, Your record; S5 adds the shared line's worded form; S7 adds who can see your journey; record and journey sync states add the pending, refused and conflict explanations
    expect(files['reminders'], hasLength(16)); // portal.ts, reminders on You
    // S3b: the twelve-week mood chart and its four named seasons.
    // S3d: the day row's record label.
    expect(files['story'], hasLength(15));
    // portal.ts, Voice (P5): 28; then Mira's figure and the video call: 7;
    // then the call in captions and the mic opening: 3; then the browser
    // ear's one-time download: 1.
    expect(files['voice'], hasLength(44));
    // ADR-0012: Mira & your data, the own-server line on sign-in and Mira's
    // own-model line; ADR-0018 as amended adds the "Where Mira thinks"
    // screen's words (36); ADR-0030 adds the shared-store switch and the
    // "also used by" and "still used by" lines (4).
    expect(files['mind'], hasLength(143));
  });

  test('the guide has nine sections, each titled and described, and its starters', () {
    expect(guideSections, hasLength(9));
    for (final s in guideSections) {
      expect(WellnessGuide.sectionTitles[s], isNotNull, reason: s);
      expect(WellnessGuide.sectionHints[s], isNotNull, reason: s);
    }
    expect(WellnessGuide.startLines, hasLength(26));
    // The hard-day card is never called a plan of any kind, in either language.
    for (final m in [
      WellnessGuide.sectionTitles['s6']!,
      WellnessGuide.sectionHints['s6']!,
      WellnessGuide.hardDayTitle,
    ]) {
      expect(m.en.toLowerCase(), isNot(contains('plan')));
      expect(m.fr.toLowerCase(), isNot(contains('plan')));
    }
  });

  test('Mira says what she is looking up, as the web does', () {
    expect(miraBusyLabel(['web_search']), WellnessMira.busyWeb);
    expect(miraBusyLabel(['web_fetch']), WellnessMira.busyPage);
    expect(miraBusyLabel(['get_recent_record']), WellnessMira.busyRecord);
    expect(miraBusyLabel(['prepare_provider_note']), WellnessMira.busyGeneric);
  });

  test('the check-in has five words a scale and seven prompts, as the web', () {
    expect(WellnessToday.moodWords, hasLength(5));
    expect(WellnessToday.energyWords, hasLength(5));
    expect(WellnessToday.sensoryWords, hasLength(5));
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
      if (notices.contains(en) || staffOnly.contains(en) || recordFacts.contains(en)) continue;
      expect(wellnessBannedIn(en), isNull, reason: en);
      expect(wellnessBannedIn(fr), isNull, reason: fr);
    }
  });

  test('the notices carry the same hedges in English and French', () {
    const d = WellnessCommon.disclaimer;
    for (final (en, fr) in [
      ('self-tracking', 'autosuivi'),
      ('does not provide', 'n’offre ni'),
      ('diagnosis', 'diagnostic'),
      ('not a crisis service', 'pas un service de crise'),
    ]) {
      expect(d.en, contains(en));
      expect(d.fr, contains(fr));
    }
    const m = WellnessCommon.miraDisclaimer;
    expect(m.en, contains('not a therapist'));
    expect(m.fr, contains('un ou une thérapeute'));
    expect(m.en, contains('9‑8‑8'));
    expect(m.fr, contains('9‑8‑8'));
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
