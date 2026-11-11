import 'package:dutiva_bridge/dutiva_bridge.dart';
import 'package:dutiva_l10n/wellness.dart';
import 'package:dutiva_design/wellness.dart';
import 'package:dutiva_wellness/main.dart';
import 'package:dutiva_wellness/settings.dart';
import 'package:dutiva_wellness/strings.dart';
import 'package:dutiva_wellness/vault.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fake_core.dart';

const phone = Size(400, 860);
const laptop = Size(1280, 800);

/// Nine in the morning, so the welcome is fixed.
DateTime morning() => DateTime(2026, 11, 10, 9);

/// Pumps the whole app over [core] at [size].
Future<(Vault, Prefs)> pumpApp(
  WidgetTester tester, {
  FakeCore? core,
  Size size = phone,
  ThemeMode theme = ThemeMode.light,
  String? language = 'en',
  bool preview = false,
  DateTime Function() now = morning,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final prefs = Prefs(themeMode: theme, language: language, write: (_, _) async {});
  final vault = Vault(core ?? FakeCore(), preview: preview, now: now);
  await vault.load();
  await tester.pumpWidget(WellnessApp(boot: Future.value(vault), prefs: prefs, now: now));
  await tester.pumpAndSettle();
  return (vault, prefs);
}

/// Scrolls Today's list until [finder] is built and on screen: the
/// check-in comes first, so what follows starts below the fold on a phone.
Future<void> scrollTo(WidgetTester tester, Finder finder) async {
  if (finder.hitTestable().evaluate().isNotEmpty) return;
  await tester.scrollUntilVisible(finder, 200, scrollable: find.byType(Scrollable).first);
  await tester.pumpAndSettle();
}

Future<void> openMemories(WidgetTester tester) async {
  final card = find.text(WellnessMemoryText.whatMiraRemembers.en);
  await scrollTo(tester, card);
  await tester.tap(card.first);
  await tester.pumpAndSettle();
}

void main() {
  group('sign-in', () {
    testWidgets('invite-only, in the web’s words, with problems in clay', (tester) async {
      final core = FakeCore()..email = null;
      await pumpApp(tester, core: core);
      expect(find.text(WellnessCommon.signInTitle.en), findsOneWidget);
      expect(find.text(WellnessCommon.disclaimer.en), findsOneWidget);

      await tester.enterText(find.byType(TextField), 'not an email');
      await tester.tap(find.text(WellnessCommon.sendCode.en));
      await tester.pumpAndSettle();
      final problem = tester.widget<Text>(find.text(WellnessCommon.invalidEmail.en));
      expect(problem.style!.color, WellnessTokens.light.clay);

      await tester.enterText(find.byType(TextField), 'stranger@example.ca');
      await tester.tap(find.text(WellnessCommon.sendCode.en));
      await tester.pumpAndSettle();
      expect(find.text(WellnessCommon.inviteBody.en), findsOneWidget);

      await tester.enterText(find.byType(TextField), 'm@example.ca');
      await tester.tap(find.text(WellnessCommon.sendCode.en));
      await tester.pumpAndSettle();
      expect(find.text('${WellnessCommon.codeSentTo.en} m@example.ca'), findsOneWidget);

      await tester.enterText(find.byType(TextField), '000000');
      await tester.tap(find.text(WellnessCommon.verify.en));
      await tester.pumpAndSettle();
      expect(find.text(WellnessCommon.codeFailed.en), findsOneWidget);

      await tester.enterText(find.byType(TextField), FakeCore.goodCode);
      await tester.tap(find.text(WellnessCommon.verify.en));
      await tester.pumpAndSettle();
      expect(find.text(WellnessCommon.morning.en), findsOneWidget);
      expect(core.syncs, greaterThan(0));
    });
  });

  group('today', () {
    testWidgets('meets the member where the day is, and asks for nothing', (tester) async {
      await pumpApp(tester);
      expect(find.text(WellnessCommon.morning.en), findsOneWidget);
      expect(find.text(WellnessCommon.todaySubtitle.en), findsOneWidget);
      // A draft and a review question wait: said softly, never as a score.
      await scrollTo(tester, find.text('2 waiting for you'));
      expect(find.text('2 waiting for you'), findsOneWidget);
      await scrollTo(tester, find.text(WellnessCommon.disclaimer.en));
      expect(find.text(WellnessCommon.disclaimer.en), findsOneWidget);
    });

    testWidgets('in French, at night, in the dark theme', (tester) async {
      await pumpApp(
        tester,
        language: 'fr',
        theme: ThemeMode.dark,
        now: () => DateTime(2026, 11, 10, 23),
      );
      final context = tester.element(find.text(WellnessCommon.night.fr));
      expect(Theme.of(context).brightness, Brightness.dark);
      expect(WellnessTokens.of(context), WellnessTokens.dark);
      expect(find.text(WellnessCommon.today.fr), findsOneWidget);
      await scrollTo(tester, find.text(WellnessCommon.disclaimer.fr));
      expect(find.text(WellnessCommon.disclaimer.fr), findsOneWidget);
    });

    testWidgets('a failed sync is a chip, and clears on the next good one', (tester) async {
      final core = FakeCore()..syncFailure = const Failure(kind: FailureKind.offline, code: '');
      final (vault, _) = await pumpApp(tester, core: core);
      await vault.sync();
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('sync-chip')), findsOneWidget);
      expect(find.text(S.errOffline.en), findsOneWidget);
      core.syncFailure = null;
      await vault.sync();
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('sync-chip')), findsNothing);
    });

    testWidgets('the preview says so and never syncs', (tester) async {
      final core = FakeCore()..email = null;
      await pumpApp(tester, core: core, preview: true);
      expect(find.text(S.preview.en), findsOneWidget);
      expect(core.syncs, 0);
      await tester.tap(find.text(WellnessCommon.you.en));
      await tester.pumpAndSettle();
      expect(find.text(WellnessCommon.signOut.en), findsNothing);
    });
  });

  group('the check-in', () {
    Future<void> tap(WidgetTester tester, Finder f) async {
      await tester.ensureVisible(f);
      await tester.pumpAndSettle();
      await tester.tap(f);
      await tester.pumpAndSettle();
    }

    Finder saveButton(String label) => find.widgetWithText(FilledButton, label);

    testWidgets('words, not numbers; Save waits for something said', (tester) async {
      final core = FakeCore();
      final (vault, _) = await pumpApp(tester, core: core);
      expect(find.text(WellnessToday.title.en), findsOneWidget);
      for (final w in [...WellnessToday.moodWords, ...WellnessToday.energyWords]) {
        expect(find.text(w.en), findsOneWidget);
      }
      expect(find.text('3'), findsNothing);
      // The web's daily prompt for 10 November 2026.
      final prompt = dailyIndex(7, morning());
      expect(find.text(WellnessToday.prompts[prompt].en), findsOneWidget);
      expect(find.text(WellnessToday.miraHint.en), findsOneWidget);
      expect(tester.widget<FilledButton>(saveButton(WellnessToday.save.en)).onPressed, isNull);

      // Picking a word, then picking it again, clears it.
      await tap(tester, find.text('Okay'));
      expect(tester.widget<FilledButton>(saveButton(WellnessToday.save.en)).onPressed, isNotNull);
      await tap(tester, find.text('Okay'));
      expect(tester.widget<FilledButton>(saveButton(WellnessToday.save.en)).onPressed, isNull);

      // Another question moves to the next prompt.
      await tap(tester, find.byTooltip(WellnessToday.anotherQuestion.en));
      expect(find.text(WellnessToday.prompts[(prompt + 1) % 7].en), findsOneWidget);
      expect(vault.today, isNull);
    });

    testWidgets('a heavy day is thanked gently, and the day can be updated', (tester) async {
      final core = FakeCore();
      final (vault, _) = await pumpApp(tester, core: core);
      final syncs = core.syncs;
      await tap(tester, find.text('Heavy'));
      await tap(tester, find.text('Tired'));
      await tester.enterText(find.byKey(const ValueKey('checkin-note')), '  A long night.  ');
      await tap(tester, saveButton(WellnessToday.save.en));

      expect(find.text(WellnessToday.savedAckHeavy.en), findsOneWidget);
      final saved = core.checkins['2026-11-10']!;
      expect((saved.mood, saved.energy, saved.note), (1, 2, 'A long night.'));
      expect(vault.today?.mood, 1);
      expect(core.syncs, greaterThan(syncs));

      // Saved once, the button updates the day; an edit takes the thanks away.
      expect(saveButton(WellnessToday.update.en), findsOneWidget);
      await tap(tester, find.text('Bright'));
      expect(find.byKey(const ValueKey('checkin-ack')), findsNothing);
      await tap(tester, saveButton(WellnessToday.update.en));
      expect(find.text(WellnessToday.savedAckBright.en), findsOneWidget);
      expect(core.checkins['2026-11-10']!.mood, 5);
    });

    testWidgets('today’s check-in comes back filled in, in French and dark', (tester) async {
      final core = FakeCore();
      core.checkins['2026-11-10'] = const Checkin(
        day: '2026-11-10',
        mood: 3,
        energy: 4,
        note: 'Une marche ce matin.',
        pendingSync: false,
      );
      await pumpApp(tester, core: core, language: 'fr', theme: ThemeMode.dark);
      expect(find.text(WellnessToday.title.fr), findsOneWidget);
      expect(find.text('Une marche ce matin.'), findsOneWidget);
      expect(saveButton(WellnessToday.update.fr), findsOneWidget);
      final chosen = tester.widget<ChoiceChip>(find.widgetWithText(ChoiceChip, 'Correcte'));
      expect(chosen.selected, isTrue);
      await tap(tester, saveButton(WellnessToday.update.fr));
      expect(find.text(WellnessToday.savedAck.fr), findsOneWidget);
    });

    testWidgets('a failed save says so and keeps the words', (tester) async {
      final core = FakeCore()
        ..saveFailure = const Failure(kind: FailureKind.store, code: 'disk_full');
      await pumpApp(tester, core: core, size: laptop);
      await tester.enterText(find.byKey(const ValueKey('checkin-note')), 'Still here.');
      await tester.pumpAndSettle();
      await tap(tester, saveButton(WellnessToday.save.en));
      expect(find.text(WellnessToday.saveFailed.en), findsOneWidget);
      expect(find.text('Still here.'), findsOneWidget);
      expect(core.checkins, isEmpty);
    });
  });

  group('what Mira knows', () {
    testWidgets('lists what waits, what is kept, who said it and where it lives', (tester) async {
      await pumpApp(tester);
      await openMemories(tester);
      expect(find.text(WellnessMemoryText.whatMiraKnows.en), findsOneWidget);
      expect(find.text(WellnessMemoryText.stillTrue.en.toUpperCase()), findsOneWidget);
      expect(find.text(S.miraSuggested.en.toUpperCase()), findsOneWidget);
      expect(find.text('Evenings with friends leave you rested.'), findsOneWidget);
      expect(find.text(WellnessMemoryText.sourceMember.en), findsOneWidget);
      expect(find.text(WellnessMemoryText.sourceMira.en), findsOneWidget);
      expect(
        find.text('${WellnessMemoryText.sourceMember.en} · ${WellnessMemoryText.onThisDevice.en}'),
        findsOneWidget,
      );
    });

    testWidgets('keeping a proposal, saying no, and "not anymore"', (tester) async {
      final core = FakeCore();
      await pumpApp(tester, core: core);
      await openMemories(tester);

      await tester.tap(find.text(WellnessMemoryText.proposeRemember.en));
      await tester.pumpAndSettle();
      expect(core.memoryList.firstWhere((m) => m.id == 'd1').confirmed, isTrue);
      expect(find.text(S.miraSuggested.en.toUpperCase()), findsNothing);

      await tester.tap(find.text(S.notAnymore.en));
      await tester.pumpAndSettle();
      expect(core.memoryList.where((m) => m.id == 'r1'), isEmpty);
      expect(find.text(WellnessMemoryText.stillTrue.en.toUpperCase()), findsNothing);
    });

    testWidgets('forgetting removes it for good', (tester) async {
      final core = FakeCore();
      await pumpApp(tester, core: core);
      await openMemories(tester);
      final forget = find.text(WellnessMemoryText.forget.en).first;
      await tester.ensureVisible(forget);
      await tester.pumpAndSettle();
      await tester.tap(forget);
      await tester.pumpAndSettle();
      expect(core.memoryList.where((m) => m.id == 'm1'), isEmpty);
      expect(find.text(S.forgotten.en), findsOneWidget);
    });

    testWidgets('teaching Mira: on this device only means she never reads it', (tester) async {
      final core = FakeCore();
      await pumpApp(tester, core: core);
      await openMemories(tester);
      await tester.tap(find.text(WellnessMemoryText.teach.en));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'Tea after lunch, not coffee.');
      await tester.tap(find.text(WellnessMemoryText.teachDeviceOnly.en));
      await tester.pumpAndSettle();
      final mayRead = tester.widget<SwitchListTile>(
        find.widgetWithText(SwitchListTile, S.miraMayRead.en),
      );
      expect(mayRead.onChanged, isNull, reason: 'a device-only memory never reaches Mira');
      await tester.tap(find.text(WellnessCommon.save.en));
      await tester.pumpAndSettle();
      final added = core.memoryList.first;
      expect(
        (added.text, added.deviceOnly, added.assistantMayRead),
        ('Tea after lunch, not coffee.', true, false),
      );
    });

    testWidgets('a typed memory is readable by default', (tester) async {
      final core = FakeCore();
      await pumpApp(tester, core: core);
      await openMemories(tester);
      await tester.tap(find.text(WellnessMemoryText.teach.en));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'Walks help.');
      await tester.tap(find.text(WellnessCommon.save.en));
      await tester.pumpAndSettle();
      expect(core.memoryList.first.assistantMayRead, isTrue);
    });
  });

  group('you', () {
    testWidgets('signing out asks first, then forgets the device copy', (tester) async {
      final core = FakeCore();
      await pumpApp(tester, core: core);
      await tester.tap(find.text(WellnessCommon.you.en));
      await tester.pumpAndSettle();
      expect(find.text('Signed in as m@example.ca'), findsOneWidget);
      await tester.scrollUntilVisible(find.text(WellnessCommon.signOut.en), 200);
      await tester.tap(find.text(WellnessCommon.signOut.en));
      await tester.pumpAndSettle();
      expect(find.text(S.signOutBody.en), findsOneWidget);
      await tester.tap(find.text(WellnessCommon.signOut.en).last);
      await tester.pumpAndSettle();
      expect(core.email, isNull);
      expect(find.text(WellnessCommon.signInTitle.en), findsOneWidget);
    });

    testWidgets('theme and language apply at once', (tester) async {
      final (_, prefs) = await pumpApp(tester);
      await tester.tap(find.text(WellnessCommon.you.en));
      await tester.pumpAndSettle();
      await tester.tap(find.text(WellnessCommon.themeDark.en));
      await tester.pumpAndSettle();
      expect(prefs.themeMode, ThemeMode.dark);
      await tester.tap(find.text(S.french.en));
      await tester.pumpAndSettle();
      expect(find.text(WellnessCommon.you.fr), findsWidgets);
    });
  });

  testWidgets('a wide window gets a rail, not a bottom bar', (tester) async {
    await pumpApp(tester, size: laptop);
    expect(find.byType(NavigationRail), findsOneWidget);
    expect(find.byType(NavigationBar), findsNothing);
  });

  testWidgets('back pops within the tab first', (tester) async {
    await pumpApp(tester);
    await openMemories(tester);
    expect(find.text(WellnessMemoryText.whatMiraKnows.en), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    // Back on Today, where the member left it (scrolled to the card).
    expect(find.text(WellnessMemoryText.whatMiraKnows.en), findsNothing);
    expect(find.text(WellnessMemoryText.whatMiraRemembers.en), findsOneWidget);
  });
}
