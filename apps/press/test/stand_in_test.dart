// The testing build (no server set): the app opens on the stand-in core,
// signed in and empty, under a notice that never goes; what only the
// server can answer says it is not in this build.

import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:dutiva_l10n/press.dart';
import 'package:dutiva_press/app.dart';
import 'package:dutiva_press/core_port.dart';
import 'package:dutiva_press/local_core.dart';
import 'package:dutiva_press/workspace.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

const phone = Size(390, 844);
const laptop = Size(1280, 800);

Finder key(String k) => find.byKey(ValueKey(k));
String w(Msg m, bool french) => french ? m.fr : m.en;

Future<Workspace> pumpStandIn(
  WidgetTester tester, {
  Size size = phone,
  bool french = false,
  ThemeMode theme = ThemeMode.light,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final workspace = await openStandIn();
  await tester.pumpWidget(
    PressApp(
      boot: Future.value(workspace),
      prefs: Prefs(locale: french ? supportedLocales.last : null, themeMode: theme),
      testing: true,
    ),
  );
  await tester.pumpAndSettle();
  return workspace;
}

Future<void> tap(WidgetTester tester, String k) async {
  final f = key(k);
  if (f.evaluate().isEmpty) {
    // Lazily built rows: look further down.
    await tester.scrollUntilVisible(f, 200, scrollable: find.byType(Scrollable).first);
  }
  await tester.ensureVisible(f);
  await tester.pumpAndSettle();
  await tester.tap(f);
  await tester.pumpAndSettle();
}

Future<void> nameOrganization(WidgetTester tester) async {
  await tester.enterText(key('org-name'), 'Tryout');
  await tap(tester, 'create-org');
}

void main() {
  for (final size in [phone, laptop]) {
    for (final french in [false, true]) {
      for (final theme in [ThemeMode.light, ThemeMode.dark]) {
        final name =
            '${size == phone ? 'phone' : 'laptop'}, ${french ? 'French' : 'English'}, '
            '${theme.name}';
        testWidgets('opens past sign-in, empty, under the notice ($name)', (tester) async {
          final w0 = await pumpStandIn(tester, size: size, french: french, theme: theme);
          expect(find.text(w(PressCommon.signInTitle, french)), findsNothing);
          expect(key('testing-notice'), findsOneWidget);
          expect(find.text(w(PressCommon.testingNotice, french)), findsOneWidget);
          // Where a freshly signed-in person lands: naming their organization.
          expect(w0.stage, Stage.needsOrganization);
          expect(find.text(w(PressCommon.doorTitle, french)), findsOneWidget);
          await nameOrganization(tester);
          expect(w0.stage, Stage.ready);
          expect([...w0.campaigns, ...w0.contacts, ...w0.releases, ...w0.mentions], isEmpty);
          expect(w0.email, localTester);
          // At work, and the notice is still there.
          expect(find.text(w(PressCommon.desk, french)), findsWidgets);
          expect(find.text(w(PressCommon.testingNotice, french)), findsOneWidget);
          expect(tester.takeException(), isNull);
        });
      }
    }
  }

  test('the stand-in starts empty and invents nothing the server would answer', () async {
    final core = LocalCore.standIn();
    expect(await core.signedInEmail(), localTester);
    expect(await core.memberships(), isEmpty);
    await core.createOrganization('Tryout');
    for (final list in [
      await core.campaigns(),
      await core.content(),
      await core.releases(),
      await core.contacts(),
      await core.mentions(),
      await core.suggestions(),
      await core.paigeThreads(),
    ]) {
      expect(list, isEmpty);
    }
    Future<void> refused(Future<Object?> Function() call) =>
        expectLater(call(), throwsA(notInThisBuild));
    await refused(() => core.paigeSend(null, 'Hello', 'en'));
    await refused(() => core.paigeLocalTurn(null, 'Hello', 'en'));
    await refused(() => core.monthSummary('2026-11', '2026-11-24', 'en'));
    await refused(() => core.writeRelease('An opening', 'Facts'));
    await refused(() => core.fetchMeta('https://example.com/story'));
    await refused(() => core.runSweep('sync-feeds'));
    await refused(() => core.verifyCode(localTester, '123456'));
    expect(await core.newsroomUrl('en', null), isNull);
  });

  testWidgets('signing out opens a fresh, empty stand-in', (tester) async {
    final w0 = await pumpStandIn(tester);
    await nameOrganization(tester);
    await w0.core.saveContact(
      const PressContact(id: '', name: 'Sam', beat: '', email: '', note: '', pendingSync: false),
    );
    await w0.changed();
    expect(w0.contacts, hasLength(1));
    await w0.signOut();
    await tester.pumpAndSettle();
    expect(w0.stage, Stage.needsOrganization);
    expect(w0.email, localTester);
    expect(await w0.core.contacts(), isEmpty);
    expect(find.text(PressCommon.signInTitle.en), findsNothing);
    expect(find.text(PressCommon.doorTitle.en), findsOneWidget);
  });

  testWidgets('Paige says she is not in this build, and answers nothing', (tester) async {
    await pumpStandIn(tester);
    await nameOrganization(tester);
    await tap(tester, 'open-paige');
    await tap(tester, 'paige-new');
    await tester.enterText(key('paige-text'), 'Who should I pitch?');
    await tap(tester, 'paige-send');
    expect(find.text(PressCommon.testingUnavailable.en), findsOneWidget);
  });
  testWidgets('the look while closed says it is not in this build', (tester) async {
    await pumpStandIn(tester);
    await nameOrganization(tester);
    await tap(tester, 'open-settings');
    await tester.scrollUntilVisible(
      key('background-look'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    expect(tester.widget<SwitchListTile>(key('background-look')).onChanged, isNull);
    expect(find.text(PressCommon.testingUnavailable.en), findsOneWidget);
    expect(key('tell-waiting'), findsNothing);
  });
}
