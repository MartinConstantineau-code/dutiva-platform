// Story's milestone timeline (S3c): the journey as moments, newest
// first — a path finished, a moment added to the record. A milestone
// names a moment and never counts, ranks or totals anything: no
// streaks, no scores, no badges. EN and FR, light and dark, phone
// and laptop.

import 'dart:typed_data';

import 'package:dutiva_bridge/wellness.dart';
import 'package:dutiva_wellness/main.dart';
import 'package:dutiva_wellness/milestones.dart';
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

PathEnrollment enrollment({
  String id = 'e1',
  String pathId = 'p1',
  String status = 'finished',
  String startedAt = '2026-10-20T09:00:00Z',
  String? finishedAt = '2026-11-04T09:00:00Z',
}) => PathEnrollment(
  id: id,
  pathId: pathId,
  status: status,
  donePositions: Uint32List.fromList([1, 2]),
  startedAt: startedAt,
  finishedAt: finishedAt,
);

RecordItem item({
  String id = 'r1',
  String kind = 'event',
  String title = 'A first walk at dawn',
  String? occurredOn = '2026-11-07',
  String createdAt = '2026-11-07T09:00:00Z',
}) => RecordItem(
  id: id,
  kind: kind,
  title: title,
  note: null,
  occurredOn: occurredOn,
  miraShared: false,
  createdAt: createdAt,
  pendingSync: false,
);

void main() {
  group('deriveMilestones', () {
    test('a finished path appears on its finish date, never its start', () {
      final ms = deriveMilestones(
        paths: Paths(paths: [FakeCore.path], enrollments: [enrollment()]),
        record: const [],
      );
      expect(ms, hasLength(1));
      expect(ms[0].day, DateTime(2026, 11, 4));
      expect(ms[0].kind, MilestoneKind.path);
      expect(ms[0].titleEn, 'Gentle evenings');
      expect(ms[0].titleFr, 'Des soirées douces');
    });

    test('a record event appears on its date, or the day it was written', () {
      final ms = deriveMilestones(
        paths: const Paths(paths: [], enrollments: []),
        record: [
          item(),
          item(
            id: 'r2',
            title: 'Called the clinic',
            occurredOn: null,
            createdAt: '2026-10-28T15:00:00Z',
          ),
        ],
      );
      expect(
        [for (final m in ms) (m.day, m.titleEn)],
        [
          (DateTime(2026, 11, 7), 'A first walk at dawn'),
          (DateTime(2026, 10, 28), 'Called the clinic'),
        ],
      );
      expect(ms.map((m) => m.kind).toSet(), {MilestoneKind.event});
    });

    test('what is left out, rather than guessed at', () {
      final ms = deriveMilestones(
        paths: Paths(
          paths: [FakeCore.path],
          enrollments: [
            enrollment(id: 'active', status: 'active'),
            enrollment(id: 'undated', finishedAt: null),
            enrollment(id: 'gone', pathId: 'no-such-path'),
            enrollment(id: 'bad-date', finishedAt: 'not a date'),
          ],
        ),
        record: [
          item(id: 'condition', kind: 'condition', title: 'Asthma'),
          item(id: 'bad-date', title: 'No date', occurredOn: 'nope', createdAt: 'nope'),
        ],
      );
      expect(ms, isEmpty);
    });

    test('newest first; a finished path before an event on the same day', () {
      final ms = deriveMilestones(
        paths: Paths(paths: [FakeCore.path], enrollments: [enrollment()]),
        record: [
          item(title: 'A first walk at dawn', occurredOn: '2026-11-07'),
          item(id: 'same-day', title: 'Bought new shoes', occurredOn: '2026-11-04'),
        ],
      );
      expect(
        [for (final m in ms) (m.day, m.kind)],
        [
          (DateTime(2026, 11, 7), MilestoneKind.event),
          (DateTime(2026, 11, 4), MilestoneKind.path),
          (DateTime(2026, 11, 4), MilestoneKind.event),
        ],
      );
    });
  });

  group('Story', () {
    FakeCore seeded() {
      final core = FakeCore();
      core.enrollments.add(enrollment());
      core.record.addAll([
        item(),
        item(
          id: 'r2',
          title: 'Called the clinic',
          occurredOn: null,
          createdAt: '2026-10-28T15:00:00Z',
        ),
        item(id: 'r3', kind: 'condition', title: 'Asthma', occurredOn: '2026-11-08'),
      ]);
      return core;
    }

    for (final size in [phone, laptop]) {
      for (final theme in [ThemeMode.light, ThemeMode.dark]) {
        for (final lang in ['en', 'fr']) {
          testWidgets('the timeline renders, newest first, $size $theme $lang', (tester) async {
            await pumpApp(tester, core: seeded(), size: size, theme: theme, language: lang);
            await goToStory(tester, french: lang == 'fr');
            final card = find.byKey(const ValueKey('milestones'));
            await scrollTo(tester, card);
            expect(card, findsOneWidget);
            final fr = lang == 'fr';
            expect(find.text(fr ? 'Jalons' : 'Milestones'), findsOneWidget);
            // Newest first: the walk, then the finished path, then the call.
            final rows = [
              tester.widget<Column>(find.byKey(const ValueKey('milestone-0'))),
              tester.widget<Column>(find.byKey(const ValueKey('milestone-1'))),
              tester.widget<Column>(find.byKey(const ValueKey('milestone-2'))),
            ];
            // Each row is a date line over what happened; read them in order.
            String rowText(Column w) => w.children.map((c) => (c as Text).data!).join(' ');
            expect(
              [for (final r in rows) rowText(r)],
              fr
                  ? [
                      'sam. 7 nov. A first walk at dawn',
                      'mer. 4 nov. Parcours Des soirées douces terminé',
                      'mer. 28 oct. Called the clinic',
                    ]
                  : [
                      'Sat, Nov 7 A first walk at dawn',
                      'Wed, Nov 4 Finished the path Gentle evenings',
                      'Wed, Oct 28 Called the clinic',
                    ],
            );
            // A condition on the record is not a milestone — though
            // S3d groups it into its day's row, it never joins the
            // milestone timeline.
            expect(
              find.descendant(
                of: find.byKey(const ValueKey('milestones')),
                matching: find.text('Asthma'),
              ),
              findsNothing,
            );
          });
        }
      }
    }

    testWidgets('no milestones is an honest empty state, not a blank hole', (tester) async {
      await pumpApp(tester);
      await goToStory(tester);
      final card = find.byKey(const ValueKey('milestones'));
      await scrollTo(tester, card);
      expect(card, findsOneWidget);
      expect(find.byKey(const ValueKey('milestones-empty')), findsOneWidget);
      expect(
        find.text(
          'Nothing here yet. Paths you finish and moments you add to your record will gather here.',
        ),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('milestone-0')), findsNothing);
    });
  });
}
