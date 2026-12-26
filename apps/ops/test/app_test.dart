import 'dart:io';

import 'package:dutiva_vault/dutiva_vault.dart';

import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoTabBar;
import 'package:dutiva_access/dutiva_access.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:dutiva_l10n/ops.dart';
import 'package:dutiva_ops/app.dart';
import 'package:dutiva_ops/core_port.dart';
import 'package:dutiva_ops/ui.dart' as ui;
import 'package:dutiva_ops/workspace.dart';
import 'package:dutiva_web/web_vault.dart'
    show VaultOpenElsewhere, WebVaultOpenFailure, WebVaultUnsupportedFailure;
import 'package:flutter/foundation.dart' show debugDefaultTargetPlatformOverride;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'fake_core.dart';

const phone = Size(390, 844);
const laptop = Size(1280, 800);

/// Links handed to the member's own mail, instead of opening them.
final opened = <Uri>[];

/// Files handed to the share sheet, instead of sharing them: name, media
/// type, text.
final shared = <(String, String, String)>[];

/// Pumps the app. By default someone is signed in, the owner of an
/// organization that is empty, as a new owner's is.
Future<FakeCore> pumpApp(
  WidgetTester tester, {
  Size size = phone,
  bool french = false,
  ThemeMode theme = ThemeMode.light,
  Prefs? prefs,
  FakeCore? core,
  // Helm's first-use question (ADR-0034) answered already, so Home is the
  // one every other test reads.
  bool agentAsked = true,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  opened.clear();
  ui.openLink = (uri) async {
    opened.add(uri);
    return true;
  };
  shared.clear();
  ui.shareFiles = (files, subject) async => shared.addAll(files);
  final fake = core ?? FakeCore(signedIn: 'lee@maple.ca', organization: 'Maple Works');
  if (agentAsked) fake.agent.chosen = true;
  final workspace = Workspace(fake);
  await workspace.load();
  await tester.pumpWidget(
    OpsApp(
      boot: Future.value(workspace),
      prefs: prefs ?? Prefs(locale: french ? supportedLocales.last : null, themeMode: theme),
    ),
  );
  await tester.pumpAndSettle();
  return fake;
}

/// The words in English, or French.
String w(Msg m, {bool french = false}) => french ? m.fr : m.en;

Future<void> reach(WidgetTester tester, Finder f) async {
  // As a person would: done typing, so the field stops holding the view.
  FocusManager.instance.primaryFocus?.unfocus();
  await tester.pump();
  final list = find.byType(Scrollable).first;
  // Lazily built rows: look further down, and if it is above, back up.
  try {
    await tester.scrollUntilVisible(f, 200, scrollable: list, maxScrolls: 30);
  } on StateError {
    await tester.scrollUntilVisible(f, -200, scrollable: list, maxScrolls: 60);
  }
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

Future<void> pick(WidgetTester tester, String key, String option) async {
  await tap(tester, key);
  await tester.tap(find.text(option).last);
  await tester.pumpAndSettle();
}

/// Taps a date field and accepts the day the calendar opens on (today).
Future<void> today(WidgetTester tester, String key) async {
  await tap(tester, key);
  await tester.tap(find.text('OK'));
  await tester.pumpAndSettle();
}

Future<void> goTo(WidgetTester tester, Msg tab, {bool french = false}) async {
  await tester.tap(find.text(w(tab, french: french)).last);
  await tester.pumpAndSettle();
}

/// Lets a snackbar go, so it covers nothing.
Future<void> settleSnack(WidgetTester tester) async {
  await tester.pump(const Duration(seconds: 5));
  await tester.pumpAndSettle();
}

Finder text(Msg m, {bool french = false}) => find.text(w(m, french: french));
Finder key(String k) => find.byKey(ValueKey(k));

String rule(String code, {bool french = false}) => w(OpsRules.codes[code]!, french: french);

/// An organization with a company, a contact, an entity and a party.
Future<FakeCore> seeded({String role = 'owner', List<String> granted = const []}) async {
  final core = FakeCore(signedIn: 'lee@maple.ca', organization: 'Maple Works');
  await core.saveCompany(
    const OpsCompany(
      id: 'co-1',
      name: 'Birch Supply',
      domain: 'birch.ca',
      kind: 'vendor',
      notesEn: '',
      notesFr: '',
      pendingSync: false,
    ),
  );
  await core.saveContact(
    const OpsContact(
      id: 'ct-1',
      companyId: 'co-1',
      name: 'Ana Birch',
      email: 'ana@birch.ca',
      phone: '',
      title: 'Buyer',
      dedupeKey: '',
      pendingSync: false,
    ),
  );
  await core.saveEntity(
    const OpsEntity(
      id: 'en-1',
      legalName: 'Maple Holdings Inc.',
      legalForm: 'corp',
      jurisdiction: 'Ontario',
      pendingSync: false,
    ),
  );
  await core.saveParty(
    const OpsParty(
      id: 'pa-1',
      name: 'Cedar Capital',
      partyType: 'investor',
      contactName: 'Ben',
      contactEmail: '',
      contactPhone: '',
      pendingSync: false,
    ),
  );
  core
    ..role = role
    ..granted = granted;
  return core;
}

OpsCompany companyCopy(OpsCompany c, {String? name, bool? pendingSync, String? syncError}) =>
    OpsCompany(
      id: c.id,
      name: name ?? c.name,
      domain: c.domain,
      kind: c.kind,
      notesEn: c.notesEn,
      notesFr: c.notesFr,
      createdAt: c.createdAt,
      pendingSync: pendingSync ?? c.pendingSync,
      syncError: syncError,
    );

/// Marks the seeded company conflicted, with the server's copy held beside it.
void conflictCompany(FakeCore core) {
  final local = core.companyList.singleWhere((c) => c.id == 'co-1');
  core.serverCompanyRows['co-1'] = companyCopy(local, name: 'Server Birch', pendingSync: false);
  final at = core.companyList.indexWhere((c) => c.id == 'co-1');
  core.companyList[at] = companyCopy(local, pendingSync: false, syncError: 'sync_conflict');
}

void main() {
  group('the shell', () {
    testWidgets('a phone has the bottom bar with the five destinations, each empty', (
      tester,
    ) async {
      await pumpApp(tester);
      expect(find.byType(NavigationBar), findsOneWidget);
      expect(key('empty-home'), findsOneWidget);
      expect(key('setup-company'), findsOneWidget);
      expect(key('setup-team'), findsOneWidget);
      for (final (tab, empty) in [
        (OpsCommon.relationships, OpsOpportunities.empty),
        (OpsCommon.work, OpsTasks.empty),
        (OpsCommon.records, OpsDocuments.empty),
        (OpsCommon.entities, OpsEntities.empty),
      ]) {
        await goTo(tester, tab);
        expect(text(empty), findsOneWidget);
      }
    });

    testWidgets('a laptop window has the rail, in French and dark', (tester) async {
      await pumpApp(tester, size: laptop, french: true, theme: ThemeMode.dark);
      expect(find.byType(NavigationRail), findsOneWidget);
      expect(find.byType(NavigationBar), findsNothing);
      expect(text(OpsHomeText.intro, french: true), findsOneWidget);
      await goTo(tester, OpsCommon.entities, french: true);
      expect(text(OpsEntities.empty, french: true), findsOneWidget);
    });

    testWidgets('iOS gets the Cupertino tab bar', (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      await pumpApp(tester);
      expect(find.byType(CupertinoTabBar), findsOneWidget);
      debugDefaultTargetPlatformOverride = null;
    });

    testWidgets('the build with no server set says so, never a demo', (tester) async {
      final boot = Future<Workspace>.error(const NotConfigured())..ignore();
      await tester.pumpWidget(OpsApp(boot: boot, prefs: Prefs()));
      await tester.pumpAndSettle();
      expect(text(OpsCommon.notConfigured), findsOneWidget);
    });

    testWidgets('open in another window, it says so and offers to take it, in French', (
      tester,
    ) async {
      final boot = Future<Workspace>.error(const VaultOpenElsewhere())..ignore();
      await tester.pumpWidget(
        OpsApp(
          boot: boot,
          prefs: Prefs(locale: supportedLocales.last),
        ),
      );
      await tester.pumpAndSettle();
      expect(text(OpsCommon.openElsewhere, french: true), findsOneWidget);
      expect(text(OpsCommon.useHere, french: true), findsOneWidget);
    });
  });

  testWidgets('an unreadable browser copy offers a confirmed fresh start', (tester) async {
    final boot = Future<Workspace>.error(WebVaultOpenFailure(vaultName: 'ops', cause: 'unreadable'))
      ..ignore();
    await tester.pumpWidget(OpsApp(boot: boot, prefs: Prefs()));
    await tester.pumpAndSettle();
    expect(find.text(FrameText.browserCopyNotOpened.en), findsOneWidget);
    expect(find.byKey(const ValueKey('start-fresh')), findsOneWidget);
  });

  testWidgets('an unreadable browser copy offers a confirmed fresh start in French', (
    tester,
  ) async {
    final boot = Future<Workspace>.error(WebVaultOpenFailure(vaultName: 'ops', cause: 'unreadable'))
      ..ignore();
    await tester.pumpWidget(
      OpsApp(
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
      OpsApp(boot: boot, prefs: Prefs(), resetDeviceCopy: () async => resets++),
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
      OpsApp(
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
    await tester.pumpWidget(OpsApp(boot: boot, prefs: Prefs(), resetDeviceCopy: () async {}));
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
      OpsApp(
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
    await tester.pumpWidget(OpsApp(boot: boot, prefs: Prefs()));
    await tester.pumpAndSettle();
    expect(find.text(FrameText.browserCopyUnsupported.en), findsOneWidget);
    expect(find.byKey(const ValueKey('start-fresh')), findsNothing);
  });

  testWidgets('an unsupported browser setup never offers a fresh start in French', (tester) async {
    final boot = Future<Workspace>.error(const WebVaultUnsupportedFailure())..ignore();
    await tester.pumpWidget(
      OpsApp(
        boot: boot,
        prefs: Prefs(locale: supportedLocales.last),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text(FrameText.browserCopyUnsupported.fr), findsOneWidget);
    expect(find.byKey(const ValueKey('start-fresh')), findsNothing);
  });

  group('signing in and the door', () {
    testWidgets('a new person signs in with a code and creates their organization', (tester) async {
      final core = await pumpApp(tester, core: FakeCore());
      await enter(tester, 'email', 'lee@maple.ca');
      await tap(tester, 'send-code');
      await enter(tester, 'code', '123456');
      await tap(tester, 'verify');
      expect(text(OpsCommon.doorTitle), findsOneWidget);
      await tap(tester, 'create-org');
      expect(find.text(rule('blank_name')), findsOneWidget);
      await enter(tester, 'org-name', 'Maple Works');
      await tap(tester, 'create-org');
      expect(core.organization, 'Maple Works');
      expect(core.role, 'owner');
      expect(find.text('Maple Works'), findsOneWidget);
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

    testWidgets('a wrong code says so, in French', (tester) async {
      await pumpApp(tester, core: FakeCore(), french: true);
      await enter(tester, 'email', 'lee@maple.ca');
      await tap(tester, 'send-code');
      await enter(tester, 'code', '000000');
      await tap(tester, 'verify');
      expect(text(OpsCommon.badCode, french: true), findsOneWidget);
    });

    testWidgets('a refused emailed sign-in link says so, in French', (tester) async {
      final workspace = Workspace(FakeCore())
        ..linkFailure = const Failure(kind: FailureKind.rejected, code: 'link_expired');
      await workspace.load();
      await tester.pumpWidget(
        OpsApp(
          boot: Future.value(workspace),
          prefs: Prefs(locale: supportedLocales.last),
        ),
      );
      await tester.pumpAndSettle();
      expect(text(OpsCommon.linkExpired, french: true), findsOneWidget);
    });

    testWidgets('an expired consultant is told so, with the day, and can leave', (tester) async {
      final core = FakeCore(
        signedIn: 'kim@advisors.ca',
        organization: 'Maple Works',
        role: 'consultant',
        granted: const ['work'],
        expired: true,
        expiresAt: '2026-10-31T12:00:00Z',
      );
      await pumpApp(tester, core: core);
      expect(text(OpsCommon.expiredTitle), findsOneWidget);
      expect(find.textContaining('Oct 31, 2026'), findsOneWidget);
      expect(find.byType(NavigationBar), findsNothing);
      await tap(tester, 'expired-leave');
      expect(core.organization, isNull);
      expect(text(OpsCommon.doorTitle), findsOneWidget);
    });

    testWidgets('an expired member works in their other organization, in French and dark', (
      tester,
    ) async {
      final core = FakeCore(
        signedIn: 'kim@advisors.ca',
        organization: 'Maple Works',
        role: 'consultant',
        granted: const ['work'],
        expired: true,
      )..other = 'Oak Studio';
      await pumpApp(tester, core: core, french: true, theme: ThemeMode.dark);
      expect(text(OpsCommon.expiredTitle, french: true), findsOneWidget);
      await tap(tester, 'switch-org-2');
      expect(find.text('Oak Studio'), findsOneWidget);
      expect(find.byType(NavigationBar), findsOneWidget);
    });
  });

  group('home', () {
    testWidgets('what is due, late, waiting on me, coming due and new, from the core', (
      tester,
    ) async {
      final core = await seeded();
      final now = DateTime.now();
      String dayAt(int days) => dayOf(now.add(Duration(days: days)));
      await core.saveTask(
        OpsTask(
          id: 't-today',
          title: 'Call the bank',
          assigneeMemberId: FakeCore.me,
          dueAt: '${dayAt(0)}T23:30:00${_offset(now)}',
          status: 'open',
          priority: 'normal',
          recurrenceUnit: 'week',
          overdue: false,
          activationPreview: false,
          pendingSync: false,
        ),
      );
      await core.saveTask(
        OpsTask(
          id: 't-late',
          title: 'Send the quote',
          assigneeMemberId: FakeCore.me,
          dueAt: dayAt(-3),
          status: 'open',
          priority: 'high',
          recurrenceUnit: 'week',
          overdue: false,
          activationPreview: false,
          pendingSync: false,
        ),
      );
      core.approvalList.add(
        const OpsApproval(
          id: 'ap-1',
          subjectType: 'tasks',
          subjectId: 't-late',
          requestedByMemberId: 'm-2',
          status: 'pending',
          note: 'Ready?',
          pendingSync: false,
        ),
      );
      await core.saveFiling(
        OpsFiling(
          id: 'fi-1',
          entityId: 'en-1',
          kind: 'Annual return',
          jurisdiction: 'Ontario',
          dueAt: dayAt(10),
          status: 'upcoming',
          displayStatus: '',
          pendingSync: false,
        ),
      );
      core.notificationList.add(
        const OpsNotification(
          id: 'no-1',
          kind: 'task_due',
          titleEn: 'A task is due',
          titleFr: 'Une tâche est due',
          bodyEn: 'Call the bank',
          bodyFr: 'Appeler la banque',
          routeLink: '/work',
          pendingSync: false,
        ),
      );
      await pumpApp(tester, core: core);
      expect(key('empty-home'), findsNothing);
      expect(find.descendant(of: key('count-due'), matching: find.text('1')), findsOneWidget);
      await reach(tester, key('home-task-t-today'));
      expect(key('home-task-t-today'), findsOneWidget);
      expect(key('home-task-t-late'), findsOneWidget);
      await reach(tester, key('home-approval-ap-1'));
      expect(find.text('Task: Send the quote'), findsOneWidget);
      await reach(tester, key('home-filing-fi-1'));
      expect(find.text('Annual return · Maple Holdings Inc.'), findsOneWidget);
      await reach(tester, key('unread'));
      expect(text(OpsHomeText.unreadOne), findsOneWidget);
      await tap(tester, 'read-no-1');
      expect(core.notificationList.single.readAt, isNotNull);
      expect(key('unread'), findsNothing);

      final prefs = Prefs(access: const AccessSettings().with_(AccessSetting.hideCounts, true));
      await pumpApp(tester, core: core, prefs: prefs);
      expect(key('count-due'), findsNothing);
      await reach(tester, key('home-task-t-today'));
    });

    testWidgets('offline, Home says the changes are kept on this device', (tester) async {
      await pumpApp(
        tester,
        core: FakeCore(signedIn: 'lee@maple.ca', organization: 'Maple Works', offline: true),
      );
      expect(text(OpsCommon.syncFailed), findsOneWidget);
    });

    testWidgets('the setup path opens the first company', (tester) async {
      final core = await pumpApp(tester);
      await tap(tester, 'setup-company');
      await enter(tester, 'company-name', 'Birch Supply');
      await tap(tester, 'save');
      expect(core.companyList.single.name, 'Birch Supply');
      expect(key('empty-home'), findsNothing);
    });
  });

  group('relationships', () {
    testWidgets('a company and a contact; a duplicate email is refused; a merge keeps history', (
      tester,
    ) async {
      final core = await seeded();
      await pumpApp(tester, core: core, size: laptop);
      await goTo(tester, OpsCommon.relationships);
      await tap(tester, 'new-company');
      await tap(tester, 'save');
      expect(find.text(rule('blank_name')), findsOneWidget);
      await enter(tester, 'company-name', 'Spruce Co');
      await pick(tester, 'company-kind', w(OpsCompanies.kinds['customer']!));
      await tap(tester, 'save');
      expect(core.companyList.first.kind, 'customer');

      await tap(tester, 'new-contact');
      await enter(tester, 'contact-name', 'Ana B.');
      await enter(tester, 'contact-email', 'ANA@birch.ca');
      await tap(tester, 'save');
      expect(find.text(rule('duplicate')), findsOneWidget);
      await enter(tester, 'contact-email', 'ana.b@spruce.ca');
      await tap(tester, 'save');
      final dupe = core.contactList.first;

      await tap(tester, 'contact-${dupe.id}');
      await pick(tester, 'merge-into', 'Ana Birch');
      await tap(tester, 'merge');
      expect(find.text('Merge Ana B. into Ana Birch?'), findsOneWidget);
      await tap(tester, 'merge-confirm');
      expect(core.contactList.firstWhere((c) => c.id == dupe.id).mergedIntoId, 'ct-1');
      expect(key('contact-${dupe.id}'), findsNothing);
      expect(key('contact-ct-1'), findsOneWidget);
    });

    testWidgets('a conflicted company can be cancelled, then resolved with the server copy', (
      tester,
    ) async {
      final core = await seeded();
      conflictCompany(core);
      await pumpApp(tester, core: core);
      await goTo(tester, OpsCommon.relationships);

      expect(text(OpsCommon.conflict), findsOneWidget);
      await tap(tester, 'use-server-company-co-1');
      expect(text(OpsCommon.useServerVersionBody), findsOneWidget);
      await tap(tester, 'use-server-confirm-cancel');
      expect(text(OpsCommon.conflict), findsOneWidget);
      expect(core.companyList.singleWhere((c) => c.id == 'co-1').name, 'Birch Supply');

      await tap(tester, 'use-server-company-co-1');
      await tap(tester, 'use-server-confirm-confirm');
      await tester.pump();
      await tester.pumpAndSettle();
      expect(text(OpsCommon.conflict), findsNothing);
      expect(core.companyList.singleWhere((c) => c.id == 'co-1').name, 'Server Birch');
      expect(find.text('Server Birch', skipOffstage: false), findsWidgets);
      expect(core.serverCompanyRows.containsKey('co-1'), isFalse);
    });

    testWidgets('a conflicted company can retry the device change, in French', (tester) async {
      final core = await seeded();
      conflictCompany(core);
      await pumpApp(tester, core: core, french: true);
      await goTo(tester, OpsCommon.relationships, french: true);

      expect(text(OpsCommon.conflict, french: true), findsOneWidget);
      await tap(tester, 'try-device-company-co-1');
      expect(text(OpsCommon.tryDeviceChangeBody, french: true), findsOneWidget);
      await tap(tester, 'try-device-confirm-cancel');
      expect(text(OpsCommon.conflict, french: true), findsOneWidget);

      await tap(tester, 'try-device-company-co-1');
      await tap(tester, 'try-device-confirm-confirm');
      await tester.pumpAndSettle();
      expect(text(OpsCommon.conflict, french: true), findsNothing);
      final company = core.companyList.singleWhere((c) => c.id == 'co-1');
      expect(company.name, 'Birch Supply');
      expect(company.pendingSync, isTrue);
      expect(company.syncError, isNull);
      expect(core.serverCompanyRows.containsKey('co-1'), isFalse);
    });

    testWidgets('an opportunity needs a company, moves stage, and stays won', (tester) async {
      final core = await seeded();
      await pumpApp(tester, core: core);
      await goTo(tester, OpsCommon.relationships);
      await tap(tester, 'new-opportunity');
      await enter(tester, 'opportunity-title', 'Spring order');
      await tap(tester, 'save');
      expect(find.text(rule('no_company')), findsOneWidget);
      await pick(tester, 'opportunity-company', 'Birch Supply');
      await enter(tester, 'opportunity-value', '25000');
      await tap(tester, 'opportunity-stage-qualified');
      await tap(tester, 'save');
      final o = core.opportunityList.single;
      expect(o.stage, 'qualified');
      expect(o.value, '25000.00');
      // Money from the core's exact text, never a bare dollar sign.
      expect(find.textContaining('CA\$25,000.00'), findsOneWidget);

      await tap(tester, 'opportunity-${o.id}');
      await tap(tester, 'opportunity-stage-won');
      await tap(tester, 'save');
      expect(core.opportunityList.single.closedAt, isNotNull);
      await tap(tester, 'opportunity-${o.id}');
      expect(text(OpsOpportunities.closedNote), findsOneWidget);
      await tap(tester, 'opportunity-stage-lead');
      await tap(tester, 'save');
      expect(find.text(rule('terminal_stage')), findsOneWidget);
      expect(core.opportunityList.single.stage, 'won');
    });

    testWidgets('the pipeline in French shows money the French way, filtered by stage', (
      tester,
    ) async {
      final core = await seeded();
      await core.saveOpportunity(
        const OpsOpportunity(
          id: 'op-1',
          companyId: 'co-1',
          title: 'Commande',
          stage: 'proposal',
          value: '1234.5',
          currency: 'CAD',
          pendingSync: false,
        ),
      );
      await pumpApp(tester, core: core, french: true, theme: ThemeMode.dark);
      await goTo(tester, OpsCommon.relationships, french: true);
      expect(find.textContaining(formatMoney('1234.50', 'CAD', french: true)), findsOneWidget);
      await tap(tester, 'stage-lead');
      expect(key('opportunity-op-1'), findsNothing);
      expect(text(OpsOpportunities.noneAtStage, french: true), findsOneWidget);
    });

    testWidgets('an activity is logged with a contact', (tester) async {
      final core = await seeded();
      await pumpApp(tester, core: core);
      await goTo(tester, OpsCommon.relationships);
      await tap(tester, 'new-activity');
      await pick(tester, 'activity-kind', w(OpsActivities.kinds['call']!));
      await enter(tester, 'activity-body-en', 'Talked about spring prices.');
      await pick(tester, 'activity-contact', 'Ana Birch');
      await tap(tester, 'save');
      final a = core.activityList.single;
      expect((a.kind, a.contactId, a.authorMemberId), ('call', 'ct-1', FakeCore.me));
      expect(key('activity-${a.id}'), findsOneWidget);
    });

    testWidgets('a draft goes to my own mail, and is recorded sent only when I say so', (
      tester,
    ) async {
      final core = await seeded();
      await pumpApp(tester, core: core, french: true);
      await goTo(tester, OpsCommon.relationships, french: true);
      await tap(tester, 'new-draft');
      await enter(tester, 'draft-subject', 'Prix du printemps');
      await enter(tester, 'draft-body-fr', 'Bonjour Ana, voici nos prix.');
      await tap(tester, 'save');
      final d = core.draftList.single;
      expect(d.status, 'draft');

      await tap(tester, 'draft-${d.id}');
      await enter(tester, 'draft-to', 'ana@birch.ca');
      await tap(tester, 'draft-mail');
      expect(opened.single.scheme, 'mailto');
      // The recipient is kept on the draft; the core's mailto names it.
      expect(opened.single.toString(), startsWith('mailto:ana@birch.ca?'));
      expect(core.draftList.single.toAddress, 'ana@birch.ca');
      expect(core.draftList.single.status, 'draft');

      await settleSnack(tester);
      await tap(tester, 'draft-sent');
      expect(text(OpsComms.sentBody, french: true), findsOneWidget);
      await tap(tester, 'sent-confirm');
      expect(core.draftList.single.status, 'sent_recorded');
      expect(key('save'), findsNothing);
      expect(key('draft-sent'), findsNothing);
    });

    testWidgets('correspondence is logged', (tester) async {
      final core = await seeded();
      await pumpApp(tester, core: core, size: laptop, theme: ThemeMode.dark);
      await goTo(tester, OpsCommon.relationships);
      await tap(tester, 'new-log');
      await enter(tester, 'log-with', 'Birch Supply');
      await pick(tester, 'log-direction', w(OpsComms.directions['outbound']!));
      await enter(tester, 'log-summary-en', 'Sent the price list.');
      await tap(tester, 'save');
      expect(core.logList.single.direction, 'outbound');
      expect(key('log-${core.logList.single.id}'), findsOneWidget);
    });
  });

  group('work', () {
    testWidgets('a task is made, moved, and done is final', (tester) async {
      final core = await pumpApp(tester);
      await goTo(tester, OpsCommon.work);
      await tap(tester, 'new-task');
      await tap(tester, 'save');
      expect(find.text(rule('blank_title')), findsOneWidget);
      await enter(tester, 'task-title', 'Renew the lease');
      await today(tester, 'task-due');
      await enter(tester, 'task-every', 'often');
      await tap(tester, 'save');
      expect(find.text(rule('bad_recurrence')), findsOneWidget);
      await enter(tester, 'task-every', '1');
      await pick(tester, 'task-unit', w(OpsTasks.units['year']!));
      await tap(tester, 'save');
      final t = core.taskList.single;
      expect((t.assigneeMemberId, t.recurrenceEvery, t.recurrenceUnit), (FakeCore.me, 1, 'year'));

      await tap(tester, 'task-${t.id}');
      await tap(tester, 'task-move-in_progress');
      expect(core.taskList.single.status, 'in_progress');
      await tap(tester, 'task-move-done');
      expect(core.taskList.single.status, 'done');
      await reach(tester, find.textContaining(w(OpsTasks.finalNote)));
      expect(find.textContaining(w(OpsTasks.finalNote)), findsOneWidget);
      expect(key('save'), findsNothing);
    });

    testWidgets('a plan with ordered steps becomes tasks when activated', (tester) async {
      final core = await pumpApp(tester, size: laptop);
      await goTo(tester, OpsCommon.work);
      await tap(tester, 'new-plan');
      await enter(tester, 'plan-title', 'Onboard a client');
      await tap(tester, 'save');
      final p = core.planList.single;
      // Saved, the plan opens again for its steps.
      expect(key('plan-steps'), findsOneWidget);
      await tap(tester, 'plan-activate');
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      await tap(tester, 'activate-confirm');
      expect(find.text(rule('no_steps')), findsOneWidget);
      await settleSnack(tester);

      for (final (title, days) in [('Kick-off call', '0'), ('Send the welcome pack', '3')]) {
        await tap(tester, 'new-step');
        await enter(tester, 'step-title', title);
        await enter(tester, 'step-offset', days);
        await tap(tester, 'save');
      }
      final first = core.stepList.firstWhere((s) => s.title == 'Kick-off call');
      expect(first.position, 1);
      await tap(tester, 'step-down-${first.id}');
      expect(core.stepList.firstWhere((s) => s.id == first.id).position, 2);

      await tap(tester, 'plan-activate');
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      await tap(tester, 'activate-confirm');
      expect(find.text('Activated: 2 tasks made.'), findsOneWidget);
      expect(core.planList.single.status, 'active');
      expect(
        find.descendant(
          of: key('plan-status'),
          matching: find.text(w(OpsPlans.statuses['active']!)),
        ),
        findsOneWidget,
        reason: 'the form already open shows the act that just happened',
      );
      expect(core.taskList.map((t) => t.sourceType).toSet(), {'plan_step'});
      expect(core.taskList.length, 2);
      expect(p.id, core.planList.single.id);

      await tester.pageBack();
      await tester.pumpAndSettle();
      await tap(tester, 'task-${core.taskList.first.id}');
      expect(find.textContaining(w(OpsTasks.previewNote)), findsOneWidget);
      expect(key('save'), findsNothing);
      expect(key('task-move-in_progress'), findsNothing);
      expect(key('ask-approval'), findsNothing);
      expect(key('delete'), findsNothing);
    });

    testWidgets("a step line shows its place, never sync's parking number", (tester) async {
      final core = FakeCore(signedIn: 'lee@maple.ca', organization: 'Maple Works');
      final plan = await core.savePlan(
        OpsPlan(
          id: '',
          title: 'Open the office',
          status: 'draft',
          origin: 'manual',
          pendingSync: false,
        ),
      );
      final step = await core.savePlanStep(
        OpsPlanStep(
          id: '',
          planId: plan,
          position: 0,
          title: 'Sign the lease',
          offsetDays: 0,
          pendingSync: false,
        ),
      );
      final held = core.stepList.single;
      core.stepList[0] = OpsPlanStep(
        id: step,
        planId: plan,
        position: 100001,
        title: held.title,
        offsetDays: held.offsetDays,
        defaultAssigneeMemberId: held.defaultAssigneeMemberId,
        createdAt: held.createdAt,
        pendingSync: false,
      );
      await pumpApp(tester, core: core);
      await goTo(tester, OpsCommon.work);
      await tap(tester, 'plan-$plan');
      final tile = key('step-$step');
      expect(find.descendant(of: tile, matching: find.text('1')), findsOneWidget);
      expect(find.descendant(of: tile, matching: find.text('100001')), findsNothing);
    });

    testWidgets('a workflow is saved with its steps; its runs are read, never written', (
      tester,
    ) async {
      final core = await pumpApp(tester, french: true);
      core.runList.add(
        const OpsWorkflowRun(id: 'run-1', workflowId: 'wf-x', status: 'failed', error: 'no steps'),
      );
      await goTo(tester, OpsCommon.work, french: true);
      await tap(tester, 'new-workflow');
      await enter(tester, 'workflow-title', 'Clôture du mois');
      await enter(tester, 'workflow-steps', 'Rapprocher\nArchiver');
      await enter(tester, 'workflow-every', '1');
      await pick(tester, 'workflow-unit', w(OpsTasks.units['month']!, french: true));
      await tap(tester, 'save');
      final f = core.workflowList.single;
      expect(f.steps, ['Rapprocher', 'Archiver']);
      expect((f.recurrenceEvery, f.recurrenceUnit), (1, 'month'));
      await reach(tester, key('workflow-${f.id}'));
      expect(find.text('Tous les 1 mois'), findsOneWidget);
      await reach(tester, key('run-run-1'));
      expect(find.textContaining('no steps'), findsOneWidget);
      expect(
        find.textContaining(w(OpsWorkflows.runStatuses['failed']!, french: true)),
        findsOneWidget,
      );
    });

    testWidgets('a workflow started by hand: the server writes the run, its steps are tasks', (
      tester,
    ) async {
      final core = await seeded();
      await core.saveWorkflow(
        const OpsWorkflow(
          id: 'wf-1',
          title: 'Month-end',
          steps: ['Reconcile', 'Report'],
          recurrenceUnit: '',
          active: true,
          pendingSync: false,
        ),
      );
      await pumpApp(tester, core: core);
      await goTo(tester, OpsCommon.work);
      await tap(tester, 'workflow-wf-1');
      expect(text(OpsWorkflows.startNote), findsOneWidget);
      await pick(tester, 'workflow-about-kind', w(OpsTables.names['crm_companies']!));
      await pick(tester, 'workflow-about', 'Birch Supply');
      await tap(tester, 'workflow-start-now');
      final run = core.runList.single;
      expect((run.status, run.subjectType, run.subjectId), ('done', 'crm_companies', 'co-1'));
      expect(
        [
          for (final t in core.taskList)
            if (t.sourceId == run.id) t.title,
        ],
        ['Reconcile', 'Report'],
      );
      expect(text(OpsWorkflows.started), findsOneWidget);
      await settleSnack(tester);
      await reach(tester, key('workflow-run-${run.id}'));
      expect(find.textContaining('Birch Supply'), findsWidgets);
    });

    testWidgets('a paused workflow is not started, and a viewer has no start', (tester) async {
      final core = await seeded();
      await core.saveWorkflow(
        const OpsWorkflow(
          id: 'wf-2',
          title: 'Quarterly',
          steps: ['Review'],
          recurrenceUnit: '',
          active: false,
          pendingSync: false,
        ),
      );
      await pumpApp(tester, core: core);
      await goTo(tester, OpsCommon.work);
      await tap(tester, 'workflow-wf-2');
      expect(key('workflow-start'), findsNothing);
      expect(core.runList, isEmpty);
    });

    testWidgets('approvals: my own is refused, a manager decides another\'s', (tester) async {
      final core = await seeded();
      await core.saveTask(
        const OpsTask(
          id: 't-1',
          title: 'Pay the deposit',
          status: 'open',
          priority: 'normal',
          recurrenceUnit: 'week',
          overdue: false,
          activationPreview: false,
          pendingSync: false,
        ),
      );
      core.approvalList.add(
        const OpsApproval(
          id: 'ap-2',
          subjectType: 'tasks',
          subjectId: 't-1',
          requestedByMemberId: 'm-2',
          status: 'pending',
          note: '',
          pendingSync: false,
        ),
      );
      await pumpApp(tester, core: core);
      await goTo(tester, OpsCommon.work);
      await tap(tester, 'task-t-1');
      await tap(tester, 'ask-approval');
      await tester.enterText(key('approval-note'), 'Over the limit');
      await tester.tap(key('approval-send'));
      await tester.pumpAndSettle();
      final mine = core.approvalList.firstWhere((a) => a.requestedByMemberId == FakeCore.me);
      expect((mine.subjectType, mine.note), ('tasks', 'Over the limit'));
      await settleSnack(tester);
      await tester.pageBack();
      await tester.pumpAndSettle();

      await tap(tester, 'approval-${mine.id}');
      await tap(tester, 'approve');
      expect(find.text(rule('approval_not_own')), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();

      await tap(tester, 'approval-ap-2');
      await enter(tester, 'decision-note', 'Fine by me');
      await tap(tester, 'approve');
      final decided = core.approvalList.firstWhere((a) => a.id == 'ap-2');
      expect((decided.status, decided.decidedByMemberId), ('approved', FakeCore.me));
      expect(key('approve'), findsNothing);
    });

    testWidgets('a member cannot decide an approval: the core says who can, in French', (
      tester,
    ) async {
      final core = await seeded(role: 'member');
      core.approvalList.add(
        const OpsApproval(
          id: 'ap-3',
          subjectType: 'tasks',
          subjectId: 'x',
          requestedByMemberId: 'm-2',
          status: 'pending',
          note: '',
          pendingSync: false,
        ),
      );
      await pumpApp(tester, core: core, french: true);
      await goTo(tester, OpsCommon.work, french: true);
      await tap(tester, 'approval-ap-3');
      await tap(tester, 'reject');
      expect(find.text(rule('approval_needs_manager', french: true)), findsOneWidget);
      expect(core.approvalList.single.status, 'pending');
    });
  });

  group('records', () {
    testWidgets('a document gets versions; the same text elsewhere is a warning', (tester) async {
      final core = await pumpApp(tester);
      await goTo(tester, OpsCommon.records);
      await tap(tester, 'new-document');
      await enter(tester, 'document-title', 'Lease 2026');
      await tap(tester, 'document-status-active');
      await tap(tester, 'save');
      expect(find.text(rule('no_version')), findsOneWidget);
      await tap(tester, 'document-status-draft');
      await tap(tester, 'save');
      final d = core.documentList.single;
      await enter(tester, 'version-content', 'The tenant pays on the first.');
      await tap(tester, 'version-add');
      expect(core.versionList.single.versionNo, 1);
      expect(key('version-1'), findsOneWidget);
      await settleSnack(tester);
      await tap(tester, 'document-status-active');
      await tap(tester, 'save');
      expect(core.documentList.single.status, 'active');

      await tap(tester, 'new-document');
      await enter(tester, 'document-title', 'Lease copy');
      await tap(tester, 'save');
      await enter(tester, 'version-content', 'The tenant pays on the first.');
      await tap(tester, 'version-add');
      await reach(tester, key('document-duplicates'));
      expect(key('document-duplicates'), findsOneWidget);
      expect(find.textContaining('Lease 2026'), findsWidgets);
      expect(d.id, isNotEmpty);
    });

    testWidgets('a document linked to a company shows on the company', (tester) async {
      final core = await seeded();
      await core.saveDocument(
        const OpsDocument(
          id: 'doc-1',
          title: 'Supply agreement',
          folderPath: '/contracts',
          tags: ['supply'],
          kind: 'contract',
          status: 'draft',
          pendingSync: false,
        ),
      );
      await pumpApp(tester, core: core, size: laptop);
      await goTo(tester, OpsCommon.records);
      await tap(tester, 'document-doc-1');
      await pick(tester, 'link-type', w(OpsTables.names['crm_companies']!));
      await pick(tester, 'link-record-crm_companies', 'Birch Supply');
      await tap(tester, 'link-add');
      expect(core.linkList.single.entityId, 'co-1');
      await tester.pageBack();
      await tester.pumpAndSettle();
      await goTo(tester, OpsCommon.relationships);
      await tap(tester, 'company-co-1');
      await reach(tester, key('linked-doc-1'));
      expect(find.text('Supply agreement'), findsOneWidget);
    });

    testWidgets('a knowledge entry is written, then reviewed by a person, in French', (
      tester,
    ) async {
      final core = await pumpApp(tester, french: true);
      await goTo(tester, OpsCommon.records, french: true);
      await tap(tester, 'new-knowledge');
      await enter(tester, 'knowledge-title', 'Ouvrir le magasin');
      await pick(tester, 'knowledge-kind', w(OpsKnowledge.kinds['sop']!, french: true));
      await enter(tester, 'knowledge-body-fr', 'Allumer, compter la caisse.');
      await tap(tester, 'save');
      final k = core.knowledgeList.single;
      expect(find.textContaining(w(OpsKnowledge.neverReviewed, french: true)), findsOneWidget);
      await tap(tester, 'knowledge-${k.id}');
      await tap(tester, 'knowledge-reviewed');
      expect(core.knowledgeList.single.reviewedAt, isNotNull);
    });
  });

  group('entities', () {
    testWidgets('the registry is a tree; an entity never holds itself', (tester) async {
      final core = await seeded();
      await pumpApp(tester, core: core);
      await goTo(tester, OpsCommon.entities);
      await tap(tester, 'new-entity');
      await enter(tester, 'entity-name', 'Maple Retail Ltd.');
      await pick(tester, 'entity-parent', 'Maple Holdings Inc.');
      await enter(tester, 'entity-pct', '60');
      await tap(tester, 'save');
      final child = core.entityList.first;
      expect((child.parentEntityId, child.ownershipPct), ('en-1', '60'));
      expect(find.textContaining('60% held by Maple Holdings Inc.'), findsOneWidget);

      await tap(tester, 'entity-en-1');
      await tap(tester, 'entity-edit');
      await pick(tester, 'entity-parent', 'Maple Retail Ltd.');
      await tap(tester, 'save');
      expect(find.text(rule('entity_cycle')), findsOneWidget);
    });

    testWidgets('an account\'s balance is the core\'s exact sum of its movements', (tester) async {
      final core = await seeded();
      await pumpApp(tester, core: core);
      await goTo(tester, OpsCommon.entities);
      await tap(tester, 'entity-en-1');
      await tap(tester, 'new-account');
      await enter(tester, 'account-name', 'Operating');
      await tap(tester, 'save');
      expect(core.accountList, hasLength(1));
      for (final amount in ['1000', '-120.50']) {
        await tap(tester, 'new-movement');
        await enter(tester, 'movement-amount', amount);
        await tap(tester, 'save');
      }
      await tap(tester, 'new-movement');
      await enter(tester, 'movement-amount', '0');
      await tap(tester, 'save');
      expect(find.text(rule('bad_amount')), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect((await core.accountBalances()).single.balance, '879.50');
      await reach(tester, key('balance'));
      expect(tester.widget<Text>(key('balance')).data, 'CA\$879.50');
      expect(find.text('−CA\$120.50'), findsOneWidget);
    });

    testWidgets('a balance in French, from the same exact text', (tester) async {
      final core = await seeded();
      await core.saveAccount(
        const OpsAccount(
          id: 'ac-1',
          entityId: 'en-1',
          name: 'Opérations',
          kind: 'bank',
          currency: 'CAD',
          institution: '',
          pendingSync: false,
        ),
      );
      await core.saveMovement(
        const OpsMovement(
          id: '',
          accountId: 'ac-1',
          amount: '1234567.8',
          currency: '',
          kind: 'deposit',
          memo: '',
          pendingSync: false,
        ),
      );
      await pumpApp(tester, core: core, french: true, theme: ThemeMode.dark);
      await goTo(tester, OpsCommon.entities, french: true);
      await tap(tester, 'entity-en-1');
      expect(find.textContaining(formatMoney('1234567.80', 'CAD', french: true)), findsOneWidget);
    });

    testWidgets('a commitment\'s received calls are summed by the core, never past committed', (
      tester,
    ) async {
      final core = await seeded();
      await pumpApp(tester, core: core, size: laptop);
      await goTo(tester, OpsCommon.entities);
      await tap(tester, 'entity-en-1');
      await tap(tester, 'new-commitment');
      await pick(tester, 'commitment-party', 'Cedar Capital');
      await enter(tester, 'commitment-committed', '50000');
      await tap(tester, 'save');
      final c = core.commitmentList.single;
      expect(c.committed, '50000.00');

      Future<void> call(String amount) async {
        await tap(tester, 'new-call');
        await enter(tester, 'call-amount', amount);
        await today(tester, 'call-due');
        await tap(tester, 'call-status-received');
        await today(tester, 'call-received');
        await tap(tester, 'save');
      }

      await call('20000');
      expect(
        tester.widget<Text>(key('commitment-called')).data,
        'CA\$20,000.00 of CA\$50,000.00 received',
      );
      await call('40000');
      expect(find.text(rule('over_committed')), findsOneWidget);
      expect(core.callList.length, 1);
    });

    testWidgets('a deal moves stage and its decision is journalled', (tester) async {
      final core = await seeded();
      await pumpApp(tester, core: core);
      await goTo(tester, OpsCommon.entities);
      await tap(tester, 'entity-en-1');
      await tap(tester, 'new-deal');
      await enter(tester, 'deal-title', 'Buy Birch Supply');
      await tap(tester, 'deal-stage-diligence');
      await pick(tester, 'deal-party', 'Cedar Capital');
      await tap(tester, 'save');
      final d = core.dealList.single;
      expect(d.stage, 'diligence');
      await tap(tester, 'deal-${d.id}');
      await tap(tester, 'deal-log-decision');
      await enter(tester, 'journal-title', 'Go to an offer');
      await enter(tester, 'journal-body-en', 'The numbers hold.');
      await tap(tester, 'save');
      expect((core.journalList.single.dealId, core.journalList.single.entityId), (d.id, 'en-1'));
    });

    testWidgets('governance: a minute, an officer, a shareholder, a filing recorded filed', (
      tester,
    ) async {
      final core = await seeded();
      await pumpApp(tester, core: core, size: laptop, french: true);
      await goTo(tester, OpsCommon.entities, french: true);
      await tap(tester, 'entity-en-1');
      await tap(tester, 'new-gov_record');
      expect(text(OpsMinutes.note, french: true), findsWidgets);
      await enter(tester, 'minute-title', 'Assemblée annuelle');
      await tap(tester, 'save');
      expect(core.govRecordList.single.status, 'draft');

      await tap(tester, 'new-officer');
      await pick(tester, 'officer-party', 'Cedar Capital');
      await tap(tester, 'save');
      expect(core.officerList.single.role, 'director');

      await tap(tester, 'new-shareholder');
      await pick(tester, 'shareholder-party', 'Cedar Capital');
      await enter(tester, 'shareholder-count', '1000');
      await tap(tester, 'save');
      expect(core.shareholderList.single.shareClass, 'common');

      await tap(tester, 'new-filing');
      await enter(tester, 'filing-kind', 'Déclaration annuelle');
      await today(tester, 'filing-due');
      await tap(tester, 'save');
      final f = core.filingList.single;
      await tap(tester, 'filing-${f.id}');
      await tap(tester, 'filing-mark-filed');
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      expect(text(OpsFilings.filedBody, french: true), findsOneWidget);
      await tap(tester, 'filed-confirm');
      expect(core.filingList.single.status, 'filed');
      expect(find.textContaining('Consignée comme déposée le'), findsOneWidget);
      expect(key('save'), findsNothing);
      // A mark made by mistake is taken back: upcoming again, by its day.
      await tap(tester, 'filing-unfile');
      expect(text(OpsFilings.unfileBody, french: true), findsOneWidget);
      await tap(tester, 'unfile-confirm');
      expect(core.filingList.single.status, 'upcoming');
      expect(core.filingList.single.filedAt, isNull);
    });

    testWidgets('a filing\'s status follows its day, as the core shows it; no one sets it', (
      tester,
    ) async {
      final core = await seeded();
      await core.saveFiling(
        OpsFiling(
          id: 'fi-late',
          entityId: 'en-1',
          kind: 'HST return',
          jurisdiction: 'CRA',
          dueAt: DateTime.now()
              .subtract(const Duration(days: 5))
              .toIso8601String()
              .substring(0, 10),
          status: '',
          displayStatus: '',
          pendingSync: false,
        ),
      );
      await pumpApp(tester, core: core);
      await goTo(tester, OpsCommon.entities);
      await tap(tester, 'entity-en-1');
      await reach(tester, key('filing-fi-late'));
      // Stored upcoming; shown late, from its day.
      expect(core.filingList.single.status, 'upcoming');
      expect(find.textContaining(w(OpsFilings.statuses['overdue']!)), findsWidgets);
      await tap(tester, 'filing-fi-late');
      // No status to choose: the line says it follows the due day.
      expect(find.byKey(const ValueKey('filing-status')), findsOneWidget);
      expect(find.byType(DropdownButtonFormField<String>), findsNothing);
      expect(
        find.text(
          w(OpsFilings.statusByDate).replaceAll('{status}', w(OpsFilings.statuses['overdue']!)),
        ),
        findsOneWidget,
      );
      await enter(tester, 'filing-jurisdiction', 'Revenue Canada');
      await tap(tester, 'save');
      expect(core.filingList.single.jurisdiction, 'Revenue Canada');
      expect(core.filingList.single.status, 'upcoming');
    });
  });

  group('reach', () {
    testWidgets('a consultant with one module sees only it beside Home', (tester) async {
      final core = await seeded(role: 'consultant', granted: const ['work']);
      await pumpApp(tester, core: core);
      final bar = find.byType(NavigationBar);
      expect(find.descendant(of: bar, matching: text(OpsCommon.work)), findsOneWidget);
      expect(find.descendant(of: bar, matching: text(OpsCommon.relationships)), findsNothing);
      expect(find.descendant(of: bar, matching: text(OpsCommon.records)), findsNothing);
      expect(find.descendant(of: bar, matching: text(OpsCommon.entities)), findsNothing);
      await goTo(tester, OpsCommon.work);
      // A consultant drafts in the module granted.
      expect(key('new-task'), findsOneWidget);
    });

    testWidgets('a governance consultant has Entities without finance', (tester) async {
      final core = await seeded(role: 'consultant', granted: const ['governance']);
      await pumpApp(tester, core: core, size: laptop);
      await goTo(tester, OpsCommon.entities);
      await tap(tester, 'entity-en-1');
      expect(key('entity-minutes'), findsOneWidget);
      expect(key('entity-accounts'), findsNothing);
      expect(text(OpsEntities.finance), findsNothing);
    });

    testWidgets('a viewer reads everything and has no add or edit button', (tester) async {
      final core = await seeded(role: 'viewer');
      await pumpApp(tester, core: core);
      expect(key('setup-company'), findsNothing);
      await goTo(tester, OpsCommon.relationships);
      for (final k in ['new-opportunity', 'new-company', 'new-contact', 'new-draft']) {
        expect(key(k), findsNothing);
      }
      await tap(tester, 'company-co-1');
      expect(text(OpsCommon.readOnly), findsOneWidget);
      expect(key('save'), findsNothing);
      expect(key('delete'), findsNothing);
      await tester.pageBack();
      await tester.pumpAndSettle();
      await goTo(tester, OpsCommon.work);
      expect(key('new-task'), findsNothing);
      await goTo(tester, OpsCommon.entities);
      expect(key('new-entity'), findsNothing);
      await tap(tester, 'entity-en-1');
      expect(key('entity-edit'), findsNothing);
      expect(key('new-account'), findsNothing);
    });

    testWidgets('a member reads finance but writes none of it, and deletes nothing', (
      tester,
    ) async {
      final core = await seeded(role: 'member');
      await pumpApp(tester, core: core);
      await goTo(tester, OpsCommon.relationships);
      expect(key('new-company'), findsOneWidget);
      await tap(tester, 'company-co-1');
      expect(key('save'), findsOneWidget);
      expect(key('delete'), findsNothing);
      await tester.pageBack();
      await tester.pumpAndSettle();
      await goTo(tester, OpsCommon.entities);
      await tap(tester, 'entity-en-1');
      expect(key('entity-accounts'), findsOneWidget);
      expect(key('new-account'), findsNothing);
    });

    testWidgets('an owner deletes a record after asking', (tester) async {
      final core = await seeded();
      await pumpApp(tester, core: core);
      await goTo(tester, OpsCommon.relationships);
      await tap(tester, 'contact-ct-1');
      await tap(tester, 'delete');
      await tap(tester, 'delete-confirm');
      expect(core.deleted, ['contact:ct-1']);
      expect(key('contact-ct-1'), findsNothing);
    });
  });

  group('Helm’s suggestions (ADR-0034)', () {
    Future<FakeCore> late() async {
      final core = await seeded();
      final now = DateTime.now();
      await core.saveTask(
        OpsTask(
          id: 't-late',
          title: 'Send the quote',
          assigneeMemberId: FakeCore.me,
          dueAt: dayOf(now.subtract(const Duration(days: 3))),
          status: 'open',
          priority: 'high',
          recurrenceUnit: 'week',
          overdue: false,
          activationPreview: false,
          pendingSync: false,
        ),
      );
      core.approvalList.add(
        OpsApproval(
          id: 'ap-old',
          subjectType: 'tasks',
          subjectId: 't-late',
          requestedByMemberId: 'm-2',
          status: 'pending',
          note: '',
          createdAt: now.subtract(const Duration(days: 9)).toUtc().toIso8601String(),
          pendingSync: false,
        ),
      );
      return core;
    }

    testWidgets('asked once on Home, then a late task of mine is moved a week on', (tester) async {
      final core = await late();
      await pumpApp(tester, core: core, agentAsked: false);
      expect(find.text('How much should Helm do for you?'), findsOneWidget);
      await tap(tester, 'agent-choose-prepare');
      await reach(tester, find.byKey(const ValueKey('agent-suggestions')));
      expect(find.byKey(const ValueKey('agent-suggestions')), findsOneWidget);
      final moved = (await core.agentProposals()).firstWhere((p) => p.action == 'ops.move_due');
      expect(find.textContaining('Move “Send the quote” from'), findsOneWidget);
      expect(find.textContaining('An approval on “Task: Send the quote”'), findsOneWidget);
      await tap(tester, 'approve-${moved.id}');
      final t = core.taskList.firstWhere((t) => t.id == 't-late');
      expect(t.dueAt!.substring(0, 10), moved.args[2]);
      expect((await core.agentLog(10)).single.state, 'done');
    });

    testWidgets('a reminder declined is not made again, in French and dark', (tester) async {
      final core = await late();
      core.agent.setLevel('prepare');
      await pumpApp(tester, core: core, french: true, theme: ThemeMode.dark);
      expect(find.textContaining('Une approbation sur « Tâche'), findsOneWidget);
      final p = (await core.agentProposals()).firstWhere((p) => p.action == 'ops.decide_approval');
      await tap(tester, 'decline-${p.id}');
      await core.agentRun();
      expect(
        (await core.agentProposals()).where((p) => p.action == 'ops.decide_approval'),
        isEmpty,
      );
    });

    testWidgets('fewer like this stops late-task moves; settings name it and bring it back', (
      tester,
    ) async {
      final core = await late();
      core.agent.setLevel('prepare');
      await pumpApp(tester, core: core);
      final moved = (await core.agentProposals()).firstWhere((p) => p.action == 'ops.move_due');
      await tap(tester, 'why-${moved.id}');
      expect(find.text(AgentText.whyKinds['record']!.en), findsOneWidget);
      await tester.tap(find.byKey(ValueKey('mute-${moved.id}')));
      await tester.pumpAndSettle();
      await core.agentRun();
      expect((await core.agentProposals()).where((p) => p.action == 'ops.move_due'), isEmpty);
      expect(core.agent.muted.single.action, 'ops.move_due');
      await tap(tester, 'open-settings');
      await reach(tester, find.byKey(const ValueKey('unmute-ops.move_due')));
      expect(find.text(AgentText.mutedTitle.en), findsOneWidget);
      await tap(tester, 'unmute-ops.move_due');
      expect(core.agent.muted, isEmpty);
    });

    testWidgets('a member sees no approvals to decide; settings say what Helm looks at', (
      tester,
    ) async {
      final core = await late();
      core
        ..role = 'member'
        ..agent.setLevel('prepare');
      await pumpApp(tester, core: core, size: laptop);
      expect((await core.agentProposals()).map((p) => p.action), ['ops.move_due']);
      await tap(tester, 'open-settings');
      await reach(tester, find.text(OpsAgent.what.en));
      expect(find.text(OpsAgent.what.en), findsOneWidget);
      expect(find.byKey(const ValueKey('agent-act')), findsNothing);
    });
  });

  group('the team and settings', () {
    testWidgets('an owner invites by email: the note opens in their own mail', (tester) async {
      final core = await pumpApp(tester);
      await tap(tester, 'open-settings');
      await tap(tester, 'invite');
      await enter(tester, 'invite-email', 'not-an-email');
      await tap(tester, 'invite-send');
      expect(find.text(rule('bad_email')), findsOneWidget);
      await enter(tester, 'invite-email', 'kim@advisors.ca');
      await pick(tester, 'grant-role', w(OpsRoles.names['consultant']!));
      await tap(tester, 'invite-send');
      expect(find.text(rule('bad_modules')), findsOneWidget);
      await tap(tester, 'grant-module-records');
      await tap(tester, 'invite-send');
      final i = core.invitationList.single;
      expect((i.email, i.role), ('kim@advisors.ca', 'consultant'));
      expect(i.grantedModules, ['records']);
      final mail = opened.single;
      // The core wrote the note; the app only opened it.
      expect(mail.toString(), core.mailto.single);
      expect(mail.scheme, 'mailto');
      expect(mail.path, 'kim@advisors.ca');
      final body = Uri.decodeComponent(mail.toString());
      expect(body, contains('https://ops.dutiva.ca/app'));
      expect(body, contains('(kim@advisors.ca)'));
      expect(body, contains('Maple Works'));

      await settleSnack(tester);
      await reach(tester, key('invitation-${i.id}'));
      await tap(tester, 'withdraw-${i.id}');
      expect(core.invitationList, isEmpty);
    });

    testWidgets('an owner sets a member a consultant\'s modules and window, in French', (
      tester,
    ) async {
      final core = FakeCore(signedIn: 'lee@maple.ca', organization: 'Maple Works');
      core.teamList.add(
        const OpsTeamMember(
          id: 'm-2',
          userId: 'u-2',
          email: 'mo@maple.ca',
          displayName: '',
          role: 'member',
          grantedModules: [],
        ),
      );
      await pumpApp(tester, core: core, french: true);
      await tap(tester, 'open-settings');
      await tap(tester, 'member-m-2');
      await pick(tester, 'grant-role', w(OpsRoles.names['consultant']!, french: true));
      await tap(tester, 'member-save');
      expect(find.text(rule('bad_modules', french: true)), findsOneWidget);
      await tap(tester, 'grant-module-finance');
      await today(tester, 'grant-expires');
      await tap(tester, 'member-save');
      final m = core.teamList.firstWhere((x) => x.id == 'm-2');
      expect(m.role, 'consultant');
      expect(m.grantedModules, ['finance']);
      expect(m.accessExpiresAt, dayOf());
    });

    testWidgets('the team shows each person by name, or address, in lists and pickers', (
      tester,
    ) async {
      final core = await seeded();
      core.teamList.addAll(const [
        OpsTeamMember(
          id: 'm-2',
          userId: 'u-2',
          email: 'mo@maple.ca',
          displayName: 'Mo Tremblay',
          role: 'member',
          grantedModules: [],
        ),
        OpsTeamMember(
          id: 'm-3',
          userId: 'u-3',
          email: 'kim@advisors.ca',
          displayName: '',
          role: 'viewer',
          grantedModules: [],
        ),
      ]);
      await pumpApp(tester, core: core, french: true);
      await goTo(tester, OpsCommon.work, french: true);
      await tap(tester, 'new-task');
      await tap(tester, 'task-assignee');
      expect(
        find.text('Mo Tremblay · ${w(OpsRoles.names['member']!, french: true)}'),
        findsWidgets,
      );
      await tester.tap(
        find.text('Mo Tremblay · ${w(OpsRoles.names['member']!, french: true)}').last,
      );
      await tester.pumpAndSettle();
      await enter(tester, 'task-title', 'Appeler Birch');
      await tap(tester, 'save');
      expect(core.taskList.single.assigneeMemberId, 'm-2');
      await goTo(tester, OpsCommon.home, french: true);
      await tap(tester, 'open-settings');
      await reach(tester, key('member-m-2'));
      expect(
        find.text('Mo Tremblay · ${w(OpsRoles.names['member']!, french: true)}'),
        findsOneWidget,
      );
      expect(find.textContaining('mo@maple.ca'), findsOneWidget);
      expect(
        find.text('kim@advisors.ca · ${w(OpsRoles.names['viewer']!, french: true)}'),
        findsOneWidget,
      );
    });

    testWidgets('the member names themself; the owner edits the organization', (tester) async {
      final core = await pumpApp(tester);
      await tap(tester, 'open-settings');
      await tap(tester, 'my-name');
      await enter(tester, 'my-name-field', 'Lee Chan');
      await tap(tester, 'my-name-save');
      expect(core.teamList.single.displayName, 'Lee Chan');
      await reach(tester, key('my-name'));
      expect(find.text('Lee Chan'), findsOneWidget);

      await tap(tester, 'org-edit');
      await enter(tester, 'org-country', 'Canada');
      await tap(tester, 'org-save');
      expect(find.text(rule('bad_country')), findsOneWidget);
      await enter(tester, 'org-name', 'Maple Works Co');
      await enter(tester, 'org-legal-name', 'Maple Works Cooperative Inc.');
      await enter(tester, 'org-country', 'ca');
      await pick(tester, 'org-locale', w(OpsProfile.languages['fr']!));
      await tap(tester, 'org-save');
      expect(core.organization, 'Maple Works Co');
      expect(
        (core.legalName, core.country, core.defaultLocale),
        ('Maple Works Cooperative Inc.', 'CA', 'fr'),
      );
      expect(find.text('Maple Works Co'), findsWidgets);
      expect(find.text('Maple Works Cooperative Inc. · CA'), findsOneWidget);
    });

    testWidgets('someone who doesn\'t manage has no edit of the organization', (tester) async {
      final core = await seeded(role: 'member');
      await pumpApp(tester, core: core);
      await tap(tester, 'open-settings');
      expect(key('org-edit'), findsNothing);
      expect(key('my-name'), findsOneWidget);
    });

    testWidgets('a member takes their data: the core\'s export, through the share sheet', (
      tester,
    ) async {
      final core = await seeded();
      await pumpApp(tester, core: core, french: true);
      await tap(tester, 'open-settings');
      await reach(tester, key('export'));
      expect(text(OpsExport.note, french: true), findsOneWidget);
      final syncs = core.syncs;
      await tap(tester, 'export-json');
      final (name, mime, body) = shared.single;
      expect(name, startsWith('dutiva-ops-maple-works-'));
      expect(name, endsWith('.json'));
      expect(mime, 'application/json');
      expect(body, await core.export('fr'));
      expect(body, contains('"language": "fr"'));
      expect(body, contains('Birch Supply'));
      // The trail hears of it on the sync that follows.
      expect(core.syncs, greaterThan(syncs));

      shared.clear();
      await tap(tester, 'export-csv');
      expect(shared.map((f) => f.$1).single, endsWith('-crm_companies.csv'));
      expect(shared.single.$2, 'text/csv');
      expect(shared.single.$3, contains('co-1,Birch Supply'));
    });

    testWidgets('someone who doesn\'t manage sees the team, not its controls', (tester) async {
      final core = await seeded(role: 'manager');
      await pumpApp(tester, core: core);
      await tap(tester, 'open-settings');
      expect(text(OpsTeam.onlyManagers), findsOneWidget);
      expect(key('invite'), findsNothing);
      expect(key('audit'), findsNothing);
    });

    testWidgets('the only owner cannot leave yet; signing out returns to sign-in', (tester) async {
      final core = await pumpApp(tester, size: laptop, theme: ThemeMode.dark);
      await tap(tester, 'open-settings');
      await tap(tester, 'leave');
      await tap(tester, 'leave-confirm');
      expect(find.text(rule('last_owner')), findsOneWidget);
      await tap(tester, 'sign-out');
      expect(core.signedIn, isNull);
      expect(text(OpsCommon.signInTitle), findsOneWidget);
    });

    testWidgets('incomplete account deletion signs out and says the server is finishing', (
      tester,
    ) async {
      final core = await pumpApp(tester, size: laptop);
      core.deleteIncomplete = true;
      await tap(tester, 'open-settings');
      await tap(tester, 'delete-account');
      await tap(tester, 'delete-account-confirm');
      expect(core.accountDeleted, isTrue);
      expect(text(OpsCommon.signInTitle), findsOneWidget);
      expect(find.text(ErasureText.serverFinishing.en), findsOneWidget);
    });

    testWidgets('language and theme change at once and are kept', (tester) async {
      final kept = <String, String?>{};
      final prefs = Prefs(write: (k, v) async => kept[k] = v);
      await pumpApp(tester, prefs: prefs);
      await tap(tester, 'open-settings');
      await reach(tester, find.text('Français'));
      await tester.tap(find.text('Français'));
      await tester.pumpAndSettle();
      expect(text(OpsCommon.settings, french: true), findsWidgets);
      await tester.tap(text(OpsCommon.themeDark, french: true));
      await tester.pumpAndSettle();
      expect(kept, {'ops.language': 'fr', 'ops.theme': 'dark'});
    });
  });

  test('incomplete account deletion signs the workspace out and stays an error', () async {
    final core = FakeCore(signedIn: 'ada@maple.ca', organization: 'Maple Works')
      ..deleteIncomplete = true;
    final workspace = Workspace(core);
    await workspace.load();

    Object? failure;
    try {
      await workspace.deleteAccount();
    } on Failure catch (f) {
      failure = f;
    }
    expect((failure as Failure?)?.code, 'delete_incomplete');
    expect(workspace.email, isNull);
    expect(workspace.stage, Stage.signedOut);
  });

  group('the catalogue', () {
    test('every refusal the core names for Ops has its words', () {
      final wiki = File('../../docs/wiki/Core.md').readAsStringSync();
      final ops = wiki.substring(wiki.indexOf('## Ops'), wiki.indexOf('## The preview book'));
      final errors = RegExp(r'\| `InvalidOps\(code\)` \|[^\n]*').firstMatch(wiki)!.group(0)!;
      final codes = <String>{};
      for (final m in RegExp(r'`InvalidOps` \(([^)]*)\)').allMatches(ops)) {
        codes.addAll(RegExp('`([a-z_]+)`').allMatches(m.group(1)!).map((c) => c.group(1)!));
      }
      codes.addAll(
        RegExp('`([a-z_]+)`').allMatches(errors).map((c) => c.group(1)!).where((c) => c != 'ops'),
      );
      expect(codes.length, greaterThan(50));
      expect(codes.difference(OpsRules.codes.keys.toSet()), isEmpty);
    });

    test('no claim the fact sheet forbids, and the same hedge in both languages', () {
      final dir = Directory('../../packages/dutiva_l10n/lib/src/ops');
      final words = [
        for (final f in dir.listSync().whereType<File>()) f.readAsStringSync().toLowerCase(),
      ].join('\n');
      for (final banned in [
        'accounting',
        'bookkeeping',
        'general ledger',
        'compliant',
        'certified',
        'automates',
        'unlimited',
        'free ',
        'comptabilit',
        'grand livre',
        'conforme',
        'certifié',
        'illimité',
      ]) {
        expect(words.contains(banned), isFalse, reason: banned);
      }
    });
  });
  testWidgets('an owner lowers Helm for the organization', (tester) async {
    final core = await pumpApp(tester);
    await tap(tester, 'open-settings');
    expect(find.byKey(const ValueKey('org-agent')), findsOneWidget);
    expect(find.byKey(const ValueKey('org-cap-record')), findsOneWidget);
    expect(find.byKey(const ValueKey('org-cap-remind')), findsOneWidget);
    await tap(tester, 'org-cap-record');
    await tester.tap(find.text(AgentText.caps['suggest']!.en).last);
    await tester.pumpAndSettle();
    expect(core.agent.orgCaps.single.kind, 'record');
    expect(core.agent.orgCaps.single.level, 'suggest');
  });
}

String _offset(DateTime t) {
  final o = t.timeZoneOffset;
  String two(int n) => n.abs().toString().padLeft(2, '0');
  return '${o.isNegative ? '-' : '+'}${two(o.inHours)}:${two(o.inMinutes.remainder(60))}';
}
