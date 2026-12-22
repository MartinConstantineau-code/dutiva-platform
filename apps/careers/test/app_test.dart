import 'dart:async';

import 'package:dutiva_vault/dutiva_vault.dart';
import 'package:dutiva_careers/app.dart';
import 'package:dutiva_web/web_vault.dart' show WebVaultOpenFailure, WebVaultUnsupportedFailure;
import 'package:dutiva_careers/core_port.dart';
import 'package:dutiva_careers/profile.dart' show resumePicker;
import 'package:dutiva_careers/settings.dart' show saveExport;
import 'package:dutiva_files/dutiva_files.dart';
import 'package:dutiva_careers/ui.dart';
import 'package:dutiva_careers/workspace.dart';
import 'package:dutiva_l10n/careers.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:dutiva_careers/incoming_links.dart';

import 'fake_core.dart';

const phone = Size(390, 844);
const laptop = Size(1280, 800);

/// Pumps the app. By default someone is signed in, with no profile yet,
/// and two postings on the board.
Future<FakeCore> pumpApp(
  WidgetTester tester, {
  Size size = phone,
  bool french = false,
  ThemeMode theme = ThemeMode.light,
  FakeCore? core,
  FakeDeviceModels? models,
  ({String postingId, bool apply})? link,
  Prefs? prefs,
  Stream<String>? links,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final fake =
      core ??
      FakeCore(
        signedIn: 'jane@example.com',
        postings: [
          posting('p1', 'Head baker', salary: '62000'),
          posting('p2', 'Remote pastry writer', location: 'Remote, Canada'),
        ],
      );
  final workspace = Workspace(
    fake,
    now: () => DateTime.utc(2026, 11, 23, 12),
    models: models ?? FakeDeviceModels(),
  )..link = link;
  await workspace.load();
  await tester.pumpWidget(
    CareersApp(
      boot: Future.value(workspace),
      prefs: prefs ?? Prefs(locale: french ? supportedLocales.last : null, themeMode: theme),
      links: links,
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
  if (f.hitTestable().evaluate().isNotEmpty) return;
  // Built but out of view, above or below: brought into view.
  if (f.evaluate().isNotEmpty) {
    await tester.ensureVisible(f.first);
    await tester.pumpAndSettle();
    return;
  }
  final list = find.byType(ListView).hitTestable().first;
  final scrollable = find.descendant(of: list, matching: find.byType(Scrollable)).first;
  // Not built: from the top, downwards.
  tester.state<ScrollableState>(scrollable).position.jumpTo(0);
  await tester.pumpAndSettle();
  await tester.scrollUntilVisible(f, 200, scrollable: scrollable);
  await tester.pumpAndSettle();
}

Future<void> enter(WidgetTester tester, String key, String text) async {
  final f = find.byKey(ValueKey(key));
  await reach(tester, f);
  await tester.enterText(f, text);
  await tester.pump();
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

/// A profile saved, with a résumé.
void withProfile(FakeCore c) => c.me = const CareersProfile(
  id: 'me',
  name: 'Jane Tremblay',
  email: 'jane@example.com',
  location: 'Ottawa, ON',
  headline: 'Pastry chef',
  summary: '',
  resumeText: 'Ten years of sourdough.',
  workAuthorization: 'authorized',
  pendingSync: false,
);

void withConflictedProfile(FakeCore c) {
  withProfile(c);
  final p = c.me!;
  c.me = CareersProfile(
    id: p.id,
    name: p.name,
    email: p.email,
    phone: p.phone,
    location: p.location,
    headline: p.headline,
    summary: p.summary,
    resumeText: p.resumeText,
    coverLetter: p.coverLetter,
    linkedin: p.linkedin,
    website: p.website,
    currentRole: p.currentRole,
    yearsExperience: p.yearsExperience,
    workAuthorization: p.workAuthorization,
    pendingSync: false,
    syncError: 'sync_conflict',
  );
}

Future<void> checkUnconfirmedPackage(WidgetTester tester, {required bool french}) async {
  final c = FakeCore(signedIn: 'jane@example.com');
  withProfile(c);
  c.packages.add(
    const CareersAgentApplication(
      id: 'pku',
      status: 'unconfirmed',
      company: 'maple-bakery',
      title: 'Head baker',
      location: 'Ottawa',
      url: 'https://maple.example/jobs/1',
      source: 'greenhouse',
      tailoredResume: 'Ten years of bread.',
      coverLetter: 'Dear Maple,',
      channel: 'greenhouse_api',
      error: 'submission_outcome_unconfirmed',
      createdAt: '2026-11-23T00:00:00Z',
      awaiting: false,
      pendingSync: false,
    ),
  );
  await pumpApp(tester, core: c, french: french);
  await goTo(tester, CareersCommon.profile, french: french);
  await tap(tester, 'open-agent');
  await tap(tester, 'package-pku');
  await tester.pumpAndSettle();
  expect(find.text(w(CareersAgent.unconfirmedBody, french: french)), findsOneWidget);
  expect(find.text(w(CareersAgent.status('unconfirmed'), french: french)), findsOneWidget);
  expect(find.textContaining('submission_outcome_unconfirmed'), findsNothing);
  expect(find.byKey(const ValueKey('approve-pku')), findsNothing);
  expect(find.text(w(CareersAgent.close, french: french)), findsOneWidget);
  expect(find.byKey(const ValueKey('skip-pku')), findsOneWidget);
  await tap(tester, 'skip-pku');
  expect(c.asked, contains('skip pku'));
}

void main() {
  test('a link from the web board names a posting, and whether to apply', () {
    final apply = portalLink(Uri.parse('https://careers.dutiva.ca/app/jobs/p%201/apply'));
    expect((apply?.postingId, apply?.apply), ('p 1', true));
    final view = portalLink(Uri.parse('https://careers.dutiva.ca/app/jobs/p1'));
    expect((view?.postingId, view?.apply), ('p1', false));
    expect(portalLink(Uri.parse('https://careers.dutiva.ca/app/settings')), isNull);
    expect(portalLink(Uri.parse('https://careers.dutiva.ca/jobs/p1')), isNull);
    // The old address is redirected before the app opens; it never names one.
    expect(portalLink(Uri.parse('https://dutiva.ca/careers/portal/jobs/p1')), isNull);
  });

  test('a device link is Careers’ own app address; unsafe links never open', () {
    expect(isCareersLink('https://careers.dutiva.ca/app/jobs/p1'), isTrue);
    expect(isCareersLink('https://dutiva.ca/app/jobs/p1'), isFalse);
    expect(isSignInLink('https://careers.dutiva.ca/app#access_token=t&refresh_token=r'), isTrue);
    expect(isSignInLink('https://careers.dutiva.ca/app/jobs/p1'), isFalse);
    expect(safeHttpsUri('https://boards.greenhouse.io/acme/jobs/1')?.host, 'boards.greenhouse.io');
    expect(safeHttpsUri('javascript:alert(1)'), isNull);
    expect(safeHttpsUri('http://example.com/x'), isNull);
  });

  testWidgets('opened at Apply from the web board, the form waits through signing in (fr)', (
    tester,
  ) async {
    final c = FakeCore(postings: [posting('p1', 'Boulanger')]);
    withProfile(c);
    await pumpApp(tester, core: c, french: true, link: (postingId: 'p1', apply: true));
    await enter(tester, 'email', 'jane@example.com');
    await tap(tester, 'send-code');
    await enter(tester, 'code', '123456');
    await tap(tester, 'verify');
    expect(find.byKey(const ValueKey('submit-application')), findsOneWidget);
    expect(find.text('${CareersBoard.applyTitle.fr} Boulanger'), findsOneWidget);
    // Back: the posting, then the board.
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text(CareersBoard.requirements.fr), findsOneWidget);
  });

  testWidgets('a posting link that arrives while the app runs opens its apply form', (
    tester,
  ) async {
    final c = FakeCore(signedIn: 'jane@example.com', postings: [posting('p1', 'Head baker')]);
    withProfile(c);
    final links = StreamController<String>();
    addTearDown(links.close);
    await pumpApp(tester, core: c, links: links.stream);
    links.add('https://careers.dutiva.ca/app/jobs/p1/apply');
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('submit-application')), findsOneWidget);
  });

  testWidgets('the board opens as the family apps do: brand, welcome, Claire, an end', (
    tester,
  ) async {
    final c = FakeCore(signedIn: 'jane@example.com', postings: [posting('p1', 'Head baker')]);
    withProfile(c);
    await pumpApp(tester, core: c);
    expect(find.text(CareersCommon.tagline.en.toUpperCase()), findsOneWidget);
    // Noon on the test's clock: the afternoon's welcome, by first name,
    // then the banner's gold run.
    expect(
      find.text('${CareersCommon.afternoon.en}, Jane. ${CareersCommon.heroAccent.en}'),
      findsOneWidget,
    );
    // The light-or-dark switch, then Claire from her corner.
    await tap(tester, 'theme-switch');
    expect(
      Theme.of(tester.element(find.byKey(const ValueKey('brand')))).brightness,
      Brightness.dark,
    );
    await tap(tester, 'ask-claire');
    expect(find.byKey(const ValueKey('claire-new')), findsOneWidget);
    // Back on the board: a clear end, and the standing line.
    await goTo(tester, CareersCommon.jobs);
    await reach(tester, find.byKey(const ValueKey('caught-up')));
    expect(find.byKey(const ValueKey('caught-up')), findsOneWidget);
    await reach(tester, find.text(CareersCommon.disclaimer.en));
    expect(find.text(CareersCommon.disclaimer.en), findsOneWidget);
  });

  testWidgets('Ctrl+2 goes to applications, and back returns to the board', (tester) async {
    await pumpApp(tester, size: laptop);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.digit2);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();
    expect(find.text(CareersBoard.yourApplications.en), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('brand')), findsOneWidget);
  });

  testWidgets('an unreadable browser copy offers a confirmed fresh start', (tester) async {
    final boot = Future<Workspace>.error(
      WebVaultOpenFailure(vaultName: 'careers', cause: 'unreadable'),
    )..ignore();
    await tester.pumpWidget(CareersApp(boot: boot, prefs: Prefs()));
    await tester.pumpAndSettle();
    expect(find.text(FrameText.browserCopyNotOpened.en), findsOneWidget);
    expect(find.byKey(const ValueKey('start-fresh')), findsOneWidget);
  });

  testWidgets('an unreadable browser copy offers a confirmed fresh start in French', (
    tester,
  ) async {
    final boot = Future<Workspace>.error(
      WebVaultOpenFailure(vaultName: 'careers', cause: 'unreadable'),
    )..ignore();
    await tester.pumpWidget(
      CareersApp(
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
      CareersApp(boot: boot, prefs: Prefs(), resetDeviceCopy: () async => resets++),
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
      CareersApp(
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
    await tester.pumpWidget(CareersApp(boot: boot, prefs: Prefs(), resetDeviceCopy: () async {}));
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
      CareersApp(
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
    await tester.pumpWidget(CareersApp(boot: boot, prefs: Prefs()));
    await tester.pumpAndSettle();
    expect(find.text(FrameText.browserCopyUnsupported.en), findsOneWidget);
    expect(find.byKey(const ValueKey('start-fresh')), findsNothing);
  });

  testWidgets('an unsupported browser setup never offers a fresh start in French', (tester) async {
    final boot = Future<Workspace>.error(const WebVaultUnsupportedFailure())..ignore();
    await tester.pumpWidget(
      CareersApp(
        boot: boot,
        prefs: Prefs(locale: supportedLocales.last),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text(FrameText.browserCopyUnsupported.fr), findsOneWidget);
    expect(find.byKey(const ValueKey('start-fresh')), findsNothing);
  });

  group('signing in', () {
    testWidgets('a code signs a new candidate in, straight to the board', (tester) async {
      final c = await pumpApp(tester, core: FakeCore());
      expect(find.text(w(CareersCommon.signInTitle)), findsOneWidget);
      await enter(tester, 'email', 'jane@example.com');
      await tap(tester, 'send-code');
      await enter(tester, 'code', '000000');
      await tap(tester, 'verify');
      expect(find.text(w(CareersCommon.badCode)), findsOneWidget);
      await enter(tester, 'code', '123456');
      await tap(tester, 'verify');
      expect(c.signedIn, 'jane@example.com');
      expect(find.text(w(CareersBoard.title)), findsOneWidget);
      expect(find.text(w(CareersBoard.empty)), findsOneWidget);
    });

    testWidgets('a sign-in link arriving while signed out signs in; a refusal is said', (
      tester,
    ) async {
      final c = FakeCore();
      final links = StreamController<String>();
      addTearDown(links.close);
      await pumpApp(tester, core: c, links: links.stream);
      links.add('https://careers.dutiva.ca/app#access_token=t&refresh_token=r');
      await tester.pumpAndSettle();
      expect(c.signedIn, 'linked@example.com');
      expect(find.text(w(CareersBoard.title)), findsOneWidget);
    });

    testWidgets('a refused sign-in link is said, and a new code can be asked for', (tester) async {
      final c = FakeCore();
      final links = StreamController<String>();
      addTearDown(links.close);
      await pumpApp(tester, core: c, links: links.stream);
      links.add('https://careers.dutiva.ca/app#error=server_error');
      await tester.pumpAndSettle();
      expect(find.text(w(CareersCommon.badLink)), findsOneWidget);
      await enter(tester, 'email', 'jane@example.com');
      await tap(tester, 'send-code');
      expect(find.text(w(CareersCommon.resendCode)), findsOneWidget);
      // Fewer than six digits cannot be verified.
      await enter(tester, 'code', '12345');
      expect(tester.widget<FilledButton>(find.byKey(const ValueKey('verify'))).onPressed, isNull);
      await tap(tester, 'resend-code');
      expect(find.byKey(const ValueKey('code')), findsOneWidget);
    });

    testWidgets('back from the mail app with a stale keyboard height, the card still shows', (
      tester,
    ) async {
      // Seen in Chrome on Android (2026-11-25): the code field had the
      // keyboard up when the person left to read their mail; on return the
      // browser still reported a keyboard almost the screen's height, and
      // the page under the bar collapsed to nothing.
      await pumpApp(tester, core: FakeCore());
      await enter(tester, 'email', 'jane@example.com');
      await tap(tester, 'send-code');
      tester.view.viewInsets = const FakeViewPadding(bottom: 800);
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
      await enter(tester, 'email', 'jane@example.com');
      await tap(tester, 'send-code');
      expect(kept[pendingCodeKey], endsWith('|jane@example.com'));

      // The browser dropped the tab and loaded the app again.
      final c = await pumpApp(
        tester,
        core: FakeCore(),
        prefs: Prefs.fromStored(pendingCode: kept[pendingCodeKey], write: write),
      );
      expect(find.byKey(const ValueKey('code')), findsOneWidget);
      expect(find.textContaining('jane@example.com'), findsOneWidget);
      await enter(tester, 'code', '123456');
      await tap(tester, 'verify');
      expect(c.signedIn, 'jane@example.com');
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
          pendingCode: '${old.millisecondsSinceEpoch}|jane@example.com',
          write: write,
        ),
      );
      expect(find.byKey(const ValueKey('email')), findsOneWidget);

      await enter(tester, 'email', 'jane@example.com');
      await tap(tester, 'send-code');
      await tester.tap(find.text(w(CareersCommon.otherEmail)));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('email')), findsOneWidget);
      expect(kept[pendingCodeKey], isNull);
    });

    testWidgets('the bar above the card switches the language and the theme', (tester) async {
      await pumpApp(tester, core: FakeCore());
      expect(find.text(CareersCommon.sendCode.en), findsOneWidget);
      await tap(tester, 'gate-language');
      expect(find.text(CareersCommon.signInTitle.fr), findsOneWidget);
      expect(find.text(CareersCommon.sendCode.fr), findsOneWidget);
      await tap(tester, 'gate-theme');
      expect(
        Theme.of(tester.element(find.byKey(const ValueKey('email')))).brightness,
        Brightness.dark,
      );
    });
  });

  for (final (french, size, theme) in [
    (false, phone, ThemeMode.light),
    (true, laptop, ThemeMode.dark),
  ]) {
    final lang = french ? 'fr' : 'en';
    testWidgets('the board filters, a posting opens, and applying needs a profile ($lang)', (
      tester,
    ) async {
      final c = await pumpApp(tester, french: french, size: size, theme: theme);
      String t(Msg m) => w(m, french: french);
      await reach(tester, find.text('Remote pastry writer'));
      expect(find.text('Head baker'), findsOneWidget);
      expect(find.text('Remote pastry writer'), findsOneWidget);
      // The salary is money, never a bare figure.
      expect(find.textContaining(formatMoney('62000', 'CAD', french: french)), findsOneWidget);
      await enter(tester, 'search', 'pastry');
      await tester.pumpAndSettle();
      expect(find.text('Head baker'), findsNothing);
      await enter(tester, 'search', '');
      await tester.pumpAndSettle();
      await tap(tester, 'posting-p1');
      expect(find.text(t(CareersBoard.requirements)), findsOneWidget);
      await tap(tester, 'apply');
      expect(find.text(t(CareersBoard.profileRequired)), findsOneWidget);
      // The profile, read from a file: only empty fields fill.
      resumePicker = () async =>
          (name: 'cv.txt', bytes: Uint8List.fromList('Jane Tremblay\nPastry chef'.codeUnits));
      await tap(tester, 'go-profile');
      await tap(tester, 'read-resume');
      expect(find.text(t(CareersProfileText.readDone)), findsOneWidget);
      await tap(tester, 'save-profile');
      expect(c.asked, contains('profile Jane Tremblay'));
      expect(tester.takeException(), isNull);
    });

    testWidgets('a candidate applies once, then withdraws ($lang)', (tester) async {
      final c = FakeCore(signedIn: 'jane@example.com', postings: [posting('p1', 'Head baker')]);
      withProfile(c);
      await pumpApp(tester, core: c, french: french, size: size, theme: theme);
      String t(Msg m) => w(m, french: french);
      await tap(tester, 'posting-p1');
      await tap(tester, 'apply');
      await enter(tester, 'cover-letter', 'Dear Maple');
      await tap(tester, 'submit-application');
      // A review that says who receives it, then it goes.
      expect(find.textContaining('Maple Bakery'), findsWidgets);
      await tap(tester, 'confirm-yes');
      expect(c.asked, contains('apply p1'));
      expect(find.text(t(CareersBoard.submitted)), findsOneWidget);
      // Its status, in both sides' words, and its withdrawal.
      await goTo(tester, CareersCommon.applications, french: french);
      expect(find.text(t(CareersBoard.status('submitted'))), findsOneWidget);
      await tester.tap(find.text('Head baker').last);
      await tester.pumpAndSettle();
      await tap(tester, 'withdraw');
      await tap(tester, 'confirm-yes');
      expect(c.asked.where((a) => a.startsWith('withdraw')), hasLength(1));
      expect(find.text(t(CareersBoard.status('withdrawn'))), findsOneWidget);
      expect(find.byKey(const ValueKey('withdraw')), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('Claire coaches, and a crisis reaches no model ($lang)', (tester) async {
      final c = await pumpApp(tester, french: french, size: size, theme: theme);
      String t(Msg m) => w(m, french: french);
      await goTo(tester, CareersCommon.claire, french: french);
      expect(find.text(t(CareersClaire.intro)), findsWidgets);
      await tap(tester, 'claire-new');
      await enter(tester, 'claire-text', 'How do I stand out?');
      await tap(tester, 'claire-send');
      expect(find.text('Lead with the ovens you ran.'), findsOneWidget);
      expect(find.text('Practise the answer'), findsOneWidget);
      expect(find.byKey(const ValueKey('source-0')), findsOneWidget);
      await enter(tester, 'claire-text', 'I keep thinking about suicide');
      await tap(tester, 'claire-send');
      expect(find.byKey(const ValueKey('crisis-card')), findsOneWidget);
      expect(find.text(t(CareersClaire.call988)), findsOneWidget);
      expect(c.asked.where((a) => a.contains('suicide')), isEmpty);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('Claire on this device runs the turn here (fr)', (tester) async {
    final models = FakeDeviceModels();
    final c = await pumpApp(tester, french: true, models: models);
    await goTo(tester, CareersCommon.claire, french: true);
    await tap(tester, 'claire-settings');
    expect(find.text(CareersClaire.safetyNote.fr), findsOneWidget);
    await tap(tester, 'brain-device');
    await tap(tester, 'share-profile');
    expect(c.brain, 'device');
    expect(c.shares, isTrue);
    // The system's back gesture, as on any device.
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tap(tester, 'claire-new');
    await enter(tester, 'claire-text', 'Bonjour');
    await tap(tester, 'claire-send');
    expect(models.asked, hasLength(1));
    expect(find.text('Lead with the ovens you ran.'), findsOneWidget);
    // No model here: said plainly.
    models.hasModel = false;
    await enter(tester, 'claire-text', 'Encore');
    await tap(tester, 'claire-send');
    expect(find.text(CareersClaire.errNoDeviceModel.fr), findsOneWidget);
  });

  testWidgets('the tools draft from the résumé, and the score is a signal', (tester) async {
    final c = FakeCore(signedIn: 'jane@example.com', postings: [posting('p1', 'Head baker')]);
    withProfile(c);
    await pumpApp(tester, core: c);
    await tap(tester, 'posting-p1');
    await tap(tester, 'tools-for-posting');
    await tap(tester, 'tool-match-score');
    expect(c.asked, contains('tool match-score Head baker'));
    expect(c.toolLangs, ['en']);
    expect(find.byKey(const ValueKey('tool-score')), findsOneWidget);
    expect(find.text(CareersClaire.scoreHedge.en), findsOneWidget);
    await tap(tester, 'tool-cover-letter');
    expect(find.text('Dear Maple Bakery,'), findsOneWidget);
    await tap(tester, 'use-letter');
    expect(
      tester.widget<TextField>(find.byKey(const ValueKey('cover-letter'))).controller!.text,
      'Dear Maple Bakery,',
    );
  });

  testWidgets('the tools ask for a résumé first', (tester) async {
    await pumpApp(tester);
    await goTo(tester, CareersCommon.profile);
    await tap(tester, 'open-tools');
    expect(find.text(CareersClaire.resumeRequired.en), findsOneWidget);
  });

  testWidgets('pasted tools need the job’s title and description, then answer in French', (
    tester,
  ) async {
    final c = FakeCore(signedIn: 'jane@example.com');
    withProfile(c);
    await pumpApp(tester, core: c, french: true);
    await goTo(tester, CareersCommon.profile, french: true);
    await tap(tester, 'open-tools');
    expect(
      tester.widget<OutlinedButton>(find.byKey(const ValueKey('tool-match-score'))).onPressed,
      isNull,
    );
    await enter(tester, 'tools-title', 'Boulanger');
    expect(
      tester.widget<OutlinedButton>(find.byKey(const ValueKey('tool-match-score'))).onPressed,
      isNull,
    );
    await enter(tester, 'tools-description', 'Pain au levain.');
    await tap(tester, 'tool-match-score');
    expect(c.toolLangs, ['fr']);
  });

  testWidgets('a conflicted profile can be replaced with Dutiva’s version after confirmation', (
    tester,
  ) async {
    final c = FakeCore(signedIn: 'jane@example.com');
    withConflictedProfile(c);
    await pumpApp(tester, core: c);
    await goTo(tester, CareersCommon.profile);
    expect(find.text(CareersCommon.conflict.en), findsOneWidget);
    await tap(tester, 'use-server-row');
    expect(find.text(CareersCommon.useServerVersionBody.en), findsOneWidget);
    await tap(tester, 'confirm-cancel');
    expect(c.asked.where((a) => a.startsWith('use server ')), isEmpty);
    await tap(tester, 'use-server-row');
    await tap(tester, 'confirm-yes');
    expect(c.asked, contains('use server profile me'));
    expect(find.text('Dutiva’s version'), findsOneWidget);
    expect(find.text(CareersCommon.conflict.en), findsNothing);
  });

  testWidgets('a conflicted profile can be reapplied in French (laptop, dark)', (tester) async {
    final c = FakeCore(signedIn: 'jane@example.com');
    withConflictedProfile(c);
    await pumpApp(tester, core: c, size: laptop, french: true, theme: ThemeMode.dark);
    await goTo(tester, CareersCommon.profile, french: true);
    expect(find.text(CareersCommon.conflict.fr), findsOneWidget);
    await tap(tester, 'keep-local-row');
    expect(find.text(CareersCommon.keepDeviceVersionBody.fr), findsOneWidget);
    await tap(tester, 'confirm-yes');
    expect(c.asked, contains('keep local profile me'));
    expect(find.text(CareersCommon.conflict.fr), findsNothing);
  });

  testWidgets('an invalid years entry is refused instead of dropped', (tester) async {
    final c = FakeCore(signedIn: 'jane@example.com');
    await pumpApp(tester, core: c);
    await goTo(tester, CareersCommon.profile);
    await tap(tester, 'edit-profile');
    await enter(tester, 'name', 'Jane Tremblay');
    await enter(tester, 'email', 'jane@example.com');
    await enter(tester, 'years', 'sixty');
    await tap(tester, 'save-profile');
    expect(find.text(CareersRules.codes['bad_number']!.en), findsOneWidget);
    expect(c.asked.where((a) => a.startsWith('profile ')), isEmpty);
  });

  testWidgets(
    'the agent is set up here, says each package waits unless they agree, and runs (laptop, dark)',
    (tester) async {
      final c = await pumpApp(tester, size: laptop, theme: ThemeMode.dark);
      // A rail on a wide window.
      expect(find.byType(NavigationRail), findsOneWidget);
      await goTo(tester, CareersCommon.profile);
      await tap(tester, 'open-agent');
      await tap(tester, 'agent-enabled');
      await enter(tester, 'agent-boards', 'workday:maple');
      await tap(tester, 'agent-save');
      expect(find.text(CareersRules.codes['bad_board']!.en), findsOneWidget);
      await enter(tester, 'agent-boards', 'greenhouse:maple');
      await tap(tester, 'agent-save');
      expect(c.asked, contains('agent true review greenhouse:maple'));
      await tap(tester, 'agent-scan');
      expect(find.textContaining('3'), findsWidgets);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('a queued package shows the outcome honestly and cannot be sent twice', (
    tester,
  ) async {
    final c = FakeCore(signedIn: 'jane@example.com');
    withProfile(c);
    c.packages.add(
      const CareersAgentApplication(
        id: 'pkq',
        status: 'queued',
        company: 'maple-bakery',
        title: 'Head baker',
        location: 'Ottawa',
        url: 'javascript:alert(1)',
        source: 'greenhouse',
        tailoredResume: 'Ten years of bread.',
        coverLetter: 'Dear Maple,',
        channel: 'greenhouse_api',
        submittedAt: '2026-11-23T11:00:00Z',
        error: 'HTTP 500',
        createdAt: '2026-11-23T00:00:00Z',
        awaiting: false,
        pendingSync: false,
      ),
    );
    await pumpApp(tester, core: c);
    await goTo(tester, CareersCommon.profile);
    await tap(tester, 'open-agent');
    await tap(tester, 'package-pkq');
    await tester.pumpAndSettle();
    expect(find.text(CareersAgent.queuedBody.en), findsOneWidget);
    expect(find.textContaining('HTTP 500'), findsOneWidget);
    expect(find.textContaining('greenhouse_api'), findsOneWidget);
    expect(find.byKey(const ValueKey('approve-pkq')), findsNothing);
    expect(find.byKey(const ValueKey('skip-pkq')), findsNothing);
    expect(find.text(CareersAgent.openPosting.en), findsNothing);
  });

  testWidgets('an unconfirmed package tells the truth and can only be closed', (tester) async {
    await checkUnconfirmedPackage(tester, french: false);
  });

  testWidgets('an unconfirmed package tells the truth in French and can only be closed', (
    tester,
  ) async {
    await checkUnconfirmedPackage(tester, french: true);
  });

  testWidgets('settings: the data leaves as one file, the profile can go, sign out', (
    tester,
  ) async {
    final c = FakeCore(signedIn: 'jane@example.com');
    withProfile(c);
    await pumpApp(tester, core: c);
    String? saved;
    final realSaver = saveExport;
    addTearDown(() => saveExport = realSaver);
    saveExport = (name, json) async {
      saved = '$name $json';
      return true;
    };
    await goTo(tester, CareersCommon.profile);
    await tap(tester, 'open-settings');
    await tap(tester, 'export');
    expect(saved, startsWith('dutiva-careers-2026-11-23.json'));
    await tap(tester, 'delete-profile');
    await tap(tester, 'confirm-yes');
    expect(c.asked, contains('delete profile'));
    await tap(tester, 'sign-out');
    expect(find.text(CareersCommon.signInTitle.en), findsOneWidget);
  });

  testWidgets('cancelling the export save does not say it left the device', (tester) async {
    final c = FakeCore(signedIn: 'jane@example.com');
    withProfile(c);
    await pumpApp(tester, core: c);
    final realSaver = saveExport;
    addTearDown(() => saveExport = realSaver);
    saveExport = (name, json) async => false;
    await goTo(tester, CareersCommon.profile);
    await tap(tester, 'open-settings');
    await tap(tester, 'export');
    expect(find.text(CareersCommon.exported.en), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a copy that cannot be saved is said instead of thrown away silently', (
    tester,
  ) async {
    final c = FakeCore(signedIn: 'jane@example.com');
    withProfile(c);
    await pumpApp(tester, core: c);
    final realSaver = saveExport;
    addTearDown(() => saveExport = realSaver);
    saveExport = (name, json) async => throw const OwnerOnlyFileFailure();
    await goTo(tester, CareersCommon.profile);
    await tap(tester, 'open-settings');
    await tap(tester, 'export');
    expect(find.text(CareersCommon.failed.en), findsOneWidget);
    expect(find.text(CareersCommon.exported.en), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the account is deleted only after the warning, then the device signs out', (
    tester,
  ) async {
    final c = FakeCore(signedIn: 'jane@example.com');
    withProfile(c);
    await pumpApp(tester, core: c);
    await goTo(tester, CareersCommon.profile);
    await tap(tester, 'open-settings');
    await tap(tester, 'delete-account');
    expect(find.text(CareersCommon.deleteAccountBody.en), findsOneWidget);
    await tap(tester, 'confirm-cancel');
    expect(c.asked, isNot(contains('delete account')));
    await tap(tester, 'delete-account');
    await tap(tester, 'confirm-yes');
    expect(c.asked, contains('delete account'));
    expect(find.text(CareersCommon.signInTitle.en), findsOneWidget);
  });

  testWidgets('incomplete account deletion signs out and says the server is finishing', (
    tester,
  ) async {
    final c = FakeCore(signedIn: 'jane@example.com')..deleteIncomplete = true;
    withProfile(c);
    await pumpApp(tester, core: c);
    await goTo(tester, CareersCommon.profile);
    await tap(tester, 'open-settings');
    await tap(tester, 'delete-account');
    await tap(tester, 'confirm-yes');
    expect(c.asked, contains('delete account'));
    expect(find.text(CareersCommon.signInTitle.en), findsOneWidget);
    expect(find.text(ErasureText.serverFinishing.en), findsOneWidget);
  });

  testWidgets('offline, the board still opens from the device, quietly said (fr, dark)', (
    tester,
  ) async {
    final c = FakeCore(
      signedIn: 'jane@example.com',
      postings: [posting('p1', 'Boulanger')],
      offline: true,
    );
    await pumpApp(tester, core: c, french: true, theme: ThemeMode.dark);
    await reach(tester, find.text('Boulanger'));
    expect(find.text('Boulanger'), findsOneWidget);
    expect(find.text(CareersCommon.syncFailed.fr), findsOneWidget);
    for (final tab in [CareersCommon.applications, CareersCommon.claire, CareersCommon.profile]) {
      await goTo(tester, tab, french: true);
      expect(tester.takeException(), isNull);
    }
  });

  group('Claire’s suggestions (ADR-0034)', () {
    FakeCore seeded() {
      final c = FakeCore(signedIn: 'jane@example.com');
      withProfile(c);
      c.packages.add(
        const CareersAgentApplication(
          id: 'pk1',
          status: 'needs_review',
          company: 'Maple Bakery',
          title: 'Head baker',
          location: 'Ottawa',
          url: 'https://example.com/pk1',
          source: 'greenhouse',
          tailoredResume: 'Ten years of bread.',
          coverLetter: 'Dear Maple,',
          matchScore: 82,
          createdAt: '2026-11-23T00:00:00Z',
          awaiting: true,
          pendingSync: false,
        ),
      );
      return c;
    }

    testWidgets('asked once on the board, then a package is sent only by the tap', (tester) async {
      final c = seeded()..assistantChosen = false;
      await pumpApp(tester, core: c);
      expect(find.text('How much should Claire do for you?'), findsOneWidget);
      await tap(tester, 'agent-choose-prepare');
      expect(
        find.text(
          'Send your application for Head baker at Maple Bakery (82% match)? The agent prepared '
          'a tailored résumé and cover letter; read them on the agent’s page first.',
        ),
        findsOneWidget,
      );
      expect(c.asked, isNot(contains('submit pk1')));
      await tap(tester, 'approve-p-pk1');
      expect(c.asked, contains('submit pk1'));
    });

    testWidgets('No, thanks skips the package, in French and dark', (tester) async {
      final c = seeded()..assistantLevel = 'prepare';
      await pumpApp(tester, core: c, french: true, theme: ThemeMode.dark);
      await tap(tester, 'decline-p-pk1');
      expect(c.asked, contains('skip pk1'));
      expect(
        find.text(AgentText.declined.fr.replaceAll('{assistant}', CareersClaire.name.fr)),
        findsOneWidget,
      );
    });

    testWidgets('applying in their name only after they agree, and stopped in one tap', (
      tester,
    ) async {
      final c = seeded();
      await pumpApp(tester, core: c, size: laptop);
      await goTo(tester, CareersCommon.profile);
      await tap(tester, 'open-agent');
      await tap(tester, 'agent-autonomy');
      await tester.tap(find.text(CareersAgent.autoSubmit.en).last);
      await tester.pumpAndSettle();
      // The consent, in its words, with the limit.
      expect(find.text(CareersAgent.consentTitle.en), findsOneWidget);
      expect(find.textContaining('never more than 5 in a day'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('consent-no')));
      await tester.pumpAndSettle();
      expect(c.asked.where((a) => a.startsWith('consent')), isEmpty);
      await tap(tester, 'agent-autonomy');
      await tester.tap(find.text(CareersAgent.autoSubmit.en).last);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('consent-yes')));
      await tester.pumpAndSettle();
      expect(c.asked, contains('consent 2026-11-27 5'));
      expect(find.byKey(const ValueKey('consent-given')), findsOneWidget);
      // Raising the limit asks again.
      await enter(tester, 'agent-cap', '10');
      await tap(tester, 'agent-save');
      expect(find.text(CareersAgent.consentTitle.en), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('consent-no')));
      await tester.pumpAndSettle();
      await tap(tester, 'consent-stop');
      expect(c.asked, contains('withdraw consent'));
      expect(find.text(CareersAgent.consentStopped.en), findsOneWidget);
    });
  });
}
