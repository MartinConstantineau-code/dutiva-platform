// "Who can see your journey" (S7): the card in Your data and in Story
// shows one switch per part of the journey, and closing a part drops
// the Your-data count for what it covered — check-ins for the mood
// chart, record events for the milestones, pages for the journal —
// while the patterns switch leaves the count alone (memories are not
// counted). Closing patterns also waits the pattern's own switch in
// "What Mira knows". EN and FR, light and dark, phone and laptop.

import 'package:dutiva_bridge/wellness.dart';
import 'package:dutiva_l10n/wellness.dart';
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

Future<void> openYourData(WidgetTester tester, {bool french = false}) async {
  // Home, then Home again: the second tap goes back to Home's first
  // screen if You was left open on it.
  await goTo(tester, S.placeHome, french: french);
  await goTo(tester, S.placeHome, french: french);
  await goTo(tester, WellnessCommon.you, french: french);
  final data = find.byKey(const ValueKey('you-data'));
  await tester.scrollUntilVisible(data, 200);
  await tester.ensureVisible(data);
  await tester.pumpAndSettle();
  await tester.tap(data);
  await tester.pumpAndSettle();
}

/// What Mira knows: a shelf in Story.
Future<void> openMemories(WidgetTester tester) async {
  await goTo(tester, S.placeStory);
  await tester.tap(find.byKey(const ValueKey('shelf-memories')));
  await tester.pumpAndSettle();
}

/// A shared check-in, a shared journal page, a shared record event and
/// a shared condition: four entries Mira may read.
Future<FakeCore> sharedCore() async {
  final core = FakeCore();
  await core.saveCheckin('2026-11-10', mood: 3, note: 'A hard day.', miraReads: true);
  final page = await core.addJournalEntry('One long week.');
  await core.shareJournalEntry(page, true);
  final event = await core.addRecordItem('event', 'First walk', occurredOn: '2026-11-09');
  await core.shareRecordItem(event, true);
  final condition = await core.addRecordItem('condition', 'Asthma');
  await core.shareRecordItem(condition, true);
  return core;
}

Future<void> flip(WidgetTester tester, String part) async {
  // A count check scrolls the list down and the card's rows are lazily
  // disposed above the fold; drag back to the top before looking for one.
  await tester.drag(find.byType(ListView).first, const Offset(0, 4000));
  await tester.pumpAndSettle();
  final row = find.byKey(ValueKey('journey-privacy-$part'));
  await scrollTo(tester, row);
  await tester.tap(row);
  await tester.pumpAndSettle();
}

/// The shared line lives in the count card, below the journey card:
/// scroll it into view (the list builds lazily) before reading it.
Future<void> expectCount(WidgetTester tester, String text) async {
  final finder = find.text(text);
  await scrollTo(tester, finder);
  expect(finder, findsOneWidget);
}

/// Read a switch's value: bring the row back into view first, since a
/// count check leaves the list scrolled down and the row disposed.
Future<bool> switchValue(WidgetTester tester, String part) async {
  await tester.drag(find.byType(ListView).first, const Offset(0, 4000));
  await tester.pumpAndSettle();
  final row = find.byKey(ValueKey('journey-privacy-$part'));
  await scrollTo(tester, row);
  return tester.widget<SwitchListTile>(row).value;
}

void main() {
  testWidgets('the card in Your data shows four switches and the count follows them', (
    tester,
  ) async {
    final core = await sharedCore();
    await pumpApp(tester, core: core);
    await openYourData(tester);

    expect(find.text(WellnessData.journeyTitle.en), findsOneWidget);
    expect(find.text(WellnessData.journeyMoodChart.en), findsOneWidget);
    expect(find.text(WellnessData.journeyMilestones.en), findsOneWidget);
    expect(find.text(WellnessData.journeyJournal.en), findsOneWidget);
    expect(find.text(WellnessData.journeyPatterns.en), findsOneWidget);
    expect(find.text(WellnessData.journeyUnavailable.en), findsOneWidget);
    await expectCount(tester, '4 entries shared with Mira.');

    // The mood chart covers the check-in: closing it drops the count.
    await flip(tester, 'mood_chart');
    await expectCount(tester, '3 entries shared with Mira.');
    expect(await switchValue(tester, 'mood_chart'), isFalse);
    // Opening it again shares the check-in again, unasked.
    await flip(tester, 'mood_chart');
    await expectCount(tester, '4 entries shared with Mira.');

    // The milestones cover the record event, not the condition.
    await flip(tester, 'milestones');
    await expectCount(tester, '3 entries shared with Mira.');
    // The journal covers the page.
    await flip(tester, 'journal');
    await expectCount(tester, '2 entries shared with Mira.');
    // Patterns are memories, and memories are not counted: the count
    // does not move, but the switch still closes.
    await flip(tester, 'patterns');
    await expectCount(tester, '2 entries shared with Mira.');
    expect(await switchValue(tester, 'patterns'), isFalse);
  });

  testWidgets('a conflicted journey choice is visible without erasing the local choice', (
    tester,
  ) async {
    final core = await sharedCore();
    await core.setJourneyPrivacy('mood_chart', false);
    core.journeySyncErrors['mood_chart'] = 'sync_conflict';
    await pumpApp(tester, core: core);
    await openYourData(tester);

    final row = find.byKey(const ValueKey('journey-privacy-mood_chart'));
    await scrollTo(tester, row);
    expect(find.byKey(const ValueKey('journey-privacy-sync-mood_chart')), findsOneWidget);
    expect(find.text(WellnessData.journeySyncConflict.en), findsOneWidget);
    expect(await switchValue(tester, 'mood_chart'), isFalse);
  });

  testWidgets('a conflicted journey choice is visible in French', (tester) async {
    final core = await sharedCore();
    await core.setJourneyPrivacy('journal', false);
    core.journeySyncErrors['journal'] = 'sync_conflict';
    await pumpApp(tester, core: core, language: 'fr');
    await openYourData(tester, french: true);

    final row = find.byKey(const ValueKey('journey-privacy-journal'));
    await scrollTo(tester, row);
    expect(find.byKey(const ValueKey('journey-privacy-sync-journal')), findsOneWidget);
    expect(find.text(WellnessData.journeySyncConflict.fr), findsOneWidget);
    expect(await switchValue(tester, 'journal'), isFalse);
  });

  testWidgets('the card in Story sits with the chart and the milestones', (tester) async {
    await pumpApp(tester, core: await sharedCore());
    await goTo(tester, S.placeStory);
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
    await scrollTo(tester, find.byKey(const ValueKey('journey-privacy')));
    expect(find.text(WellnessData.journeyTitle.en), findsOneWidget);
    expect(find.byKey(const ValueKey('journey-privacy-mood_chart')), findsOneWidget);
    expect(find.byKey(const ValueKey('journey-privacy-milestones')), findsOneWidget);
    expect(find.byKey(const ValueKey('journey-privacy-journal')), findsOneWidget);
    expect(find.byKey(const ValueKey('journey-privacy-patterns')), findsOneWidget);
  });

  testWidgets('the card in French, and its count in French', (tester) async {
    await pumpApp(tester, core: await sharedCore(), language: 'fr');
    await openYourData(tester, french: true);

    expect(find.text(WellnessData.journeyTitle.fr), findsOneWidget);
    expect(find.text(WellnessData.journeyMoodChart.fr), findsOneWidget);
    expect(find.text(WellnessData.journeyMilestones.fr), findsOneWidget);
    expect(find.text(WellnessData.journeyJournal.fr), findsOneWidget);
    expect(find.text(WellnessData.journeyPatterns.fr), findsOneWidget);
    expect(find.text(WellnessData.journeyUnavailable.fr), findsOneWidget);
    await expectCount(tester, '4 notes partagées avec Mira.');

    await flip(tester, 'mood_chart');
    await expectCount(tester, '3 notes partagées avec Mira.');
  });

  testWidgets('the card on a laptop, in the dark', (tester) async {
    await pumpApp(tester, core: await sharedCore(), size: laptop, theme: ThemeMode.dark);
    await openYourData(tester);
    expect(find.text(WellnessData.journeyTitle.en), findsOneWidget);
    await flip(tester, 'milestones');
    await expectCount(tester, '3 entries shared with Mira.');
  });

  testWidgets('closing patterns waits the pattern’s own switch in What Mira knows', (tester) async {
    final core = FakeCore();
    final pattern = await core.remember(
      const NewMemory(
        text: 'Walks help me settle',
        kind: 'pattern',
        deviceOnly: false,
        assistantMayRead: true,
        imported: false,
      ),
    );
    await pumpApp(tester, core: core);

    // The pattern's switch is open while patterns are open.
    await openMemories(tester);
    final eye = find.byKey(ValueKey('memory-read-$pattern'));
    await scrollTo(tester, eye);
    expect(tester.widget<IconButton>(eye).onPressed, isNotNull);

    // Closing patterns waits it.
    await tester.pageBack();
    await tester.pumpAndSettle();
    await openYourData(tester);
    await flip(tester, 'patterns');
    await tester.pageBack();
    await tester.pumpAndSettle();
    await openMemories(tester);
    await scrollTo(tester, eye);
    expect(tester.widget<IconButton>(eye).onPressed, isNull);

    // Opening patterns again frees it.
    await tester.pageBack();
    await tester.pumpAndSettle();
    await openYourData(tester);
    await flip(tester, 'patterns');
    await tester.pageBack();
    await tester.pumpAndSettle();
    await openMemories(tester);
    await scrollTo(tester, eye);
    expect(tester.widget<IconButton>(eye).onPressed, isNotNull);
  });
}
