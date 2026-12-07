// HR on a computer (the desktop audit, 2026-11-30): the page scrolls from
// anywhere in the window and keeps to its column; each page has an address
// and a title; the rail carries the mark and the settings; the keyboard goes
// back, scrolls and finds; a person, a case or a conversation opens beside
// its list; Ellis's conversations are named, renamed and deleted there, and
// Enter sends (the Advisor audit, 2026-11-30); Analytics' cards sit in even rows; the library finds a template;
// dates are typed; the lock asks first and only its switch turns it on. A
// phone keeps its layout.

import 'package:dutiva_design/dutiva_design.dart' show readingColumn;
import 'package:dutiva_design/frame.dart';
import 'package:dutiva_design/places.dart';
import 'package:dutiva_hr/app.dart';
import 'package:dutiva_hr/core_port.dart' show HrCase, HrPerson;
import 'package:dutiva_hr/screens.dart' show CardGrid;
import 'package:dutiva_hr/workspace.dart';
import 'package:dutiva_hr/core_port.dart' show HrAdvisorMessage;
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:dutiva_l10n/hr.dart';
import 'package:flutter/foundation.dart' show TargetPlatform, debugDefaultTargetPlatformOverride;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'app_lock_test.dart' show fakeDevice;
import 'fake_core.dart';

const laptop = Size(1280, 800);
const phone = Size(390, 844);

Future<(FakeCore, Places)> pump(
  WidgetTester tester, {
  Size size = laptop,
  bool french = false,
  FakeCore? core,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final fake = core ?? FakeCore(signedIn: 'owner@maple.ca', organization: 'Maple Bakery');
  fake.agentChosen = true;
  final w = Workspace(fake, models: FakeDeviceModels());
  await w.load();
  final places = Places();
  await tester.pumpWidget(
    HrApp(
      boot: Future.value(w),
      prefs: Prefs(locale: french ? supportedLocales.last : null),
      places: places,
    ),
  );
  await tester.pumpAndSettle();
  return (fake, places);
}

Future<FakeCore> team() async {
  final core = FakeCore(signedIn: 'owner@maple.ca', organization: 'Maple Bakery');
  HrPerson p(String name) =>
      HrPerson(id: '', name: name, jurisdiction: 'Ontario', status: 'active', pendingSync: false);
  await core.savePerson(p('Ada Lovelace'));
  await core.savePerson(p('Grace Hopper'));
  await core.saveCase(
    const HrCase(
      id: '',
      title: 'Accommodation request',
      caseType: 'Accommodation',
      jurisdiction: 'Ontario',
      status: 'open',
      pendingSync: false,
    ),
  );
  return core;
}

Future<void> tab(WidgetTester tester, Msg m) async {
  await tester.tap(find.text(m.en).last);
  await tester.pumpAndSettle();
}

Future<void> keys(
  WidgetTester tester,
  List<LogicalKeyboardKey> held,
  LogicalKeyboardKey key,
) async {
  for (final k in held) {
    await tester.sendKeyDownEvent(k);
  }
  await tester.sendKeyEvent(key);
  for (final k in held.reversed) {
    await tester.sendKeyUpEvent(k);
  }
  await tester.pumpAndSettle();
}

void main() {
  tearDown(() => debugDefaultTargetPlatformOverride = null);

  group('the frame', () {
    testWidgets('a page scrolls from the whole window and keeps to its column', (tester) async {
      await pump(tester);
      await tab(tester, HrCommon.allAreasTab);
      await tester.tap(find.text(HrCompliance.tasks.en));
      await tester.pumpAndSettle();
      final list = tester.getRect(find.byType(Scrollable).hitTestable().first);
      final rail = tester.getRect(find.byType(NavigationRail));
      // The scroll view runs from the rail to the window's edge…
      expect(list.left, closeTo(rail.right + 1, 1));
      expect(list.right, laptop.width);
      // …while the cards keep to the reading column.
      final card = tester.getRect(find.byType(Card).first);
      expect(card.width, lessThanOrEqualTo(readingColumn));
      // The bar's back button sits over the column, not the window's edge.
      final back = tester.getRect(find.byType(BackButton));
      expect(back.left, greaterThan(card.left - 20));
    });

    testWidgets('the rail carries the mark, the organization and the settings', (tester) async {
      final (_, places) = await pump(tester);
      expect(find.byType(RailBrand), findsOneWidget);
      expect(find.text('Maple Bakery'), findsWidgets);
      await tester.tap(find.byKey(const ValueKey('rail-settings')));
      await tester.pumpAndSettle();
      expect(places.uri.path, '/settings');
      expect(find.byType(SegmentedButton<ThemeMode>), findsOneWidget);
      // All areas, on a laptop: the areas side by side, and a way to the
      // settings; the settings themselves are not repeated there.
      await tab(tester, HrCommon.allAreasTab);
      expect(find.byType(CardGrid), findsOneWidget);
      expect(find.byKey(const ValueKey('areas-settings')), findsOneWidget);
      expect(find.byType(SegmentedButton<ThemeMode>), findsNothing);
    });

    testWidgets('a phone keeps the settings at the end of All areas', (tester) async {
      await pump(tester, size: phone);
      expect(find.byType(NavigationBar), findsOneWidget);
      await tab(tester, HrCommon.allAreasTab);
      expect(find.byType(CardGrid), findsNothing);
      await tester.scrollUntilVisible(
        find.byType(SegmentedButton<ThemeMode>),
        300,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.byType(SegmentedButton<ThemeMode>), findsOneWidget);
    });

    testWidgets('Home sets out getting set up beside what is waiting', (tester) async {
      await pump(tester, core: await team());
      for (var i = 0; i < 5; i++) {
        expect(find.byKey(ValueKey('setup-$i')), findsOneWidget);
      }
      // People are there: that step is done.
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('setup-4')),
          matching: find.text(HrCommon.setupDone.en),
        ),
        findsOneWidget,
      );
      final waiting = tester.getRect(find.byKey(const ValueKey('home-people')));
      final setup = tester.getRect(find.byKey(const ValueKey('setup-0')));
      expect(setup.left, greaterThan(waiting.right));
    });
  });

  group('addresses and titles', () {
    testWidgets('each page has its address; the browser can ask for one', (tester) async {
      final (core, places) = await pump(tester, core: await team());
      expect(places.uri.path, '/');
      expect(places.title, 'Home · Dutiva HR');
      await tab(tester, HrCommon.people);
      expect(places.uri.path, '/people');
      await tester.tap(find.text('Ada Lovelace'));
      await tester.pumpAndSettle();
      final ada = (await core.people()).firstWhere((p) => p.name == 'Ada Lovelace');
      expect(places.uri.path, '/people/${ada.id}');
      expect(places.title, 'Ada Lovelace · People · Dutiva HR');
      // A link to a case opens it on Cases.
      final kase = (await core.cases()).single;
      places.go(Uri(path: '/cases/${kase.id}'));
      await tester.pumpAndSettle();
      expect(places.uri.path, '/cases/${kase.id}');
      expect(find.text(HrRecords.notes.en), findsOneWidget);
      // Back to the person (the browser's Back): the page People still holds.
      places.go(Uri(path: '/people/${ada.id}'));
      await tester.pumpAndSettle();
      expect(places.uri.path, '/people/${ada.id}');
      // An area by its address, and an address no page has: nothing moves.
      places.go(Uri(path: '/analytics'));
      await tester.pumpAndSettle();
      expect(places.title, 'Analytics · Dutiva HR');
      places.go(Uri(path: '/nowhere'));
      await tester.pumpAndSettle();
      expect(places.uri.path, '/analytics');
    });

    testWidgets('a link opened before signing in waits for the workspace', (tester) async {
      final core = await team();
      final kase = (await core.cases()).single;
      // The browser opens on the case's address.
      tester.binding.platformDispatcher.defaultRouteNameTestValue = '/cases/${kase.id}';
      addTearDown(tester.binding.platformDispatcher.clearDefaultRouteNameTestValue);
      final places = Places();
      tester.view.physicalSize = laptop;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      core.agentChosen = true;
      final w = Workspace(core, models: FakeDeviceModels());
      await w.load();
      await tester.pumpWidget(HrApp(boot: Future.value(w), prefs: Prefs(), places: places));
      await tester.pumpAndSettle();
      expect(places.uri.path, '/cases/${kase.id}');
      expect(find.text('Accommodation request'), findsWidgets);
    });
  });

  group('the keyboard', () {
    testWidgets('Escape goes back, or leaves a text field first', (tester) async {
      final (_, places) = await pump(tester);
      await tab(tester, HrCommon.allAreasTab);
      await tester.tap(find.text(HrCompliance.tasks.en));
      await tester.pumpAndSettle();
      expect(places.uri.path, '/tasks');
      await keys(tester, const [], LogicalKeyboardKey.escape);
      expect(places.uri.path, '/areas');
      // In a field, Escape leaves the field and stays on the page.
      await tab(tester, HrCommon.people);
      await tester.tap(find.byKey(const ValueKey('add-person')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('person-name')));
      await tester.pumpAndSettle();
      await keys(tester, const [], LogicalKeyboardKey.escape);
      expect(find.byKey(const ValueKey('person-name')), findsOneWidget);
      await keys(tester, const [], LogicalKeyboardKey.escape);
      expect(find.byKey(const ValueKey('person-name')), findsNothing);
    });

    testWidgets('Ctrl+K finds a person and opens them; Alt or Ctrl and a digit switch', (
      tester,
    ) async {
      final (core, places) = await pump(tester, core: await team());
      await keys(tester, [LogicalKeyboardKey.controlLeft], LogicalKeyboardKey.keyK);
      expect(find.byKey(const ValueKey('quick-find-field')), findsOneWidget);
      await tester.enterText(find.byKey(const ValueKey('quick-find-field')), 'grace');
      await tester.testTextInput.receiveAction(TextInputAction.go);
      await tester.pumpAndSettle();
      final grace = (await core.people()).firstWhere((p) => p.name == 'Grace Hopper');
      expect(places.uri.path, '/people/${grace.id}');
      await keys(tester, [LogicalKeyboardKey.controlLeft], LogicalKeyboardKey.digit4);
      expect(places.uri.path, '/cases');
    });

    testWidgets('Page Down and End move the page the keyboard is on', (tester) async {
      await pump(tester);
      await tab(tester, HrCommon.allAreasTab);
      final list = find.byType(Scrollable).first;
      final position = tester.state<ScrollableState>(list).position;
      expect(position.pixels, 0);
      await keys(tester, const [], LogicalKeyboardKey.pageDown);
      expect(position.pixels, greaterThan(0));
      await keys(tester, const [], LogicalKeyboardKey.end);
      expect(position.pixels, position.maxScrollExtent);
      await keys(tester, const [], LogicalKeyboardKey.home);
      expect(position.pixels, 0);
    });

    testWidgets('text on a page can be selected', (tester) async {
      await pump(tester);
      expect(find.byType(SelectionArea), findsWidgets);
    });
  });

  group('lists beside what they open', () {
    testWidgets('a person opens beside the people; the next one replaces them', (tester) async {
      final (core, places) = await pump(tester, core: await team());
      await tab(tester, HrCommon.people);
      expect(find.text(HrCommon.pickPerson.en), findsOneWidget);
      await tester.tap(find.text('Ada Lovelace'));
      await tester.pumpAndSettle();
      expect(find.byType(TwoPanes), findsOneWidget);
      expect(find.text('Grace Hopper'), findsOneWidget);
      await tester.tap(find.text('Grace Hopper'));
      await tester.pumpAndSettle();
      final grace = (await core.people()).firstWhere((p) => p.name == 'Grace Hopper');
      expect(places.uri.path, '/people/${grace.id}');
      // Back goes to the list, not to Ada: Grace replaced her.
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(places.uri.path, '/people');
    });

    testWidgets('a change shows Discard; Save keeps the person open', (tester) async {
      final (core, _) = await pump(tester, core: await team());
      await tab(tester, HrCommon.people);
      await tester.tap(find.text('Ada Lovelace'));
      await tester.pumpAndSettle();
      expect(find.text(HrCommon.discard.en), findsNothing);
      await tester.enterText(find.byKey(const ValueKey('person-name')), 'Ada King');
      await tester.pump();
      expect(find.text(HrCommon.discard.en), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('save-person')));
      await tester.pumpAndSettle();
      expect(core.asked, contains('save person Ada King'));
      expect(find.text(HrCommon.saved.en), findsOneWidget);
      expect(find.byKey(const ValueKey('person-name')), findsOneWidget);
    });

    testWidgets('a date is typed, and read back in words', (tester) async {
      await pump(tester, core: await team());
      await tab(tester, HrCommon.people);
      await tester.tap(find.text('Ada Lovelace'));
      await tester.pumpAndSettle();
      final start = find.widgetWithText(TextField, HrRecords.startDate.en);
      await tester.enterText(start, '2026-02-30');
      await tester.pump();
      expect(find.text(FrameText.dateInvalid.en), findsOneWidget);
      await tester.enterText(start, '2026-03-02');
      await tester.pump();
      expect(find.text('Mar 2, 2026'), findsOneWidget);
    });
  });

  group('areas', () {
    testWidgets('the library finds a template by words and by jurisdiction', (tester) async {
      final (_, places) = await pump(tester);
      places.go(Uri(path: '/documents/library'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('template-T06')), findsOneWidget);
      await tester.enterText(find.byKey(const ValueKey('library-find')), 'warning');
      await tester.pump();
      expect(find.byKey(const ValueKey('template-T06')), findsOneWidget);
      await tester.enterText(find.byKey(const ValueKey('library-find')), 'severance');
      await tester.pump();
      expect(find.byKey(const ValueKey('template-T06')), findsNothing);
      expect(find.text(HrDocuments.libraryNone.en), findsOneWidget);
    });
  });

  group('the lock on a computer', () {
    testWidgets('worded for the computer; only the switch starts it, after asking', (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.windows;
      var enrolled = 0;
      fakeDevice(const []);
      hrEnroll = (_) async {
        enrolled++;
        return true;
      };
      await pump(tester);
      await tester.tap(find.byKey(const ValueKey('rail-settings')));
      await tester.pumpAndSettle();
      expect(find.text(LockText.switchComputer.en), findsOneWidget);
      // A click on the row's words does nothing.
      await tester.tap(find.text(LockText.switchComputer.en));
      await tester.pumpAndSettle();
      expect(find.text(LockText.beforeTitle.en), findsNothing);
      // The switch asks first; Not now leaves it off, nothing made.
      await tester.tap(find.byKey(const ValueKey('lock-switch')));
      await tester.pumpAndSettle();
      expect(find.text(LockText.beforeTitle.en), findsOneWidget);
      await tester.tap(find.text(LockText.beforeNot.en));
      await tester.pumpAndSettle();
      expect(enrolled, 0);
      await tester.tap(find.byKey(const ValueKey('lock-switch')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('lock-go')));
      await tester.pumpAndSettle();
      expect(enrolled, 1);
      debugDefaultTargetPlatformOverride = null;
    });
  });

  group('Ellis on a computer', () {
    HrAdvisorMessage said(String role, String content) => HrAdvisorMessage(
      role: role,
      content: content,
      legalBasis: const [],
      notes: const [],
      professionalReview: false,
      cutShort: false,
    );

    testWidgets('Enter sends, Shift+Enter adds a line, and the reply sits beside the list', (
      tester,
    ) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
      final (core, places) = await pump(tester);
      await tab(tester, HrCommon.advisor);
      expect(places.uri.path, '/ellis');
      await tester.tap(find.byKey(const ValueKey('new-conversation')));
      await tester.pumpAndSettle();
      expect(places.uri.path, '/ellis/new');
      await tester.tap(find.byKey(const ValueKey('advisor-input')));
      await tester.enterText(find.byKey(const ValueKey('advisor-input')), 'Notice in Ontario?');
      await keys(tester, const [LogicalKeyboardKey.shiftLeft], LogicalKeyboardKey.enter);
      expect(core.sentToServer, isEmpty);
      await keys(tester, const [], LogicalKeyboardKey.enter);
      expect(core.sentToServer, ['Notice in Ontario?']);
      // The conversation takes its address and its name; the list keeps it.
      expect(places.uri.path, startsWith('/ellis/conv-'));
      expect(find.byKey(const ValueKey('conversation-title')), findsOneWidget);
      expect(find.text('Eight weeks for eight years.'), findsOneWidget);
      expect(find.byKey(const ValueKey('reply-copy')), findsOneWidget);
      expect(find.text('Notice in Ontario?'), findsWidgets);
      debugDefaultTargetPlatformOverride = null;
    });

    testWidgets('a conversation is renamed and deleted from its menu', (tester) async {
      final core = FakeCore(signedIn: 'owner@maple.ca', organization: 'Maple Bakery');
      core.threads['conv-1'] = [
        said('user', 'Notice in Ontario?'),
        said('assistant', 'Eight weeks.'),
      ];
      final (_, places) = await pump(tester, core: core);
      places.go(Uri(path: '/ellis/conv-1'));
      await tester.pumpAndSettle();
      expect(find.text('Eight weeks.'), findsOneWidget);
      // Rename from the conversation's own menu.
      await tester.tap(find.byKey(const ValueKey('conversation-more')));
      await tester.pumpAndSettle();
      await tester.tap(find.text(HrAdvisor.rename.en).last);
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const ValueKey('rename-field')), 'x' * 81);
      await tester.tap(find.byKey(const ValueKey('rename-save')));
      await tester.pumpAndSettle();
      expect(find.text(HrAdvisor.titleTooLong.en), findsOneWidget);
      await tester.enterText(find.byKey(const ValueKey('rename-field')), 'Notice periods');
      await tester.tap(find.byKey(const ValueKey('rename-save')));
      await tester.pumpAndSettle();
      expect(core.titles['conv-1'], 'Notice periods');
      expect(find.text('Notice periods'), findsWidgets);
      // Delete from the list's menu: asked first, then gone, and the
      // conversation beside it closes.
      await tester.tap(find.byKey(const ValueKey('thread-more-conv-1')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('thread-delete')));
      await tester.pumpAndSettle();
      expect(find.text('Delete “Notice periods”?'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('delete-confirm')));
      await tester.pumpAndSettle();
      expect(core.threads, isEmpty);
      expect(places.uri.path, '/ellis');
      expect(find.text(HrAdvisor.noConversations.en), findsOneWidget);
    });

    testWidgets('past ten conversations, a box finds one', (tester) async {
      final core = FakeCore(signedIn: 'owner@maple.ca', organization: 'Maple Bakery');
      for (var i = 0; i < 12; i++) {
        core.threads['conv-$i'] = [said('user', i == 7 ? 'Overtime in Quebec' : 'Question $i')];
      }
      await pump(tester, core: core);
      await tab(tester, HrCommon.advisor);
      await tester.enterText(find.byKey(const ValueKey('find-conversation')), 'overtime');
      await tester.pumpAndSettle();
      expect(find.text('Overtime in Quebec'), findsOneWidget);
      expect(find.text('Question 1'), findsNothing);
      await tester.enterText(find.byKey(const ValueKey('find-conversation')), 'nothing like it');
      await tester.pumpAndSettle();
      expect(find.text(HrAdvisor.noneFound.en), findsOneWidget);
    });

    testWidgets('Ellis has addresses, and an old Advisor link still lands', (tester) async {
      final (_, places) = await pump(tester);
      places.go(Uri(path: '/advisor'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('new-conversation')), findsOneWidget);
      places.go(Uri(path: '/hart'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('new-conversation')), findsOneWidget);
      places.go(Uri(path: '/ellis/estimates'));
      await tester.pumpAndSettle();
      expect(places.uri.path, '/ellis/estimates');
      expect(places.title, '${HrAdvisor.estimates.en} · Ellis · Dutiva HR');
      places.go(Uri(path: '/ellis/device'));
      await tester.pumpAndSettle();
      expect(find.text(HrAdvisor.safetyNote.en), findsOneWidget);
    });
  });
}
