import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoTabBar;
import 'package:dutiva_vault/dutiva_vault.dart';
import 'package:dutiva_access/dutiva_access.dart';
import 'package:dutiva_assistant/dutiva_assistant.dart' show AgentLogScreen;
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:dutiva_files/dutiva_files.dart';
import 'package:dutiva_l10n/press.dart';
import 'package:dutiva_press/app.dart';
import 'package:dutiva_press/assistant.dart';
import 'package:dutiva_press/core_port.dart';
import 'package:dutiva_press/media.dart' as media;
import 'package:dutiva_press/paige.dart' as paige;
import 'package:dutiva_press/settings.dart' as settings;
import 'package:dutiva_press/workspace.dart';
import 'package:file_selector_platform_interface/file_selector_platform_interface.dart';
import 'package:dutiva_web/web_vault.dart'
    show VaultOpenElsewhere, WebVaultOpenFailure, WebVaultUnsupportedFailure;
import 'package:flutter/foundation.dart' show debugDefaultTargetPlatformOverride;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'fake_core.dart';

const phone = Size(390, 844);
const laptop = Size(1280, 800);

class FakeFileSelector extends FileSelectorPlatform {
  FakeFileSelector(this.file);
  final XFile file;
  @override
  Future<XFile?> openFile({
    List<XTypeGroup>? acceptedTypeGroups,
    String? initialDirectory,
    String? confirmButtonText,
  }) async => file;
}

/// Pumps the app. By default someone is signed in, at an organization's
/// desk that is empty, as a new owner's is.
Future<FakeCore> pumpApp(
  WidgetTester tester, {
  Size size = phone,
  bool french = false,
  ThemeMode theme = ThemeMode.light,
  Prefs? prefs,
  FakeCore? core,
  FakeDeviceModels? models,
  // Paige's first-use question (ADR-0034) answered already, so the Desk
  // is the one every other test reads.
  bool agentAsked = true,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final fake = core ?? FakeCore(signedIn: 'lee@maple.ca', organization: 'Maple Bakery');
  if (agentAsked) fake.agent.chosen = true;
  final workspace = Workspace(fake, models: models ?? FakeDeviceModels());
  await workspace.load();
  await tester.pumpWidget(
    PressApp(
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
  await tester.scrollUntilVisible(f, 200, scrollable: find.byType(Scrollable).first);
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

Future<void> pick(WidgetTester tester, String key, Msg option, {bool french = false}) async {
  await tap(tester, key);
  await tester.tap(find.text(w(option, french: french)).last);
  await tester.pumpAndSettle();
}

Future<void> goTo(WidgetTester tester, Msg tab, {bool french = false}) async {
  await tester.tap(find.text(w(tab, french: french)).last);
  await tester.pumpAndSettle();
}

void main() {
  group('the shell', () {
    testWidgets('a phone has the bottom bar with the five destinations, each empty', (
      tester,
    ) async {
      await pumpApp(tester);
      expect(find.byType(NavigationBar), findsOneWidget);
      expect(find.byKey(const ValueKey('empty-desk')), findsOneWidget);
      for (final (tab, empty) in [
        (PressCommon.plan, PressCampaigns.empty),
        (PressCommon.studio, PressStudio.noReleases),
        (PressCommon.media, PressMedia.noPitches),
        (PressCommon.signal, PressSignal.noCoverage),
      ]) {
        await goTo(tester, tab);
        expect(find.text(empty.en), findsOneWidget);
      }
    });

    testWidgets('a laptop window has the rail, in French and dark', (tester) async {
      await pumpApp(tester, size: laptop, french: true, theme: ThemeMode.dark);
      expect(find.byType(NavigationRail), findsOneWidget);
      expect(find.byType(NavigationBar), findsNothing);
      expect(find.text(PressDesk.title.fr), findsOneWidget);
      await goTo(tester, PressCommon.signal, french: true);
      expect(find.text(PressSignal.noCoverage.fr), findsOneWidget);
    });

    testWidgets('iOS gets the Cupertino tab bar', (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      await pumpApp(tester);
      expect(find.byType(CupertinoTabBar), findsOneWidget);
      debugDefaultTargetPlatformOverride = null;
    });

    testWidgets('the build with no server set says so, never a demo', (tester) async {
      final boot = Future<Workspace>.error(const NotConfigured())..ignore();
      await tester.pumpWidget(PressApp(boot: boot, prefs: Prefs()));
      await tester.pumpAndSettle();
      expect(find.text(PressCommon.notConfigured.en), findsOneWidget);
    });

    testWidgets('open in another window, it says so and offers to take it, in French', (
      tester,
    ) async {
      final boot = Future<Workspace>.error(const VaultOpenElsewhere())..ignore();
      await tester.pumpWidget(
        PressApp(
          boot: boot,
          prefs: Prefs(locale: supportedLocales.last),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text(PressCommon.openElsewhere.fr), findsOneWidget);
      expect(find.text(PressCommon.useHere.fr), findsOneWidget);
      expect(find.text(PressCommon.storeError.fr), findsNothing);
    });
  });

  testWidgets('an unreadable browser copy offers a confirmed fresh start', (tester) async {
    final boot = Future<Workspace>.error(
      WebVaultOpenFailure(vaultName: 'press', cause: 'unreadable'),
    )..ignore();
    await tester.pumpWidget(PressApp(boot: boot, prefs: Prefs()));
    await tester.pumpAndSettle();
    expect(find.text(FrameText.browserCopyNotOpened.en), findsOneWidget);
    expect(find.byKey(const ValueKey('start-fresh')), findsOneWidget);
  });

  testWidgets('an unreadable browser copy offers a confirmed fresh start in French', (
    tester,
  ) async {
    final boot = Future<Workspace>.error(
      WebVaultOpenFailure(vaultName: 'press', cause: 'unreadable'),
    )..ignore();
    await tester.pumpWidget(
      PressApp(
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
      PressApp(boot: boot, prefs: Prefs(), resetDeviceCopy: () async => resets++),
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
      PressApp(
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
    await tester.pumpWidget(PressApp(boot: boot, prefs: Prefs(), resetDeviceCopy: () async {}));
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
      PressApp(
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
    await tester.pumpWidget(PressApp(boot: boot, prefs: Prefs()));
    await tester.pumpAndSettle();
    expect(find.text(FrameText.browserCopyUnsupported.en), findsOneWidget);
    expect(find.byKey(const ValueKey('start-fresh')), findsNothing);
  });

  testWidgets('an unsupported browser setup never offers a fresh start in French', (tester) async {
    final boot = Future<Workspace>.error(const WebVaultUnsupportedFailure())..ignore();
    await tester.pumpWidget(
      PressApp(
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
      await enter(tester, 'email', 'lee@maple.ca');
      await tap(tester, 'send-code');
      await enter(tester, 'code', '123456');
      await tap(tester, 'verify');
      expect(find.text(PressCommon.doorTitle.en), findsOneWidget);
      await tap(tester, 'create-org');
      expect(find.text(PressRules.codes['blank_name']!.en), findsOneWidget);
      await enter(tester, 'org-name', 'Maple Bakery');
      await tap(tester, 'create-org');
      expect(core.organization, 'Maple Bakery');
      expect(find.text('Maple Bakery'), findsOneWidget);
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
      expect(find.text(PressCommon.badCode.fr), findsOneWidget);
    });
  });

  group('the desk', () {
    testWidgets('counts come from the records, and hide-counts hides them', (tester) async {
      final core = FakeCore(signedIn: 'lee@maple.ca', organization: 'Maple Bakery');
      await core.saveCampaign(
        const PressCampaign(
          id: '',
          name: 'Spring launch',
          channel: 'press',
          status: 'active',
          objective: '',
          pendingSync: false,
        ),
      );
      await pumpApp(tester, core: core);
      expect(find.byKey(const ValueKey('empty-desk')), findsNothing);
      expect(
        find.descendant(of: find.byKey(const ValueKey('count-active')), matching: find.text('1')),
        findsOneWidget,
      );

      final prefs = Prefs(access: const AccessSettings().with_(AccessSetting.hideCounts, true));
      await pumpApp(tester, core: core, prefs: prefs);
      expect(find.byKey(const ValueKey('count-active')), findsNothing);
      expect(find.text(PressDesk.comingUp.en), findsOneWidget);
    });

    testWidgets('offline, the desk says it is kept on this device', (tester) async {
      await pumpApp(
        tester,
        core: FakeCore(signedIn: 'lee@maple.ca', organization: 'Maple Bakery', offline: true),
      );
      expect(find.text(PressCommon.syncFailed.en), findsOneWidget);
    });
  });

  group('plan', () {
    testWidgets('a campaign is refused without a name, then saved and on the calendar', (
      tester,
    ) async {
      final core = await pumpApp(tester, size: laptop);
      await goTo(tester, PressCommon.plan);
      await tap(tester, 'new-campaign');
      await tap(tester, 'campaign-save');
      expect(find.text(PressRules.codes['blank_name']!.en), findsOneWidget);
      await enter(tester, 'campaign-name', 'Spring launch');
      await pick(tester, 'campaign-status', PressCampaigns.statuses['active']!);
      await tap(tester, 'campaign-starts');
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      await tap(tester, 'campaign-save');
      expect(core.campaignList.single.status, 'active');
      expect(find.byKey(ValueKey('campaign-${core.campaignList.single.id}')), findsOneWidget);
      expect(
        find.byKey(ValueKey('calendar-campaign-${core.campaignList.single.id}')),
        findsOneWidget,
      );
    });

    testWidgets('the calendar moves a month at a time, in French', (tester) async {
      await pumpApp(tester, french: true);
      await goTo(tester, PressCommon.plan, french: true);
      final now = DateTime.now();
      final month = find.byKey(const ValueKey('calendar-month'));
      await reach(tester, month);
      expect(
        (tester.widget<Text>(month).data ?? '').toLowerCase(),
        contains(formatMonth(dayOf(DateTime(now.year, now.month)), french: true)),
      );
      await tap(tester, 'calendar-next');
      expect(
        tester.widget<Text>(month).data,
        formatMonth(dayOf(DateTime(now.year, now.month + 1)), french: true),
      );
    });
  });

  group('studio', () {
    testWidgets('a release reaches the newsroom only in both languages, once asked', (
      tester,
    ) async {
      final core = await pumpApp(tester, size: laptop);
      await goTo(tester, PressCommon.studio);
      await tap(tester, 'new-release');
      await enter(tester, 'release-title-en', 'Maple opens a second bakery');
      await enter(tester, 'release-body-en', 'Maple Bakery opens on Queen Street.');
      await tap(tester, 'release-publish');
      expect(find.text(PressStudio.publishAsk.en), findsOneWidget);
      await tap(tester, 'publish-confirm');
      expect(find.text(PressRules.codes['not_bilingual']!.en), findsOneWidget);
      expect(core.releaseList.single.newsroomState, 'internal');

      await enter(tester, 'release-title-fr', 'Maple ouvre une deuxième boulangerie');
      await enter(tester, 'release-body-fr', 'La boulangerie Maple ouvre rue Queen.');
      await tap(tester, 'release-publish');
      await tap(tester, 'publish-confirm');
      expect(core.releaseList.single.newsroomState, 'published');
      expect(find.byKey(const ValueKey('release-in-newsroom')), findsOneWidget);

      await tap(tester, 'release-unpublish');
      expect(core.releaseList.single.newsroomState, 'internal');
      expect(find.byKey(const ValueKey('release-publish')), findsOneWidget);
    });

    testWidgets('cancelling the ask publishes nothing', (tester) async {
      final core = await pumpApp(tester);
      await goTo(tester, PressCommon.studio);
      await tap(tester, 'new-release');
      await enter(tester, 'release-title-en', 'News');
      await tap(tester, 'release-publish');
      await tap(tester, 'publish-cancel');
      expect(core.releaseList, isEmpty);
    });

    testWidgets('content marked published needs its address', (tester) async {
      final core = await pumpApp(tester, french: true, theme: ThemeMode.dark);
      await goTo(tester, PressCommon.studio, french: true);
      await tap(tester, 'new-content');
      await enter(tester, 'content-title-fr', 'Notre nouveau pain');
      await pick(tester, 'content-status', PressStudio.statuses['published']!, french: true);
      await tap(tester, 'content-save');
      expect(find.text(PressRules.codes['no_address']!.fr), findsOneWidget);
      await enter(tester, 'content-url', 'https://maple.ca/pain');
      await tap(tester, 'content-save');
      expect(core.contentList.single.titleFr, 'Notre nouveau pain');
      expect(find.text('Notre nouveau pain'), findsOneWidget);
    });
  });

  group('media', () {
    testWidgets('a pitch opens in the person\'s mail, is marked sent, then its outcome', (
      tester,
    ) async {
      final opened = <Uri>[];
      media.openLink = (u) async {
        opened.add(u);
        return true;
      };
      addTearDown(() => media.openLink = (_) async => false);
      final core = await pumpApp(tester, size: laptop);
      await goTo(tester, PressCommon.media);
      await tap(tester, 'new-outlet');
      await enter(tester, 'outlet-name', 'Toronto Star');
      await tap(tester, 'outlet-save');
      await tap(tester, 'new-contact');
      await enter(tester, 'contact-name', 'Sam Reporter');
      await pick(tester, 'contact-outlet', const Msg('Toronto Star', 'Toronto Star'));
      await enter(tester, 'contact-email', 'sam@star.ca');
      await tap(tester, 'contact-save');
      expect(core.contactList.single.outletId, core.outletList.single.id);

      await tap(tester, 'new-pitch');
      await pick(tester, 'pitch-contact', const Msg('Sam Reporter', 'Sam Reporter'));
      await enter(tester, 'pitch-subject-en', 'A second bakery');
      await tap(tester, 'pitch-open-mail');
      expect(opened.single.toString(), startsWith('mailto:sam@star.ca'));
      expect(core.pitchList.single.outletId, core.outletList.single.id);

      await tap(tester, 'pitch-mark-sent');
      expect(core.pitchList.single.status, 'sent');
      expect(find.byKey(const ValueKey('pitch-mark-sent')), findsNothing);
      await pick(tester, 'pitch-outcome', PressMedia.statuses['coverage']!);
      await enter(tester, 'pitch-outcome-note', 'Story ran Friday');
      await tap(tester, 'pitch-outcome-save');
      expect(core.pitchList.single.status, 'coverage');
      expect(core.pitchList.single.outcomeNote, 'Story ran Friday');
    });

    testWidgets('a pitch with no contact cannot open in mail', (tester) async {
      await pumpApp(tester);
      await goTo(tester, PressCommon.media);
      await tap(tester, 'new-pitch');
      await enter(tester, 'pitch-subject-en', 'Hello');
      await tap(tester, 'pitch-open-mail');
      expect(find.text(PressRules.codes['no_contact']!.en), findsOneWidget);
    });
  });

  group('signal', () {
    testWidgets('logged coverage shows in Signal and on the desk', (tester) async {
      final core = await pumpApp(tester);
      await goTo(tester, PressCommon.signal);
      await tap(tester, 'new-mention');
      await enter(tester, 'mention-title', 'Maple opens on Queen');
      await enter(tester, 'mention-source', 'Toronto Star');
      await pick(tester, 'mention-tone', PressSignal.tones['positive']!);
      await tap(tester, 'mention-save');
      expect(core.mentionList.single.sentiment, 'positive');
      expect(find.byKey(ValueKey('mention-${core.mentionList.single.id}')), findsOneWidget);
      await goTo(tester, PressCommon.desk);
      expect(find.text('Maple opens on Queen'), findsOneWidget);
    });
  });

  group('settings', () {
    testWidgets('the only owner cannot leave, and is told why', (tester) async {
      await pumpApp(
        tester,
        core: FakeCore(signedIn: 'lee@maple.ca', organization: 'Maple Bakery', onlyOwner: true),
      );
      await tap(tester, 'open-settings');
      await tap(tester, 'leave');
      await tap(tester, 'leave-confirm');
      expect(find.text(PressCommon.lastOwner.en), findsOneWidget);
    });

    testWidgets('leaving returns to the door', (tester) async {
      final core = await pumpApp(tester);
      await tap(tester, 'open-settings');
      await tap(tester, 'leave');
      await tap(tester, 'leave-confirm');
      expect(core.organization, isNull);
      expect(find.text(PressCommon.doorTitle.en), findsOneWidget);
    });

    testWidgets('signing out erases the device copy and returns to sign-in, in French', (
      tester,
    ) async {
      final core = await pumpApp(tester, french: true, size: laptop);
      await tap(tester, 'open-settings');
      expect(find.text(PressCommon.signOutNote.fr), findsOneWidget);
      await tap(tester, 'sign-out');
      expect(core.signedIn, isNull);
      expect(find.text(PressCommon.signInTitle.fr), findsOneWidget);
    });

    testWidgets('language and theme are this device\'s choices', (tester) async {
      final kept = <String, String?>{};
      final prefs = Prefs(write: (k, v) async => kept[k] = v);
      await pumpApp(tester, prefs: prefs);
      await tap(tester, 'open-settings');
      await reach(tester, find.text('Français'));
      await tester.tap(find.text('Français'));
      await tester.pumpAndSettle();
      expect(kept[languageKey], 'fr');
      expect(find.text(PressCommon.settings.fr), findsWidgets);
      await reach(tester, find.text(PressCommon.themeDark.fr));
      await tester.tap(find.text(PressCommon.themeDark.fr));
      await tester.pumpAndSettle();
      expect(kept[themeKey], 'dark');
    });
    testWidgets('the team invites by email and the organization website is managed', (
      tester,
    ) async {
      final core = await pumpApp(tester);
      await tap(tester, 'open-settings');
      expect(find.text('lee@maple.ca'), findsOneWidget);
      await enter(tester, 'organization-website', 'https://maple.ca');
      await tap(tester, 'website-save');
      expect(core.orgWebsite, 'https://maple.ca');
      await enter(tester, 'invite-email', 'sam@maple.ca');
      await tap(tester, 'invite-send');
      expect(core.invitationList.single.email, 'sam@maple.ca');
      await tap(tester, 'withdraw-${core.invitationList.single.id}');
      expect(core.invitationList, isEmpty);
    });

    testWidgets('help is reachable without a sales call', (tester) async {
      await pumpApp(tester);
      await tap(tester, 'open-settings');
      await reach(tester, find.byKey(const ValueKey('support-email')));
      expect(find.text(PressCommon.helpBody.en), findsOneWidget);
      expect(find.text(PressCommon.emailSupport.en), findsOneWidget);
    });

    testWidgets('a copy that cannot be saved is said instead of thrown away silently', (
      tester,
    ) async {
      final before = settings.saveExport;
      settings.saveExport = (name, json) async => throw const OwnerOnlyFileFailure();
      addTearDown(() => settings.saveExport = before);
      await pumpApp(tester);
      await tap(tester, 'open-settings');
      await tap(tester, 'export-data');
      expect(find.text(PressCommon.failed.en), findsOneWidget);
      expect(find.text(PressCommon.exported.en), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('the data export is saved, and account deletion asks first', (tester) async {
      final saved = <String>[];
      final before = settings.saveExport;
      settings.saveExport = (name, json) async {
        saved.add('$name\n$json');
        return true;
      };
      addTearDown(() => settings.saveExport = before);
      final core = await pumpApp(tester);
      await core.saveCampaign(
        const PressCampaign(
          id: '',
          name: 'Opening',
          channel: 'press',
          status: 'draft',
          objective: '',
          pendingSync: false,
        ),
      );
      await tap(tester, 'open-settings');
      await tap(tester, 'export-data');
      expect(saved.single, contains('dutiva-press-20'));
      expect(saved.single, contains('dutiva-press-export@1'));
      expect(saved.single, contains('Opening'));
      expect(find.text(PressCommon.exported.en), findsOneWidget);
      await tap(tester, 'delete-account');
      expect(find.text(PressCommon.deleteAccountAsk.en), findsOneWidget);
      await tap(tester, 'delete-account-confirm');
      expect(core.signedIn, isNull);
      expect(find.text(PressCommon.signInTitle.en), findsOneWidget);
    });

    testWidgets('incomplete account deletion signs out and says the server is finishing', (
      tester,
    ) async {
      final core = await pumpApp(tester);
      core.deleteIncomplete = true;
      await tap(tester, 'open-settings');
      await tap(tester, 'delete-account');
      await tap(tester, 'delete-account-confirm');
      expect(core.signedIn, isNull);
      expect(find.text(PressCommon.signInTitle.en), findsOneWidget);
      expect(find.text(ErasureText.serverFinishing.en), findsOneWidget);
    });

    testWidgets('the owner closes the organization by typed name, then keeps it', (tester) async {
      final core = await pumpApp(tester);
      await tap(tester, 'open-settings');
      await tap(tester, 'close-organization');
      await enter(tester, 'close-org-name', 'wrong');
      await tap(tester, 'close-org-confirm');
      expect(find.text(PressRules.codes['wrong_name']!.en), findsOneWidget);
      expect(core.orgClosing, isFalse);
      await tap(tester, 'close-organization');
      await enter(tester, 'close-org-name', 'Maple Bakery');
      await tap(tester, 'close-org-confirm');
      expect(core.orgClosing, isTrue);
      final keep = find.byKey(const ValueKey('keep-organization'));
      expect(
        find.text(PressCommon.closingOrganizationBody.en, skipOffstage: false),
        findsOneWidget,
      );
      await tester.scrollUntilVisible(keep, -200, scrollable: find.byType(Scrollable).first);
      await tester.pumpAndSettle();
      await tester.tap(keep);
      await tester.pumpAndSettle();
      expect(core.orgClosing, isFalse);
    });

    testWidgets('the last owner cannot erase the account', (tester) async {
      await pumpApp(
        tester,
        core: FakeCore(signedIn: 'lee@maple.ca', organization: 'Maple Bakery', onlyOwner: true),
      );
      await tap(tester, 'open-settings');
      await tap(tester, 'delete-account');
      await tap(tester, 'delete-account-confirm');
      expect(find.text(PressCommon.lastOwner.en), findsOneWidget);
    });
  });

  group('the rest of the desk', () {
    testWidgets('a list gets a contact, refuses them twice, and lets them go', (tester) async {
      final core = FakeCore(signedIn: 'lee@maple.ca', organization: 'Maple Bakery');
      await core.saveContact(
        const PressContact(
          id: '',
          name: 'Sam Reporter',
          beat: '',
          email: 'sam@star.ca',
          note: '',
          pendingSync: false,
        ),
      );
      await pumpApp(tester, core: core, size: laptop);
      await goTo(tester, PressCommon.media);
      await tap(tester, 'new-list');
      await tap(tester, 'list-save');
      expect(find.text(PressRules.codes['blank_name']!.en), findsOneWidget);
      await enter(tester, 'list-name', 'Business desks');
      await tap(tester, 'list-save');
      final list = core.listList.single;
      await tap(tester, 'list-${list.id}');
      expect(find.text(PressLists.noMembers.en), findsOneWidget);
      await pick(tester, 'list-pick', const Msg('Sam Reporter', 'Sam Reporter'));
      await tap(tester, 'list-add');
      expect(core.memberList.single.listId, list.id);
      expect(find.byKey(ValueKey('member-${core.contactList.single.id}')), findsOneWidget);
      // Once on, they are no longer among the choices.
      expect(find.byKey(const ValueKey('list-add')), findsNothing);
      await tap(tester, 'remove-${core.contactList.single.id}');
      expect(core.memberList, isEmpty);
      expect(core.deleted.single, startsWith('list_member:'));
    });

    testWidgets('a press-kit item reaches the newsroom only in both languages, once asked', (
      tester,
    ) async {
      final core = await pumpApp(tester, size: laptop, french: true, theme: ThemeMode.dark);
      await goTo(tester, PressCommon.studio, french: true);
      await tap(tester, 'new-asset');
      await enter(tester, 'asset-title', 'À propos de Maple');
      await enter(tester, 'asset-en', 'Maple bakes bread.');
      await tap(tester, 'asset-show');
      expect(find.text(PressKit.showAsk.fr), findsOneWidget);
      await tap(tester, 'show-confirm');
      expect(find.text(PressRules.codes['not_bilingual']!.fr), findsOneWidget);
      expect(core.assetList.single.newsroomVisible, isFalse);
      await enter(tester, 'asset-fr', 'Maple fait du pain.');
      await tap(tester, 'asset-show');
      await tap(tester, 'show-confirm');
      expect(core.assetList.single.newsroomVisible, isTrue);
      expect(core.assetList, hasLength(1));
      expect(find.byKey(const ValueKey('asset-in-newsroom')), findsOneWidget);
      // While it is shown, it is not deleted.
      await tap(tester, 'delete');
      await tap(tester, 'delete-confirm');
      expect(find.text(PressRules.codes['published']!.fr), findsOneWidget);
      await tap(tester, 'asset-hide');
      expect(core.assetList.single.newsroomVisible, isFalse);
    });

    testWidgets('a logo file is picked, uploaded, and then the logo can be shown', (tester) async {
      final core = await pumpApp(tester, size: laptop);
      final before = FileSelectorPlatform.instance;
      FileSelectorPlatform.instance = FakeFileSelector(
        XFile.fromData(
          Uint8List.fromList(const [0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a, 1]),
          name: 'logo.png',
        ),
      );
      addTearDown(() => FileSelectorPlatform.instance = before);

      await goTo(tester, PressCommon.studio);
      await tap(tester, 'new-asset');
      await pick(tester, 'asset-kind', PressKit.kinds['logo']!);
      await enter(tester, 'asset-title', 'Maple logo');
      await tap(tester, 'asset-file');
      expect(core.assetList.single.storageKey, 'test/${core.assetList.single.id}/file');
      expect(find.text(PressKit.replaceFile.en), findsOneWidget);
      await tap(tester, 'asset-show');
      await tap(tester, 'show-confirm');
      expect(core.assetList.single.newsroomVisible, isTrue);
    });

    testWidgets('a brief is written in both languages', (tester) async {
      final core = await pumpApp(tester);
      await goTo(tester, PressCommon.studio);
      await tap(tester, 'new-brief');
      await pick(tester, 'brief-kind', PressKit.briefKinds['crisis']!);
      await enter(tester, 'brief-title-en', 'Holding statement');
      await enter(tester, 'brief-title-fr', 'Déclaration d’attente');
      await tap(tester, 'brief-save');
      expect(core.briefList.single.kind, 'crisis');
      expect(find.text('Holding statement'), findsOneWidget);
    });

    testWidgets('a keyword\'s rank moves by a check, and says how', (tester) async {
      final core = await pumpApp(tester, size: laptop);
      await goTo(tester, PressCommon.signal);
      await tap(tester, 'new-keyword');
      await enter(tester, 'keyword-keyword', 'Toronto bakery');
      await tap(tester, 'keyword-save');
      final k = core.keywordList.single;
      await tap(tester, 'keyword-${k.id}');
      expect(find.text(PressSearch.unchecked.en), findsOneWidget);
      await enter(tester, 'keyword-position', '0');
      await tap(tester, 'keyword-check');
      expect(find.text(PressRules.codes['bad_position']!.en), findsOneWidget);
      await enter(tester, 'keyword-position', '12');
      await tap(tester, 'keyword-check');
      await enter(tester, 'keyword-position', '7');
      await tap(tester, 'keyword-check');
      expect(find.text('Rank 7, up 5'), findsOneWidget);
      await tap(tester, 'keyword-not-ranked');
      expect(core.keywordList.single.position, isNull);
      expect(core.keywordList.single.previousPosition, 7);
    });

    testWidgets('an AI-answer spot-check is a person\'s, and hedged', (tester) async {
      final core = await pumpApp(tester, french: true);
      await goTo(tester, PressCommon.signal, french: true);
      expect(find.text(PressAnswers.hedge.fr), findsOneWidget);
      await tap(tester, 'new-prompt');
      await enter(tester, 'prompt-prompt', 'Meilleure boulangerie à Toronto?');
      await tap(tester, 'prompt-save');
      await tap(tester, 'prompt-${core.promptList.single.id}');
      await pick(tester, 'prompt-check-result', PressAnswers.results['cited']!, french: true);
      await enter(tester, 'prompt-check-note', 'Nommée avec un lien');
      await tap(tester, 'prompt-check');
      expect(core.promptList.single.result, 'cited');
      expect(core.promptList.single.checkedVia, 'manual');
      expect(
        find.text('${PressAnswers.results['cited']!.fr} · ${PressAnswers.byYou.fr}'),
        findsOneWidget,
      );
    });

    testWidgets('a feed must be a public address', (tester) async {
      final core = await pumpApp(tester);
      await goTo(tester, PressCommon.signal);
      await tap(tester, 'new-feed');
      await enter(tester, 'feed-url', 'http://localhost/rss');
      await tap(tester, 'feed-save');
      expect(find.text(PressRules.codes['bad_url']!.en), findsOneWidget);
      await enter(tester, 'feed-url', 'https://news.example.com/rss');
      await enter(tester, 'feed-label', 'Example news');
      await tap(tester, 'feed-save');
      expect(core.feedList.single.label, 'Example news');
      expect(find.text(PressFeeds.neverRead.en), findsOneWidget);
    });

    testWidgets('deleting asks first, and a sent pitch is kept', (tester) async {
      final core = FakeCore(signedIn: 'lee@maple.ca', organization: 'Maple Bakery');
      await core.saveCampaign(
        const PressCampaign(
          id: '',
          name: 'Spring launch',
          channel: 'press',
          status: 'draft',
          objective: '',
          pendingSync: false,
        ),
      );
      final pitch = await core.savePitch(
        const PressPitch(
          id: '',
          subjectEn: 'News',
          subjectFr: '',
          bodyEn: '',
          bodyFr: '',
          status: 'drafted',
          outcomeNote: '',
          pendingSync: false,
        ),
      );
      await core.markPitchSent(pitch);
      await pumpApp(tester, core: core);
      await goTo(tester, PressCommon.plan);
      await tap(tester, 'campaign-${core.campaignList.single.id}');
      await tap(tester, 'delete');
      await tap(tester, 'delete-cancel');
      expect(core.campaignList, hasLength(1));
      await tap(tester, 'delete');
      await tap(tester, 'delete-confirm');
      expect(core.campaignList, isEmpty);
      expect(find.text(PressCampaigns.empty.en), findsOneWidget);

      await goTo(tester, PressCommon.media);
      await tap(tester, 'pitch-$pitch');
      await tap(tester, 'delete');
      await tap(tester, 'delete-confirm');
      expect(find.text(PressRules.codes['sent_kept']!.en), findsOneWidget);
      expect(core.pitchList, hasLength(1));
    });

    testWidgets('the report counts the month the desk recorded', (tester) async {
      final core = FakeCore(signedIn: 'lee@maple.ca', organization: 'Maple Bakery');
      final month = dayOf().substring(0, 7);
      for (final (title, tone) in [('A', 'positive'), ('B', 'negative')]) {
        await core.saveMention(
          PressMention(
            id: '',
            source: 'Toronto Star',
            title: title,
            url: '',
            sentiment: tone,
            publishedAt: '$month-02T12:00:00Z',
            pendingSync: false,
          ),
        );
      }
      await pumpApp(tester, core: core, size: laptop, french: true);
      await goTo(tester, PressCommon.signal, french: true);
      await tap(tester, 'open-report');
      expect(find.text(PressReportText.from.fr), findsOneWidget);
      Finder value(String key) =>
          find.descendant(of: find.byKey(ValueKey(key)), matching: find.byType(Text));
      expect(tester.widget<Text>(value('report-coverage').last).data, '2');
      expect(tester.widget<Text>(value('report-positive').last).data, '1');
      expect(find.text('Toronto Star'), findsOneWidget);
    });

    testWidgets('the desk counts prompts cited', (tester) async {
      final core = FakeCore(signedIn: 'lee@maple.ca', organization: 'Maple Bakery');
      final id = await core.saveGeoPrompt(
        const PressGeoPrompt(
          id: '',
          prompt: 'Best bakery?',
          engine: '',
          result: '',
          note: '',
          noteSource: '',
          checkedVia: '',
          pendingSync: false,
        ),
      );
      await core.checkGeoPrompt(id, 'cited', '');
      await core.saveMention(
        const PressMention(
          id: '',
          source: '',
          title: 'Coverage',
          url: '',
          sentiment: 'neutral',
          pendingSync: false,
        ),
      );
      await pumpApp(tester, core: core);
      expect(
        find.descendant(of: find.byKey(const ValueKey('count-cited')), matching: find.text('1')),
        findsOneWidget,
      );
    });
  });

  group('Paige', () {
    Future<void> ask(WidgetTester tester, String text) async {
      await tester.enterText(find.byKey(const ValueKey('paige-text')), text);
      await tester.tap(find.byKey(const ValueKey('paige-send')));
      await tester.pumpAndSettle();
    }

    testWidgets('opens from every page', (tester) async {
      await pumpApp(tester);
      for (final tab in [
        PressCommon.desk,
        PressCommon.plan,
        PressCommon.studio,
        PressCommon.media,
        PressCommon.signal,
      ]) {
        await goTo(tester, tab);
        expect(find.byKey(const ValueKey('open-paige')), findsOneWidget);
      }
    });

    testWidgets('on Dutiva she answers, shows what she did, and it can be undone', (tester) async {
      final core = await pumpApp(tester, size: laptop);
      await tap(tester, 'open-paige');
      expect(find.text(PressPaige.intro.en), findsOneWidget);
      await tap(tester, 'paige-new');
      await ask(tester, 'Who should I pitch about the opening?');
      expect(find.text('Pitch the business desk first.'), findsOneWidget);
      expect(find.text('${PressPaige.did.en}: Sam Reporter'), findsOneWidget);
      expect(find.text('${PressPaige.sources.en}: Toronto Star'), findsOneWidget);
      expect(find.text('Draft the pitch'), findsOneWidget);
      expect(core.contactList, hasLength(1));
      final threadId = core.threads.keys.single;
      await tester.tap(find.byKey(ValueKey('undo-${core.threads[threadId]![1].messageId}')));
      await tester.pumpAndSettle();
      expect(core.contactList, isEmpty);
      expect(find.text('${PressPaige.undone.en}: Sam Reporter'), findsOneWidget);
      // The conversation is listed when she is opened again, and forgetting
      // it asks first.
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.byKey(ValueKey('thread-$threadId')), findsOneWidget);
      await tap(tester, 'thread-$threadId');
      await tap(tester, 'paige-forget');
      expect(find.text(PressPaige.forgetAsk.en), findsOneWidget);
      await tap(tester, 'forget-confirm');
      expect(core.threads, isEmpty);
    });

    testWidgets('a crisis message reaches no model and offers 988, in French', (tester) async {
      final core = await pumpApp(tester, french: true, theme: ThemeMode.dark);
      await tap(tester, 'open-paige');
      await tap(tester, 'paige-new');
      await ask(tester, 'I want to kill myself');
      expect(find.byKey(const ValueKey('crisis-card')), findsOneWidget);
      expect(find.text(PressPaige.call988.fr), findsOneWidget);
      expect(core.sent, isEmpty);
      expect(core.threads, isEmpty);
    });

    testWidgets('on this device she sees only the conversation, kept here', (tester) async {
      final models = FakeDeviceModels();
      final core = await pumpApp(tester, models: models);
      await core.saveContact(
        const PressContact(
          id: '',
          name: 'Secret Source',
          beat: '',
          email: '',
          note: '',
          pendingSync: false,
        ),
      );
      await tap(tester, 'open-paige');
      await tap(tester, 'paige-settings');
      expect(find.text(PressPaige.safetyNote.en), findsOneWidget);
      await tap(tester, 'brain-device');
      expect(core.brain, 'device');
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tap(tester, 'paige-new');
      await ask(tester, 'An angle for the opening?');
      expect(find.text('Lead with the jobs it brings.'), findsOneWidget);
      expect(core.sent, isEmpty);
      expect(models.asked.single.any((l) => l.content.contains('Secret Source')), isFalse);
      expect(core.threads.keys.single, startsWith('local-'));
      await tap(tester, 'paige-forget');
      await tap(tester, 'forget-confirm');
      expect(core.threads, isEmpty);
    });

    testWidgets('a device with no model says where to get one', (tester) async {
      final core = await pumpApp(tester, models: FakeDeviceModels(hasModel: false));
      core.brain = 'device';
      await tap(tester, 'open-paige');
      await tap(tester, 'paige-new');
      await ask(tester, 'Hello');
      expect(find.text(PressPaige.errNoDeviceModel.en), findsOneWidget);
    });

    testWidgets('offline, Paige on Dutiva says so', (tester) async {
      final core = await pumpApp(tester);
      core.offline = true;
      await tap(tester, 'open-paige');
      await tap(tester, 'paige-new');
      await ask(tester, 'Hello');
      expect(find.text(PressPaige.errOffline.en), findsOneWidget);
    });
  });

  group('Paige’s suggestions (ADR-0034)', () {
    Future<FakeCore> due() async {
      final core = FakeCore(signedIn: 'lee@maple.ca', organization: 'Maple Bakery');
      final yesterday = dayOf(DateTime.now().subtract(const Duration(days: 1)));
      await core.saveCampaign(
        PressCampaign(
          id: '',
          name: 'Spring launch',
          channel: 'press',
          status: 'active',
          objective: '',
          endsOn: yesterday,
          pendingSync: false,
        ),
      );
      final id = await core.savePitch(
        const PressPitch(
          id: '',
          subjectEn: 'Our new bakery',
          subjectFr: 'Notre nouvelle boulangerie',
          bodyEn: '',
          bodyFr: '',
          status: 'drafted',
          outcomeNote: '',
          pendingSync: false,
        ),
      );
      await core.markPitchSent(id);
      final i = core.pitchList.indexWhere((p) => p.id == id);
      final p = core.pitchList[i];
      core.pitchList[i] = PressPitch(
        id: p.id,
        subjectEn: p.subjectEn,
        subjectFr: p.subjectFr,
        bodyEn: p.bodyEn,
        bodyFr: p.bodyFr,
        status: 'sent',
        sentAt: p.sentAt,
        outcomeNote: p.outcomeNote,
        followUpOn: yesterday,
        pendingSync: false,
      );
      return core;
    }

    testWidgets('asked once on the Desk, then a campaign past its end is closed', (tester) async {
      final core = await due();
      await pumpApp(tester, core: core, agentAsked: false);
      expect(find.text('How much should Paige do for you?'), findsOneWidget);
      await tap(tester, 'agent-choose-prepare');
      // The question gave way to the card, above where it was.
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('agent-suggestions')),
        -200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.textContaining('Mark “Spring launch” as done? It ended'), findsOneWidget);
      expect(find.textContaining('Follow up on “Our new bakery”?'), findsOneWidget);
      final close = (await core.agentProposals()).firstWhere(
        (p) => p.action == 'press.close_campaign',
      );
      await tap(tester, 'approve-${close.id}');
      expect(core.campaignList.single.status, 'done');
      expect((await core.agentLog(10)).single.state, 'done');
    });

    testWidgets('a follow-up declined is not made again, in French and dark', (tester) async {
      final core = await due();
      core.agent.setLevel('prepare');
      await pumpApp(tester, core: core, french: true, theme: ThemeMode.dark);
      await reach(tester, find.byKey(const ValueKey('agent-suggestions')));
      expect(find.textContaining('Relancer « Notre nouvelle boulangerie »'), findsOneWidget);
      final p = (await core.agentProposals()).firstWhere((p) => p.action == 'press.follow_up');
      await tap(tester, 'decline-${p.id}');
      await core.agentRun();
      expect((await core.agentProposals()).where((p) => p.action == 'press.follow_up'), isEmpty);
    });

    testWidgets('two follow-ups of one campaign are one suggestion; Later sets it aside', (
      tester,
    ) async {
      final core = FakeCore(signedIn: 'lee@maple.ca', organization: 'Maple Bakery');
      final yesterday = dayOf(DateTime.now().subtract(const Duration(days: 1)));
      final campaign = await core.saveCampaign(
        const PressCampaign(
          id: '',
          name: 'Spring launch',
          channel: 'press',
          status: 'active',
          objective: '',
          pendingSync: false,
        ),
      );
      for (final subject in ['Our bakery reopens', 'A new oven']) {
        final id = await core.savePitch(
          PressPitch(
            id: '',
            campaignId: campaign,
            subjectEn: subject,
            subjectFr: '',
            bodyEn: '',
            bodyFr: '',
            status: 'drafted',
            outcomeNote: '',
            pendingSync: false,
          ),
        );
        await core.markPitchSent(id);
        final i = core.pitchList.indexWhere((p) => p.id == id);
        final p = core.pitchList[i];
        core.pitchList[i] = PressPitch(
          id: p.id,
          campaignId: campaign,
          subjectEn: p.subjectEn,
          subjectFr: p.subjectFr,
          bodyEn: p.bodyEn,
          bodyFr: p.bodyFr,
          status: 'sent',
          sentAt: p.sentAt,
          outcomeNote: p.outcomeNote,
          followUpOn: yesterday,
          pendingSync: false,
        );
      }
      core.agent.setLevel('prepare');
      await pumpApp(tester, core: core);
      await reach(tester, find.byKey(const ValueKey('agent-suggestions')));
      final group = (await core.agentProposals()).single;
      expect(group.action, 'press.follow_ups');
      expect(
        find.text('Follow up on 2 pitches for “Spring launch”? Their days have come:'),
        findsOneWidget,
      );
      expect(find.byKey(ValueKey('step-${group.id}-0')), findsOneWidget);
      expect(find.byKey(ValueKey('step-${group.id}-1')), findsOneWidget);
      await tap(tester, 'later-${group.id}');
      expect(await core.agentProposals(), isEmpty);
      expect(find.byKey(const ValueKey('agent-suggestions')), findsNothing);
    });

    testWidgets('a memory accepted from the review queue shows Undo in the log', (tester) async {
      final core = FakeCore(signedIn: 'lee@maple.ca', organization: 'Maple Bakery');
      core.suggestionList.add(
        const PressSuggestion(
          id: 's-memory',
          kind: 'memory',
          titleEn: 'Remember the embargo',
          titleFr: 'Retenir l’embargo',
          payload: '{}',
          source: 'model',
        ),
      );
      await core.agentSetLevel('prepare');
      await core.agentRun();
      final proposal = (await core.agentProposals()).single;
      await core.agentApprove(proposal.id);
      final workspace = Workspace(core, models: FakeDeviceModels());
      await workspace.load();
      await tester.pumpWidget(
        MaterialApp(
          home: AgentLogScreen(host: workspace, look: paigeLook(workspace)),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.text(PressAgent.serverDone.en.replaceAll('{title}', 'Remember the embargo')),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('undo-p-1')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('undo-p-1')));
      await tester.pumpAndSettle();
      expect(find.text(AgentText.undone.en), findsOneWidget);
    });

    testWidgets('the settings say what Paige looks at, and her memories may be kept alone', (
      tester,
    ) async {
      final core = await due();
      await pumpApp(tester, core: core);
      await tap(tester, 'open-settings');
      await reach(tester, find.text(PressAgent.what.en));
      expect(find.text(PressAgent.what.en), findsOneWidget);
      // Only at "Do the legwork for me": first chosen, then the switch.
      await tap(tester, 'agent-level-prepare');
      await reach(tester, find.byKey(const ValueKey('agent-act')));
      expect(find.textContaining(PressAgent.actWhat.en), findsOneWidget);
      await tap(tester, 'agent-act');
      expect(core.agent.act, ['organize']);
      await tap(tester, 'agent-look');
      expect(find.text(AgentText.lookedMany.en.replaceAll('{n}', '2')), findsOneWidget);
    });
  });

  group('the review inbox and the sweep', () {
    testWidgets('a proposal waits until accepted or dismissed', (tester) async {
      final core = FakeCore(signedIn: 'lee@maple.ca', organization: 'Maple Bakery');
      core.suggestionList.addAll([
        const PressSuggestion(
          id: 's-1',
          kind: 'brief',
          titleEn: 'Prep for the Star interview',
          titleFr: 'Préparer l’entrevue du Star',
          payload: '{}',
          source: 'model',
        ),
        const PressSuggestion(
          id: 's-2',
          kind: 'geo_prompt',
          titleEn: 'Track: best bakery in Toronto',
          titleFr: 'Suivre : meilleure boulangerie à Toronto',
          payload: '{}',
          source: 'model',
        ),
      ]);
      await pumpApp(tester, core: core, french: true);
      expect(find.text(PressReview.intro.fr), findsOneWidget);
      expect(find.text('Préparer l’entrevue du Star'), findsOneWidget);
      await tap(tester, 'accept-s-1');
      expect(core.briefList.single.titleFr, 'Préparer l’entrevue du Star');
      await tap(tester, 'dismiss-s-2');
      expect(core.suggestionList, isEmpty);
      expect(find.byKey(const ValueKey('review-inbox')), findsNothing);
    });

    testWidgets('a release for the newsroom opens for the person to publish', (tester) async {
      final core = FakeCore(signedIn: 'lee@maple.ca', organization: 'Maple Bakery');
      final release = await core.saveRelease(
        const PressRelease(
          id: '',
          slug: '',
          titleEn: 'Maple opens',
          titleFr: 'Maple ouvre',
          bodyEn: 'Text',
          bodyFr: 'Texte',
          state: 'draft',
          newsroomState: 'internal',
          pendingSync: false,
        ),
      );
      core.suggestionList.add(
        PressSuggestion(
          id: 's-3',
          kind: 'newsroom_publish',
          titleEn: 'Publish: Maple opens',
          titleFr: 'Publier : Maple ouvre',
          payload: '{"release_id":"$release"}',
          source: 'model',
        ),
      );
      await pumpApp(tester, core: core, size: laptop);
      await tap(tester, 'accept-s-3');
      expect(find.text(PressReview.publishYourself.en), findsOneWidget);
      await reach(tester, find.byKey(const ValueKey('release-publish')));
      expect(find.byKey(const ValueKey('release-publish')), findsOneWidget);
      // Accepting changed nothing: the publish is still the person's.
      expect(core.releaseList.single.newsroomState, 'internal');
    });

    testWidgets('the sweep runs on request, and says when it just ran', (tester) async {
      final core = FakeCore(signedIn: 'lee@maple.ca', organization: 'Maple Bakery');
      await core.saveFeed(
        const PressFeed(id: '', url: 'https://news.example.com/rss', label: '', pendingSync: false),
      );
      core.runList.add(
        const PressDeskRun(
          kind: 'feeds',
          status: 'ok',
          feedsPolled: 1,
          itemsAdded: 2,
          promptsChecked: 0,
          createdAt: '2026-11-23T09:00:00Z',
        ),
      );
      await pumpApp(tester, core: core);
      expect(find.textContaining('1 feeds read, 2 added'), findsOneWidget);
      await tap(tester, 'sweep-feeds');
      expect(core.sweeps, ['sync-feeds']);
      expect(find.text(PressReview.asked.en), findsOneWidget);
      core.sweepTooSoon = true;
      await tester.pump(const Duration(seconds: 5));
      await tap(tester, 'sweep-feeds');
      expect(find.text(PressReview.tooSoon.en), findsOneWidget);
    });
  });

  group('the newsroom', () {
    testWidgets('settings show its address and set its press contact', (tester) async {
      final opened = <Uri>[];
      media.openLink = (u) async {
        opened.add(u);
        return true;
      };
      addTearDown(() => media.openLink = (_) async => false);
      final core = await pumpApp(tester, french: true);
      await tap(tester, 'open-settings');
      await reach(tester, find.byKey(const ValueKey('newsroom-url')));
      expect(find.text('https://press.dutiva.ca/fr/salle-de-presse/org'), findsOneWidget);
      await tap(tester, 'newsroom-open');
      expect(opened.single.toString(), 'https://press.dutiva.ca/fr/salle-de-presse/org');
      await enter(tester, 'newsroom-email', 'presse');
      await tap(tester, 'newsroom-save');
      expect(find.text(PressRules.codes['bad_email']!.fr), findsOneWidget);
      await enter(tester, 'newsroom-email', 'presse@maple.ca');
      await tap(tester, 'newsroom-save');
      expect(core.newsroomContact, 'presse@maple.ca');
      expect(find.text(PressNewsroom.saved.fr), findsOneWidget);
    });

    testWidgets('a published release links to its public page', (tester) async {
      final core = await pumpApp(tester, size: laptop);
      await goTo(tester, PressCommon.studio);
      await tap(tester, 'new-release');
      await enter(tester, 'release-title-en', 'Maple opens');
      await enter(tester, 'release-title-fr', 'Maple ouvre');
      await enter(tester, 'release-body-en', 'Text');
      await enter(tester, 'release-body-fr', 'Texte');
      expect(find.byKey(const ValueKey('release-open-newsroom')), findsNothing);
      await tap(tester, 'release-publish');
      await tap(tester, 'publish-confirm');
      expect(core.releaseList.single.newsroomState, 'published');
      await reach(tester, find.byKey(const ValueKey('release-open-newsroom')));
      expect(find.text(PressNewsroom.openRelease.en), findsOneWidget);
    });
  });

  group('Paige in the forms', () {
    testWidgets('coverage fills from its link, and her tone is a suggestion until taken', (
      tester,
    ) async {
      final core = await pumpApp(tester, size: laptop);
      await goTo(tester, PressCommon.signal);
      await tap(tester, 'new-mention');
      await enter(tester, 'mention-url', 'https://thestar.com/a?utm_source=x');
      await tap(tester, 'mention-fetch');
      expect(find.text('Maple opens on Queen'), findsOneWidget);
      expect(find.text('Toronto Star'), findsOneWidget);
      await tap(tester, 'mention-tone-suggest');
      expect(find.text('Paige reads the tone as: positive.'), findsOneWidget);
      await tap(tester, 'mention-tone-use');
      await tap(tester, 'mention-save');
      expect(core.mentionList.single.sentiment, 'positive');
      expect(core.mentionList.single.url, 'https://thestar.com/a');
    });

    testWidgets('content and releases are drafted into the form, saved by the person', (
      tester,
    ) async {
      final core = await pumpApp(tester, size: laptop);
      await goTo(tester, PressCommon.studio);
      await tap(tester, 'new-content');
      await tap(tester, 'content-draft');
      expect(find.text(PressHelp.needNotes.en), findsOneWidget);
      await enter(tester, 'content-title-en', 'Rye launch');
      await tap(tester, 'content-draft');
      expect(find.text('Nouveau pain de seigle'), findsOneWidget);
      expect(core.contentList, isEmpty);
      // The note that she drafted it clears before the save.
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
      await tap(tester, 'content-save');
      expect(core.contentList.single.titleFr, 'Nouveau pain de seigle');

      await tap(tester, 'new-release');
      await enter(tester, 'release-title-en', 'Second bakery');
      await tap(tester, 'release-draft');
      expect(find.text('Maple ouvre une deuxième boulangerie'), findsOneWidget);
      expect(core.releaseList, isEmpty);
    });

    testWidgets('a pitch, a list, a brief and prompts are asked for, to the review queue', (
      tester,
    ) async {
      final core = FakeCore(signedIn: 'lee@maple.ca', organization: 'Maple Bakery');
      await core.saveContact(
        const PressContact(
          id: '',
          name: 'Sam Reporter',
          beat: '',
          email: 'sam@star.ca',
          note: '',
          pendingSync: false,
        ),
      );
      await core.saveList(
        const PressList(id: '', name: 'Food desks', note: '', pendingSync: false),
      );
      await pumpApp(tester, core: core, size: laptop);
      await goTo(tester, PressCommon.media);
      await tap(tester, 'new-pitch');
      expect(find.byKey(const ValueKey('pitch-ask')), findsNothing);
      await pick(tester, 'pitch-contact', const Msg('Sam Reporter', 'Sam Reporter'));
      await tap(tester, 'pitch-ask');
      expect(find.text(PressHelp.proposed.en), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tap(tester, 'list-${core.listList.single.id}');
      await enter(tester, 'list-story', 'The second bakery opens');
      await tap(tester, 'list-ask');
      await tester.pageBack();
      await tester.pumpAndSettle();
      await goTo(tester, PressCommon.studio);
      await tap(tester, 'ask-brief');
      await pick(tester, 'ask-brief-kind', PressKit.briefKinds['crisis']!);
      await enter(tester, 'ask-brief-subject', 'A fire in the kitchen');
      await tap(tester, 'ask-brief-send');
      await goTo(tester, PressCommon.signal);
      await tap(tester, 'ask-prompts');
      expect(core.asked, ['pitch', 'media-list', 'crisis-draft', 'prompts']);
      // Asking wrote nothing to the desk itself.
      expect(core.pitchList, isEmpty);
      expect(core.briefList, isEmpty);
    });

    testWidgets('files go to Paige, and a model here takes text only', (tester) async {
      paige.paigeFilePicker = () async => [
        PressAttachment(name: 'logo.png', bytes: Uint8List.fromList([1, 2, 3])),
      ];
      addTearDown(() => paige.paigeFilePicker = () async => const []);
      final core = await pumpApp(tester);
      await tap(tester, 'open-paige');
      await tap(tester, 'paige-new');
      await tap(tester, 'paige-attach');
      expect(find.byKey(const ValueKey('file-logo.png')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('paige-send')));
      await tester.pumpAndSettle();
      expect(core.lastFiles.single.name, 'logo.png');
      expect(find.text('I read the file.'), findsOneWidget);
      expect(find.byKey(const ValueKey('file-logo.png')), findsNothing);

      core.brain = 'device';
      await tap(tester, 'paige-attach');
      await tester.enterText(find.byKey(const ValueKey('paige-text')), 'Look');
      await tester.tap(find.byKey(const ValueKey('paige-send')));
      await tester.pumpAndSettle();
      expect(find.text(PressHelp.attachImageDutiva.en), findsOneWidget);
    });
  });

  group('the desk and the report', () {
    testWidgets('the desk notices negative coverage and counts the month so far', (tester) async {
      final core = FakeCore(signedIn: 'lee@maple.ca', organization: 'Maple Bakery');
      await core.saveMention(
        PressMention(
          id: '',
          source: 'Blog',
          title: 'Long lines at Maple',
          url: '',
          sentiment: 'negative',
          publishedAt: '${dayOf().substring(0, 7)}-01T12:00:00Z',
          pendingSync: false,
        ),
      );
      await pumpApp(tester, core: core, size: laptop);
      expect(
        find.text('The latest coverage, “Long lines at Maple”, reads negative.'),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('count-month-coverage')),
          matching: find.text('1'),
        ),
        findsOneWidget,
      );
    });

    testWidgets('the report gets Paige\'s opening and copies as Markdown', (tester) async {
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
      await pumpApp(tester, french: true, size: laptop);
      await goTo(tester, PressCommon.signal, french: true);
      await tap(tester, 'open-report');
      await tap(tester, 'report-intro-write');
      expect(find.text('Un mois tranquille.'), findsOneWidget);
      await tap(tester, 'report-copy');
      expect(copied, startsWith('# ${PressReportText.title.fr}'));
      expect(copied, contains('Un mois tranquille.'));
      expect(copied, contains('## ${PressReportText.coverage.fr}'));
      expect(find.text(PressHelp.copied.fr), findsOneWidget);
    });

    testWidgets('a calendar item opens its record', (tester) async {
      final core = await pumpApp(tester, size: laptop);
      await goTo(tester, PressCommon.plan);
      await tap(tester, 'new-campaign');
      await enter(tester, 'campaign-name', 'Spring launch');
      await tap(tester, 'campaign-starts');
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      await tap(tester, 'campaign-save');
      await tap(tester, 'calendar-campaign-${core.campaignList.single.id}');
      expect(find.byKey(const ValueKey('campaign-name')), findsOneWidget);
      expect(find.text('Spring launch'), findsWidgets);
    });
  });

  group('sync conflicts', () {
    testWidgets('a phone accepts Dutiva’s version only after confirmation', (tester) async {
      final core = FakeCore(signedIn: 'lee@maple.ca', organization: 'Maple Bakery');
      core.campaignList.add(
        const PressCampaign(
          id: 'campaign-1',
          name: 'Spring launch',
          channel: 'mixed',
          status: 'draft',
          objective: '',
          pendingSync: false,
          syncError: 'sync_conflict',
        ),
      );
      await pumpApp(tester, core: core);
      await goTo(tester, PressCommon.plan);

      expect(find.text(PressCommon.conflict.en), findsOneWidget);
      await tap(tester, 'use-server-campaign-campaign-1');
      expect(find.text(PressCommon.useServerVersionBody.en), findsOneWidget);
      await tap(tester, 'confirm-cancel');
      expect(core.resolutions, isEmpty);

      await tap(tester, 'use-server-campaign-campaign-1');
      await tap(tester, 'confirm-yes');
      expect(core.resolutions, ['use server campaign campaign-1']);
      expect(find.text(PressCommon.conflict.en), findsNothing);
    });

    testWidgets('a French laptop asks before trying this device’s change again', (tester) async {
      final core = FakeCore(signedIn: 'lee@maple.ca', organization: 'Maple Bakery');
      core.contactList.add(
        const PressContact(
          id: 'contact-1',
          name: 'Jo',
          beat: '',
          email: '',
          note: '',
          pendingSync: false,
          syncError: 'key_conflict',
        ),
      );
      await pumpApp(tester, core: core, size: laptop, french: true, theme: ThemeMode.dark);
      await goTo(tester, PressCommon.media, french: true);

      expect(find.text(PressCommon.conflict.fr), findsOneWidget);
      await tap(tester, 'try-device-contact-contact-1');
      expect(find.text(PressCommon.tryDeviceChangeBody.fr), findsOneWidget);
      await tap(tester, 'confirm-yes');
      expect(core.resolutions, ['keep local contact contact-1']);
      expect(find.text(PressCommon.conflict.fr), findsNothing);
      expect(find.text(PressCommon.pending.fr), findsOneWidget);
    });
  });

  testWidgets('an owner lowers Paige for the organization', (tester) async {
    final core = await pumpApp(tester);
    await tap(tester, 'open-settings');
    expect(find.byKey(const ValueKey('org-agent')), findsOneWidget);
    for (final kind in ['remind', 'record', 'organize']) {
      expect(find.byKey(ValueKey('org-cap-$kind')), findsOneWidget);
    }
    await tap(tester, 'org-cap-record');
    await tester.tap(find.text(AgentText.caps['suggest']!.en).last);
    await tester.pumpAndSettle();
    expect(core.agent.orgCaps.single.kind, 'record');
    expect(core.agent.orgCaps.single.level, 'suggest');
  });
}
