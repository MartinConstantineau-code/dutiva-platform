// The app lock and the choices kept between visits: turned on from
// Settings (asking once), covering the app when it comes back from the
// background, a way out by signing out, and never over the public signing
// page. The device's check is a fake: the device decides in real use.

import 'package:dutiva_hr/app.dart';
import 'package:dutiva_hr/workspace.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:dutiva_l10n/hr.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'fake_core.dart';

/// The device's answers, in order; then true.
void fakeDevice(List<bool> answers, {bool supported = true}) {
  final left = [...answers];
  hrUnlock = (_) async => left.isEmpty || left.removeAt(0);
  // Turning the lock on asks the same device, from the same answers.
  hrEnroll = hrUnlock;
  hrLockSupported = () async => supported;
}

Future<(FakeCore, Prefs, List<String>)> pumpHr(
  WidgetTester tester, {
  bool lock = false,
  ThemeMode theme = ThemeMode.light,
  String? language,
  String? signToken,
}) async {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final written = <String>[];
  final prefs = Prefs.fromStored(
    theme: theme == ThemeMode.system ? null : theme.name,
    language: language,
    lock: lock,
    write: (k, v) async => written.add('$k=$v'),
  );
  final core = FakeCore(signedIn: 'owner@maple.ca', organization: 'Maple Bakery');
  final w = Workspace(core, models: FakeDeviceModels());
  await w.load();
  await tester.pumpWidget(HrApp(boot: Future.value(w), prefs: prefs, signToken: signToken));
  await tester.pumpAndSettle();
  return (core, prefs, written);
}

Future<void> background(WidgetTester tester) async {
  final binding = tester.binding;
  binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
  binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
  await tester.pump();
  binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
  binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
  await tester.pumpAndSettle();
}

Future<void> openSettings(WidgetTester tester) async {
  await tester.tap(find.text(HrCommon.allAreas.en).last);
  await tester.pumpAndSettle();
  await tester.scrollUntilVisible(
    find.byKey(const ValueKey('lock-switch')),
    200,
    scrollable: find.byType(Scrollable).first,
  );
  await tester.ensureVisible(find.byKey(const ValueKey('lock-switch')));
  await tester.pumpAndSettle();
}

void main() {
  tearDown(() => fakeDevice(const []));

  testWidgets('turned on from Settings it asks once, then covers the app on return', (
    tester,
  ) async {
    fakeDevice([false, true, false, true]);
    final (_, prefs, written) = await pumpHr(tester);
    expect(find.byKey(const ValueKey('app-locked')), findsNothing);
    await openSettings(tester);
    // The device says no: the lock stays off, so no one is locked out.
    await tester.tap(find.byKey(const ValueKey('lock-switch')));
    await tester.pumpAndSettle();
    expect(prefs.lock, isFalse);
    await tester.tap(find.byKey(const ValueKey('lock-switch')));
    await tester.pumpAndSettle();
    expect(prefs.lock, isTrue);
    expect(written, contains('$lockKey=on'));
    // Not at once; when the app comes back, until the device says yes.
    expect(find.byKey(const ValueKey('app-locked')), findsNothing);
    await background(tester);
    expect(find.byKey(const ValueKey('app-locked')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('app-lock-unlock')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('app-locked')), findsNothing);
  });

  testWidgets('kept on, it locks at launch; signing out is the way out, asked first', (
    tester,
  ) async {
    fakeDevice([false, false]);
    final (core, prefs, written) = await pumpHr(tester, lock: true);
    expect(find.byKey(const ValueKey('app-locked')), findsOneWidget);
    expect(find.text(HrCommon.locked.en), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('app-lock-sign-out')));
    await tester.pumpAndSettle();
    expect(find.text(HrAccess.signOutNote.en), findsOneWidget);
    await tester.tap(find.text(HrAccess.cancel.en));
    await tester.pumpAndSettle();
    expect(core.signedIn, isNotNull);
    await tester.tap(find.byKey(const ValueKey('app-lock-sign-out')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('app-lock-sign-out-yes')));
    await tester.pumpAndSettle();
    expect(core.asked, contains('sign out'));
    expect(prefs.lock, isFalse);
    expect(written, contains('$lockKey=null'));
    expect(find.byKey(const ValueKey('app-locked')), findsNothing);
  });

  testWidgets('the lock in French, dark, as kept', (tester) async {
    fakeDevice([false]);
    await pumpHr(tester, lock: true, theme: ThemeMode.dark, language: 'fr');
    expect(find.text(HrCommon.locked.fr), findsOneWidget);
    expect(find.text(HrCommon.unlock.fr), findsOneWidget);
    expect(find.text(HrAccess.signOut.fr), findsOneWidget);
  });

  testWidgets('a device that cannot verify the member shows no switch', (tester) async {
    fakeDevice(const [], supported: false);
    await pumpHr(tester);
    await tester.tap(find.text(HrCommon.allAreas.en).last);
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text(HrCommon.theme.en),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.byKey(const ValueKey('lock-switch')), findsNothing);
  });

  testWidgets('the public signing page is never locked', (tester) async {
    fakeDevice([false]);
    await pumpHr(tester, lock: true, signToken: '6f1c1f9e-3b55-4d8a-9a52-0c7d1f0d4a99');
    expect(find.byKey(const ValueKey('app-locked')), findsNothing);
  });

  testWidgets('language and theme are kept, and read back', (tester) async {
    fakeDevice(const []);
    final (_, prefs, written) = await pumpHr(tester, language: 'fr', theme: ThemeMode.dark);
    expect(prefs.locale, supportedLocales.last);
    expect(prefs.themeMode, ThemeMode.dark);
    await prefs.setLocale(null);
    await prefs.setThemeMode(ThemeMode.light);
    expect(written, ['$languageKey=null', '$themeKey=light']);
    final back = Prefs.fromStored(theme: 'sepia', language: 'de', write: (_, _) async {});
    expect((back.themeMode, back.locale), (ThemeMode.system, null));
  });
}
