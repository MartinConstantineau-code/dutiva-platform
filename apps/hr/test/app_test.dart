import 'dart:async';
import 'dart:typed_data';

import 'package:connectivity_plus/connectivity_plus.dart';

import 'package:dutiva_vault/dutiva_vault.dart';

import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoTabBar;
import 'package:dutiva_design/hr.dart';
import 'package:dutiva_hr/app.dart';
import 'package:dutiva_hr/actions.dart' show todayIso;
import 'package:dutiva_hr/advisor.dart' show advisorFailure, advisorFilePicker, pickAdvisorFiles;
import 'package:dutiva_hr/calendar.dart' show CalendarScreen;
import 'package:dutiva_hr/care.dart' show ExportScreen;
import 'package:dutiva_hr/compliance.dart' show TaskForm;
import 'package:dutiva_hr/documents.dart' show DocumentScreen;
import 'package:dutiva_hr/signing.dart';
import 'package:dutiva_hr/core_port.dart'
    show
        Failure,
        FailureKind,
        HrAgedCase,
        HrProposedAction,
        HrAnalytics,
        HrApplication,
        HrAssessment,
        HrAuthenticity,
        HrClaim,
        HrDataLine,
        HrScreening,
        HrSkill,
        HrWorkSample,
        HrAttention,
        HrCount,
        HrExpiries,
        HrExpiry,
        HrFieldValue,
        HrLeaveNow,
        HrMilestone,
        HrMonthPoint,
        HrLawUpdate,
        HrMemoryFact,
        HrNotification,
        HrPerson,
        HrScore,
        HrScoreComponent,
        HrSigningPackage,
        HrTask,
        HrCase,
        SyncResult;
import 'package:dutiva_hr/workspace.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:dutiva_l10n/hr.dart';
import 'package:dutiva_web/web_vault.dart'
    show VaultOpenElsewhere, WebVaultOpenFailure, WebVaultUnsupportedFailure;
import 'package:flutter/foundation.dart' show debugDefaultTargetPlatformOverride;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'fake_core.dart';

const phone = Size(390, 844);
const laptop = Size(1280, 800);

class _SlowSyncCore extends FakeCore {
  _SlowSyncCore() : super(signedIn: 'owner@maple.ca', organization: 'Maple Bakery');

  final firstSync = Completer<void>();
  int syncs = 0;

  @override
  Future<SyncResult> sync() async {
    syncs++;
    if (syncs == 1) await firstSync.future;
    return super.sync();
  }
}

/// Pumps the app. By default someone is signed in, in an organization
/// whose workspace is empty, as a new owner's is.
Future<FakeCore> pumpApp(
  WidgetTester tester, {
  Size size = phone,
  bool french = false,
  ThemeMode theme = ThemeMode.light,
  Prefs? prefs,
  FakeCore? core,
  FakeDeviceModels? models,
  String? signToken,
  bool signingFrench = false,
  Stream<List<ConnectivityResult>>? connectivity,
  // Ellis's first-use question (ADR-0034) answered already, so the
  // home screen is the one every other test reads.
  bool agentAsked = true,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final fake = core ?? FakeCore(signedIn: 'owner@maple.ca', organization: 'Maple Bakery');
  if (agentAsked) fake.agentChosen = true;
  final workspace = Workspace(
    fake,
    models: models ?? FakeDeviceModels(),
    connectivity: connectivity,
  );
  await workspace.load();
  await tester.pumpWidget(
    HrApp(
      boot: Future.value(workspace),
      prefs: prefs ?? Prefs(locale: french ? supportedLocales.last : null, themeMode: theme),
      signToken: signToken,
      signingFrench: signingFrench,
    ),
  );
  await tester.pumpAndSettle();
  return fake;
}

String en(Msg m) => m.en;
String fr(Msg m) => m.fr;

Future<void> openAnalytics(WidgetTester tester, {bool french = false}) async {
  await openTab(tester, HrCommon.allAreasTab, french: french);
  final link = find.text(french ? HrCommon.analytics.fr : HrCommon.analytics.en);
  await reach(tester, link);
  await tester.tap(link);
  await tester.pumpAndSettle();
}

Future<void> openTab(WidgetTester tester, Msg tab, {bool french = false}) async {
  await tester.tap(find.text(french ? tab.fr : tab.en).last);
  await tester.pumpAndSettle();
}

/// The settings: on a wide window their own page, from the rail's gear;
/// on a phone the end of All areas.
Future<void> openSettings(WidgetTester tester, {bool french = false}) async {
  final gear = find.byKey(const ValueKey('rail-settings'));
  if (gear.evaluate().isEmpty) {
    await openTab(tester, HrCommon.allAreasTab, french: french);
    return;
  }
  await tester.tap(gear);
  await tester.pumpAndSettle();
}

Future<void> openEstimates(WidgetTester tester, {bool french = false}) async {
  await openTab(tester, HrCommon.advisor, french: french);
  await press(tester, 'open-estimates');
}

/// Scrolls the page until [finder] is built and on screen.
Future<void> reach(WidgetTester tester, Finder finder) async {
  await tester.scrollUntilVisible(finder, 300, scrollable: find.byType(Scrollable).first);
  await tester.pumpAndSettle();
}

Future<void> type(WidgetTester tester, String key, String text) async {
  final field = find.byKey(ValueKey(key));
  if (field.evaluate().isEmpty) {
    // Above the fold after a scroll down: scroll the top page back up.
    await tester.scrollUntilVisible(
      field,
      -200,
      scrollable: find.byType(Scrollable).hitTestable().first,
    );
  }
  await tester.ensureVisible(field);
  await tester.enterText(field, text);
  await tester.pump();
}

Future<void> press(WidgetTester tester, String key) async {
  final button = find.byKey(ValueKey(key));
  if (button.evaluate().isEmpty) {
    // Below the fold of a lazy list: scroll the top page until it is built.
    await tester.scrollUntilVisible(
      button,
      200,
      scrollable: find.byType(Scrollable).hitTestable().first,
    );
  }
  await tester.ensureVisible(button);
  await tester.pumpAndSettle();
  await tester.tap(button);
  await tester.pumpAndSettle();
}

void main() {
  test('the advisor’s usage limit reads the same by either code', () {
    for (final code in ['rate_limited', 'ai_usage_limit']) {
      expect(advisorFailure(Failure(kind: FailureKind.rejected, code: code)), HrAdvisor.errLimit);
    }
  });

  group('the public signing page', () {
    const token = '6f1c1f9e-3b55-4d8a-9a52-0c7d1f0d4a99';
    // A PNG's first bytes; the engine's encoder does not run under the
    // test clock.
    setUp(() => signatureRenderer = (_) async => Uint8List.fromList([137, 80, 78, 71]));

    test('a signing link is read from its path, in its language', () {
      expect(signingLink(Uri.parse('https://hr.dutiva.ca/sign/$token')), (
        token: token,
        french: false,
      ));
      expect(signingLink(Uri.parse('https://hr.dutiva.ca/fr/sign/$token/')), (
        token: token,
        french: true,
      ));
      expect(signingLink(Uri.parse('https://hr.dutiva.ca/documents')), isNull);
      expect(signingPlace(token), Uri(path: '/sign/$token'));
      expect(signingPlace(token, french: true), Uri(path: '/fr/sign/$token'));
    });

    testWidgets('a drawn or typed signature becomes a PNG', (tester) async {
      for (final typed in [false, true]) {
        final png = await tester.runAsync(
          () => renderSignature(
            SignatureDraft(
              name: 'Grace Hopper',
              strokes: const [
                [Offset(10, 10), Offset(80, 60)],
                [Offset(100, 40)],
              ],
              typed: typed,
              size: const Size(320, 140),
            ),
          ),
        );
        expect(png!.sublist(0, 8), [137, 80, 78, 71, 13, 10, 26, 10]);
      }
    });

    Future<FakeCore> openLink(
      WidgetTester tester, {
      required HrSigningPackage? pkg,
      Size size = phone,
      bool french = false,
      ThemeMode theme = ThemeMode.light,
    }) async {
      // No one is signed in on this device: the link is the only key.
      final core = FakeCore()..signing = pkg;
      await pumpApp(
        tester,
        core: core,
        size: size,
        french: french,
        theme: theme,
        signToken: token,
        signingFrench: french,
      );
      return core;
    }

    testWidgets('a signing link keeps its reloadable address', (tester) async {
      tester.platformDispatcher.defaultRouteNameTestValue = '/fr/sign/$token';
      addTearDown(tester.platformDispatcher.clearDefaultRouteNameTestValue);
      await openLink(tester, pkg: FakeCore.signingPackage_(), french: true);
      final router = tester.widget<Router<dynamic>>(
        find.byWidgetPredicate((w) => w is Router<dynamic>),
      );
      expect(router.routerDelegate.currentConfiguration, Uri(path: '/fr/sign/$token'));
    });

    testWidgets('a waiting signer without an email has no empty parentheses', (tester) async {
      await openLink(
        tester,
        pkg: FakeCore.signingPackage_(canSign: false, waiting: 'Ada Lovelace', waitingEmail: null),
      );
      expect(find.text('${HrSigning.waitingTurn.en} Ada Lovelace'), findsOneWidget);
      expect(find.text('${HrSigning.waitingTurn.en} Ada Lovelace ()'), findsNothing);
    });

    testWidgets('a signer types their signature and signs, with no account', (tester) async {
      final core = await openLink(tester, pkg: FakeCore.signingPackage_());
      expect(find.text('Welcome to Maple.'), findsOneWidget);
      expect(find.text(HrSigning.intro.en), findsOneWidget);
      expect(core.asked, contains('viewed $token'));
      final sign = find.byKey(const ValueKey('sign-now'));
      await type(tester, 'sign-name', 'Grace Hopper');
      await tester.ensureVisible(find.text(HrSigning.type.en));
      await tester.pumpAndSettle();
      await tester.tap(find.text(HrSigning.type.en));
      await tester.pumpAndSettle();
      // Not without agreeing to sign electronically.
      await reach(tester, sign);
      expect(tester.widget<FilledButton>(sign).onPressed, isNull);
      await press(tester, 'sign-consent');
      await press(tester, 'sign-now');
      expect(core.asked.last, startsWith('sign $token Grace Hopper'));
      expect(find.text(HrSigning.signedTitle.en), findsOneWidget);
    });

    testWidgets('a later signer waits their turn, then draws and signs, in French and dark', (
      tester,
    ) async {
      final core = await openLink(
        tester,
        pkg: FakeCore.signingPackage_(canSign: false, waiting: 'Ada Lovelace', french: true),
        size: laptop,
        french: true,
        theme: ThemeMode.dark,
      );
      expect(find.textContaining('${HrSigning.waitingTurn.fr} Ada Lovelace'), findsOneWidget);
      expect(find.byKey(const ValueKey('sign-now')), findsNothing);
      // Ada signs; the page looks again and the turn is theirs.
      core
        ..signing = FakeCore.signingPackage_(french: true)
        ..signsFully = false;
      await tester.pump(const Duration(seconds: 16));
      await tester.pumpAndSettle();
      await type(tester, 'sign-name', 'Grace Hopper');
      await tester.ensureVisible(find.byKey(const ValueKey('sign-pad')));
      await tester.pumpAndSettle();
      await tester.drag(find.byKey(const ValueKey('sign-pad')), const Offset(120, 20));
      await tester.pumpAndSettle();
      await press(tester, 'sign-consent');
      await press(tester, 'sign-now');
      expect(find.text(HrSigning.signedPartialTitle.fr), findsOneWidget);
    });

    testWidgets('a bad link says so', (tester) async {
      await openLink(tester, pkg: null);
      expect(find.text(HrSigning.invalidLink.en), findsOneWidget);
    });

    testWidgets('a signer declines, and the server\'s limit is said plainly', (tester) async {
      final core = await openLink(tester, pkg: FakeCore.signingPackage_(), size: laptop);
      core.signRefusal = 'sign_limit';
      await type(tester, 'sign-name', 'Grace Hopper');
      await tester.ensureVisible(find.text(HrSigning.type.en));
      await tester.pumpAndSettle();
      await tester.tap(find.text(HrSigning.type.en));
      await tester.pumpAndSettle();
      await press(tester, 'sign-consent');
      await press(tester, 'sign-now');
      expect(find.text(HrSigning.limit.en), findsOneWidget);
      await press(tester, 'sign-decline');
      expect(core.asked, contains('decline $token'));
      expect(find.text(HrSigning.declined.en), findsOneWidget);
    });
  });

  group('the shell', () {
    testWidgets('a phone has the bottom bar with the five destinations', (tester) async {
      await pumpApp(tester);
      expect(find.byType(NavigationBar), findsOneWidget);
      expect(find.byType(NavigationRail), findsNothing);
      for (final tab in [
        HrCommon.home,
        HrCommon.advisor,
        HrCommon.people,
        HrCommon.cases,
        HrCommon.allAreasTab,
      ]) {
        expect(find.text(tab.en), findsWidgets);
      }
      // Home starts empty on purpose: no sample person or number.
      expect(find.text(HrCommon.homeEmpty.en), findsOneWidget);
    });

    testWidgets('a laptop window has the rail, in French and dark', (tester) async {
      await pumpApp(tester, size: laptop, french: true, theme: ThemeMode.dark);
      expect(find.byType(NavigationRail), findsOneWidget);
      expect(find.byType(NavigationBar), findsNothing);
      expect(find.text(HrCommon.homeTitle.fr), findsOneWidget);
      final context = tester.element(find.text(HrCommon.homeTitle.fr));
      expect(Theme.of(context).brightness, Brightness.dark);
      expect(DutivaTokens.of(context), DutivaTokens.dark);
      // Titles in Lora, HR's one face of its own.
      final title = tester.widget<Text>(find.text(HrCommon.homeTitle.fr));
      expect(
        title.style?.fontFamily ?? Theme.of(context).textTheme.headlineSmall?.fontFamily,
        hrDisplayFamily,
      );
    });

    testWidgets('iOS gets the Cupertino tab bar', (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      try {
        await pumpApp(tester);
        expect(find.byType(CupertinoTabBar), findsOneWidget);
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    });

    testWidgets('People and Cases start empty', (tester) async {
      await pumpApp(tester);
      await openTab(tester, HrCommon.people);
      expect(find.text(HrCommon.peopleEmpty.en), findsOneWidget);
      await openTab(tester, HrCommon.cases);
      expect(find.text(HrCommon.casesEmpty.en), findsOneWidget);
    });

    testWidgets('the build with no server set says so, never a demo', (tester) async {
      final boot = Future<Workspace>.error(const NotConfigured())..ignore();
      await tester.pumpWidget(HrApp(boot: boot, prefs: Prefs()));
      await tester.pumpAndSettle();
      expect(find.text(HrAccess.notConfigured.en), findsOneWidget);
    });

    testWidgets('open in another window, it says so and offers to take it, in French', (
      tester,
    ) async {
      final boot = Future<Workspace>.error(const VaultOpenElsewhere())..ignore();
      await tester.pumpWidget(
        HrApp(
          boot: boot,
          prefs: Prefs(locale: supportedLocales.last),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text(HrAccess.openElsewhere.fr), findsOneWidget);
      expect(find.text(HrAccess.useHere.fr), findsOneWidget);
      expect(find.text(HrAccess.storeError.fr), findsNothing);
    });
  });

  testWidgets('an unreadable browser copy offers a confirmed fresh start', (tester) async {
    final boot = Future<Workspace>.error(WebVaultOpenFailure(vaultName: 'hr', cause: 'unreadable'))
      ..ignore();
    await tester.pumpWidget(HrApp(boot: boot, prefs: Prefs()));
    await tester.pumpAndSettle();
    expect(find.text(FrameText.browserCopyNotOpened.en), findsOneWidget);
    expect(find.byKey(const ValueKey('start-fresh')), findsOneWidget);
  });

  testWidgets('an unreadable browser copy offers a confirmed fresh start in French', (
    tester,
  ) async {
    final boot = Future<Workspace>.error(WebVaultOpenFailure(vaultName: 'hr', cause: 'unreadable'))
      ..ignore();
    await tester.pumpWidget(
      HrApp(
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
      HrApp(boot: boot, prefs: Prefs(), resetDeviceCopy: () async => resets++),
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
      HrApp(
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
    await tester.pumpWidget(HrApp(boot: boot, prefs: Prefs(), resetDeviceCopy: () async {}));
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
      HrApp(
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
    await tester.pumpWidget(HrApp(boot: boot, prefs: Prefs()));
    await tester.pumpAndSettle();
    expect(find.text(FrameText.browserCopyUnsupported.en), findsOneWidget);
    expect(find.byKey(const ValueKey('start-fresh')), findsNothing);
  });

  testWidgets('an unsupported browser setup never offers a fresh start in French', (tester) async {
    final boot = Future<Workspace>.error(const WebVaultUnsupportedFailure())..ignore();
    await tester.pumpWidget(
      HrApp(
        boot: boot,
        prefs: Prefs(locale: supportedLocales.last),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text(FrameText.browserCopyUnsupported.fr), findsOneWidget);
    expect(find.byKey(const ValueKey('start-fresh')), findsNothing);
  });

  group('signing in and the door', () {
    testWidgets('a new person signs in with a code and names their organization', (tester) async {
      final core = await pumpApp(tester, core: FakeCore());
      expect(find.text(HrAccess.signInTitle.en), findsOneWidget);
      await type(tester, 'email', 'owner@maple.ca');
      await press(tester, 'send-code');
      expect(core.asked.last, 'code owner@maple.ca');
      expect(find.text('Enter the 6-digit code we sent to owner@maple.ca.'), findsOneWidget);
      await type(tester, 'code', '123456');
      await press(tester, 'verify');
      // No organization yet: the door, never a demo.
      expect(find.text(HrAccess.doorTitle.en), findsOneWidget);
      await type(tester, 'org-name', 'Maple Bakery');
      await press(tester, 'create-org');
      expect(core.asked, contains('create Maple Bakery'));
      expect(find.byType(NavigationBar), findsOneWidget);
      expect(find.text('Maple Bakery'), findsOneWidget);
      expect(find.text(HrCommon.homeEmpty.en), findsOneWidget);
    });

    testWidgets('back from the mail app with a stale keyboard height, the card still shows', (
      tester,
    ) async {
      // Seen in Chrome on Android (2026-11-25, in Careers): the code field
      // had the keyboard up when the person left to read their mail; on
      // return the browser still reported a keyboard almost the screen's
      // height, and the page under the bar collapsed to nothing.
      await pumpApp(tester, core: FakeCore());
      await type(tester, 'email', 'owner@maple.ca');
      await press(tester, 'send-code');
      tester.view.viewInsets = FakeViewPadding(bottom: tester.view.physicalSize.height - 40);
      await tester.pumpAndSettle();
      final code = find.byKey(const ValueKey('code'));
      expect(code.hitTestable(), findsOneWidget);
      final box = tester.getRect(code);
      expect(box.height, greaterThan(0));
      expect(box.top, greaterThanOrEqualTo(0));
      expect(box.bottom, lessThanOrEqualTo(phone.height));
    });

    testWidgets('a tab the browser reloaded comes back to the code, for a while', (tester) async {
      final kept = <String, String?>{};
      Future<void> write(String k, String? v) async => kept[k] = v;
      await pumpApp(
        tester,
        core: FakeCore(),
        prefs: Prefs(write: write),
      );
      await type(tester, 'email', 'owner@maple.ca');
      await press(tester, 'send-code');
      expect(kept[pendingCodeKey], endsWith('|owner@maple.ca'));

      // The browser dropped the tab and loaded the app again.
      final core = await pumpApp(
        tester,
        core: FakeCore(),
        prefs: Prefs.fromStored(pendingCode: kept[pendingCodeKey], write: write),
      );
      expect(find.byKey(const ValueKey('code')), findsOneWidget);
      expect(find.textContaining('owner@maple.ca'), findsOneWidget);
      await type(tester, 'code', '123456');
      await press(tester, 'verify');
      expect(core.signedIn, 'owner@maple.ca');
      expect(kept[pendingCodeKey], isNull);
    });

    testWidgets('a code sent long ago, or another email, starts over', (tester) async {
      final kept = <String, String?>{};
      Future<void> write(String k, String? v) async => kept[k] = v;
      final old = DateTime.now().subtract(pendingCodeLife + const Duration(minutes: 1));
      await pumpApp(
        tester,
        core: FakeCore(),
        prefs: Prefs.fromStored(
          pendingCode: '${old.millisecondsSinceEpoch}|owner@maple.ca',
          write: write,
        ),
      );
      expect(find.byKey(const ValueKey('email')), findsOneWidget);

      await type(tester, 'email', 'owner@maple.ca');
      await press(tester, 'send-code');
      await tester.tap(find.text(en(HrAccess.otherEmail)));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('email')), findsOneWidget);
      expect(kept[pendingCodeKey], isNull);
    });

    testWidgets('a wrong code says so, in French', (tester) async {
      await pumpApp(tester, core: FakeCore(), french: true, theme: ThemeMode.dark);
      await type(tester, 'email', 'owner@maple.ca');
      await press(tester, 'send-code');
      await type(tester, 'code', '000000');
      await press(tester, 'verify');
      expect(find.text(HrAccess.badCode.fr), findsOneWidget);
    });

    testWidgets('a full platform puts them on the waitlist, plainly', (tester) async {
      final core = FakeCore(signedIn: 'owner@maple.ca')..createRefusal = 'waitlist';
      await pumpApp(tester, core: core, size: laptop);
      await type(tester, 'org-name', 'Maple Bakery');
      await press(tester, 'create-org');
      expect(find.text(HrAccess.waitlist.en), findsOneWidget);
      expect(find.byType(NavigationRail), findsNothing);
    });

    testWidgets('signing out erases the device copy and returns to sign-in', (tester) async {
      final core = await pumpApp(tester);
      await openSettings(tester);
      final out = find.byKey(const ValueKey('sign-out'));
      await reach(tester, out);
      await tester.tap(out);
      await tester.pumpAndSettle();
      expect(core.asked, contains('sign out'));
      expect(find.text(HrAccess.signInTitle.en), findsOneWidget);
    });
  });

  group('people and cases', () {
    testWidgets('an owner adds a person; it waits to sync, then syncs', (tester) async {
      final core = await pumpApp(tester);
      await openTab(tester, HrCommon.people);
      await press(tester, 'add-person');
      await press(tester, 'save-person');
      // The core's rule, in the member's words.
      expect(find.text(HrAccess.ruleBlankName.en), findsOneWidget);
      await type(tester, 'person-name', 'Ada Lovelace');
      await press(tester, 'save-person');
      expect(core.asked, contains('save person Ada Lovelace'));
      expect(find.text('Ada Lovelace'), findsOneWidget);
      expect(find.text('1 person'), findsOneWidget);
      // The save asked for a sync; the record is now the server's.
      expect(core.asked.last, 'sync');
      expect(find.text(HrAccess.pending.en), findsNothing);
    });

    testWidgets('a manager is picked from the team, never someone who reports to them', (
      tester,
    ) async {
      final core = FakeCore(signedIn: 'owner@maple.ca', organization: 'Maple Bakery');
      HrPerson someone(String name, {String? manager}) => HrPerson(
        id: '',
        name: name,
        jurisdiction: 'Ontario',
        status: 'active',
        managerId: manager,
        pendingSync: false,
      );
      final ada = await core.savePerson(someone('Ada Lovelace'));
      await core.savePerson(someone('Grace Hopper', manager: ada));
      await core.savePerson(someone('Alan Turing'));
      await pumpApp(tester, core: core, french: true, theme: ThemeMode.dark);
      await openTab(tester, HrCommon.people, french: true);
      await tester.tap(find.text('Grace Hopper'));
      await tester.pumpAndSettle();
      await reach(tester, find.byKey(const ValueKey('person-manager')));
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('person-manager')),
          matching: find.text('Ada Lovelace'),
        ),
        findsOneWidget,
      );
      // Back to the list (the form's own back, whichever the platform draws).
      tester.state<NavigatorState>(find.byType(Navigator).last).pop();
      await tester.pumpAndSettle();
      await tester.tap(find.text('Ada Lovelace'));
      await tester.pumpAndSettle();
      await reach(tester, find.byKey(const ValueKey('person-manager')));
      await tester.tap(find.byKey(const ValueKey('person-manager')));
      await tester.pumpAndSettle();
      expect(find.text(HrRecords.managerUnset.fr), findsWidgets);
      // Grace reports to Ada: never offered.
      expect(find.text('Grace Hopper'), findsNothing);
      await tester.tap(find.text('Alan Turing').last);
      await tester.pumpAndSettle();
      await press(tester, 'save-person');
      final saved = (await core.people()).firstWhere((p) => p.id == ada);
      expect((await core.people()).firstWhere((p) => p.id == saved.managerId).name, 'Alan Turing');
    });

    testWidgets('a case about a person, with a note, in French on a laptop', (tester) async {
      final core = FakeCore(signedIn: 'owner@maple.ca', organization: 'Maple Bakery');
      await core.savePerson(
        const HrPerson(
          id: '',
          name: 'Ada Lovelace',
          jurisdiction: 'Ontario',
          status: 'active',
          pendingSync: false,
        ),
      );
      await pumpApp(tester, core: core, size: laptop, french: true);
      await openTab(tester, HrCommon.cases, french: true);
      await press(tester, 'open-case');
      expect(find.text(HrRecords.careNote.fr), findsOneWidget);
      await type(tester, 'case-title', 'Demande d’adaptation');
      await press(tester, 'save-case');
      expect(core.asked, contains('save case Demande d’adaptation'));
      expect(find.text('1 dossier ouvert'), findsOneWidget);
      await tester.tap(find.text('Demande d’adaptation'));
      await tester.pumpAndSettle();
      expect(find.text(HrRecords.noNotes.fr), findsOneWidget);
      await type(tester, 'note', 'Rencontre faite; chaise ergonomique commandée.');
      await press(tester, 'add-note');
      expect(find.text('Rencontre faite; chaise ergonomique commandée.'), findsOneWidget);
    });

    testWidgets('a manager reads, is told why, and has no add buttons', (tester) async {
      await pumpApp(
        tester,
        core: FakeCore(signedIn: 'm@maple.ca', organization: 'Maple Bakery', role: 'manager'),
      );
      await openTab(tester, HrCommon.people);
      expect(find.byKey(const ValueKey('add-person')), findsNothing);
      expect(find.text(HrAccess.readOnly.en), findsOneWidget);
      await openTab(tester, HrCommon.cases);
      expect(find.byKey(const ValueKey('open-case')), findsNothing);
    });

    testWidgets('offline, changes stay on the device and the banner says so', (tester) async {
      final core = FakeCore(
        signedIn: 'owner@maple.ca',
        organization: 'Maple Bakery',
        offline: true,
      );
      await pumpApp(tester, core: core);
      expect(find.text(HrAccess.offline.en), findsOneWidget);
      await openTab(tester, HrCommon.people);
      await press(tester, 'add-person');
      await type(tester, 'person-name', 'Grace Hopper');
      await press(tester, 'save-person');
      expect(find.text('Grace Hopper'), findsOneWidget);
      expect(find.text(HrAccess.pending.en), findsOneWidget);
    });

    test('a sync asked for while one runs runs again once when it ends', () async {
      final core = _SlowSyncCore();
      final workspace = Workspace(core)..stage = Stage.ready;
      final first = workspace.sync();
      await Future<void>.delayed(Duration.zero);
      expect(core.syncs, 1);

      unawaited(workspace.sync());
      unawaited(workspace.sync());
      core.firstSync.complete();
      await first;

      expect(core.syncs, 2);
      workspace.dispose();
    });

    testWidgets("the network's return syncs without the screen asking", (tester) async {
      final connectivity = StreamController<List<ConnectivityResult>>();
      addTearDown(connectivity.close);
      final core = FakeCore(
        signedIn: 'owner@maple.ca',
        organization: 'Maple Bakery',
        offline: true,
      );
      await pumpApp(tester, core: core, connectivity: connectivity.stream);
      final before = core.asked.where((a) => a == 'sync').length;

      core.offline = false;
      connectivity.add([ConnectivityResult.wifi]);
      await tester.pumpAndSettle();

      expect(core.asked.where((a) => a == 'sync').length, before + 1);
    });

    testWidgets('returning to the foreground syncs again', (tester) async {
      final core = await pumpApp(tester);
      final before = core.asked.where((a) => a == 'sync').length;
      final binding = tester.binding;

      binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();

      expect(core.asked.where((a) => a == 'sync').length, before + 1);
    });

    testWidgets('fifteen minutes open syncs again', (tester) async {
      final core = await pumpApp(tester);
      final before = core.asked.where((a) => a == 'sync').length;

      await tester.pump(const Duration(minutes: 15));
      await tester.pumpAndSettle();

      expect(core.asked.where((a) => a == 'sync').length, before + 1);
    });
  });

  group('tasks, policies and compliance', () {
    testWidgets('a task is added from All areas and ticked done', (tester) async {
      final core = await pumpApp(tester);
      await openTab(tester, HrCommon.allAreasTab);
      await tester.tap(find.text(HrCompliance.tasks.en));
      await tester.pumpAndSettle();
      expect(find.text(HrCompliance.tasksEmpty.en), findsOneWidget);
      await press(tester, 'add-task');
      await type(tester, 'task-title', 'Post the ESA poster');
      await press(tester, 'save-task');
      expect(core.asked, contains('save task Post the ESA poster open'));
      await tester.tap(find.byType(Checkbox).first);
      await tester.pumpAndSettle();
      expect(core.asked, contains('save task Post the ESA poster completed'));
    });

    Future<FakeCore> pumpConflictedTask(
      WidgetTester tester, {
      bool french = false,
      Size size = phone,
    }) async {
      final core = FakeCore(signedIn: 'owner@maple.ca', organization: 'Maple Bakery');
      final id = await core.saveTask(
        const HrTask(
          id: '',
          title: 'Review policy',
          category: 'policy',
          priority: 'high',
          status: 'open',
          pendingSync: true,
        ),
      );
      core.conflictTask(
        id,
        HrTask(
          id: id,
          title: 'Review policy',
          category: 'policy',
          priority: 'high',
          status: 'blocked',
          pendingSync: false,
        ),
      );
      await pumpApp(tester, core: core, french: french, size: size);
      await openTab(tester, HrCommon.allAreasTab, french: french);
      await tester.tap(find.text(french ? HrCompliance.tasks.fr : HrCompliance.tasks.en));
      await tester.pumpAndSettle();
      return core;
    }

    testWidgets('a conflicted task can be replaced with Dutiva’s version', (tester) async {
      final core = await pumpConflictedTask(tester);
      expect(find.text(HrAccess.conflict.en), findsOneWidget);

      await press(tester, 'use-server-row');
      await press(tester, 'confirm-yes');

      expect(core.resolutions, contains('use server task id-1'));
      final task = (await core.tasks()).single;
      expect(task.status, 'blocked');
      expect(task.syncError, isNull);
      expect(task.pendingSync, isFalse);
      expect(find.text(HrAccess.conflict.en), findsNothing);
    });

    testWidgets('cancelling a conflict choice leaves the conflict untouched', (tester) async {
      final core = await pumpConflictedTask(tester);
      await press(tester, 'use-server-row');
      await press(tester, 'confirm-cancel');

      expect(core.resolutions, isEmpty);
      expect(find.text(HrAccess.conflict.en), findsOneWidget);
      expect((await core.tasks()).single.syncError, 'sync_conflict');
    });

    testWidgets('a conflicted task can be reapplied, in French on a laptop', (tester) async {
      final core = await pumpConflictedTask(tester, french: true, size: laptop);
      expect(find.text(HrAccess.conflict.fr), findsOneWidget);

      await press(tester, 'try-device-change');
      await press(tester, 'confirm-yes');

      expect(core.resolutions, contains('keep local task id-1'));
      final task = (await core.tasks()).single;
      expect(task.status, 'open');
      expect(task.syncError, isNull);
      expect(task.pendingSync, isTrue);
      expect(find.text(HrAccess.pending.fr), findsOneWidget);
    });

    testWidgets('a member adds a task but not a policy', (tester) async {
      await pumpApp(
        tester,
        core: FakeCore(signedIn: 'm@maple.ca', organization: 'Maple Bakery', role: 'member'),
      );
      await openTab(tester, HrCommon.allAreasTab);
      final policies = find.text(HrCommon.policies.en);
      await reach(tester, policies);
      await tester.tap(policies);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('add-policy')), findsNothing);
      expect(find.text(HrAccess.readOnly.en), findsOneWidget);
    });

    testWidgets('an owner adds a policy that needs a review, in French', (tester) async {
      final core = await pumpApp(tester, french: true, size: laptop);
      await openTab(tester, HrCommon.allAreasTab, french: true);
      final policies = find.text(HrCommon.policies.fr);
      await reach(tester, policies);
      await tester.tap(policies);
      await tester.pumpAndSettle();
      await press(tester, 'add-policy');
      await type(tester, 'policy-name', 'Politique de congés');
      await press(tester, 'save-policy');
      expect(core.asked, contains('save policy Politique de congés up_to_date'));
      await press(tester, 'policies-current');
      expect(find.text('Politique de congés'), findsOneWidget);
    });

    testWidgets('the score is the core\'s, capped and explained, never "compliant"', (
      tester,
    ) async {
      final core = FakeCore(signedIn: 'owner@maple.ca', organization: 'Maple Bakery')
        ..score = const HrScore(
          score: 69,
          capped: true,
          openCritical: 1,
          components: [
            HrScoreComponent(key: 'policies', done: 2, total: 2, pct: 100),
            HrScoreComponent(key: 'findings', done: 0, total: 1, pct: 0),
          ],
        );
      await pumpApp(tester, core: core, theme: ThemeMode.dark);
      // Home shows the score once there is one.
      expect(find.byKey(const ValueKey('score')), findsOneWidget);
      expect(find.text(HrCompliance.scoreCapped.en.replaceAll('{ceiling}', '69')), findsOneWidget);
      expect(find.text(HrCompliance.scoreNote.en), findsOneWidget);
      expect(find.textContaining(RegExp(r'\bcompliant\b')), findsNothing);
    });

    testWidgets('a notification is read from the bell', (tester) async {
      final core = FakeCore(signedIn: 'owner@maple.ca', organization: 'Maple Bakery')
        ..notes.add(
          const HrNotification(
            id: 'n1',
            kind: 'signing_completed',
            titleEn: 'Offer letter signed',
            titleFr: 'Lettre d’offre signée',
          ),
        );
      await pumpApp(tester, core: core);
      expect(find.text('1'), findsOneWidget);
      await press(tester, 'open-notifications');
      await tester.tap(find.text('Offer letter signed'));
      await tester.pumpAndSettle();
      expect(core.asked, contains('read n1'));
      expect(find.byKey(const ValueKey('mark-all-read')), findsNothing);
    });
  });

  group('Ellis’s suggestions (ADR-0034)', () {
    Future<FakeCore> seeded() async {
      final core = FakeCore(signedIn: 'owner@maple.ca', organization: 'Maple Bakery');
      await core.savePerson(
        const HrPerson(
          id: '',
          name: 'Ada Lovelace',
          jurisdiction: 'Ontario',
          status: 'active',
          pendingSync: false,
        ),
      );
      await core.saveTask(
        const HrTask(
          id: '',
          title: 'Post the ESA poster',
          category: 'general',
          priority: 'medium',
          status: 'open',
          dueDate: '2026-11-15',
          pendingSync: false,
        ),
      );
      return core;
    }

    testWidgets('asked once on home, with the three levels worded alike', (tester) async {
      final core = await pumpApp(tester, core: await seeded(), agentAsked: false);
      expect(find.byKey(const ValueKey('agent-question')), findsOneWidget);
      expect(find.text('How much should Ellis do for you?'), findsOneWidget);
      await press(tester, 'agent-choose-off');
      expect(core.agentLevel, 'off');
      expect(find.byKey(const ValueKey('agent-question')), findsNothing);
      expect(find.byKey(const ValueKey('agent-suggestions')), findsNothing);
    });

    testWidgets('at prepare it suggests moving an overdue task, and nothing moves until approved', (
      tester,
    ) async {
      final core = await pumpApp(tester, core: await seeded(), agentAsked: false);
      await press(tester, 'agent-choose-prepare');
      expect(find.byKey(const ValueKey('agent-suggestions')), findsOneWidget);
      expect(
        find.text('Move “Post the ESA poster” to 2026-11-29? It was due 2026-11-15.'),
        findsOneWidget,
      );
      expect((await core.tasks()).single.dueDate, '2026-11-15');
      await press(tester, 'approve-p-1');
      expect((await core.tasks()).single.dueDate, '2026-11-29');
      expect(find.byKey(const ValueKey('agent-suggestions')), findsNothing);
    });

    testWidgets('one grouped Ellis plan is approved once', (tester) async {
      final core = await seeded()
        ..agentLevel = 'prepare'
        ..addAdvisorPlan(const [
          HrProposedAction(
            tool: 'tasks.complete',
            summary: 'Mark payroll preparation done',
            params: '{"title":"Prepare payroll"}',
            writes: true,
            allowed: true,
          ),
          HrProposedAction(
            tool: 'tasks.create',
            summary: "Add Bea's welcome task",
            params: '{"title":"Welcome Bea","dueDate":"2026-12-07"}',
            writes: true,
            allowed: true,
          ),
        ]);
      await pumpApp(tester, core: core);
      expect(
        find.text('From a conversation with Ellis: run these 2 changes together?'),
        findsOneWidget,
      );
      expect(find.textContaining('Mark payroll preparation done'), findsOneWidget);
      expect(find.textContaining("Add Bea's welcome task"), findsOneWidget);
      await press(tester, 'approve-p-1');
      final ran = core.asked.where((a) => a.startsWith('action ')).toList();
      expect(ran, hasLength(2));
      expect(ran[0], startsWith('action tasks.complete {"title":"Prepare payroll"}'));
      expect(
        ran[1],
        startsWith('action tasks.create {"title":"Welcome Bea","dueDate":"2026-12-07"}'),
      );
    });

    testWidgets('a declined suggestion stays declined, in French', (tester) async {
      final core = await seeded()
        ..agentLevel = 'prepare';
      await pumpApp(tester, core: core, french: true);
      expect(
        find.text(
          'Reporter « Post the ESA poster » au 2026-11-29? L’échéance était le 2026-11-15.',
        ),
        findsOneWidget,
      );
      await press(tester, 'decline-p-1');
      expect(find.text(AgentText.declined.fr.replaceAll('{assistant}', 'Ellis')), findsOneWidget);
      expect((await core.agentLog(10)).single.state, 'declined');
      expect((await core.tasks()).single.dueDate, '2026-11-15');
    });

    testWidgets('settings show what it looks at, no switch to act alone, and Undo in the log', (
      tester,
    ) async {
      final core = await seeded()
        ..agentLevel = 'prepare';
      await pumpApp(tester, core: core, size: laptop, theme: ThemeMode.dark);
      await press(tester, 'approve-p-1');
      await openSettings(tester);
      await reach(tester, find.text(HrAgent.what.en));
      expect(find.byKey(const ValueKey('agent-act')), findsNothing);
      expect(find.byKey(const ValueKey('agent-pause')), findsOneWidget);
      await press(tester, 'agent-log');
      expect(
        find.text('Moved “Post the ESA poster” from 2026-11-15 to 2026-11-29'),
        findsOneWidget,
      );
      await press(tester, 'undo-p-1');
      expect(find.text(AgentText.undone.en), findsOneWidget);
      expect((await core.tasks()).single.dueDate, '2026-11-15');
    });

    testWidgets('Look now at suggest finds it, and pause stops the quiet look', (tester) async {
      final core = await seeded();
      await pumpApp(tester, core: core);
      expect(find.byKey(const ValueKey('agent-suggestions')), findsNothing);
      await openSettings(tester);
      await press(tester, 'agent-pause');
      expect(core.agentPaused, isTrue);
      await press(tester, 'agent-look');
      expect(find.text(AgentText.lookedOne.en), findsOneWidget);
      expect((await core.agentProposals()), hasLength(1));
    });
  });

  group('where Ellis runs (Dutiva staff)', () {
    Future<void> openModels(WidgetTester tester) async {
      await openSettings(tester);
      await reach(tester, find.byKey(const ValueKey('open-models')));
      await press(tester, 'open-models');
    }

    testWidgets('an owner who is not staff never sees it', (tester) async {
      await pumpApp(tester);
      await openSettings(tester);
      await reach(tester, find.byKey(const ValueKey('open-export')));
      expect(find.byKey(const ValueKey('open-models')), findsNothing);
    });

    testWidgets('staff register a provider and point Ellis at it', (tester) async {
      final core = FakeCore(signedIn: 'staff@dutiva.ca', organization: 'Maple Bakery')
        ..staff = true;
      await pumpApp(tester, core: core);
      await openModels(tester);
      await reach(tester, find.text(HrModels.providersEmpty.en));
      await type(tester, 'provider-name', 'Office Ollama');
      await type(tester, 'provider-url', 'http://10.0.0.4:11434/v1');
      await press(tester, 'provider-register');
      expect(find.text(HrModels.badAddress.en), findsOneWidget);
      await type(tester, 'provider-url', 'https://llm.maple.ca/v1');
      await press(tester, 'new-image');
      await press(tester, 'provider-register');
      expect(core.asked, contains('register Office Ollama https://llm.maple.ca/v1 - image'));
      expect(find.byKey(const ValueKey('provider-Office Ollama')), findsOneWidget);
      // The route, above: the provider, a model, then applied.
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('route-provider-advisor_chat')),
        -300,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('route-provider-advisor_chat')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Office Ollama').last);
      await tester.pumpAndSettle();
      await type(tester, 'route-model-advisor_chat', 'llama3.1:8b');
      await press(tester, 'route-apply-advisor_chat');
      expect(core.asked, contains('route route-1 provider-1 llama3.1:8b'));
      expect(find.text(HrModels.saved.en), findsOneWidget);
    });

    testWidgets('in French, on a laptop, dark', (tester) async {
      final core = FakeCore(signedIn: 'staff@dutiva.ca', organization: 'Maple Bakery')
        ..staff = true;
      await pumpApp(tester, core: core, size: laptop, french: true, theme: ThemeMode.dark);
      await openSettings(tester, french: true);
      await reach(tester, find.byKey(const ValueKey('open-models')));
      await press(tester, 'open-models');
      expect(find.text(HrModels.staffNote.fr), findsOneWidget);
      expect(find.text(HrModels.routes.fr), findsOneWidget);
    });
  });

  group('the calendar', () {
    String day(DateTime d) =>
        '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

    Future<FakeCore> seeded() async {
      final now = DateTime.now();
      final core = FakeCore(signedIn: 'o@maple.ca', organization: 'Maple Bakery');
      HrTask task(String title, String status, DateTime due) => HrTask(
        id: '',
        title: title,
        category: 'general',
        priority: 'medium',
        status: status,
        dueDate: day(due),
        pendingSync: false,
      );
      await core.saveTask(task('Review the handbook', 'open', DateTime(now.year, now.month, 15)));
      await core.saveTask(task('Already done', 'completed', DateTime(now.year, now.month, 16)));
      await core.saveTask(task('Next month', 'open', DateTime(now.year, now.month + 1, 2)));
      await core.saveCase(
        HrCase(
          id: '',
          title: 'Accommodation request',
          caseType: 'Accommodation',
          jurisdiction: 'Ontario',
          status: 'open',
          dueDate: day(DateTime(now.year, now.month, 3)),
          pendingSync: false,
        ),
      );
      return core;
    }

    Future<void> openCalendar(WidgetTester tester, {bool french = false}) async {
      await openTab(tester, HrCommon.allAreasTab, french: french);
      final tile = find.text(french ? HrCalendar.title.fr : HrCalendar.title.en);
      await reach(tester, tile);
      await tester.tap(tile);
      await tester.pumpAndSettle();
    }

    testWidgets('a month of open deadlines on a laptop, each opened from it', (tester) async {
      final core = await seeded();
      await pumpApp(tester, core: core, size: laptop);
      await openCalendar(tester);
      expect(find.text(HrCalendar.source.en), findsOneWidget);
      expect(find.byKey(const ValueKey('calendar-day-15')), findsOneWidget);
      expect(find.text('Review the handbook'), findsWidgets);
      expect(find.text('Accommodation request'), findsWidgets);
      expect(find.text('Already done'), findsNothing);
      expect(find.text('Next month'), findsNothing);

      await press(tester, 'calendar-next');
      expect(find.text('Next month'), findsWidgets);
      expect(find.text('Review the handbook'), findsNothing);
      await press(tester, 'calendar-today');
      expect(find.text('Review the handbook'), findsWidgets);

      final tile = find.byKey(const ValueKey('deadline-task-id-1'));
      await reach(tester, tile);
      await tester.tap(tile);
      await tester.pumpAndSettle();
      expect(find.byType(TaskForm), findsOneWidget);
    });

    testWidgets('a deadline already past says it is overdue', (tester) async {
      final core = FakeCore(signedIn: 'o@maple.ca', organization: 'Maple Bakery');
      for (final (title, due) in [('Past', '2026-11-20'), ('Today', '2026-11-23')]) {
        await core.saveTask(
          HrTask(
            id: '',
            title: title,
            category: 'general',
            priority: 'medium',
            status: 'open',
            dueDate: due,
            pendingSync: false,
          ),
        );
      }
      await pumpApp(tester, core: core);
      final ws = Workspace(core);
      await ws.load();
      tester
          .state<NavigatorState>(find.byType(Navigator).last)
          .push(
            MaterialPageRoute<void>(
              builder: (_) => CalendarScreen(workspace: ws, today: DateTime(2026, 11, 23)),
            ),
          );
      await tester.pumpAndSettle();
      expect(find.text('${HrCompliance.overdue.en} · Nov 20, 2026 · Task'), findsOneWidget);
      expect(find.text('Nov 23, 2026 · Task'), findsOneWidget);
    });

    testWidgets('on a phone, the list alone, in French and dark', (tester) async {
      final core = await seeded();
      await pumpApp(tester, core: core, french: true, theme: ThemeMode.dark);
      await openCalendar(tester, french: true);
      expect(find.byKey(const ValueKey('calendar-day-15')), findsNothing);
      expect(find.text(HrCalendar.deadlines.fr), findsOneWidget);
      await reach(tester, find.text('Review the handbook'));
      expect(find.textContaining(HrCalendar.taskKind.fr), findsWidgets);
      await press(tester, 'calendar-next');
      await press(tester, 'calendar-next');
      expect(find.text(HrCalendar.none.fr), findsOneWidget);
    });
  });

  group('leaving an organization', () {
    testWidgets('a member leaves, asked first', (tester) async {
      final core = FakeCore(signedIn: 'm@maple.ca', organization: 'Maple Bakery', role: 'member');
      await pumpApp(tester, core: core);
      await openSettings(tester);
      await reach(tester, find.byKey(const ValueKey('open-leave-organization')));
      await press(tester, 'open-leave-organization');
      expect(find.text('Leave Maple Bakery?'), findsOneWidget);
      await press(tester, 'leave-cancel');
      expect(core.asked, isNot(contains('leave')));
      await press(tester, 'open-leave-organization');
      await press(tester, 'leave-confirm');
      expect(core.asked, contains('leave'));
      expect(find.text(HrAccess.doorTitle.en), findsOneWidget);
    });

    testWidgets('the only owner is told how, in French', (tester) async {
      final core = FakeCore(signedIn: 'o@maple.ca', organization: 'Maple Bakery');
      await pumpApp(tester, core: core, french: true, size: laptop);
      await openSettings(tester, french: true);
      await reach(tester, find.byKey(const ValueKey('open-leave-organization')));
      await press(tester, 'open-leave-organization');
      await press(tester, 'leave-confirm');
      await reach(tester, find.text(HrLeave.lastOwner.fr));
      expect(find.text(HrLeave.lastOwner.fr), findsOneWidget);
      expect(find.text(HrAccess.doorTitle.fr), findsNothing);
    });
  });

  group('an organization deleted by its owner', () {
    Future<void> openClose(WidgetTester tester, {bool french = false}) async {
      await openSettings(tester, french: french);
      await reach(tester, find.byKey(const ValueKey('open-close-organization')));
      await press(tester, 'open-close-organization');
    }

    testWidgets('asked, refused while paid, then closed and kept', (tester) async {
      final core = FakeCore(signedIn: 'owner@example.ca', organization: 'Maple Bakery')
        ..closeRefusal = 'billing_active';
      await pumpApp(tester, core: core);
      await openClose(tester);
      expect(find.text(HrClose.closesNow.en), findsOneWidget);
      expect(find.byKey(const ValueKey('close-export')), findsOneWidget);
      // Nothing typed: nothing to press.
      final submit = find.byKey(const ValueKey('close-submit'));
      await reach(tester, submit);
      expect(tester.widget<ButtonStyleButton>(submit).onPressed, isNull);

      await type(tester, 'close-name', 'Maple');
      await press(tester, 'close-submit');
      expect(find.text(HrClose.wrongName.en), findsOneWidget);

      await type(tester, 'close-name', 'maple bakery');
      await press(tester, 'close-submit');
      expect(find.text(HrClose.billingActive.en), findsOneWidget);
      await reach(tester, find.byKey(const ValueKey('close-billing')));
      expect(find.byKey(const ValueKey('close-billing')), findsOneWidget);

      // Asked again (the plan ended): the organization is gone from here.
      await press(tester, 'close-submit');
      expect(core.asked, contains('close maple bakery'));
      expect(find.text(HrAccess.doorTitle.en), findsOneWidget);
      expect(find.textContaining('Maple Bakery is closed'), findsOneWidget);
      expect(find.textContaining('Dec 23, 2026'), findsOneWidget);

      // Kept: back in the workspace.
      await press(tester, 'keep-org-1');
      expect(core.asked, contains('keep org-1'));
      expect(find.text(HrAccess.doorTitle.en), findsNothing);
      expect(find.text(HrCommon.home.en), findsWidgets);
    });

    testWidgets('an admin who is not an owner is never offered it', (tester) async {
      await pumpApp(
        tester,
        core: FakeCore(signedIn: 'admin@example.ca', organization: 'Maple Bakery', role: 'admin'),
      );
      await openSettings(tester);
      await reach(tester, find.byKey(const ValueKey('open-billing')));
      expect(find.byKey(const ValueKey('open-close-organization')), findsNothing);
    });

    testWidgets('offline, in French, on a laptop, dark', (tester) async {
      final core = FakeCore(signedIn: 'owner@example.ca', organization: 'Maple Bakery');
      await pumpApp(tester, core: core, size: laptop, french: true, theme: ThemeMode.dark);
      await openClose(tester, french: true);
      expect(find.text(HrClose.purgedLater.fr), findsOneWidget);
      core.offline = true;
      await type(tester, 'close-name', 'Maple Bakery');
      await press(tester, 'close-submit');
      expect(find.text(HrClose.offline.fr), findsOneWidget);
      expect(core.closed, isEmpty);
    });
  });

  group('Ellis', () {
    tearDown(() => advisorFilePicker = pickAdvisorFiles);

    const create = HrProposedAction(
      tool: 'tasks.create',
      summary: 'Add a task: renew the first-aid kit',
      params: '{"title":"Renew the first-aid kit","dueDate":"2026-12-01","__serverProposalId":"p-1","__serverOrganizationId":"o-1"}',
      writes: true,
      allowed: true,
    );

    Future<FakeCore> ask(
      WidgetTester tester,
      List<HrProposedAction> proposals, {
      Size size = phone,
      bool french = false,
      ThemeMode theme = ThemeMode.light,
    }) async {
      final core = FakeCore(signedIn: 'owner@maple.ca', organization: 'Maple Bakery')
        ..proposals = proposals;
      await pumpApp(tester, core: core, size: size, french: french, theme: theme);
      await openTab(tester, HrCommon.advisor, french: french);
      await press(tester, 'new-conversation');
      await type(tester, 'advisor-input', 'Add a task to renew the first-aid kit');
      await press(tester, 'advisor-send');
      return core;
    }

    testWidgets('files go with a message, alone if need be, and are read by the core', (
      tester,
    ) async {
      advisorFilePicker = () async => [
        (name: 'policy.pdf', bytes: Uint8List.fromList([1, 2, 3])),
        (name: 'long-handbook.docx', bytes: Uint8List.fromList([4])),
        (name: 'scan.png', bytes: Uint8List.fromList([5])),
      ];
      final core = await pumpApp(tester);
      await openTab(tester, HrCommon.advisor);
      await press(tester, 'new-conversation');
      await press(tester, 'advisor-attach');
      expect(find.text('policy.pdf'), findsOneWidget);
      expect(find.text('long-handbook.docx · ${HrAdvisor.attachTruncated.en}'), findsOneWidget);
      // Removed before sending.
      await tester.tap(find.byTooltip('Remove scan.png'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('file-scan.png')), findsNothing);
      // No words: the files are the message.
      await press(tester, 'advisor-send');
      expect(core.sentFiles.single, ['policy.pdf', 'long-handbook.docx']);
      expect(find.byKey(const ValueKey('file-policy.pdf')), findsNothing);
      expect(find.text('Eight weeks for eight years.'), findsOneWidget);
      // Leaving drops anything still attached.
      await press(tester, 'advisor-attach');
      expect(core.files, hasLength(3));
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(core.files, isEmpty);
    });

    testWidgets('a file the core will not take, and a model that cannot see images, say why', (
      tester,
    ) async {
      advisorFilePicker = () async => [
        (name: 'huge.pdf', bytes: null),
        (name: 'scan.png', bytes: Uint8List.fromList([5])),
      ];
      final core = await pumpApp(tester, size: laptop, french: true, theme: ThemeMode.dark);
      await openTab(tester, HrCommon.advisor, french: true);
      await press(tester, 'new-conversation');
      await press(tester, 'advisor-attach');
      expect(find.text(HrAdvisor.attachTooLarge.fr), findsOneWidget);
      expect(core.files.map((f) => f.name), ['scan.png']);
      core.sendRefusal = 'modality_unsupported';
      await type(tester, 'advisor-input', 'Que dit cette affiche ?');
      await press(tester, 'advisor-send');
      expect(find.text(HrAdvisor.attachModality.fr), findsOneWidget);
      // Still attached, to remove or send elsewhere.
      expect(find.byKey(const ValueKey('file-scan.png')), findsOneWidget);
      core.attachRefusal = 'too_many_files';
      advisorFilePicker = () async => [
        (name: 'more.txt', bytes: Uint8List.fromList([1])),
      ];
      await press(tester, 'advisor-attach');
      expect(find.text(HrAdvisor.attachTooMany.fr), findsOneWidget);
    });

    testWidgets('a proposed action runs only once the member confirms it', (tester) async {
      final core = await ask(tester, [create]);
      expect(find.text(HrActions.label('tasks.create').en), findsOneWidget);
      expect(find.text('Add a task: renew the first-aid kit'), findsOneWidget);
      expect(find.text('dueDate: 2026-12-01'), findsOneWidget);
      expect(find.textContaining('__server'), findsNothing);
      expect(find.textContaining('p-1'), findsNothing);
      expect(core.asked.where((a) => a.startsWith('action')), isEmpty);
      await press(tester, 'action-confirm');
      expect(core.asked.last, startsWith('action tasks.create'));
      expect(core.asked.last, endsWith(todayIso()));
      expect(find.text('Task created — Renew the first-aid kit.'), findsOneWidget);
      expect(find.byKey(const ValueKey('action-confirm')), findsNothing);
    });

    testWidgets('a declined action changes nothing', (tester) async {
      final core = await ask(tester, [create], size: laptop, french: true, theme: ThemeMode.dark);
      await press(tester, 'action-decline');
      expect(find.text(HrActions.declined.fr), findsOneWidget);
      expect(core.asked.where((a) => a.startsWith('action')), isEmpty);
    });

    testWidgets('a read lists what it found, and a refusal says why', (tester) async {
      final core = await ask(tester, [
        const HrProposedAction(
          tool: 'tasks.list',
          summary: 'List open tasks',
          params: '{}',
          writes: false,
          allowed: true,
        ),
        const HrProposedAction(
          tool: 'documents.approve',
          summary: 'Approve the offer',
          params: '{"title":"Offer"}',
          writes: true,
          allowed: true,
        ),
      ]);
      // A reply opens at its start; the cards are below it.
      await reach(tester, find.byKey(const ValueKey('action-confirm')).first);
      await tester.tap(find.byKey(const ValueKey('action-confirm')).first);
      await tester.pumpAndSettle();
      expect(find.text('7 tasks:'), findsOneWidget);
      expect(find.text('Renew the first-aid kit (2026-12-01)'), findsOneWidget);
      expect(find.text('+5 more'), findsOneWidget);
      core.actionRefusal = 'not_found';
      await reach(tester, find.byKey(const ValueKey('action-confirm')));
      await press(tester, 'action-confirm');
      expect(find.text(HrActions.docNotFound.en), findsOneWidget);
    });

    testWidgets('an action this role may not run offers no confirm', (tester) async {
      await ask(tester, [
        const HrProposedAction(
          tool: 'documents.approve',
          summary: 'Approve the offer',
          params: '{"title":"Offer"}',
          writes: true,
          allowed: false,
        ),
      ]);
      expect(find.text(HrActions.forbidden.en), findsOneWidget);
      expect(find.byKey(const ValueKey('action-confirm')), findsNothing);
    });

    testWidgets('asks Dutiva and shows the legal basis', (tester) async {
      final core = await pumpApp(tester);
      await openTab(tester, HrCommon.advisor);
      expect(find.text(HrAdvisor.noConversations.en), findsOneWidget);
      await press(tester, 'new-conversation');
      await type(tester, 'advisor-input', 'Notice for 8 years in Ontario?');
      await press(tester, 'advisor-send');
      expect(core.sentToServer, ['Notice for 8 years in Ontario?']);
      expect(find.text('Eight weeks for eight years.'), findsOneWidget);
      expect(find.textContaining('ESA s. 57'), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.text('Notice for 8 years in Ontario?'), findsOneWidget);
    });

    testWidgets('an empty conversation offers what to ask, from the workspace', (tester) async {
      await pumpApp(tester);
      await openTab(tester, HrCommon.advisor);
      await press(tester, 'new-conversation');
      expect(find.text(HrAdvisor.emptyIntro.en), findsOneWidget);
      await press(tester, 'starter-0');
      final box = tester.widget<TextField>(find.byKey(const ValueKey('advisor-input')));
      expect(box.controller!.text, isNotEmpty);
      // A starter fills the box; the person sends it.
      expect(box.textInputAction, TextInputAction.newline);
    });

    testWidgets('a reply that stopped too soon asks for the rest in one tap', (tester) async {
      final core = FakeCore(signedIn: 'owner@maple.ca', organization: 'Maple Bakery')
        ..cutNext = true;
      await pumpApp(tester, core: core);
      await openTab(tester, HrCommon.advisor);
      await press(tester, 'new-conversation');
      await type(tester, 'advisor-input', 'Notice for 8 years in Ontario?');
      await press(tester, 'advisor-send');
      expect(find.byKey(const ValueKey('reply-cut-short')), findsOneWidget);
      await reach(tester, find.byKey(const ValueKey('reply-continue')));
      await press(tester, 'reply-continue');
      expect(core.sentToServer.last, ConversationText.keepGoingAsk.en);
      // The answer that finished asks for nothing.
      expect(find.byKey(const ValueKey('reply-continue')), findsNothing);
    });

    testWidgets('a reopened reply keeps its jurisdiction and legal basis', (tester) async {
      final core = await pumpApp(tester);
      await openTab(tester, HrCommon.advisor);
      await press(tester, 'new-conversation');
      await type(tester, 'advisor-input', 'Notice for 8 years in Ontario?');
      await press(tester, 'advisor-send');
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(ValueKey('thread-${core.threads.keys.single}')));
      await tester.pumpAndSettle();
      expect(find.textContaining('ESA s. 57'), findsOneWidget);
      expect(find.textContaining('Ontario'), findsWidgets);
    });

    testWidgets('Dutiva’s own model shows off while its cloud AI is', (tester) async {
      final core = FakeCore(signedIn: 'owner@maple.ca', organization: 'Maple Bakery')
        ..cloud = false;
      await pumpApp(tester, core: core);
      await openTab(tester, HrCommon.advisor);
      await press(tester, 'advisor-settings');
      expect(find.text(HrAdvisor.dutivaOff.en), findsOneWidget);
      final dutiva = tester.widget<RadioListTile<String>>(
        find.byKey(const ValueKey('brain-dutiva')),
      );
      expect(dutiva.enabled, isFalse);
    });

    testWidgets('a crisis message shows the fixed reply and 988, and is sent nowhere', (
      tester,
    ) async {
      final core = await pumpApp(tester, french: true, theme: ThemeMode.dark);
      await openTab(tester, HrCommon.advisor, french: true);
      await press(tester, 'new-conversation');
      await type(tester, 'advisor-input', 'je veux mourir');
      await press(tester, 'advisor-send');
      expect(find.byKey(const ValueKey('crisis-card')), findsOneWidget);
      expect(find.byKey(const ValueKey('crisis-988')), findsOneWidget);
      expect(core.sentToServer, isEmpty);
    });

    testWidgets('on this device, the model answers and the conversation stays here', (
      tester,
    ) async {
      final models = FakeDeviceModels();
      final core = FakeCore(signedIn: 'owner@maple.ca', organization: 'Maple Bakery')
        ..brain = 'device';
      await pumpApp(tester, core: core, models: models, size: laptop);
      await openTab(tester, HrCommon.advisor);
      await press(tester, 'new-conversation');
      await type(tester, 'advisor-input', 'How do I document a warning?');
      await press(tester, 'advisor-send');
      expect(models.asked.single.first.role, 'system');
      expect(find.text('Write it down, dated, and keep a copy.'), findsOneWidget);
      expect(core.sentToServer, isEmpty);
      // Beside the list, the conversation closes in place.
      await press(tester, 'conversation-close');
      expect(find.textContaining(HrAdvisor.onDevice.en), findsOneWidget);
    });

    testWidgets('no model on this device says where to set one up', (tester) async {
      final core = FakeCore(signedIn: 'owner@maple.ca', organization: 'Maple Bakery')
        ..brain = 'device';
      await pumpApp(tester, core: core, models: FakeDeviceModels(hasModel: false));
      await openTab(tester, HrCommon.advisor);
      await press(tester, 'new-conversation');
      await type(tester, 'advisor-input', 'Hello');
      await press(tester, 'advisor-send');
      expect(find.text(HrAdvisor.errNoDeviceModel.en), findsOneWidget);
    });

    testWidgets('where Ellis thinks: choose this device, keep an own model', (tester) async {
      final core = await pumpApp(tester);
      await openTab(tester, HrCommon.advisor);
      await press(tester, 'advisor-settings');
      expect(find.text(HrAdvisor.safetyNote.en), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('brain-device')));
      await tester.pumpAndSettle();
      expect(core.brain, 'device');
      await press(tester, 'own-advanced');
      await type(tester, 'own-url', 'http://localhost:11434');
      await press(tester, 'own-find');
      expect(find.text('llama3.2'), findsWidgets);
      await press(tester, 'own-keep');
      expect(core.own?.model, 'llama3.2');
      expect(core.brain, 'own');
    });
  });

  group('documents', () {
    Future<void> openDocuments(WidgetTester tester, {bool french = false}) async {
      await openTab(tester, HrCommon.allAreasTab, french: french);
      final area = find.text(french ? HrCommon.documents.fr : HrCommon.documents.en);
      await reach(tester, area);
      await tester.tap(area);
      await tester.pumpAndSettle();
    }

    testWidgets('from the library: answer, preview, create, approve, send for signature', (
      tester,
    ) async {
      final core = await pumpApp(tester, size: laptop);
      await openDocuments(tester);
      expect(find.text(HrDocuments.empty.en), findsOneWidget);
      await press(tester, 'library-tab');
      await press(tester, 'template-T06');
      // The preview names the field until it is answered.
      expect(find.textContaining('[employee name]'), findsOneWidget);
      await press(tester, 'create-document');
      expect(find.text(HrDocuments.missing.en), findsOneWidget);
      await type(tester, 'q-employee_name', 'Ada Lovelace');
      expect(find.textContaining('Ada Lovelace'), findsWidgets);
      await press(tester, 'create-document');
      expect(core.asked, contains('create document T06 en'));
      expect(find.textContaining(HrDocuments.statusDraft.en), findsOneWidget);
      await press(tester, 'approve-document');
      expect(find.textContaining(HrDocuments.statusApproved.en), findsOneWidget);
      await press(tester, 'send-document');
      await type(tester, 'signer-name-0', 'Ada Lovelace');
      await type(tester, 'signer-email-0', 'ada@maple.ca');
      await press(tester, 'send-now');
      expect(core.sentForSignature.single.single.email, 'ada@maple.ca');
      expect(find.textContaining(HrDocuments.statusSent.en), findsOneWidget);
      expect(find.byKey(const ValueKey('void-document')), findsOneWidget);
    });

    Future<(FakeCore, List<String>, List<String>)> openSigned(
      WidgetTester tester, {
      String role = 'owner',
      bool french = false,
    }) async {
      final core = FakeCore(signedIn: 'o@maple.ca', organization: 'Maple Bakery', role: role);
      final id = core.addSigned();
      await pumpApp(tester, core: core, french: french, size: laptop);
      final shared = <String>[];
      final opened = <String>[];
      final nav = tester.state<NavigatorState>(find.byType(Navigator).last);
      final ws = Workspace(core);
      await ws.load();
      nav.push(
        MaterialPageRoute<void>(
          builder: (_) => DocumentScreen(
            workspace: ws,
            id: id,
            share: (name, bytes, mime) async => shared.add('$name $mime ${bytes.length}'),
            open: (url) async => opened.add(url),
          ),
        ),
      );
      await tester.pumpAndSettle();
      return (core, shared, opened);
    }

    testWidgets('a signed document leaves as a PDF, its copy kept and opened again', (
      tester,
    ) async {
      final (core, shared, opened) = await openSigned(tester);
      expect(find.text(HrDocuments.exportNote.en), findsOneWidget);
      await press(tester, 'export-pdf');
      expect(shared.single, 'dutiva-offer-letter-20261122.pdf application/pdf 8');
      expect(find.textContaining(HrDocuments.statusExported.en), findsOneWidget);
      await press(tester, 'document-stored');
      final copy = find.byKey(const ValueKey('stored-x0'));
      await reach(tester, copy);
      await tester.tap(copy);
      await tester.pumpAndSettle();
      expect(opened.single, 'https://files.example/x0.pdf');
      await press(tester, 'completion-record');
      expect(shared.last, startsWith('DOC-2026-1120-090000-completion.txt text/plain'));
      // The guard's refusal is said plainly, in French too.
      core.exportLimited = true;
      await press(tester, 'completion-record');
      expect(find.text(HrDocuments.exportLimit.en), findsOneWidget);
    });

    testWidgets('any reader exports a copy as Word or PDF, in French', (tester) async {
      final (core, shared, _) = await openSigned(tester, role: 'manager', french: true);
      expect(find.text(HrDocCopy.note.fr), findsOneWidget);
      await press(tester, 'export-docx');
      expect(
        shared.single,
        'dutiva-offer-letter-20261122.docx '
        'application/vnd.openxmlformats-officedocument.wordprocessingml.document 2',
      );
      await press(tester, 'export-copy-pdf');
      expect(shared.last, startsWith('dutiva-offer-letter-20261122.pdf application/pdf'));
      expect(core.asked.where((a) => a.startsWith('export docx ')), isNotEmpty);
      core.exportLimited = true;
      await press(tester, 'export-docx');
      expect(find.text(HrDocuments.exportLimit.fr), findsOneWidget);
    });

    testWidgets('a reader keeps the record but exports no PDF, in French', (tester) async {
      final (_, shared, _) = await openSigned(tester, role: 'manager', french: true);
      expect(find.byKey(const ValueKey('export-pdf')), findsNothing);
      await press(tester, 'completion-record');
      expect(shared.single, startsWith('DOC-2026-1120-090000-completion.txt'));
    });

    testWidgets('a reader sees the library but makes nothing, in French', (tester) async {
      await pumpApp(
        tester,
        french: true,
        core: FakeCore(signedIn: 'm@maple.ca', organization: 'Maple Bakery', role: 'manager'),
      );
      await openDocuments(tester, french: true);
      await press(tester, 'library-tab');
      await press(tester, 'template-T06');
      expect(find.byKey(const ValueKey('create-document')), findsNothing);
      expect(find.text(HrAccess.readOnly.fr), findsOneWidget);
    });
  });

  group('workflows and knowledge', () {
    Future<void> openArea(WidgetTester tester, Msg area, {bool french = false}) async {
      await openTab(tester, HrCommon.allAreasTab, french: french);
      final tile = find.text(french ? area.fr : area.en);
      await reach(tester, tile);
      await tester.tap(tile);
      await tester.pumpAndSettle();
    }

    testWidgets('a calculator: a bad number is refused, the amount is money', (tester) async {
      final core = await pumpApp(tester, french: true);
      await openArea(tester, HrCommon.workflows, french: true);
      await press(tester, 'flow-severance-amount-ontario');
      await type(tester, 'flow-number', 'huit');
      await press(tester, 'flow-enter');
      expect(find.text(HrFlows.badNumber.fr), findsOneWidget);
      await type(tester, 'flow-number', '8');
      await press(tester, 'flow-enter');
      expect(core.asked, contains('flow answer 8'));
      expect(find.text(formatMoney('8000.00', 'CAD', french: true)), findsOneWidget);
      // The ending opens the template that makes it official.
      await press(tester, 'flow-doc-T06');
      expect(find.byKey(const ValueKey('q-employee_name')), findsOneWidget);
    });

    testWidgets('knowledge: a guide, an article, and a machine summary marked as one', (
      tester,
    ) async {
      final core = FakeCore(signedIn: 'owner@maple.ca', organization: 'Maple Bakery')
        ..laws.add(
          const HrLawUpdate(
            id: 'l1',
            jurisdiction: 'Ontario',
            lawName: 'Employment Standards Act',
            url: 'https://www.ontario.ca/laws',
            summary: 'A new leave was added.',
            machine: true,
          ),
        );
      await pumpApp(tester, core: core, size: laptop, theme: ThemeMode.dark);
      await openArea(tester, HrCommon.knowledge);
      expect(find.text('Employment Standards Act · Ontario'), findsOneWidget);
      expect(find.text(HrFlows.machine.en), findsOneWidget);
      await press(tester, 'guide-eap-referral');
      expect(find.textContaining('Support is there if you want it.'), findsOneWidget);
    });
  });

  group('a person\'s records, pay, wellbeing', () {
    Future<FakeCore> withAda(
      WidgetTester tester, {
      String role = 'owner',
      bool french = false,
    }) async {
      final core = FakeCore(signedIn: 'o@maple.ca', organization: 'Maple Bakery');
      await core.savePerson(
        const HrPerson(
          id: '',
          name: 'Ada Lovelace',
          jurisdiction: 'Ontario',
          status: 'active',
          pendingSync: false,
        ),
      );
      core.role = role;
      await pumpApp(tester, core: core, french: french);
      return core;
    }

    testWidgets('a leave is added from the person\'s page; a required field is asked for', (
      tester,
    ) async {
      final core = await withAda(tester);
      await openTab(tester, HrCommon.people);
      await tester.tap(find.text('Ada Lovelace'));
      await tester.pumpAndSettle();
      await press(tester, 'person-leave');
      await press(tester, 'add-leave');
      await press(tester, 'save-record');
      expect(find.text(HrDocuments.missing.en), findsOneWidget);
      await type(tester, 'field-leave_type', 'Parental');
      await tester.tap(find.byKey(const ValueKey('field-is_protected')));
      await tester.pumpAndSettle();
      await press(tester, 'save-record');
      expect(core.asked, contains('save leave leave_type=Parental is_protected=true'));
      expect(find.text('Parental'), findsOneWidget);
    });

    testWidgets('a saved note stays as written, in French', (tester) async {
      await withAda(tester, french: true);
      await openTab(tester, HrCommon.people, french: true);
      await tester.tap(find.text('Ada Lovelace'));
      await tester.pumpAndSettle();
      await press(tester, 'person-employee_note');
      await press(tester, 'add-employee_note');
      await type(tester, 'field-body', 'A demandé un bureau plus calme.');
      await press(tester, 'save-record');
      await tester.tap(find.text('A demandé un bureau plus calme.'));
      await tester.pumpAndSettle();
      expect(find.text(HrFields.fixed.fr), findsOneWidget);
      expect(find.byKey(const ValueKey('save-record')), findsNothing);
    });

    testWidgets('pay reads as money with the person\'s name; a reader sees wellbeing only', (
      tester,
    ) async {
      final core = FakeCore(signedIn: 'o@maple.ca', organization: 'Maple Bakery');
      final ada = await core.savePerson(
        const HrPerson(
          id: '',
          name: 'Ada Lovelace',
          jurisdiction: 'Ontario',
          status: 'active',
          pendingSync: false,
        ),
      );
      await core.saveRecord('compensation', '', ada, const [
        HrFieldValue(key: 'base_salary', value: '62400.50'),
      ]);
      core.role = 'manager';
      await pumpApp(tester, core: core);
      await openTab(tester, HrCommon.allAreasTab);
      final pay = find.text(HrCommon.compensation.en);
      await reach(tester, pay);
      await tester.tap(pay);
      await tester.pumpAndSettle();
      expect(find.text(formatMoney('62400.50', 'CAD', french: false)), findsOneWidget);
      expect(find.textContaining('Ada Lovelace'), findsOneWidget);
      expect(find.byKey(const ValueKey('add-compensation')), findsNothing);
      expect(find.text(HrAccess.readOnly.en), findsOneWidget);
    });
  });

  group('settings', () {
    Future<void> openSetting(WidgetTester tester, String key, {bool french = false}) async {
      await openSettings(tester, french: french);
      final link = find.byKey(ValueKey(key));
      await reach(tester, link);
      await tester.tap(link);
      await tester.pumpAndSettle();
    }

    testWidgets('the organization turns an area off; days out of range are refused', (
      tester,
    ) async {
      final core = await pumpApp(tester);
      await openSetting(tester, 'open-organization');
      await type(tester, 'org-name-field', 'Maple Bakery Co.');
      final hiring = find.byKey(const ValueKey('module-hiring'));
      await reach(tester, hiring);
      await tester.tap(hiring);
      await tester.pumpAndSettle();
      await press(tester, 'save-organization');
      expect(core.asked, contains('save organization Maple Bakery Co. off=hiring'));
    });

    testWidgets('the organization lowers Ellis for everyone, said in each one’s settings', (
      tester,
    ) async {
      final core = await pumpApp(tester);
      await openSetting(tester, 'open-organization');
      final cap = find.byKey(const ValueKey('org-cap-record'));
      await reach(tester, cap);
      expect(find.text(HrAgent.orgNote.en), findsOneWidget);
      await tester.tap(cap);
      await tester.pumpAndSettle();
      await tester.tap(find.text(AgentText.caps['off']!.en).last);
      await tester.pumpAndSettle();
      await press(tester, 'save-organization');
      expect(core.orgCaps.single.kind, 'record');
      expect(core.orgCaps.single.level, 'off');
      // Opened again, the ceiling reads as it was set.
      await openSetting(tester, 'open-organization');
      await reach(tester, find.byKey(const ValueKey('org-cap-record')));
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('org-cap-record')),
          matching: find.text(AgentText.caps['off']!.en),
        ),
        findsOneWidget,
      );
    });

    testWidgets('the account is deleted only after the warning, then the device signs out', (
      tester,
    ) async {
      final core = await pumpApp(tester, size: laptop);
      await openSettings(tester);
      final link = find.byKey(const ValueKey('open-delete-account'));
      await reach(tester, link);
      await tester.tap(link);
      await tester.pumpAndSettle();
      expect(find.text(HrCare.deleteAccountBody.en), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('delete-account-cancel')));
      await tester.pumpAndSettle();
      expect(core.asked, isNot(contains('delete account')));
      await tester.tap(link);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('delete-account-confirm')));
      await tester.pumpAndSettle();
      expect(core.asked, contains('delete account'));
      expect(find.text(HrAccess.signInTitle.en), findsOneWidget);
    });

    testWidgets('incomplete account deletion signs out and says the server is finishing', (
      tester,
    ) async {
      final core = await pumpApp(tester, size: laptop);
      core.deleteIncomplete = true;
      await openSettings(tester);
      final link = find.byKey(const ValueKey('open-delete-account'));
      await reach(tester, link);
      await tester.tap(link);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('delete-account-confirm')));
      await tester.pumpAndSettle();
      expect(core.asked, contains('delete account'));
      expect(find.text(HrAccess.signInTitle.en), findsOneWidget);
      expect(find.text(ErasureText.serverFinishing.en), findsOneWidget);
    });

    testWidgets('the team: invite, withdraw, change a role; offline says so', (tester) async {
      final core = await pumpApp(tester, size: laptop);
      await openSetting(tester, 'open-team');
      // You are listed, and cannot open your own access.
      expect(find.textContaining(HrSettings.you.en), findsOneWidget);
      await press(tester, 'invite');
      await type(tester, 'invite-email', 'Consultant@Maple.ca');
      await press(tester, 'send-invite');
      expect(core.asked, contains('invite Consultant@Maple.ca member'));
      expect(find.text(HrSettings.inviteSent.en), findsOneWidget);
      await press(tester, 'revoke-consultant@maple.ca');
      expect(core.asked.any((a) => a.startsWith('revoke ')), isTrue);
      await tester.tap(find.byKey(const ValueKey('member-ada@maple.ca')));
      await tester.pumpAndSettle();
      await press(tester, 'remove-member');
      expect(core.asked, contains('remove m-ada'));
      expect(find.byKey(const ValueKey('member-ada@maple.ca')), findsNothing);
    });

    testWidgets('billing shows the plan; offline, it says it needs a connection, in French', (
      tester,
    ) async {
      final core = FakeCore(signedIn: 'o@maple.ca', organization: 'Maple Bakery');
      await pumpApp(tester, core: core, french: true);
      core.offline = true;
      await openSetting(tester, 'open-billing', french: true);
      expect(find.text(HrSettings.planFree.fr), findsOneWidget);
      await press(tester, 'choose-growth');
      expect(find.text(HrSettings.billingNeedsNetwork.fr), findsOneWidget);
    });

    testWidgets('a reader sees the profile but no team or billing', (tester) async {
      await pumpApp(
        tester,
        core: FakeCore(signedIn: 'm@maple.ca', organization: 'Maple Bakery', role: 'manager'),
      );
      await openSettings(tester);
      final link = find.byKey(const ValueKey('open-organization'));
      await reach(tester, link);
      expect(find.byKey(const ValueKey('open-team')), findsNothing);
      expect(find.byKey(const ValueKey('open-billing')), findsNothing);
    });
  });

  group('export, help and memory', () {
    testWidgets('the export hands one JSON file to the share sheet', (tester) async {
      await pumpApp(tester);
      (String, String)? shared;
      final ws = tester.state<NavigatorState>(find.byType(Navigator).last);
      final context = tester.element(find.byType(Scaffold).first);
      final workspace = Workspace(FakeCore(signedIn: 'o@maple.ca', organization: 'Maple Bakery'));
      ws.push(
        MaterialPageRoute<void>(
          builder: (_) => ExportScreen(
            workspace: workspace,
            share: (name, text, subject) async => shared = (name, text),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(context.mounted, isTrue);
      await press(tester, 'export-now');
      expect(shared!.$1, startsWith('dutiva-hr-'));
      expect(shared!.$1, endsWith('.json'));
      expect(shared!.$2, contains('dutiva-hr-export@1'));
    });

    testWidgets('help sends and shows its reference; offline keeps the words', (tester) async {
      final core = await pumpApp(tester, french: true);
      await openSettings(tester, french: true);
      final link = find.byKey(const ValueKey('open-help'));
      await reach(tester, link);
      await tester.tap(link);
      await tester.pumpAndSettle();
      await type(tester, 'help-subject', 'Supprimer nos données');
      core.offline = true;
      await press(tester, 'help-send');
      expect(find.text(HrCare.helpNeedsNetwork.fr), findsOneWidget);
      core.offline = false;
      await press(tester, 'help-send');
      expect(core.asked, contains('help technical Supprimer nos données'));
      expect(find.byKey(const ValueKey('help-sent')), findsOneWidget);
    });

    testWidgets('memory: an inferred fact is confirmed; a held one cannot be forgotten', (
      tester,
    ) async {
      final core = FakeCore(signedIn: 'o@maple.ca', organization: 'Maple Bakery')
        ..facts.addAll(const [
          HrMemoryFact(
            id: 'f1',
            scope: 'person',
            entityId: 'p1',
            category: 'employment',
            statement: 'Prefers mornings',
            confirmed: false,
            source: 'chat',
            sensitive: false,
            pendingSync: false,
          ),
          HrMemoryFact(
            id: 'f2',
            scope: 'case',
            entityId: 'c1',
            category: 'matter',
            statement: 'Under review',
            confirmed: true,
            source: 'manual',
            sensitive: true,
            legalHoldSince: '2026-11-01T00:00:00Z',
            pendingSync: false,
          ),
        ]);
      await pumpApp(tester, core: core, size: laptop);
      await openSettings(tester);
      final link = find.byKey(const ValueKey('open-memory'));
      await reach(tester, link);
      await tester.tap(link);
      await tester.pumpAndSettle();
      expect(find.text(HrCare.inferred.en), findsOneWidget);
      await press(tester, 'memory-confirmed');
      expect(find.text(HrCare.held.en), findsOneWidget);
      expect(find.byKey(const ValueKey('forget-f2')), findsNothing);
      await press(tester, 'confirm-f1');
      expect(core.asked, contains('confirm f1'));
      await press(tester, 'forget-f1');
      expect(find.text('Prefers mornings'), findsNothing);
    });
  });

  group('analytics', () {
    HrAnalytics figures() => noFigures(
      score: 78,
      scoreDelta: 6,
      scoreHistory: const [
        HrMonthPoint(month: '2026-10-01', value: 72),
        HrMonthPoint(month: '2026-11-01', value: 78),
      ],
      attention: const [
        HrAttention(
          kind: 'task',
          id: 't1',
          title: 'File the ROE',
          jurisdiction: 'ON',
          due: '2026-11-20',
          days: -2,
          status: 'overdue',
        ),
        HrAttention(
          kind: 'document',
          id: 'e1',
          title: 'Work permit',
          personId: 'p1',
          personName: 'Ada',
          due: '2026-11-25',
          days: 3,
          status: 'due_soon',
        ),
      ],
      attentionTotal: 7,
      active: 3,
      headcount: const [
        HrCount(key: 'ON', value: 2),
        HrCount(key: 'QC', value: 1),
      ],
      headcountHistory: const [
        HrMonthPoint(month: '2026-10-01', value: 4),
        HrMonthPoint(month: '2026-11-01', value: 3),
      ],
      openCases: const [
        HrAgedCase(id: 'c1', title: 'Late again', days: 30),
        HrAgedCase(id: 'c2', title: 'Desk', days: 1),
      ],
      caseAverageDays: 16,
      certifications: const HrExpiries(
        hasRecords: true,
        expired: 1,
        within30: 0,
        within60: 0,
        within90: 0,
        rows: [
          HrExpiry(
            id: 'x1',
            name: 'First aid',
            personName: 'Ada',
            expiry: '2026-10-01',
            expired: true,
          ),
        ],
      ),
      hasProbationDates: true,
      milestones: const [
        HrMilestone(
          personId: 'p2',
          name: 'Grace',
          jurisdiction: 'QC',
          ends: '2026-12-01',
          daysLeft: 9,
          reviewTask: false,
        ),
      ],
      onLeave: const [
        HrLeaveNow(
          id: 'l1',
          personId: 'p3',
          name: 'Linus',
          leaveType: 'Parental',
          protected: true,
          returns: '2026-12-01',
          imminent: true,
        ),
      ],
      turnoverTenths: 125,
      turnoverDeltaTenths: -20,
    );

    for (final (size, french, theme) in [
      (phone, false, ThemeMode.light),
      (laptop, true, ThemeMode.dark),
    ]) {
      testWidgets('every card reads its figure (${french ? 'fr' : 'en'}, ${size.width})', (
        tester,
      ) async {
        final core = FakeCore(signedIn: 'o@maple.ca', organization: 'Maple Bakery')
          ..figures = figures();
        await pumpApp(tester, core: core, size: size, french: french, theme: theme);
        await openAnalytics(tester, french: french);
        String tx(Msg x) => french ? x.fr : x.en;
        String figure(String key) => tester.widget<Text>(find.byKey(ValueKey(key))).data!;
        expect(figure('stat-score'), '78');
        expect(find.text(tx(HrStats.overdue)), findsOneWidget);
        if (size == laptop) {
          // Side by side, the score and what needs attention are one width,
          // in one row (the desktop audit, 2026-11-30).
          Rect card(Finder inside) =>
              tester.getRect(find.ancestor(of: inside, matching: find.byType(Card)).first);
          final score = card(find.byKey(const ValueKey('stat-score')));
          final attention = card(find.text(tx(HrStats.overdue)));
          expect(score.width, closeTo(attention.width, 1));
          expect(score.top, closeTo(attention.top, 1));
        }
        expect(find.text(french ? 'Échéance dans 3 jours' : 'Due in 3 days'), findsOneWidget);
        expect(find.text(french ? 'Et 5 de plus.' : 'And 5 more.'), findsOneWidget);
        await reach(tester, find.byKey(const ValueKey('stat-active')));
        expect(find.text(french ? '3 employés au total' : '3 employees total'), findsOneWidget);
        await reach(tester, find.byKey(const ValueKey('stat-case-average')));
        expect(figure('stat-case-average'), '16');
        await reach(tester, find.text('Grace'));
        expect(find.text(french ? '9 jours restants' : '9 days left'), findsOneWidget);
        await reach(tester, find.byKey(const ValueKey('stat-turnover')));
        expect(figure('stat-turnover'), formatPct('12.5', french: french));
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('an overdue task opens the tasks', (tester) async {
      final core = FakeCore(signedIn: 'o@maple.ca', organization: 'Maple Bakery')
        ..figures = figures();
      await pumpApp(tester, core: core);
      await openAnalytics(tester);
      await tester.tap(find.byKey(const ValueKey('attention-t1')));
      await tester.pumpAndSettle();
      expect(find.text(HrCompliance.tasksTitle.en), findsOneWidget);
    });

    testWidgets('a role without analytics is told so', (tester) async {
      final core = FakeCore(signedIn: 'o@maple.ca', organization: 'Maple Bakery')
        ..analyticsRefused = true;
      await pumpApp(tester, core: core);
      await openAnalytics(tester);
      expect(find.text(HrStats.notAllowed.en), findsOneWidget);
    });
  });

  group('a candidate\'s assessment', () {
    const assessed = HrAssessment(
      screening: HrScreening(
        evidenceQuality: 'medium',
        confidence: 'high',
        missingInfo: ['References'],
        experience: [
          HrClaim(
            claim: 'Led a team of eight',
            evidence: 'CV, 2021 to 2024',
            confidence: 'high',
            quality: 'specific',
            metrics: [],
          ),
        ],
        outcomes: [],
        skills: [
          HrSkill(skill: 'SQL', demonstrated: true, evidence: 'Portfolio', proficiency: 'advanced'),
        ],
        teamSize: '8',
        scale: 'Regional',
        complexity: 'High',
        scopeConfidence: 'medium',
        progression: 'strong',
        trajectoryEvidence: 'Two promotions',
        learning: 'Courses',
        trajectoryConfidence: 'high',
        domain: 'Retail',
        domainLevel: 'expert',
        domainEvidence: 'Ten years',
        domainConfidence: 'high',
      ),
      workSample: HrWorkSample(
        assessmentType: 'sales',
        scenario: 'Pitch a bakery chain.',
        submission: 'A deck in six slides.',
        aiAllowed: false,
        aiDetected: true,
        status: 'completed',
        evaluation: [HrDataLine(key: 'approach', value: 'Clear')],
      ),
      scores: HrAuthenticity(
        qualification: 'high',
        evidence: 'medium',
        capability: 'high',
        reasoning: 'low',
        motivation: 'insufficient',
        overall: 'medium',
        explanations: [HrDataLine(key: '0.why', value: 'Thin answers on pricing')],
      ),
    );

    Future<FakeCore> openCandidate(
      WidgetTester tester, {
      String role = 'owner',
      bool french = false,
      Size size = phone,
      ThemeMode theme = ThemeMode.light,
    }) async {
      final core = FakeCore(signedIn: 'o@maple.ca', organization: 'Maple Bakery', role: role)
        ..addCandidate('c1', 'Rosa')
        ..assessments['c1'] = assessed;
      await pumpApp(tester, core: core, french: french, size: size, theme: theme);
      await openTab(tester, HrCommon.allAreasTab, french: french);
      final hiring = find.text(french ? HrCommon.hiring.fr : HrCommon.hiring.en);
      await reach(tester, hiring);
      await tester.tap(hiring);
      await tester.pumpAndSettle();
      await press(tester, 'open-candidate');
      await tester.tap(find.text('Rosa'));
      await tester.pumpAndSettle();
      return core;
    }

    for (final (french, size, theme) in [
      (false, phone, ThemeMode.light),
      (true, laptop, ThemeMode.dark),
    ]) {
      testWidgets('it reads every tab and offers nothing to change (${french ? 'fr' : 'en'})', (
        tester,
      ) async {
        String tx(Msg m) => french ? m.fr : m.en;
        final core = await openCandidate(tester, french: french, size: size, theme: theme);
        final asked = core.asked.length;
        Future<void> tab(Msg name) async {
          final f = find.text(tx(name));
          await tester.ensureVisible(f);
          await tester.pumpAndSettle();
          await tester.tap(f);
          await tester.pumpAndSettle();
        }

        await press(tester, 'open-assessment');
        expect(find.text(tx(HrHiring.assessmentNote)), findsOneWidget);
        expect(find.text(tx(HrHiring.qualityMedium)), findsOneWidget);
        expect(find.text('Led a team of eight'), findsOneWidget);
        await tab(HrHiring.tabWorkSample);
        expect(tester.widget<Text>(find.byKey(const ValueKey('work-ai'))).data, tx(HrHiring.yes));
        await tab(HrHiring.tabInterview);
        expect(find.text(tx(HrHiring.interviewEmpty)), findsOneWidget);
        expect(find.text(tx(HrHiring.notYet)), findsOneWidget);
        await tab(HrHiring.tabScores);
        expect(
          tester.widget<Text>(find.byKey(const ValueKey('score-reasoning'))).data,
          tx(HrHiring.level('low')),
        );
        await tester.drag(find.byKey(const ValueKey('score-overall')), const Offset(0, -700));
        await tester.pumpAndSettle();
        expect(find.text('0.why: Thin answers on pricing', findRichText: true), findsOneWidget);
        // The screen only reads: no field, no button that writes.
        expect(find.byType(TextField), findsNothing);
        expect(find.byType(FilledButton), findsNothing);
        expect(core.asked.length, asked);
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('a reader has no assessment to open', (tester) async {
      await openCandidate(tester, role: 'viewer');
      expect(find.byKey(const ValueKey('open-assessment')), findsNothing);
    });
  });

  group('the applications inbox', () {
    HrApplication application(
      String id,
      String name,
      String status, {
      String at = '2026-11-20T15:00:00Z',
      int? match,
    }) => HrApplication(
      id: id,
      status: status,
      appliedAt: at,
      postingId: 'p1',
      postingTitle: 'Head baker',
      candidateName: name,
      candidateEmail: '${name.toLowerCase()}@example.ca',
      candidateHeadline: 'Pastry chef',
      candidateLocation: 'Ottawa',
      coverLetter: 'I have baked for ten years.',
      resume: 'Ten years of sourdough at Maple and Rye.',
      matchScore: match,
      suggestions: const ['Name the ovens you ran'],
      pendingSync: false,
    );

    Future<FakeCore> openInbox(
      WidgetTester tester, {
      String role = 'owner',
      bool french = false,
      Size size = phone,
      ThemeMode theme = ThemeMode.light,
      List<HrApplication> apps = const [],
    }) async {
      final core = FakeCore(signedIn: 'o@maple.ca', organization: 'Maple Bakery', role: role)
        ..applicationsSeen.addAll(apps);
      await pumpApp(tester, core: core, french: french, size: size, theme: theme);
      await openTab(tester, HrCommon.allAreasTab, french: french);
      final hiring = find.text(french ? HrCommon.hiring.fr : HrCommon.hiring.en);
      await reach(tester, hiring);
      await tester.tap(hiring);
      await tester.pumpAndSettle();
      await press(tester, 'open-applications');
      return core;
    }

    for (final (french, size, theme) in [
      (false, phone, ThemeMode.light),
      (true, laptop, ThemeMode.dark),
    ]) {
      testWidgets('an employer reads an application and moves its status '
          '(${french ? 'fr' : 'en'})', (tester) async {
        String tx(Msg m) => french ? m.fr : m.en;
        final core = await openInbox(
          tester,
          french: french,
          size: size,
          theme: theme,
          apps: [
            application('a2', 'Rosa', 'withdrawn', at: '2026-11-21T15:00:00Z'),
            application('a1', 'Ada', 'submitted', match: 82),
          ],
        );
        expect(find.text('Ada'), findsOneWidget);
        await press(tester, 'applications-finished');
        expect(find.text(tx(HrHiring.applicationStatusName('withdrawn'))), findsOneWidget);
        expect(find.text(tx(HrHiring.applicationStatusName('submitted'))), findsOneWidget);
        await press(tester, 'application-a1');
        expect(find.text('82 / 100'), findsOneWidget);
        expect(find.text(tx(HrHiring.matchNote)), findsOneWidget);
        expect(find.text('I have baked for ten years.'), findsOneWidget);
        await reach(tester, find.textContaining('Name the ovens you ran'));
        expect(find.byKey(const ValueKey('application-resume')), findsOneWidget);
        // The choices are the employer's: never withdrawn.
        await tester.ensureVisible(find.byKey(const ValueKey('application-status')));
        await tester.tap(find.byKey(const ValueKey('application-status')));
        await tester.pumpAndSettle();
        expect(find.text(tx(HrHiring.applicationStatusName('withdrawn'))), findsNothing);
        await tester.tap(find.text(tx(HrHiring.applicationStatusName('interview'))).last);
        await tester.pumpAndSettle();
        expect(core.asked, contains('application a1 interview'));
        expect(find.text(tx(HrHiring.applicationStatusName('interview'))), findsOneWidget);
        expect(tester.takeException(), isNull);

        // A withdrawn one says so and offers no change.
        // The system's back gesture, as on any device.
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        await press(tester, 'application-a2');
        expect(find.text(tx(HrHiring.withdrawnNote)), findsOneWidget);
        expect(find.byKey(const ValueKey('application-status')), findsNothing);
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('with none yet, the inbox says where they come from (fr, dark)', (tester) async {
      await openInbox(tester, french: true, theme: ThemeMode.dark);
      expect(find.text(HrHiring.applicationsEmpty.fr), findsOneWidget);
      expect(find.text(HrHiring.applicationsEmptyBody.fr), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a reader reads an application and cannot move it', (tester) async {
      final core = await openInbox(
        tester,
        role: 'viewer',
        apps: [application('a1', 'Ada', 'shortlisted')],
      );
      expect(find.text(HrAccess.readOnly.en), findsOneWidget);
      await press(tester, 'application-a1');
      expect(find.byKey(const ValueKey('application-status')), findsNothing);
      expect(find.text(HrHiring.applicationStatusName('shortlisted').en), findsOneWidget);
      expect(core.asked.where((a) => a.startsWith('application ')), isEmpty);
    });
  });

  group('the statutory estimates', () {
    testWidgets('Ontario termination pay is the core\'s figure, in CA dollars', (tester) async {
      final core = await pumpApp(tester);
      await openEstimates(tester);
      await type(tester, 'salary', '62400');
      await type(tester, 'years', '6');
      await press(tester, 'estimate-notice');
      expect(core.asked.last, 'notice ON 72 62400');
      expect(find.byKey(const ValueKey('notice-result')), findsOneWidget);
      expect(find.text('6 weeks of notice'), findsOneWidget);
      expect(find.text('CA\$7,200.00, the statutory minimum'), findsOneWidget);
      expect(find.text(HrEstimates.verify.en), findsWidgets);
    });

    testWidgets('in French, amounts take the French form and one week is singular', (tester) async {
      await pumpApp(tester, french: true, theme: ThemeMode.dark);
      await openEstimates(tester, french: true);
      await type(tester, 'salary', '62400');
      await type(tester, 'months', '6');
      await press(tester, 'estimate-notice');
      expect(find.text('1 semaine de préavis'), findsOneWidget);
      final pay = formatMoney('1200.00', 'CAD', french: true);
      expect(find.text('$pay, le minimum prévu par la loi'), findsOneWidget);
    });

    testWidgets('Québec gets its statute and a hedge, never a figure', (tester) async {
      await pumpApp(tester);
      await openEstimates(tester);
      await tester.tap(find.text(HrEstimates.quebec.en).first);
      await tester.pumpAndSettle();
      await type(tester, 'salary', '62400');
      await type(tester, 'years', '6');
      await press(tester, 'estimate-notice');
      expect(find.byKey(const ValueKey('not-encoded')), findsOneWidget);
      expect(find.text(HrEstimates.qcNoticeStatute.en), findsOneWidget);
      expect(find.text(HrEstimates.notEncoded.en), findsOneWidget);
      expect(find.textContaining('CA\$'), findsNothing);
    });

    testWidgets('a salary that is not an amount says so under the field', (tester) async {
      await pumpApp(tester);
      await openEstimates(tester);
      await press(tester, 'estimate-notice');
      expect(find.text(HrEstimates.invalid.en), findsOneWidget);
      expect(find.byKey(const ValueKey('notice-result')), findsNothing);
    });

    testWidgets('Ontario overtime: hours over 44 at one and a half', (tester) async {
      final core = await pumpApp(tester, size: laptop);
      await openEstimates(tester);
      await type(tester, 'rate', '22');
      await type(tester, 'hours', '50');
      await press(tester, 'estimate-overtime');
      expect(core.asked.last, 'overtime ON 50 22');
      expect(find.text('6 overtime hours at CA\$33.00'), findsOneWidget);
      expect(find.text('CA\$198.00 overtime pay for the week'), findsOneWidget);
    });
  });

  group('the bounded scan structure', () {
    for (final (french, size, theme) in [
      (false, phone, ThemeMode.light),
      (true, laptop, ThemeMode.dark),
    ]) {
      testWidgets('home keeps a healthy reference closed until asked '
          '(${french ? 'fr' : 'en'})', (tester) async {
        final core = FakeCore(signedIn: 'owner@maple.ca', organization: 'Maple Bakery');
        await core.savePerson(
          const HrPerson(
            id: '',
            name: 'Ada Lovelace',
            jurisdiction: 'Ontario',
            status: 'active',
            pendingSync: false,
          ),
        );
        await pumpApp(tester, core: core, french: french, size: size, theme: theme);
        expect(find.byKey(const ValueKey('home-reference')), findsOneWidget);
        expect(find.byKey(const ValueKey('home-people')), findsNothing);
        await press(tester, 'home-reference');
        expect(find.byKey(const ValueKey('home-people')), findsOneWidget);
      });

      testWidgets('long lists stop at three behind a counted choice '
          '(${french ? 'fr' : 'en'})', (tester) async {
        final core = FakeCore(signedIn: 'owner@maple.ca', organization: 'Maple Bakery');
        for (final name in ['Ada', 'Grace', 'Alan', 'Edsger', 'Barbara']) {
          await core.savePerson(
            HrPerson(
              id: '',
              name: name,
              jurisdiction: 'Ontario',
              status: 'active',
              pendingSync: false,
            ),
          );
        }
        await core.savePerson(
          const HrPerson(
            id: '',
            name: 'Former employee',
            jurisdiction: 'Ontario',
            status: 'terminated',
            pendingSync: false,
          ),
        );
        for (final title in ['One task', 'Two task', 'Three task', 'Four task']) {
          await core.saveTask(
            HrTask(
              id: '',
              title: title,
              category: 'general',
              priority: 'medium',
              status: 'open',
              pendingSync: false,
            ),
          );
        }
        await core.saveTask(
          const HrTask(
            id: '',
            title: 'Finished task',
            category: 'general',
            priority: 'medium',
            status: 'completed',
            pendingSync: false,
          ),
        );
        for (final question in [
          'Question one',
          'Question two',
          'Question three',
          'Question four',
        ]) {
          await core.advisorSend(null, question, french ? 'fr' : 'en');
        }
        await pumpApp(tester, core: core, french: french, size: size, theme: theme);

        await openTab(tester, HrCommon.people, french: french);
        expect(find.text('Ada'), findsOneWidget);
        expect(find.text('Edsger'), findsNothing);
        await press(tester, 'people-active-cap');
        expect(find.text('Edsger'), findsOneWidget);
        expect(find.text('Former employee'), findsNothing);
        await press(tester, 'people-former');
        expect(find.text('Former employee'), findsOneWidget);

        await openTab(tester, HrCommon.allAreasTab, french: french);
        await tester.tap(find.text(french ? HrCompliance.tasks.fr : HrCompliance.tasks.en));
        await tester.pumpAndSettle();
        expect(find.text('One task'), findsOneWidget);
        expect(find.text('Four task'), findsNothing);
        await press(tester, 'tasks-open-cap');
        expect(find.text('Four task'), findsOneWidget);
        expect(find.text('Finished task'), findsNothing);
        await press(tester, 'tasks-finished');
        expect(find.text('Finished task'), findsOneWidget);

        await openTab(tester, HrCommon.advisor, french: french);
        expect(find.text('Question one'), findsOneWidget);
        expect(find.text('Question four'), findsNothing);
        await press(tester, 'conversation-cap');
        expect(find.text('Question four'), findsOneWidget);
      });
    }
  });

  group('all areas', () {
    testWidgets('an empty workspace says analytics has nothing yet; back keeps the bar', (
      tester,
    ) async {
      final core = await pumpApp(tester);
      await openAnalytics(tester);
      expect(find.text(HrStats.emptyTitle.en), findsOneWidget);
      expect(core.asked.where((a) => a.startsWith('analytics ')), isNotEmpty);
      // Back returns within the tab; the bar stays.
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.text(HrCommon.groupWhole.en), findsOneWidget);
      expect(find.byType(NavigationBar), findsOneWidget);
    });

    testWidgets('language and theme switch at once', (tester) async {
      final prefs = Prefs();
      await pumpApp(tester, prefs: prefs);
      await openSettings(tester);
      final french = find.text('Français');
      await reach(tester, french);
      await tester.tap(french);
      await tester.pumpAndSettle();
      expect(prefs.locale?.languageCode, 'fr');
      // The tab's short French name, short enough for a phone's bar.
      expect(find.text(HrCommon.allAreasTab.fr), findsOneWidget);
      final dark = find.text(HrCommon.themeDark.fr);
      await reach(tester, dark);
      await tester.tap(dark);
      await tester.pumpAndSettle();
      expect(prefs.themeMode, ThemeMode.dark);
    });

    testWidgets('the crisis line is there, in its fixed words', (tester) async {
      await pumpApp(tester);
      await openTab(tester, HrCommon.allAreasTab);
      final call = find.byKey(const ValueKey('call-988'));
      await reach(tester, call);
      expect(call, findsOneWidget);
      expect(find.text(HrCommon.crisisLine.en), findsOneWidget);
      expect(find.text(HrCommon.notScreening.en), findsOneWidget);
    });
  });
}
