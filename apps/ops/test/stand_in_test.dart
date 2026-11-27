// The testing build (no server set): the app opens on the stand-in core,
// signed in and empty, under a notice that never goes; what only the
// server can answer says it is not in this build.

import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:dutiva_l10n/ops.dart';
import 'package:dutiva_ops/app.dart';
import 'package:dutiva_ops/core_port.dart';
import 'package:dutiva_ops/local_core.dart';
import 'package:dutiva_ops/workspace.dart';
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
    OpsApp(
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
          expect(find.text(w(OpsCommon.signInTitle, french)), findsNothing);
          expect(key('testing-notice'), findsOneWidget);
          expect(find.text(w(OpsCommon.testingNotice, french)), findsOneWidget);
          // Where a freshly signed-in person lands: naming their organization.
          expect(w0.stage, Stage.needsOrganization);
          expect(find.text(w(OpsCommon.doorTitle, french)), findsOneWidget);
          await nameOrganization(tester);
          expect(w0.stage, Stage.ready);
          expect(w0.isEmpty, isTrue);
          expect(w0.email, localTester);
          // At work, and the notice is still there.
          expect(find.text(w(OpsCommon.home, french)), findsWidgets);
          expect(find.text(w(OpsCommon.testingNotice, french)), findsOneWidget);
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
      await core.companies(),
      await core.contacts(),
      await core.tasks(),
      await core.documents(),
      await core.entities(),
      await core.notifications(),
      await core.helmThreads(),
      await core.helmInbox(),
    ]) {
      expect(list, isEmpty);
    }
    Future<void> refused(Future<Object?> Function() call) =>
        expectLater(call(), throwsA(notInThisBuild));
    await refused(() => core.helmSend(null, 'Hello', 'en'));
    await refused(() => core.helmLocalTurn(null, 'Hello', 'en'));
    await refused(() => core.helmSummary('overview', 'en'));
    await refused(() => core.invite('a@b.ca', 'member', const [], null));
    await refused(() => core.export('en'));
    await refused(() => core.exportCsv());
    await refused(() => core.deleteAccount());
    await refused(() => core.verifyCode(localTester, '123456'));
  });

  testWidgets('signing out opens a fresh, empty stand-in', (tester) async {
    final w0 = await pumpStandIn(tester);
    await nameOrganization(tester);
    await w0.core.saveCompany(
      const OpsCompany(
        id: '',
        name: 'Birch',
        domain: '',
        kind: 'customer',
        notesEn: '',
        notesFr: '',
        pendingSync: false,
      ),
    );
    await w0.changed();
    expect(w0.companies, hasLength(1));
    await w0.signOut();
    await tester.pumpAndSettle();
    expect(w0.stage, Stage.needsOrganization);
    expect(w0.email, localTester);
    expect(await w0.core.companies(), isEmpty);
    expect(find.text(OpsCommon.signInTitle.en), findsNothing);
    expect(find.text(OpsCommon.doorTitle.en), findsOneWidget);
  });

  testWidgets('the export says it is not in this build', (tester) async {
    await pumpStandIn(tester);
    await nameOrganization(tester);
    await tap(tester, 'open-settings');
    await tap(tester, 'export-json');
    expect(find.text(OpsCommon.testingUnavailable.en), findsOneWidget);
  });

  testWidgets('Helm says it is not in this build, and answers nothing', (tester) async {
    await pumpStandIn(tester);
    await nameOrganization(tester);
    await tap(tester, 'open-helm');
    await tap(tester, 'helm-new');
    await tester.enterText(key('helm-text'), 'What is due this week?');
    await tap(tester, 'helm-send');
    expect(find.text(OpsCommon.testingUnavailable.en), findsOneWidget);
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
    expect(find.text(OpsCommon.testingUnavailable.en), findsOneWidget);
    expect(key('tell-waiting'), findsNothing);
  });
}
