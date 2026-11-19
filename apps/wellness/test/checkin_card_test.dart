// The check-in's "Not sure yet" mood affordance and the sensory-load
// slider (S2a, persisted in S2b): the first clears any mood word and saves
// with the mood null; the second shows words, never numbers, and its pick
// is saved with the check-in, so it never enables Save on its own.
// Mira's reflection beside the check-in (S2c): one short line in her own
// words, from the saved check-in, after the save — never blocking it,
// never shown for a crisis note, and quietly absent when it fails.
// "Discuss with Mira" on the reflection (S4) quotes her words into her
// composer in Talk; it never sends.
// The per-entry visibility choice (S2d): "Just me" or "Mira may read"
// on the check-in, the same two states as a journal page; "Just me"
// means no reflection is requested and the choice is saved with the
// check-in, so it is still there when the card opens again. Listeners
// and circles are shown as unavailable, never promised.

import 'package:dutiva_bridge/dutiva_bridge.dart';
import 'package:dutiva_design/wellness.dart';
import 'package:dutiva_l10n/wellness.dart';
import 'package:dutiva_wellness/checkin_card.dart';
import 'package:dutiva_wellness/vault.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fake_core.dart';

const phone = Size(400, 932); // a tall phone: Home's painting takes the first screen's top
const laptop = Size(1280, 800);

/// Nine in the morning, so the welcome is fixed.
DateTime morning() => DateTime(2026, 11, 10, 9);

Future<Vault> pumpCard(
  WidgetTester tester,
  FakeCore core, {
  Size size = phone,
  String lang = 'en',
  ThemeMode theme = ThemeMode.light,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final vault = Vault(core, now: morning);
  await vault.load();
  await tester.pumpWidget(
    MaterialApp(
      theme: wellnessTheme(WellnessTokens.light, Brightness.light),
      darkTheme: wellnessTheme(WellnessTokens.dark, Brightness.dark),
      themeMode: theme,
      locale: Locale(lang),
      supportedLocales: const [Locale('en'), Locale('fr')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      home: Scaffold(
        body: SingleChildScrollView(
          child: CheckinCard(vault: vault, now: morning),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return vault;
}

Future<void> tap(WidgetTester tester, Finder f) async {
  await tester.ensureVisible(f);
  await tester.pumpAndSettle();
  await tester.tap(f);
  await tester.pumpAndSettle();
}

ChoiceChip chip(WidgetTester tester, String label) =>
    tester.widget<ChoiceChip>(find.widgetWithText(ChoiceChip, label));

Finder saveButton(String label) => find.widgetWithText(FilledButton, label);

double sliderValue(WidgetTester tester) =>
    tester.widget<Slider>(find.byKey(const ValueKey('sensory-slider'))).value;

void main() {
  group('Not sure yet', () {
    testWidgets('clears a picked mood and saves with the mood null', (tester) async {
      final core = FakeCore();
      await pumpCard(tester, core);
      await tap(tester, find.text('Steady'));
      expect(chip(tester, 'Steady').selected, isTrue);

      await tap(tester, find.byKey(const ValueKey('mood-not-sure')));
      expect(chip(tester, 'Steady').selected, isFalse);
      expect(chip(tester, 'I don’t know yet').selected, isTrue);

      // The choice alone says nothing to save; a note does.
      expect(tester.widget<FilledButton>(saveButton(WellnessToday.save.en)).onPressed, isNull);
      await tester.enterText(find.byKey(const ValueKey('checkin-note')), 'A grey day.');
      await tester.pumpAndSettle();
      await tap(tester, saveButton(WellnessToday.save.en));

      expect(find.text(WellnessToday.savedAck.en), findsOneWidget);
      expect(core.checkins['2026-11-10']!.mood, isNull);
      expect(core.checkins['2026-11-10']!.note, 'A grey day.');
      // The choice stays after the save.
      expect(chip(tester, 'I don’t know yet').selected, isTrue);
    });

    testWidgets('tapping it again takes it back; a mood word clears it', (tester) async {
      final core = FakeCore();
      await pumpCard(tester, core);
      final notSure = find.byKey(const ValueKey('mood-not-sure'));
      await tap(tester, notSure);
      expect(chip(tester, 'I don’t know yet').selected, isTrue);
      await tap(tester, notSure);
      expect(chip(tester, 'I don’t know yet').selected, isFalse);

      await tap(tester, notSure);
      await tap(tester, find.text('Bright'));
      expect(chip(tester, 'I don’t know yet').selected, isFalse);
      expect(chip(tester, 'Bright').selected, isTrue);
    });

    testWidgets('it clears a mood the day already had', (tester) async {
      final core = FakeCore();
      core.checkins['2026-11-10'] = const Checkin(
        day: '2026-11-10',
        mood: 3,
        energy: 4,
        miraReads: true,
        note: 'Une marche ce matin.',
        pendingSync: false,
      );
      await pumpCard(tester, core);
      expect(chip(tester, 'Steady').selected, isTrue);
      await tap(tester, find.byKey(const ValueKey('mood-not-sure')));
      expect(chip(tester, 'Steady').selected, isFalse);
      await tap(tester, saveButton(WellnessToday.update.en));
      expect(core.checkins['2026-11-10']!.mood, isNull);
      expect(core.checkins['2026-11-10']!.energy, 4);
    });
  });

  group('the sensory-load slider', () {
    testWidgets('words, never numbers; tapping a word picks it', (tester) async {
      final core = FakeCore();
      await pumpCard(tester, core);
      for (final w in WellnessToday.sensoryWords) {
        expect(find.text(w.en), findsOneWidget);
      }
      expect(find.text('1'), findsNothing);
      // At rest in the middle, no word picked yet.
      expect(sliderValue(tester), 3.0);
      expect(tester.widget<Text>(find.text('Busy')).style!.color, WellnessTokens.light.text3);

      await tap(tester, find.text('Too much'));
      expect(sliderValue(tester), 5.0);
      // The picked word shows beside the label too.
      expect(find.text('Too much'), findsNWidgets(2));
      expect(
        tester.widget<Text>(find.text('Too much').first).style!.color,
        WellnessTokens.light.accentStrong,
      );

      await tap(tester, find.text('Quiet'));
      expect(sliderValue(tester), 1.0);
      expect(find.text('Quiet'), findsNWidgets(2));
      expect(find.text('Too much'), findsOneWidget);
    });

    testWidgets('dragging the slider picks a word', (tester) async {
      final core = FakeCore();
      await pumpCard(tester, core);
      await tester.drag(find.byKey(const ValueKey('sensory-slider')), const Offset(100, 0));
      await tester.pumpAndSettle();
      final v = sliderValue(tester);
      expect(v, greaterThan(3.0));
      expect(v, lessThanOrEqualTo(5.0));
      // Whatever it landed on is the word shown twice.
      expect(find.text(WellnessToday.sensoryWords[v.round() - 1].en), findsNWidgets(2));
    });

    testWidgets('the pick alone never enables Save, and survives a save', (tester) async {
      final core = FakeCore();
      await pumpCard(tester, core);
      await tap(tester, find.text('Gentle'));
      expect(sliderValue(tester), 2.0);
      expect(tester.widget<FilledButton>(saveButton(WellnessToday.save.en)).onPressed, isNull);

      await tap(tester, find.text('Steady'));
      await tap(tester, saveButton(WellnessToday.save.en));
      expect(find.text(WellnessToday.savedAck.en), findsOneWidget);
      expect(core.checkins['2026-11-10']!.mood, 3);
      // The pick is saved with the check-in, not only held in the card.
      expect(core.checkins['2026-11-10']!.sensoryLoad, 2);
      expect(sliderValue(tester), 2.0);
    });

    testWidgets('a saved pick fills the card when it opens', (tester) async {
      final core = FakeCore();
      core.checkins['2026-11-10'] = const Checkin(
        day: '2026-11-10',
        mood: 3,
        energy: 3,
        sensoryLoad: 4,
        miraReads: true,
        pendingSync: false,
      );
      await pumpCard(tester, core);
      expect(sliderValue(tester), 4.0);
      expect(find.text('A lot'), findsNWidgets(2));
    });
  });

  group('the check-in still saves as before', () {
    testWidgets('a heavy day is thanked gently', (tester) async {
      final core = FakeCore();
      await pumpCard(tester, core);
      await tap(tester, find.text('Struggling'));
      await tap(tester, find.text('Tired'));
      await tester.enterText(find.byKey(const ValueKey('checkin-note')), 'A long night.');
      await tap(tester, saveButton(WellnessToday.save.en));
      expect(find.text(WellnessToday.savedAckHeavy.en), findsOneWidget);
      expect((core.checkins['2026-11-10']!.mood, core.checkins['2026-11-10']!.energy), (1, 2));
    });
  });

  group('Mira’s reflection beside the check-in', () {
    testWidgets('appears after a save, in her words, from the saved check-in', (tester) async {
      final core = FakeCore();
      core.reflectionText = 'A steady day, noticed.';
      await pumpCard(tester, core);
      await tap(tester, find.text('Steady'));
      await tester.enterText(find.byKey(const ValueKey('checkin-note')), 'A walk helped.');
      await tap(tester, saveButton(WellnessToday.save.en));

      expect(find.text(WellnessToday.savedAck.en), findsOneWidget);
      expect(find.byKey(const ValueKey('checkin-reflection')), findsOneWidget);
      expect(find.text('A steady day, noticed.'), findsOneWidget);
      expect(find.text(WellnessToday.reflectionLabel.en), findsOneWidget);
      // The request carried the saved check-in, in the member's language.
      expect(core.reflectionCalls, [(3, null, null, 'A walk helped.', 'en')]);
    });

    testWidgets('dismissible, and an edit clears it until the next save', (tester) async {
      final core = FakeCore();
      core.reflectionText = 'A steady day, noticed.';
      await pumpCard(tester, core);
      await tap(tester, find.text('Steady'));
      await tap(tester, saveButton(WellnessToday.save.en));
      expect(find.byKey(const ValueKey('checkin-reflection')), findsOneWidget);

      await tap(tester, find.byTooltip(WellnessCommon.close.en));
      expect(find.byKey(const ValueKey('checkin-reflection')), findsNothing);

      // Editing after the save clears the reflection; saving again asks anew.
      await tester.enterText(find.byKey(const ValueKey('checkin-note')), 'A walk helped, twice.');
      await tester.pumpAndSettle();
      await tap(tester, saveButton(WellnessToday.update.en));
      expect(find.byKey(const ValueKey('checkin-reflection')), findsOneWidget);
      expect(core.reflectionCalls, hasLength(2));
      expect(core.reflectionCalls[1].$4, 'A walk helped, twice.');
    });

    testWidgets('a crisis-flagged note shows the support card and no reflection', (tester) async {
      final core = FakeCore();
      core.reflectionText = 'A steady day, noticed.';
      await pumpCard(tester, core);
      await tester.enterText(find.byKey(const ValueKey('checkin-note')), 'I want to kill myself.');
      await tap(tester, saveButton(WellnessToday.save.en));

      // The save stands, the support card answers, and no reflection was
      // ever requested: the words never left the device for it.
      expect(find.text(WellnessToday.savedAck.en), findsOneWidget);
      expect(find.byKey(const ValueKey('support-card')), findsOneWidget);
      expect(find.byKey(const ValueKey('checkin-reflection')), findsNothing);
      expect(core.reflectionCalls, isEmpty);
    });

    testWidgets('a failed reflection leaves the save standing and the reflection absent', (
      tester,
    ) async {
      final core = FakeCore();
      core.reflectionFailure = const Failure(kind: FailureKind.offline, code: '');
      await pumpCard(tester, core);
      await tap(tester, find.text('Steady'));
      await tap(tester, saveButton(WellnessToday.save.en));

      expect(find.text(WellnessToday.savedAck.en), findsOneWidget);
      expect(find.byKey(const ValueKey('checkin-reflection')), findsNothing);
      // Asked once, quietly: no error state anywhere.
      expect(core.reflectionCalls, hasLength(1));
      expect(find.text(WellnessToday.saveFailed.en), findsNothing);
    });

    // S4: the reflection can be talked over with Mira, from Talk's
    // conversation — her words quoted in the composer, never sent.
    for (final (size, lang, dark) in [
      (phone, 'en', false),
      (phone, 'fr', true),
      (laptop, 'en', true),
      (laptop, 'fr', false),
    ]) {
      testWidgets('the reflection can be talked over with Mira, quoted, never sent '
          '(${size == phone ? 'phone' : 'laptop'}/$lang/${dark ? 'dark' : 'light'})', (
        tester,
      ) async {
        final fr = lang == 'fr';
        final core = FakeCore();
        core.reflectionText = 'A steady day, noticed.';
        final vault = await pumpCard(
          tester,
          core,
          size: size,
          lang: lang,
          theme: dark ? ThemeMode.dark : ThemeMode.light,
        );
        await tap(tester, find.text(fr ? 'Stable' : 'Steady'));
        await tester.enterText(find.byKey(const ValueKey('checkin-note')), 'A walk helped.');
        await tap(tester, saveButton(fr ? WellnessToday.save.fr : WellnessToday.save.en));

        expect(find.byKey(const ValueKey('checkin-reflection')), findsOneWidget);
        expect(find.byKey(const ValueKey('checkin-reflection-discuss')), findsOneWidget);
        await tap(tester, find.byKey(const ValueKey('checkin-reflection-discuss')));
        // Her words, quoted in the composer: the member reads them
        // and chooses whether to send them. Nothing goes until then.
        expect(
          vault.mira.draft.text,
          fr
              ? 'On peut parler de ce que tu as remarqué ? « A steady day, noticed. »'
              : 'Can we talk about what you noticed? “A steady day, noticed.”',
        );
        expect(core.miraSendCalls, 0);
      });
    }
  });

  group('the per-entry visibility choice', () {
    testWidgets('shows both real choices, with listeners and circles unavailable', (tester) async {
      final core = FakeCore();
      await pumpCard(tester, core);
      expect(find.text(WellnessToday.visibilityLabel.en), findsOneWidget);
      expect(find.text(WellnessToday.visibilityJustMe.en), findsOneWidget);
      expect(find.text(WellnessToday.visibilityMira.en), findsOneWidget);
      // "Mira may read" is the default, as the note was disclosed
      // Mira-readable before the choice existed.
      expect(chip(tester, 'Mira may read').selected, isTrue);
      expect(chip(tester, 'Just me').selected, isFalse);
      expect(find.text(WellnessToday.miraHint.en), findsOneWidget);
      // The audiences that do not exist yet cannot be picked, and the
      // caption says so — no date promised.
      expect(chip(tester, 'My listener').onSelected, isNull);
      expect(chip(tester, 'My circle').onSelected, isNull);
      expect(find.text(WellnessToday.visibilityUnavailable.en), findsOneWidget);
    });

    testWidgets('the choice alone never enables Save', (tester) async {
      final core = FakeCore();
      await pumpCard(tester, core);
      await tap(tester, find.text('Just me'));
      expect(chip(tester, 'Just me').selected, isTrue);
      expect(tester.widget<FilledButton>(saveButton(WellnessToday.save.en)).onPressed, isNull);
    });

    testWidgets('"Just me" saves with the check-in and asks for no reflection', (tester) async {
      final core = FakeCore();
      core.reflectionText = 'A steady day, noticed.';
      await pumpCard(tester, core);
      await tap(tester, find.text('Steady'));
      await tap(tester, find.text('Just me'));
      expect(find.text(WellnessToday.visibilityJustMeNote.en), findsOneWidget);
      expect(find.text(WellnessToday.miraHint.en), findsNothing);
      await tester.enterText(find.byKey(const ValueKey('checkin-note')), 'A walk helped.');
      await tester.pumpAndSettle();
      await tap(tester, saveButton(WellnessToday.save.en));

      expect(find.text(WellnessToday.savedAck.en), findsOneWidget);
      // The choice is saved with the check-in, not only held in the card.
      expect(core.checkins['2026-11-10']!.miraReads, isFalse);
      // And the note was never sent to Mira for a reflection: requesting
      // it would violate the choice just made.
      expect(find.byKey(const ValueKey('checkin-reflection')), findsNothing);
      expect(core.reflectionCalls, isEmpty);
      // The choice stays after the save.
      expect(chip(tester, 'Just me').selected, isTrue);
    });

    testWidgets('"Mira may read" keeps the reflection path', (tester) async {
      final core = FakeCore();
      core.reflectionText = 'A steady day, noticed.';
      await pumpCard(tester, core);
      await tap(tester, find.text('Steady'));
      await tester.enterText(find.byKey(const ValueKey('checkin-note')), 'A walk helped.');
      await tester.pumpAndSettle();
      await tap(tester, saveButton(WellnessToday.save.en));

      expect(find.byKey(const ValueKey('checkin-reflection')), findsOneWidget);
      expect(core.reflectionCalls, [(3, null, null, 'A walk helped.', 'en')]);
      expect(core.checkins['2026-11-10']!.miraReads, isTrue);
    });

    testWidgets('a saved "Just me" fills the card when it opens', (tester) async {
      final core = FakeCore();
      core.checkins['2026-11-10'] = const Checkin(
        day: '2026-11-10',
        mood: 3,
        energy: 3,
        miraReads: false,
        note: 'Mine only.',
        pendingSync: false,
      );
      await pumpCard(tester, core);
      expect(chip(tester, 'Just me').selected, isTrue);
      expect(chip(tester, 'Mira may read').selected, isFalse);
      expect(find.text(WellnessToday.visibilityJustMeNote.en), findsOneWidget);
    });

    testWidgets('changing the choice back re-enables the reflection', (tester) async {
      final core = FakeCore();
      core.reflectionText = 'A steady day, noticed.';
      await pumpCard(tester, core);
      await tap(tester, find.text('Steady'));
      await tap(tester, find.text('Just me'));
      await tap(tester, saveButton(WellnessToday.save.en));
      expect(core.reflectionCalls, isEmpty);

      // The member changes their mind: the same check-in, now readable.
      await tap(tester, find.text('Mira may read'));
      await tap(tester, saveButton(WellnessToday.update.en));
      expect(core.checkins['2026-11-10']!.miraReads, isTrue);
      expect(find.byKey(const ValueKey('checkin-reflection')), findsOneWidget);
      expect(core.reflectionCalls, hasLength(1));
    });
  });

  // Every scenario at phone and laptop, English and French, light and
  // dark.
  const matrix = [
    (phone, 'en', false),
    (phone, 'en', true),
    (phone, 'fr', false),
    (phone, 'fr', true),
    (laptop, 'en', false),
    (laptop, 'en', true),
    (laptop, 'fr', false),
    (laptop, 'fr', true),
  ];
  String tag(Size size, String lang, bool dark) =>
      '${size == phone ? 'phone' : 'laptop'}/$lang/${dark ? 'dark' : 'light'}';

  for (final (size, lang, dark) in matrix) {
    testWidgets('both new affordances, in the member’s language (${tag(size, lang, dark)})', (
      tester,
    ) async {
      final fr = lang == 'fr';
      final core = FakeCore();
      await pumpCard(
        tester,
        core,
        size: size,
        lang: lang,
        theme: dark ? ThemeMode.dark : ThemeMode.light,
      );
      final tokens = dark ? WellnessTokens.dark : WellnessTokens.light;
      final notSure = fr ? WellnessToday.moodNotSure.fr : WellnessToday.moodNotSure.en;
      final justMe = fr ? WellnessToday.visibilityJustMe.fr : WellnessToday.visibilityJustMe.en;
      final mira = fr ? WellnessToday.visibilityMira.fr : WellnessToday.visibilityMira.en;
      final listener = fr
          ? WellnessToday.visibilityListener.fr
          : WellnessToday.visibilityListener.en;
      final circle = fr ? WellnessToday.visibilityCircle.fr : WellnessToday.visibilityCircle.en;
      final unavailable = fr
          ? WellnessToday.visibilityUnavailable.fr
          : WellnessToday.visibilityUnavailable.en;
      final save = fr ? WellnessToday.save.fr : WellnessToday.save.en;
      final ack = fr ? WellnessToday.savedAck.fr : WellnessToday.savedAck.en;

      for (final w in WellnessToday.sensoryWords) {
        expect(find.text(fr ? w.fr : w.en), findsOneWidget);
      }
      // The visibility choice, in the member's language: both real
      // choices, and the unavailable audiences disabled with the caption.
      expect(
        find.text(fr ? WellnessToday.visibilityLabel.fr : WellnessToday.visibilityLabel.en),
        findsOneWidget,
      );
      expect(chip(tester, mira).selected, isTrue);
      expect(chip(tester, justMe).selected, isFalse);
      expect(chip(tester, listener).onSelected, isNull);
      expect(chip(tester, circle).onSelected, isNull);
      expect(find.text(unavailable), findsOneWidget);

      await tap(tester, find.text(fr ? 'Stable' : 'Steady'));
      await tap(tester, find.byKey(const ValueKey('mood-not-sure')));
      expect(chip(tester, notSure).selected, isTrue);

      await tap(tester, find.text(fr ? 'Trop' : 'Too much'));
      expect(sliderValue(tester), 5.0);
      expect(
        tester.widget<Text>(find.text(fr ? 'Trop' : 'Too much').first).style!.color,
        tokens.accentStrong,
      );

      await tester.enterText(find.byKey(const ValueKey('checkin-note')), 'Une journée grise.');
      await tester.pumpAndSettle();
      // "Just me" for this check-in: the choice is saved with it, and
      // no reflection is requested for it.
      await tap(tester, find.text(justMe));
      expect(chip(tester, justMe).selected, isTrue);
      await tap(tester, saveButton(save));
      expect(find.text(ack), findsOneWidget);
      expect(core.checkins['2026-11-10']!.mood, isNull);
      expect(core.checkins['2026-11-10']!.miraReads, isFalse);
      expect(core.reflectionCalls, isEmpty);
      expect(chip(tester, notSure).selected, isTrue);
      expect(chip(tester, justMe).selected, isTrue);
      expect(sliderValue(tester), 5.0);
    });
  }

  for (final (size, lang, dark) in matrix) {
    testWidgets('the reflection, in the member’s language (${tag(size, lang, dark)})', (
      tester,
    ) async {
      final fr = lang == 'fr';
      final core = FakeCore();
      core.reflectionText = fr ? 'Une journée stable, remarquée.' : 'A steady day, noticed.';
      await pumpCard(
        tester,
        core,
        size: size,
        lang: lang,
        theme: dark ? ThemeMode.dark : ThemeMode.light,
      );
      await tap(tester, find.text(fr ? 'Stable' : 'Steady'));
      await tester.enterText(find.byKey(const ValueKey('checkin-note')), 'Une marche a aidé.');
      await tester.pumpAndSettle();
      await tap(tester, saveButton(fr ? WellnessToday.save.fr : WellnessToday.save.en));
      expect(find.text(fr ? WellnessToday.savedAck.fr : WellnessToday.savedAck.en), findsOneWidget);
      expect(find.byKey(const ValueKey('checkin-reflection')), findsOneWidget);
      expect(
        find.text(fr ? 'Une journée stable, remarquée.' : 'A steady day, noticed.'),
        findsOneWidget,
      );
      expect(
        find.text(fr ? WellnessToday.reflectionLabel.fr : WellnessToday.reflectionLabel.en),
        findsOneWidget,
      );
      expect(core.reflectionCalls.single.$5, lang);
    });
  }
}
