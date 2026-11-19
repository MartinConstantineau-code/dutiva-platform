// Reminders on You (the web's, reminders.rs): the browser subscribes when
// the first one turns on, the rhythm saves through the core, both off
// forget the address, and every refusal says why, in both languages.

import 'package:dutiva_bridge/dutiva_bridge.dart';
import 'package:dutiva_design/wellness.dart';
import 'package:dutiva_l10n/wellness.dart';
import 'package:dutiva_wellness/push_offer.dart';
import 'package:dutiva_wellness/reminders_card.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fake_core.dart';

class _Push implements PushOffer {
  _Push({this.supported = true, this.allow = true});
  @override
  final bool supported;
  final bool allow;
  int subscriptions = 0;
  int unsubscribed = 0;

  /// This browser holds a subscription (another browser may have made
  /// the server's).
  bool holds = false;

  /// What the push service does with a subscription: throws, as the
  /// browser's promise rejects.
  Object? rejects;

  @override
  bool get configured => true;

  @override
  bool get denied => !allow;

  @override
  Future<(String, String, String)?> subscribe() async {
    if (!allow) return null;
    if (rejects case final e?) throw e;
    subscriptions++;
    holds = true;
    return ('https://push.example/a', 'BPk', 'au');
  }

  @override
  Future<bool> subscribed() async => holds;

  @override
  Future<String?> unsubscribe() async {
    unsubscribed++;
    holds = false;
    return 'https://push.example/a';
  }
}

Future<void> pumpCard(
  WidgetTester tester,
  FakeCore core,
  PushOffer push, {
  String lang = 'en',
  bool inBrowser = true,
}) async {
  tester.view.physicalSize = const Size(500, 1400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      theme: wellnessTheme(WellnessTokens.light, Brightness.light),
      locale: Locale(lang),
      supportedLocales: const [Locale('en'), Locale('fr')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      home: Scaffold(
        body: SingleChildScrollView(
          child: RemindersCard(
            core: core,
            offer: push,
            inBrowser: inBrowser,
            today: () => DateTime(2026, 11, 18),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('the first one on subscribes this browser; the rhythm saves; both off forget it', (
    tester,
  ) async {
    final core = FakeCore();
    final push = _Push();
    await pumpCard(tester, core, push);
    expect(find.text(WellnessReminders.title.en), findsOneWidget);
    // Off: no time or days yet.
    expect(find.byKey(const ValueKey('reminders-time')), findsNothing);

    await tester.tap(find.byKey(const ValueKey('reminders-checkin')));
    await tester.pumpAndSettle();
    expect(push.subscriptions, 1);
    expect(core.pushEndpoints, ['https://push.example/a']);
    expect(core.reminders.checkin, isTrue);
    expect(find.text('19:30'), findsOneWidget);

    // Sunday off; the last day can never be turned off.
    await tester.tap(find.byKey(const ValueKey('reminders-day-6')));
    await tester.pumpAndSettle();
    expect(core.reminders.days, 63);

    // A quiet week, then resumed.
    await tester.tap(find.byKey(const ValueKey('reminders-quiet')));
    await tester.pumpAndSettle();
    expect(core.reminders.quietUntil, '2026-11-25');
    expect(find.text('Quiet until 2026-11-25 — resume'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('reminders-quiet')));
    await tester.pumpAndSettle();
    expect(core.reminders.quietUntil, isNull);

    // Habits on too: no second subscription.
    await tester.tap(find.byKey(const ValueKey('reminders-habits')));
    await tester.pumpAndSettle();
    expect(push.subscriptions, 1);

    // Both off: the address is forgotten.
    await tester.tap(find.byKey(const ValueKey('reminders-checkin')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('reminders-habits')));
    await tester.pumpAndSettle();
    expect(push.unsubscribed, 1);
    expect(core.pushEndpoints, isEmpty);
    expect(find.byKey(const ValueKey('reminders-time')), findsNothing);
  });

  testWidgets('a second browser, reminders already on: a change subscribes it too', (tester) async {
    final core = FakeCore()
      ..reminders = const ReminderPrefs(
        checkin: true,
        habits: false,
        timeLocal: '07:00',
        days: 127,
      );
    final push = _Push();
    await pumpCard(tester, core, push);
    expect(push.subscriptions, 0);
    await tester.tap(find.byKey(const ValueKey('reminders-habits')));
    await tester.pumpAndSettle();
    expect(push.subscriptions, 1);
    expect(core.pushEndpoints, ['https://push.example/a']);
    expect(core.reminders.habits, isTrue);
    // This browser holds it now: the next change asks nothing more.
    await tester.tap(find.byKey(const ValueKey('reminders-day-6')));
    await tester.pumpAndSettle();
    expect(push.subscriptions, 1);
  });

  testWidgets('the push service refusing: the save error, nothing saved', (tester) async {
    final core = FakeCore();
    final push = _Push()..rejects = StateError('AbortError: push service error');
    await pumpCard(tester, core, push);
    await tester.tap(find.byKey(const ValueKey('reminders-checkin')));
    await tester.pumpAndSettle();
    expect(find.text(WellnessReminders.saveError.en), findsOneWidget);
    expect(core.reminders.checkin, isFalse);
    expect(core.pushEndpoints, isEmpty);
  });

  testWidgets('one day left stays chosen', (tester) async {
    final core = FakeCore()
      ..reminders = const ReminderPrefs(checkin: true, habits: false, timeLocal: '07:00', days: 1);
    await pumpCard(tester, core, _Push());
    await tester.tap(find.byKey(const ValueKey('reminders-day-0')));
    await tester.pumpAndSettle();
    expect(core.reminders.days, 1);
  });

  testWidgets('notifications blocked: nothing saved, and how to allow them', (tester) async {
    final core = FakeCore();
    await pumpCard(tester, core, _Push(allow: false));
    await tester.tap(find.byKey(const ValueKey('reminders-checkin')));
    await tester.pumpAndSettle();
    expect(core.reminders.checkin, isFalse);
    expect(find.text(WellnessReminders.denied.en), findsOneWidget);
  });

  testWidgets('offline: the save error, and nothing changes', (tester) async {
    final core = FakeCore();
    await pumpCard(tester, core, _Push());
    core.offline = true;
    await tester.tap(find.byKey(const ValueKey('reminders-checkin')));
    await tester.pumpAndSettle();
    expect(find.text(WellnessReminders.saveError.en), findsOneWidget);
    expect(core.reminders.checkin, isFalse);
  });

  testWidgets('a browser that can’t: the web’s line; a device: nothing', (tester) async {
    await pumpCard(tester, FakeCore(), _Push(supported: false));
    expect(find.text(WellnessReminders.unsupported.en), findsOneWidget);
    await pumpCard(tester, FakeCore(), _Push(supported: false), inBrowser: false);
    expect(find.byKey(const ValueKey('reminders')), findsNothing);
  });

  testWidgets('in French', (tester) async {
    final core = FakeCore()
      ..reminders = const ReminderPrefs(
        checkin: true,
        habits: false,
        timeLocal: '07:00',
        days: 127,
      );
    await pumpCard(tester, core, _Push(), lang: 'fr');
    expect(find.text(WellnessReminders.title.fr), findsOneWidget);
    expect(find.text('Lu'), findsOneWidget);
    expect(find.text(WellnessReminders.quiet.fr), findsOneWidget);
  });
}
