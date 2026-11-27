// The testing build (no server set): the app opens on the stand-in core,
// signed in and empty, under a notice that never goes; what only the
// server can answer says it is not in this build.

import 'dart:typed_data';

import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:dutiva_l10n/sentinel.dart';
import 'package:dutiva_sentinel/app.dart';
import 'package:dutiva_sentinel/core_port.dart';
import 'package:dutiva_sentinel/local_core.dart';
import 'package:dutiva_sentinel/workspace.dart';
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
    SentinelApp(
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
          expect(find.text(w(SentinelCommon.signInTitle, french)), findsNothing);
          expect(key('testing-notice'), findsOneWidget);
          expect(find.text(w(SentinelCommon.testingNotice, french)), findsOneWidget);
          // Where a freshly signed-in person lands: naming their organization.
          expect(w0.stage, Stage.needsOrganization);
          expect(find.text(w(SentinelCommon.doorTitle, french)), findsOneWidget);
          await nameOrganization(tester);
          expect(w0.stage, Stage.ready);
          expect([...w0.assets, ...w0.checks, ...w0.findings, ...w0.riskAccepts], isEmpty);
          expect(w0.email, localTester);
          // At work, and the notice is still there.
          expect(find.text(w(SentinelCommon.watch, french)), findsWidgets);
          expect(find.text(w(SentinelCommon.testingNotice, french)), findsOneWidget);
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
      await core.assets(),
      await core.checks(),
      await core.findings(),
      await core.suggestions(),
      await core.controls('cybersecure_ca'),
      await core.postureMarks(),
      await core.sweepRuns(),
      await core.probeRuns(),
      await core.vigilThreads(),
    ]) {
      expect(list, isEmpty);
    }
    Future<void> refused(Future<Object?> Function() call) =>
        expectLater(call(), throwsA(notInThisBuild));
    // A scan, a probe, a proof, an imported report: the server's, never made up.
    await refused(() => core.runChecks());
    await refused(() => core.startVerification('a-1', 'dns_txt'));
    await refused(() => core.checkVerification('a-1'));
    await refused(() => core.importReport('scan.json', '{}'));
    await refused(() => core.triage('f-1', 'acknowledged', ''));
    await refused(() => core.vigilSend(null, 'Hello', 'en'));
    await refused(() => core.vigilLocalTurn(null, 'Hello', 'en'));
    await refused(() => core.invite('a@b.ca', 'member'));
    await refused(() => core.exportJson());
    await refused(() => core.verifyCode(localTester, '123456'));
    // An asset kept here stays unverified, its findings none.
    final id = await core.saveAsset(
      SentinelAsset(
        id: '',
        kind: 'domain',
        identifier: 'Example.com',
        verification: '',
        criticality: 'normal',
        stack: const [],
        probeMaxTier: 0,
        probePorts: Uint32List(0),
        internal: false,
        tags: const [],
        note: '',
        source: '',
        pendingSync: false,
      ),
    );
    final kept = (await core.assets()).single;
    expect((kept.id, kept.identifier, kept.verification), (id, 'example.com', 'unverified'));
    expect(await core.findings(), isEmpty);
  });

  testWidgets('signing out opens a fresh, empty stand-in', (tester) async {
    final w0 = await pumpStandIn(tester);
    await nameOrganization(tester);
    await w0.core.saveWatchItem(
      const SentinelWatchItem(
        id: '',
        kind: 'keyword',
        value: 'tryout',
        minSeverity: 'low',
        pendingSync: false,
      ),
    );
    await w0.changed();
    expect(w0.watchItems, hasLength(1));
    await w0.signOut();
    await tester.pumpAndSettle();
    expect(w0.stage, Stage.needsOrganization);
    expect(w0.email, localTester);
    expect(await w0.core.watchItems(), isEmpty);
    expect(find.text(SentinelCommon.signInTitle.en), findsNothing);
    expect(find.text(SentinelCommon.doorTitle.en), findsOneWidget);
  });

  testWidgets('a scan asked for says it is not in this build', (tester) async {
    final w0 = await pumpStandIn(tester);
    await nameOrganization(tester);
    await tap(tester, 'run-checks');
    expect(find.text(SentinelCommon.testingUnavailable.en), findsOneWidget);
    expect(w0.findings, isEmpty);
  });

  testWidgets('Vigil says he is not in this build, and answers nothing', (tester) async {
    await pumpStandIn(tester);
    await nameOrganization(tester);
    await tap(tester, 'open-vigil');
    await tap(tester, 'vigil-new');
    await tester.enterText(key('vigil-text'), 'Is DMARC set?');
    await tap(tester, 'vigil-send');
    expect(find.text(SentinelCommon.testingUnavailable.en), findsOneWidget);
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
    expect(find.text(SentinelCommon.testingUnavailable.en), findsOneWidget);
    expect(key('tell-waiting'), findsNothing);
  });
}
