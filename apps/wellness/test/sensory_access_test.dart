// Sensory & access (S5): the six switches in You — low stimulation,
// reduce motion, larger text, reading-friendly type, hide all counts,
// focus mode — what each changes, that they persist across a restart,
// and that safety information is never hidden by any of them. EN and
// FR, light and dark, phone and laptop.

import 'dart:typed_data';

import 'package:dutiva_bridge/wellness.dart';
import 'package:dutiva_l10n/wellness.dart';
import 'package:dutiva_wellness/atmosphere.dart';
import 'package:dutiva_wellness/main.dart';
import 'package:dutiva_wellness/settings.dart';
import 'package:dutiva_wellness/strings.dart';
import 'package:dutiva_wellness/vault.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fake_core.dart';

const phone = Size(400, 932); // a tall phone: Home's painting takes the first screen's top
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
  Prefs? prefs,
  DateTime Function() now = morning,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final p = prefs ?? Prefs(themeMode: theme, language: language, write: (_, _) async {});
  final vault = Vault(core ?? FakeCore(), now: now);
  await vault.load();
  await tester.pumpWidget(WellnessApp(boot: Future.value(vault), prefs: p, now: now));
  await tester.pumpAndSettle();
  return (vault, p);
}

/// Scrolls a list until [finder] is built and laid out on screen.
Future<void> scrollTo(WidgetTester tester, Finder finder) async {
  int laidOut() {
    final elements = finder.evaluate().toList();
    for (var i = 0; i < elements.length; i++) {
      final render = elements[i].renderObject;
      if (render != null && render.attached && !render.debugNeedsLayout) return i;
    }
    return -1;
  }

  Future<void> reveal(int index) async {
    await tester.ensureVisible(finder.at(index));
    await tester.pumpAndSettle();
  }

  final size = tester.view.physicalSize / tester.view.devicePixelRatio;
  final start = Offset(size.width / 2, size.height * .72);
  for (var i = 0; i < 60; i++) {
    final found = laidOut();
    if (found >= 0) {
      await reveal(found);
      return;
    }
    await tester.dragFrom(start, const Offset(0, -140));
    await tester.pumpAndSettle();
  }
  final found = laidOut();
  if (found >= 0) await reveal(found);
}

/// Goes to one of the four places (ADR-0007) by its label.
Future<void> goTo(WidgetTester tester, Msg place, {bool french = false}) async {
  if (identical(place, WellnessCommon.you)) {
    // You has no place in the bar: it opens from Home's header, at the
    // top of Home.
    final you = find.byKey(const ValueKey('home-you'));
    if (you.evaluate().isEmpty) {
      await tester.scrollUntilVisible(you, -400, scrollable: find.byType(Scrollable).first);
    }
    await tester.ensureVisible(you);
    await tester.pumpAndSettle();
    await tester.tap(you);
    await tester.pumpAndSettle();
    return;
  }
  await tester.tap(find.text(french ? place.fr : place.en).last);
  await tester.pumpAndSettle();
}

Future<void> goToYou(WidgetTester tester, {bool french = false}) async =>
    goTo(tester, WellnessCommon.you, french: french);

Future<void> goToStory(WidgetTester tester, {bool french = false, bool reference = true}) async {
  await goTo(tester, S.placeStory, french: french);
  if (!reference) return;
  final toggle = find.byKey(const ValueKey('story-reference-toggle'));
  await tester.scrollUntilVisible(
    toggle,
    200,
    scrollable: find.byType(Scrollable).hitTestable().first,
  );
  await tester.ensureVisible(toggle);
  await tester.pumpAndSettle();
  await tester.tap(toggle);
  await tester.pumpAndSettle();
}

/// Mira's conversation: Talk, then her row, pinned first.
Future<void> openMira(WidgetTester tester, {bool french = false}) async {
  await goTo(tester, S.placeTalk, french: french);
  await tester.tap(find.byKey(const ValueKey('talk-mira')));
  await tester.pumpAndSettle();
}

/// The app's media query, read from inside the app.
MediaQueryData mediaOf(WidgetTester tester) =>
    MediaQuery.of(tester.element(find.byType(Scaffold).first));

/// A glance with numbers in it: two check-ins, two keeps, a mood
/// average and a habit kept three days.
const Glance glanceWithCounts = Glance(
  week: [
    GlanceDay(day: '2026-11-04'),
    GlanceDay(day: '2026-11-05'),
    GlanceDay(day: '2026-11-06'),
    GlanceDay(day: '2026-11-07'),
    GlanceDay(day: '2026-11-08', mood: 2),
    GlanceDay(day: '2026-11-09', mood: 4),
    GlanceDay(day: '2026-11-10'),
  ],
  checkins: 2,
  moodAvgTenths: 30,
  energyAvgTenths: 40,
  habitKeeps: [HabitKeep(name: 'Water', days: 3)],
  keeps: 2,
  empty: false,
  lowDays: 0,
  lowKept: 0,
);

PathEnrollment enrollment({
  String id = 'e1',
  String pathId = 'p1',
  String status = 'active',
  List<int> done = const [1],
}) => PathEnrollment(
  id: id,
  pathId: pathId,
  status: status,
  donePositions: Uint32List.fromList(done),
  startedAt: '2026-10-20T09:00:00Z',
  finishedAt: null,
);

GrowthPath secondPath() => GrowthPath(
  id: 'p2',
  slug: 'slow-mornings',
  titleEn: 'Slow mornings',
  titleFr: 'Des matins lents',
  summaryEn: 'Three small steps.',
  summaryFr: 'Trois petits pas.',
  theme: 'sleep',
  steps: const [
    PathStep(
      position: 1,
      titleEn: 'Step 1',
      titleFr: 'Pas 1',
      bodyEn: 'Do step 1.',
      bodyFr: 'Faites le pas 1.',
    ),
    PathStep(
      position: 2,
      titleEn: 'Step 2',
      titleFr: 'Pas 2',
      bodyEn: 'Do step 2.',
      bodyFr: 'Faites le pas 2.',
    ),
  ],
);

void main() {
  group('the panel', () {
    testWidgets('the six switches sit in You', (tester) async {
      await pumpApp(tester);
      await goToYou(tester);
      for (final key in [
        'low-stimulation',
        'reduce-motion',
        'larger-text',
        'reading-type',
        'hide-counts',
        'focus-mode',
      ]) {
        await scrollTo(tester, find.byKey(ValueKey(key)));
        expect(find.byKey(ValueKey(key)), findsOneWidget);
      }
      expect(find.text(WellnessAccess.title.en), findsOneWidget);
      expect(find.text(WellnessAccess.lowStimulation.en), findsOneWidget);
      expect(find.text(WellnessAccess.reduceMotion.en), findsOneWidget);
      expect(find.text(WellnessAccess.largerText.en), findsOneWidget);
      expect(find.text(WellnessAccess.readingType.en), findsOneWidget);
      expect(find.text(WellnessAccess.hideCounts.en), findsOneWidget);
      expect(find.text(WellnessAccess.focusMode.en), findsOneWidget);
    });

    testWidgets('the six switches sit in You, in French, in the dark, on a laptop', (tester) async {
      await pumpApp(tester, size: laptop, theme: ThemeMode.dark, language: 'fr');
      await goToYou(tester, french: true);
      for (final key in [
        'low-stimulation',
        'reduce-motion',
        'larger-text',
        'reading-type',
        'hide-counts',
        'focus-mode',
      ]) {
        await scrollTo(tester, find.byKey(ValueKey(key)));
        expect(find.byKey(ValueKey(key)), findsOneWidget);
      }
      expect(find.text(WellnessAccess.title.fr), findsOneWidget);
      expect(find.text(WellnessAccess.hideCounts.fr), findsOneWidget);
      expect(find.text(WellnessAccess.focusMode.fr), findsOneWidget);
    });

    testWidgets('each switch persists, on and back off', (tester) async {
      final written = <String, String?>{};
      final prefs = Prefs(write: (k, v) async => written[k] = v);
      await pumpApp(tester, prefs: prefs);
      await goToYou(tester);
      for (final (key, prefKey) in [
        ('low-stimulation', lowStimulationKey),
        ('reduce-motion', reduceMotionKey),
        ('larger-text', largerTextKey),
        ('reading-type', readingTypeKey),
        ('hide-counts', hideCountsKey),
        ('focus-mode', focusModeKey),
      ]) {
        await scrollTo(tester, find.byKey(ValueKey(key)));
        await tester.tap(find.byKey(ValueKey(key)));
        await tester.pumpAndSettle();
        expect(written[prefKey], 'on', reason: key);
        await tester.tap(find.byKey(ValueKey(key)));
        await tester.pumpAndSettle();
        expect(written[prefKey], isNull, reason: key);
      }
    });

    testWidgets('a restart keeps all six', (tester) async {
      // Turn them all on, as the member would, and keep what was stored.
      final stored = <String, String?>{};
      final first = Prefs(write: (k, v) async => stored[k] = v);
      await first.setLowStimulation(true);
      await first.setReduceMotion(true);
      await first.setLargerText(true);
      await first.setReadingType(true);
      await first.setHideCounts(true);
      await first.setFocusMode(true);
      // A fresh app, from the stored values only.
      final restored = Prefs.fromStored(
        lowStimulation: stored[lowStimulationKey] == 'on',
        reduceMotion: stored[reduceMotionKey] == 'on',
        largerText: stored[largerTextKey] == 'on',
        readingType: stored[readingTypeKey] == 'on',
        hideCounts: stored[hideCountsKey] == 'on',
        focusMode: stored[focusModeKey] == 'on',
        write: (_, _) async {},
      );
      await pumpApp(tester, prefs: restored);
      // Every effect is there: motion stilled, text larger and roomier,
      // the glow quiet, today narrowed.
      expect(mediaOf(tester).disableAnimations, isTrue);
      expect(mediaOf(tester).textScaler.scale(16), 20);
      final body = Theme.of(tester.element(find.byType(Scaffold).first)).textTheme.bodyMedium!;
      expect(body.height, greaterThan(1.5));
      expect(find.text(S.streamTitle.en), findsNothing);
      // Counts worded too — once focus is left, the waiting line says
      // so in words, not numbers.
      await restored.setFocusMode(false);
      await tester.pumpAndSettle();
      await scrollTo(tester, find.text(S.waitingWords.en));
      expect(find.text(S.waitingWords.en), findsOneWidget);
      // And the glow is quiet: the atmosphere draws a plain background.
      await tester.pumpWidget(
        PrefsScope(
          prefs: restored,
          child: const MaterialApp(home: Atmosphere(child: SizedBox())),
        ),
      );
      await tester.pumpAndSettle();
      final decorations = tester
          .widgetList<DecoratedBox>(find.byType(DecoratedBox))
          .map((d) => d.decoration)
          .whereType<BoxDecoration>();
      expect(decorations, isNotEmpty);
      expect(decorations.every((d) => d.gradient == null), isTrue);
    });
  });

  group('low stimulation', () {
    testWidgets('quiets the atmosphere; off, the glow stays', (tester) async {
      Prefs prefs({required bool low}) => Prefs(lowStimulation: low, write: (_, _) async {});
      Widget frame(Prefs p) => PrefsScope(
        prefs: p,
        child: const MaterialApp(home: Atmosphere(child: SizedBox())),
      );
      await tester.pumpWidget(frame(prefs(low: false)));
      await tester.pumpAndSettle();
      final lit = tester
          .widgetList<DecoratedBox>(find.byType(DecoratedBox))
          .map((d) => d.decoration)
          .whereType<BoxDecoration>();
      expect(lit.any((d) => d.gradient != null), isTrue);

      await tester.pumpWidget(frame(prefs(low: true)));
      await tester.pumpAndSettle();
      final quiet = tester
          .widgetList<DecoratedBox>(find.byType(DecoratedBox))
          .map((d) => d.decoration)
          .whereType<BoxDecoration>();
      expect(quiet, isNotEmpty);
      expect(quiet.every((d) => d.gradient == null), isTrue);
    });
  });

  group('reduce motion', () {
    testWidgets('stills the app when on, even with the OS setting off', (tester) async {
      final prefs = Prefs(reduceMotion: true, write: (_, _) async {});
      await pumpApp(tester, prefs: prefs);
      expect(mediaOf(tester).disableAnimations, isTrue);
    });

    testWidgets('the OS setting alone stills it too', (tester) async {
      tester.platformDispatcher.accessibilityFeaturesTestValue = const FakeAccessibilityFeatures(
        disableAnimations: true,
      );
      addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
      await pumpApp(tester);
      expect(mediaOf(tester).disableAnimations, isTrue);
    });

    testWidgets('motion returns when both are off', (tester) async {
      await pumpApp(tester);
      expect(mediaOf(tester).disableAnimations, isFalse);
    });
  });

  group('larger text', () {
    testWidgets('one step on top of the OS scale', (tester) async {
      final prefs = Prefs(largerText: true, write: (_, _) async {});
      await pumpApp(tester, prefs: prefs);
      expect(mediaOf(tester).textScaler.scale(16), 20);
    });

    testWidgets('off, the OS scale stands alone', (tester) async {
      await pumpApp(tester);
      expect(mediaOf(tester).textScaler.scale(16), 16);
    });
  });

  group('reading-friendly type', () {
    testWidgets('loosens the theme: taller lines, wider letters', (tester) async {
      await pumpApp(tester);
      final base = Theme.of(tester.element(find.byType(Scaffold).first)).textTheme.bodyMedium!;
      final prefs = Prefs(readingType: true, write: (_, _) async {});
      await pumpApp(tester, prefs: prefs);
      final loose = Theme.of(tester.element(find.byType(Scaffold).first)).textTheme.bodyMedium!;
      expect(loose.height, greaterThan(base.height!));
      expect(loose.letterSpacing, greaterThan(base.letterSpacing ?? 0));
    });
  });

  group('hide all counts', () {
    testWidgets('Home says what waits in words', (tester) async {
      // Two things wait on the member, in the fake's own data.
      final prefs = Prefs(hideCounts: true, write: (_, _) async {});
      await pumpApp(tester, prefs: prefs);
      await scrollTo(tester, find.text(S.waitingWords.en));
      expect(find.text(S.waitingWords.en), findsOneWidget);
      expect(find.textContaining('2 waiting for you'), findsNothing);
    });

    testWidgets('the glance words its week, and its details drop the numbers', (tester) async {
      final core = FakeCore()..glanceView = glanceWithCounts;
      final prefs = Prefs(hideCounts: true, write: (_, _) async {});
      await pumpApp(tester, core: core, prefs: prefs);
      await goToStory(tester);
      await scrollTo(tester, find.byKey(const ValueKey('glance')));
      expect(find.textContaining(WellnessToday.glanceCheckedIn.en), findsOneWidget);
      expect(find.textContaining(WellnessToday.glanceKept.en), findsOneWidget);
      expect(find.textContaining('2 check-ins'), findsNothing);
      await tester.tap(find.byKey(const ValueKey('glance-details')));
      await tester.pumpAndSettle();
      // The habit's name stays; its kept days, and both averages, go.
      expect(find.text('Water'), findsOneWidget);
      expect(find.textContaining('3 kept'), findsNothing);
      expect(find.textContaining('3.0'), findsNothing);
      expect(find.textContaining('4.0'), findsNothing);
      expect(find.textContaining('days you checked in'), findsNothing);
    });

    testWidgets('off, the glance still counts', (tester) async {
      final core = FakeCore()..glanceView = glanceWithCounts;
      await pumpApp(tester, core: core);
      await goToStory(tester);
      await scrollTo(tester, find.byKey(const ValueKey('glance')));
      expect(find.textContaining('2 check-ins'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('glance-details')));
      await tester.pumpAndSettle();
      expect(find.textContaining('3 kept'), findsOneWidget);
      expect(find.textContaining('3.0'), findsOneWidget);
    });

    testWidgets('the guide shelf drops its count', (tester) async {
      final core = FakeCore()
        ..guideLines.addAll([
          FakeCore.line('a', 's1', 'letter', 'x'),
          FakeCore.line('b', 's1', 'move', 'y'),
        ]);
      final prefs = Prefs(hideCounts: true, write: (_, _) async {});
      await pumpApp(tester, core: core, prefs: prefs);
      await goToStory(tester);
      await scrollTo(tester, find.byKey(const ValueKey('shelf-guide')));
      expect(find.textContaining('2 lines'), findsNothing);
    });

    testWidgets('Your data words what is shared', (tester) async {
      final core = FakeCore()
        ..journal.addAll([
          (
            '2026-11-10',
            const JournalEntry(
              id: 'j1',
              body: 'A shared page.',
              sharedWithMira: true,
              createdAt: '2026-11-10T12:00:00Z',
              pendingSync: false,
            ),
          ),
          (
            '2026-11-09',
            const JournalEntry(
              id: 'j2',
              body: 'Another shared page.',
              sharedWithMira: true,
              createdAt: '2026-11-09T12:00:00Z',
              pendingSync: false,
            ),
          ),
        ]);
      final prefs = Prefs(hideCounts: true, write: (_, _) async {});
      await pumpApp(tester, core: core, prefs: prefs);
      await goToYou(tester);
      await scrollTo(tester, find.byKey(const ValueKey('you-data')));
      await tester.tap(find.byKey(const ValueKey('you-data')));
      await tester.pumpAndSettle();
      // The journey card sits above the count: bring the count into
      // view first (the list builds lazily).
      await tester.scrollUntilVisible(find.text(WellnessData.sharedSome.en), 200);
      await tester.pumpAndSettle();
      expect(find.text(WellnessData.sharedSome.en), findsOneWidget);
      expect(find.textContaining('2 entries shared'), findsNothing);
    });

    testWidgets('a path words its steps', (tester) async {
      final core = FakeCore()
        ..enrollments.add(enrollment())
        ..pathsList.add(secondPath());
      final prefs = Prefs(hideCounts: true, write: (_, _) async {});
      await pumpApp(tester, core: core, prefs: prefs);
      await goToStory(tester);
      await scrollTo(tester, find.byKey(const ValueKey('paths')));
      expect(find.text(WellnessPaths.progressWords.en), findsOneWidget);
      expect(find.textContaining('1 of 2 steps'), findsNothing);
    });

    testWidgets('off, a path still counts its steps', (tester) async {
      final core = FakeCore()
        ..enrollments.add(enrollment())
        ..pathsList.add(secondPath());
      await pumpApp(tester, core: core);
      await goToStory(tester);
      await scrollTo(tester, find.byKey(const ValueKey('paths')));
      expect(find.textContaining('1 of 2 steps'), findsOneWidget);
    });

    testWidgets('unstarted paths word their steps and their others', (tester) async {
      final core = FakeCore()..pathsList.add(secondPath());
      final prefs = Prefs(hideCounts: true, write: (_, _) async {});
      await pumpApp(tester, core: core, prefs: prefs);
      await goToStory(tester);
      await scrollTo(tester, find.byKey(const ValueKey('paths')));
      expect(find.textContaining(WellnessPaths.stepsWords.en), findsOneWidget);
      expect(find.textContaining('2 steps'), findsNothing);
      expect(find.text(WellnessPaths.othersWords.en), findsOneWidget);
      expect(find.textContaining('Other paths (1)'), findsNothing);
    });

    testWidgets('Mira words her photos', (tester) async {
      final core = FakeCore()
        ..miraLog.add(
          const MiraMessage(
            imageCount: 2,
            id: 'm0',
            role: 'member',
            content: 'A photo from the walk.',
            createdAt: '2026-11-10T09:00:00Z',
            proposals: [],
            sources: [],
          ),
        );
      final prefs = Prefs(hideCounts: true, write: (_, _) async {});
      final (vault, _) = await pumpApp(tester, core: core, prefs: prefs);
      await openMira(tester);
      await vault.mira.load();
      await tester.pumpAndSettle();
      expect(find.textContaining(WellnessMira.photoWords.en), findsOneWidget);
      expect(find.textContaining('2 photos attached'), findsNothing);
    });

    testWidgets('the pause keeps its words, not its round', (tester) async {
      final prefs = Prefs(hideCounts: true, write: (_, _) async {});
      await pumpApp(tester, prefs: prefs);
      await scrollTo(tester, find.text(WellnessArrival.takePause.en));
      await tester.tap(find.text(WellnessArrival.takePause.en));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('pause-breathe')));
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text(WellnessPause.breatheIn.en), findsOneWidget);
      expect(find.textContaining('Breath 1 of'), findsNothing);
    });
  });

  group('focus mode', () {
    testWidgets('Home keeps today only', (tester) async {
      final prefs = Prefs(focusMode: true, write: (_, _) async {});
      // A tall window, so the whole of Home builds at once and the
      // absences below mean something.
      await pumpApp(tester, prefs: prefs, size: const Size(400, 4000));
      expect(find.byKey(const ValueKey('feed-tabs')), findsOneWidget);
      expect(find.text(WellnessToday.habitsTitle.en), findsOneWidget);
      expect(find.text('2 waiting for you'), findsNothing);
      expect(find.text(S.streamTitle.en), findsNothing);
      expect(find.textContaining('caught up'), findsNothing);
      // The disclaimer stays: it is safety information, never hidden.
      expect(find.text(WellnessCommon.disclaimer.en), findsOneWidget);
    });

    testWidgets('Story keeps only the days', (tester) async {
      final prefs = Prefs(focusMode: true, write: (_, _) async {});
      // A tall window, so the whole of Story builds at once and the
      // absences below mean something.
      await pumpApp(tester, prefs: prefs, size: const Size(400, 4000));
      await goToStory(tester, reference: false);
      expect(find.text(WellnessMemoryText.whatMiraKnows.en), findsNothing);
      expect(find.text(WellnessToday.glanceTitle.en), findsNothing);
      expect(find.text(S.storyPrivate.en), findsOneWidget);
      expect(find.text(WellnessToday.daysTitle.en), findsOneWidget);
    });
  });

  group('safety', () {
    testWidgets('no setting hides the 9-8-8 notice or the disclaimer', (tester) async {
      final prefs = Prefs(
        lowStimulation: true,
        reduceMotion: true,
        largerText: true,
        readingType: true,
        hideCounts: true,
        focusMode: true,
        write: (_, _) async {},
      );
      await pumpApp(tester, prefs: prefs);
      await scrollTo(tester, find.text(WellnessCommon.disclaimer.en));
      expect(find.text(WellnessCommon.disclaimer.en), findsOneWidget);
      await openMira(tester);
      expect(find.text(WellnessCommon.miraDisclaimer.en), findsOneWidget);
    });

    testWidgets('no setting hides them in French, in the dark', (tester) async {
      final prefs = Prefs(
        lowStimulation: true,
        reduceMotion: true,
        largerText: true,
        readingType: true,
        hideCounts: true,
        focusMode: true,
        themeMode: ThemeMode.dark,
        language: 'fr',
        write: (_, _) async {},
      );
      await pumpApp(tester, prefs: prefs);
      await scrollTo(tester, find.text(WellnessCommon.disclaimer.fr));
      expect(find.text(WellnessCommon.disclaimer.fr), findsOneWidget);
      await openMira(tester, french: true);
      expect(find.text(WellnessCommon.miraDisclaimer.fr), findsOneWidget);
    });
  });
}
