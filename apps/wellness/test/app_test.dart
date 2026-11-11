import 'package:dutiva_bridge/dutiva_bridge.dart';
import 'package:dutiva_l10n/wellness.dart';
import 'package:dutiva_design/wellness.dart';
import 'package:dutiva_wellness/guide_screen.dart';
import 'package:dutiva_wellness/hard_day_screen.dart';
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

  group('Mira', () {
    Future<void> openMira(WidgetTester tester, {bool french = false}) async {
      await tester.tap(find.text(french ? WellnessCommon.mira.fr : WellnessCommon.mira.en).last);
      await tester.pumpAndSettle();
    }

    Finder composer() => find.byKey(const ValueKey('mira-composer'));
    String draft(WidgetTester tester) => tester.widget<TextField>(composer()).controller!.text;

    testWidgets('an empty conversation offers starters; the 9-8-8 notice is always there', (
      tester,
    ) async {
      await pumpApp(tester);
      await openMira(tester);
      expect(find.text(WellnessMira.presence.en), findsOneWidget);
      expect(find.text(WellnessMira.empty.en), findsOneWidget);
      expect(find.text(WellnessCommon.miraDisclaimer.en), findsOneWidget);
      // A starter fills the composer; it never sends by itself.
      await tester.tap(find.text(WellnessMira.seedLog.en));
      await tester.pumpAndSettle();
      expect(draft(tester), WellnessMira.seedLog.en);
    });

    testWidgets('a reply streams in, and a memory she proposes waits for the member', (
      tester,
    ) async {
      final core = FakeCore();
      await pumpApp(tester, core: core);
      await openMira(tester);
      await tester.enterText(composer(), 'Rough morning.');
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip(WellnessMira.send.en));
      await tester.pumpAndSettle();
      expect(find.text('Rough morning.'), findsOneWidget);
      expect(find.text('Noted. Walks help you.'), findsOneWidget);
      expect(find.text(WellnessMemoryText.proposeRemember.en), findsOneWidget);
      expect(core.keptMira, isEmpty);

      await tester.tap(find.text(WellnessMemoryText.yesThisDevice.en));
      await tester.pumpAndSettle();
      expect(core.keptMira, {'r0': true});
      expect(find.text(WellnessMemoryText.keptOnDevice.en), findsOneWidget);
      expect(find.text(WellnessMemoryText.yes.en), findsNothing);
    });

    testWidgets('a failed reply says so in her words and gives the words back', (tester) async {
      final core = FakeCore()
        ..miraFailure = const Failure(kind: FailureKind.rejected, code: 'rate_limited');
      await pumpApp(tester, core: core, language: 'fr', theme: ThemeMode.dark);
      await openMira(tester, french: true);
      await tester.enterText(composer(), 'Bonjour');
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip(WellnessMira.send.fr));
      await tester.pumpAndSettle();
      expect(find.text(WellnessMira.errorRateLimited.fr), findsOneWidget);
      expect(draft(tester), 'Bonjour');
      expect(core.miraLog, isEmpty);
    });

    testWidgets('Tell Mira instead opens her with the day starting line', (tester) async {
      await pumpApp(tester);
      final tell = find.text(WellnessMira.tellInstead.en);
      await tester.ensureVisible(tell);
      await tester.pumpAndSettle();
      await tester.tap(tell);
      await tester.pumpAndSettle();
      expect(find.text(WellnessMira.presence.en), findsOneWidget);
      expect(draft(tester), WellnessMira.tellSeed.en);
    });

    testWidgets('the preview has no Mira to reach', (tester) async {
      await pumpApp(tester, core: FakeCore()..email = null, preview: true);
      await openMira(tester);
      expect(find.text(WellnessMira.error.en), findsOneWidget);
      expect(find.text(WellnessMira.tellInstead.en), findsNothing);
    });
  });

  group('the field guide', () {
    /// The pushed screen's own list (a text field has a scrollable too).
    Finder pageScroll() => find
        .descendant(
          of: find.byWidgetPredicate((w) => w is GuideScreen || w is HardDayScreen),
          matching: find.byType(Scrollable),
        )
        .first;

    Future<void> openGuide(WidgetTester tester) async {
      await tester.tap(find.text(WellnessCommon.you.en).last);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('you-guide')));
      await tester.pumpAndSettle();
    }

    Future<void> tapIn(WidgetTester tester, Finder f) async {
      if (f.evaluate().isEmpty) {
        await tester.scrollUntilVisible(f, 300, scrollable: pageScroll());
      }
      await tester.ensureVisible(f);
      await tester.pumpAndSettle();
      await tester.tap(f);
      await tester.pumpAndSettle();
    }

    testWidgets('nine sections, nothing to complete; a line goes where it was written', (
      tester,
    ) async {
      final core = FakeCore();
      await pumpApp(tester, core: core);
      await openGuide(tester);
      expect(find.textContaining(WellnessGuide.emptyCount.en), findsOneWidget);
      expect(find.text(WellnessGuide.sectionTitles['s1']!.en), findsOneWidget);
      // The hard-day card is never shared.
      await tester.scrollUntilVisible(
        find.text(WellnessGuide.hardDayUnshared.en),
        300,
        scrollable: pageScroll(),
      );
      expect(find.text(WellnessGuide.hardDayUnshared.en), findsOneWidget);
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('guide-add-s1')),
        -300,
        scrollable: pageScroll(),
      );

      // A starter fills the field; it does not save.
      await tapIn(tester, find.text('I think best out loud.'));
      expect(core.guideLines, isEmpty);
      await tapIn(
        tester,
        find.descendant(
          of: find.byKey(const ValueKey('guide-s1')),
          matching: find.widgetWithText(FilledButton, WellnessGuide.add.en),
        ),
      );
      expect(core.guideLines.single.body, 'I think best out loud.');
      expect(core.guideLines.single.kind, 'note');
      await tester.scrollUntilVisible(
        find.textContaining(WellnessGuide.countOne.en),
        -300,
        scrollable: pageScroll(),
      );
      expect(find.textContaining(WellnessGuide.countOne.en), findsOneWidget);

      // Letting Mira read the section.
      await tapIn(
        tester,
        find.descendant(of: find.byKey(const ValueKey('guide-s1')), matching: find.byType(Switch)),
      );
      expect(core.guideShared, {'s1'});
      expect(find.text(WellnessGuide.shared.en), findsOneWidget);
    });

    testWidgets('a line asks Still true?, and removing it asks first', (tester) async {
      final core = FakeCore()
        ..guideLines.add(FakeCore.line('g1', 's2', 'reason', 'Time outside.', due: true));
      await pumpApp(tester, core: core);
      await openGuide(tester);
      final line = find.byKey(const ValueKey('guide-line-g1'));
      await tester.scrollUntilVisible(line, 300, scrollable: pageScroll());
      expect(
        find.descendant(of: line, matching: find.text(WellnessGuide.stillTrue.en)),
        findsOneWidget,
      );
      await tapIn(
        tester,
        find.descendant(of: line, matching: find.text(WellnessGuide.stillTrueYes.en)),
      );
      expect(core.guideLines.single.stillTrueDue, isFalse);

      await tapIn(tester, find.descendant(of: line, matching: find.text(WellnessGuide.remove.en)));
      expect(core.guideLines, hasLength(1)); // asked first
      await tester.tap(find.widgetWithText(FilledButton, WellnessGuide.remove.en));
      await tester.pumpAndSettle();
      expect(core.guideLines, isEmpty);
    });

    testWidgets('with day modes written, Today asks what kind of day it is', (tester) async {
      final core = FakeCore()
        ..guideLines.addAll([
          FakeCore.line('g1', 's4', 'move', 'Eat something, step outside once.', mode: 'low'),
          FakeCore.line('g2', 's4', 'move', 'The big task.', mode: 'full'),
        ]);
      await pumpApp(tester, core: core);
      expect(find.text(WellnessGuide.modeQuestion.en), findsOneWidget);
      await tapIn(tester, find.widgetWithText(ChoiceChip, WellnessGuide.modes['low']!.en));
      expect(core.checkins['2026-11-10']!.dayMode, 'low');
      // Only the member's notes for the mode they picked.
      expect(find.text('Eat something, step outside once.'), findsOneWidget);
      expect(find.text('The big task.'), findsNothing);
      // Picking it again clears it.
      await tapIn(tester, find.widgetWithText(ChoiceChip, WellnessGuide.modes['low']!.en));
      expect(core.checkins['2026-11-10']!.dayMode, isNull);
    });

    testWidgets('no day modes, no question', (tester) async {
      await pumpApp(tester);
      expect(find.text(WellnessGuide.modeQuestion.en), findsNothing);
      expect(find.byKey(const ValueKey('hard-day-link')), findsNothing);
    });

    testWidgets('the hard-day card gathers the member’s words, with 9-8-8 fixed', (tester) async {
      final core = FakeCore()
        ..guideLines.addAll([
          FakeCore.line('g1', 's6', 'letter', 'Dear me, this passes.'),
          FakeCore.line('g2', 's6', 'move', 'A blanket and soup.'),
          FakeCore.line('g3', 's7', 'note', 'Sam, for a walk.'),
        ]);
      await pumpApp(tester, core: core, language: 'fr', theme: ThemeMode.dark);
      final link = find.byKey(const ValueKey('hard-day-link'));
      await scrollTo(tester, link);
      await tester.tap(link);
      await tester.pumpAndSettle();
      expect(find.text(WellnessGuide.hardDayTitle.fr), findsOneWidget);
      expect(find.text('Dear me, this passes.'), findsOneWidget);
      expect(find.text('A blanket and soup.'), findsOneWidget);
      expect(find.text('Sam, for a walk.'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('hard-day-care')),
        200,
        scrollable: pageScroll(),
      );
      expect(find.text(WellnessGuide.footerCare.fr), findsOneWidget);
      expect(find.text(WellnessCommon.disclaimer.fr), findsOneWidget);
    });

    testWidgets('a line Mira proposes is added in the member’s words', (tester) async {
      final core = FakeCore()
        ..miraProposals = const [
          MiraProposal(
            index: 0,
            kind: 'guide_line',
            content: 'Mornings are slow',
            guideSection: 's1',
            guideKind: 'note',
            status: 'pending',
          ),
        ];
      await pumpApp(tester, core: core);
      await tester.tap(find.text(WellnessCommon.mira.en).last);
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const ValueKey('mira-composer')), 'Mornings');
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip(WellnessMira.send.en));
      await tester.pumpAndSettle();
      expect(find.text(WellnessGuide.proposalTitle.en), findsOneWidget);
      await tester.enterText(
        find.byKey(const ValueKey('guide-proposal-r0-0')),
        'Mornings are slow, and that is fine.',
      );
      await tester.tap(find.text(WellnessGuide.proposalAdd.en));
      await tester.pumpAndSettle();
      final added = core.guideLines.single;
      expect(
        (added.section, added.source, added.body),
        ('s1', 'mira_proposed', 'Mornings are slow, and that is fine.'),
      );
      expect(find.text(WellnessGuide.proposalAdded.en), findsOneWidget);
    });
  });

  group('arriving, pauses, practices and paths', () {
    Future<void> tapIn(WidgetTester tester, Finder f) async {
      await scrollTo(tester, f);
      await tester.tap(f);
      await tester.pumpAndSettle();
    }

    testWidgets('Mira greets the member, or Today says she is here', (tester) async {
      await pumpApp(tester);
      expect(find.text(WellnessArrival.fallback.en), findsOneWidget);
    });

    testWidgets('her greeting, when she has one', (tester) async {
      final core = FakeCore()..greetingText = 'Good to see you. Yesterday you wrote about a walk.';
      final (vault, _) = await pumpApp(tester, core: core);
      expect(vault.greeting, core.greetingText);
      expect(find.text(core.greetingText!), findsOneWidget);
      expect(find.text(WellnessArrival.fallback.en), findsNothing);
    });

    testWidgets('a pause: breathe counts six slow breaths; ground walks five senses', (
      tester,
    ) async {
      await pumpApp(tester);
      await tapIn(tester, find.text(WellnessArrival.takePause.en));
      expect(find.byKey(const ValueKey('pause-safety')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('pause-breathe')));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text(WellnessPause.breatheIn.en), findsOneWidget);
      expect(find.text('Breath 1 of 6'), findsOneWidget);
      await tester.tap(find.byTooltip(WellnessPause.back.en));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('pause-ground')));
      await tester.pumpAndSettle();
      for (var i = 0; i < 5; i++) {
        await tester.tap(find.text(WellnessPause.next.en));
        await tester.pumpAndSettle();
      }
      expect(find.text(WellnessPause.done['ground']!.en), findsOneWidget);
      await tester.tap(find.text(WellnessPause.finish.en));
      await tester.pumpAndSettle();
      expect(find.text(WellnessPause.title.en), findsNothing);
    });

    testWidgets('after a heavy day the thanks offers a slow minute', (tester) async {
      await pumpApp(tester);
      await tapIn(tester, find.text('Heavy'));
      await tapIn(tester, find.widgetWithText(FilledButton, WellnessToday.save.en));
      await tapIn(tester, find.byKey(const ValueKey('slow-minute')));
      expect(find.text(WellnessPause.titles['breathe']!.en), findsOneWidget);
    });

    testWidgets('a guided practice: steps, notes where they help, an optional line', (
      tester,
    ) async {
      final core = FakeCore();
      await pumpApp(tester, core: core);
      await tester.tap(find.text(WellnessCommon.mira.en).last);
      await tester.pumpAndSettle();
      await tester.tap(find.text(WellnessExercise.practices.en));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('exercise-wind-down')));
      await tester.pumpAndSettle();
      expect(find.text('Dim the lights.'), findsOneWidget);
      expect(find.byKey(const ValueKey('exercise-note-0')), findsNothing);
      await tester.tap(find.text(WellnessExercise.next.en));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const ValueKey('exercise-note-1')), 'Tea.');
      await tester.tap(find.text(WellnessExercise.last.en));
      await tester.pumpAndSettle();
      expect(find.text(WellnessExercise.complete.en), findsOneWidget);
      await tester.tap(find.text(WellnessExercise.done.en));
      await tester.pumpAndSettle();
      final (answers, _) = core.finished['run0']!;
      expect(answers.last.note, 'Tea.');
    });

    testWidgets('a path: start one, check steps as they happen, finished to revisit', (
      tester,
    ) async {
      final core = FakeCore();
      await pumpApp(tester, core: core);
      await tapIn(tester, find.widgetWithText(FilledButton, WellnessPaths.start.en));
      expect(core.enrollments.single.status, 'active');
      await tapIn(tester, find.byKey(const ValueKey('path-step-1')));
      await tapIn(tester, find.byKey(const ValueKey('path-step-2')));
      expect(core.enrollments.single.status, 'finished');
      expect(find.textContaining(WellnessPaths.finished.en), findsOneWidget);
      expect(find.text(WellnessPaths.leave.en), findsNothing);
    });
  });

  group('the community', () {
    Future<void> openCommunity(WidgetTester tester) async {
      await tester.tap(find.text(WellnessCommunity.brand.en).last);
      await tester.pumpAndSettle();
    }

    testWidgets('a handle comes first, under the community rules', (tester) async {
      final core = FakeCore();
      await pumpApp(tester, core: core);
      await openCommunity(tester);
      expect(find.text(WellnessCommunity.joinTitle.en), findsOneWidget);
      await tester.enterText(find.byKey(const ValueKey('handle-field')), 'taken');
      await tester.pumpAndSettle();
      final join = find.widgetWithText(FilledButton, WellnessCommunity.joinCta.en);
      expect(tester.widget<FilledButton>(join).onPressed, isNull); // rules not read yet
      await tester.tap(find.byKey(const ValueKey('rules-check')));
      await tester.pumpAndSettle();
      await tester.tap(join);
      await tester.pumpAndSettle();
      expect(find.text(WellnessCommunity.handleTaken.en), findsOneWidget);
      await tester.enterText(find.byKey(const ValueKey('handle-field')), 'quiet river');
      await tester.tap(join);
      await tester.pumpAndSettle();
      expect(find.text(WellnessCommunity.rooms.en), findsOneWidget);
      expect(find.byKey(const ValueKey('room-open-floor')), findsOneWidget);
    });

    testWidgets('a post: published, not posted with its reason, or met with support', (
      tester,
    ) async {
      final core = FakeCore()
        ..me = const CommunityMe(
          handle: 'quiet river',
          handleStatus: 'active',
          tier: 'new',
          suspended: false,
          joined: [],
        )
        ..posts.add(FakeCore.postOf('c0', 'Hello from Sam.'));
      await pumpApp(tester, core: core);
      await openCommunity(tester);
      await tester.tap(find.byKey(const ValueKey('room-open-floor')));
      await tester.pumpAndSettle();
      expect(find.text('Hello from Sam.'), findsOneWidget);

      await tester.enterText(find.byKey(const ValueKey('community-composer')), 'A small win.');
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, WellnessCommunity.post.en));
      await tester.pumpAndSettle();
      expect(find.text('A small win.'), findsOneWidget);
      expect(find.textContaining(WellnessCommunity.you.en), findsWidgets);

      core.nextOutcome = const PostOutcome(
        status: 'rejected',
        reason: 'This didn’t fit this space.',
        crisis: false,
      );
      await tester.enterText(find.byKey(const ValueKey('community-composer')), 'Buy now');
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, WellnessCommunity.post.en));
      await tester.pumpAndSettle();
      expect(find.text('This didn’t fit this space.'), findsOneWidget);

      core.nextOutcome = const PostOutcome(status: 'held', postId: 'c9', crisis: true);
      await tester.enterText(find.byKey(const ValueKey('community-composer')), 'Heavy words');
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, WellnessCommunity.post.en));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('support-card')), findsOneWidget);
      expect(find.text(WellnessCommunity.supportBody.en), findsOneWidget);
      // Support, never a refusal: no reason line under it.
      expect(find.byKey(const ValueKey('post-problem')), findsNothing);
      await tester.tap(find.text(WellnessCommunity.supportMira.en));
      await tester.pumpAndSettle();
      expect(find.text(WellnessMira.presence.en), findsOneWidget);
    });

    testWidgets('reporting someone else’s post', (tester) async {
      final core = FakeCore()
        ..me = const CommunityMe(
          handle: 'quiet river',
          handleStatus: 'active',
          tier: 'new',
          suspended: false,
          joined: [],
        )
        ..posts.add(FakeCore.postOf('c0', 'Something unkind.'));
      await pumpApp(tester, core: core);
      await openCommunity(tester);
      await tester.tap(find.byKey(const ValueKey('room-open-floor')));
      await tester.pumpAndSettle();
      await tester.tap(find.text(WellnessCommunity.report.en));
      await tester.pumpAndSettle();
      await tester.tap(find.text(WellnessCommunity.reportReasons['abuse']!.en));
      await tester.tap(find.text(WellnessCommunity.reportSend.en));
      await tester.pumpAndSettle();
      expect(core.reports, [('c0', 'abuse')]);
      expect(find.text(WellnessCommunity.reportSent.en), findsOneWidget);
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
