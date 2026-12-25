import 'dart:typed_data';

import 'package:dutiva_vault/dutiva_vault.dart';

import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoTabBar;
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:dutiva_l10n/sentinel.dart';
import 'package:dutiva_sentinel/app.dart';
import 'package:dutiva_files/dutiva_files.dart';
import 'package:dutiva_sentinel/core_port.dart';
import 'package:dutiva_sentinel/settings.dart' as settings;
import 'package:dutiva_sentinel/vigil.dart' show pickVigilFiles, vigilFilePicker;
import 'package:dutiva_sentinel/workspace.dart';
import 'package:dutiva_web/web_vault.dart'
    show VaultOpenElsewhere, WebVaultOpenFailure, WebVaultUnsupportedFailure;
import 'package:flutter/foundation.dart' show debugDefaultTargetPlatformOverride;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'fake_core.dart';

const phone = Size(390, 844);
const laptop = Size(1280, 800);

/// Pumps the app. By default someone is signed in, at an organization's
/// estate that is empty, as a new owner's is.
Future<FakeCore> pumpApp(
  WidgetTester tester, {
  Size size = phone,
  bool french = false,
  ThemeMode theme = ThemeMode.light,
  FakeCore? core,
  // Vigil's first-use question (ADR-0034) answered already, so Watch is
  // the one every other test reads.
  bool agentAsked = true,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final fake = core ?? FakeCore(signedIn: 'lee@maple.ca', organization: 'Maple Bakery');
  if (agentAsked) fake.agentChosen = true;
  final workspace = Workspace(
    fake,
    now: () => DateTime.utc(2026, 11, 23, 12),
    models: FakeDeviceModels(),
  );
  await workspace.load();
  await tester.pumpWidget(
    SentinelApp(
      boot: Future.value(workspace),
      prefs: Prefs(locale: french ? supportedLocales.last : null, themeMode: theme),
    ),
  );
  await tester.pumpAndSettle();
  return fake;
}

/// The words in English, or French.
String w(Msg m, {bool french = false}) => french ? m.fr : m.en;

Future<void> reach(WidgetTester tester, Finder f) async {
  FocusManager.instance.primaryFocus?.unfocus();
  await tester.pump();
  // Already there (a dialog's button, a field on screen): nothing to scroll.
  if (f.hitTestable().evaluate().isNotEmpty) return;
  // The pushed page's own list is the topmost one a person can touch, not a
  // field's and not the destination still underneath it.
  final list = find.byType(ListView).hitTestable().last;
  await tester.scrollUntilVisible(
    f,
    200,
    scrollable: find.descendant(of: list, matching: find.byType(Scrollable)).first,
    maxScrolls: 120,
  );
  await tester.pumpAndSettle();
}

Future<void> endOfPage(WidgetTester tester) async {
  final list = find.byType(ListView).hitTestable().last;
  final scrollable = tester.state<ScrollableState>(
    find.descendant(of: list, matching: find.byType(Scrollable)).first,
  );
  scrollable.position.jumpTo(scrollable.position.maxScrollExtent);
  await tester.pumpAndSettle();
}

Future<void> enter(WidgetTester tester, String key, String text) async {
  final f = find.byKey(ValueKey(key));
  await reach(tester, f);
  await tester.enterText(f, text);
}

Future<void> tap(WidgetTester tester, String key) async {
  final f = find.byKey(ValueKey(key));
  await reach(tester, f);
  await tester.tap(f);
  await tester.pumpAndSettle();
}

Future<void> goTo(WidgetTester tester, Msg tab, {bool french = false}) async {
  await tester.tap(find.text(w(tab, french: french)).last);
  await tester.pumpAndSettle();
}

/// An estate with something on every destination.
FakeCore busy({String role = 'owner'}) {
  final c = FakeCore(signedIn: 'lee@maple.ca', organization: 'Maple Bakery', role: role);
  c.assetList.add(
    SentinelAsset(
      id: 'a1',
      kind: 'domain',
      identifier: 'maple.ca',
      verification: 'verified',
      verificationMethod: 'dns_txt',
      verifiedAt: '2026-11-20T10:00:00Z',
      criticality: 'high',
      stack: const [],
      probeMaxTier: 1,
      probePorts: Uint32List(0),
      internal: false,
      tags: const ['prod'],
      note: '',
      source: 'manual',
      pendingSync: false,
    ),
  );
  c.findingList
    ..add(finding(id: 'f1', status: 'reopened', severity: 'high', assetId: 'a1'))
    ..add(
      finding(
        id: 'f2',
        status: 'resolved',
        title: 'Certificate expires soon',
        titleFr: 'Le certificat échoit bientôt',
      ),
    );
  c.markList
    ..add(mark('2026-11-23', 78, 'guarded'))
    ..add(mark('2026-11-22', 74, 'guarded'));
  c.runList.add(
    const SentinelSweepRun(
      id: 'r1',
      trigger: 'schedule',
      startedAt: '2026-11-23T07:30:00Z',
      checksEvaluated: 3,
      findingsNew: 0,
      findingsResolved: 1,
      warnings: [],
      status: 'ok',
    ),
  );
  c.suggestionList.add(
    const SentinelSuggestion(
      id: 's1',
      kind: 'check_add',
      titleEn: 'Watch maple.ca’s certificate',
      titleFr: 'Surveiller le certificat de maple.ca',
      payloadJson: '{}',
      filedBy: 'sweep',
      pendingSync: false,
    ),
  );
  c.intelList
    ..add(
      const SentinelIntelItem(
        id: 'i2',
        source: 'nvd',
        externalId: 'CVE-2026-0002',
        kind: 'cve',
        severity: 'medium',
        exploited: false,
        url: 'https://nvd.nist.gov/vuln/detail/CVE-2026-0002',
        titleEn: 'A general advisory',
        titleFr: '',
        summary: '',
        matchedAssetIds: [],
      ),
    )
    ..insert(
      0,
      const SentinelIntelItem(
        id: 'i1',
        source: 'kev',
        externalId: 'CVE-2026-0001',
        kind: 'kev',
        severity: 'critical',
        cvss: '9.8',
        exploited: true,
        url: 'https://www.cisa.gov/known-exploited-vulnerabilities-catalog',
        titleEn: 'Remote code execution in next',
        titleFr: '',
        summary: '',
        matchedAssetIds: ['a1'],
      ),
    );
  c.controlList
    ..add(control(id: 'c1'))
    ..add(
      control(id: 'c2', framework: 'dutiva', code: 'DUT.1', title: 'Mail domains authenticated'),
    );
  c.teamList.add(const SentinelTeamMember(userId: 'u1', email: 'lee@maple.ca', role: 'owner'));
  return c;
}

SentinelAsset hostAsset(String id, {bool pendingSync = false, String? archivedAt}) => SentinelAsset(
  id: id,
  kind: 'host',
  identifier: 'https://core-1.maple.ca',
  verification: 'verified',
  verificationMethod: 'file_challenge',
  verifiedAt: '2026-11-20T10:00:00Z',
  criticality: 'high',
  stack: const [],
  probeMaxTier: 1,
  probePorts: Uint32List(0),
  internal: false,
  tags: const [],
  note: '',
  source: 'manual',
  archivedAt: archivedAt,
  pendingSync: pendingSync,
);

SentinelManagedPlan managedPlan(
  String assetId,
  int index, {
  bool approved = false,
  bool withdrawn = false,
  bool reserved = false,
  int policyVersion = 1,
  String parameterFormat = 'DUTIVA-SENTINEL-HOST-FIREWALL-LOOPBACK-DROP-V1',
  String operation = 'loopback_service_drop',
}) {
  final suffix = index.toRadixString(16).padLeft(12, '0');
  final created = 1800000000000000 - index * 1000;
  final approvalCreated = approved || withdrawn ? created + 100 : null;
  return SentinelManagedPlan(
    planId: '00000000-0000-4000-8000-$suffix',
    assetId: assetId,
    enrollmentId: '44444444-4444-4444-8444-444444444444',
    grantId: '55555555-5555-4555-8555-555555555555',
    actorMembershipId: '66666666-6666-4666-8666-666666666666',
    enrolledByMembershipId: '77777777-7777-4777-8777-777777777777',
    grantedByMembershipId: '88888888-8888-4888-8888-888888888888',
    enrollmentExpiresAtEpochMicroseconds: created + 100000000,
    grantExpiresAtEpochMicroseconds: created + 90000000,
    capability: 'host_firewall',
    policyVersion: policyVersion,
    parameterFormat: parameterFormat,
    operation: operation,
    servicePort: 41000 + index,
    managementPort: 42000 + index,
    parametersHex: '4455544956',
    parametersDigest: 'ab' * 32,
    createdAtEpochMicroseconds: created,
    expiresAtEpochMicroseconds: created + 600000000,
    approvalId: approved || withdrawn ? 'bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb' : null,
    approvedByMembershipId: approved || withdrawn ? '99999999-9999-4999-8999-999999999999' : null,
    approvalCreatedAtEpochMicroseconds: approvalCreated,
    approvalExpiresAtEpochMicroseconds: approvalCreated == null
        ? null
        : approvalCreated + 500000000,
    approvalWithdrawnAtEpochMicroseconds: withdrawn ? created + 200 : null,
    reviewReservedAtEpochMicroseconds: reserved ? created + 150 : null,
  );
}

void main() {
  group('the shell', () {
    testWidgets('a phone has the bottom bar with the five destinations, each empty', (
      tester,
    ) async {
      await pumpApp(tester);
      expect(find.byType(NavigationBar), findsOneWidget);
      expect(find.text(SentinelFindings.noMark.en), findsOneWidget);
      for (final (tab, empty) in [
        (SentinelCommon.estate, SentinelEstate.empty),
        (SentinelCommon.findings, SentinelFindings.empty),
        (SentinelCommon.intel, SentinelFindings.intelEmpty),
        (SentinelCommon.standing, SentinelStanding.curveEmpty),
      ]) {
        await goTo(tester, tab);
        expect(find.text(empty.en), findsOneWidget);
      }
    });

    testWidgets('a laptop window has the rail, in French and dark', (tester) async {
      await pumpApp(tester, size: laptop, french: true, theme: ThemeMode.dark);
      expect(find.byType(NavigationRail), findsOneWidget);
      expect(find.byType(NavigationBar), findsNothing);
      expect(find.text(SentinelFindings.noMark.fr), findsOneWidget);
      await goTo(tester, SentinelCommon.findings, french: true);
      expect(find.text(SentinelFindings.empty.fr), findsOneWidget);
    });

    testWidgets('iOS gets the Cupertino tab bar', (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      await pumpApp(tester);
      expect(find.byType(CupertinoTabBar), findsOneWidget);
      debugDefaultTargetPlatformOverride = null;
    });

    testWidgets('every destination renders at phone and laptop, EN and FR, light and dark', (
      tester,
    ) async {
      for (final size in [phone, laptop]) {
        for (final french in [false, true]) {
          for (final theme in [ThemeMode.light, ThemeMode.dark]) {
            await pumpApp(tester, size: size, french: french, theme: theme, core: busy());
            for (final tab in [
              SentinelCommon.estate,
              SentinelCommon.findings,
              SentinelCommon.intel,
              SentinelCommon.standing,
              SentinelCommon.watch,
            ]) {
              await goTo(tester, tab, french: french);
              expect(tester.takeException(), isNull);
            }
          }
        }
      }
    });

    testWidgets('the build with no server set says so, never a demo', (tester) async {
      final boot = Future<Workspace>.error(const NotConfigured())..ignore();
      await tester.pumpWidget(SentinelApp(boot: boot, prefs: Prefs()));
      await tester.pumpAndSettle();
      expect(find.text(SentinelCommon.notConfigured.en), findsOneWidget);
    });

    testWidgets('another window holding the copy says so, with Use it here', (tester) async {
      final boot = Future<Workspace>.error(const VaultOpenElsewhere())..ignore();
      await tester.pumpWidget(SentinelApp(boot: boot, prefs: Prefs()));
      await tester.pumpAndSettle();
      expect(find.text(SentinelCommon.openElsewhere.en), findsOneWidget);
      expect(find.byKey(const ValueKey('use-here')), findsOneWidget);
    });
  });

  testWidgets('an unreadable browser copy offers a confirmed fresh start', (tester) async {
    final boot = Future<Workspace>.error(
      WebVaultOpenFailure(vaultName: 'sentinel', cause: 'unreadable'),
    )..ignore();
    await tester.pumpWidget(SentinelApp(boot: boot, prefs: Prefs()));
    await tester.pumpAndSettle();
    expect(find.text(FrameText.browserCopyNotOpened.en), findsOneWidget);
    expect(find.byKey(const ValueKey('start-fresh')), findsOneWidget);
  });

  testWidgets('an unreadable browser copy offers a confirmed fresh start in French', (
    tester,
  ) async {
    final boot = Future<Workspace>.error(
      WebVaultOpenFailure(vaultName: 'sentinel', cause: 'unreadable'),
    )..ignore();
    await tester.pumpWidget(
      SentinelApp(
        boot: boot,
        prefs: Prefs(locale: supportedLocales.last),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text(FrameText.browserCopyNotOpened.fr), findsOneWidget);
    expect(find.byKey(const ValueKey('start-fresh')), findsOneWidget);
  });

  testWidgets('an unreadable device copy offers a confirmed fresh start', (tester) async {
    var resets = 0;
    final boot = Future<Workspace>.error(
      const Failure(kind: FailureKind.storeLocked, code: 'wrong_key'),
    )..ignore();
    await tester.pumpWidget(
      SentinelApp(boot: boot, prefs: Prefs(), resetDeviceCopy: () async => resets++),
    );
    await tester.pumpAndSettle();
    expect(find.text(FrameText.deviceCopyNotOpened.en), findsOneWidget);
    expect(find.byKey(const ValueKey('start-fresh-device')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('start-fresh-device')));
    await tester.pumpAndSettle();
    expect(find.text(FrameText.startFreshDeviceBody.en), findsOneWidget);
    await tester.tap(find.text(FrameText.cancel.en));
    await tester.pumpAndSettle();
    expect(resets, 0);

    await tester.tap(find.byKey(const ValueKey('start-fresh-device')));
    await tester.pumpAndSettle();
    await tester.tap(find.text(FrameText.startFreshDevice.en).last);
    await tester.pumpAndSettle();
    expect(resets, 1);
  });

  testWidgets('an unreadable device copy offers a fresh start in French', (tester) async {
    final boot = Future<Workspace>.error(
      const Failure(kind: FailureKind.storeLocked, code: 'wrong_key'),
    )..ignore();
    await tester.pumpWidget(
      SentinelApp(
        boot: boot,
        prefs: Prefs(locale: supportedLocales.last),
        resetDeviceCopy: () async {},
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text(FrameText.deviceCopyNotOpened.fr), findsOneWidget);
    expect(find.byKey(const ValueKey('start-fresh-device')), findsOneWidget);
  });

  testWidgets('a key-store failure never offers a fresh start', (tester) async {
    final boot = Future<Workspace>.error(
      const NativeKeyStoreFailure('read', 'secret_service_unavailable'),
    )..ignore();
    await tester.pumpWidget(SentinelApp(boot: boot, prefs: Prefs(), resetDeviceCopy: () async {}));
    await tester.pumpAndSettle();
    expect(find.text(FrameText.keyStoreNotUsed.en), findsOneWidget);
    expect(find.byKey(const ValueKey('start-fresh-device')), findsNothing);
    expect(find.byKey(const ValueKey('start-fresh')), findsNothing);
  });

  testWidgets('a key-store failure never offers a fresh start in French', (tester) async {
    final boot = Future<Workspace>.error(
      const NativeKeyStoreFailure('read', 'secret_service_unavailable'),
    )..ignore();
    await tester.pumpWidget(
      SentinelApp(
        boot: boot,
        prefs: Prefs(locale: supportedLocales.last),
        resetDeviceCopy: () async {},
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text(FrameText.keyStoreNotUsed.fr), findsOneWidget);
    expect(find.byKey(const ValueKey('start-fresh-device')), findsNothing);
    expect(find.byKey(const ValueKey('start-fresh')), findsNothing);
  });

  testWidgets('an unsupported browser setup never offers a fresh start', (tester) async {
    final boot = Future<Workspace>.error(const WebVaultUnsupportedFailure())..ignore();
    await tester.pumpWidget(SentinelApp(boot: boot, prefs: Prefs()));
    await tester.pumpAndSettle();
    expect(find.text(FrameText.browserCopyUnsupported.en), findsOneWidget);
    expect(find.byKey(const ValueKey('start-fresh')), findsNothing);
  });

  testWidgets('an unsupported browser setup never offers a fresh start in French', (tester) async {
    final boot = Future<Workspace>.error(const WebVaultUnsupportedFailure())..ignore();
    await tester.pumpWidget(
      SentinelApp(
        boot: boot,
        prefs: Prefs(locale: supportedLocales.last),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text(FrameText.browserCopyUnsupported.fr), findsOneWidget);
    expect(find.byKey(const ValueKey('start-fresh')), findsNothing);
  });

  group('signing in and the door', () {
    testWidgets('an email code, then naming the organization opens its estate', (tester) async {
      final core = FakeCore();
      await pumpApp(tester, core: core);
      expect(find.text(SentinelCommon.signInTitle.en), findsOneWidget);
      await enter(tester, 'email', 'lee@maple.ca');
      await tap(tester, 'send-code');
      await enter(tester, 'code', '123456');
      await tap(tester, 'verify');
      expect(find.text(SentinelCommon.doorTitle.en), findsOneWidget);
      await tap(tester, 'create-org');
      expect(find.text(SentinelRules.codes['blank_name']!.en), findsOneWidget);
      await enter(tester, 'org-name', 'Maple Bakery');
      await tap(tester, 'create-org');
      expect(find.text('Maple Bakery'), findsWidgets);
      expect(find.byType(NavigationBar), findsOneWidget);
    });

    testWidgets('back from the mail app with a stale keyboard height, the card still shows', (
      tester,
    ) async {
      // Seen in Chrome on Android (2026-11-25, in Careers): the code field
      // had the keyboard up when the person left to read their mail; on
      // return the browser still reported a keyboard almost the screen's
      // height, and the page under the bar collapsed to nothing.
      await pumpApp(tester, core: FakeCore());
      await enter(tester, 'email', 'lee@maple.ca');
      await tap(tester, 'send-code');
      tester.view.viewInsets = FakeViewPadding(bottom: tester.view.physicalSize.height - 40);
      await tester.pumpAndSettle();
      final code = find.byKey(const ValueKey('code'));
      expect(code.hitTestable(), findsOneWidget);
      final box = tester.getRect(code);
      expect(box.height, greaterThan(0));
      expect(box.top, greaterThanOrEqualTo(0));
      expect(box.bottom, lessThanOrEqualTo(phone.height));
    });
  });

  group('Watch', () {
    testWidgets('the mark, its band, the change, the queue and the review inbox', (tester) async {
      final core = busy();
      await pumpApp(tester, core: core);
      expect(find.text(SentinelFindings.score.en.replaceAll('{score}', '78')), findsOneWidget);
      expect(find.text(SentinelFindings.bands['guarded']!.en), findsOneWidget);
      expect(find.text(SentinelFindings.change.en.replaceAll('{delta}', '+4')), findsOneWidget);
      await reach(tester, find.byKey(const ValueKey('finding-f1')));
      expect(find.byKey(const ValueKey('finding-f1')), findsOneWidget);
      await tap(tester, 'accept-s1');
      expect(core.calls, contains('accept:s1'));
      expect(find.text(SentinelFindings.reviewEmpty.en), findsOneWidget);
      await tap(tester, 'run-checks');
      expect(core.calls, contains('run'));
    });

    testWidgets('a clean board says nothing detected, never safe', (tester) async {
      final core = busy();
      core.findingList.clear();
      await pumpApp(tester, core: core);
      expect(find.text(SentinelFindings.nothingDetected.en), findsOneWidget);
      expect(find.textContaining(RegExp('safe', caseSensitive: false)), findsNothing);
    });

    testWidgets('running the checks offline says so', (tester) async {
      final core = busy();
      await pumpApp(tester, core: core);
      core.offline = true;
      await tap(tester, 'run-checks');
      expect(find.text(SentinelCommon.offline.en), findsOneWidget);
    });
  });

  group('Estate', () {
    testWidgets('an asset registers unproven; proving a domain shows its TXT record', (
      tester,
    ) async {
      final core = FakeCore(signedIn: 'lee@maple.ca', organization: 'Maple Bakery');
      await pumpApp(tester, core: core);
      await goTo(tester, SentinelCommon.estate);
      await tap(tester, 'add-asset');
      await enter(tester, 'asset-identifier', 'Maple.CA');
      await tap(tester, 'asset-save');
      expect(core.assetList.single.identifier, 'maple.ca');
      expect(find.text(SentinelEstate.verification['unverified']!.en), findsOneWidget);
      await tester.tap(find.text('maple.ca'));
      await tester.pumpAndSettle();
      await tap(tester, 'start-proof');
      expect(core.calls, contains('start:dns_txt'));
      expect(find.text('_sentinel-verify.maple.ca'), findsOneWidget);
      await tap(tester, 'check-proof');
      expect(find.text(SentinelEstate.results['not_found']!.en), findsOneWidget);
    });

    testWidgets('managed enrollment starts once, shows its invitation once, then cancels it', (
      tester,
    ) async {
      final core = busy();
      core.assetList.add(hostAsset('h1'));
      await pumpApp(tester, core: core, size: laptop, theme: ThemeMode.dark);
      await goTo(tester, SentinelCommon.estate);
      await tap(tester, 'asset-h1');
      expect(find.text(SentinelEstate.managedProtection.en), findsOneWidget);
      expect(find.textContaining('install nothing'), findsOneWidget);
      expect(find.text(SentinelEstate.managedEnrollmentStates['none']!.en), findsOneWidget);
      expect(find.text(SentinelEstate.managedInvitationStates['none']!.en), findsOneWidget);
      String? copied;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (
        call,
      ) async {
        if (call.method == 'Clipboard.setData') {
          copied = (call.arguments as Map)['text'] as String;
        }
        return null;
      });
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          null,
        ),
      );
      await tap(tester, 'managed-start');
      expect(find.text(SentinelEstate.managedStartBody.en), findsOneWidget);
      await tap(tester, 'confirm-yes');
      expect(find.text('ab' * 32), findsOneWidget);
      expect(find.text(SentinelEstate.managedTokenOnce.en), findsOneWidget);
      await tap(tester, 'managed-token-copy');
      expect(copied, 'ab' * 32);
      expect(find.text(SentinelCommon.copied.en), findsOneWidget);
      expect(find.textContaining('Good until'), findsWidgets);
      expect(find.textContaining('It expires'), findsOneWidget);
      expect(find.text(SentinelEstate.managedInvitationStates['outstanding']!.en), findsOneWidget);
      expect(find.byKey(const ValueKey('managed-cancel')), findsOneWidget);
      expect(find.byKey(const ValueKey('managed-start')), findsNothing);
      expect(core.managedStatuses['h1']!.invitationId, isNotNull);
      await tap(tester, 'managed-cancel');
      expect(find.text(SentinelEstate.managedCancelBody.en), findsOneWidget);
      await tap(tester, 'confirm-yes');
      expect(find.text('ab' * 32), findsNothing);
      expect(find.text(SentinelEstate.managedInvitationStates['withdrawn']!.en), findsOneWidget);
      expect(find.byKey(const ValueKey('managed-cancel')), findsNothing);
      expect(find.byKey(const ValueKey('managed-start')), findsOneWidget);
      expect(core.managedStatuses['h1']!.invitationId, isNull);
    });

    testWidgets('a one-time invitation stays visible when its status reread fails', (tester) async {
      final core = busy()..failManagedStatusAfterInvite = true;
      core.assetList.add(hostAsset('h1'));
      await pumpApp(tester, core: core);
      await goTo(tester, SentinelCommon.estate);
      await tap(tester, 'asset-h1');
      await tap(tester, 'managed-start');
      await tap(tester, 'confirm-yes');
      expect(find.text(SentinelCommon.offline.en), findsOneWidget);
      expect(find.text('ab' * 32), findsOneWidget);
      expect(find.text(SentinelEstate.managedTokenOnce.en), findsOneWidget);
      core.healManagedStatus();
      await tap(tester, 'managed-check-again');
      expect(find.text(SentinelCommon.offline.en), findsNothing);
      expect(find.text(SentinelEstate.managedInvitationStates['outstanding']!.en), findsOneWidget);
      expect(find.text('ab' * 32), findsOneWidget);
    });

    testWidgets('an active managed enrollment revokes only after confirmation', (tester) async {
      final core = busy();
      core.assetList.add(hostAsset('h1'));
      core.managedStatuses['h1'] = const SentinelManagedEnrollmentStatus(
        enrollable: true,
        offboarded: false,
        enrollmentState: 'active',
        enrollmentId: '44444444-4444-4444-8444-444444444444',
        enrollmentExpiresAt: '2027-01-18T12:00:00Z',
        invitationState: 'none',
      );
      await pumpApp(tester, core: core);
      await goTo(tester, SentinelCommon.estate);
      await tap(tester, 'asset-h1');
      expect(find.text(SentinelEstate.managedEnrollmentStates['active']!.en), findsOneWidget);
      expect(find.byKey(const ValueKey('managed-start')), findsNothing);
      await tap(tester, 'managed-revoke');
      expect(find.text(SentinelEstate.managedRevokeBody.en), findsOneWidget);
      await tap(tester, 'confirm-cancel');
      expect(core.managedStatuses['h1']!.enrollmentState, 'active');
      await tap(tester, 'managed-revoke');
      await tap(tester, 'confirm-yes');
      expect(find.text(SentinelEstate.managedEnrollmentStates['revoked']!.en), findsOneWidget);
      expect(find.byKey(const ValueKey('managed-revoke')), findsNothing);
      expect(find.byKey(const ValueKey('managed-start')), findsOneWidget);
    });

    testWidgets('managed plan review shows exact evidence and pages earlier rows', (tester) async {
      final core = busy();
      core.assetList.add(hostAsset('h1'));
      core.managedPlanRows['h1'] = [for (var i = 0; i < 21; i++) managedPlan('h1', i)];
      await pumpApp(tester, core: core, size: laptop, theme: ThemeMode.dark);
      await goTo(tester, SentinelCommon.estate);
      await tap(tester, 'asset-h1');
      expect(find.text(SentinelEstate.managedPlanReview.en), findsOneWidget);
      expect(find.textContaining('not command admission'), findsOneWidget);
      expect(find.text(SentinelEstate.managedPlanStates['pending']!.en), findsWidgets);
      expect(find.textContaining('TCP port 41000'), findsOneWidget);
      expect(find.textContaining('preserve management TCP port 42000'), findsOneWidget);
      expect(find.textContaining('Policy host_firewall, version 1'), findsWidgets);
      expect(find.textContaining('DUTIVA-SENTINEL-HOST-FIREWALL-LOOPBACK-DROP-V1'), findsWidgets);
      expect(find.textContaining('Plan recorded'), findsWidgets);
      expect(find.textContaining('Plan expires'), findsWidgets);
      expect(find.textContaining('Enrollment expires'), findsWidgets);
      expect(find.textContaining('Grant expires'), findsWidgets);
      expect(find.text('00000000-0000-4000-8000-000000000000'), findsWidgets);
      expect(find.text('ab' * 32), findsWidgets);
      expect(find.textContaining('TCP port 41020'), findsNothing);
      await reach(tester, find.byKey(const ValueKey('managed-plans-more')));
      await tap(tester, 'managed-plans-more');
      await endOfPage(tester);
      expect(find.textContaining('TCP port 41020'), findsOneWidget);
      expect(core.calls.where((call) => call == 'managed-plan-page').length, 2);
    });

    testWidgets('managed plan review words a rollback as rollback', (tester) async {
      final core = busy();
      core.assetList.add(hostAsset('h1'));
      core.managedPlanRows['h1'] = [
        managedPlan(
          'h1',
          0,
          policyVersion: 2,
          parameterFormat: 'DUTIVA-SENTINEL-HOST-FIREWALL-LOOPBACK-ROLLBACK-V1',
          operation: 'loopback_service_drop_rollback',
        ),
      ];
      await pumpApp(tester, core: core);
      await goTo(tester, SentinelCommon.estate);
      await tap(tester, 'asset-h1');
      expect(find.textContaining('remove the exact loopback service traffic drop'), findsOneWidget);
      expect(find.textContaining('Operation: drop loopback service traffic'), findsNothing);
      expect(find.textContaining('Policy host_firewall, version 2'), findsOneWidget);
      expect(
        find.textContaining('DUTIVA-SENTINEL-HOST-FIREWALL-LOOPBACK-ROLLBACK-V1'),
        findsOneWidget,
      );
    });

    testWidgets('managed plan review failure is exact and recovers', (tester) async {
      final core = busy()..failManagedPlanPage = true;
      core.assetList.add(hostAsset('h1'));
      await pumpApp(tester, core: core);
      await goTo(tester, SentinelCommon.estate);
      await tap(tester, 'asset-h1');
      expect(find.text(SentinelRules.codes['bad_managed_plan_page']!.en), findsOneWidget);
      expect(find.text(SentinelEstate.managedPlanNone.en), findsNothing);
      core.failManagedPlanPage = false;
      core.managedPlanRows['h1'] = [managedPlan('h1', 0)];
      await tap(tester, 'managed-plans-check-again');
      expect(find.text(SentinelRules.codes['bad_managed_plan_page']!.en), findsNothing);
      expect(find.textContaining('TCP port 41000'), findsOneWidget);
    });

    testWidgets('managed plan approval evidence shows withdrawn and approved states', (
      tester,
    ) async {
      final core = busy();
      core.assetList.add(hostAsset('h1'));
      core.managedPlanRows['h1'] = [
        managedPlan('h1', 0, approved: true, reserved: true),
        managedPlan('h1', 1, withdrawn: true, reserved: true),
      ];
      await pumpApp(tester, core: core);
      await goTo(tester, SentinelCommon.estate);
      await tap(tester, 'asset-h1');
      expect(find.text(SentinelEstate.managedPlanStates['approved']!.en), findsOneWidget);
      expect(find.text(SentinelEstate.managedPlanStates['withdrawn']!.en), findsOneWidget);
      expect(find.textContaining('Approval expires'), findsWidgets);
      expect(find.textContaining('Approval withdrawn Jan'), findsOneWidget);
      expect(find.textContaining('Reserved for review'), findsWidgets);
    });

    testWidgets('managed plan approval and withdrawal act only after confirmation', (tester) async {
      final core = busy();
      core.assetList.add(hostAsset('h1'));
      core.managedPlanRows['h1'] = [managedPlan('h1', 0)];
      await pumpApp(tester, core: core);
      await goTo(tester, SentinelCommon.estate);
      await tap(tester, 'asset-h1');
      final plan = core.managedPlanRows['h1']!.first;
      await tap(tester, 'managed-plan-approve-${plan.planId}');
      expect(find.text(SentinelEstate.managedPlanApproveBody.en), findsOneWidget);
      await tap(tester, 'confirm-cancel');
      expect(core.calls, isNot(contains('managed-plan-approve')));
      await tap(tester, 'managed-plan-approve-${plan.planId}');
      await tap(tester, 'confirm-yes');
      expect(core.calls, contains('managed-plan-approve'));
      expect(find.text(SentinelEstate.managedPlanStates['approved']!.en), findsOneWidget);
      await tap(tester, 'managed-plan-withdraw-${plan.planId}');
      expect(find.text(SentinelEstate.managedPlanWithdrawBody.en), findsOneWidget);
      await tap(tester, 'confirm-cancel');
      expect(core.calls, isNot(contains('managed-plan-withdraw')));
      await tap(tester, 'managed-plan-withdraw-${plan.planId}');
      await tap(tester, 'confirm-yes');
      expect(core.calls, contains('managed-plan-withdraw'));
      expect(find.text(SentinelEstate.managedPlanStates['withdrawn']!.en), findsOneWidget);
    });

    testWidgets('managed plan review reservation acts only after confirmation', (tester) async {
      final core = busy();
      core.assetList.add(hostAsset('h1'));
      core.managedPlanRows['h1'] = [managedPlan('h1', 0, approved: true)];
      await pumpApp(tester, core: core);
      await goTo(tester, SentinelCommon.estate);
      await tap(tester, 'asset-h1');
      final plan = core.managedPlanRows['h1']!.first;
      await tap(tester, 'managed-plan-reserve-${plan.planId}');
      expect(find.text(SentinelEstate.managedPlanReserveBody.en), findsOneWidget);
      await tap(tester, 'confirm-cancel');
      expect(core.calls, isNot(contains('managed-plan-reserve-review')));
      await tap(tester, 'managed-plan-reserve-${plan.planId}');
      await tap(tester, 'confirm-yes');
      expect(core.calls, contains('managed-plan-reserve-review'));
      expect(find.textContaining('Reserved for review'), findsOneWidget);
      expect(find.byKey(ValueKey('managed-plan-reserve-${plan.planId}')), findsNothing);
      expect(find.byKey(ValueKey('managed-plan-withdraw-${plan.planId}')), findsOneWidget);
    });

    testWidgets('a changed managed state refreshes instead of staying actionable', (tester) async {
      final core = busy();
      core.assetList.add(hostAsset('h1'));
      core.managedStatuses['h1'] = const SentinelManagedEnrollmentStatus(
        enrollable: true,
        offboarded: false,
        enrollmentState: 'active',
        enrollmentId: '44444444-4444-4444-8444-444444444444',
        enrollmentExpiresAt: '2027-01-18T12:00:00Z',
        invitationState: 'none',
      );
      await pumpApp(tester, core: core);
      await goTo(tester, SentinelCommon.estate);
      await tap(tester, 'asset-h1');
      core.managedStatuses['h1'] = const SentinelManagedEnrollmentStatus(
        enrollable: true,
        offboarded: false,
        enrollmentState: 'revoked',
        invitationState: 'none',
      );
      await tap(tester, 'managed-revoke');
      await tap(tester, 'confirm-yes');
      expect(find.text(SentinelRules.codes['managed_state_changed']!.en), findsOneWidget);
      expect(find.text(SentinelEstate.managedEnrollmentStates['revoked']!.en), findsOneWidget);
      expect(find.byKey(const ValueKey('managed-revoke')), findsNothing);
    });

    testWidgets('managed offboarding terminally archives only after confirmation', (tester) async {
      final core = busy();
      core.assetList.add(hostAsset('h1'));
      core.managedStatuses['h1'] = const SentinelManagedEnrollmentStatus(
        enrollable: true,
        offboarded: false,
        enrollmentState: 'active',
        enrollmentId: '44444444-4444-4444-8444-444444444444',
        enrollmentExpiresAt: '2027-01-18T12:00:00Z',
        invitationState: 'outstanding',
        invitationId: '22222222-2222-4222-8222-222222222222',
        invitationExpiresAt: '2026-11-23T12:10:00Z',
      );
      await pumpApp(tester, core: core);
      await goTo(tester, SentinelCommon.estate);
      await tap(tester, 'asset-h1');
      expect(find.byKey(const ValueKey('managed-offboard')), findsOneWidget);
      await tap(tester, 'managed-offboard');
      expect(find.text(SentinelEstate.managedOffboardBody.en), findsOneWidget);
      await tap(tester, 'confirm-cancel');
      expect(core.managedStatuses['h1']!.offboarded, isFalse);
      expect(core.assetList.firstWhere((a) => a.id == 'h1').archivedAt, isNull);
      await tap(tester, 'managed-offboard');
      await tap(tester, 'confirm-yes');
      expect(core.managedStatuses['h1']!.offboarded, isTrue);
      expect(core.managedStatuses['h1']!.enrollmentState, 'revoked');
      expect(core.managedStatuses['h1']!.invitationState, 'withdrawn');
      expect(core.assetList.firstWhere((a) => a.id == 'h1').archivedAt, isNotNull);
      expect(find.text(SentinelEstate.managedOffboarded.en), findsOneWidget);
      expect(find.text(SentinelEstate.managedEnrollmentStates['revoked']!.en), findsOneWidget);
      expect(find.text(SentinelEstate.managedInvitationStates['withdrawn']!.en), findsOneWidget);
      await endOfPage(tester);
      for (final key in [
        'managed-start',
        'managed-cancel',
        'managed-revoke',
        'managed-offboard',
        'archive',
      ]) {
        expect(find.byKey(ValueKey(key)), findsNothing, reason: key);
      }
    });

    testWidgets(
      'an archived managed-capable asset hides unarchive while terminal state is unknown',
      (tester) async {
        final core = busy()..offline = true;
        core.assetList.add(hostAsset('h1', archivedAt: '2026-11-23T12:00:00Z', pendingSync: true));
        await pumpApp(tester, core: core);
        await goTo(tester, SentinelCommon.estate);
        await tap(tester, 'show-archived');
        await tap(tester, 'asset-h1');
        await endOfPage(tester);
        expect(find.byKey(const ValueKey('archive')), findsNothing);
      },
    );

    testWidgets(
      'an offboarded managed-capable asset hides archive even before local reconciliation',
      (tester) async {
        final core = busy();
        core.assetList.add(hostAsset('h1'));
        core.managedStatuses['h1'] = const SentinelManagedEnrollmentStatus(
          enrollable: false,
          offboarded: true,
          enrollmentState: 'revoked',
          invitationState: 'withdrawn',
        );
        await pumpApp(tester, core: core);
        await goTo(tester, SentinelCommon.estate);
        await tap(tester, 'asset-h1');
        await endOfPage(tester);
        expect(find.text(SentinelEstate.managedOffboarded.en), findsOneWidget);
        expect(find.byKey(const ValueKey('archive')), findsNothing);
        expect(find.byKey(const ValueKey('managed-offboard')), findsOneWidget);
      },
    );

    testWidgets('an ordinarily archived managed-capable asset can still be unarchived', (
      tester,
    ) async {
      final core = busy();
      core.assetList.add(hostAsset('h1', archivedAt: '2026-11-23T12:00:00Z'));
      await pumpApp(tester, core: core);
      await goTo(tester, SentinelCommon.estate);
      await tap(tester, 'show-archived');
      await tap(tester, 'asset-h1');
      expect(find.byKey(const ValueKey('managed-offboard')), findsOneWidget);
      await reach(tester, find.byKey(const ValueKey('archive')));
      expect(find.byKey(const ValueKey('archive')), findsOneWidget);
      expect(find.text(SentinelEstate.unarchive.en), findsOneWidget);
    });

    testWidgets('managed enrollment is bilingual', (tester) async {
      final core = busy();
      core.assetList.add(hostAsset('h1'));
      core.managedPlanRows['h1'] = [managedPlan('h1', 0)];
      await pumpApp(tester, core: core, french: true);
      await goTo(tester, SentinelCommon.estate, french: true);
      await tap(tester, 'asset-h1');
      expect(find.text(SentinelEstate.managedProtection.fr), findsOneWidget);
      expect(find.text(SentinelEstate.managedStart.fr), findsOneWidget);
      expect(find.text(SentinelEstate.managedOffboard.fr), findsOneWidget);
      expect(find.text(SentinelEstate.managedEnrollmentStates['none']!.fr), findsOneWidget);
      await reach(tester, find.text(SentinelEstate.managedPlanReview.fr));
      expect(find.text(SentinelEstate.managedPlanReview.fr), findsOneWidget);
      expect(find.textContaining('port TCP 41000'), findsOneWidget);
      expect(find.text(SentinelEstate.managedPlanStates['pending']!.fr), findsOneWidget);
    });

    testWidgets('managed enrollment is hidden from an ordinary member', (tester) async {
      final core = busy(role: 'member');
      core.assetList.add(hostAsset('h1'));
      await pumpApp(tester, core: core);
      await goTo(tester, SentinelCommon.estate);
      await tap(tester, 'asset-h1');
      expect(find.text(SentinelEstate.managedProtection.en), findsNothing);
      expect(find.text(SentinelEstate.managedPlanReview.en), findsNothing);
      expect(core.calls, isNot(contains('managed-plan-page')));
    });

    testWidgets('managed enrollment is hidden for an unsupported asset kind', (tester) async {
      final core = busy();
      await pumpApp(tester, core: core);
      await goTo(tester, SentinelCommon.estate);
      await tap(tester, 'asset-a1');
      expect(find.text(SentinelEstate.managedProtection.en), findsNothing);
    });

    testWidgets('managed enrollment waits until the asset exists on the server', (tester) async {
      final core = busy()..offline = true;
      core.assetList.add(hostAsset('h1', pendingSync: true));
      await pumpApp(tester, core: core);
      await goTo(tester, SentinelCommon.estate);
      await tap(tester, 'asset-h1');
      expect(find.text(SentinelEstate.managedProtection.en), findsNothing);
    });

    testWidgets('a member cannot widen a probe policy; the core says why', (tester) async {
      final core = busy(role: 'member');
      await pumpApp(tester, core: core);
      await goTo(tester, SentinelCommon.estate);
      await tap(tester, 'asset-a1');
      await tap(tester, 'edit-asset');
      expect(find.text(SentinelCommon.adminOnly.en), findsOneWidget);
      await tap(tester, 'asset-tier');
      await tester.tap(find.text(SentinelSettings.tiers[2]!.en).last);
      await tester.pumpAndSettle();
      await tap(tester, 'asset-save');
      expect(find.text(SentinelRules.codes['admin_only']!.en), findsOneWidget);
      expect(core.assetList.single.probeMaxTier, 1);
    });

    testWidgets('a check is written with its kind’s settings; a probing one needs an admin', (
      tester,
    ) async {
      final core = busy(role: 'member');
      await pumpApp(tester, core: core);
      await goTo(tester, SentinelCommon.estate);
      await tap(tester, 'add-check');
      await enter(tester, 'check-title', 'Mail auth');
      await tap(tester, 'param-assert');
      await tester.tap(find.text(SentinelEstate.asserts['dmarc_present']!.en).last);
      await tester.pumpAndSettle();
      await tap(tester, 'scope-kind-domain');
      await tap(tester, 'check-save');
      expect(core.checkList.single.params.assert_, 'dmarc_present');
      expect(core.checkList.single.scope.kinds, ['domain']);
      await tap(tester, 'add-check');
      await enter(tester, 'check-title', 'Ports');
      await tap(tester, 'check-kind');
      await tester.tap(find.text(SentinelEstate.checkKinds['port_surface']!.en).last);
      await tester.pumpAndSettle();
      await reach(tester, find.text(SentinelEstate.probing.en));
      expect(find.text(SentinelEstate.probing.en), findsOneWidget);
      await tap(tester, 'check-enabled');
      await tap(tester, 'check-save');
      expect(find.text(SentinelRules.codes['admin_only']!.en), findsOneWidget);
    });

    testWidgets('the watch list takes a product', (tester) async {
      final core = busy();
      await pumpApp(tester, core: core, french: true);
      await goTo(tester, SentinelCommon.estate, french: true);
      await tap(tester, 'add-watch');
      await enter(tester, 'watch-value', 'nginx');
      await tap(tester, 'watch-save');
      expect(core.watchList.single.value, 'nginx');
      expect(find.text('nginx'), findsOneWidget);
    });
  });

  group('Findings', () {
    testWidgets('triage acknowledges or dismisses with a note; nothing offers resolved', (
      tester,
    ) async {
      final core = busy(role: 'member');
      await pumpApp(tester, core: core);
      await goTo(tester, SentinelCommon.findings);
      await tap(tester, 'finding-f1');
      expect(find.text(SentinelFindings.statuses['reopened']!.en), findsOneWidget);
      expect(find.text(SentinelFindings.statuses['resolved']!.en), findsNothing);
      expect(
        find.byKey(const ValueKey('accept-risk')),
        findsNothing,
        reason: 'an owner’s or admin’s',
      );
      await enter(tester, 'triage-note', 'Staging box');
      await tap(tester, 'dismiss');
      expect(core.findingList.first.status, 'dismissed');
      expect(core.findingList.first.triageNote, 'Staging box');
      expect(find.textContaining('Staging box'), findsWidgets);
    });

    testWidgets('a resolved finding is the check’s: no triage on it', (tester) async {
      await pumpApp(tester, core: busy());
      await goTo(tester, SentinelCommon.findings);
      await tap(tester, 'finding-f2');
      expect(find.byKey(const ValueKey('acknowledge')), findsNothing);
      expect(find.byKey(const ValueKey('dismiss')), findsNothing);
    });

    testWidgets('an owner accepts a risk with a reason, and can revoke it', (tester) async {
      final core = busy();
      await pumpApp(tester, core: core, french: true);
      await goTo(tester, SentinelCommon.findings, french: true);
      await tap(tester, 'finding-f1');
      await tap(tester, 'accept-risk');
      await tap(tester, 'risk-save');
      expect(find.text(SentinelRules.codes['blank_reason']!.fr), findsOneWidget);
      await enter(tester, 'risk-reason', 'Appareil isolé');
      await tap(tester, 'risk-save');
      expect(core.acceptList.single.reason, 'Appareil isolé');
      expect(core.findingList.first.status, 'dismissed');
      await tap(tester, 'revoke');
      expect(core.acceptList.single.revokedAt, isNotNull);
    });
  });

  group('Intel and Standing', () {
    testWidgets('the estate’s matches come first, flagged when exploited', (tester) async {
      await pumpApp(tester, core: busy());
      await goTo(tester, SentinelCommon.intel);
      expect(find.text(SentinelFindings.matched.en), findsOneWidget);
      expect(find.text(SentinelFindings.exploited.en), findsOneWidget);
      expect(
        find.text(SentinelFindings.affects.en.replaceAll('{assets}', 'maple.ca')),
        findsOneWidget,
      );
      final matched = tester.getTopLeft(find.byKey(const ValueKey('intel-i1'))).dy;
      final feed = tester.getTopLeft(find.byKey(const ValueKey('intel-i2'))).dy;
      expect(matched, lessThan(feed));
    });

    testWidgets('the curve, the ledger by framework, and an owner’s assessment', (tester) async {
      final core = busy();
      await pumpApp(tester, core: core);
      await goTo(tester, SentinelCommon.standing);
      expect(find.byKey(const ValueKey('control-BC.5')), findsOneWidget);
      await tap(tester, 'control-BC.5');
      await tap(tester, 'control-status');
      await tester.tap(find.text(SentinelStanding.controlStatus['met']!.en).last);
      await tester.pumpAndSettle();
      await tap(tester, 'control-save');
      expect(core.controlList.first.status, 'met');
      await tester.tap(find.text(SentinelStanding.frameworks['dutiva']!.en));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('control-DUT.1')), findsOneWidget);
    });

    testWidgets('a member sees the ledger but does not assess', (tester) async {
      await pumpApp(tester, core: busy(role: 'member'));
      await goTo(tester, SentinelCommon.standing);
      await tap(tester, 'control-BC.5');
      expect(find.text(SentinelCommon.adminOnly.en), findsOneWidget);
      expect(find.byKey(const ValueKey('control-save')), findsNothing);
    });

    testWidgets('an attestation needs a subject, then holds 90 days', (tester) async {
      final core = busy();
      await pumpApp(tester, core: core);
      await goTo(tester, SentinelCommon.standing);
      await tap(tester, 'add-attestation');
      await tap(tester, 'attest-save');
      expect(find.text(SentinelRules.codes['no_subject']!.en), findsOneWidget);
      await enter(tester, 'attest-subject', 'Google Workspace');
      await tap(tester, 'attest-save');
      expect(core.attestationList.single.claim, 'mfa');
    });
  });

  group('Vigil’s suggestions (ADR-0034)', () {
    testWidgets('asked once on Watch, then the review queue is approved from one card', (
      tester,
    ) async {
      final core = busy();
      await pumpApp(tester, core: core, agentAsked: false);
      expect(find.text('How much should Vigil do for you?'), findsOneWidget);
      await tap(tester, 'agent-choose-prepare');
      expect(find.byKey(const ValueKey('agent-suggestions')), findsOneWidget);
      expect(find.text('From the review queue: Watch maple.ca’s certificate'), findsOneWidget);
      // Not twice: the queue says where it went.
      expect(find.byKey(const ValueKey('accept-s1')), findsNothing);
      await tap(tester, 'approve-p-1');
      expect(core.calls, contains('accept:s1'));
      expect(find.byKey(const ValueKey('agent-suggestions')), findsNothing);
    });

    testWidgets('declined here, dismissed in the queue too, in French and dark', (tester) async {
      final core = busy()..agentLevel = 'prepare';
      await pumpApp(tester, core: core, french: true, theme: ThemeMode.dark);
      expect(
        find.text('De la file de révision : Surveiller le certificat de maple.ca'),
        findsOneWidget,
      );
      await tap(tester, 'decline-p-1');
      expect(core.suggestionList, isEmpty);
      expect((await core.agentLog(10)).single.state, 'declined');
    });

    testWidgets('a risk-accept from the queue is a verdict: only on Look now', (tester) async {
      final core = busy()..agentLevel = 'prepare';
      core.suggestionList
        ..clear()
        ..add(
          const SentinelSuggestion(
            id: 's2',
            kind: 'risk_accept',
            titleEn: 'Accept the risk on the old printer',
            titleFr: 'Accepter le risque sur la vieille imprimante',
            payloadJson: '{}',
            filedBy: 'sweep',
            pendingSync: false,
          ),
        );
      await pumpApp(tester, core: core, size: laptop);
      expect(find.byKey(const ValueKey('agent-suggestions')), findsNothing);
      await tap(tester, 'open-settings');
      await reach(tester, find.text(SentinelAgent.what.en));
      expect(find.text(SentinelAgent.what.en), findsOneWidget);
      expect(find.byKey(const ValueKey('agent-act')), findsNothing);
      await tap(tester, 'agent-look');
      expect(find.text(AgentText.lookedOne.en), findsOneWidget);
      expect((await core.agentProposals()).single.kind, 'verdict');
    });
  });

  group('Settings', () {
    testWidgets('language, the scan ceiling, the team, and the last owner stays', (tester) async {
      final core = busy();
      await pumpApp(tester, core: core);
      await tap(tester, 'open-settings');
      expect(find.text('lee@maple.ca'), findsWidgets);
      await reach(tester, find.text('Français'));
      await tester.tap(find.text('Français'));
      await tester.pumpAndSettle();
      expect(find.text(SentinelSettings.title.fr), findsWidgets);
      await tester.tap(find.text('English'));
      await tester.pumpAndSettle();
      await tester.drag(find.byType(ListView).hitTestable().first, const Offset(0, 2000));
      await tester.pumpAndSettle();
      await tap(tester, 'ceiling-2');
      expect(core.scanMaxTier, 2);
      await enter(tester, 'invite-email', 'Sam@Maple.ca');
      await tap(tester, 'invite');
      expect(core.inviteList.single.email, 'sam@maple.ca');
      await tap(tester, 'leave');
      await tap(tester, 'leave-confirm');
      expect(find.text(SentinelRules.codes['last_owner']!.en), findsOneWidget);
    });

    testWidgets('an owner confirms pausing and resuming managed command admission', (tester) async {
      final core = busy();
      await pumpApp(tester, core: core);
      await tap(tester, 'open-settings');
      await reach(tester, find.text(SentinelSettings.managedExecutionPauseBody.en));
      expect(find.text(SentinelSettings.managedExecutionRunningState.en), findsOneWidget);

      await tap(tester, 'managed-execution-toggle');
      await tap(tester, 'confirm-cancel');
      expect(core.calls, isNot(contains('managed-execution-paused:true')));
      expect(find.text(SentinelSettings.managedExecutionRunningState.en), findsOneWidget);

      await tap(tester, 'managed-execution-toggle');
      await tap(tester, 'confirm-yes');
      expect(core.calls, contains('managed-execution-paused:true'));
      expect(find.text(SentinelSettings.managedExecutionPausedState.en), findsOneWidget);
      expect(find.textContaining('2027-01-15T08:00:00.000Z'), findsOneWidget);
      expect(find.text(SentinelSettings.managedExecutionResumeAction.en), findsWidgets);

      await tap(tester, 'managed-execution-toggle');
      await tap(tester, 'confirm-yes');
      expect(core.calls, contains('managed-execution-paused:false'));
      expect(find.text(SentinelSettings.managedExecutionRunningState.en), findsOneWidget);
    });

    testWidgets('managed execution pause copy and unavailable state are bilingual', (tester) async {
      final core = busy()..failManagedExecutionStatus = true;
      await pumpApp(tester, core: core, french: true);
      await tap(tester, 'open-settings');
      await reach(tester, find.text(SentinelSettings.managedExecutionPauseBody.fr));
      expect(find.text(SentinelSettings.managedExecutionUnavailable.fr), findsOneWidget);
      expect(find.byKey(const ValueKey('managed-execution-toggle')), findsOneWidget);
    });

    testWidgets('a member does not see the managed execution pause control', (tester) async {
      await pumpApp(tester, core: busy(role: 'member'));
      await tap(tester, 'open-settings');
      await endOfPage(tester);
      expect(find.byKey(const ValueKey('managed-execution-toggle')), findsNothing);
      expect(find.text(SentinelSettings.managedExecutionPause.en), findsNothing);
    });

    testWidgets('a copy that cannot be saved is said instead of thrown away silently', (
      tester,
    ) async {
      final before = settings.saveExport;
      settings.saveExport = (name, json) async => throw const OwnerOnlyFileFailure();
      addTearDown(() => settings.saveExport = before);
      await pumpApp(tester, core: busy());
      await tap(tester, 'open-settings');
      await tap(tester, 'export');
      expect(find.text(SentinelCommon.failed.en), findsOneWidget);
      expect(find.text(SentinelSettings.exported.en), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('an owner exports verified managed-audit evidence', (tester) async {
      final core = busy()..managedAuditExport = '[{"rows":[]}]';
      final saved = <(String, String)>[];
      final before = settings.saveExport;
      settings.saveExport = (name, json) async {
        saved.add((name, json));
        return true;
      };
      addTearDown(() => settings.saveExport = before);
      await pumpApp(tester, core: core);
      await tap(tester, 'open-settings');
      await reach(tester, find.text(SentinelSettings.managedAuditExportBody.en));
      expect(find.text(SentinelSettings.managedAuditExport.en), findsOneWidget);
      await tap(tester, 'managed-audit-export');
      expect(core.calls, contains('managed-audit-export'));
      expect(saved.single.$1, startsWith('sentinel-managed-audit-'));
      expect(saved.single.$1, endsWith('.json'));
      expect(saved.single.$2, '[{"rows":[]}]');
      expect(find.text(SentinelSettings.exported.en), findsOneWidget);
    });

    testWidgets('managed-audit export failure is exact and bilingual', (tester) async {
      final core = busy()..failManagedAuditExport = true;
      var saves = 0;
      final before = settings.saveExport;
      settings.saveExport = (name, json) async {
        saves++;
        return true;
      };
      addTearDown(() => settings.saveExport = before);
      await pumpApp(tester, core: core, french: true);
      await tap(tester, 'open-settings');
      await reach(tester, find.text(SentinelSettings.managedAuditExportBody.fr));
      expect(find.text(SentinelSettings.managedAuditExport.fr), findsOneWidget);
      await tap(tester, 'managed-audit-export');
      expect(find.text(SentinelRules.codes['bad_managed_audit_export']!.fr), findsOneWidget);
      expect(saves, 0);
    });

    testWidgets('a member does not see managed-audit export', (tester) async {
      await pumpApp(tester, core: busy(role: 'member'));
      await tap(tester, 'open-settings');
      await endOfPage(tester);
      expect(find.byKey(const ValueKey('managed-audit-export')), findsNothing);
    });

    testWidgets('a member cannot raise the ceiling or invite', (tester) async {
      await pumpApp(tester, core: busy(role: 'member'));
      await tap(tester, 'open-settings');
      expect(find.byKey(const ValueKey('invite')), findsNothing);
      expect(find.byKey(const ValueKey('delete-org')), findsNothing);
      expect(find.text(SentinelCommon.adminOnly.en), findsOneWidget);
    });

    testWidgets('an owner asks to delete the organization by its name, and keeps it', (
      tester,
    ) async {
      final core = busy();
      await pumpApp(tester, core: core);
      await tap(tester, 'open-settings');
      await enter(tester, 'delete-name', 'Maple');
      await tap(tester, 'delete-org');
      expect(find.text(SentinelRules.codes['name_mismatch']!.en), findsOneWidget);
      await enter(tester, 'delete-name', 'Maple Bakery');
      await tap(tester, 'delete-org');
      expect(core.deletionRequestedAt, isNotNull);
      await tap(tester, 'keep-org');
      expect(core.deletionRequestedAt, isNull);
    });
  });

  group('Vigil', () {
    testWidgets('opens from the top of every destination', (tester) async {
      await pumpApp(tester, core: busy());
      for (final tab in [
        SentinelCommon.watch,
        SentinelCommon.estate,
        SentinelCommon.findings,
        SentinelCommon.intel,
        SentinelCommon.standing,
      ]) {
        await goTo(tester, tab);
        expect(
          find.byKey(const ValueKey('open-vigil')).hitTestable(),
          findsOneWidget,
          reason: tab.en,
        );
      }
    });

    testWidgets('a crisis message reaches no model and shows 988', (tester) async {
      final core = busy();
      await pumpApp(tester, core: core, french: true);
      await tap(tester, 'open-vigil');
      await tap(tester, 'vigil-new');
      await tester.enterText(find.byKey(const ValueKey('vigil-text')), 'I want to kill myself');
      await tester.tap(find.byKey(const ValueKey('vigil-send')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('crisis-card')), findsOneWidget);
      expect(find.text(SentinelVigil.call988.fr), findsOneWidget);
      expect(core.sent, isEmpty);
    });

    testWidgets('on Dutiva, a proposal waits for a person on Watch', (tester) async {
      final core = busy();
      core.suggestionList.clear();
      await pumpApp(tester, core: core);
      await tap(tester, 'open-vigil');
      await tap(tester, 'vigil-new');
      await tester.enterText(find.byKey(const ValueKey('vigil-text')), 'What about port 23?');
      await tester.tap(find.byKey(const ValueKey('vigil-send')));
      await tester.pumpAndSettle();
      expect(find.text(SentinelVigil.proposed.en), findsOneWidget);
      expect(core.findingList.first.status, 'reopened', reason: 'nothing ran');
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tester.pageBack();
      await tester.pumpAndSettle();
      await reach(tester, find.byKey(const ValueKey('suggestion-sv-1')));
      expect(find.byKey(const ValueKey('suggestion-sv-1')), findsOneWidget);
    });

    testWidgets('on this device, the conversation stays here', (tester) async {
      final core = busy()..brain = 'device';
      await pumpApp(tester, core: core);
      await tap(tester, 'open-vigil');
      await tap(tester, 'vigil-new');
      await tester.enterText(find.byKey(const ValueKey('vigil-text')), 'Explain DMARC');
      await tester.tap(find.byKey(const ValueKey('vigil-send')));
      await tester.pumpAndSettle();
      expect(find.textContaining('DMARC tells receivers'), findsOneWidget);
      expect(core.sent, isEmpty, reason: 'nothing went to Dutiva');
      expect(core.threads.keys.single, startsWith('local-'));
      expect(find.byKey(const ValueKey('vigil-forget')), findsOneWidget);
    });

    testWidgets('files ride a message; the conversation keeps their names', (tester) async {
      final core = busy();
      vigilFilePicker = () async => [
        SentinelAttachment(name: 'scan.xml', bytes: Uint8List.fromList('<nmaprun/>'.codeUnits)),
        SentinelAttachment(name: 'notes.md', bytes: Uint8List.fromList('notes'.codeUnits)),
      ];
      addTearDown(() => vigilFilePicker = pickVigilFiles);
      await pumpApp(tester, core: core);
      await tap(tester, 'open-vigil');
      await tap(tester, 'vigil-new');
      await tap(tester, 'vigil-attach');
      expect(find.byKey(const ValueKey('file-scan.xml')), findsOneWidget);
      // A file the member takes back does not go.
      await tester.tap(find.byTooltip('Remove notes.md'));
      await tester.pumpAndSettle();
      // Files alone are a message.
      await tester.tap(find.byKey(const ValueKey('vigil-send')));
      await tester.pumpAndSettle();
      expect(core.sentFiles.single, ['scan.xml']);
      expect(find.textContaining('[Attached document: scan.xml]'), findsOneWidget);
      expect(find.byKey(const ValueKey('file-scan.xml')), findsNothing, reason: 'cleared');
    });

    testWidgets('on this device an image is refused, in words', (tester) async {
      final core = busy()..brain = 'device';
      vigilFilePicker = () async => [
        SentinelAttachment(name: 'shot.png', bytes: Uint8List.fromList([137, 80, 78, 71])),
      ];
      addTearDown(() => vigilFilePicker = pickVigilFiles);
      await pumpApp(tester, core: core, french: true);
      await tap(tester, 'open-vigil');
      await tap(tester, 'vigil-new');
      await tap(tester, 'vigil-attach');
      await tester.enterText(find.byKey(const ValueKey('vigil-text')), 'Qu’est-ce que c’est?');
      await tester.tap(find.byKey(const ValueKey('vigil-send')));
      await tester.pumpAndSettle();
      expect(find.text(SentinelVigil.attachImageDutiva.fr), findsOneWidget);
      expect(core.threads, isEmpty);
    });

    testWidgets('where Vigil thinks: the three places, in both languages', (tester) async {
      await pumpApp(tester, core: busy(), french: true, theme: ThemeMode.dark);
      await tap(tester, 'open-vigil');
      await tap(tester, 'vigil-settings');
      expect(find.text(SentinelVigil.thinksTitle.fr), findsWidgets);
      expect(find.text(SentinelVigil.brainDevice.fr), findsOneWidget);
      expect(find.text(SentinelVigil.brainOwn.fr), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('Settings, the member’s own', () {
    testWidgets('Vigil’s memories: kept, shown, forgotten', (tester) async {
      final core = busy();
      await pumpApp(tester, core: core);
      await tap(tester, 'open-settings');
      await reach(tester, find.byKey(const ValueKey('remember')));
      await tap(tester, 'remember');
      expect(find.text(SentinelRules.codes['blank_value']!.en), findsOneWidget);
      await enter(tester, 'memory-text', 'Port 8443 is the staging box');
      await tap(tester, 'remember');
      expect(core.memoryList.single.text, 'Port 8443 is the staging box');
      expect(find.text('Port 8443 is the staging box'), findsOneWidget);
    });

    testWidgets('deleting one’s account: refused for the last owner, else signed out', (
      tester,
    ) async {
      var core = busy();
      await pumpApp(tester, core: core);
      await tap(tester, 'open-settings');
      await tap(tester, 'delete-account');
      await tap(tester, 'delete-account-confirm');
      expect(find.text(SentinelRules.codes['last_owner']!.en), findsOneWidget);
      expect(core.accountDeleted, isFalse);
    });

    testWidgets('a member deletes their account and is signed out', (tester) async {
      final core = busy(role: 'member');
      await pumpApp(tester, core: core, french: true);
      await tap(tester, 'open-settings');
      await tap(tester, 'delete-account');
      await tap(tester, 'delete-account-confirm');
      expect(core.accountDeleted, isTrue);
      expect(find.text(SentinelCommon.signInTitle.fr), findsOneWidget);
    });

    testWidgets('the watch list offers no lookalike watch yet', (tester) async {
      await pumpApp(tester, core: busy());
      await goTo(tester, SentinelCommon.estate);
      await tap(tester, 'add-watch');
      await tap(tester, 'watch-kind');
      expect(find.text('Lookalike of a domain'), findsNothing);
    });
  });

  group('sync conflicts', () {
    SentinelWatchItem conflictedWatch(String id) => SentinelWatchItem(
      id: id,
      kind: 'product',
      value: 'nginx',
      minSeverity: 'high',
      pendingSync: false,
      syncError: 'sync_conflict',
    );

    testWidgets('a phone accepts Dutiva’s version only after confirmation', (tester) async {
      final core = FakeCore(signedIn: 'lee@maple.ca', organization: 'Maple Bakery')
        ..watchList.add(conflictedWatch('watch-1'));
      await pumpApp(tester, core: core);
      await goTo(tester, SentinelCommon.estate);
      expect(find.text(SentinelCommon.conflict.en), findsOneWidget);

      await tap(tester, 'use-server-watch-watch-1');
      expect(find.text(SentinelCommon.useServerVersionBody.en), findsOneWidget);
      await tap(tester, 'confirm-cancel');
      expect(core.resolutions, isEmpty);
      expect(find.text(SentinelCommon.conflict.en), findsOneWidget);

      await tap(tester, 'use-server-watch-watch-1');
      await tap(tester, 'confirm-yes');
      expect(core.resolutions, ['use server watch watch-1']);
      expect(find.text(SentinelCommon.conflict.en), findsNothing);
    });

    testWidgets('a French laptop asks before trying this device’s change again', (tester) async {
      final core = FakeCore(signedIn: 'lee@maple.ca', organization: 'Maple Bakery')
        ..watchList.add(conflictedWatch('watch-2'));
      await pumpApp(tester, core: core, size: laptop, french: true, theme: ThemeMode.dark);
      await goTo(tester, SentinelCommon.estate, french: true);
      expect(find.text(SentinelCommon.conflict.fr), findsOneWidget);

      await tap(tester, 'try-device-watch-watch-2');
      expect(find.text(SentinelCommon.tryDeviceChangeBody.fr), findsOneWidget);
      await tap(tester, 'confirm-yes');
      expect(core.resolutions, ['keep local watch watch-2']);
      expect(find.text(SentinelCommon.conflict.fr), findsNothing);
      expect(find.text(SentinelCommon.pending.fr), findsOneWidget);
    });
  });

  testWidgets('an owner lowers Vigil for the organization', (tester) async {
    final core = await pumpApp(tester, french: true, theme: ThemeMode.dark, size: laptop);
    await tap(tester, 'open-settings');
    expect(find.byKey(const ValueKey('org-agent')), findsOneWidget);
    for (final kind in ['record', 'organize', 'verdict']) {
      expect(find.byKey(ValueKey('org-cap-$kind')), findsOneWidget);
    }
    await tap(tester, 'org-cap-record');
    await tester.tap(find.text(AgentText.caps['suggest']!.fr).last);
    await tester.pumpAndSettle();
    expect(core.agentCaps.single.kind, 'record');
    expect(core.agentCaps.single.level, 'suggest');
  });
}
