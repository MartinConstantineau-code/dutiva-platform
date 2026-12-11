// Story's twelve-week mood chart (S3b): the river renders from the
// member's own check-ins across twelve weeks, gaps (a missing day, or
// a check-in with no mood picked) stay gaps, the four seasons show
// with the right boundaries, and no check-ins reads as an honest
// empty state. EN and FR, light and dark, phone and laptop.

import 'package:dutiva_bridge/wellness.dart';
import 'package:dutiva_l10n/wellness.dart';
import 'package:dutiva_wellness/main.dart';
import 'package:dutiva_wellness/mood_chart.dart';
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

Future<Vault> pumpApp(
  WidgetTester tester, {
  FakeCore? core,
  Size size = phone,
  ThemeMode theme = ThemeMode.light,
  String? language = 'en',
  DateTime Function() now = morning,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final prefs = Prefs(themeMode: theme, language: language, write: (_, _) async {});
  final vault = Vault(core ?? FakeCore(), now: now);
  await vault.load();
  await tester.pumpWidget(WellnessApp(boot: Future.value(vault), prefs: prefs, now: now));
  await tester.pumpAndSettle();
  return vault;
}

Future<void> scrollTo(WidgetTester tester, Finder finder) async {
  if (finder.hitTestable().evaluate().isNotEmpty) return;
  await tester.scrollUntilVisible(finder, 200, scrollable: find.byType(Scrollable).first);
  await tester.pumpAndSettle();
}

Future<void> goToStory(WidgetTester tester, {bool french = false}) async {
  await tester.tap(find.text(french ? S.placeStory.fr : S.placeStory.en).last);
  await tester.pumpAndSettle();
  final reference = find.byKey(const ValueKey('story-reference-toggle'));
  await tester.scrollUntilVisible(
    reference,
    200,
    scrollable: find.byType(Scrollable).hitTestable().first,
  );
  await tester.ensureVisible(reference);
  await tester.pumpAndSettle();
  await tester.tap(reference);
  await tester.pumpAndSettle();
}

String dayKey(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

Checkin checkin(DateTime day, int? mood) =>
    Checkin(day: dayKey(day), mood: mood, miraReads: true, pendingSync: false);

/// Twelve weeks ending Tuesday 10 November 2026: First steps holds a
/// few check-ins, Finding footing is covered every day, Settling in
/// holds a check-in with no mood picked, Carrying on holds a few.
List<Checkin> sampleHistory() {
  final days = <Checkin>[
    checkin(DateTime(2026, 8, 19), 1), // First steps opens, Heavy
    checkin(DateTime(2026, 8, 25), 5), // Bright
    checkin(DateTime(2026, 9, 8), 3), // First steps closes, Okay
    checkin(DateTime(2026, 10, 5), null), // Settling in, no mood picked
    checkin(DateTime(2026, 10, 10), 4), // Steady
    checkin(DateTime(2026, 10, 20), 2), // Settling in closes, Low
    checkin(DateTime(2026, 10, 21), 5), // Carrying on opens, Bright
    checkin(DateTime(2026, 11, 1), 1), // Heavy
    checkin(DateTime(2026, 11, 10), 4), // today, Steady
  ];
  for (var i = 0; i < 21; i++) {
    days.add(checkin(DateTime(2026, 9, 9 + i), 3));
  }
  return days;
}

void main() {
  group('seasons', () {
    test('three weeks each, oldest first, ending today', () {
      final today = DateTime(2026, 11, 10);
      expect(moodChartWindowStart(today), DateTime(2026, 8, 19));
      expect(seasonIndexFor(DateTime(2026, 8, 19), today), 0);
      expect(seasonIndexFor(DateTime(2026, 9, 8), today), 0);
      expect(seasonIndexFor(DateTime(2026, 9, 9), today), 1);
      expect(seasonIndexFor(DateTime(2026, 9, 29), today), 1);
      expect(seasonIndexFor(DateTime(2026, 9, 30), today), 2);
      expect(seasonIndexFor(DateTime(2026, 10, 20), today), 2);
      expect(seasonIndexFor(DateTime(2026, 10, 21), today), 3);
      expect(seasonIndexFor(DateTime(2026, 11, 10), today), 3);
      expect(seasonIndexFor(DateTime(2026, 8, 18), today), -1);
      expect(seasonIndexFor(DateTime(2026, 11, 11), today), -1);
    });

    test('the names are the catalogue’s, oldest first', () {
      expect(WellnessStory.seasons, [
        WellnessStory.seasonFirstSteps,
        WellnessStory.seasonFindingFooting,
        WellnessStory.seasonSettlingIn,
        WellnessStory.seasonCarryingOn,
      ]);
    });
  });

  group('the window', () {
    test('missing days and null moods are gaps, never values', () {
      final today = DateTime(2026, 11, 10);
      final moods = moodsInWindow(sampleHistory(), today);
      expect(moods, hasLength(84));
      expect(moods[0], 1); // 19 August, Heavy
      expect(moods[20], 3); // 8 September, Okay
      expect(moods[21], 3); // 9 September, covered
      expect(moods[47], null); // 5 October, no mood picked
      expect(moods[83], 4); // today, Steady
      expect(moods[1], isNull); // 20 August, no check-in
      expect(moodsPresent(sampleHistory(), today), [1, 2, 3, 4, 5]);
      // Finding footing is covered every day; the other three hold gaps.
      expect(gapSeasons(sampleHistory(), today), [0, 2, 3]);
    });

    test('check-ins outside the window are not read', () {
      final today = DateTime(2026, 11, 10);
      final history = [checkin(DateTime(2026, 8, 18), 5), checkin(DateTime(2026, 11, 11), 5)];
      expect(moodsInWindow(history, today).where((m) => m != null), isEmpty);
      expect(moodsPresent(history, today), isEmpty);
      expect(gapSeasons(history, today), [0, 1, 2, 3]);
    });
  });

  group('Story', () {
    for (final size in [phone, laptop]) {
      for (final theme in [ThemeMode.light, ThemeMode.dark]) {
        for (final lang in ['en', 'fr']) {
          testWidgets('the river renders, $size $theme $lang', (tester) async {
            final core = FakeCore()..historyCheckins = sampleHistory();
            await pumpApp(tester, core: core, size: size, theme: theme, language: lang);
            await goToStory(tester, french: lang == 'fr');
            final chart = find.byKey(const ValueKey('mood-chart'));
            await scrollTo(tester, chart);
            expect(chart, findsOneWidget);
            final fr = lang == 'fr';
            expect(
              find.text(fr ? 'Votre humeur sur douze semaines' : 'Your mood, twelve weeks'),
              findsOneWidget,
            );
            for (final name
                in fr
                    ? ['Premiers pas', 'Trouver ses marques', 'S’installer', 'Continuer']
                    : ['First steps', 'Finding footing', 'Settling in', 'Carrying on']) {
              expect(find.text(name), findsOneWidget);
            }
            final summary = tester.widget<Text>(find.byKey(const ValueKey('mood-chart-summary')));
            expect(
              summary.data,
              fr
                  ? 'Au cours des douze dernières semaines, vos bilans disaient : en difficulté, basse, stable, bonne, lumineuse. Vous avez sauté quelques bilans pendant Premiers pas, S’installer, Continuer.'
                  : 'Over the last twelve weeks, your check-ins said: struggling, low, steady, good, bright. You skipped some check-ins in First steps, Settling in, Carrying on.',
            );
          });
        }
      }
    }

    testWidgets('no check-ins is an honest empty state, not a blank hole', (tester) async {
      await pumpApp(tester);
      await goToStory(tester);
      final empty = find.byKey(const ValueKey('mood-chart-empty'));
      await scrollTo(tester, empty);
      expect(empty, findsOneWidget);
      expect(find.byKey(const ValueKey('mood-chart')), findsNothing);
      expect(
        find.text('Nothing here yet. Your days will gather here as you check in.'),
        findsOneWidget,
      );
    });

    testWidgets('a fully covered window says so, in words', (tester) async {
      final core = FakeCore()
        ..historyCheckins = [for (var i = 0; i < 84; i++) checkin(DateTime(2026, 8, 19 + i), 3)];
      await pumpApp(tester, core: core);
      await goToStory(tester);
      await scrollTo(tester, find.byKey(const ValueKey('mood-chart')));
      final summary = tester.widget<Text>(find.byKey(const ValueKey('mood-chart-summary')));
      expect(
        summary.data,
        'Over the last twelve weeks, your check-ins said: steady. '
        'Every day in these twelve weeks has a check-in.',
      );
    });

    testWidgets('check-ins with no mood picked say so, in words', (tester) async {
      final core = FakeCore()
        ..historyCheckins = [
          checkin(DateTime(2026, 11, 10), null),
          checkin(DateTime(2026, 11, 9), null),
        ];
      await pumpApp(tester, core: core);
      await goToStory(tester);
      await scrollTo(tester, find.byKey(const ValueKey('mood-chart')));
      final summary = tester.widget<Text>(find.byKey(const ValueKey('mood-chart-summary')));
      expect(
        summary.data,
        'Over the last twelve weeks, you checked in without picking a mood word. '
        'You skipped some check-ins in First steps, Finding footing, Settling in, Carrying on.',
      );
    });
  });
}
