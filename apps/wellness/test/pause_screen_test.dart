// Box breathing (S6): a distinct 4-4-4-4 practice alongside the 4-in/6-out
// pause — its four phases with the right timings, its own words, its
// placement on Home and in the Story field guide, and the S5 settings
// (reduced motion, low stimulation, hide all counts) stilling and
// quieting it without hiding the words. EN and FR, light and dark,
// phone and laptop.

import 'package:dutiva_l10n/wellness.dart';
import 'package:dutiva_wellness/main.dart';
import 'package:dutiva_wellness/pause_screen.dart';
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

/// Scrolls [f] into view if needed, makes sure it is visible, taps it,
/// and settles — a tap on a half-seen row must land on the row, not on
/// whatever happens to sit at those coordinates.
Future<void> tapIn(WidgetTester tester, Finder f) async {
  await scrollTo(tester, f);
  await tester.ensureVisible(f);
  await tester.pumpAndSettle();
  await tester.tap(f);
  await tester.pumpAndSettle();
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

/// Opens the pause list from Home's arrival, then the practice [id].
Future<void> openPausePractice(WidgetTester tester, String id) async {
  await tapIn(tester, find.text(WellnessArrival.takePause.en));
  await tester.tap(find.byKey(ValueKey('pause-$id')));
  await tester.pump(const Duration(milliseconds: 300));
}

void main() {
  group('box breathing timings (pure)', () {
    test('four phases of four seconds, four rounds, then done', () {
      const four = Duration(seconds: 4);
      expect(boxAt(Duration.zero), (1, 0, false));
      expect(boxAt(four - const Duration(milliseconds: 1)), (1, 0, false));
      expect(boxAt(four), (1, 1, false));
      expect(boxAt(four * 2), (1, 2, false));
      expect(boxAt(four * 3), (1, 3, false));
      expect(boxAt(four * 4), (2, 0, false));
      expect(boxAt(four * 15), (4, 3, false));
      expect(boxAt(four * 16 - const Duration(milliseconds: 1)), (4, 3, false));
      expect(boxAt(four * 16), (4, 3, true));
    });

    test('the slow minute is untouched: six rounds of 4 in, 6 out', () {
      expect(breathAt(Duration.zero), (1, true, false));
      expect(breathAt(const Duration(seconds: 4)), (1, false, false));
      expect(breathAt(const Duration(seconds: 10)), (2, true, false));
      expect(breathAt(const Duration(seconds: 60)), (6, false, true));
    });

    test('the two practices are distinct, in words as well as timing', () {
      expect(WellnessPause.titles['box'], isNot(WellnessPause.titles['breathe']));
      expect(WellnessPause.hints['box'], isNot(WellnessPause.hints['breathe']));
      expect(WellnessPause.boxInhale.en, 'Inhale');
      expect(WellnessPause.boxHold.en, 'Hold');
      expect(WellnessPause.boxExhale.en, 'Exhale');
      expect(WellnessPause.boxInhale.en, isNot(WellnessPause.breatheIn.en));
      expect(WellnessPause.boxExhale.en, isNot(WellnessPause.breatheOut.en));
      // Four phases, not two; four rounds, not six.
      expect(boxAt(const Duration(seconds: 8)).$2, 2);
      expect(boxRounds, 4);
      expect(breathRounds, 6);
    });
  });

  group('box breathing on screen', () {
    testWidgets('runs its four phases, then ends and starts again', (tester) async {
      await pumpApp(tester);
      await openPausePractice(tester, 'box');
      expect(find.byKey(const ValueKey('box')), findsOneWidget);
      expect(find.text(WellnessPause.boxInhale.en), findsOneWidget);
      expect(find.text('Round 1 of 4'), findsOneWidget);
      await tester.pump(const Duration(seconds: 4));
      expect(find.text(WellnessPause.boxHold.en), findsOneWidget);
      await tester.pump(const Duration(seconds: 4));
      expect(find.text(WellnessPause.boxExhale.en), findsOneWidget);
      await tester.pump(const Duration(seconds: 4));
      expect(find.text(WellnessPause.boxHold.en), findsOneWidget);
      expect(find.text('Round 1 of 4'), findsOneWidget);
      await tester.pump(const Duration(seconds: 4));
      expect(find.text(WellnessPause.boxInhale.en), findsOneWidget);
      expect(find.text('Round 2 of 4'), findsOneWidget);
      await tester.pump(const Duration(seconds: 48));
      expect(find.text(WellnessPause.boxDone.en), findsOneWidget);
      expect(find.text(WellnessPause.boxInhale.en), findsNothing);
      await tester.tap(find.text(WellnessPause.boxAgain.en));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text(WellnessPause.boxInhale.en), findsOneWidget);
      expect(find.text('Round 1 of 4'), findsOneWidget);
    });

    testWidgets('it is not the slow minute, in either direction', (tester) async {
      await pumpApp(tester);
      await openPausePractice(tester, 'breathe');
      expect(find.text(WellnessPause.breatheIn.en), findsOneWidget);
      expect(find.text('Breath 1 of 6'), findsOneWidget);
      expect(find.text(WellnessPause.boxInhale.en), findsNothing);
      await tester.tap(find.byTooltip(WellnessPause.back.en));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('pause-box')));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text(WellnessPause.boxInhale.en), findsOneWidget);
      expect(find.text('Round 1 of 4'), findsOneWidget);
      expect(find.text(WellnessPause.breatheIn.en), findsNothing);
      expect(find.text('Breath 1 of 6'), findsNothing);
    });

    testWidgets('it stops cleanly, from the back button and from close', (tester) async {
      await pumpApp(tester);
      await openPausePractice(tester, 'box');
      await tester.tap(find.byTooltip(WellnessPause.back.en));
      await tester.pumpAndSettle();
      expect(find.text(WellnessPause.title.en), findsOneWidget);
      expect(find.byKey(const ValueKey('box')), findsNothing);
      await tester.tap(find.byKey(const ValueKey('pause-box')));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.byKey(const ValueKey('box')), findsOneWidget);
      // Back to the list first: while a practice is open the leading
      // button goes back, it does not close.
      await tester.tap(find.byTooltip(WellnessPause.back.en));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip(WellnessCommon.close.en));
      await tester.pumpAndSettle();
      expect(find.text(WellnessPause.title.en), findsNothing);
      expect(find.text(WellnessArrival.takePause.en), findsOneWidget);
    });

    testWidgets('Home’s end offers it', (tester) async {
      await pumpApp(tester);
      await openPausePractice(tester, 'box');
      expect(find.byKey(const ValueKey('box')), findsOneWidget);
      expect(find.text(WellnessPause.boxInhale.en), findsOneWidget);
    });

    testWidgets('the slow minute after a heavy day still opens the pause', (tester) async {
      await pumpApp(tester);
      await tapIn(tester, find.text('Struggling'));
      await tapIn(tester, find.widgetWithText(FilledButton, WellnessToday.save.en));
      await tapIn(tester, find.byKey(const ValueKey('slow-minute')));
      expect(find.text(WellnessPause.titles['breathe']!.en), findsOneWidget);
      expect(find.text(WellnessPause.breatheIn.en), findsOneWidget);
    });

    testWidgets('a guide line can link to box breathing', (tester) async {
      final core = FakeCore();
      await pumpApp(tester, core: core);
      await goTo(tester, S.placeStory);
      await tester.tap(find.byKey(const ValueKey('shelf-guide')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const ValueKey('guide-add-s1')), 'Mornings are slow');
      await tester.pumpAndSettle();
      await tester.tap(
        find.descendant(
          of: find.byKey(const ValueKey('guide-s1')),
          matching: find.widgetWithText(FilledButton, WellnessGuide.add.en),
        ),
      );
      await tester.pumpAndSettle();
      final id = core.guideLines.single.id;
      await tester.tap(find.byKey(ValueKey('link-$id')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('link-practice-box')));
      await tester.pumpAndSettle();
      expect(core.guideLines.single.linkRef, 'box');
      await tapIn(tester, find.byKey(ValueKey('open-link-$id')));
      expect(find.byKey(const ValueKey('box')), findsOneWidget);
      expect(find.text(WellnessPause.boxInhale.en), findsOneWidget);
    });

    testWidgets('reduced motion stills the circle, the words stay', (tester) async {
      final prefs = Prefs(reduceMotion: true, write: (_, _) async {});
      await pumpApp(tester, prefs: prefs);
      await openPausePractice(tester, 'box');
      expect(find.text(WellnessPause.boxInhale.en), findsOneWidget);
      expect(find.text('Round 1 of 4'), findsOneWidget);
      final circle = tester.widget<AnimatedContainer>(find.byType(AnimatedContainer));
      expect(circle.duration, Duration.zero);
      await tester.pump(const Duration(seconds: 5));
      expect(find.text(WellnessPause.boxHold.en), findsOneWidget);
      expect(tester.getSize(find.byType(AnimatedContainer)), const Size(200, 200));
    });

    testWidgets('low stimulation quiets the circle to an outline', (tester) async {
      final prefs = Prefs(lowStimulation: true, write: (_, _) async {});
      await pumpApp(tester, prefs: prefs);
      await openPausePractice(tester, 'box');
      expect(find.text(WellnessPause.boxInhale.en), findsOneWidget);
      final circle = tester.widget<AnimatedContainer>(find.byType(AnimatedContainer));
      final decoration = circle.decoration! as BoxDecoration;
      expect(decoration.color, isNull);
      expect(decoration.border, isNotNull);
    });

    testWidgets('hide all counts hides the round, not the word', (tester) async {
      final prefs = Prefs(hideCounts: true, write: (_, _) async {});
      await pumpApp(tester, prefs: prefs);
      await openPausePractice(tester, 'box');
      expect(find.text(WellnessPause.boxInhale.en), findsOneWidget);
      expect(find.text('Round 1 of 4'), findsNothing);
    });

    testWidgets('in French the phases are French words, not numbers', (tester) async {
      await pumpApp(tester, language: 'fr');
      await tapIn(tester, find.text(WellnessArrival.takePause.fr));
      expect(find.text(WellnessPause.titles['box']!.fr), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('pause-box')));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text(WellnessPause.boxInhale.fr), findsOneWidget);
      expect(find.text('Tour 1 sur 4'), findsOneWidget);
      await tester.pump(const Duration(seconds: 4));
      expect(find.text(WellnessPause.boxHold.fr), findsOneWidget);
    });
  });

  group('box breathing, every size and theme', () {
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
      testWidgets('the box opens, in its own words (${tag(size, lang, dark)})', (tester) async {
        final fr = lang == 'fr';
        await pumpApp(
          tester,
          size: size,
          theme: dark ? ThemeMode.dark : ThemeMode.light,
          language: lang,
        );
        await tapIn(
          tester,
          find.text(fr ? WellnessArrival.takePause.fr : WellnessArrival.takePause.en),
        );
        await tester.tap(find.byKey(const ValueKey('pause-box')));
        await tester.pump(const Duration(milliseconds: 300));
        expect(find.byKey(const ValueKey('box')), findsOneWidget);
        expect(
          find.text(fr ? WellnessPause.boxInhale.fr : WellnessPause.boxInhale.en),
          findsOneWidget,
        );
        expect(find.text(fr ? 'Tour 1 sur 4' : 'Round 1 of 4'), findsOneWidget);
        expect(find.byKey(const ValueKey('pause-safety')), findsOneWidget);
      });
    }
  });
}
