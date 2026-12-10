// Sensory and access in HR (ADR-0017, decision 4): the shared settings,
// kept on the device, applied at the root, and what Home does with hide
// counts and focus.

import 'package:dutiva_access/dutiva_access.dart';
import 'package:dutiva_hr/app.dart';
import 'package:dutiva_hr/core_port.dart' show HrNotification, HrPerson;
import 'package:dutiva_hr/workspace.dart';
import 'package:dutiva_l10n/hr.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'fake_core.dart';

Future<(Prefs, List<String>)> pumpHr(
  WidgetTester tester, {
  Set<AccessSetting> on = const {},
  bool french = false,
  ThemeMode theme = ThemeMode.light,
}) async {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  hrLockSupported = () async => false;
  addTearDown(() => hrLockSupported = () async => false);
  final kept = {for (final s in on) s.key(prefsApp): 'on'};
  final written = <String>[];
  final prefs = Prefs.fromStored(
    language: french ? 'fr' : null,
    theme: theme.name,
    access: AccessSettings.fromStored((k) => kept[k], prefsApp),
    write: (k, v) async => written.add('$k=$v'),
  );
  final core = FakeCore(signedIn: 'owner@maple.ca', organization: 'Maple Bakery')
    ..agentChosen = true
    ..notes.add(
      const HrNotification(
        id: 'n1',
        kind: 'signing_completed',
        titleEn: 'Offer letter signed',
        titleFr: 'Lettre d’offre signée',
      ),
    );
  await core.savePerson(
    const HrPerson(
      id: '',
      name: 'Ada Lovelace',
      jurisdiction: 'Ontario',
      status: 'active',
      pendingSync: false,
    ),
  );
  final w = Workspace(core, models: FakeDeviceModels());
  await w.load();
  await tester.pumpWidget(HrApp(boot: Future.value(w), prefs: prefs));
  await tester.pumpAndSettle();
  return (prefs, written);
}

void main() {
  testWidgets('turned on in Settings and kept; Home says it in words', (tester) async {
    final (prefs, written) = await pumpHr(tester);
    await tester.tap(find.byKey(const ValueKey('home-reference')));
    await tester.pumpAndSettle();
    expect(find.text('1 person'), findsOneWidget);
    expect(find.text('1'), findsOneWidget);
    await tester.tap(find.text(HrCommon.allAreas.en).last);
    await tester.pumpAndSettle();
    final hide = find.byKey(const ValueKey('access-hide_counts'));
    await tester.scrollUntilVisible(hide, 200, scrollable: find.byType(Scrollable).first);
    await tester.ensureVisible(hide);
    await tester.pumpAndSettle();
    expect(find.text(HrCommon.hideCountsHint.en), findsOneWidget);
    await tester.tap(hide);
    await tester.pumpAndSettle();
    expect(prefs.access.hideCounts, isTrue);
    expect(written, ['hr.hide_counts=on']);
    await tester.tap(find.text(HrCommon.home.en).last);
    await tester.pumpAndSettle();
    // Words, and a dot on the bell instead of its number.
    expect(find.text('1 person'), findsNothing);
    expect(find.text(HrCommon.people.en), findsWidgets);
    expect(find.text('1'), findsNothing);
  });

  testWidgets('focus keeps Home to the tasks that are due, in French and dark', (tester) async {
    await pumpHr(tester, on: {AccessSetting.focusMode}, french: true, theme: ThemeMode.dark);
    expect(find.text(HrCommon.focusNothing.fr), findsOneWidget);
    expect(find.byKey(const ValueKey('home-people')), findsNothing);
    expect(find.text(HrCommon.setupTitle.fr), findsNothing);
  });

  testWidgets('larger text, reduce motion and reading type apply at the root', (tester) async {
    await pumpHr(
      tester,
      on: {AccessSetting.largerText, AccessSetting.reduceMotion, AccessSetting.readingType},
    );
    final context = tester.element(find.text(HrCommon.homeTitle.en).first);
    final media = MediaQuery.of(context);
    expect(media.textScaler.scale(10), closeTo(12.5, 0.001));
    expect(media.disableAnimations, isTrue);
    expect(Theme.of(context).textTheme.bodyMedium!.letterSpacing, greaterThan(0));
    expect(AccessScope.of(context).largerText, isTrue);
  });

  testWidgets('low stimulation quiets taps and shadows', (tester) async {
    await pumpHr(tester, on: {AccessSetting.lowStimulation});
    final theme = Theme.of(tester.element(find.text(HrCommon.homeTitle.en).first));
    expect(theme.splashFactory, NoSplash.splashFactory);
    expect(theme.shadowColor, Colors.transparent);
  });
}
