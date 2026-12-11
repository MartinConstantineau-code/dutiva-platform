// The scan structure (2026-12-10): attention before reference, every
// growing inventory capped, and reference behind a disclosure. These
// tests exercise the whole app, at phone and laptop sizes, in English
// and French, light and dark.

import 'package:dutiva_bridge/wellness.dart';
import 'package:dutiva_l10n/wellness.dart';
import 'package:dutiva_wellness/main.dart';
import 'package:dutiva_wellness/settings.dart';
import 'package:dutiva_wellness/strings.dart';
import 'package:dutiva_wellness/vault.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'fake_core.dart';

const phone = Size(400, 932);
const laptop = Size(1280, 800);

DateTime morning() => DateTime(2026, 11, 10, 9);

Future<void> pumpApp(
  WidgetTester tester, {
  FakeCore? core,
  Size size = phone,
  ThemeMode theme = ThemeMode.light,
  String language = 'en',
  bool hideCounts = false,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final prefs = Prefs(
    themeMode: theme,
    language: language,
    hideCounts: hideCounts,
    write: (_, _) async {},
  );
  final vault = Vault(core ?? FakeCore(), now: morning);
  await vault.load();
  await tester.pumpWidget(WellnessApp(boot: Future.value(vault), prefs: prefs, now: morning));
  await tester.pumpAndSettle();
}

Future<void> goTo(WidgetTester tester, Msg place, {bool french = false}) async {
  await tester.tap(find.text(french ? place.fr : place.en).last);
  await tester.pumpAndSettle();
}

CommunityMe namedMe() => const CommunityMe(
  handle: 'sam',
  handleStatus: 'active',
  tier: 'new',
  suspended: false,
  joined: [],
);

Finder verticalScrollable() => find.byWidgetPredicate(
  (w) => w is Scrollable && w.axis == Axis.vertical,
  description: 'a vertical scrollable',
);

/// A capped group can be one tall child of its list: keep moving down
/// until its Show all button is truly hit-testable, not merely built.
Future<void> revealCap(WidgetTester tester, Finder finder) async {
  for (var i = 0; i < 12 && finder.hitTestable().evaluate().isEmpty; i++) {
    final scrollable = verticalScrollable().hitTestable().first;
    if (scrollable.evaluate().isEmpty) return;
    final position = tester.state<ScrollableState>(scrollable).position;
    position.jumpTo(position.pixels + 360);
    await tester.pumpAndSettle();
  }
}

void main() {
  group('Story reference', () {
    for (final size in [phone, laptop]) {
      for (final theme in [ThemeMode.light, ThemeMode.dark]) {
        for (final lang in ['en', 'fr']) {
          testWidgets('starts collapsed and opens in place ($size, $theme, $lang)', (tester) async {
            final core = FakeCore()
              ..historyCheckins = [
                Checkin(day: '2026-11-10', mood: 3, miraReads: true, pendingSync: false),
              ];
            await pumpApp(tester, core: core, size: size, theme: theme, language: lang);
            await goTo(tester, S.placeStory, french: lang == 'fr');
            expect(find.byKey(const ValueKey('mood-chart')), findsNothing);
            final reference = find.byKey(const ValueKey('story-reference-toggle'));
            await tester.scrollUntilVisible(
              reference,
              200,
              scrollable: verticalScrollable().hitTestable().first,
            );
            await tester.ensureVisible(reference);
            await tester.pumpAndSettle();
            await tester.tap(reference);
            await tester.pumpAndSettle();
            expect(find.byKey(const ValueKey('mood-chart')), findsOneWidget);
          });
        }
      }
    }
  });

  testWidgets('Home caps the feed at three posts, then shows all', (tester) async {
    final core = FakeCore();
    for (var i = 1; i <= 5; i++) {
      core.posts.add(FakeCore.postOf('p$i', 'scan post $i'));
    }
    await pumpApp(tester, core: core);
    expect(find.text('scan post 4'), findsNothing);
    final cap = find.byKey(const ValueKey('feed-for-you-cap'));
    await revealCap(tester, cap);
    await tester.tap(cap.hitTestable());
    await tester.pumpAndSettle();
    expect(find.text('scan post 4'), findsOneWidget);
    expect(find.text('scan post 5'), findsOneWidget);
  });

  testWidgets('hide-counts turns cap counts into words', (tester) async {
    final core = FakeCore();
    for (var i = 1; i <= 5; i++) {
      core.posts.add(FakeCore.postOf('p$i', 'quiet scan post $i'));
    }
    await pumpApp(tester, core: core, hideCounts: true);
    final cap = find.byKey(const ValueKey('feed-for-you-cap'));
    await revealCap(tester, cap);
    expect(find.text(S.showAllItems.en.replaceFirst('{n}', '5')), findsNothing);
    expect(find.text(S.showAll.en), findsOneWidget);
  });

  testWidgets('Circles caps the grove at three posts, then shows all', (tester) async {
    final core = FakeCore()..me = namedMe();
    for (var i = 1; i <= 5; i++) {
      core.posts.add(FakeCore.postOf('p$i', 'grove post $i'));
    }
    await pumpApp(tester, core: core);
    await goTo(tester, S.placeCircles);
    expect(find.text('grove post 4'), findsNothing);
    final cap = find.byKey(const ValueKey('stream-posts-cap'));
    await revealCap(tester, cap);
    await tester.tap(cap.hitTestable());
    await tester.pumpAndSettle();
    expect(find.text('grove post 4'), findsOneWidget);
    expect(find.text('grove post 5'), findsOneWidget);
  });

  testWidgets('You groups controls into disclosures the member can close', (tester) async {
    await pumpApp(tester);
    await tester.tap(find.byKey(const ValueKey('home-you')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('low-stimulation')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('you-wellbeing-toggle')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('low-stimulation')), findsNothing);
    await tester.tap(find.byKey(const ValueKey('you-wellbeing-toggle')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('low-stimulation')), findsOneWidget);
  });
}
