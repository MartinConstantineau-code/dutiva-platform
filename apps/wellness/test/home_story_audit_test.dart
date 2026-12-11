// Home's and Story's cards, as the audit found them wanting: a finished
// path never stops the next one, and Story's milestones follow the paths
// card; a check-in half made survives scrolling away and back, with no
// second greeting asked of Mira; a refused write says so, and keeps what
// the member typed.

import 'dart:typed_data';

import 'package:dutiva_bridge/wellness.dart';
import 'package:dutiva_l10n/wellness.dart';
import 'package:dutiva_wellness/main.dart';
import 'package:dutiva_wellness/settings.dart';
import 'package:dutiva_wellness/strings.dart';
import 'package:dutiva_wellness/vault.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fake_core.dart';

/// A short phone, so the check-in leaves the screen (and the list's
/// cache) when Home scrolls down.
const phone = Size(400, 700);

DateTime morning() => DateTime(2026, 11, 10, 9);

Future<Vault> pumpApp(WidgetTester tester, FakeCore core, {String language = 'en'}) async {
  tester.view.physicalSize = phone;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final prefs = Prefs(themeMode: ThemeMode.light, language: language, write: (_, _) async {});
  final vault = Vault(core, now: morning);
  await vault.load();
  await tester.pumpWidget(WellnessApp(boot: Future.value(vault), prefs: prefs, now: morning));
  await tester.pumpAndSettle();
  return vault;
}

Future<void> goTo(WidgetTester tester, Msg place) async {
  await tester.tap(find.text(place.en).last);
  await tester.pumpAndSettle();
  if (identical(place, S.placeStory)) {
    final reference = find.byKey(const ValueKey('story-reference-toggle'));
    await tester.scrollUntilVisible(
      reference,
      200,
      scrollable: find.byType(Scrollable).hitTestable().first,
    );
    await tester.tap(reference);
    await tester.pumpAndSettle();
  }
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

Future<void> tapIn(WidgetTester tester, Finder f) async {
  await scrollTo(tester, f);
  await tester.tap(f);
  await tester.pumpAndSettle();
}

/// Counts Mira's greetings; refuses habits while [refuse] is set.
class _AuditCore extends FakeCore {
  int greetings = 0;
  Failure? refuse;

  @override
  Future<String?> miraGreeting(String lang) {
    greetings++;
    return super.miraGreeting(lang);
  }

  @override
  Future<String> addHabit(String name) async {
    if (refuse case final f?) throw f;
    return super.addHabit(name);
  }
}

PathEnrollment enrollment(String id, String status, List<int> done, {String? finishedAt}) =>
    PathEnrollment(
      id: id,
      pathId: 'p1',
      status: status,
      donePositions: Uint32List.fromList(done),
      startedAt: '2026-11-01T09:00:00Z',
      finishedAt: finishedAt,
    );

void main() {
  group('paths', () {
    testWidgets('a finished path never blocks the next; it stays to revisit', (tester) async {
      final core = _AuditCore()
        ..pathsList = [
          FakeCore.path,
          GrowthPath(
            id: 'p2',
            slug: 'small-mornings',
            titleEn: 'Small mornings',
            titleFr: 'Petits matins',
            summaryEn: 'One small step.',
            summaryFr: 'Un petit pas.',
            theme: 'calm',
            steps: FakeCore.path.steps,
          ),
        ]
        ..enrollments.add(enrollment('e0', 'finished', [1, 2], finishedAt: '2026-11-05T09:00:00Z'));
      await pumpApp(tester, core);
      await goTo(tester, S.placeStory);

      // The finished path is listed to revisit, not taken for the
      // member's current one: no "Leave", and Start works.
      final finished = find.byKey(const ValueKey('path-finished-e0'));
      await tapIn(tester, finished);
      expect(find.text(WellnessPaths.leave.en), findsNothing);
      // Opened, it shows its steps as they were kept, not to change.
      final kept = find.byKey(const ValueKey('path-step-e0-1'));
      expect(kept, findsOneWidget);
      expect(tester.widget<CheckboxListTile>(kept).onChanged, isNull);

      // The offer is the path not yet walked.
      final start = find.widgetWithText(FilledButton, WellnessPaths.start.en);
      await tapIn(tester, start);
      expect(core.enrollments.where((e) => e.status == 'active'), hasLength(1));
      expect(core.enrollments.last.pathId, 'p2');
      expect(find.text(WellnessPaths.leave.en), findsOneWidget);
    });

    testWidgets('finishing a path shows it in the milestones at once', (tester) async {
      final core = _AuditCore()..enrollments.add(enrollment('e1', 'active', [1]));
      await pumpApp(tester, core);
      await goTo(tester, S.placeStory);
      final title = WellnessStory.milestonePathFinished.en.replaceAll(
        '{path}',
        FakeCore.path.titleEn,
      );
      expect(find.text(title, skipOffstage: false), findsNothing);

      await tapIn(tester, find.byKey(const ValueKey('path-step-2')));
      expect(core.enrollments.single.status, 'finished');
      await tester.scrollUntilVisible(
        find.text(title),
        -200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text(title), findsOneWidget);
    });
  });

  group('scrolling away and back', () {
    testWidgets('the check-in keeps its picks and Mira is greeted once', (tester) async {
      final core = _AuditCore();
      await pumpApp(tester, core);
      final greetings = core.greetings;
      final word = WellnessToday.moodWords[3].en;
      final tile = find.widgetWithText(ChoiceChip, word);
      await tapIn(tester, tile);
      expect(tester.widget<ChoiceChip>(tile).selected, isTrue);
      final note = find.byKey(const ValueKey('checkin-note'));
      await tester.enterText(note, 'Half a thought');
      await tester.pumpAndSettle();

      // A focused field keeps its own card alive: let it go first, as a
      // member scrolling on does.
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pumpAndSettle();

      // Far down Home, past the list's cache, and back up.
      final list = find.byType(Scrollable).first;
      await tester.drag(list, const Offset(0, -6000));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('checkin')).hitTestable(), findsNothing);
      await tester.drag(list, const Offset(0, 12000));
      await tester.pumpAndSettle();

      await tester.scrollUntilVisible(tile, 200, scrollable: list);
      expect(tester.widget<ChoiceChip>(tile).selected, isTrue);
      expect(find.text('Half a thought'), findsOneWidget);
      expect(core.greetings, greetings);
    });
  });

  group('a refused write', () {
    testWidgets('adding a habit says why and keeps the name', (tester) async {
      final core = _AuditCore()..refuse = const Failure(kind: FailureKind.offline, code: 'offline');
      await pumpApp(tester, core);
      final field = find.byKey(const ValueKey('habit-add-field'));
      await scrollTo(tester, field);
      await tester.enterText(field, 'Stretch');
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('habit-add')));
      await tester.pumpAndSettle();

      expect(find.text(S.errOffline.en), findsOneWidget);
      expect(find.widgetWithText(TextField, 'Stretch'), findsOneWidget);
    });
  });
}
