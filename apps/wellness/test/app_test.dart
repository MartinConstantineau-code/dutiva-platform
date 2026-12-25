import 'dart:async';

import 'package:dutiva_vault/dutiva_vault.dart';

import 'dart:convert';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:dutiva_assistant/dutiva_assistant.dart';
import 'package:dutiva_bridge/wellness.dart';
import 'package:dutiva_carry/dutiva_carry.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart' show CarryText, FrameText;
import 'package:dutiva_l10n/wellness.dart';
import 'package:dutiva_design/copy_text.dart';
import 'package:dutiva_design/wellness.dart';
import 'package:dutiva_mira/dutiva_mira.dart';
import 'package:dutiva_wellness/carry_screens.dart';
import 'package:dutiva_wellness/community_screen.dart' show CommunityScreen;
import 'package:dutiva_wellness/guide_screen.dart';
import 'package:dutiva_wellness/hard_day_screen.dart';
import 'package:dutiva_wellness/library_screen.dart';
import 'package:dutiva_wellness/mira_bubble.dart';
import 'package:dutiva_wellness/main.dart';
import 'package:dutiva_web/web_vault.dart' show WebVaultOpenFailure, WebVaultUnsupportedFailure;
import 'package:dutiva_wellness/mira_screen.dart';
import 'package:dutiva_wellness/record_screen.dart';
import 'package:dutiva_wellness/restart.dart';
import 'package:dutiva_wellness/review_desk.dart';
import 'package:dutiva_wellness/settings.dart';
import 'package:dutiva_wellness/strings.dart';
import 'package:dutiva_wellness/vault.dart';
import 'package:dutiva_wellness/video_call_screen.dart';
import 'package:dutiva_wellness/voice.dart';
import 'package:dutiva_wellness/knowledge_screen.dart';
import 'package:url_launcher_platform_interface/link.dart';
import 'package:url_launcher_platform_interface/method_channel_url_launcher.dart';
import 'package:url_launcher_platform_interface/url_launcher_platform_interface.dart';
import 'package:dutiva_wellness/your_data.dart';
import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fake_core.dart';
import 'fake_speech.dart';

const phone = Size(400, 932); // a tall phone: Home's painting takes the first screen's top
const laptop = Size(1280, 800);

/// Nine in the morning, so the welcome is fixed.
DateTime morning() => DateTime(2026, 11, 10, 9);

/// Pumps the whole app over [core] at [size].
Future<(Vault, Prefs)> pumpApp(
  WidgetTester tester, {
  FakeCore? core,
  Size size = phone,
  ThemeMode theme = ThemeMode.light,
  String? language = 'en',
  bool preview = false,
  DateTime Function() now = morning,
  bool letter = false,
  Prefs? prefs,
  BubblePort? bubble,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final p =
      prefs ?? Prefs(themeMode: theme, language: language, letter: letter, write: (_, _) async {});
  final vault = Vault(core ?? FakeCore(), preview: preview, now: now);
  await vault.load();
  final app = WellnessApp(boot: Future.value(vault), prefs: p, now: now);
  await tester.pumpWidget(bubble == null ? app : BubbleScope(port: bubble, child: app));
  await tester.pumpAndSettle();
  return (vault, p);
}

/// Mira's header actions, in either form: More on a phone, her
/// conversations' own button on a wide window.
Finder miraHeaderMenu() => find.byWidgetPredicate(
  (w) => w.key == const ValueKey('mira-more') || w.key == const ValueKey('mira-threads'),
);

/// Opens Mira's header menu where it is one (a phone); a wide window has
/// the buttons themselves.
Future<void> openMiraMenu(WidgetTester tester) async {
  final more = find.byKey(const ValueKey('mira-more'));
  if (more.evaluate().isEmpty) return;
  await tester.tap(more);
  await tester.pumpAndSettle();
}

/// Scrolls Today's list until [finder] is built and on screen: the
/// check-in comes first, so what follows starts below the fold on a phone.
Future<void> scrollTo(WidgetTester tester, Finder finder) async {
  // A lazy list builds only what is near the viewport. A kept-alive card
  // can stay in the element tree after scrolling out again, but then its
  // render object is deliberately not laid out; ensureVisible and tap
  // cannot use it until the viewport lays it out once more. Move in small,
  // non-ballistic steps so a card near the fold is found while it is still
  // in layout, rather than after a fling has carried it past.
  Element? laidOutElement() {
    for (final e in finder.evaluate()) {
      final render = e.renderObject;
      if (render == null || !render.attached || render.debugNeedsLayout) continue;
      if (render is! RenderBox || !render.hasSize) continue;
      final position = render.localToGlobal(Offset.zero);
      if (position.dx.isFinite && position.dy.isFinite) return e;
    }
    return null;
  }

  Future<void> reveal(Element e) async {
    Scrollable.ensureVisible(e, duration: Duration.zero);
    await tester.pumpAndSettle();
  }

  for (var i = 0; i < 60; i++) {
    if (laidOutElement() case final e?) {
      await reveal(e);
      return;
    }
    // The feed's two tabs both keep a Scrollable alive in the IndexedStack;
    // only the visible one can be hit-tested, and dragging an offstage one
    // is a no-op.
    final scrollable = find
        .byWidgetPredicate((w) => w is Scrollable && w.axis == Axis.vertical)
        .hitTestable();
    if (scrollable.evaluate().isEmpty) return;
    final state = tester.state<ScrollableState>(scrollable.first);
    final position = state.position;
    position.jumpTo(position.pixels + 120);
    await tester.pumpAndSettle();
  }
  if (laidOutElement() case final e?) await reveal(e);
}

/// Goes to one of the four places (ADR-0007) by its label.
Future<void> goTo(WidgetTester tester, Msg place, {bool french = false}) async {
  if (identical(place, WellnessCommon.you)) {
    // You has no place in the bar: it opens from Home's header, at the
    // top of Home.
    final you = find.byKey(const ValueKey('home-you'));
    if (you.evaluate().isEmpty) {
      await tester.scrollUntilVisible(you, -400, scrollable: find.byType(Scrollable).first);
    }
    await tester.ensureVisible(you);
    await tester.pumpAndSettle();
    await tester.tap(you);
    await tester.pumpAndSettle();
    return;
  }
  await tester.tap(find.text(french ? place.fr : place.en).last);
  await tester.pumpAndSettle();
  if (identical(place, S.placeStory)) {
    // Most tests exercise the reference cards as they were before the
    // scan reorganization: open that disclosure once, then come back to
    // the shelves at the top. If it is already open, leave it open.
    final toggle = find.byKey(const ValueKey('story-reference-toggle'));
    await scrollTo(tester, toggle);
    if (find.byKey(const ValueKey('story-reference-toggle-closed')).evaluate().isNotEmpty) {
      await tester.tap(toggle);
      await tester.pumpAndSettle();
    }
    final scrollable = find
        .byWidgetPredicate((w) => w is Scrollable && w.axis == Axis.vertical)
        .hitTestable();
    if (scrollable.evaluate().isNotEmpty) {
      tester.state<ScrollableState>(scrollable.first).position.jumpTo(0);
      await tester.pumpAndSettle();
    }
  }
}

/// Mira's conversation: Talk, then her row, pinned first.
Future<void> openMiraTab(WidgetTester tester, {bool french = false}) async {
  await goTo(tester, S.placeTalk, french: french);
  await tester.tap(find.byKey(const ValueKey('talk-mira')));
  await tester.pumpAndSettle();
}

/// One of the post card's overflow actions (ADR-0009: the row itself
/// is Held, Reply, Save and Mira; the rest live in the overflow).
Future<void> tapPostMenu(WidgetTester tester, String postId, String key) async {
  await tester.tap(find.byKey(ValueKey('overflow-$postId')));
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(ValueKey('$key-$postId')).hitTestable().last);
  await tester.pumpAndSettle();
}

/// What Mira knows: a shelf in Story.
Future<void> openMemories(WidgetTester tester) async {
  await goTo(tester, S.placeStory);
  await tester.tap(find.byKey(const ValueKey('shelf-memories')));
  await tester.pumpAndSettle();
}

/// The rooms directory: Circles, under the grove ("All rooms" scrolls
/// there).
Future<void> openRooms(WidgetTester tester) async {
  await goTo(tester, S.placeCircles);
  await scrollCircles(tester, find.byKey(const ValueKey('all-rooms')));
  await tester.tap(find.byKey(const ValueKey('all-rooms')));
  await tester.pumpAndSettle();
}

/// Circles' own list, never another place's kept in the stack.
Finder circlesList() =>
    find.descendant(of: find.byType(CommunityScreen), matching: find.byType(Scrollable)).first;

/// Scrolls Circles until [finder] is built and on screen.
Future<void> scrollCircles(WidgetTester tester, Finder finder) async {
  if (finder.hitTestable().evaluate().isEmpty) {
    await tester.scrollUntilVisible(finder, 200, scrollable: circlesList());
  }
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('an unreadable browser copy offers a confirmed fresh start', (tester) async {
    final boot = Future<Vault>.error(
      WebVaultOpenFailure(vaultName: 'wellness', cause: 'unreadable'),
    )..ignore();
    await tester.pumpWidget(
      WellnessApp(
        boot: boot,
        prefs: Prefs(themeMode: ThemeMode.light, language: 'en', write: (_, _) async {}),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text(FrameText.browserCopyNotOpened.en), findsOneWidget);
    expect(find.byKey(const ValueKey('start-fresh')), findsOneWidget);
  });

  testWidgets('an unreadable browser copy offers a confirmed fresh start in French', (
    tester,
  ) async {
    final boot = Future<Vault>.error(
      WebVaultOpenFailure(vaultName: 'wellness', cause: 'unreadable'),
    )..ignore();
    await tester.pumpWidget(
      WellnessApp(
        boot: boot,
        prefs: Prefs(themeMode: ThemeMode.light, language: 'fr', write: (_, _) async {}),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text(FrameText.browserCopyNotOpened.fr), findsOneWidget);
    expect(find.byKey(const ValueKey('start-fresh')), findsOneWidget);
  });

  testWidgets('an unreadable device copy offers a confirmed fresh start', (tester) async {
    var quarantines = 0;
    final boot = Future<Vault>.error(
      const Failure(kind: FailureKind.storeLocked, code: 'wrong_key'),
    )..ignore();
    await tester.pumpWidget(
      WellnessApp(
        boot: boot,
        prefs: Prefs(themeMode: ThemeMode.light, language: 'en', write: (_, _) async {}),
        quarantineDeviceCopy: () async => quarantines++,
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text(FrameText.deviceCopyNotOpened.en), findsOneWidget);
    expect(find.byKey(const ValueKey('start-fresh-device')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('start-fresh-device')));
    await tester.pumpAndSettle();
    expect(find.text(FrameText.startFreshDeviceBody.en), findsOneWidget);
    await tester.tap(find.text(FrameText.cancel.en));
    await tester.pumpAndSettle();
    expect(quarantines, 0);

    await tester.tap(find.byKey(const ValueKey('start-fresh-device')));
    await tester.pumpAndSettle();
    await tester.tap(find.text(FrameText.startFreshDevice.en).last);
    await tester.pumpAndSettle();
    expect(quarantines, 1);
  });

  testWidgets('confirmed native recovery restarts the Wellness boot', (tester) async {
    var boots = 0;
    var quarantines = 0;
    Future<Vault> boot() {
      boots += 1;
      if (boots == 1) {
        return Future<Vault>.error(const Failure(kind: FailureKind.storeLocked, code: 'wrong_key'))
          ..ignore();
      }
      return Future<Vault>.error(StateError('reboot reached'))..ignore();
    }

    await tester.pumpWidget(
      RestartHost(
        builder: () => WellnessApp(
          boot: boot(),
          prefs: Prefs(themeMode: ThemeMode.light, language: 'en', write: (_, _) async {}),
          quarantineDeviceCopy: () async => quarantines++,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('start-fresh-device')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('start-fresh-device')));
    await tester.pumpAndSettle();
    await tester.tap(find.text(FrameText.startFreshDevice.en).last);
    await tester.pumpAndSettle();
    expect((quarantines, boots), (1, 2));
    expect(find.byKey(const ValueKey('start-fresh-device')), findsNothing);
  });

  testWidgets('an unreadable device copy offers a fresh start in French', (tester) async {
    final boot = Future<Vault>.error(
      const Failure(kind: FailureKind.storeLocked, code: 'wrong_key'),
    )..ignore();
    await tester.pumpWidget(
      WellnessApp(
        boot: boot,
        prefs: Prefs(themeMode: ThemeMode.light, language: 'fr', write: (_, _) async {}),
        quarantineDeviceCopy: () async {},
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text(FrameText.deviceCopyNotOpened.fr), findsOneWidget);
    expect(find.byKey(const ValueKey('start-fresh-device')), findsOneWidget);
  });

  testWidgets('a key-store failure never offers a fresh start', (tester) async {
    final boot = Future<Vault>.error(
      const NativeKeyStoreFailure('read', 'secret_service_unavailable'),
    )..ignore();
    await tester.pumpWidget(
      WellnessApp(
        boot: boot,
        prefs: Prefs(themeMode: ThemeMode.light, language: 'en', write: (_, _) async {}),
        quarantineDeviceCopy: () async {},
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text(FrameText.keyStoreNotUsed.en), findsOneWidget);
    expect(find.byKey(const ValueKey('start-fresh-device')), findsNothing);
    expect(find.byKey(const ValueKey('start-fresh')), findsNothing);
  });

  testWidgets('a key-store failure never offers a fresh start in French', (tester) async {
    final boot = Future<Vault>.error(
      const NativeKeyStoreFailure('read', 'secret_service_unavailable'),
    )..ignore();
    await tester.pumpWidget(
      WellnessApp(
        boot: boot,
        prefs: Prefs(themeMode: ThemeMode.light, language: 'fr', write: (_, _) async {}),
        quarantineDeviceCopy: () async {},
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text(FrameText.keyStoreNotUsed.fr), findsOneWidget);
    expect(find.byKey(const ValueKey('start-fresh-device')), findsNothing);
    expect(find.byKey(const ValueKey('start-fresh')), findsNothing);
  });

  testWidgets('an unsupported browser setup never offers a fresh start', (tester) async {
    final boot = Future<Vault>.error(const WebVaultUnsupportedFailure())..ignore();
    await tester.pumpWidget(
      WellnessApp(
        boot: boot,
        prefs: Prefs(themeMode: ThemeMode.light, language: 'en', write: (_, _) async {}),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text(FrameText.browserCopyUnsupported.en), findsOneWidget);
    expect(find.byKey(const ValueKey('start-fresh')), findsNothing);
  });

  testWidgets('an unsupported browser setup never offers a fresh start in French', (tester) async {
    final boot = Future<Vault>.error(const WebVaultUnsupportedFailure())..ignore();
    await tester.pumpWidget(
      WellnessApp(
        boot: boot,
        prefs: Prefs(themeMode: ThemeMode.light, language: 'fr', write: (_, _) async {}),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text(FrameText.browserCopyUnsupported.fr), findsOneWidget);
    expect(find.byKey(const ValueKey('start-fresh')), findsNothing);
  });

  group('sign-in', () {
    testWidgets('back from the mail app with a stale keyboard height, the card still shows', (
      tester,
    ) async {
      // Seen in Chrome on Android (2026-11-25, in Careers, which shares this
      // layout): on return the browser still reported a keyboard almost the
      // screen's height, and the page under the bar collapsed to nothing.
      final core = FakeCore()..email = null;
      await pumpApp(tester, core: core);
      await tester.enterText(find.byType(TextField), 'm@example.ca');
      await tester.tap(find.byKey(const ValueKey('sign-in-adult-check')));
      await tester.pumpAndSettle();
      await tester.tap(find.text(WellnessCommon.sendCode.en));
      await tester.pumpAndSettle();
      tester.view.viewInsets = FakeViewPadding(bottom: tester.view.physicalSize.height - 40);
      await tester.pumpAndSettle();
      final field = find.byType(TextField);
      expect(field.hitTestable(), findsOneWidget);
      final box = tester.getRect(field);
      expect(box.height, greaterThan(0));
      expect(
        box.bottom,
        lessThanOrEqualTo(tester.view.physicalSize.height / tester.view.devicePixelRatio),
      );
    });

    testWidgets('a tab the browser reloaded comes back to the code, for a while', (tester) async {
      final kept = <String, String?>{};
      Future<void> write(String k, String? v) async => kept[k] = v;
      await pumpApp(
        tester,
        core: FakeCore()..email = null,
        prefs: Prefs(language: 'en', write: write),
      );
      await tester.enterText(find.byType(TextField), 'm@example.ca');
      await tester.tap(find.byKey(const ValueKey('sign-in-adult-check')));
      await tester.pumpAndSettle();
      await tester.tap(find.text(WellnessCommon.sendCode.en));
      await tester.pumpAndSettle();
      expect(kept[pendingCodeKey], endsWith('|m@example.ca'));

      // The browser dropped the tab and loaded the app again.
      await pumpApp(
        tester,
        core: FakeCore()..email = null,
        prefs: Prefs.fromStored(language: 'en', pendingCode: kept[pendingCodeKey], write: write),
      );
      expect(
        find.text('${WellnessCommon.codeSentTo.en} m@example.ca', findRichText: true),
        findsOneWidget,
      );
      await tester.enterText(find.byType(TextField), FakeCore.goodCode);
      await tester.tap(find.text(WellnessCommon.verify.en));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('feed-for-you')), findsOneWidget);
      expect(kept[pendingCodeKey], isNull);
    });

    testWidgets('a code sent long ago, or another email, starts over', (tester) async {
      final kept = <String, String?>{};
      Future<void> write(String k, String? v) async => kept[k] = v;
      final old = DateTime.now().subtract(pendingCodeLife + const Duration(minutes: 1));
      await pumpApp(
        tester,
        core: FakeCore()..email = null,
        prefs: Prefs.fromStored(
          language: 'en',
          pendingCode: '${old.millisecondsSinceEpoch}|m@example.ca',
          write: write,
        ),
      );
      expect(find.byKey(const ValueKey('sign-in-email')), findsOneWidget);

      await tester.enterText(find.byType(TextField), 'm@example.ca');
      await tester.tap(find.byKey(const ValueKey('sign-in-adult-check')));
      await tester.pumpAndSettle();
      await tester.tap(find.text(WellnessCommon.sendCode.en));
      await tester.pumpAndSettle();
      await tester.tap(find.text(WellnessCommon.differentEmail.en));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('sign-in-email')), findsOneWidget);
      expect(kept[pendingCodeKey], isNull);
    });

    testWidgets('invite-only, in the web’s words, with problems in clay', (tester) async {
      final core = FakeCore()..email = null;
      await pumpApp(tester, core: core);
      expect(find.text(WellnessCommon.signInTitle.en), findsOneWidget);
      // As the web portal's sign-in: the brand's controls above one card,
      // the field's words as its placeholder; the standing disclaimer is
      // the site's footer's and the hard-day card's, not this card's.
      expect(find.text(WellnessCommon.emailPlaceholder.en), findsOneWidget);
      expect(find.text(WellnessCommon.langSwitch.en), findsOneWidget);
      expect(find.text(WellnessCommon.disclaimer.en), findsNothing);

      await tester.tap(find.byKey(const ValueKey('sign-in-adult-check')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'not an email');
      await tester.tap(find.text(WellnessCommon.sendCode.en));
      await tester.pumpAndSettle();
      final problem = tester.widget<Text>(find.text(WellnessCommon.invalidEmail.en));
      expect(problem.style!.color, WellnessTokens.light.clay);

      await tester.enterText(find.byType(TextField), 'stranger@example.ca');
      await tester.tap(find.text(WellnessCommon.sendCode.en));
      await tester.pumpAndSettle();
      expect(find.text(WellnessCommon.inviteBody.en), findsOneWidget);

      await tester.enterText(find.byType(TextField), 'm@example.ca');
      await tester.tap(find.text(WellnessCommon.sendCode.en));
      await tester.pumpAndSettle();
      expect(
        find.text('${WellnessCommon.codeSentTo.en} m@example.ca', findRichText: true),
        findsOneWidget,
      );

      await tester.enterText(find.byType(TextField), '000000');
      await tester.tap(find.text(WellnessCommon.verify.en));
      await tester.pumpAndSettle();
      expect(find.text(WellnessCommon.codeFailed.en), findsOneWidget);

      await tester.enterText(find.byType(TextField), FakeCore.goodCode);
      await tester.tap(find.text(WellnessCommon.verify.en));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('feed-for-you')), findsOneWidget);
      expect(core.syncs, greaterThan(0));
    });
  });

  group('sign-in, drawn as the web portal drew it', () {
    const matrix = [
      (phone, 'en', false),
      (phone, 'en', true),
      (phone, 'fr', false),
      (phone, 'fr', true),
      (laptop, 'en', false),
      (laptop, 'en', true),
      (laptop, 'fr', false),
      (laptop, 'fr', true),
    ];
    for (final (size, lang, dark) in matrix) {
      final tag = '${size == phone ? 'phone' : 'laptop'}/$lang/${dark ? 'dark' : 'light'}';
      testWidgets('one card under the bar, in the words of $lang ($tag)', (tester) async {
        await pumpApp(
          tester,
          core: FakeCore()..email = null,
          size: size,
          language: lang,
          theme: dark ? ThemeMode.dark : ThemeMode.light,
        );
        String w(Msg m) => lang == 'fr' ? m.fr : m.en;
        expect(find.text(w(WellnessCommon.signInTitle)), findsOneWidget);
        expect(find.text(w(WellnessCommon.signInIntro)), findsOneWidget);
        expect(find.text(w(WellnessCommon.emailPlaceholder)), findsOneWidget);
        expect(find.text(w(WellnessCommon.sendCode)), findsOneWidget);
        expect(find.text(w(WellnessCommon.langSwitch)), findsOneWidget);
        // The brand's name beside the mark only where there is room.
        expect(find.text(w(WellnessCommon.appName)), size == phone ? findsNothing : findsOneWidget);
        // The card sits clear of the screen's edges.
        final card = tester.getRect(find.text(w(WellnessCommon.signInTitle)));
        expect(card.left, greaterThanOrEqualTo(WellnessSpace.lg));
        expect(card.right, lessThanOrEqualTo(size.width - WellnessSpace.lg));
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('the bar switches the theme and the language', (tester) async {
      final (_, prefs) = await pumpApp(tester, core: FakeCore()..email = null);
      await tester.tap(find.bySemanticsLabel(WellnessCommon.themeToggle.en));
      await tester.pumpAndSettle();
      expect(prefs.themeMode, ThemeMode.dark);
      await tester.tap(find.text(WellnessCommon.langSwitch.en));
      await tester.pumpAndSettle();
      expect(prefs.language, 'fr');
      expect(find.text(WellnessCommon.signInTitle.fr), findsOneWidget);
    });
  });

  group('today', () {
    testWidgets('meets the member where the day is, and asks for nothing', (tester) async {
      await pumpApp(tester);
      expect(find.byKey(const ValueKey('feed-for-you')), findsOneWidget);
      expect(find.byKey(const ValueKey('feed-for-you')), findsOneWidget);
      // A draft and a review question wait: said softly, never as a score.
      await scrollTo(tester, find.text('2 waiting for you'));
      expect(find.text('2 waiting for you'), findsOneWidget);
      await scrollTo(tester, find.text(WellnessCommon.disclaimer.en));
      expect(find.text(WellnessCommon.disclaimer.en), findsOneWidget);
    });

    testWidgets('in French, at night, in the dark theme', (tester) async {
      await pumpApp(
        tester,
        language: 'fr',
        theme: ThemeMode.dark,
        now: () => DateTime(2026, 11, 10, 23),
      );
      final context = tester.element(find.byKey(const ValueKey('feed-for-you')));
      expect(Theme.of(context).brightness, Brightness.dark);
      expect(WellnessTokens.of(context), WellnessTokens.dark);
      expect(find.text(S.placeHome.fr), findsOneWidget);
      await scrollTo(tester, find.text(WellnessCommon.disclaimer.fr));
      expect(find.text(WellnessCommon.disclaimer.fr), findsOneWidget);
    });

    testWidgets('a failed sync is a chip, and clears on the next good one', (tester) async {
      final core = FakeCore()..syncFailure = const Failure(kind: FailureKind.offline, code: '');
      final (vault, _) = await pumpApp(tester, core: core);
      await vault.sync();
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('sync-chip')), findsOneWidget);
      expect(find.text(S.errOffline.en), findsOneWidget);
      core.syncFailure = null;
      await vault.sync();
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('sync-chip')), findsNothing);
    });

    testWidgets('the preview says so and never syncs', (tester) async {
      final core = FakeCore()..email = null;
      await pumpApp(tester, core: core, preview: true);
      expect(find.text(S.preview.en), findsOneWidget);
      expect(core.syncs, 0);
      await tester.tap(find.byKey(const ValueKey('home-you')));
      await tester.pumpAndSettle();
      expect(find.text(WellnessCommon.signOut.en), findsNothing);
    });
  });

  group('the check-in', () {
    Future<void> tap(WidgetTester tester, Finder f) async {
      await tester.ensureVisible(f);
      await tester.pumpAndSettle();
      await tester.tap(f);
      await tester.pumpAndSettle();
    }

    Finder saveButton(String label) => find.widgetWithText(FilledButton, label);

    testWidgets('words, not numbers; Save waits for something said', (tester) async {
      final core = FakeCore();
      final (vault, _) = await pumpApp(tester, core: core);
      expect(find.text(S.checkinTitle.en), findsOneWidget);
      for (final w in [...WellnessToday.moodWords, ...WellnessToday.energyWords]) {
        expect(find.text(w.en), findsOneWidget);
      }
      expect(find.text('3'), findsNothing);
      // The web's daily prompt for 10 November 2026.
      final prompt = dailyIndex(7, morning());
      expect(find.text(WellnessToday.prompts[prompt].en), findsOneWidget);
      expect(find.text(WellnessToday.miraHint.en), findsOneWidget);
      expect(tester.widget<FilledButton>(saveButton(WellnessToday.save.en)).onPressed, isNull);

      // Picking a word, then picking it again, clears it.
      await tap(tester, find.text('Steady'));
      expect(tester.widget<FilledButton>(saveButton(WellnessToday.save.en)).onPressed, isNotNull);
      await tap(tester, find.text('Steady'));
      expect(tester.widget<FilledButton>(saveButton(WellnessToday.save.en)).onPressed, isNull);

      // Another question moves to the next prompt.
      await tap(tester, find.byTooltip(WellnessToday.anotherQuestion.en));
      expect(find.text(WellnessToday.prompts[(prompt + 1) % 7].en), findsOneWidget);
      expect(vault.today, isNull);
    });

    testWidgets('a heavy day is thanked gently, and the day can be updated', (tester) async {
      final core = FakeCore();
      final (vault, _) = await pumpApp(tester, core: core);
      final syncs = core.syncs;
      await tap(tester, find.text('Struggling'));
      await tap(tester, find.text('Tired'));
      await tester.enterText(find.byKey(const ValueKey('checkin-note')), '  A long night.  ');
      await tap(tester, saveButton(WellnessToday.save.en));

      expect(find.text(WellnessToday.savedAckHeavy.en), findsOneWidget);
      final saved = core.checkins['2026-11-10']!;
      expect((saved.mood, saved.energy, saved.note), (1, 2, 'A long night.'));
      expect(vault.today?.mood, 1);
      expect(core.syncs, greaterThan(syncs));

      // Saved once, the button updates the day; an edit takes the thanks away.
      expect(saveButton(WellnessToday.update.en), findsOneWidget);
      await tap(tester, find.text('Bright'));
      expect(find.byKey(const ValueKey('checkin-ack')), findsNothing);
      await tap(tester, saveButton(WellnessToday.update.en));
      expect(find.text(WellnessToday.savedAckBright.en), findsOneWidget);
      expect(core.checkins['2026-11-10']!.mood, 5);
    });

    testWidgets('today’s check-in comes back filled in, in French and dark', (tester) async {
      final core = FakeCore();
      core.checkins['2026-11-10'] = const Checkin(
        day: '2026-11-10',
        mood: 3,
        energy: 4,
        miraReads: true,
        note: 'Une marche ce matin.',
        pendingSync: false,
      );
      await pumpApp(tester, core: core, language: 'fr', theme: ThemeMode.dark);
      await tap(tester, find.byKey(const ValueKey('checkin-done')));
      expect(find.text(S.checkinTitle.fr), findsOneWidget);
      expect(find.text('Une marche ce matin.'), findsOneWidget);
      expect(saveButton(WellnessToday.update.fr), findsOneWidget);
      final chosen = tester.widget<ChoiceChip>(find.widgetWithText(ChoiceChip, 'Stable'));
      expect(chosen.selected, isTrue);
      await tap(tester, saveButton(WellnessToday.update.fr));
      expect(find.text(WellnessToday.savedAck.fr), findsOneWidget);
    });

    testWidgets('a failed save says so and keeps the words', (tester) async {
      final core = FakeCore()
        ..saveFailure = const Failure(kind: FailureKind.store, code: 'disk_full');
      await pumpApp(tester, core: core, size: laptop);
      await tester.enterText(find.byKey(const ValueKey('checkin-note')), 'Still here.');
      await tester.pumpAndSettle();
      await tap(tester, saveButton(WellnessToday.save.en));
      expect(find.text(WellnessToday.saveFailed.en), findsOneWidget);
      expect(find.text('Still here.'), findsOneWidget);
      expect(core.checkins, isEmpty);
    });

    testWidgets('a conflicted check-in is visible without erasing the local version', (
      tester,
    ) async {
      final core = FakeCore()
        ..checkins['2026-11-10'] = const Checkin(
          day: '2026-11-10',
          mood: 2,
          miraReads: true,
          note: 'The words here.',
          pendingSync: true,
          refused: 'sync_conflict',
        );
      final (vault, _) = await pumpApp(tester, core: core, size: laptop);
      expect(vault.today?.refused, 'sync_conflict');
      expect(find.byKey(const ValueKey('checkin-content-sync')), findsOneWidget);
      expect(find.text(WellnessToday.checkinSyncConflict.en), findsOneWidget);
      expect(find.text(WellnessToday.saveFailed.en), findsNothing);
      expect(vault.today?.note, 'The words here.');
      await tap(tester, find.byKey(const ValueKey('checkin-done')));
      expect(find.byKey(const ValueKey('checkin-content-sync')), findsOneWidget);
      expect(
        tester.widget<TextField>(find.byKey(const ValueKey('checkin-note'))).controller!.text,
        'The words here.',
      );
    });

    testWidgets('a conflicted day mode is visible in French without erasing the local choice', (
      tester,
    ) async {
      final core = FakeCore()
        ..guideLines.add(FakeCore.line('g1', 's4', 'move', 'Un pas dehors.', mode: 'full'))
        ..checkins['2026-11-10'] = const Checkin(
          day: '2026-11-10',
          mood: 3,
          miraReads: true,
          dayMode: 'full',
          pendingSync: true,
          modeRefused: 'sync_conflict',
        );
      final (vault, _) = await pumpApp(tester, core: core, size: laptop, language: 'fr');
      expect(vault.today?.modeRefused, 'sync_conflict');
      expect(find.byKey(const ValueKey('checkin-mode-sync')), findsOneWidget);
      expect(find.text(WellnessToday.dayModeSyncConflict.fr), findsOneWidget);
      expect(find.text(WellnessToday.saveFailed.fr), findsNothing);
      expect(vault.today?.dayMode, 'full');
      await tap(tester, find.byKey(const ValueKey('checkin-done')));
      expect(find.byKey(const ValueKey('checkin-mode-sync')), findsOneWidget);
      final chosen = tester.widget<ChoiceChip>(
        find.widgetWithText(ChoiceChip, WellnessGuide.modes['full']!.fr),
      );
      expect(chosen.selected, isTrue);
    });
  });

  group('Mira', () {
    Future<void> openMira(WidgetTester tester, {bool french = false}) async {
      await openMiraTab(tester, french: french);
    }

    Finder composer() => find.byKey(const ValueKey('mira-composer'));

    String draft(WidgetTester tester) => tester.widget<TextField>(composer()).controller!.text;

    testWidgets('an empty conversation offers starters; the 9-8-8 notice is always there', (
      tester,
    ) async {
      await pumpApp(tester);
      await openMira(tester);
      expect(find.text(WellnessMira.presence.en), findsOneWidget);
      expect(find.text(WellnessMira.empty.en), findsOneWidget);
      expect(find.text(WellnessCommon.miraDisclaimer.en, findRichText: true), findsOneWidget);
      // A starter fills the composer; it never sends by itself.
      await tester.tap(find.text(WellnessMira.seedLog.en));
      await tester.pumpAndSettle();
      expect(draft(tester), WellnessMira.seedLog.en);
    });

    testWidgets('a reply streams in, and a memory she proposes waits for the member', (
      tester,
    ) async {
      final core = FakeCore();
      await pumpApp(tester, core: core);
      await openMira(tester);
      await tester.enterText(composer(), 'Rough morning.');
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip(WellnessMira.send.en));
      await tester.pumpAndSettle();
      expect(find.text('Rough morning.'), findsOneWidget);
      expect(find.text('Noted. Walks help you.'), findsOneWidget);
      expect(find.text(WellnessMemoryText.proposeRemember.en), findsOneWidget);
      expect(core.keptMira, isEmpty);

      await tester.tap(find.text(WellnessMemoryText.yesThisDevice.en));
      await tester.pumpAndSettle();
      expect(core.keptMira, {'r0': true});
      expect(find.text(WellnessMemoryText.keptOnDevice.en), findsOneWidget);
      expect(find.text(WellnessMemoryText.yes.en), findsNothing);
    });

    testWidgets('a failed reply says so in her words and gives the words back', (tester) async {
      final core = FakeCore()
        ..miraFailure = const Failure(kind: FailureKind.rejected, code: 'rate_limited');
      await pumpApp(tester, core: core, language: 'fr', theme: ThemeMode.dark);
      await openMira(tester, french: true);
      await tester.enterText(composer(), 'Bonjour');
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip(WellnessMira.send.fr));
      await tester.pumpAndSettle();
      expect(find.text(WellnessMira.errorRateLimited.fr), findsOneWidget);
      expect(draft(tester), 'Bonjour');
      expect(core.miraLog, isEmpty);
    });

    testWidgets('Tell Mira instead opens her with the day starting line', (tester) async {
      await pumpApp(tester);
      final tell = find.text(WellnessMira.tellInstead.en);
      await tester.ensureVisible(tell);
      await tester.pumpAndSettle();
      await tester.tap(tell);
      await tester.pumpAndSettle();
      expect(find.text(WellnessMira.presence.en), findsOneWidget);
      expect(draft(tester), WellnessMira.tellSeed.en);
    });

    testWidgets('her conversations: a new one keeps the old, and one can be deleted', (
      tester,
    ) async {
      final core = FakeCore()
        ..miraThreadList.add(
          const MiraThreadSummary(
            id: 't0',
            title: 'Sleep',
            preview: 'We talked about evenings',
            previewRole: 'mira',
            hasPhoto: false,
            lastAt: '2026-11-01T09:00:00Z',
          ),
        );
      await pumpApp(tester, core: core);
      await openMira(tester);
      await openMiraMenu(tester);
      await tester.tap(find.byKey(const ValueKey('mira-threads')));
      await tester.pumpAndSettle();
      expect(find.text('Sleep'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('mira-delete-t0')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('mira-delete-confirm-t0')));
      await tester.pumpAndSettle();
      expect(core.deletedThreads, ['t0']);
      expect(find.text(WellnessMira.noThreads.en), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('mira-new-thread')));
      await tester.pumpAndSettle();
      expect(core.newThreads, 1);
      expect(find.text(WellnessMira.empty.en), findsOneWidget);
    });

    testWidgets('a conversation can be renamed; a photo goes with a message', (tester) async {
      final core = FakeCore()
        ..miraThreadList.add(
          const MiraThreadSummary(
            id: 't0',
            title: 'Sleep',
            hasPhoto: false,
            lastAt: '2026-11-01T09:00:00Z',
          ),
        );
      final (vault, _) = await pumpApp(tester, core: core);
      await openMira(tester);
      await openMiraMenu(tester);
      await tester.tap(find.byKey(const ValueKey('mira-threads')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('mira-rename-t0')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const ValueKey('mira-rename-field')), 'Evenings');
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('mira-rename-save')));
      await tester.pumpAndSettle();
      expect(core.renamed, {'t0': 'Evenings'});
      await tester.tapAt(const Offset(10, 10));
      await tester.pumpAndSettle();
      // A 1x1 PNG.
      vault.mira.addPhoto(
        base64Decode(
          'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChwGA60e6kgAAAABJRU5ErkJggg==',
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('mira-photo-0')), findsOneWidget);
      await tester.tap(find.byTooltip(WellnessMira.send.en));
      await tester.pumpAndSettle();
      expect(core.miraPhotoCounts, [1]);
      expect(find.text(WellnessMira.photoOne.en), findsOneWidget);
    });

    testWidgets('only her latest reply asks for a thumb; an earlier one keeps its rating', (
      tester,
    ) async {
      final core = FakeCore();
      // A tall window, so the whole conversation is built at once.
      await pumpApp(tester, core: core, size: laptop);
      await openMira(tester);
      Future<void> say(String words) async {
        await tester.enterText(composer(), words);
        await tester.pumpAndSettle();
        await tester.tap(find.byTooltip(WellnessMira.send.en));
        await tester.pumpAndSettle();
      }

      await say('Rough morning.');
      await tester.tap(find.byKey(const ValueKey('mira-helpful-r0')));
      await tester.pumpAndSettle();
      await say('Better now.');
      // The new reply asks; the rated one keeps its thumbs; none are added
      // to replies left unrated.
      expect(find.byKey(const ValueKey('mira-helpful-r2')), findsOneWidget);
      expect(find.byKey(const ValueKey('mira-helpful-r0')), findsOneWidget);
      // Edit and resend is a quiet aside, in the muted text.
      final edit = tester.widget<TextButton>(
        find.ancestor(
          of: find.text(WellnessMira.edit.en),
          matching: find.byWidgetPredicate((w) => w is TextButton),
        ),
      );
      expect(edit.style!.foregroundColor!.resolve({}), WellnessTokens.light.text3);
    });

    for (final phone in [true, false]) {
      testWidgets('9-8-8 under the conversation is a link to the line (phone line: $phone)', (
        tester,
      ) async {
        final launcher = _RecordingLauncher()..supportsLaunch = phone;
        UrlLauncherPlatform.instance = launcher;
        addTearDown(() => UrlLauncherPlatform.instance = MethodChannelUrlLauncher());
        await pumpApp(tester);
        await openMira(tester);
        await tester.ensureVisible(find.byKey(const ValueKey('mira-disclaimer')));
        await tester.pumpAndSettle();
        await tester.tapOnText(find.textRange.ofSubstring('9‑8‑8'));
        await tester.pumpAndSettle();
        if (phone) {
          await tester.tap(find.byKey(const ValueKey('sheet-call-988')));
          await tester.pumpAndSettle();
          expect(launcher.urls, ['tel:988']);
        } else {
          // A tablet or laptop: how else to reach the line.
          expect(find.byKey(const ValueKey('sheet-nophone-988')), findsOneWidget);
          expect(launcher.urls, isEmpty);
        }
      });
    }

    testWidgets('her header: name and presence line on a phone, the rest under More', (
      tester,
    ) async {
      await pumpApp(tester);
      await openMira(tester);
      expect(find.text(WellnessMira.presence.en), findsOneWidget);
      expect(find.byKey(const ValueKey('mira-threads')), findsNothing);
      await openMiraMenu(tester);
      expect(find.byKey(const ValueKey('mira-threads')), findsOneWidget);
    });

    testWidgets('her header on a laptop: each action its own button', (tester) async {
      await pumpApp(tester, size: laptop);
      await openMira(tester);
      expect(find.byKey(const ValueKey('mira-more')), findsNothing);
      expect(find.byKey(const ValueKey('mira-threads')), findsOneWidget);
    });

    testWidgets('her reply takes a thumb; the newest message can be edited and resent', (
      tester,
    ) async {
      final core = FakeCore();
      await pumpApp(tester, core: core);
      await openMira(tester);
      await tester.enterText(composer(), 'Rough morning.');
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip(WellnessMira.send.en));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('mira-helpful-r0')));
      await tester.pumpAndSettle();
      expect(core.miraVotes, {'r0': 'helpful'});
      await tester.tap(find.byKey(const ValueKey('mira-edit-m0')));
      await tester.pumpAndSettle();
      expect(draft(tester), 'Rough morning.');
      expect(core.miraLog, isEmpty);
      expect(find.text('Noted. Walks help you.'), findsNothing);
    });

    testWidgets('a turn that ends with no reply gives the words back and says so', (tester) async {
      final core = FakeCore()..miraEndsQuietly = true;
      await pumpApp(tester, core: core);
      await openMira(tester);
      await tester.enterText(composer(), 'Are you there?');
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip(WellnessMira.send.en));
      await tester.pumpAndSettle();
      expect(draft(tester), 'Are you there?');
      expect(find.text(WellnessMira.error.en), findsOneWidget);
    });

    testWidgets('the preview has no Mira to reach', (tester) async {
      await pumpApp(tester, core: FakeCore()..email = null, preview: true);
      await openMira(tester);
      expect(find.text(WellnessMira.error.en), findsOneWidget);
      expect(find.text(WellnessMira.tellInstead.en), findsNothing);
    });
  });

  group('a crisis turn (ADR-0005)', () {
    Future<void> openMira(WidgetTester tester, {bool french = false}) async {
      await openMiraTab(tester, french: french);
    }

    Finder composer() => find.byKey(const ValueKey('mira-composer'));

    Future<void> type(WidgetTester tester, String words, {bool french = false}) async {
      await tester.enterText(composer(), words);
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip(french ? WellnessMira.send.fr : WellnessMira.send.en));
      await tester.pumpAndSettle();
    }

    testWidgets('offline, the line and the card show at once and the words stay, then go', (
      tester,
    ) async {
      final core = FakeCore()..miraFailure = const Failure(kind: FailureKind.offline, code: '');
      final (vault, _) = await pumpApp(tester, core: core);
      await openMira(tester);
      await type(tester, 'I want to kill myself');

      // The fixed route line and the 9-8-8 card, never the generic
      // failure; the member's words stay in the thread as unsent.
      expect(find.byKey(const ValueKey('crisis-card')), findsOneWidget);
      expect(find.text(WellnessMira.crisisRouteSelf.en), findsOneWidget);
      expect(find.byKey(const ValueKey('call-988')), findsOneWidget);
      expect(find.byKey(const ValueKey('text-988')), findsOneWidget);
      expect(find.byKey(const ValueKey('mira-unsent')), findsOneWidget);
      expect(find.byKey(const ValueKey('mira-error')), findsNothing);
      expect(find.text('I want to kill myself'), findsOneWidget);
      expect(core.miraLog, isEmpty);

      // When the network returns the message goes by itself and her
      // reply follows; the card stays until the member lets it go.
      core.miraFailure = null;
      await vault.mira.load();
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('mira-unsent')), findsNothing);
      expect(find.byKey(const ValueKey('crisis-card')), findsOneWidget);

      await scrollTo(tester, find.byKey(const ValueKey('crisis-dismiss')));
      await tester.tap(find.byKey(const ValueKey('crisis-dismiss')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('crisis-card')), findsNothing);

      // The card keeps the newest turn off the fold at phone size.
      await scrollTo(tester, find.text('Noted. Walks help you.'));
      expect(find.text('Noted. Walks help you.'), findsOneWidget);
      expect(core.miraLog.map((m) => m.content), contains('I want to kill myself'));
    });

    testWidgets('online, the card shows at once and her reply still follows', (tester) async {
      final core = FakeCore();
      await pumpApp(tester, core: core, size: laptop, theme: ThemeMode.dark);
      await openMira(tester);
      await type(tester, 'I keep thinking about suicide');
      expect(find.byKey(const ValueKey('crisis-card')), findsOneWidget);
      expect(find.text(WellnessMira.crisisRouteSelf.en), findsOneWidget);
      // Her reply is in the conversation; her row in the inbox beside
      // it shows the same line as its preview (S4).
      expect(
        find.descendant(
          of: find.bySemanticsLabel(WellnessMira.logLabel.en),
          matching: find.text('Noted. Walks help you.'),
        ),
        findsOneWidget,
      );
    });

    testWidgets('a seed quoting crisis words meets the same check: card, no model call', (
      tester,
    ) async {
      final core = FakeCore()
        ..offline = true
        ..dayCards = const [
          DayCard(day: '2026-11-09', mood: 1, note: 'I want to kill myself', kept: [], entries: []),
        ];
      final (vault, _) = await pumpApp(tester, core: core);
      await goTo(tester, S.placeStory);
      await scrollTo(tester, find.byKey(const ValueKey('discuss-2026-11-09')));
      await tester.tap(find.byKey(const ValueKey('discuss-2026-11-09')));
      await tester.pumpAndSettle();
      // Quoted above the composer, removable before sending — and
      // nothing has left the device yet: no card, no model call.
      expect(vault.mira.draft.text, contains('I want to kill myself'));
      expect(find.byKey(const ValueKey('crisis-card')), findsNothing);
      expect(core.miraSendCalls, 0);
      expect(core.miraLog, isEmpty);
      // Sending runs the same on-device check as any composer text:
      // the fixed 9-8-8 card first, the words held unsent, still
      // nothing sent and no model call made.
      await tester.tap(find.byTooltip(WellnessMira.send.en));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('crisis-card')), findsOneWidget);
      expect(find.text(WellnessMira.crisisRouteSelf.en), findsOneWidget);
      expect(find.byKey(const ValueKey('mira-unsent')), findsOneWidget);
      expect(core.miraSendCalls, 0);
      expect(core.miraLog, isEmpty);
    });

    testWidgets('the card is in her language, and an others-only signal picks the 911 line', (
      tester,
    ) async {
      final core = FakeCore();
      await pumpApp(tester, core: core, language: 'fr');
      await openMira(tester, french: true);
      await type(tester, 'je veux mourir', french: true);
      expect(find.text(WellnessMira.crisisRouteSelf.fr), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('crisis-dismiss')));
      await tester.pumpAndSettle();
      await type(tester, 'je vais tuer quelqu’un', french: true);
      expect(find.text(WellnessMira.crisisRouteOthers.fr), findsOneWidget);
      expect(find.text(WellnessMira.crisisRouteSelf.fr), findsNothing);
    });

    testWidgets('a benign message leaves the card away, and a crisis in the window still marks', (
      tester,
    ) async {
      final core = FakeCore();
      final (vault, _) = await pumpApp(tester, core: core);
      await openMira(tester);
      await type(tester, 'The walk helped.');
      expect(find.byKey(const ValueKey('crisis-card')), findsNothing);
      expect(find.text('Noted. Walks help you.'), findsOneWidget);

      await type(tester, 'I want to end my life');
      expect(find.byKey(const ValueKey('crisis-card')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('crisis-dismiss')));
      await tester.pumpAndSettle();

      // The window is the core's data: while the words sit in the
      // thread's last messages the turn still marks, so the card shows
      // on a calm send too — then, past the window, it stops.
      await type(tester, 'A calmer morning after.');
      expect(find.byKey(const ValueKey('crisis-card')), findsOneWidget);
      vault.mira.dismissCrisis();
      await tester.pumpAndSettle();
      await type(tester, 'Another quiet note.');
      expect(find.byKey(const ValueKey('crisis-card')), findsOneWidget);
      vault.mira.dismissCrisis();
      await tester.pumpAndSettle();
      await type(tester, 'And a sixth.');
      expect(find.byKey(const ValueKey('crisis-card')), findsNothing);
    });

    testWidgets('with no phone line the card says 911 and how else to reach 9-8-8', (tester) async {
      final launcher = _RecordingLauncher()..supportsLaunch = false;
      UrlLauncherPlatform.instance = launcher;
      addTearDown(() => UrlLauncherPlatform.instance = MethodChannelUrlLauncher());
      final core = FakeCore();
      await pumpApp(tester, core: core);
      await openMira(tester);
      await type(tester, 'I want to kill myself');
      expect(find.byKey(const ValueKey('crisis-card')), findsOneWidget);
      expect(find.byKey(const ValueKey('crisis-nophone')), findsOneWidget);
      expect(find.text(WellnessMira.crisisNoPhone.en), findsOneWidget);
      expect(find.byKey(const ValueKey('call-988')), findsNothing);
    });

    testWidgets('the dial button dials 9-8-8', (tester) async {
      final launcher = _RecordingLauncher();
      UrlLauncherPlatform.instance = launcher;
      addTearDown(() => UrlLauncherPlatform.instance = MethodChannelUrlLauncher());
      final core = FakeCore();
      await pumpApp(tester, core: core);
      await openMira(tester);
      await type(tester, 'I want to kill myself');
      await tester.tap(find.byKey(const ValueKey('call-988')));
      expect(launcher.urls, ['tel:988']);
    });
  });

  group('a held crisis turn (ADR-0005, decision 3)', () {
    Future<void> openMira(WidgetTester tester, {bool french = false}) async {
      await openMiraTab(tester, french: french);
    }

    /// The vault's copy of a held turn, [age] old.
    MiraUnsent hold({required Duration age, String text = 'I want to kill myself'}) => MiraUnsent(
      threadId: 't1',
      text: text,
      lang: 'en',
      photos: const [],
      selfHarm: true,
      others: false,
      heldAt: DateTime.now().toUtc().subtract(age).toIso8601String(),
      stale: false,
    );

    // Every scenario at phone and laptop, English and French, light and
    // dark.
    const matrix = [
      (phone, 'en', false),
      (phone, 'en', true),
      (phone, 'fr', false),
      (phone, 'fr', true),
      (laptop, 'en', false),
      (laptop, 'en', true),
      (laptop, 'fr', false),
      (laptop, 'fr', true),
    ];
    String tag(Size size, String lang, bool dark) =>
        '${size == phone ? 'phone' : 'laptop'}/$lang/${dark ? 'dark' : 'light'}';

    for (final (size, lang, dark) in matrix) {
      testWidgets(
        'a restarted app shows the bubble and the card offline (${tag(size, lang, dark)})',
        (tester) async {
          // The same vault a new app reads: the hold outlived the close.
          final core = FakeCore()
            ..offline = true
            ..heldUnsent['t1'] = hold(age: const Duration(hours: 1));
          await pumpApp(
            tester,
            core: core,
            size: size,
            language: lang,
            theme: dark ? ThemeMode.dark : ThemeMode.light,
          );
          await openMira(tester, french: lang == 'fr');
          // No network call answered, yet the words, the unsent note, the
          // route line and the card are all back.
          expect(find.byKey(const ValueKey('mira-unsent')), findsOneWidget);
          expect(find.text('I want to kill myself'), findsOneWidget);
          expect(find.byKey(const ValueKey('crisis-card')), findsOneWidget);
          expect(
            find.text(
              lang == 'fr' ? WellnessMira.crisisRouteSelf.fr : WellnessMira.crisisRouteSelf.en,
            ),
            findsOneWidget,
          );
          expect(core.miraSendCalls, 0);
        },
      );
    }

    for (final (size, lang, dark) in matrix) {
      testWidgets('the network returning sends it once (${tag(size, lang, dark)})', (tester) async {
        final core = FakeCore()
          ..offline = true
          ..heldUnsent['t1'] = hold(age: const Duration(hours: 1));
        final (vault, _) = await pumpApp(
          tester,
          core: core,
          size: size,
          language: lang,
          theme: dark ? ThemeMode.dark : ThemeMode.light,
        );
        await openMira(tester, french: lang == 'fr');
        expect(find.byKey(const ValueKey('mira-unsent')), findsOneWidget);

        core.offline = false;
        await vault.mira.load();
        await tester.pumpAndSettle();
        expect(core.miraSendCalls, 1);
        expect(core.heldUnsent, isEmpty);
        expect(find.byKey(const ValueKey('mira-unsent')), findsNothing);
        expect(find.byKey(const ValueKey('crisis-card')), findsOneWidget);
        expect(core.miraLog.map((m) => m.content), contains('I want to kill myself'));
      });
    }

    for (final (size, lang, dark) in matrix) {
      testWidgets('a lost response does not send twice (${tag(size, lang, dark)})', (tester) async {
        // The send landed but the response never arrived: the newest
        // member message is the held text, newer than the hold.
        final core = FakeCore()
          ..heldUnsent['t1'] = hold(age: const Duration(hours: 1))
          ..miraLog.add(
            MiraMessage(
              imageCount: 0,
              id: 'm0',
              role: 'member',
              content: 'I want to kill myself',
              createdAt: DateTime.now().toUtc().toIso8601String(),
              proposals: const [],
              sources: const [],
            ),
          );
        final (vault, _) = await pumpApp(
          tester,
          core: core,
          size: size,
          language: lang,
          theme: dark ? ThemeMode.dark : ThemeMode.light,
        );
        await openMira(tester, french: lang == 'fr');
        await vault.mira.load();
        await tester.pumpAndSettle();
        // Cleared instead of sent: the member's words land exactly once.
        expect(core.miraSendCalls, 0);
        expect(core.heldUnsent, isEmpty);
        expect(find.byKey(const ValueKey('mira-unsent')), findsNothing);
        expect(find.byKey(const ValueKey('mira-edit-m0')), findsOneWidget);
      });
    }

    for (final (i, (size, lang, dark)) in matrix.indexed) {
      testWidgets('a day old it waits on Send now or Remove (${tag(size, lang, dark)})', (
        tester,
      ) async {
        final core = FakeCore()..heldUnsent['t1'] = hold(age: const Duration(hours: 25));
        await pumpApp(
          tester,
          core: core,
          size: size,
          language: lang,
          theme: dark ? ThemeMode.dark : ThemeMode.light,
        );
        await openMira(tester, french: lang == 'fr');
        // Past the core's age limit nothing goes by itself; both
        // choices are offered, and the line and card stay either way.
        expect(core.miraSendCalls, 0);
        expect(find.byKey(const ValueKey('mira-unsent')), findsOneWidget);
        expect(find.byKey(const ValueKey('unsent-send-now')), findsOneWidget);
        expect(find.byKey(const ValueKey('unsent-remove')), findsOneWidget);
        expect(
          find.text(lang == 'fr' ? WellnessMira.unsentSendNow.fr : WellnessMira.unsentSendNow.en),
          findsOneWidget,
        );
        expect(
          find.text(lang == 'fr' ? WellnessMira.unsentRemove.fr : WellnessMira.unsentRemove.en),
          findsOneWidget,
        );
        if (i.isEven) {
          await tester.tap(find.byKey(const ValueKey('unsent-send-now')));
          await tester.pumpAndSettle();
          expect(core.miraSendCalls, 1);
        } else {
          await tester.tap(find.byKey(const ValueKey('unsent-remove')));
          await tester.pumpAndSettle();
          expect(core.miraSendCalls, 0);
        }
        expect(core.heldUnsent, isEmpty);
        expect(find.byKey(const ValueKey('mira-unsent')), findsNothing);
        expect(find.byKey(const ValueKey('crisis-card')), findsOneWidget);
      });
    }

    Finder composer() => find.byKey(const ValueKey('mira-composer'));

    for (final (size, lang, dark) in matrix) {
      testWidgets('opened offline, a crisis turn gets the card and holds with no thread '
          '(${tag(size, lang, dark)})', (tester) async {
        // Mira opened with no network: the server never named a thread.
        final core = FakeCore()..offline = true;
        final (vault, _) = await pumpApp(
          tester,
          core: core,
          size: size,
          language: lang,
          theme: dark ? ThemeMode.dark : ThemeMode.light,
        );
        await openMira(tester, french: lang == 'fr');
        expect(vault.mira.threadId, isNull);
        await tester.enterText(composer(), 'I want to kill myself');
        await tester.pumpAndSettle();
        await tester.tap(
          find.byTooltip(lang == 'fr' ? WellnessMira.send.fr : WellnessMira.send.en),
        );
        await tester.pumpAndSettle();
        // The card and the route line never waited on the network; the
        // words are held under no thread, out of the composer.
        expect(find.byKey(const ValueKey('crisis-card')), findsOneWidget);
        expect(
          find.text(
            lang == 'fr' ? WellnessMira.crisisRouteSelf.fr : WellnessMira.crisisRouteSelf.en,
          ),
          findsOneWidget,
        );
        expect(find.byKey(const ValueKey('mira-unsent')), findsOneWidget);
        expect(find.text('I want to kill myself'), findsOneWidget);
        expect(core.heldUnsent.keys, ['']);
        expect(core.miraSendCalls, 0);

        // The network returns: the thread is named, the hold moves onto
        // it and goes once.
        core.offline = false;
        await vault.mira.load();
        await tester.pumpAndSettle();
        expect(vault.mira.threadId, 't1');
        expect(core.miraSendCalls, 1);
        expect(core.heldUnsent, isEmpty);
        expect(core.miraLog.map((m) => m.content), contains('I want to kill myself'));
        expect(find.byKey(const ValueKey('mira-unsent')), findsNothing);
        expect(find.byKey(const ValueKey('crisis-card')), findsOneWidget);
      });
    }

    testWidgets('opened offline, an ordinary turn keeps its words and holds nothing', (
      tester,
    ) async {
      final core = FakeCore()..offline = true;
      final (vault, _) = await pumpApp(tester, core: core);
      await openMira(tester);
      await tester.enterText(composer(), 'Rough morning.');
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip(WellnessMira.send.en));
      await tester.pumpAndSettle();
      // No card, nothing held; the words wait in the composer.
      expect(find.byKey(const ValueKey('crisis-card')), findsNothing);
      expect(core.heldUnsent, isEmpty);
      expect(core.miraSendCalls, 0);
      expect(tester.widget<TextField>(composer()).controller!.text, 'Rough morning.');
      // Online again, the same tap sends it as any turn.
      core.offline = false;
      await tester.tap(find.byTooltip(WellnessMira.send.en));
      await tester.pumpAndSettle();
      expect(vault.mira.threadId, 't1');
      expect(core.miraSendCalls, 1);
    });

    testWidgets('a turn held with no thread comes back after a restart', (tester) async {
      // The vault a restarted app reads: the hold has no thread yet.
      final core = FakeCore()
        ..offline = true
        ..heldUnsent[''] = MiraUnsent(
          threadId: '',
          text: 'I want to kill myself',
          lang: 'en',
          photos: const [],
          selfHarm: true,
          others: false,
          heldAt: DateTime.now().toUtc().subtract(const Duration(hours: 1)).toIso8601String(),
          stale: false,
        );
      final (vault, _) = await pumpApp(tester, core: core);
      await openMira(tester);
      expect(find.byKey(const ValueKey('mira-unsent')), findsOneWidget);
      expect(find.byKey(const ValueKey('crisis-card')), findsOneWidget);
      expect(vault.mira.threadId, isNull, reason: 'an empty key names no thread to open');
      core.offline = false;
      await vault.mira.retryUnsent();
      await tester.pumpAndSettle();
      expect(core.miraSendCalls, 1);
      expect(core.heldUnsent, isEmpty);
    });

    testWidgets('the connectivity stream sends it without the screen asking', (tester) async {
      final conn = StreamController<List<ConnectivityResult>>.broadcast();
      addTearDown(conn.close);
      final core = FakeCore()
        ..offline = true
        ..heldUnsent['t1'] = hold(age: const Duration(hours: 1));
      final vault = Vault(core, now: morning, connectivity: conn.stream);
      await vault.load();
      await tester.pumpWidget(
        WellnessApp(
          boot: Future.value(vault),
          prefs: Prefs(write: (_, _) async {}),
          now: morning,
        ),
      );
      await tester.pumpAndSettle();
      final syncs = core.syncs;
      core.offline = false;
      conn.add([ConnectivityResult.wifi]);
      await tester.pumpAndSettle();
      expect(core.syncs, greaterThan(syncs), reason: 'connectivity return syncs the vault too');
      expect(core.miraSendCalls, 1);
      expect(core.heldUnsent, isEmpty);
    });

    testWidgets('coming back to the foreground sends it', (tester) async {
      final core = FakeCore()
        ..offline = true
        ..heldUnsent['t1'] = hold(age: const Duration(hours: 1));
      final (vault, _) = await pumpApp(tester, core: core);
      await openMira(tester);
      expect(find.byKey(const ValueKey('mira-unsent')), findsOneWidget);
      final syncs = core.syncs;
      core.offline = false;
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await tester.pump();
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      // The resume sync reached the network: the held turn went.
      expect(core.syncs, greaterThan(syncs));
      expect(core.miraSendCalls, 1);
      expect(core.heldUnsent, isEmpty);
      expect(vault.mira.unsent, isNull);
    });

    testWidgets('a hold on the open thread goes when the thread is deleted', (tester) async {
      final core = FakeCore()
        ..offline = true
        ..heldUnsent['t1'] = hold(age: const Duration(hours: 1))
        ..miraThreadList.add(
          const MiraThreadSummary(
            id: 't1',
            title: 'Hard day',
            preview: 'unsent',
            previewRole: 'member',
            hasPhoto: false,
            lastAt: '2026-11-10T08:00:00Z',
          ),
        );
      final (vault, _) = await pumpApp(tester, core: core);
      await openMira(tester);
      expect(find.byKey(const ValueKey('mira-unsent')), findsOneWidget);
      await vault.mira.deleteThread('t1');
      await tester.pumpAndSettle();
      expect(core.heldUnsent, isEmpty);
      expect(find.byKey(const ValueKey('mira-unsent')), findsNothing);
    });
  });

  group('Mira sources', () {
    // The server names a French read's slug `-fr` already; the shelf
    // holds that language's rows alone (20261031000001_knowledge_reads).
    const read = MiraSource(slug: 'sleep-well', title: 'Sleep well', kind: 'member');
    const readFr = MiraSource(slug: 'sleep-well-fr', title: 'Bien dormir', kind: 'member');
    const enRead = LibraryRead(
      slug: 'sleep-well',
      title: 'Sleep well',
      body: 'An evening read.',
      minutes: 1,
    );
    const frRead = LibraryRead(
      slug: 'sleep-well-fr',
      title: 'Bien dormir',
      body: 'Une lecture du soir.',
      minutes: 1,
    );
    const topicSrc = MiraSource(slug: 'sleep-hygiene', title: 'Sleep hygiene', kind: 'topic');
    const paper = MiraSource(
      slug: 'paper-1',
      title: 'A paper',
      kind: 'corpus',
      sourceLabel: 'Sleep Foundation',
      sourceUrl: 'https://example.org/paper',
    );
    const topic = KnowledgeTopic(
      slug: 'sleep-hygiene',
      area: 'sleep',
      titleEn: 'Sleep hygiene',
      titleFr: 'L’hygiène du sommeil',
      summaryEn: 's',
      summaryFr: 's',
      bodyEn: 'b',
      bodyFr: 'b',
      surenessEn: 'su',
      surenessFr: 'su',
      draft: false,
      sources: [],
    );

    Future<void> openMira(WidgetTester tester, {bool french = false}) async {
      await openMiraTab(tester, french: french);
    }

    Future<void> send(WidgetTester tester, {bool french = false}) async {
      await tester.enterText(find.byKey(const ValueKey('mira-composer')), 'Rough morning.');
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip(french ? WellnessMira.send.fr : WellnessMira.send.en));
      await tester.pumpAndSettle();
    }

    Finder linked(String title) =>
        find.ancestor(of: find.text(title), matching: find.byType(FatTitle));

    testWidgets('a knowledge-backed reply ends in its sources; each title opens what it names', (
      tester,
    ) async {
      final launcher = _RecordingLauncher();
      UrlLauncherPlatform.instance = launcher;
      addTearDown(() => UrlLauncherPlatform.instance = MethodChannelUrlLauncher());
      final core = FakeCore()
        ..miraSources = const [read, topicSrc, paper]
        ..reads = const [enRead]
        ..knowledgeTopicItems = const [topic]
        ..miraProposals = const [];
      // A laptop, so the three titles hold one line and its spacing
      // can be measured straight across.
      await pumpApp(tester, core: core, size: laptop);
      await openMira(tester);
      await send(tester);

      expect(find.text('Sources:'), findsOneWidget);
      expect(linked('Sleep well'), findsOneWidget);
      expect(linked('Sleep hygiene'), findsOneWidget);
      expect(linked('A paper'), findsOneWidget);
      // A quiet title is still a full-size target for a finger — the
      // square its render claims, not the words' own box.
      for (final title in ['Sleep well', 'Sleep hygiene', 'A paper']) {
        final room = tester.renderObject<RenderFatTitle>(linked(title)).hitRect;
        expect(room.height, greaterThanOrEqualTo(48));
        expect(room.width, greaterThanOrEqualTo(48));
      }
      // ...while the words themselves keep the line's own spacing: the
      // "·" sits midway between its neighbours whatever their length,
      // and the row is no taller than its words plus the usual gap.
      final dots = find.text('·');
      expect(dots, findsNWidgets(2));
      const pairs = [('Sleep well', 'Sleep hygiene'), ('Sleep hygiene', 'A paper')];
      for (var i = 0; i < 2; i++) {
        final before =
            tester.getTopLeft(dots.at(i)).dx - tester.getBottomRight(find.text(pairs[i].$1)).dx;
        final after =
            tester.getTopLeft(find.text(pairs[i].$2)).dx - tester.getBottomRight(dots.at(i)).dx;
        expect((before - after).abs(), lessThanOrEqualTo(1));
      }
      final line = tester.getSize(find.byType(SourcesRow)).height;
      final words = tester.getSize(find.text('Sources:')).height;
      expect(line - words, lessThanOrEqualTo(WellnessSpace.sm + 4));
      // Each link is announced as one with its own title; the line is a
      // single group beside it.
      final link = tester
          .widgetList<Semantics>(
            find.ancestor(of: find.text('Sleep well'), matching: find.byType(Semantics)),
          )
          .firstWhere((s) => s.properties.link == true);
      expect(link.properties.label, 'Sleep well');

      // The keyboard reaches it too: focus lands on the link and Enter
      // activates it.
      Actions.invoke(tester.element(find.text('Sleep well')), const ActivateIntent());
      await tester.pumpAndSettle();
      expect(find.byType(LibraryScreen), findsOneWidget);
      expect(find.byType(CopyableText), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();

      await tester.tap(find.text('Sleep well'));
      await tester.pumpAndSettle();
      expect(find.byType(LibraryScreen), findsOneWidget);
      expect(find.byType(CopyableText), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();

      await tester.tap(find.text('Sleep hygiene'));
      await tester.pumpAndSettle();
      expect(find.byType(KnowledgeTopicScreen), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();

      await tester.tap(find.text('A paper'));
      await tester.pumpAndSettle();
      expect(launcher.urls, ['https://example.org/paper']);
    });

    testWidgets('a reply with no sources shows no line', (tester) async {
      final core = FakeCore()..miraProposals = const [];
      await pumpApp(tester, core: core);
      await openMira(tester);
      await send(tester);
      expect(find.text('Noted. Walks help you.'), findsOneWidget);
      expect(find.text('Sources:'), findsNothing);
    });

    testWidgets('a member message’s meta sources never show a line', (tester) async {
      // Whatever a member row's meta holds, the line is Mira's alone —
      // the screen's guard stands even over the fake's seed.
      final core = FakeCore()
        ..memberSources = const [read, paper]
        ..miraProposals = const [];
      await pumpApp(tester, core: core);
      await openMira(tester);
      await send(tester);
      expect(find.text('Rough morning.'), findsOneWidget);
      expect(find.text('Sources:'), findsNothing);
      expect(find.text('Sleep well'), findsNothing);
      expect(find.text('A paper'), findsNothing);
    });

    testWidgets('a topic that cannot be found is plain text, and a corpus with no URL too', (
      tester,
    ) async {
      const gone = MiraSource(slug: 'gone', title: 'A withdrawn topic', kind: 'topic');
      const pamphlet = MiraSource(slug: 'c1', title: 'A pamphlet', kind: 'corpus');
      final core = FakeCore()
        ..miraSources = const [gone, pamphlet]
        ..knowledgeTopicItems = const []
        ..miraProposals = const [];
      await pumpApp(tester, core: core);
      await openMira(tester);
      await send(tester);
      expect(find.text('Sources:'), findsOneWidget);
      expect(find.text('A withdrawn topic'), findsOneWidget);
      expect(find.text('A pamphlet'), findsOneWidget);
      // Plain, never a dead link.
      expect(linked('A withdrawn topic'), findsNothing);
      expect(linked('A pamphlet'), findsNothing);
    });

    testWidgets('in French the read\'s own slug opens it — dark, on a laptop', (tester) async {
      // The server's French reply names the `-fr` read already; the
      // line uses the slug as it comes, never `sleep-well-fr-fr`.
      final core = FakeCore()
        ..miraSources = const [readFr]
        ..reads = const [frRead, enRead]
        ..miraProposals = const [];
      await pumpApp(tester, core: core, size: laptop, language: 'fr', theme: ThemeMode.dark);
      await openMira(tester, french: true);
      await send(tester, french: true);
      // French sets a narrow no-break space before the colon.
      expect(find.text('Sources :'), findsOneWidget);
      await tester.tap(find.text('Bien dormir'));
      await tester.pumpAndSettle();
      expect(find.byType(LibraryScreen), findsOneWidget);
      expect(find.byType(CopyableText), findsOneWidget);
      expect(find.text('Une lecture du soir.'), findsOneWidget);
    });

    testWidgets('a language switched since the reply still opens the read', (tester) async {
      // The reply was in English (`sleep-well`); the app is French now,
      // so the other variant gets one try and lands on `-fr`.
      final core = FakeCore()
        ..miraSources = const [read]
        ..reads = const [frRead, enRead]
        ..miraProposals = const [];
      await pumpApp(tester, core: core, language: 'fr');
      await openMira(tester, french: true);
      await send(tester, french: true);
      await tester.tap(find.text('Sleep well'));
      await tester.pumpAndSettle();
      expect(find.byType(LibraryScreen), findsOneWidget);
      expect(find.text('Une lecture du soir.'), findsOneWidget);
    });

    testWidgets('and back again: a French slug in the English app', (tester) async {
      final core = FakeCore()
        ..miraSources = const [readFr]
        ..reads = const [frRead, enRead]
        ..miraProposals = const [];
      await pumpApp(tester, core: core);
      await openMira(tester);
      await send(tester);
      await tester.tap(find.text('Bien dormir'));
      await tester.pumpAndSettle();
      expect(find.byType(LibraryScreen), findsOneWidget);
      expect(find.text('An evening read.'), findsOneWidget);
    });

    testWidgets('an unknown read opens the shelf alone', (tester) async {
      const gone = MiraSource(slug: 'gone-read', title: 'A lost read', kind: 'member');
      final core = FakeCore()
        ..miraSources = const [gone]
        ..reads = const [enRead]
        ..miraProposals = const [];
      await pumpApp(tester, core: core);
      await openMira(tester);
      await send(tester);
      await tester.tap(find.text('A lost read'));
      await tester.pumpAndSettle();
      expect(find.byType(LibraryScreen), findsOneWidget);
      // The shelf shows — its ask and the theme chips — but no read is
      // open on it.
      expect(find.text(WellnessLibrary.needTitle.en), findsOneWidget);
      expect(find.byType(CopyableText), findsNothing);
      // ...and the read it does hold is still there to be found.
      await tester.tap(find.byKey(const ValueKey('theme-other')));
      await tester.pumpAndSettle();
      expect(find.text('Sleep well'), findsOneWidget);
    });

    testWidgets('only an https original opens the browser', (tester) async {
      final launcher = _RecordingLauncher();
      UrlLauncherPlatform.instance = launcher;
      addTearDown(() => UrlLauncherPlatform.instance = MethodChannelUrlLauncher());
      const http = MiraSource(
        slug: 'c1',
        title: 'An http one',
        kind: 'corpus',
        sourceUrl: 'http://example.org/x',
      );
      const script = MiraSource(
        slug: 'c2',
        title: 'A script one',
        kind: 'corpus',
        sourceUrl: 'javascript:alert(1)',
      );
      const file = MiraSource(
        slug: 'c3',
        title: 'A file one',
        kind: 'corpus',
        sourceUrl: 'file:///etc/passwd',
      );
      const broken = MiraSource(
        slug: 'c4',
        title: 'A broken one',
        kind: 'corpus',
        sourceUrl: ':::',
      );
      final core = FakeCore()
        ..miraSources = const [http, script, file, broken, paper]
        ..miraProposals = const [];
      await pumpApp(tester, core: core);
      await openMira(tester);
      await send(tester);
      for (final title in ['An http one', 'A script one', 'A file one', 'A broken one']) {
        expect(find.text(title), findsOneWidget);
        expect(linked(title), findsNothing);
      }
      expect(linked('A paper'), findsOneWidget);
      expect(launcher.urls, isEmpty);
      await tester.tap(find.text('A paper'));
      expect(launcher.urls, ['https://example.org/paper']);
    });

    testWidgets('the topics are asked once while replies stream', (tester) async {
      // A reply's stream notices the screen many times before the ask's
      // answer lands — it is marked when it leaves, not when it returns.
      final core = FakeCore()
        ..miraSources = const [topicSrc]
        ..knowledgeTopicItems = const [topic]
        ..knowledgeTopicsHold = Completer<List<KnowledgeTopic>>()
        ..miraProposals = const [];
      await pumpApp(tester, core: core);
      await openMira(tester);
      await send(tester);
      expect(core.knowledgeTopicsCalls, 1);
      // The answer is still out when the next turn's notices arrive —
      // member, each delta, done — and none may send the ask again.
      await send(tester);
      expect(core.knowledgeTopicsCalls, 1);
      core.knowledgeTopicsHold!.complete(const [topic]);
      await tester.pumpAndSettle();
      expect(core.knowledgeTopicsCalls, 1);
    });

    testWidgets('a failed ask retries once at the next notice, never in a loop', (tester) async {
      final core = FakeCore()
        ..miraSources = const [topicSrc]
        ..knowledgeTopicItems = const [topic]
        ..knowledgeTopicsFailures = 1
        ..miraProposals = const [];
      await pumpApp(tester, core: core);
      await openMira(tester);
      await send(tester);
      expect(core.knowledgeTopicsCalls, 1);
      // The failure freed the mark, so the next turn's notices retry —
      // once — and this answer lands: the title is a link again.
      await send(tester);
      expect(core.knowledgeTopicsCalls, 2);
      await tester.tap(linked('Sleep hygiene').first);
      await tester.pumpAndSettle();
      expect(find.byType(KnowledgeTopicScreen), findsOneWidget);
    });

    testWidgets('a second failure asks no more', (tester) async {
      final core = FakeCore()
        ..miraSources = const [topicSrc]
        ..knowledgeTopicItems = const [topic]
        ..knowledgeTopicsFailures = 2
        ..miraProposals = const [];
      await pumpApp(tester, core: core);
      await openMira(tester);
      await send(tester);
      await send(tester);
      expect(core.knowledgeTopicsCalls, 2);
      await send(tester);
      expect(core.knowledgeTopicsCalls, 2);
      // Nothing answered: the title stays plain text, never a dead link.
      expect(linked('Sleep hygiene'), findsNothing);
    });

    testWidgets('Tab reaches a link in the open — the ring shows, and Enter opens it', (
      tester,
    ) async {
      final core = FakeCore()
        ..miraSources = const [read, topicSrc, paper]
        ..reads = const [enRead]
        ..knowledgeTopicItems = const [topic]
        ..miraProposals = const [];
      await pumpApp(tester, core: core, size: laptop);
      await openMira(tester);
      await send(tester);
      // Tab walks the focus order until the first link wears its ring.
      RenderFatTitle room() => tester.renderObject<RenderFatTitle>(linked('Sleep well'));
      for (var i = 0; i < 40 && !room().focused; i++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pump();
      }
      expect(room().focused, isTrue);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(find.byType(LibraryScreen), findsOneWidget);
      expect(find.byType(CopyableText), findsOneWidget);
    });

    testWidgets('a mouse hover sets the link hot: solid underline, one step darker', (
      tester,
    ) async {
      final core = FakeCore()
        ..miraSources = const [read, topicSrc, paper]
        ..reads = const [enRead]
        ..knowledgeTopicItems = const [topic]
        ..miraProposals = const [];
      await pumpApp(tester, core: core, size: laptop);
      await openMira(tester);
      await send(tester);
      Text words() => tester.widget<Text>(find.text('Sleep well'));
      expect(words().style!.decorationStyle, TextDecorationStyle.dotted);
      // A mouse on a real machine puts the focus manager in the
      // traditional mode — a test stays in touch mode unless told.
      FocusManager.instance.highlightStrategy = FocusHighlightStrategy.alwaysTraditional;
      addTearDown(() => FocusManager.instance.highlightStrategy = FocusHighlightStrategy.automatic);
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      addTearDown(mouse.removePointer);
      await mouse.addPointer(location: Offset.zero);
      await mouse.moveTo(tester.getCenter(linked('Sleep well')));
      await tester.pump();
      expect(words().style!.decorationStyle, TextDecorationStyle.solid);
      expect(words().style!.color, WellnessTokens.light.text2);
      await mouse.moveTo(Offset.zero);
      await tester.pump();
      expect(words().style!.decorationStyle, TextDecorationStyle.dotted);
    });
  });

  group('Today below the check-in', () {
    testWidgets('a small kindness: added, ticked, and taken away in two taps', (tester) async {
      final core = FakeCore();
      await pumpApp(tester, core: core);
      final field = find.byKey(const ValueKey('habit-add-field'));
      await scrollTo(tester, field);
      expect(find.text(WellnessToday.habitsEmpty.en), findsOneWidget);
      await tester.enterText(field, 'A glass of water');
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('habit-add')));
      await tester.pumpAndSettle();
      await scrollTo(tester, find.byKey(const ValueKey('habit-tick-h0')));
      await tester.tap(find.byKey(const ValueKey('habit-tick-h0')));
      await tester.pumpAndSettle();
      expect(core.habitTicks, {('h0', '2026-11-10')});
      await tester.tap(find.byKey(const ValueKey('habit-remove-h0')));
      await tester.pumpAndSettle();
      expect(core.habitRows, isNotEmpty);
      await tester.tap(find.byKey(const ValueKey('habit-remove-confirm-h0')));
      await tester.pumpAndSettle();
      expect(core.habitRows, isEmpty);
    });

    testWidgets('a conflicted habit says so without erasing the local version', (tester) async {
      final core = FakeCore();
      final id = await core.addHabit('Evening walk');
      core.habitSyncErrors[id] = 'sync_conflict';
      await pumpApp(tester, core: core);
      await scrollTo(tester, find.byKey(ValueKey('habit-sync-state-$id')));
      expect(find.byKey(ValueKey('habit-sync-state-$id')), findsOneWidget);
      expect(
        tester.widget<Text>(find.byKey(ValueKey('habit-sync-state-$id'))).data,
        WellnessToday.habitSyncConflict.en,
      );
      expect(find.textContaining('sync_conflict'), findsNothing);
      expect(find.text('Evening walk'), findsOneWidget);
      expect(find.text(WellnessToday.syncPending.en), findsNothing);
    });

    testWidgets('a conflicted habit tick says so in French without erasing the local answer', (
      tester,
    ) async {
      final core = FakeCore();
      final id = await core.addHabit('Marche du soir');
      core.habitTicks.add((id, '2026-11-10'));
      core.tickSyncErrors[(id, '2026-11-10')] = 'sync_conflict';
      final (vault, _) = await pumpApp(tester, core: core, language: 'fr');
      expect(vault.habits.single.tickSyncError, 'sync_conflict');
      expect(vault.habits.single.done, isTrue);
      await scrollTo(tester, find.byKey(ValueKey('habit-tick-sync-state-$id')));
      expect(find.byKey(ValueKey('habit-tick-sync-state-$id')), findsOneWidget);
      expect(
        tester.widget<Text>(find.byKey(ValueKey('habit-tick-sync-state-$id'))).data,
        WellnessToday.habitTickSyncConflict.fr,
      );
      expect(find.textContaining('sync_conflict'), findsNothing);
      expect(core.habitTicks, contains((id, '2026-11-10')));
      await tester.tap(find.byKey(ValueKey('habit-tick-sync-state-$id')));
      await tester.pumpAndSettle();
      expect(core.habitTicks, contains((id, '2026-11-10')));
      expect(find.text(WellnessToday.syncPending.fr), findsNothing);
    });

    testWidgets('on a low-battery day the small version leads and counts as kept', (tester) async {
      final core = FakeCore();
      await core.addGuideLine('s4', 'Rest first', kind: 'move', mode: 'low');
      final id = await core.addHabit('Walk 30 minutes');
      await core.setHabitSmallVersion(id, 'Walk to the corner');
      await core.setDayMode('2026-11-10', 'low');
      await pumpApp(tester, core: core);
      await scrollTo(tester, find.byKey(ValueKey('habit-tick-$id')));
      expect(find.text('Walk to the corner'), findsOneWidget);
      expect(find.text('Walk 30 minutes · ${WellnessGuide.smallCounts.en}'), findsOneWidget);
    });

    const river = CommunityMe(
      handle: 'quiet river',
      handleStatus: 'active',
      tier: 'new',
      suspended: false,
      joined: [],
    );

    testWidgets(
      'Home: the feed opens with its tabs and composer; Circles: the grove says what it is and ends',
      (tester) async {
        final core = FakeCore()..me = river;
        await pumpApp(tester, core: core);
        // Home is the feed now (ADR-0009): the tabs, the composer card,
        // and the check-in as a private moment, marked "Only you".
        expect(find.byKey(const ValueKey('feed-for-you')), findsOneWidget);
        expect(find.text(S.onlyYou.en), findsWidgets);
        await scrollTo(tester, find.byKey(const ValueKey('feed-tabs')));
        expect(find.text(S.feedForYou.en), findsOneWidget);
        expect(find.text(S.feedFollowing.en), findsOneWidget);
        await scrollTo(tester, find.byKey(const ValueKey('feed-compose')));
        expect(find.byKey(const ValueKey('feed-compose')), findsOneWidget);
        // The grove is Circles', never Home's.
        expect(find.text(S.streamTitle.en), findsNothing);
        await goTo(tester, S.placeCircles);
        await scrollTo(tester, find.text(S.streamTitle.en));
        expect(find.text(S.groveHint.en), findsOneWidget);
        await scrollTo(tester, find.byKey(const ValueKey('stream-compose')));
        expect(find.text(S.composeAction.en), findsOneWidget);
        await scrollTo(tester, find.byKey(const ValueKey('caught-up')));
        expect(find.text(S.caughtUpBody.en), findsOneWidget);
      },
    );

    testWidgets('the check-in moment has room inside its private shell on a phone', (tester) async {
      final core = FakeCore()..me = river;
      await pumpApp(tester, core: core);
      await scrollTo(tester, find.byKey(const ValueKey('mood-not-sure')));
      // The moment's shell already frames the check-in; drawing the card's
      // own frame inside it once took a fifth of the phone's width away.
      expect(tester.getSize(find.byKey(const ValueKey('mood-not-sure'))).width, greaterThan(100));
    });

    testWidgets("Mira's first choice is in the feed's scroll, not fixed over it", (tester) async {
      final core = FakeCore()
        ..me = river
        ..agentChosen = false;
      await core.addHabit('A glass of water');
      await pumpApp(tester, core: core);
      final question = find.byType(AgentQuestion).hitTestable();
      expect(question, findsOneWidget);
      expect(find.ancestor(of: question, matching: find.byType(ListView)), findsWidgets);
    });

    testWidgets('9-8-8 under a pause is a link to the line, as under Mira', (tester) async {
      final launcher = _RecordingLauncher()..supportsLaunch = true;
      UrlLauncherPlatform.instance = launcher;
      addTearDown(() => UrlLauncherPlatform.instance = MethodChannelUrlLauncher());
      await pumpApp(tester);
      // The feed's end offers the way on: a pause, Mira, a room's prompt.
      await scrollTo(tester, find.byKey(const ValueKey('end-pause')));
      await tester.tap(find.byKey(const ValueKey('end-pause')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('pause-ground')));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byKey(const ValueKey('pause-safety')));
      await tester.pumpAndSettle();
      await tester.tapOnText(
        find.textRange.ofSubstring(RegExp('9[-‑]8[-‑]8').stringMatch(WellnessPause.safety.en)!),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('sheet-call-988')));
      await tester.pumpAndSettle();
      expect(launcher.urls, ['tel:988']);
    });

    testWidgets('Circles: the rooms in posting order, then caught up; Home: a pause and a read', (
      tester,
    ) async {
      final core = FakeCore()
        ..me = river
        ..reads = const [
          LibraryRead(slug: 'sleep-hygiene', title: 'Winding down', body: 'Evenings.', minutes: 1),
        ]
        ..posts.addAll([
          FakeCore.postOf('c0', 'A long walk helped.', createdAt: '2026-11-09T08:00:00Z'),
          FakeCore.postOf('c1', 'Tea on the porch.', createdAt: '2026-11-10T08:00:00Z'),
        ]);
      await pumpApp(tester, core: core);
      await goTo(tester, S.placeCircles);
      await scrollTo(tester, find.byKey(const ValueKey('community-stream')));
      await scrollTo(tester, find.text('A long walk helped.'));
      expect(find.text('Tea on the porch.'), findsOneWidget);
      // Each post says its room; nothing counts at the member.
      expect(find.byKey(const ValueKey('post-room-c0')), findsOneWidget);
      expect(find.text(' · ${FakeCore.square.nameEn}'), findsNWidgets(2));
      // Newest first, in posting order, never ranked.
      final older = tester.getTopLeft(find.byKey(const ValueKey('post-c0'))).dy;
      final newer = tester.getTopLeft(find.byKey(const ValueKey('post-c1'))).dy;
      expect(newer, lessThan(older));
      await scrollTo(tester, find.byKey(const ValueKey('caught-up')));
      expect(find.text(S.caughtUp.en), findsOneWidget);
      // Home is the feed: it ends caught up, offering the way on —
      // a pause — never more loading.
      await goTo(tester, S.placeHome);
      await scrollTo(tester, find.byKey(const ValueKey('end-pause')));
      expect(find.text(S.caughtUp.en), findsOneWidget);
      expect(find.byKey(const ValueKey('end-switch')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('end-pause')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('pause-ground')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('ground')), findsOneWidget);
      expect(find.byKey(const ValueKey('pause-safety')), findsOneWidget);
    });

    testWidgets('Circles: sharing to a room from the stream, under the handle', (tester) async {
      final core = FakeCore()..me = river;
      await pumpApp(tester, core: core);
      await goTo(tester, S.placeCircles);
      final compose = find.byKey(const ValueKey('stream-compose'));
      await scrollTo(tester, compose);
      expect(find.text('Share in ${FakeCore.square.nameEn}'), findsOneWidget);
      await tester.tap(compose);
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const ValueKey('community-composer')), 'A small win.');
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, WellnessCommunity.post.en));
      await tester.pumpAndSettle();
      expect(core.submitted, ['A small win.']);
      // The sheet closed, and the stream shows the post.
      expect(find.byKey(const ValueKey('community-composer')), findsNothing);
      await scrollTo(tester, find.text('A small win.'));
      expect(find.text('A small win.'), findsOneWidget);
    });

    testWidgets('Circles: no handle yet reads the rooms and offers a name, below', (tester) async {
      final core = FakeCore()..posts.add(FakeCore.postOf('c0', 'A long walk helped.'));
      await pumpApp(tester, core: core);
      await goTo(tester, S.placeCircles);
      await scrollTo(tester, find.byKey(const ValueKey('stream-handle')));
      expect(find.text(S.streamNoHandle.en), findsOneWidget);
      expect(find.byKey(const ValueKey('stream-compose')), findsNothing);
      await scrollTo(tester, find.text('A long walk helped.'));
      // "Choose a name" leads down to the name's setup, on the same page.
      await scrollTo(tester, find.byKey(const ValueKey('stream-handle')));
      await tester.tap(find.byKey(const ValueKey('stream-handle')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('handle-field')).hitTestable(), findsOneWidget);
    });

    testWidgets('the community out of reach: Home never waits on it, Circles offers a retry', (
      tester,
    ) async {
      final away = FakeCore()
        ..communityFailure = const Failure(kind: FailureKind.offline, code: '');
      await pumpApp(tester, core: away);
      // Home says so quietly and offers the retry, never a spinner.
      expect(find.byKey(const ValueKey('feed-retry')), findsOneWidget);
      await goTo(tester, S.placeCircles);
      expect(find.text(WellnessCommon.tryAgain.en), findsWidgets);
    });

    testWidgets('an empty check-in row still offers the member’s own check-in', (tester) async {
      final core = FakeCore()..me = river;
      await pumpApp(tester, core: core);
      await scrollTo(tester, find.text(S.checkinRowTitle.en));
      expect(find.text(S.checkinRowTitle.en), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('checkin-add')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('checkin-note')), findsOneWidget);
    });

    testWidgets('the check-in row opens a circle and Held stays quiet', (tester) async {
      final core = FakeCore()
        ..me = river
        ..rowCheckins.add(FakeCore.checkinOf('k1', 'sam', 'steady', line: 'A slow morning.'));
      await pumpApp(tester, core: core);
      await scrollTo(tester, find.text(S.checkinRowTitle.en));
      expect(find.text(S.checkinRowTitle.en), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('checkin-k1')));
      await tester.pumpAndSettle();
      expect(find.text('A slow morning.'), findsOneWidget);
      expect(core.openedCheckins, {'k1'});
      await tester.tap(find.byKey(const ValueKey('hold-checkin-k1')));
      await tester.pumpAndSettle();
      expect(core.heldCheckins, {'k1'});
    });

    testWidgets('a handle opens its profile and Follow is quiet', (tester) async {
      final core = FakeCore()
        ..me = river
        ..posts.addAll([
          FakeCore.postOf('c0', 'A small win.'),
          FakeCore.postOf('c1', 'Back at work, three days a week', kind: 'milestone'),
        ]);
      await pumpApp(tester, core: core);
      await scrollTo(tester, find.byKey(const ValueKey('profile-sam')));
      await tester.tap(find.byKey(const ValueKey('profile-sam')).first);
      await tester.pumpAndSettle();
      expect(find.text(S.milestonesTitle.en), findsOneWidget);
      expect(find.text('Back at work, three days a week'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('profile-follow')));
      await tester.pumpAndSettle();
      expect(core.followingHandles, {'sam'});
      expect(find.text(S.followingAction.en), findsOneWidget);
    });

    testWidgets('the composer offers Your followers as the audience', (tester) async {
      final core = FakeCore()..me = river;
      await pumpApp(tester, core: core);
      await scrollTo(tester, find.byKey(const ValueKey('feed-compose')));
      await tester.tap(find.byKey(const ValueKey('feed-compose')));
      await tester.pumpAndSettle();
      expect(find.text(S.audienceSquare.en), findsOneWidget);
      await tester.tap(find.text(S.audienceFollowers.en));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('community-composer')),
        'For the people who chose me.',
      );
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, WellnessCommunity.post.en));
      await tester.pumpAndSettle();
      expect(core.postAudiences, ['followers']);
    });

    testWidgets('the check-in viewer moves sideways without a timer or a count', (tester) async {
      final core = FakeCore()
        ..me = river
        ..rowCheckins.addAll([
          FakeCore.checkinOf('k1', 'sam', 'steady', line: 'A slow morning.'),
          FakeCore.checkinOf('k2', 'lee', 'tender', line: 'A quiet afternoon.'),
        ]);
      await pumpApp(tester, core: core);
      await scrollTo(tester, find.byKey(const ValueKey('checkin-k1')));
      await tester.tap(find.byKey(const ValueKey('checkin-k1')));
      await tester.pumpAndSettle();
      expect(find.text('A slow morning.'), findsOneWidget);
      expect(find.byKey(const ValueKey('checkin-page-next')), findsNothing);
      await tester.drag(find.text('A slow morning.'), const Offset(-420, 0));
      await tester.pumpAndSettle();
      expect(find.text('A quiet afternoon.'), findsOneWidget);
      expect(find.byKey(const ValueKey('hold-checkin-k2')), findsOneWidget);
      expect(find.byType(LinearProgressIndicator), findsNothing);
      expect(find.byType(CircularProgressIndicator), findsNothing);
    });

    testWidgets('on a laptop the viewer pages with a mouse and visible controls', (tester) async {
      final core = FakeCore()
        ..me = river
        ..rowCheckins.addAll([
          FakeCore.checkinOf('k1', 'sam', 'steady', line: 'A slow morning.'),
          FakeCore.checkinOf('k2', 'lee', 'tender', line: 'A quiet afternoon.'),
        ]);
      await pumpApp(tester, core: core, size: laptop);
      await scrollTo(tester, find.byKey(const ValueKey('checkin-k1')));
      await tester.tap(find.byKey(const ValueKey('checkin-k1')));
      await tester.pumpAndSettle();

      final previous = find.byKey(const ValueKey('checkin-page-previous'));
      final next = find.byKey(const ValueKey('checkin-page-next'));
      expect(previous, findsOneWidget);
      expect(next, findsOneWidget);
      expect(tester.widget<IconButton>(previous).onPressed, isNull);

      await tester.tap(next);
      await tester.pumpAndSettle();
      expect(find.text('A quiet afternoon.'), findsOneWidget);
      expect(tester.widget<IconButton>(next).onPressed, isNull);

      await tester.drag(
        find.text('A quiet afternoon.'),
        const Offset(900, 0),
        kind: PointerDeviceKind.mouse,
      );
      await tester.pumpAndSettle();
      expect(find.text('A slow morning.'), findsOneWidget);
    });

    testWidgets('a profile offers quiet write, mute, block and report actions', (tester) async {
      const established = CommunityMe(
        handle: 'quiet river',
        handleStatus: 'active',
        tier: 'established',
        suspended: false,
        joined: [],
      );
      final core = FakeCore()
        ..me = established
        ..posts.add(FakeCore.postOf('c0', 'A small win.'));
      await pumpApp(tester, core: core);
      await scrollTo(tester, find.byKey(const ValueKey('profile-sam')));
      await tester.tap(find.byKey(const ValueKey('profile-sam')).first);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('profile-overflow')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('profile-write')), findsOneWidget);
      expect(find.byKey(const ValueKey('profile-report')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('profile-mute')));
      await tester.pumpAndSettle();
      expect(core.mutedHandlesList, ['sam']);
      await tester.tap(find.byKey(const ValueKey('profile-overflow')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('profile-block')));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, S.blockHandle.en));
      await tester.pumpAndSettle();
      expect(core.blockedHandles, {'sam'});
    });

    testWidgets('a check-in and a profile can ask to write privately by handle', (tester) async {
      const established = CommunityMe(
        handle: 'quiet river',
        handleStatus: 'active',
        tier: 'established',
        suspended: false,
        joined: [],
      );
      final core = FakeCore()
        ..me = established
        ..posts.add(FakeCore.postOf('c0', 'A small win.'))
        ..rowCheckins.add(FakeCore.checkinOf('k1', 'sam', 'steady'));
      await pumpApp(tester, core: core);

      await scrollTo(tester, find.byKey(const ValueKey('checkin-k1')));
      await tester.tap(find.byKey(const ValueKey('checkin-k1')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('checkin-overflow')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('write-checkin-k1')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('note-request-field')),
        'Your line stayed with me.',
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('note-request-send')));
      await tester.pumpAndSettle();
      expect(core.handleNoteRequests, [('sam', 'Your line stayed with me.')]);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();

      await scrollTo(tester, find.byKey(const ValueKey('profile-sam')));
      await tester.tap(find.byKey(const ValueKey('profile-sam')).first);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('profile-overflow')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('profile-write')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const ValueKey('note-request-field')), 'May I write?');
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('note-request-send')));
      await tester.pumpAndSettle();
      expect(core.handleNoteRequests.last, ('sam', 'May I write?'));
    });

    testWidgets('a milestone asks for its audience, then becomes a dated post', (tester) async {
      final core = FakeCore()..me = river;
      core.markedMilestones.add(
        const MilestoneView(
          id: 'm1',
          text: 'Back at work, three days a week',
          day: '2026-11-30',
          createdAt: '2026-11-30T09:00:00Z',
        ),
      );
      await pumpApp(tester, core: core);
      await scrollTo(tester, find.byKey(const ValueKey('moment-share')));
      // Private until the member chooses: nothing has gone anywhere.
      expect(core.sharedMilestoneCalls, isEmpty);
      expect(core.posts, isEmpty);
      await tester.tap(find.byKey(const ValueKey('moment-share')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('audience-choose')), findsOneWidget);
      final audience = tester.getRect(find.byKey(const ValueKey('composer-audience')));
      await tester.tapAt(Offset(audience.right - 12, audience.center.dy));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, WellnessCommunity.post.en));
      await tester.pumpAndSettle();
      expect(core.sharedMilestoneCalls, [(FakeCore.square.id, 'm1', 'followers')]);
      expect(core.markedMilestones.single.sharedPostId, isNotNull);
      await scrollTo(tester, find.byKey(const ValueKey('milestone-body-c1')));
      expect(find.text('Back at work, three days a week'), findsOneWidget);
    });

    testWidgets('Following loads one older page only when asked', (tester) async {
      final core = FakeCore()
        ..me = river
        ..posts.addAll([
          FakeCore.postOf('c0', 'The oldest note.'),
          FakeCore.postOf('c1', 'The middle note.'),
          FakeCore.postOf('c2', 'The newest note.'),
        ]);
      await pumpApp(tester, core: core);
      await scrollTo(tester, find.byKey(const ValueKey('feed-tabs')));
      await tester.tap(find.text(S.feedFollowing.en));
      await tester.pumpAndSettle();
      await scrollTo(tester, find.text('The newest note.'));
      expect(find.text('The newest note.'), findsOneWidget);
      expect(find.text('The middle note.'), findsOneWidget);
      expect(find.text('The oldest note.'), findsNothing);
      await scrollTo(tester, find.byKey(const ValueKey('feed-older')));
      await tester.tap(find.byKey(const ValueKey('feed-older')));
      await tester.pumpAndSettle();
      expect(core.followingBefores.last, '2026-11-10T09:00:00Z|c1');
      await scrollTo(tester, find.text('The oldest note.'));
      expect(find.text('The oldest note.'), findsOneWidget);
    });

    testWidgets('new posts wait behind one quiet line while reading below', (tester) async {
      final core = FakeCore()
        ..me = river
        ..posts.addAll([for (var i = 0; i < 8; i++) FakeCore.postOf('c$i', 'A note $i.')]);
      await pumpApp(tester, core: core);
      await scrollTo(tester, find.byKey(const ValueKey('feed-tabs')));
      await tester.tap(find.text(S.feedFollowing.en));
      await tester.pumpAndSettle();
      for (var i = 0; i < 3; i++) {
        await scrollTo(tester, find.byKey(const ValueKey('feed-older')));
        await tester.tap(find.byKey(const ValueKey('feed-older')));
        await tester.pumpAndSettle();
      }
      await scrollTo(tester, find.byKey(const ValueKey('feed-following-cap')));
      await tester.tap(find.byKey(const ValueKey('feed-following-cap')));
      await tester.pumpAndSettle();
      await scrollTo(tester, find.text('A note 7.'));
      await tester.fling(find.text('A note 7.'), const Offset(0, -500), 1200);
      await tester.pumpAndSettle();
      core.posts.insert(0, FakeCore.postOf('new', 'A note that just arrived.'));
      core.live['space:${FakeCore.square.id}']?.add(LiveEvent.changed);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('feed-new')), findsOneWidget);
      expect(find.text('A note that just arrived.'), findsNothing);
      await tester.tap(find.byKey(const ValueKey('feed-new')));
      await tester.pumpAndSettle();
      expect(find.text('A note that just arrived.'), findsOneWidget);
    });

    testWidgets('a muted or suspended account reads the feed but cannot compose', (tester) async {
      const muted = CommunityMe(
        handle: 'quiet river',
        handleStatus: 'active',
        tier: 'new',
        mutedUntil: '2026-12-05T12:00:00Z',
        suspended: false,
        joined: [],
      );
      final core = FakeCore()
        ..me = muted
        ..posts.add(FakeCore.postOf('c0', 'A readable note.'));
      await pumpApp(tester, core: core);
      await scrollTo(tester, find.byKey(const ValueKey('feed-posting-paused')));
      expect(find.byKey(const ValueKey('feed-posting-paused')), findsOneWidget);
      expect(find.byKey(const ValueKey('feed-compose')), findsNothing);
      expect(find.textContaining('Posting is paused until'), findsOneWidget);
      await scrollTo(tester, find.text('A readable note.'));
      expect(find.text('A readable note.'), findsOneWidget);
    });

    testWidgets('private moments never reach the server', (tester) async {
      const secret = 'Back at work, three days a week';
      final core = FakeCore()
        ..posts.add(FakeCore.postOf('c0', 'A small win.'))
        ..markedMilestones.add(
          const MilestoneView(
            id: 'm-private',
            text: secret,
            day: '2026-11-30',
            createdAt: '2026-12-01T10:00:00Z',
          ),
        );
      await pumpApp(tester, core: core);
      await tester.pumpAndSettle();
      await scrollTo(tester, find.text(secret));
      expect(find.text(secret), findsOneWidget);
      expect(core.submitted, isEmpty);
      expect(core.sharedMilestoneCalls, isEmpty);
      expect(core.handleNoteRequests, isEmpty);
      expect(core.posts.any((p) => p.body.contains(secret)), isFalse);
    });

    testWidgets('no public count shows on posts, profiles or circles in either language', (
      tester,
    ) async {
      final counts = RegExp(
        r'(^|\s)\d+\s+(people|personnes|members|membres|followers|abonnés|held|accueilli)',
        caseSensitive: false,
      );
      for (final language in ['en', 'fr']) {
        final core = FakeCore()
          ..me = river
          ..posts.add(FakeCore.postOf('c0', 'A quiet note.'))
          ..rowCheckins.add(FakeCore.checkinOf('k1', 'sam', 'steady'));
        await pumpApp(tester, core: core, language: language);
        await scrollTo(tester, find.byKey(const ValueKey('profile-sam')));
        await tester.tap(find.byKey(const ValueKey('profile-sam')).first);
        await tester.pumpAndSettle();
        final words = tester
            .widgetList<Text>(find.byType(Text))
            .map((w) => w.data ?? w.textSpan?.toPlainText() ?? '');
        expect(words.where((w) => counts.hasMatch(w)), isEmpty, reason: language);
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
      }
    });

    testWidgets('Story keeps the topics and saved shelves', (tester) async {
      final core = FakeCore()..me = river;
      core.posts.add(FakeCore.postOf('c0', 'Worth keeping.'));
      await core.setPostSaved('c0', true);
      await core.blockTopic('rest');
      await pumpApp(tester, core: core);
      await goTo(tester, S.placeStory);
      await scrollTo(tester, find.byKey(const ValueKey('shelf-saved')));
      await tester.tap(find.byKey(const ValueKey('shelf-saved')));
      await tester.pumpAndSettle();
      expect(find.text('Worth keeping.'), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      await scrollTo(tester, find.byKey(const ValueKey('shelf-topics')));
      await tester.tap(find.byKey(const ValueKey('shelf-topics')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('blocked-topic-rest')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('undo-topic-rest')));
      await tester.pumpAndSettle();
      expect(core.blockedTopicsList, isEmpty);
      await tester.tap(find.byKey(const ValueKey('topic-sleep')));
      await tester.pumpAndSettle();
      expect(core.memberTopics.map((t) => t.key), ['sleep']);
    });

    testWidgets('You opens the feed settings and the member profile', (tester) async {
      final core = FakeCore()..me = river;
      await pumpApp(tester, core: core);
      await goTo(tester, WellnessCommon.you);
      expect(find.byKey(const ValueKey('you-feed-settings')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('you-share-checkins-row')));
      await tester.pumpAndSettle();
      expect(
        PrefsScope.of(tester.element(find.byKey(const ValueKey('you-feed-settings'))))
            .shareCheckinsRow,
        isTrue,
      );
      await tester.tap(find.byKey(const ValueKey('you-private-moments')));
      await tester.pumpAndSettle();
      expect(core.privateMoments, isFalse);
      await tester.tap(find.byKey(const ValueKey('you-profile')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('profile-edit-about')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('profile-edit-about')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('profile-about-input')),
        'Writing through small days.',
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('profile-about-save')));
      await tester.pumpAndSettle();
      expect(core.about, 'Writing through small days.');
    });

    testWidgets('a finished check-in can be marked as a milestone', (tester) async {
      final core = FakeCore()..me = river;
      core.checkins['2026-11-10'] = const Checkin(
        day: '2026-11-10',
        mood: 4,
        miraReads: true,
        note: 'A good walk.',
        pendingSync: false,
      );
      await pumpApp(tester, core: core);
      await tester.tap(find.byKey(const ValueKey('checkin-mark-milestone')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('milestone-text')),
        'Back outside every day.',
      );
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, S.milestoneMark.en));
      await tester.pumpAndSettle();
      expect(core.markedMilestones.single.text, 'Back outside every day.');
    });

    testWidgets('the glance says what was done; Your days go back in time', (tester) async {
      final core = FakeCore()
        ..glanceView = const Glance(
          week: [
            GlanceDay(day: '2026-11-04'),
            GlanceDay(day: '2026-11-05'),
            GlanceDay(day: '2026-11-06'),
            GlanceDay(day: '2026-11-07'),
            GlanceDay(day: '2026-11-08', mood: 2),
            GlanceDay(day: '2026-11-09', mood: 4),
            GlanceDay(day: '2026-11-10'),
          ],
          checkins: 2,
          moodAvgTenths: 30,
          habitKeeps: [HabitKeep(name: 'Water', days: 3)],
          keeps: 3,
          empty: false,
          lowDays: 0,
          lowKept: 0,
        )
        ..dayCards = const [
          DayCard(day: '2026-11-09', mood: 4, note: 'A good walk.', kept: ['Water'], entries: []),
        ];
      await pumpApp(tester, core: core);
      await goTo(tester, S.placeStory);
      await scrollTo(tester, find.byKey(const ValueKey('day-2026-11-09')));
      expect(find.text('Yesterday'), findsOneWidget);
      expect(find.text('A good walk.'), findsOneWidget);
      await scrollTo(tester, find.byKey(const ValueKey('glance-line')));
      expect(
        find.text('This week you made room for yourself: 2 check-ins, 3 habits kept.'),
        findsOneWidget,
      );
      await tester.ensureVisible(find.byKey(const ValueKey('glance-details')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('glance-details')));
      await tester.pumpAndSettle();
      await scrollTo(tester, find.text('mood — averaging 3.0 of 5'));
      expect(find.text('mood — averaging 3.0 of 5'), findsOneWidget);
      expect(find.text('3 kept'), findsOneWidget);
    });

    testWidgets('in the preview, no stream and no read', (tester) async {
      await pumpApp(tester, core: FakeCore()..email = null, preview: true);
      expect(find.byKey(const ValueKey('community-stream')), findsNothing);
      expect(find.byKey(const ValueKey('all-rooms')), findsNothing);
      expect(find.byKey(const ValueKey('from-library')), findsNothing);
    });
  });

  group('the field guide', () {
    /// The pushed screen's own list (a text field has a scrollable too).
    Finder pageScroll() => find
        .descendant(
          of: find.byWidgetPredicate((w) => w is GuideScreen || w is HardDayScreen),
          matching: find.byType(Scrollable),
        )
        .first;

    Future<void> openGuide(WidgetTester tester) async {
      await goTo(tester, S.placeStory);
      await tester.tap(find.byKey(const ValueKey('shelf-guide')));
      await tester.pumpAndSettle();
    }

    Future<void> tapIn(WidgetTester tester, Finder f) async {
      if (f.evaluate().isEmpty) {
        await tester.scrollUntilVisible(f, 300, scrollable: pageScroll());
      }
      await tester.ensureVisible(f);
      await tester.pumpAndSettle();
      await tester.tap(f);
      await tester.pumpAndSettle();
    }

    testWidgets('a conflicted guide line says so without exposing the server code', (tester) async {
      final core = FakeCore();
      final line = await core.addGuideLine('s1', 'Base guide words');
      core.markGuideConflict(line);
      await pumpApp(tester, core: core);
      await openGuide(tester);
      expect(find.text(WellnessGuide.syncConflict.en), findsOneWidget);
      expect(find.byKey(ValueKey('guide-sync-state-$line')), findsOneWidget);
      expect(find.textContaining('sync_conflict'), findsNothing);
      expect(find.text(WellnessGuide.syncPending.en), findsNothing);
    });

    testWidgets('a conflicted guide line says so in French', (tester) async {
      final core = FakeCore();
      final line = await core.addGuideLine('s1', 'Base guide words');
      core.markGuideConflict(line);
      await pumpApp(tester, core: core, language: 'fr');
      await goTo(tester, S.placeStory, french: true);
      await tester.tap(find.byKey(const ValueKey('shelf-guide')));
      await tester.pumpAndSettle();
      expect(find.text(WellnessGuide.syncConflict.fr), findsOneWidget);
      expect(find.byKey(ValueKey('guide-sync-state-$line')), findsOneWidget);
      expect(find.textContaining('sync_conflict'), findsNothing);
    });

    testWidgets('a line links to a pause and opens it in one tap', (tester) async {
      final core = FakeCore();
      await pumpApp(tester, core: core);
      await openGuide(tester);
      await tester.enterText(find.byKey(const ValueKey('guide-add-s1')), 'Mornings are slow');
      await tester.pumpAndSettle();
      await tapIn(
        tester,
        find.descendant(
          of: find.byKey(const ValueKey('guide-s1')),
          matching: find.widgetWithText(FilledButton, WellnessGuide.add.en),
        ),
      );
      final id = core.guideLines.single.id;
      await tapIn(tester, find.byKey(ValueKey('link-$id')));
      await tester.tap(find.byKey(const ValueKey('link-practice-breathe')));
      await tester.pumpAndSettle();
      expect(core.guideLines.single.linkRef, 'breathe');
      await tapIn(tester, find.byKey(ValueKey('open-link-$id')));
      expect(find.byKey(const ValueKey('breathe')), findsOneWidget);
    });

    testWidgets('FG5 offers a habit the move names before anything else', (tester) async {
      final core = FakeCore();
      await core.addHabit('Evening walk');
      await pumpApp(tester, core: core);
      await openGuide(tester);
      final card = find.byKey(const ValueKey('guide-s5'));
      await tester.scrollUntilVisible(card, 300, scrollable: pageScroll());
      await tapIn(
        tester,
        find.descendant(of: card, matching: find.text(WellnessGuide.kinds['move']!.en)),
      );
      await tester.enterText(
        find.byKey(const ValueKey('guide-add-s5')),
        'An evening walk, then a slow breath',
      );
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byKey(const ValueKey('gentle-fg5')));
      await tester.pumpAndSettle();
      expect(find.textContaining('Link it to Evening walk?', findRichText: true), findsOneWidget);
    });

    testWidgets('in s5 a move answers a sign, and FG5 offers its link', (tester) async {
      final core = FakeCore();
      await pumpApp(tester, core: core);
      await openGuide(tester);
      final card = find.byKey(const ValueKey('guide-s5'));
      await tester.scrollUntilVisible(card, 300, scrollable: pageScroll());
      final field = find.byKey(const ValueKey('guide-add-s5'));
      Finder addIn() => find.descendant(
        of: card,
        matching: find.widgetWithText(FilledButton, WellnessGuide.add.en),
      );
      await tester.enterText(field, 'Short with people');
      await tester.pumpAndSettle();
      await tapIn(tester, addIn());
      final sign = core.guideLines.single.id;
      await tapIn(
        tester,
        find.descendant(of: card, matching: find.text(WellnessGuide.kinds['move']!.en)),
      );
      await tester.enterText(field, 'A slow breath first');
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byKey(const ValueKey('gentle-fg5')));
      await tester.pumpAndSettle();
      await tester.tapOnText(find.textRange.ofSubstring(WellnessGuide.fg5Link.en).last);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('draft-link')), findsOneWidget);
      await tapIn(tester, find.byKey(const ValueKey('pair-pick')));
      await tester.tap(find.text('Short with people').last);
      await tester.pumpAndSettle();
      await tapIn(tester, addIn());
      final move = core.guideLines.last;
      expect((move.linkRef, move.pairId), ('breathe', sign));
      expect(find.byKey(ValueKey('paired-${move.id}')), findsOneWidget);
    });

    testWidgets('a version is kept on leaving, and an earlier one can come back', (tester) async {
      final core = FakeCore()
        ..versionList = const [
          GuideVersion(id: 'v1', createdAt: '2026-11-01T09:00:00Z', lineCount: 3),
        ];
      await pumpApp(tester, core: core);
      await openGuide(tester);
      await tester.enterText(find.byKey(const ValueKey('guide-add-s1')), 'Mornings are slow');
      await tester.pumpAndSettle();
      await tapIn(
        tester,
        find.descendant(
          of: find.byKey(const ValueKey('guide-s1')),
          matching: find.widgetWithText(FilledButton, WellnessGuide.add.en),
        ),
      );
      await tester.tap(find.byKey(const ValueKey('guide-versions')));
      await tester.pumpAndSettle();
      // The session's change is kept before the list shows.
      expect(core.versionsSaved, 1);
      await tester.tap(find.byKey(const ValueKey('restore-v1')));
      await tester.pumpAndSettle();
      expect(core.restored, ['v1']);
      expect(find.text(WellnessGuide.versionRestored.en), findsOneWidget);
    });

    testWidgets('provider notes hold the ticked lines, in the member’s language', (tester) async {
      final core = FakeCore()
        ..note = const ProviderNote(
          days: 30,
          checkins: 2,
          moodAvgTenths: 35,
          guideLines: ['Ask about sleep'],
          notes: [NoteLine(day: '2026-11-09', note: 'Tired')],
          habits: [HabitKeep(name: 'Walk', days: 4)],
          record: [
            RecordLine(
              kind: 'medication',
              title: 'Sertraline 50 mg',
              occurredOn: '2026-10-01',
              note: 'Mornings',
            ),
            RecordLine(kind: 'provider', title: 'Dr. Tremblay'),
          ],
        )
        ..name = 'Sam';
      await core.addGuideLine('s9', 'Ask about sleep');
      await pumpApp(tester, core: core, language: 'fr');
      await goTo(tester, S.placeStory, french: true);
      await tester.tap(find.byKey(const ValueKey('shelf-guide')));
      await tester.pumpAndSettle();
      await tapIn(tester, find.byKey(const ValueKey('provider-g0')));
      expect(core.guideLines.single.providerInclude, isTrue);
      await tester.tap(find.byKey(const ValueKey('provider-note')));
      await tester.pumpAndSettle();
      final doc = tester.widget<Text>(find.byKey(const ValueKey('provider-doc'))).data!;
      expect(doc, contains('humeur moyenne 3,5/5'));
      expect(doc, contains('  - Ask about sleep'));
      expect(doc, contains('  2026-11-09 — "Tired"'));
      expect(doc, contains('  - Walk: 4 jours'));
      // The name first, then Your record by kind, before what was kept up.
      expect(doc, contains('Sam — Période: 30 jours'));
      expect(
        doc,
        contains('À mon dossier:\n  Médicaments:\n    - Sertraline 50 mg (2026-10-01) — Mornings'),
      );
      expect(doc, contains('  Professionnels:\n    - Dr. Tremblay'));
      expect(doc.indexOf('À mon dossier'), lessThan(doc.indexOf('Ce que j’ai maintenu')));
    });

    testWidgets('a line linked to a record item opens Your record at it', (tester) async {
      final core = FakeCore();
      await core.addRecordItem('provider', 'Dr. Tremblay');
      final line = await core.addGuideLine('s9', 'Ask Dr. Tremblay about sleep');
      await core.setGuideLineLink(line, 'record', 'r0');
      await pumpApp(tester, core: core);
      await goTo(tester, S.placeStory);
      await tester.tap(find.byKey(const ValueKey('shelf-guide')));
      await tester.pumpAndSettle();
      await tapIn(tester, find.byKey(ValueKey('open-link-$line')));
      expect(find.text(WellnessRecord.title.en), findsWidgets);
      expect(find.byKey(const ValueKey('record-r0')), findsOneWidget);
    });

    testWidgets('gentle checks offer a kinder line and never block adding it', (tester) async {
      final core = FakeCore();
      await pumpApp(tester, core: core);
      await openGuide(tester);
      final field = find.byKey(const ValueKey('guide-add-s1'));
      await tester.enterText(field, 'I should rest more, and take my meds');
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('gentle-fg4')), findsOneWidget);
      expect(find.byKey(const ValueKey('gentle-fg7')), findsOneWidget);
      // "Keep as is" takes an offer away for this draft.
      await tester.ensureVisible(find.byKey(const ValueKey('gentle-fg7')));
      await tester.pumpAndSettle();
      await tester.tapOnText(find.textRange.ofSubstring(WellnessGuide.dismiss.en).last);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('gentle-fg7')), findsNothing);
      expect(find.byKey(const ValueKey('gentle-fg4')), findsOneWidget);
    });

    testWidgets('nine sections, nothing to complete; a line goes where it was written', (
      tester,
    ) async {
      final core = FakeCore();
      await pumpApp(tester, core: core);
      await openGuide(tester);
      expect(find.textContaining(WellnessGuide.emptyCount.en), findsOneWidget);
      expect(find.text(WellnessGuide.sectionTitles['s1']!.en), findsOneWidget);
      // The hard-day card is never shared.
      await tester.scrollUntilVisible(
        find.text(WellnessGuide.hardDayUnshared.en),
        300,
        scrollable: pageScroll(),
      );
      expect(find.text(WellnessGuide.hardDayUnshared.en), findsOneWidget);
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('guide-add-s1')),
        -300,
        scrollable: pageScroll(),
      );

      // A starter fills the field; it does not save.
      await tapIn(tester, find.text('I think best out loud.'));
      expect(core.guideLines, isEmpty);
      await tapIn(
        tester,
        find.descendant(
          of: find.byKey(const ValueKey('guide-s1')),
          matching: find.widgetWithText(FilledButton, WellnessGuide.add.en),
        ),
      );
      expect(core.guideLines.single.body, 'I think best out loud.');
      expect(core.guideLines.single.kind, 'note');
      await tester.scrollUntilVisible(
        find.textContaining(WellnessGuide.countOne.en),
        -300,
        scrollable: pageScroll(),
      );
      expect(find.textContaining(WellnessGuide.countOne.en), findsOneWidget);

      // Letting Mira read the section.
      await tapIn(
        tester,
        find.descendant(of: find.byKey(const ValueKey('guide-s1')), matching: find.byType(Switch)),
      );
      expect(core.guideShared, {'s1'});
      expect(find.text(WellnessGuide.shared.en), findsOneWidget);
    });

    testWidgets('a line asks Still true?, and removing it asks first', (tester) async {
      final core = FakeCore()
        ..guideLines.add(FakeCore.line('g1', 's2', 'reason', 'Time outside.', due: true));
      await pumpApp(tester, core: core);
      await openGuide(tester);
      final line = find.byKey(const ValueKey('guide-line-g1'));
      await tester.scrollUntilVisible(line, 300, scrollable: pageScroll());
      expect(
        find.descendant(of: line, matching: find.text(WellnessGuide.stillTrue.en)),
        findsOneWidget,
      );
      await tapIn(
        tester,
        find.descendant(of: line, matching: find.text(WellnessGuide.stillTrueYes.en)),
      );
      expect(core.guideLines.single.stillTrueDue, isFalse);

      await tapIn(tester, find.descendant(of: line, matching: find.text(WellnessGuide.remove.en)));
      expect(core.guideLines, hasLength(1)); // asked first
      await tester.tap(find.widgetWithText(FilledButton, WellnessGuide.remove.en));
      await tester.pumpAndSettle();
      expect(core.guideLines, isEmpty);
    });

    testWidgets('with day modes written, Today asks what kind of day it is', (tester) async {
      final core = FakeCore()
        ..guideLines.addAll([
          FakeCore.line('g1', 's4', 'move', 'Eat something, step outside once.', mode: 'low'),
          FakeCore.line('g2', 's4', 'move', 'The big task.', mode: 'full'),
        ]);
      await pumpApp(tester, core: core);
      expect(find.text(WellnessGuide.modeQuestion.en), findsOneWidget);
      await tapIn(tester, find.widgetWithText(ChoiceChip, WellnessGuide.modes['low']!.en));
      expect(core.checkins['2026-11-10']!.dayMode, 'low');
      // Only the member's notes for the mode they picked.
      expect(find.text('Eat something, step outside once.'), findsOneWidget);
      expect(find.text('The big task.'), findsNothing);
      // Picking it again clears it.
      await tapIn(tester, find.widgetWithText(ChoiceChip, WellnessGuide.modes['low']!.en));
      expect(core.checkins['2026-11-10']!.dayMode, isNull);
    });

    testWidgets('no day modes, no question', (tester) async {
      await pumpApp(tester);
      expect(find.text(WellnessGuide.modeQuestion.en), findsNothing);
      expect(find.byKey(const ValueKey('hard-day-link')), findsNothing);
    });

    testWidgets('the hard-day card gathers the member’s words, with 9-8-8 fixed', (tester) async {
      final core = FakeCore()
        ..guideLines.addAll([
          FakeCore.line('g1', 's6', 'letter', 'Dear me, this passes.'),
          FakeCore.line('g2', 's6', 'move', 'A blanket and soup.'),
          FakeCore.line('g3', 's7', 'note', 'Sam, for a walk.'),
        ]);
      await pumpApp(tester, core: core, language: 'fr', theme: ThemeMode.dark);
      await goTo(tester, S.placeStory, french: true);
      final link = find.byKey(const ValueKey('shelf-hard-day'));
      await scrollTo(tester, link);
      await tester.tap(link);
      await tester.pumpAndSettle();
      expect(find.text(WellnessGuide.hardDayTitle.fr), findsOneWidget);
      expect(find.text('Dear me, this passes.'), findsOneWidget);
      expect(find.text('A blanket and soup.'), findsOneWidget);
      expect(find.text('Sam, for a walk.'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('hard-day-care')),
        200,
        scrollable: pageScroll(),
      );
      expect(find.text(WellnessGuide.footerCare.fr), findsOneWidget);
      expect(find.text(WellnessCommon.disclaimer.fr), findsOneWidget);
    });

    testWidgets('a line Mira proposes is added in the member’s words', (tester) async {
      final core = FakeCore()
        ..miraProposals = const [
          MiraProposal(
            index: 0,
            kind: 'guide_line',
            content: 'Mornings are slow',
            guideSection: 's1',
            guideKind: 'note',
            status: 'pending',
          ),
        ];
      await pumpApp(tester, core: core);
      await openMiraTab(tester);
      await tester.enterText(find.byKey(const ValueKey('mira-composer')), 'Mornings');
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip(WellnessMira.send.en));
      await tester.pumpAndSettle();
      expect(find.text(WellnessGuide.proposalTitle.en), findsOneWidget);
      await tester.enterText(
        find.byKey(const ValueKey('guide-proposal-r0-0')),
        'Mornings are slow, and that is fine.',
      );
      await tester.tap(find.text(WellnessGuide.proposalAdd.en));
      await tester.pumpAndSettle();
      final added = core.guideLines.single;
      expect(
        (added.section, added.source, added.body),
        ('s1', 'mira_proposed', 'Mornings are slow, and that is fine.'),
      );
      expect(find.text(WellnessGuide.proposalAdded.en), findsOneWidget);
    });
  });

  group('arriving, pauses, practices and paths', () {
    Future<void> tapIn(WidgetTester tester, Finder f) async {
      await scrollTo(tester, f);
      await tester.tap(f);
      await tester.pumpAndSettle();
    }

    testWidgets('a pause: breathe counts six slow breaths; ground walks five senses', (
      tester,
    ) async {
      await pumpApp(tester);
      await tapIn(tester, find.text(WellnessArrival.takePause.en));
      expect(find.byKey(const ValueKey('pause-safety')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('pause-breathe')));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text(WellnessPause.breatheIn.en), findsOneWidget);
      expect(find.text('Breath 1 of 6'), findsOneWidget);
      await tester.tap(find.byTooltip(WellnessPause.back.en));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('pause-ground')));
      await tester.pumpAndSettle();
      for (var i = 0; i < 5; i++) {
        await tester.tap(find.text(WellnessPause.next.en));
        await tester.pumpAndSettle();
      }
      expect(find.text(WellnessPause.done['ground']!.en), findsOneWidget);
      await tester.tap(find.text(WellnessPause.finish.en));
      await tester.pumpAndSettle();
      expect(find.text(WellnessPause.title.en), findsNothing);
    });

    testWidgets('after a heavy day the thanks offers a slow minute', (tester) async {
      await pumpApp(tester);
      await tapIn(tester, find.text('Struggling'));
      await tapIn(tester, find.widgetWithText(FilledButton, WellnessToday.save.en));
      await tapIn(tester, find.byKey(const ValueKey('slow-minute')));
      expect(find.text(WellnessPause.titles['breathe']!.en), findsOneWidget);
    });

    testWidgets('a guided practice: steps, notes where they help, an optional line', (
      tester,
    ) async {
      final core = FakeCore();
      await pumpApp(tester, core: core);
      await openMiraTab(tester);
      await openMiraMenu(tester);
      await tester.tap(find.byKey(const ValueKey('mira-practices')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('exercise-wind-down')));
      await tester.pumpAndSettle();
      expect(find.text('Dim the lights.'), findsOneWidget);
      expect(find.byKey(const ValueKey('exercise-note-0')), findsNothing);
      await tester.tap(find.text(WellnessExercise.next.en));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const ValueKey('exercise-note-1')), 'Tea.');
      await tester.tap(find.text(WellnessExercise.last.en));
      await tester.pumpAndSettle();
      expect(find.text(WellnessExercise.complete.en), findsOneWidget);
      await tester.tap(find.text(WellnessExercise.done.en));
      await tester.pumpAndSettle();
      final (answers, _) = core.finished['run0']!;
      expect(answers.last.note, 'Tea.');
    });

    testWidgets('a path: start one, check steps as they happen, finished to revisit', (
      tester,
    ) async {
      final core = FakeCore();
      await pumpApp(tester, core: core);
      await goTo(tester, S.placeStory);
      await tapIn(tester, find.widgetWithText(FilledButton, WellnessPaths.start.en));
      expect(core.enrollments.single.status, 'active');
      await tapIn(tester, find.byKey(const ValueKey('path-step-1')));
      await tapIn(tester, find.byKey(const ValueKey('path-step-2')));
      expect(core.enrollments.single.status, 'finished');
      expect(find.textContaining(WellnessPaths.finished.en), findsOneWidget);
      expect(find.text(WellnessPaths.leave.en), findsNothing);
    });
  });

  group('the four places (ADR-0007)', () {
    const matrix = [
      (phone, 'en', false),
      (phone, 'en', true),
      (phone, 'fr', false),
      (phone, 'fr', true),
      (laptop, 'en', false),
      (laptop, 'en', true),
      (laptop, 'fr', false),
      (laptop, 'fr', true),
    ];
    String tag(Size size, String lang, bool dark) =>
        '${size == phone ? 'phone' : 'laptop'}/$lang/${dark ? 'dark' : 'light'}';

    for (final (size, lang, dark) in matrix) {
      testWidgets('Home, Talk, Story and You, each in its place (${tag(size, lang, dark)})', (
        tester,
      ) async {
        final fr = lang == 'fr';
        String say(Msg m) => fr ? m.fr : m.en;
        final core = FakeCore()
          ..me = const CommunityMe(
            handle: 'quiet river',
            handleStatus: 'active',
            tier: 'new',
            suspended: false,
            joined: [],
          )
          ..posts.add(FakeCore.postOf('c0', 'A long walk helped.'));
        await pumpApp(
          tester,
          core: core,
          size: size,
          language: lang,
          theme: dark ? ThemeMode.dark : ThemeMode.light,
        );
        // The four, labelled, in order, and no badge on any of them.
        for (final m in [S.placeHome, S.placeStory, S.placeMira, S.placeTalk, S.placeCircles]) {
          expect(find.text(say(m)), findsWidgets);
        }
        expect(find.byType(Badge), findsNothing);
        if (size == laptop) {
          expect(find.byType(NavigationRail), findsOneWidget);
        } else {
          expect(find.byType(NavigationBar), findsOneWidget);
        }
        // Circles: the rooms, then the end.
        await goTo(tester, S.placeCircles, french: fr);
        await scrollTo(tester, find.text('A long walk helped.'));
        await scrollTo(tester, find.text(say(S.caughtUp)));
        // Talk: Mira pinned first, the inbox under her.
        await goTo(tester, S.placeTalk, french: fr);
        expect(find.byKey(const ValueKey('talk-mira')), findsOneWidget);
        expect(find.text(say(WellnessCommunity.noteThreads)), findsOneWidget);
        // Story: only theirs, said once; the shelves.
        await goTo(tester, S.placeStory, french: fr);
        expect(find.text(say(S.storyPrivate)), findsOneWidget);
        for (final k in ['memories', 'guide', 'record', 'library']) {
          expect(find.byKey(ValueKey('shelf-$k')), findsOneWidget);
        }
        // You, from Home's header: the two faces, never mixed.
        await goTo(tester, S.placeHome, french: fr);
        await goTo(tester, WellnessCommon.you, french: fr);
        expect(find.byKey(const ValueKey('face-private')), findsOneWidget);
        expect(
          find.descendant(
            of: find.byKey(const ValueKey('face-shared')),
            matching: find.text('quiet river'),
          ),
          findsOneWidget,
        );
      });
    }

    testWidgets('Mira opens in Talk, from anywhere, above the inbox', (tester) async {
      final (vault, _) = await pumpApp(tester);
      vault.mira.open();
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('mira-composer')), findsOneWidget);
      // Back goes to her corner, then Home.
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('mira-corner')), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('feed-for-you')), findsOneWidget);
      // Asked again while open: still one Mira, not two.
      vault.mira.open();
      await tester.pumpAndSettle();
      vault.mira.open();
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('mira-composer')), findsOneWidget);
    });

    // S4: Mira prominent in Talk — her figure, her last line and a
    // voice-call button on her pinned row; her starters and her figure
    // beside the greeting; still no fifth place.
    FakeSpeechDevice s4device() {
      final d = FakeSpeechDevice(hasVoice: true);
      speechDevice = d;
      addTearDown(() => speechDevice = const SpeechDevice());
      return d;
    }

    for (final (size, lang, dark) in matrix) {
      testWidgets(
        'Talk pins Mira with her figure, her last line, a call (${tag(size, lang, dark)})',
        (tester) async {
          final fr = lang == 'fr';
          s4device();
          final core = FakeCore()
            ..miraLog.add(
              MiraMessage(
                imageCount: 0,
                id: 'r0',
                role: 'mira',
                content: 'Noted. Walks help you.',
                createdAt: '2026-11-10T09:00:30Z',
                proposals: const [],
                sources: const [],
              ),
            );
          await pumpApp(
            tester,
            core: core,
            size: size,
            language: lang,
            theme: dark ? ThemeMode.dark : ThemeMode.light,
          );
          await goTo(tester, S.placeTalk, french: fr);
          // Her figure, close, in her row — not the sparkles mark.
          expect(find.byKey(const ValueKey('talk-mira-figure')), findsOneWidget);
          expect(
            tester
                .widget<MiraFigure>(
                  find.descendant(
                    of: find.byKey(const ValueKey('talk-mira-figure')),
                    matching: find.byType(MiraFigure),
                  ),
                )
                .controller
                .view,
            MiraView.close,
          );
          // Her last line, in her row (the pane shows it too, on a wide
          // window — the row's own copy is the one pinned here).
          expect(
            find.descendant(
              of: find.byKey(const ValueKey('talk-mira')),
              matching: find.text('Noted. Walks help you.'),
            ),
            findsOneWidget,
          );
          // The voice-call button, beside her.
          expect(find.byKey(const ValueKey('talk-mira-call')), findsOneWidget);
          // Five places (ADR-0010): Home, Journey, Mira, Listeners, Circles.
          if (size == laptop) {
            expect(
              tester.widget<NavigationRail>(find.byType(NavigationRail)).destinations,
              hasLength(5),
            );
          } else {
            expect(
              tester.widget<NavigationBar>(find.byType(NavigationBar)).destinations,
              hasLength(5),
            );
          }
        },
      );

      testWidgets('no last line yet: her row says Talk with Mira (${tag(size, lang, dark)})', (
        tester,
      ) async {
        final fr = lang == 'fr';
        s4device();
        await pumpApp(
          tester,
          size: size,
          language: lang,
          theme: dark ? ThemeMode.dark : ThemeMode.light,
        );
        await goTo(tester, S.placeTalk, french: fr);
        expect(find.byKey(const ValueKey('talk-mira-figure')), findsOneWidget);
        expect(
          find.descendant(
            of: find.byKey(const ValueKey('talk-mira')),
            matching: find.text(
              fr ? WellnessCommon.talkWithMira.fr : WellnessCommon.talkWithMira.en,
            ),
          ),
          findsOneWidget,
        );
        expect(find.byKey(const ValueKey('talk-mira-call')), findsOneWidget);
      });

      testWidgets('her starters are reachable from Talk (${tag(size, lang, dark)})', (
        tester,
      ) async {
        final fr = lang == 'fr';
        await pumpApp(
          tester,
          size: size,
          language: lang,
          theme: dark ? ThemeMode.dark : ThemeMode.light,
        );
        await goTo(tester, S.placeTalk, french: fr);
        if (size != laptop) {
          // A phone opens her conversation from the row.
          await tester.tap(find.byKey(const ValueKey('talk-mira')));
          await tester.pumpAndSettle();
        }
        // On a wide window she is already open beside the inbox.
        for (final seed in [WellnessMira.seedDay, WellnessMira.seedLog, WellnessMira.seedExplain]) {
          expect(find.text(fr ? seed.fr : seed.en), findsOneWidget);
        }
      });
    }

    testWidgets('no voice on the device, no call from her row', (tester) async {
      final d = FakeSpeechDevice(hasVoice: false);
      speechDevice = d;
      addTearDown(() => speechDevice = const SpeechDevice());
      await pumpApp(tester);
      await goTo(tester, S.placeTalk);
      expect(find.byKey(const ValueKey('talk-mira')), findsOneWidget);
      expect(find.byKey(const ValueKey('talk-mira-call')), findsNothing);
    });

    testWidgets('in the preview, her row keeps the sparkles mark and no call', (tester) async {
      await pumpApp(tester, preview: true);
      expect(find.byKey(const ValueKey('mira-figure-arrival')), findsNothing);
      await goTo(tester, S.placeTalk);
      expect(find.byKey(const ValueKey('talk-mira')), findsOneWidget);
      expect(find.byKey(const ValueKey('talk-mira-figure')), findsNothing);
      expect(find.byKey(const ValueKey('talk-mira-call')), findsNothing);
    });

    for (final (size, language) in [(phone, 'en'), (laptop, 'fr')]) {
      testWidgets('a voice call starts from her row in Talk ($language)', (tester) async {
        final fr = language == 'fr';
        s4device();
        await pumpApp(tester, size: size, language: language);
        await goTo(tester, S.placeTalk, french: fr);
        await tester.tap(find.byKey(const ValueKey('talk-mira-call')));
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('call-strip')), findsOneWidget);
        expect(find.byKey(const ValueKey('mira-composer')), findsNothing);
        // Ending the call ends it: no restart from the same ask.
        await tester.tap(find.byKey(const ValueKey('call-end')));
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('call-strip')), findsNothing);
      });
    }

    const desktop = Size(1600, 1000);
    FakeCore withThread() => FakeCore()
      ..me = const CommunityMe(
        handle: 'quiet river',
        handleStatus: 'active',
        tier: 'established',
        suspended: false,
        joined: [],
      )
      ..inbox = NotesInbox(
        incoming: const [],
        sent: const [],
        threads: const [NoteThread(id: 't1', otherHandle: 'sam', lastFromThem: true)],
        blocked: const [],
      )
      ..noteLog.add(
        const NoteMessage(
          id: 'n0',
          handleText: 'sam',
          body: 'Thinking of you today.',
          status: 'published',
          mine: false,
          createdAt: '2026-11-10T09:00:00Z',
        ),
      );

    testWidgets('on a desktop window, Talk is the inbox beside the open conversation', (
      tester,
    ) async {
      final (vault, _) = await pumpApp(tester, core: withThread(), size: desktop);
      await goTo(tester, S.placeTalk);
      expect(find.byKey(const ValueKey('talk-two-panes')), findsOneWidget);
      // Mira is open beside the inbox until another conversation is.
      expect(find.byKey(const ValueKey('mira-composer')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('thread-t1')));
      await tester.pumpAndSettle();
      expect(find.text('Thinking of you today.'), findsOneWidget);
      // The thread opened in the pane, not as a page over the inbox.
      expect(find.byKey(const ValueKey('talk-mira')), findsOneWidget);
      expect(find.byKey(const ValueKey('mira-composer')), findsNothing);
      // Mira asked for from anywhere comes back to the pane.
      await goTo(tester, S.placeHome);
      vault.mira.open();
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('mira-composer')), findsOneWidget);
      expect(find.text('Thinking of you today.'), findsNothing);
      // She opened in her own place, not in the inbox's pane.
      expect(find.byKey(const ValueKey('thread-t1')), findsNothing);
    });

    testWidgets('below a desktop width, Talk stays one column and a thread is a page', (
      tester,
    ) async {
      await pumpApp(tester, core: withThread(), size: const Size(1000, 800));
      await goTo(tester, S.placeTalk);
      expect(find.byKey(const ValueKey('talk-two-panes')), findsNothing);
      await tester.tap(find.byKey(const ValueKey('thread-t1')));
      await tester.pumpAndSettle();
      expect(find.text('Thinking of you today.'), findsOneWidget);
      expect(find.byKey(const ValueKey('talk-mira')), findsNothing);
    });

    testWidgets('on a big screen, a page keeps one reading column', (tester) async {
      await pumpApp(tester, size: const Size(2400, 1300));
      await goTo(tester, S.placeStory);
      await tester.tap(find.byKey(const ValueKey('shelf-library')));
      await tester.pumpAndSettle();
      final page = tester.getSize(find.byType(ListView).last);
      expect(page.width, lessThanOrEqualTo(wellnessReadingColumn));
    });

    testWidgets('every place holds its column on a 2560 desktop', (tester) async {
      await pumpApp(tester, core: withThread(), size: const Size(2560, 1440));
      for (final place in [
        S.placeTalk,
        S.placeStory,
        S.placeMira,
        S.placeCircles,
        S.placeHome,
        WellnessCommon.you,
      ]) {
        await goTo(tester, place);
        expect(tester.takeException(), isNull);
      }
      // Story's shelves sit three across inside the column.
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      await goTo(tester, S.placeStory);
      final shelf = tester.getSize(find.byKey(const ValueKey('shelf-memories')));
      expect(shelf.width * 3, lessThanOrEqualTo(wellnessReadingColumn));
    });

    testWidgets(
      'Story’s Add asks what: a page opens Your days’ composer, the others their screens',
      (tester) async {
        await pumpApp(tester);
        await goTo(tester, S.placeStory);
        await tester.tap(find.byKey(const ValueKey('story-add')));
        await tester.pumpAndSettle();
        expect(find.text(S.storyAddWhat.en), findsOneWidget);
        await tester.tap(find.byKey(const ValueKey('story-add-page')));
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('entry-field')).hitTestable(), findsOneWidget);

        await tester.tap(find.byKey(const ValueKey('story-add')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('story-add-record')));
        await tester.pumpAndSettle();
        expect(find.text(WellnessRecord.title.en), findsWidgets);
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const ValueKey('story-add')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('story-add-guide')));
        await tester.pumpAndSettle();
        expect(find.text(WellnessGuide.title.en), findsWidgets);
      },
    );

    testWidgets('in the preview, Story has no Add', (tester) async {
      await pumpApp(tester, core: FakeCore()..email = null, preview: true);
      await goTo(tester, S.placeStory);
      expect(find.byKey(const ValueKey('story-add')), findsNothing);
    });

    testWidgets('a new post comes in at the top, or waits as “New posts” while reading below', (
      tester,
    ) async {
      // Enough posts that the stream is taller than the screen.
      final core = withThread()
        ..posts.addAll([
          for (var i = 0; i < 6; i++)
            FakeCore.postOf(
              'old$i',
              'An earlier post, number $i, long enough to take a few lines on a phone.',
              createdAt: '2026-11-17T0$i:00:00Z',
            ),
        ]);
      await pumpApp(tester, core: core);
      await goTo(tester, S.placeCircles);
      await scrollTo(tester, find.byKey(const ValueKey('stream-posts-cap')));
      await tester.tap(find.byKey(const ValueKey('stream-posts-cap')));
      await tester.pumpAndSettle();

      // The stream's top on screen: the post comes in where it belongs.
      await scrollTo(tester, find.byKey(const ValueKey('community-stream')));
      final live = core.live['space:${FakeCore.square.id}']!;
      core.posts.add(
        FakeCore.postOf('c1', 'Arrived at the top.', createdAt: '2026-11-17T09:00:00Z'),
      );
      live.add(LiveEvent.changed);
      await tester.pumpAndSettle();
      expect(find.text('Arrived at the top.'), findsOneWidget);
      expect(find.byKey(const ValueKey('stream-new')), findsNothing);

      // Reading further down: the page stays put, and a quiet line waits.
      // To the end, then back a little, so the stream's tail is on screen.
      await scrollTo(tester, find.byKey(const ValueKey('caught-up')));
      await tester.drag(find.byType(Scrollable).first, const Offset(0, 240));
      await tester.pumpAndSettle();
      final before = tester.getTopLeft(find.byKey(const ValueKey('caught-up'))).dy;
      core.posts.add(
        FakeCore.postOf('c2', 'Arrived while reading.', createdAt: '2026-11-17T10:00:00Z'),
      );
      live.add(LiveEvent.changed);
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(find.byKey(const ValueKey('caught-up'))).dy, before);
      expect(find.text('Arrived while reading.'), findsNothing);
      // The line floats at the top, over the page.
      await tester.tap(find.byKey(const ValueKey('stream-new')));
      await tester.pumpAndSettle();
      expect(find.text('Arrived while reading.'), findsOneWidget);
      expect(find.byKey(const ValueKey('stream-new')), findsNothing);
    });

    testWidgets('Ctrl+1 to Ctrl+5 switch places on a keyboard', (tester) async {
      await pumpApp(tester, size: laptop);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.digit2);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('shelf-memories')), findsOneWidget);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.digit1);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('shelf-memories')), findsNothing);
      expect(find.byKey(const ValueKey('feed-for-you')), findsOneWidget);
    });
  });

  group('the community', () {
    Future<void> openCommunity(WidgetTester tester) async {
      await openRooms(tester);
    }

    testWidgets('a handle comes first, under the community rules', (tester) async {
      final core = FakeCore();
      await pumpApp(tester, core: core);
      await openCommunity(tester);
      expect(find.text(WellnessCommunity.joinTitle.en), findsOneWidget);
      await tester.enterText(find.byKey(const ValueKey('handle-field')), 'taken');
      await tester.pumpAndSettle();
      final join = find.widgetWithText(FilledButton, WellnessCommunity.joinCta.en);
      expect(tester.widget<FilledButton>(join).onPressed, isNull); // rules not read yet
      await tester.tap(find.byKey(const ValueKey('rules-check')));
      await tester.pumpAndSettle();
      expect(tester.widget<FilledButton>(join).onPressed, isNull); // adult declaration not made yet
      await tester.tap(find.byKey(const ValueKey('adult-check')));
      await tester.pumpAndSettle();
      await tester.tap(join);
      await tester.pumpAndSettle();
      expect(find.text(WellnessCommunity.handleTaken.en), findsOneWidget);
      await tester.enterText(find.byKey(const ValueKey('handle-field')), 'quiet river');
      await tester.tap(join);
      await tester.pumpAndSettle();
      expect(find.text(WellnessCommunity.rooms.en), findsOneWidget);
      expect(find.byKey(const ValueKey('room-open-floor')), findsOneWidget);
    });

    testWidgets('a beta handle made before the adult declaration is affirmed, not duplicated', (
      tester,
    ) async {
      final core = FakeCore()
        ..me = const CommunityMe(
          handle: 'quiet river',
          handleStatus: 'adult_required',
          tier: 'new',
          suspended: false,
          joined: [],
        );
      await pumpApp(tester, core: core);
      await openCommunity(tester);
      expect(find.textContaining(WellnessCommunity.status['adult_required']!.en), findsOneWidget);
      final field = tester.widget<TextField>(find.byKey(const ValueKey('handle-field')));
      expect(field.controller!.text, 'quiet river');
      await tester.tap(find.byKey(const ValueKey('rules-check')));
      await tester.tap(find.byKey(const ValueKey('adult-check')));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, WellnessCommunity.joinCta.en));
      await tester.pumpAndSettle();
      expect(core.me.handleStatus, 'active');
      expect(find.text(WellnessCommunity.rooms.en), findsOneWidget);
    });

    testWidgets('a post: published, not posted with its reason, or met with support', (
      tester,
    ) async {
      final core = FakeCore()
        ..me = const CommunityMe(
          handle: 'quiet river',
          handleStatus: 'active',
          tier: 'new',
          suspended: false,
          joined: [],
        )
        ..posts.add(FakeCore.postOf('c0', 'Hello from Sam.'));
      await pumpApp(tester, core: core);
      await openCommunity(tester);
      await tester.tap(find.byKey(const ValueKey('room-open-floor')));
      await tester.pumpAndSettle();
      expect(find.text('Hello from Sam.'), findsOneWidget);

      await tester.enterText(find.byKey(const ValueKey('community-composer')), 'A small win.');
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, WellnessCommunity.post.en));
      await tester.pumpAndSettle();
      expect(find.text('A small win.'), findsOneWidget);
      expect(find.textContaining(WellnessCommunity.you.en), findsWidgets);

      core.nextOutcome = const PostOutcome(
        status: 'rejected',
        reason: 'This didn’t fit this space.',
        crisis: false,
      );
      await tester.enterText(find.byKey(const ValueKey('community-composer')), 'Buy now');
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, WellnessCommunity.post.en));
      await tester.pumpAndSettle();
      expect(find.text('This didn’t fit this space.'), findsOneWidget);

      core.nextOutcome = const PostOutcome(status: 'held', postId: 'c9', crisis: true);
      await tester.enterText(find.byKey(const ValueKey('community-composer')), 'Heavy words');
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, WellnessCommunity.post.en));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('support-card')), findsOneWidget);
      expect(find.text(WellnessCommunity.supportBody.en), findsOneWidget);
      // Support, never a refusal: no reason line under it.
      expect(find.byKey(const ValueKey('post-problem')), findsNothing);
      await tester.tap(find.text(WellnessCommunity.supportMira.en));
      await tester.pumpAndSettle();
      expect(find.text(WellnessMira.presence.en), findsOneWidget);
    });

    testWidgets('Bot replies can be turned off, and the choice is the core’s', (tester) async {
      final core = FakeCore()
        ..me = const CommunityMe(
          handle: 'quiet river',
          handleStatus: 'active',
          tier: 'new',
          suspended: false,
          joined: [],
        );
      await pumpApp(tester, core: core);
      await openCommunity(tester);
      final settings = find.byKey(const ValueKey('circles-settings-toggle'));
      await scrollTo(tester, settings);
      await tester.tap(settings);
      await tester.pumpAndSettle();
      final bots = find.byKey(const ValueKey('bots-switch'));
      await tester.scrollUntilVisible(bots, 200, scrollable: find.byType(Scrollable).first);
      expect(tester.widget<SwitchListTile>(bots).value, isTrue);
      await tester.tap(bots);
      await tester.pumpAndSettle();
      expect(core.botsHidden, isTrue);
      expect(tester.widget<SwitchListTile>(bots).value, isFalse);
    });

    testWidgets('reporting someone else’s post', (tester) async {
      final core = FakeCore()
        ..me = const CommunityMe(
          handle: 'quiet river',
          handleStatus: 'active',
          tier: 'new',
          suspended: false,
          joined: [],
        )
        ..posts.add(FakeCore.postOf('c0', 'Something unkind.'));
      await pumpApp(tester, core: core);
      await openCommunity(tester);
      await tester.tap(find.byKey(const ValueKey('room-open-floor')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('overflow-c0')));
      await tester.pumpAndSettle();
      await tester.tap(find.text(WellnessCommunity.report.en).hitTestable().last);
      await tester.pumpAndSettle();
      await tester.tap(find.text(WellnessCommunity.reportReasons['abuse']!.en));
      await tester.tap(find.text(WellnessCommunity.reportSend.en));
      await tester.pumpAndSettle();
      expect(core.reports, [('c0', 'abuse')]);
      expect(find.text(WellnessCommunity.reportSent.en), findsOneWidget);
    });
  });

  group('community: search, sharing, notes, photos; and the library', () {
    const active = CommunityMe(
      handle: 'quiet river',
      handleStatus: 'active',
      tier: 'established',
      suspended: false,
      joined: [],
    );

    Future<void> openRoom(WidgetTester tester) async {
      await openRooms(tester);
      await tester.tap(find.byKey(const ValueKey('room-open-floor')));
      await tester.pumpAndSettle();
    }

    testWidgets('a busy room can be searched', (tester) async {
      final core = FakeCore()
        ..me = active
        ..posts.addAll([
          for (var i = 0; i < 8; i++)
            FakeCore.postOf('c$i', i == 3 ? 'A long walk helped.' : 'Hello $i'),
        ]);
      await pumpApp(tester, core: core);
      await openRoom(tester);
      await tester.enterText(find.byKey(const ValueKey('room-search')), 'walk');
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('found-c3')), findsOneWidget);
      await tester.enterText(find.byKey(const ValueKey('room-search')), 'zebra');
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pumpAndSettle();
      expect(find.text(WellnessCommunity.searchNone.en), findsOneWidget);
    });

    testWidgets('a room asks for its older page by the composite thread cursor', (tester) async {
      const stamp = '2026-12-19T00:00:00Z';
      final core = FakeCore()
        ..me = active
        ..posts.addAll([
          for (var i = 30; i >= 0; i--)
            FakeCore.postOf(
              'c${i.toString().padLeft(2, '0')}',
              'Room thread $i',
              publishedAt: stamp,
            ),
        ]);
      await pumpApp(tester, core: core);
      await openRoom(tester);

      final older = find.text(WellnessCommunity.older.en);
      await scrollTo(tester, older);
      await tester.tap(older);
      await tester.pumpAndSettle();

      expect(core.threadBefores.last, '$stamp|c01|false');
      final cap = find.byKey(const ValueKey('room-threads-cap'));
      await scrollTo(tester, cap);
      await tester.tap(cap);
      await tester.pumpAndSettle();
      await scrollTo(tester, find.text('Room thread 0'));
      expect(find.text('Room thread 0'), findsOneWidget);
    });

    testWidgets('a room keeps pinned overflow visible in its older-page cursor', (tester) async {
      const stamp = '2026-12-19T00:00:00Z';
      final core = FakeCore()
        ..me = active
        ..posts.addAll([
          for (var i = 30; i >= 0; i--)
            FakeCore.postOf(
              'c${i.toString().padLeft(2, '0')}',
              'Pinned room thread $i',
              publishedAt: stamp,
              pinned: true,
            ),
        ]);
      await pumpApp(tester, core: core);
      await openRoom(tester);

      final older = find.text(WellnessCommunity.older.en);
      await scrollTo(tester, older);
      await tester.tap(older);
      await tester.pumpAndSettle();

      expect(core.threadBefores.last, '$stamp|c01|true');
    });

    testWidgets('a room keeps unpublished overflow visible in its older-page cursor', (
      tester,
    ) async {
      final core = FakeCore()
        ..me = active
        ..posts.addAll([
          for (var i = 30; i >= 0; i--)
            FakeCore.postOf(
              'c${i.toString().padLeft(2, '0')}',
              'Held room thread $i',
              status: 'held',
              mine: true,
            ),
        ]);
      await pumpApp(tester, core: core);
      await openRoom(tester);

      final older = find.text(WellnessCommunity.older.en);
      await scrollTo(tester, older);
      await tester.tap(older);
      await tester.pumpAndSettle();

      expect(core.threadBefores.last, '|c01|false');
    });

    testWidgets('a check-in note can also go to the square, never by default', (tester) async {
      final core = FakeCore()..me = active;
      await pumpApp(tester, core: core);
      await tester.enterText(find.byKey(const ValueKey('checkin-note')), 'A calm morning.');
      await tester.pumpAndSettle();
      final share = find.byKey(const ValueKey('share-to-square'));
      await scrollTo(tester, share);
      expect(tester.widget<SwitchListTile>(share).value, isFalse);
      await tester.tap(share);
      await tester.pumpAndSettle();
      final save = find.widgetWithText(FilledButton, WellnessToday.save.en);
      await scrollTo(tester, save);
      await tester.tap(save);
      await tester.pumpAndSettle();
      expect(core.shared, ['A calm morning.']);
      expect(find.text(WellnessCommunity.sharePublished.en), findsOneWidget);
      // Never remembered: the switch is off again.
      expect(tester.widget<SwitchListTile>(share).value, isFalse);
    });

    testWidgets('without a handle the check-in offers no sharing', (tester) async {
      await pumpApp(tester);
      expect(find.byKey(const ValueKey('share-to-square')), findsNothing);
    });

    testWidgets('notes: a request answered, a conversation, a block', (tester) async {
      final core = FakeCore()
        ..me = active
        ..inbox = NotesInbox(
          incoming: const [
            NoteRequest(
              id: 'q1',
              senderHandle: 'sam',
              body: 'Your post stayed with me.',
              status: 'pending',
              createdAt: '2026-11-10T09:00:00Z',
            ),
          ],
          sent: const [],
          threads: const [],
          blocked: const [],
        );
      await pumpApp(tester, core: core);
      await goTo(tester, S.placeTalk);
      expect(find.text('sam would like to write to you'), findsOneWidget);
      await tester.tap(find.text(WellnessCommunity.noteAccept.en));
      await tester.pumpAndSettle();
      expect(core.responses, [('q1', true)]);
      expect(find.text('with sam'), findsOneWidget);
      await tester.enterText(find.byKey(const ValueKey('note-composer')), 'Thank you.');
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip(WellnessCommunity.noteSend.en));
      await tester.pumpAndSettle();
      expect(find.text('Thank you.'), findsOneWidget);
      await tester.tap(find.text('Block sam').first);
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Block sam'));
      await tester.pumpAndSettle();
      expect(core.blocked, isTrue);
      expect(find.byKey(const ValueKey('note-composer')), findsNothing);
    });

    testWidgets('a private note request from a post, for established members', (tester) async {
      final core = FakeCore()
        ..me = active
        ..posts.add(FakeCore.postOf('c0', 'Small win today.'));
      await pumpApp(tester, core: core);
      await openRoom(tester);
      await tapPostMenu(tester, 'c0', 'note');
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const ValueKey('note-request-field')), 'Same here.');
      await tester.pump();
      await tester.tap(find.text(WellnessCommunity.noteSend.en));
      await tester.pumpAndSettle();
      expect(core.requested, ['Same here.']);
      expect(find.text(WellnessCommunity.noteSentPending.en), findsOneWidget);
    });

    testWidgets('a new member sees no private-note button', (tester) async {
      final core = FakeCore()
        ..me = const CommunityMe(
          handle: 'new one',
          handleStatus: 'active',
          tier: 'new',
          suspended: false,
          joined: [],
        )
        ..posts.add(FakeCore.postOf('c0', 'Hello.'));
      await pumpApp(tester, core: core);
      await openRoom(tester);
      await tester.tap(find.byKey(const ValueKey('overflow-c0')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('note-c0')), findsNothing);
      // The report and mute are still a new member's to use.
      expect(find.byKey(const ValueKey('report-c0')), findsOneWidget);
      await tester.tapAt(Offset.zero);
      await tester.pumpAndSettle();
    });

    testWidgets('a room and a conversation fetch again when the channel says so', (tester) async {
      final core = FakeCore()
        ..me = active
        ..posts.add(FakeCore.postOf('c0', 'Hello.'));
      await pumpApp(tester, core: core);
      await openRoom(tester);
      final room = core.live.entries.singleWhere((e) => e.key.startsWith('space:')).value;
      room.add(LiveEvent.live);
      core.posts.add(FakeCore.postOf('c1', 'Just arrived.'));
      expect(find.text('Just arrived.'), findsNothing);
      room.add(LiveEvent.changed);
      await tester.pumpAndSettle();
      expect(find.text('Just arrived.'), findsOneWidget);
      // The channel ends: the room keeps its 45 s poll and tries again.
      room.add(LiveEvent.ended);
      await tester.pumpAndSettle();
      core.posts.add(FakeCore.postOf('c2', 'By the poll.'));
      await tester.pump(const Duration(seconds: 46));
      await tester.pumpAndSettle();
      expect(find.text('By the poll.'), findsOneWidget);
      expect(core.live.keys.where((k) => k.startsWith('space:')), hasLength(1));
    });

    testWidgets('an own post can be edited; the server decides again', (tester) async {
      final core = FakeCore()
        ..me = active
        ..posts.add(FakeCore.postOf('c0', 'First words.', mine: true));
      await pumpApp(tester, core: core);
      await openRoom(tester);
      await tapPostMenu(tester, 'c0', 'edit');
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const ValueKey('edit-body')), 'Better words.');
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('edit-save')));
      await tester.pumpAndSettle();
      expect(core.edits, [('c0', 'Better words.')]);
      expect(find.text('Better words.'), findsOneWidget);

      core.editFailure = const Failure(kind: FailureKind.rejected, code: 'not_editable');
      await tapPostMenu(tester, 'c0', 'edit');
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const ValueKey('edit-body')), 'Again.');
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('edit-save')));
      await tester.pumpAndSettle();
      expect(find.text(WellnessCommunity.errNotEditable.en), findsOneWidget);
    });

    testWidgets('a removed post can be appealed, once', (tester) async {
      final core = FakeCore()
        ..me = active
        ..posts.add(FakeCore.postOf('c0', 'Taken down.', mine: true, status: 'removed'));
      await pumpApp(tester, core: core);
      await openRoom(tester);
      await tester.tap(find.byKey(const ValueKey('appeal-c0')));
      await tester.pumpAndSettle();
      expect(core.appeals, [('post', 'c0')]);
      expect(find.byKey(const ValueKey('appealed-c0')), findsOneWidget);
      expect(find.byKey(const ValueKey('appeal-c0')), findsNothing);
    });

    testWidgets('a note thread pages its earlier messages', (tester) async {
      final core = FakeCore()
        ..me = active
        ..noteHasMore = true
        ..inbox = NotesInbox(
          incoming: const [],
          sent: const [],
          threads: const [NoteThread(id: 't1', otherHandle: 'sam', lastFromThem: true)],
          blocked: const [],
        )
        ..noteLog.add(
          const NoteMessage(
            id: '00000000-0000-4000-8000-000000000001',
            handleText: 'quiet river',
            body: 'The newest note.',
            status: 'published',
            mine: true,
            createdAt: '2026-11-10T09:01:00Z',
          ),
        )
        ..earlierNoteLog.add(
          const NoteMessage(
            id: 'n0',
            handleText: 'sam',
            body: 'The earlier note.',
            status: 'published',
            mine: false,
            createdAt: '2026-11-10T09:00:00Z',
          ),
        );
      await pumpApp(tester, core: core, language: 'fr');
      await goTo(tester, S.placeTalk);
      await tester.tap(find.byKey(const ValueKey('thread-t1')));
      await tester.pumpAndSettle();

      expect(find.text('The newest note.'), findsOneWidget);
      expect(find.text('The earlier note.'), findsNothing);
      expect(find.text('Afficher les messages précédents'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('note-earlier')));
      await tester.pumpAndSettle();

      expect(core.noteBefores, ['', '2026-11-10T09:01:00Z|00000000-0000-4000-8000-000000000001']);
      expect(find.text('The earlier note.'), findsOneWidget);
      expect(find.text('The newest note.'), findsOneWidget);
      expect(find.byKey(const ValueKey('note-earlier')), findsNothing);

      core.noteLog.insert(0, core.earlierNoteLog.first);
      core.live['note_thread:t1']!.add(LiveEvent.changed);
      await tester.pumpAndSettle();
      expect(find.text('The earlier note.'), findsOneWidget);
      expect(find.text('The newest note.'), findsOneWidget);
      expect(find.byKey(const ValueKey('note-earlier')), findsNothing);
    });

    testWidgets('a held earlier note page overlapping a refresh is shown once', (tester) async {
      const newestId = '00000000-0000-4000-8000-000000000003';
      NoteMessage message(String id, String body, String createdAt, {bool mine = false}) =>
          NoteMessage(
            id: id,
            handleText: mine ? 'quiet river' : 'sam',
            body: body,
            status: 'published',
            mine: mine,
            createdAt: createdAt,
          );
      final older = message('n0', 'The older note.', '2026-11-10T09:00:00Z');
      final overlap = message('n1', 'The overlapping note.', '2026-11-10T09:01:00Z');
      final newest = message(
        newestId,
        'The newest overlapping note.',
        '2026-11-10T09:02:00Z',
        mine: true,
      );
      final core = FakeCore()
        ..me = active
        ..noteHasMore = true
        ..inbox = NotesInbox(
          incoming: const [],
          sent: const [],
          threads: const [NoteThread(id: 't1', otherHandle: 'sam', lastFromThem: true)],
          blocked: const [],
        )
        ..noteLog.add(newest);
      await pumpApp(tester, core: core);
      await goTo(tester, S.placeTalk);
      await tester.tap(find.byKey(const ValueKey('thread-t1')));
      await tester.pumpAndSettle();

      final earlierGate = Completer<NoteThreadView>();
      core.nextNoteThread = earlierGate.future;
      await tester.tap(find.byKey(const ValueKey('note-earlier')));
      await tester.pump();

      final refreshGate = Completer<NoteThreadView>();
      core.nextNoteThread = refreshGate.future;
      core.live['note_thread:t1']!.add(LiveEvent.changed);
      await tester.pump();
      refreshGate.complete(
        NoteThreadView(
          otherHandle: 'sam',
          blocked: false,
          messages: [overlap, newest],
          hasMore: true,
        ),
      );
      await tester.pump();
      await tester.pump();
      earlierGate.complete(
        NoteThreadView(
          otherHandle: 'sam',
          blocked: false,
          messages: [older, overlap],
          hasMore: false,
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('The older note.'), findsOneWidget);
      expect(find.text('The overlapping note.'), findsOneWidget);
      expect(find.text('The newest overlapping note.'), findsOneWidget);
    });

    testWidgets('a note refresh does not drop the boundary newest pages move past', (tester) async {
      NoteMessage message(String id, String body, String createdAt, {bool mine = false}) =>
          NoteMessage(
            id: id,
            handleText: mine ? 'quiet river' : 'sam',
            body: body,
            status: 'published',
            mine: mine,
            createdAt: createdAt,
          );
      final older = message('n0', 'The oldest retained note.', '2026-11-10T09:00:00Z');
      final boundary = message('n1', 'The boundary note.', '2026-11-10T09:01:00Z');
      final newest = message('n2', 'The newest retained note.', '2026-11-10T09:02:00Z', mine: true);
      final arriving = message('n3', 'The arriving note.', '2026-11-10T09:03:00Z');
      final core = FakeCore()
        ..me = active
        ..noteHasMore = true
        ..inbox = NotesInbox(
          incoming: const [],
          sent: const [],
          threads: const [NoteThread(id: 't1', otherHandle: 'sam', lastFromThem: true)],
          blocked: const [],
        )
        ..noteLog.addAll([boundary, newest])
        ..earlierNoteLog.add(older);
      await pumpApp(tester, core: core);
      await goTo(tester, S.placeTalk);
      await tester.tap(find.byKey(const ValueKey('thread-t1')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('note-earlier')));
      await tester.pumpAndSettle();
      expect(find.text('The boundary note.'), findsOneWidget);

      core.noteLog
        ..clear()
        ..addAll([newest, arriving]);
      core.live['note_thread:t1']!.add(LiveEvent.changed);
      await tester.pumpAndSettle();

      expect(find.text('The oldest retained note.'), findsOneWidget);
      expect(find.text('The boundary note.'), findsOneWidget);
      expect(find.text('The newest retained note.'), findsOneWidget);
      expect(find.text('The arriving note.'), findsOneWidget);
    });

    testWidgets('a note refresh after a page-sized jump does not hide older history', (
      tester,
    ) async {
      NoteMessage message(String id, String body, String createdAt, {bool mine = false}) =>
          NoteMessage(
            id: id,
            handleText: mine ? 'quiet river' : 'sam',
            body: body,
            status: 'published',
            mine: mine,
            createdAt: createdAt,
          );
      final first = message('n0', 'The first note.', '2026-11-10T09:00:00Z');
      final arrivingOlder = message('n1', 'The arriving older note.', '2026-11-10T09:01:00Z');
      final arrivingNewest = message(
        'n2',
        'The arriving newest note.',
        '2026-11-10T09:02:00Z',
        mine: true,
      );
      final core = FakeCore()
        ..me = active
        ..inbox = NotesInbox(
          incoming: const [],
          sent: const [],
          threads: const [NoteThread(id: 't1', otherHandle: 'sam', lastFromThem: true)],
          blocked: const [],
        )
        ..noteLog.add(first);
      await pumpApp(tester, core: core);
      await goTo(tester, S.placeTalk);
      await tester.tap(find.byKey(const ValueKey('thread-t1')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('note-earlier')), findsNothing);

      core.noteLog
        ..clear()
        ..addAll([arrivingOlder, arrivingNewest]);
      core.noteHasMore = true;
      core.live['note_thread:t1']!.add(LiveEvent.changed);
      await tester.pumpAndSettle();

      expect(find.text('The first note.'), findsOneWidget);
      expect(find.text('The arriving older note.'), findsOneWidget);
      expect(find.text('The arriving newest note.'), findsOneWidget);
      expect(find.byKey(const ValueKey('note-earlier')), findsOneWidget);
    });

    testWidgets('a note: theirs reported, mine hidden and appealed', (tester) async {
      final core = FakeCore()
        ..me = active
        ..inbox = NotesInbox(
          incoming: const [],
          sent: const [],
          threads: const [NoteThread(id: 't1', otherHandle: 'sam', lastFromThem: true)],
          blocked: const [],
        )
        ..noteLog.addAll(const [
          NoteMessage(
            id: 'n0',
            handleText: 'sam',
            body: 'Something unkind.',
            status: 'published',
            mine: false,
            createdAt: '2026-11-10T09:00:00Z',
          ),
          NoteMessage(
            id: 'n1',
            handleText: 'quiet river',
            body: 'My words.',
            status: 'hidden',
            mine: true,
            createdAt: '2026-11-10T09:01:00Z',
          ),
        ]);
      await pumpApp(tester, core: core);
      await goTo(tester, S.placeTalk);
      await tester.tap(find.byKey(const ValueKey('thread-t1')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('report-note-n0')));
      await tester.pumpAndSettle();
      await tester.tap(find.text(WellnessCommunity.reportReasons['abuse']!.en));
      await tester.tap(find.text(WellnessCommunity.reportSend.en));
      await tester.pumpAndSettle();
      expect(core.noteReports, [('n0', 'abuse')]);
      expect(find.text(WellnessCommunity.reportAlready.en), findsOneWidget);
      expect(find.text(WellnessCommunity.noteHiddenOwn.en), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('appeal-note-n1')));
      await tester.pumpAndSettle();
      expect(core.appeals, [('note', 'n1')]);
      expect(find.text(WellnessCommunity.appealSent.en), findsOneWidget);
    });

    testWidgets('the support card dials 9-8-8 and points to Mira', (tester) async {
      final core = FakeCore()
        ..me = active
        ..nextOutcome = const PostOutcome(status: 'held', crisis: true);
      await pumpApp(tester, core: core);
      await openRoom(tester);
      await tester.enterText(find.byKey(const ValueKey('community-composer')), 'Heavy');
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, WellnessCommunity.post.en));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('call-988')), findsOneWidget);
    });

    testWidgets('the library: choose what would help, read, talk it over', (tester) async {
      final core = FakeCore()
        ..reads = const [
          LibraryRead(
            slug: 'sleep-hygiene',
            title: 'Winding down',
            body: 'A short read about evenings.',
            sourceLabel: 'CAMH public information',
            theme: 'sleep',
            exerciseSlug: 'wind-down',
            minutes: 1,
          ),
        ];
      await pumpApp(tester, core: core);
      await goTo(tester, S.placeStory);
      await tester.tap(find.byKey(const ValueKey('shelf-library')));
      await tester.pumpAndSettle();
      expect(
        find.textContaining(WellnessLibrary.chooseHint.en, findRichText: true),
        findsOneWidget,
      );
      await tester.tap(find.byKey(const ValueKey('theme-sleep')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('lib-exercise-wind-down')), findsOneWidget);
      final shelf = find
          .descendant(of: find.byType(LibraryScreen), matching: find.byType(Scrollable))
          .first;
      await tester.scrollUntilVisible(find.text('Winding down'), 200, scrollable: shelf);
      await tester.tap(find.text('Winding down'));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text(WellnessLibrary.talkMira.en),
        200,
        scrollable: shelf,
      );
      expect(find.text('CAMH public information'), findsOneWidget);
      await tester.tap(find.text(WellnessLibrary.talkMira.en));
      await tester.pumpAndSettle();
      final composer = tester.widget<TextField>(find.byKey(const ValueKey('mira-composer')));
      expect(composer.controller!.text, contains('Winding down'));
    });

    testWidgets('the whole shelf opens every theme at once', (tester) async {
      final core = FakeCore()
        ..reads = const [
          LibraryRead(
            slug: 'sleep-hygiene',
            title: 'Winding down',
            body: 'Evenings.',
            theme: 'sleep',
            minutes: 1,
          ),
        ];
      await pumpApp(tester, core: core);
      await goTo(tester, S.placeStory);
      await tester.tap(find.byKey(const ValueKey('shelf-library')));
      await tester.pumpAndSettle();
      expect(find.text('Winding down'), findsNothing);
      await tester.tap(find.byKey(const ValueKey('whole-shelf')));
      await tester.pumpAndSettle();
      final shelf = find
          .descendant(of: find.byType(LibraryScreen), matching: find.byType(Scrollable))
          .first;
      await tester.scrollUntilVisible(find.text('Winding down'), 200, scrollable: shelf);
      expect(find.text('Winding down'), findsOneWidget);
    });

    testWidgets('staff review: approve after confirming; a topic waits for its sources', (
      tester,
    ) async {
      const pair = BiText(en: 'Text', fr: 'Texte');
      final core = FakeCore()
        ..staff = true
        ..indexLeft.add(3)
        ..knowledgeTopicItems = const [
          KnowledgeTopic(
            slug: 'sleep-and-mood',
            area: 'body_sleep',
            titleEn: 'Sleep and mood',
            titleFr: 'Sommeil et humeur',
            summaryEn: 'S',
            summaryFr: 'S',
            bodyEn: 'B',
            bodyFr: 'B',
            surenessEn: 'Fairly sure.',
            surenessFr: 'Assez sûr.',
            draft: false,
            sources: [],
          ),
        ]
        ..desk = const ReviewDesk(
          appraisals: [
            ReviewAppraisal(
              sourceKey: 'camh',
              sourceTitle: 'CAMH sleep guide',
              sourceType: 'guide',
              published: pair,
              jurisdiction: pair,
              strengths: pair,
              limits: pair,
              notFor: pair,
              approved: false,
              evidence: [ReviewEvidence(quote: 'Sleep matters', line: 3, supports: 'basics')],
              flags: [],
            ),
          ],
          topics: [
            ReviewTopic(
              slug: 'sleep-and-mood',
              area: 'body_sleep',
              title: BiText(en: 'Sleep and mood', fr: 'Sommeil et humeur'),
              summary: pair,
              body: pair,
              sureness: pair,
              published: false,
              evidence: [],
              flags: [],
              sources: [ReviewSource(key: 'camh', title: 'CAMH sleep guide', approved: false)],
            ),
          ],
        );
      await pumpApp(tester, core: core);
      await goTo(tester, S.placeStory);
      await tester.tap(find.byKey(const ValueKey('shelf-library')));
      await tester.pumpAndSettle();
      final shelf = find
          .descendant(of: find.byType(LibraryScreen), matching: find.byType(Scrollable))
          .first;
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('library-knowledge')),
        200,
        scrollable: shelf,
      );
      await tester.ensureVisible(find.byKey(const ValueKey('library-knowledge')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('library-knowledge')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('review-desk')));
      await tester.pumpAndSettle();
      // Reviewed items Mira cannot find yet: the notice, then a retry.
      expect(find.text(WellnessReview.pending.en.replaceAll('{n}', '3')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('review-index')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('review-pending')), findsNothing);
      final card = find.byKey(const ValueKey('appraisal-camh'));
      final go = find.descendant(of: card, matching: find.byKey(const ValueKey('review-go')));
      await tester.ensureVisible(go);
      await tester.pumpAndSettle();
      expect(tester.widget<FilledButton>(go).onPressed, isNull);
      final confirm = find.descendant(
        of: card,
        matching: find.byKey(const ValueKey('review-confirm')),
      );
      await tester.ensureVisible(confirm);
      await tester.pumpAndSettle();
      await tester.tap(confirm);
      await tester.pumpAndSettle();
      await tester.ensureVisible(go);
      await tester.pumpAndSettle();
      expect(tester.widget<FilledButton>(go).onPressed, isNotNull);
      await tester.tap(go);
      await tester.pumpAndSettle();
      expect(core.reviews, [('appraisal', 'camh', 'approve', null)]);
      // Loaded, retried, and once more after the decision.
      expect(core.indexCalls, 3);
      final blocked = find.text('Approve these sources first: CAMH sleep guide.');
      await tester.scrollUntilVisible(
        blocked,
        200,
        scrollable: find
            .descendant(of: find.byType(ReviewDeskScreen), matching: find.byType(Scrollable))
            .first,
      );
      expect(blocked, findsOneWidget);
    });

    testWidgets('the library offers one exercise for the time of day', (tester) async {
      await pumpApp(tester);
      await goTo(tester, S.placeStory);
      await tester.tap(find.byKey(const ValueKey('shelf-library')));
      await tester.pumpAndSettle();
      expect(find.text(WellnessLibraryPick.headings['morning']!.en), findsOneWidget);
      expect(find.byKey(const ValueKey('library-pick-wind-down')), findsOneWidget);
      final shelf = find
          .descendant(of: find.byType(LibraryScreen), matching: find.byType(Scrollable))
          .first;
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('library-footnote')),
        200,
        scrollable: shelf,
      );
      // No topics yet: no way into the Knowledge Centre.
      expect(find.byKey(const ValueKey('library-knowledge')), findsNothing);
    });

    testWidgets('the Knowledge Centre: areas, a topic, how sure it is, its sources', (
      tester,
    ) async {
      final core = FakeCore()
        ..knowledgeTopicItems = const [
          KnowledgeTopic(
            slug: 'sleep-and-mood',
            area: 'body_sleep',
            titleEn: 'Sleep and mood',
            titleFr: 'Sommeil et humeur',
            summaryEn: 'How the two travel together.',
            summaryFr: 'Comment les deux vont ensemble.',
            bodyEn: 'First paragraph.\n\nSecond paragraph.',
            bodyFr: 'Premier.\n\nDeuxième.',
            surenessEn: 'Fairly sure, from several reviews.',
            surenessFr: 'Assez sûr.',
            differencesEn: 'Sources differ on naps.',
            readSlug: 'sleep-hygiene',
            draft: false,
            sources: [
              KnowledgeSource(
                title: 'CAMH sleep guide',
                usedForEn: 'The basics',
                usedForFr: 'Les bases',
                limitsEn: 'Written for adults.',
              ),
            ],
          ),
        ];
      await pumpApp(tester, core: core);
      await goTo(tester, S.placeStory);
      await tester.tap(find.byKey(const ValueKey('shelf-library')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const ValueKey('library-search')), 'mood');
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('found-topic-sleep-and-mood')), findsOneWidget);
      await tester.enterText(find.byKey(const ValueKey('library-search')), '');
      await tester.pumpAndSettle();
      final shelf = find
          .descendant(of: find.byType(LibraryScreen), matching: find.byType(Scrollable))
          .first;
      final card = find.byKey(const ValueKey('library-knowledge'));
      await tester.scrollUntilVisible(card, 200, scrollable: shelf);
      await tester.ensureVisible(card);
      await tester.pumpAndSettle();
      await tester.tap(card);
      await tester.pumpAndSettle();
      expect(find.text(WellnessKnowledge.areas['body_sleep']!.en), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('topic-sleep-and-mood')));
      await tester.pumpAndSettle();
      expect(find.text('Second paragraph.'), findsOneWidget);
      final page = find
          .descendant(
            of: find.byKey(const ValueKey('topic-page')),
            matching: find.byType(Scrollable),
          )
          .first;
      await tester.scrollUntilVisible(find.text('CAMH sleep guide'), 200, scrollable: page);
      expect(find.text(WellnessKnowledge.sureness.en), findsOneWidget);
      expect(find.text('Sources differ on naps.'), findsOneWidget);
      expect(find.textContaining('Written for adults.'), findsOneWidget);
    });

    // ADR-0007, decision 5: every composer asks the core before the words
    // leave, so the support card never waits on the network.
    const heavy = 'I want to kill myself';

    testWidgets('offline, a crisis post meets the card at once and keeps its words', (
      tester,
    ) async {
      final core = FakeCore()..me = active;
      await pumpApp(tester, core: core);
      await openRoom(tester);
      core.offline = true;
      await tester.enterText(find.byKey(const ValueKey('community-composer')), heavy);
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, WellnessCommunity.post.en));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('support-card')), findsOneWidget);
      expect(find.byKey(const ValueKey('call-988')), findsOneWidget);
      await tester.tap(find.text(WellnessCommunity.supportDismiss.en));
      await tester.pumpAndSettle();
      // Not sent: the words are still there, with what went wrong.
      expect(find.text(heavy), findsOneWidget);
      expect(find.byKey(const ValueKey('post-problem')), findsOneWidget);
    });

    testWidgets('online, the card shows even when the server publishes', (tester) async {
      final core = FakeCore()..me = active;
      await pumpApp(tester, core: core);
      await openRoom(tester);
      await tester.enterText(find.byKey(const ValueKey('community-composer')), heavy);
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, WellnessCommunity.post.en));
      await tester.pumpAndSettle();
      expect(core.submitted, [heavy]);
      expect(find.byKey(const ValueKey('support-card')), findsOneWidget);
      await tester.tap(find.text(WellnessCommunity.supportDismiss.en));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('post-problem')), findsNothing);
    });

    testWidgets('an edit into crisis words meets the card, then the sheet closes', (tester) async {
      final core = FakeCore()
        ..me = active
        ..posts.add(FakeCore.postOf('c0', 'First words.', mine: true));
      await pumpApp(tester, core: core);
      await openRoom(tester);
      await tapPostMenu(tester, 'c0', 'edit');
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const ValueKey('edit-body')), heavy);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('edit-save')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('support-card')), findsOneWidget);
      await tester.tap(find.text(WellnessCommunity.supportDismiss.en));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('edit-body')), findsNothing);
      expect(core.edits, [('c0', heavy)]);
    });

    testWidgets('offline, a crisis note meets the card at once', (tester) async {
      final core = FakeCore()
        ..me = active
        ..inbox = NotesInbox(
          incoming: const [
            NoteRequest(
              id: 'q1',
              senderHandle: 'sam',
              body: 'Your post stayed with me.',
              status: 'pending',
              createdAt: '2026-11-10T09:00:00Z',
            ),
          ],
          sent: const [],
          threads: const [],
          blocked: const [],
        );
      await pumpApp(tester, core: core);
      await goTo(tester, S.placeTalk);
      await tester.tap(find.text(WellnessCommunity.noteAccept.en));
      await tester.pumpAndSettle();
      core.offline = true;
      await tester.enterText(find.byKey(const ValueKey('note-composer')), heavy);
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip(WellnessCommunity.noteSend.en));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('support-card')), findsOneWidget);
      expect(core.noteLog, isEmpty);
    });

    testWidgets('offline, a crisis note request meets the card, then says it failed', (
      tester,
    ) async {
      final core = FakeCore()
        ..me = active
        ..posts.add(FakeCore.postOf('c0', 'Small win today.'));
      await pumpApp(tester, core: core);
      await openRoom(tester);
      await tapPostMenu(tester, 'c0', 'note');
      await tester.pumpAndSettle();
      core.offline = true;
      await tester.enterText(find.byKey(const ValueKey('note-request-field')), heavy);
      await tester.pump();
      await tester.tap(find.text(WellnessCommunity.noteSend.en));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('support-card')), findsOneWidget);
      await tester.tap(find.text(WellnessCommunity.supportDismiss.en));
      await tester.pumpAndSettle();
      expect(find.text(WellnessCommunity.noteErrUnavailable.en), findsOneWidget);
    });

    testWidgets('a crisis check-in share that cannot go meets the card beside the failure', (
      tester,
    ) async {
      final core = FakeCore()
        ..me = active
        ..shareFailure = const Failure(kind: FailureKind.offline, code: '');
      await pumpApp(tester, core: core);
      await tester.enterText(find.byKey(const ValueKey('checkin-note')), heavy);
      await tester.pumpAndSettle();
      final share = find.byKey(const ValueKey('share-to-square'));
      await scrollTo(tester, share);
      await tester.tap(share);
      await tester.pumpAndSettle();
      final save = find.widgetWithText(FilledButton, WellnessToday.save.en);
      await scrollTo(tester, save);
      await tester.tap(save);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('support-card')), findsOneWidget);
      expect(find.text(WellnessCommunity.shareError.en), findsOneWidget);
    });
  });

  group('what Mira knows', () {
    testWidgets('lists what waits, what is kept, who said it and where it lives', (tester) async {
      await pumpApp(tester);
      await openMemories(tester);
      expect(find.text(WellnessMemoryText.whatMiraKnows.en), findsOneWidget);
      expect(find.text(WellnessMemoryText.stillTrue.en.toUpperCase()), findsOneWidget);
      expect(find.text(S.miraSuggested.en.toUpperCase()), findsOneWidget);
      expect(find.text('Evenings with friends leave you rested.'), findsOneWidget);
      expect(find.text(WellnessMemoryText.sourceMember.en), findsOneWidget);
      expect(find.text(WellnessMemoryText.sourceMira.en), findsOneWidget);
      expect(
        find.text('${WellnessMemoryText.sourceMember.en} · ${WellnessMemoryText.onThisDevice.en}'),
        findsOneWidget,
      );
    });

    testWidgets('a held memory explains review in French and syncs again by choice', (
      tester,
    ) async {
      final core = FakeCore();
      final first = core.memoryList.first;
      core.memoryList[0] = Memory(
        id: first.id,
        kind: first.kind,
        text: first.text,
        source: first.source,
        deviceOnly: first.deviceOnly,
        assistantMayRead: false,
        confirmed: first.confirmed,
        createdAt: first.createdAt,
        pendingSync: false,
        syncState: 'held',
      );
      await pumpApp(tester, core: core, language: 'fr');
      await goTo(tester, S.placeStory, french: true);
      await tester.tap(find.byKey(const ValueKey('shelf-memories')));
      await tester.pumpAndSettle();
      expect(find.textContaining(WellnessMemoryText.syncHeld.fr), findsOneWidget);
      final retry = find.byKey(ValueKey('memory-sync-retry-${first.id}'));
      await scrollTo(tester, retry);
      await tester.tap(retry);
      await tester.pumpAndSettle();
      expect(core.memoryList.firstWhere((m) => m.id == first.id).syncState, 'pending');
      expect(find.textContaining(WellnessMemoryText.syncPending.fr), findsOneWidget);
    });

    testWidgets('keeping a proposal, saying no, and "not anymore"', (tester) async {
      final core = FakeCore();
      await pumpApp(tester, core: core);
      await openMemories(tester);

      await tester.tap(find.text(WellnessMemoryText.proposeRemember.en));
      await tester.pumpAndSettle();
      expect(core.memoryList.firstWhere((m) => m.id == 'd1').confirmed, isTrue);
      expect(find.text(S.miraSuggested.en.toUpperCase()), findsNothing);

      await tester.tap(find.text(S.notAnymore.en));
      await tester.pumpAndSettle();
      expect(core.memoryList.where((m) => m.id == 'r1'), isEmpty);
      expect(find.text(WellnessMemoryText.stillTrue.en.toUpperCase()), findsNothing);
    });

    testWidgets('forgetting removes it for good', (tester) async {
      final core = FakeCore();
      await pumpApp(tester, core: core);
      await openMemories(tester);
      final forget = find.text(WellnessMemoryText.forget.en).first;
      await tester.ensureVisible(forget);
      await tester.pumpAndSettle();
      await tester.tap(forget);
      await tester.pumpAndSettle();
      // It asks first: forgetting cannot be undone.
      expect(core.memoryList.where((m) => m.id == 'm1'), isNotEmpty);
      await tester.tap(
        find.descendant(
          of: find.byWidgetPredicate((w) => w is AlertDialog),
          matching: find.widgetWithText(FilledButton, WellnessMemoryText.forget.en),
        ),
      );
      await tester.pumpAndSettle();
      expect(core.memoryList.where((m) => m.id == 'm1'), isEmpty);
      expect(find.text(S.forgotten.en), findsOneWidget);
    });

    testWidgets('teaching Mira: on this device only means she never reads it', (tester) async {
      final core = FakeCore();
      await pumpApp(tester, core: core);
      await openMemories(tester);
      await tester.tap(find.text(WellnessMemoryText.teach.en));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'Tea after lunch, not coffee.');
      await tester.tap(find.text(WellnessMemoryText.teachDeviceOnly.en));
      await tester.pumpAndSettle();
      final mayRead = tester.widget<SwitchListTile>(
        find.widgetWithText(SwitchListTile, S.miraMayRead.en),
      );
      expect(mayRead.onChanged, isNull, reason: 'a device-only memory never reaches Mira');
      await tester.tap(find.text(WellnessCommon.save.en));
      await tester.pumpAndSettle();
      final added = core.memoryList.first;
      expect(
        (added.text, added.deviceOnly, added.assistantMayRead),
        ('Tea after lunch, not coffee.', true, false),
      );
    });

    testWidgets('a typed memory is readable by default', (tester) async {
      final core = FakeCore();
      await pumpApp(tester, core: core);
      await openMemories(tester);
      await tester.tap(find.text(WellnessMemoryText.teach.en));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'Walks help.');
      await tester.tap(find.text(WellnessCommon.save.en));
      await tester.pumpAndSettle();
      expect(core.memoryList.first.assistantMayRead, isTrue);
    });
  });

  group('you', () {
    testWidgets('signing out asks first, then forgets the device copy', (tester) async {
      final core = FakeCore();
      await pumpApp(tester, core: core);
      await tester.tap(find.byKey(const ValueKey('home-you')));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(find.text('Signed in as m@example.ca'), 200);
      expect(find.text('Signed in as m@example.ca'), findsOneWidget);
      await tester.scrollUntilVisible(find.text(WellnessCommon.signOut.en), 200);
      await tester.ensureVisible(find.text(WellnessCommon.signOut.en));
      await tester.pumpAndSettle();
      await tester.tap(find.text(WellnessCommon.signOut.en));
      await tester.pumpAndSettle();
      expect(find.text(S.signOutBody.en), findsOneWidget);
      await tester.tap(find.text(WellnessCommon.signOut.en).last);
      await tester.pumpAndSettle();
      expect(core.email, isNull);
      expect(find.text(WellnessCommon.signInTitle.en), findsOneWidget);
    });

    testWidgets('theme and language apply at once', (tester) async {
      final (_, prefs) = await pumpApp(tester);
      await tester.tap(find.byKey(const ValueKey('home-you')));
      await tester.pumpAndSettle();
      await tester.tap(find.text(WellnessCommon.themeDark.en));
      await tester.pumpAndSettle();
      expect(prefs.themeMode, ThemeMode.dark);
      await tester.tap(find.text(S.french.en));
      await tester.pumpAndSettle();
      expect(find.text(WellnessCommon.you.fr), findsWidgets);
    });
  });

  testWidgets('a wide window gets a rail, not a bottom bar', (tester) async {
    await pumpApp(tester, size: laptop);
    expect(find.byType(NavigationRail), findsOneWidget);
    expect(find.byType(NavigationBar), findsNothing);
  });

  testWidgets('back pops within the place first, then goes Home', (tester) async {
    await pumpApp(tester);
    await openMemories(tester);
    final memories = find.text(WellnessMemoryText.stillTrue.en.toUpperCase());
    expect(memories, findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    // Back on Story's shelves, where the member left them.
    expect(memories, findsNothing);
    expect(find.byKey(const ValueKey('shelf-memories')), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('shelf-memories')), findsNothing);
    expect(find.byKey(const ValueKey('feed-for-you')), findsOneWidget);
  });

  group('the journal, the letter and Your record', () {
    Future<void> tapOn(WidgetTester tester, Finder f) async {
      await scrollTo(tester, f);
      await tester.ensureVisible(f);
      await tester.pumpAndSettle();
      await tester.tap(f);
      await tester.pumpAndSettle();
    }

    testWidgets('a private page lands in Your days and is shared only when asked', (tester) async {
      final core = FakeCore();
      await pumpApp(tester, core: core);
      await goTo(tester, S.placeStory);
      await tapOn(tester, find.byKey(const ValueKey('entry-open')));
      await tester.enterText(
        find.byKey(const ValueKey('entry-field')),
        '  A worry about Friday.  ',
      );
      await tester.pumpAndSettle();
      await tapOn(tester, find.byKey(const ValueKey('entry-add')));
      expect(core.journal.single.$2.body, 'A worry about Friday.');
      expect(core.journal.single.$2.sharedWithMira, isFalse);
      await scrollTo(tester, find.byKey(const ValueKey('entry-j0')));
      expect(
        tester.widget<Text>(find.byKey(const ValueKey('day-label-2026-11-10'))).data,
        WellnessCommon.today.en,
      );
      expect(find.text('A worry about Friday.'), findsOneWidget);
      await tapOn(tester, find.byKey(const ValueKey('entry-visibility-j0-mira')));
      expect(core.journal.single.$2.sharedWithMira, isTrue);
      expect(
        tester.widget<ChoiceChip>(find.byKey(const ValueKey('entry-visibility-j0-mira'))).selected,
        isTrue,
      );
      // The same choice takes it back: "Just me" again.
      await tapOn(tester, find.byKey(const ValueKey('entry-visibility-j0-just-me')));
      expect(core.journal.single.$2.sharedWithMira, isFalse);
      expect(
        tester
            .widget<ChoiceChip>(find.byKey(const ValueKey('entry-visibility-j0-just-me')))
            .selected,
        isTrue,
      );
      await tapOn(tester, find.byKey(const ValueKey('entry-edit-j0')));
      await tester.enterText(
        find.byKey(const ValueKey('entry-edit-field-j0')),
        'A worry, smaller now.',
      );
      await tester.pumpAndSettle();
      await tapOn(tester, find.byKey(const ValueKey('entry-update-j0')));
      expect(core.journal.single.$2.body, 'A worry, smaller now.');
      // Delete asks once, in the platform's dialog.
      await tapOn(tester, find.byKey(const ValueKey('entry-delete-j0')));
      expect(find.text(WellnessToday.entryDeleteTitle.en), findsOneWidget);
      await tester.tap(find.text(WellnessToday.entryDelete.en).last);
      await tester.pumpAndSettle();
      expect(core.journal, isEmpty);
      expect(find.text('A worry, smaller now.'), findsNothing);
    });

    testWidgets('the Sunday letter shows only when the member has turned it on', (tester) async {
      final core = FakeCore()
        ..letter = const Letter(
          weekKey: '2026-W45',
          body: 'A quiet week, held gently.',
          lang: 'en',
        );
      await pumpApp(tester, core: core);
      expect(core.letterAsks, isEmpty);
      expect(find.byKey(const ValueKey('letter')), findsNothing);
      await pumpApp(tester, core: core, letter: true);
      await goTo(tester, S.placeStory);
      // Your days asks for the letter when it is first built: bring it on
      // screen and let the letter arrive there, or it lands in a part of
      // the list kept alive off screen, which isn't laid out.
      await scrollTo(tester, find.byKey(const ValueKey('your-days')));
      await tester.pumpAndSettle();
      await scrollTo(tester, find.byKey(const ValueKey('letter')));
      expect(find.text('A quiet week, held gently.'), findsOneWidget);
      expect(find.text(WellnessToday.letterNote.en), findsOneWidget);
      expect(core.letterAsks.last, ('2026-11-10', 'en', true));
    });

    testWidgets('Your record keeps facts, each with its own switch for Mira', (tester) async {
      final core = FakeCore();
      final (_, prefs) = await pumpApp(tester, core: core);
      await tester.tap(find.byKey(const ValueKey('home-you')));
      await tester.pumpAndSettle();
      final letterSwitch = find.byKey(const ValueKey('letter-switch'));
      await tester.scrollUntilVisible(letterSwitch, 200);
      await tester.ensureVisible(letterSwitch);
      await tester.pumpAndSettle();
      await tester.tap(letterSwitch);
      await tester.pumpAndSettle();
      expect(prefs.letter, isTrue);
      await goTo(tester, S.placeStory);
      final record = find.byKey(const ValueKey('shelf-record'));
      await tester.scrollUntilVisible(record, -200);
      await tester.ensureVisible(record);
      await tester.pumpAndSettle();
      await tester.tap(record);
      await tester.pumpAndSettle();
      final list = find
          .descendant(of: find.byType(RecordScreen), matching: find.byType(Scrollable))
          .first;
      Future<void> down(Finder f) async {
        await tester.scrollUntilVisible(f, 200, scrollable: list);
        await tester.pumpAndSettle();
      }

      await down(find.byKey(const ValueKey('record-none')));
      expect(find.byKey(const ValueKey('record-none')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('record-kind-medication')));
      await tester.enterText(find.byKey(const ValueKey('record-name')), 'Sertraline 50 mg');
      await tester.enterText(find.byKey(const ValueKey('record-note')), 'Mornings');
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byKey(const ValueKey('record-add')));
      await tester.tap(find.byKey(const ValueKey('record-add')));
      await tester.pumpAndSettle();
      final r = core.record.single;
      expect(
        (r.kind, r.title, r.note, r.miraShared),
        ('medication', 'Sertraline 50 mg', 'Mornings', false),
      );
      await down(find.byKey(const ValueKey('record-share-r0')));
      expect(find.byTooltip(WellnessRecord.share.en), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('record-share-r0')));
      await tester.pumpAndSettle();
      expect(core.record.single.miraShared, isTrue);
      expect(find.byTooltip(WellnessRecord.shared.en), findsOneWidget);
      // A swipe removes it, as the list invites.
      await tester.drag(find.byKey(const ValueKey('record-r0')), const Offset(-600, 0));
      await tester.pumpAndSettle();
      expect(core.record, isEmpty);
      await down(find.byKey(const ValueKey('record-none')));
      expect(find.byKey(const ValueKey('record-none')), findsOneWidget);
    });

    testWidgets('a past day with a check-in can be talked over with Mira', (tester) async {
      final core = FakeCore()
        ..dayCards = const [
          DayCard(day: '2026-11-09', mood: 3, note: 'Long day.', kept: [], entries: []),
          DayCard(day: '2026-11-08', kept: ['Water'], entries: []),
        ];
      final (vault, _) = await pumpApp(tester, core: core);
      await goTo(tester, S.placeStory);
      await scrollTo(tester, find.byKey(const ValueKey('day-2026-11-08')));
      // Only a day with a check-in offers it.
      expect(find.byKey(const ValueKey('discuss-2026-11-08')), findsNothing);
      await tapOn(tester, find.byKey(const ValueKey('discuss-2026-11-09')));
      expect(vault.mira.draft.text, startsWith('Can we talk about '));
      expect(vault.mira.draft.text, contains('Nov 9'));
      // The day's own words, quoted — not a new message written for
      // the member.
      expect(vault.mira.draft.text, contains('“Long day.”'));
      // The Mira tab is open, the words waiting, nothing sent.
      expect(miraHeaderMenu(), findsOneWidget);
    });

    testWidgets('a day row groups its check-in, page, record item and Mira memory', (tester) async {
      final core = FakeCore()
        ..dayCards = const [
          DayCard(day: '2026-11-09', mood: 3, note: 'Long day.', kept: [], entries: []),
        ]
        ..entryDay = '2026-11-09';
      await core.addJournalEntry('A worry about Friday.');
      await core.addRecordItem(
        'medication',
        'Sertraline 50 mg',
        note: 'Mornings',
        occurredOn: '2026-11-09',
      );
      core.memoryList.add(
        const Memory(
          id: 'm9',
          kind: 'fact',
          text: 'Rain on the window helps me think.',
          source: 'member_entered',
          deviceOnly: false,
          assistantMayRead: true,
          confirmed: true,
          createdAt: '2026-11-09T12:00:00Z',
          pendingSync: false,
          syncState: 'synced',
        ),
      );
      await pumpApp(tester, core: core);
      await goTo(tester, S.placeStory);
      await scrollTo(tester, find.byKey(const ValueKey('day-2026-11-09')));
      // One row for the day: the check-in's words, the page, the record
      // item and the memory — each once, none repeated elsewhere on it.
      expect(find.text('Long day.'), findsOneWidget);
      expect(find.text('A worry about Friday.'), findsOneWidget);
      expect(find.text('Sertraline 50 mg'), findsOneWidget);
      expect(find.text('Rain on the window helps me think.'), findsOneWidget);
      expect(find.text(WellnessStory.daysRecordLabel.en), findsOneWidget);
      expect(find.text(WellnessMemoryText.whatMiraRemembers.en), findsNWidgets(2));
      // A day with only memories made that day gets a row of its own,
      // and it can be talked over too.
      expect(find.byKey(const ValueKey('day-label-2026-11-01')), findsOneWidget);
      expect(find.text('Mornings go better after a short walk.'), findsOneWidget);
      expect(find.byKey(const ValueKey('discuss-2026-11-01')), findsOneWidget);
    });

    testWidgets('a conflicted journal page says so without exposing the server code', (
      tester,
    ) async {
      final core = FakeCore()
        ..dayCards = const [
          DayCard(day: '2026-11-09', mood: 3, note: 'Long day.', kept: [], entries: []),
        ]
        ..entryDay = '2026-11-09';
      final page = await core.addJournalEntry('A worry about Friday.');
      core.markJournalConflict(page);
      await pumpApp(tester, core: core);
      await goTo(tester, S.placeStory);
      await scrollTo(tester, find.byKey(const ValueKey('day-2026-11-09')));
      expect(find.text(WellnessToday.syncConflict.en), findsOneWidget);
      expect(find.textContaining('sync_conflict'), findsNothing);
      expect(find.text(WellnessToday.syncPending.en), findsNothing);
    });

    testWidgets('a conflicted journal page says so in French', (tester) async {
      final core = FakeCore()
        ..dayCards = const [
          DayCard(day: '2026-11-09', mood: 3, note: 'Long day.', kept: [], entries: []),
        ]
        ..entryDay = '2026-11-09';
      final page = await core.addJournalEntry('A worry about Friday.');
      core.markJournalConflict(page);
      await pumpApp(tester, core: core, language: 'fr');
      await goTo(tester, S.placeStory, french: true);
      await scrollTo(tester, find.byKey(const ValueKey('day-2026-11-09')));
      expect(find.text(WellnessToday.syncConflict.fr), findsOneWidget);
      expect(find.textContaining('sync_conflict'), findsNothing);
    });

    testWidgets('a conflicted record item says so in Your days without exposing the server code', (
      tester,
    ) async {
      final core = FakeCore()
        ..dayCards = const [
          DayCard(day: '2026-11-09', mood: 3, note: 'Long day.', kept: [], entries: []),
        ];
      final item = await core.addRecordItem(
        'medication',
        'Sertraline 50 mg',
        note: 'Mornings',
        occurredOn: '2026-11-09',
      );
      core.markRecordConflict(item);
      await pumpApp(tester, core: core);
      await goTo(tester, S.placeStory);
      await scrollTo(tester, find.byKey(const ValueKey('day-2026-11-09')));
      expect(find.text(WellnessRecord.syncConflict.en), findsOneWidget);
      expect(find.byKey(ValueKey('record-sync-state-$item')), findsOneWidget);
      expect(find.textContaining('sync_conflict'), findsNothing);
      expect(find.text(WellnessToday.syncPending.en), findsNothing);
    });

    testWidgets('a conflicted record item says so in Your record in French', (tester) async {
      final core = FakeCore();
      final item = await core.addRecordItem('medication', 'Sertraline 50 mg', note: 'Mornings');
      core.markRecordConflict(item);
      await pumpApp(tester, core: core, language: 'fr');
      await goTo(tester, S.placeStory, french: true);
      final record = find.byKey(const ValueKey('shelf-record'));
      await tester.scrollUntilVisible(record, -200);
      await tester.ensureVisible(record);
      await tester.pumpAndSettle();
      await tester.tap(record);
      await tester.pumpAndSettle();
      final list = find
          .descendant(of: find.byType(RecordScreen), matching: find.byType(Scrollable))
          .first;
      await tester.scrollUntilVisible(
        find.byKey(ValueKey('record-sync-state-$item')),
        200,
        scrollable: list,
      );
      await tester.pumpAndSettle();
      expect(find.text(WellnessRecord.syncConflict.fr), findsOneWidget);
      expect(find.byKey(ValueKey('record-sync-state-$item')), findsOneWidget);
      expect(find.textContaining('sync_conflict'), findsNothing);
    });

    testWidgets('another refused journal page says the version was not erased without the code', (
      tester,
    ) async {
      final core = FakeCore()
        ..dayCards = const [
          DayCard(day: '2026-11-09', mood: 3, note: 'Long day.', kept: [], entries: []),
        ]
        ..entryDay = '2026-11-09';
      final page = await core.addJournalEntry('A worry about Friday.');
      core.markJournalRefused(page);
      await pumpApp(tester, core: core);
      await goTo(tester, S.placeStory);
      await scrollTo(tester, find.byKey(const ValueKey('day-2026-11-09')));
      expect(find.text(WellnessToday.syncRefused.en), findsOneWidget);
      expect(find.text(WellnessToday.syncConflict.en), findsNothing);
      expect(find.textContaining('key_conflict'), findsNothing);
    });

    testWidgets('an unadmitted journal page says it is waiting to sync', (tester) async {
      final core = FakeCore()
        ..dayCards = const [
          DayCard(day: '2026-11-09', mood: 3, note: 'Long day.', kept: [], entries: []),
        ]
        ..entryDay = '2026-11-09';
      final page = await core.addJournalEntry('A worry about Friday.');
      core.markJournalPending(page);
      await pumpApp(tester, core: core);
      await goTo(tester, S.placeStory);
      await scrollTo(tester, find.byKey(const ValueKey('day-2026-11-09')));
      expect(find.text(WellnessToday.syncPending.en), findsOneWidget);
      expect(find.text(WellnessToday.syncConflict.en), findsNothing);
    });

    testWidgets('a day row groups in French, on a laptop, in the dark', (tester) async {
      final core = FakeCore()
        ..dayCards = const [
          DayCard(day: '2026-11-09', mood: 3, note: 'Long day.', kept: [], entries: []),
        ]
        ..entryDay = '2026-11-09';
      await core.addJournalEntry('A worry about Friday.');
      await core.addRecordItem(
        'medication',
        'Sertraline 50 mg',
        note: 'Mornings',
        occurredOn: '2026-11-09',
      );
      final (vault, _) = await pumpApp(
        tester,
        core: core,
        size: laptop,
        theme: ThemeMode.dark,
        language: 'fr',
      );
      await goTo(tester, S.placeStory, french: true);
      await scrollTo(tester, find.byKey(const ValueKey('day-2026-11-09')));
      expect(find.text('Sertraline 50 mg'), findsOneWidget);
      expect(find.text(WellnessStory.daysRecordLabel.fr), findsOneWidget);
      expect(find.text(WellnessMemoryText.whatMiraRemembers.fr), findsOneWidget);
      await tapOn(tester, find.byKey(const ValueKey('discuss-2026-11-09')));
      expect(vault.mira.draft.text, startsWith('On peut parler du '));
      expect(vault.mira.draft.text, contains('Long day.'));
      expect(miraHeaderMenu(), findsOneWidget);
    });

    testWidgets('a record item can be talked over with Mira from its day', (tester) async {
      final core = FakeCore();
      await core.addRecordItem('medication', 'Sertraline 50 mg', note: 'Mornings');
      final (vault, _) = await pumpApp(tester, core: core);
      await goTo(tester, S.placeStory);
      // From the day it joined the record: the item quoted, nothing sent.
      await scrollTo(tester, find.byKey(const ValueKey('day-record-discuss-r0')));
      await tester.tap(find.byKey(const ValueKey('day-record-discuss-r0')));
      await tester.pumpAndSettle();
      expect(vault.mira.draft.text, 'Can we talk about “Sertraline 50 mg — Mornings”?');
      expect(miraHeaderMenu(), findsOneWidget);
    });

    testWidgets('a record item can be talked over with Mira from Your record', (tester) async {
      final core = FakeCore();
      await core.addRecordItem('medication', 'Sertraline 50 mg', note: 'Mornings');
      final (vault, _) = await pumpApp(tester, core: core);
      await goTo(tester, S.placeStory);
      await scrollTo(tester, find.byKey(const ValueKey('shelf-record')));
      await tester.tap(find.byKey(const ValueKey('shelf-record')));
      await tester.pumpAndSettle();
      final list = find
          .descendant(of: find.byType(RecordScreen), matching: find.byType(Scrollable))
          .first;
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('record-discuss-r0')),
        200,
        scrollable: list,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('record-discuss-r0')));
      await tester.pumpAndSettle();
      expect(vault.mira.draft.text, 'Can we talk about “Sertraline 50 mg — Mornings”?');
      expect(miraHeaderMenu(), findsOneWidget);
    });

    testWidgets('Your data: stop all sharing, consent, a copy, and erasing', (tester) async {
      final core = FakeCore();
      final page = await core.addJournalEntry('Shared page');
      await core.shareJournalEntry(page, true);
      final item = await core.addRecordItem('provider', 'Dr. Tremblay');
      await core.shareRecordItem(item, true);
      final saved = <(String, String)>[];
      final (vault, _) = await pumpApp(tester, core: core);
      await tester.tap(find.byKey(const ValueKey('home-you')));
      await tester.pumpAndSettle();
      final data = find.byKey(const ValueKey('you-data'));
      await tester.scrollUntilVisible(data, 200);
      await tester.ensureVisible(data);
      await tester.pumpAndSettle();
      // The screen, with a stand-in for the share sheet.
      await tester.tap(data);
      await tester.pumpAndSettle();
      Navigator.of(tester.element(find.byType(YourDataScreen))).pop();
      await tester.pumpAndSettle();
      Navigator.of(tester.element(find.byKey(const ValueKey('you-data')))).push(
        MaterialPageRoute<void>(
          builder: (_) => YourDataScreen(
            vault: vault,
            save: (json, name, _) async {
              saved.add((json, name));
              return null;
            },
          ),
        ),
      );
      await tester.pumpAndSettle();
      // The journey card sits above the count: bring the count into
      // view first (the list builds lazily).
      await tester.scrollUntilVisible(find.text('2 entries shared with Mira.'), 200);
      expect(find.text('2 entries shared with Mira.'), findsOneWidget);
      await tester.ensureVisible(find.byKey(const ValueKey('data-stop-sharing')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('data-stop-sharing')));
      await tester.pumpAndSettle();
      expect(find.text(WellnessData.sharedNone.en), findsOneWidget);
      expect(core.journal.single.$2.sharedWithMira, isFalse);
      expect(core.record.single.miraShared, isFalse);
      // Consent to services outside Canada: off by default, then on.
      await tester.scrollUntilVisible(find.byKey(const ValueKey('data-cloud')), 200);
      await tester.pumpAndSettle();
      expect(
        tester.widget<SwitchListTile>(find.byKey(const ValueKey('data-cloud'))).value,
        isFalse,
      );
      await tester.tap(find.byKey(const ValueKey('data-cloud')));
      await tester.pumpAndSettle();
      expect(core.cloud, isTrue);
      await tester.ensureVisible(find.text(WellnessData.export.en));
      await tester.pumpAndSettle();
      await tester.tap(find.text(WellnessData.export.en));
      await tester.pumpAndSettle();
      expect(saved.single, (core.exportJson, 'dutiva-wellness-export-2026-11-10.json'));
      // Erasing asks once, then the app is back at sign-in.
      await tester.ensureVisible(find.byKey(const ValueKey('data-delete')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('data-delete')));
      await tester.pumpAndSettle();
      expect(find.text(WellnessData.deleteBody.en), findsWidgets);
      await tester.tap(find.text(WellnessData.deleteYes.en));
      await tester.pumpAndSettle();
      expect(core.deleted, isTrue);
      expect(find.text(WellnessCommon.signInTitle.en), findsOneWidget);
    });

    testWidgets('consent that cannot be read is never guessed', (tester) async {
      final core = FakeCore()..cloud = null;
      final (vault, _) = await pumpApp(tester, core: core, theme: ThemeMode.dark, language: 'fr');
      Navigator.of(tester.element(find.byType(Scaffold).first))
          .push(MaterialPageRoute<void>(builder: (_) => YourDataScreen(vault: vault)));
      await tester.pumpAndSettle();
      // The journey card sits above the count: bring the count into
      // view first (the list builds lazily).
      await tester.scrollUntilVisible(find.text(WellnessData.sharedNone.fr), 200);
      await tester.pumpAndSettle();
      expect(find.text(WellnessData.sharedNone.fr), findsOneWidget);
      expect(
        tester.widget<OutlinedButton>(find.byKey(const ValueKey('data-stop-sharing'))).onPressed,
        isNull,
      );
      await tester.scrollUntilVisible(find.byKey(const ValueKey('data-cloud')), 200);
      await tester.pumpAndSettle();
      final cloud = tester.widget<SwitchListTile>(find.byKey(const ValueKey('data-cloud')));
      expect(cloud.onChanged, isNull);
    });

    testWidgets('on a laptop, in French and the dark theme', (tester) async {
      final core = FakeCore();
      await core.addRecordItem('medication', 'Sertraline', occurredOn: '2026-10-01');
      await core.addJournalEntry('Une page à moi.');
      await pumpApp(tester, core: core, size: laptop, theme: ThemeMode.dark, language: 'fr');
      await goTo(tester, S.placeStory, french: true);
      await scrollTo(tester, find.byKey(const ValueKey('entry-j0')));
      expect(find.text(WellnessToday.entryOpen.fr), findsOneWidget);
      // The page carries the same visibility choice as the check-in:
      // "Just me" picked, "Mira may read" offered, the audiences that
      // do not exist yet disabled.
      expect(find.byKey(const ValueKey('entry-visibility-j0-just-me')), findsOneWidget);
      expect(find.byKey(const ValueKey('entry-visibility-j0-mira')), findsOneWidget);
      expect(
        tester
            .widget<ChoiceChip>(find.byKey(const ValueKey('entry-visibility-j0-just-me')))
            .selected,
        isTrue,
      );
      expect(
        tester
            .widget<ChoiceChip>(find.byKey(const ValueKey('entry-visibility-j0-listener')))
            .onSelected,
        isNull,
      );
      expect(
        tester.widget<Text>(find.byKey(const ValueKey('day-label-2026-11-10'))).data,
        WellnessCommon.today.fr,
      );
      final record = find.byKey(const ValueKey('shelf-record'));
      // The page card grew with the visibility choice, so Story no
      // longer fits on one laptop screen: the shelves are above, so
      // scroll back up to them.
      await tester.scrollUntilVisible(record, -200, scrollable: find.byType(Scrollable).first);
      await tester.pumpAndSettle();
      await tester.ensureVisible(record);
      await tester.pumpAndSettle();
      await tester.tap(record);
      await tester.pumpAndSettle();
      expect(find.text(WellnessRecord.title.fr), findsWidgets);
      expect(find.text(WellnessRecord.kinds['medication']!.fr), findsWidgets);
      expect(find.byTooltip(WellnessRecord.share.fr), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('carrying a memory between Dutiva apps (ADR-0002)', () {
    testWidgets('what arrives is shown in full and nothing is kept until the member says so', (
      tester,
    ) async {
      final core = FakeCore();
      await pumpApp(tester, core: core);
      final before = core.memoryList.length;
      CarryInbox.instance.arrive('  Retire at 60,\r\nslowly.  ');
      await tester.pumpAndSettle();
      expect(find.text(CarryText.receiveTitle.en), findsOneWidget);
      expect(
        tester.widget<TextField>(find.byKey(const ValueKey('carry-text'))).controller!.text,
        'Retire at 60,\nslowly.',
      );
      expect(find.text('Mira won’t read it until you allow it.'), findsOneWidget);
      expect(core.memoryList.length, before);
      // Let it go: nothing kept.
      await tester.tap(find.byKey(const ValueKey('carry-let-go')));
      await tester.pumpAndSettle();
      expect(core.memoryList.length, before);
      // Again, and keep it: a copy, with no consent for Mira.
      CarryInbox.instance.arrive('Retire at 60');
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('carry-keep')));
      await tester.pumpAndSettle();
      final kept = core.memoryList.first;
      expect((kept.text, kept.source, kept.assistantMayRead), ('Retire at 60', 'imported', false));
      expect(find.text(CarryText.kept.en), findsOneWidget);
      expect(CarryInbox.instance.waiting, isNull);
    });

    testWidgets('too long to keep says so, and Keep waits', (tester) async {
      final core = FakeCore();
      await pumpApp(tester, core: core, language: 'fr', theme: ThemeMode.dark);
      CarryInbox.instance.arrive('x' * 4001);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('carry-too-long')), findsOneWidget);
      expect(find.text(CarryText.receiveTitle.fr), findsOneWidget);
      expect(
        tester.widget<FilledButton>(find.byKey(const ValueKey('carry-keep'))).onPressed,
        isNull,
      );
      // Shortened, it can be kept.
      await tester.enterText(find.byKey(const ValueKey('carry-text')), 'x' * 4000);
      await tester.pumpAndSettle();
      expect(
        tester.widget<FilledButton>(find.byKey(const ValueKey('carry-keep'))).onPressed,
        isNotNull,
      );
    });

    testWidgets('a kept memory is sent as its words alone; one kept here only has no send', (
      tester,
    ) async {
      final core = FakeCore();
      final carried = await core.keepCarried('Retire at 60', 'fact', deviceOnly: false);
      final here = await core.remember(
        const NewMemory(
          text: 'Only on this phone',
          kind: 'fact',
          deviceOnly: true,
          assistantMayRead: false,
          imported: false,
        ),
      );
      final sent = <String>[];
      final previous = carryOut;
      carryOut = (text, _) async => sent.add(text);
      addTearDown(() => carryOut = previous);
      await pumpApp(tester, core: core);
      await openMemories(tester);
      expect(find.byKey(ValueKey('memory-send-$here')), findsNothing);
      expect(find.byKey(ValueKey('memory-read-$here')), findsNothing);
      // A carried copy: Mira reads it only once the member allows it.
      final read = find.byKey(ValueKey('memory-read-$carried'));
      await tester.ensureVisible(read);
      await tester.pumpAndSettle();
      await tester.tap(read);
      await tester.pumpAndSettle();
      expect(core.memoryList.firstWhere((m) => m.id == carried).assistantMayRead, isTrue);
      await tester.tap(find.byKey(ValueKey('memory-send-$carried')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('carry-out-text')), findsOneWidget);
      expect(find.textContaining('choose Dutiva Invest next'), findsOneWidget);
      await tester.tap(find.text(CarryText.sendGo.en));
      await tester.pumpAndSettle();
      expect(sent, ['Retire at 60']);
    });
  });

  group('the app lock', () {
    Future<List<String>> pumpLocked(
      WidgetTester tester, {
      required bool lock,
      required List<bool> answers,
    }) async {
      tester.view.physicalSize = phone;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final asked = <String>[];
      final prefs = Prefs(
        themeMode: ThemeMode.light,
        language: 'en',
        lock: lock,
        write: (_, _) async {},
      );
      final vault = Vault(FakeCore(), now: morning);
      await vault.load();
      await tester.pumpWidget(
        WellnessApp(
          boot: Future.value(vault),
          prefs: prefs,
          now: morning,
          unlock: (reason) async {
            asked.add(reason);
            return answers.removeAt(0);
          },
        ),
      );
      await tester.pumpAndSettle();
      return asked;
    }

    testWidgets('locked until the device says it is the member', (tester) async {
      final asked = await pumpLocked(tester, lock: true, answers: [false, true]);
      expect(asked, ['Unlock Dutiva Wellness']);
      expect(find.byKey(const ValueKey('app-locked')), findsOneWidget);
      // The app is under the lock, never shown or reached.
      expect(find.byKey(const ValueKey('feed-for-you')).hitTestable(), findsNothing);
      await tester.tap(find.text(S.unlock.en));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('app-locked')), findsNothing);
      expect(find.byKey(const ValueKey('feed-for-you')), findsOneWidget);
    });

    testWidgets('off, it never asks', (tester) async {
      final asked = await pumpLocked(tester, lock: false, answers: []);
      expect(asked, isEmpty);
      expect(find.byKey(const ValueKey('feed-for-you')), findsOneWidget);
    });
  });

  group('talking with Mira (ADR-0003)', () {
    FakeSpeechDevice device({bool onDevice = true, bool platform = false, bool voice = true}) {
      final d = FakeSpeechDevice(onDevice: onDevice, platform: platform, hasVoice: voice);
      speechDevice = d;
      addTearDown(() => speechDevice = const SpeechDevice());
      return d;
    }

    Future<void> openMira(WidgetTester tester, {bool french = false}) async {
      await openMiraTab(tester, french: french);
    }

    String field(WidgetTester tester, String key) =>
        tester.widget<TextField>(find.byKey(ValueKey(key))).controller!.text;

    for (final (size, language, theme) in [
      (phone, 'en', ThemeMode.light),
      (laptop, 'fr', ThemeMode.dark),
    ]) {
      testWidgets('dictation joins what was written ($language, ${theme.name})', (tester) async {
        final d = device();
        await pumpApp(tester, size: size, language: language, theme: theme);
        final mic = find.byKey(const ValueKey('checkin-mic'));
        expect(mic, findsOneWidget);
        await scrollTo(tester, mic);
        await tester.enterText(find.byKey(const ValueKey('checkin-note')), 'Rested.');
        await tester.tap(mic);
        await tester.pumpAndSettle();
        expect(d.mic.listening, isTrue);
        expect(d.mic.lang, language);
        expect(d.ears, ['device']);
        d.mic.say('I walked by the river');
        await tester.pumpAndSettle();
        expect(field(tester, 'checkin-note'), 'Rested. I walked by the river');
        expect(d.mic.listening, isFalse);
      });
    }

    testWidgets('no way to listen, no mic; the platform only with consent', (tester) async {
      device(onDevice: false, platform: true);
      final core = FakeCore();
      final (vault, _) = await pumpApp(tester, core: core);
      expect(find.byKey(const ValueKey('checkin-mic')), findsNothing);
      // The member allows services outside Canada: the platform's ear.
      core.cloud = true;
      vault.speech.refresh();
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('checkin-mic')), findsOneWidget);
    });

    testWidgets('the device first, then Dutiva’s own service', (tester) async {
      final d = device(onDevice: false);
      final core = FakeCore()..voice = const VoiceCaps(stt: true, tts: false);
      await pumpApp(tester, core: core);
      await scrollTo(tester, find.byKey(const ValueKey('checkin-mic')));
      await tester.tap(find.byKey(const ValueKey('checkin-mic')));
      await tester.pumpAndSettle();
      expect(d.ears, ['server']);
    });

    testWidgets('the ear on the device has Dutiva’s service behind it, for its first download', (
      tester,
    ) async {
      final d = device();
      final core = FakeCore()..voice = const VoiceCaps(stt: true, tts: false);
      await pumpApp(tester, core: core);
      await scrollTo(tester, find.byKey(const ValueKey('checkin-mic')));
      await tester.tap(find.byKey(const ValueKey('checkin-mic')));
      await tester.pumpAndSettle();
      expect(d.ears.first, 'device');
      expect(d.earFallback, isNotNull);
    });

    for (final (size, language, theme) in [
      (phone, 'en', ThemeMode.light),
      (phone, 'fr', ThemeMode.dark),
      (laptop, 'en', ThemeMode.dark),
    ]) {
      testWidgets('the model’s first download shows on the mic, said once '
          '($language, ${theme.name}, ${size.width.round()})', (tester) async {
        final d = device();
        await pumpApp(tester, size: size, language: language, theme: theme);
        await openMira(tester, french: language == 'fr');
        await tester.tap(find.byKey(const ValueKey('mira-mic')));
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('mira-mic-download')), findsNothing);
        d.download.value = 0.25;
        await tester.pump();
        expect(find.byKey(const ValueKey('mira-mic-download')), findsOneWidget);
        final said = language == 'fr' ? WellnessVoice.preparing.fr : WellnessVoice.preparing.en;
        await tester.pump(const Duration(milliseconds: 400));
        expect(find.text(said), findsOneWidget);
        d.download.value = 0.8;
        await tester.pump(const Duration(milliseconds: 400));
        expect(find.text(said), findsOneWidget, reason: 'said once, not on every step');
        d.download.value = null;
        await tester.pumpAndSettle(const Duration(seconds: 5));
        expect(find.byKey(const ValueKey('mira-mic-download')), findsNothing);
        expect(tester.takeException(), isNull);
        d.mic.say('Bonjour');
        await tester.pumpAndSettle();
      });
    }

    testWidgets('a blocked mic says how to allow it', (tester) async {
      final d = device();
      await pumpApp(tester);
      d.mic.failNext = 'denied';
      await scrollTo(tester, find.byKey(const ValueKey('checkin-mic')));
      await tester.tap(find.byKey(const ValueKey('checkin-mic')));
      await tester.pumpAndSettle();
      expect(find.text(WellnessVoice.denied.en), findsOneWidget);
    });

    testWidgets('a mic that cannot start stops being offered, calls included', (tester) async {
      final d = device();
      await pumpApp(tester);
      await openMira(tester);
      expect(find.byKey(const ValueKey('mira-mic')), findsOneWidget);
      expect(find.byKey(const ValueKey('video-start')), findsOneWidget);
      d.mic.failNext = 'unavailable';
      await tester.tap(find.byKey(const ValueKey('mira-mic')));
      await tester.pumpAndSettle();
      // Said once; then nothing that listens is offered for this visit.
      expect(find.text(WellnessVoice.noMic.en), findsOneWidget);
      expect(find.byKey(const ValueKey('mira-mic')), findsNothing);
      expect(find.byKey(const ValueKey('video-start')), findsNothing);
      expect(find.byKey(const ValueKey('call-start')), findsNothing);
    });

    testWidgets('a phrase the service failed keeps the mic, and says what the device said', (
      tester,
    ) async {
      final d = device();
      await pumpApp(tester);
      await openMira(tester);
      d.mic.failNext = 'transcribe';
      d.mic.failDetail = 'ClientException: XMLHttpRequest error';
      await tester.tap(find.byKey(const ValueKey('mira-mic')));
      await tester.pumpAndSettle();
      expect(find.text(WellnessVoice.unavailable.en), findsOneWidget);
      // The mic works: it is still offered.
      expect(find.byKey(const ValueKey('mira-mic')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('mic-details')));
      await tester.pumpAndSettle();
      expect(find.text(WellnessVoice.detailsTitle.en), findsOneWidget);
      expect(find.text('transcribe — ClientException: XMLHttpRequest error'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('mic-detail-copy')));
      await tester.pumpAndSettle();
      expect(find.text(WellnessVoice.detailsTitle.en), findsNothing);
    });

    testWidgets('dictation without cloud AI access says so, and keeps the mic', (tester) async {
      final d = device();
      await pumpApp(tester);
      await openMira(tester);
      d.mic.failNext = 'invite-only';
      await tester.tap(find.byKey(const ValueKey('mira-mic')));
      await tester.pumpAndSettle();
      expect(find.text(WellnessVoice.inviteOnly.en), findsOneWidget);
      expect(find.byKey(const ValueKey('mira-mic')), findsOneWidget);
    });

    testWidgets('her replies read aloud, by hand or as they arrive', (tester) async {
      final d = device();
      final (_, prefs) = await pumpApp(tester);
      await openMira(tester);
      expect(find.byKey(const ValueKey('mira-mic')), findsOneWidget);
      await tester.enterText(find.byKey(const ValueKey('mira-composer')), 'Mornings');
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip(WellnessMira.send.en));
      await tester.pumpAndSettle();
      // Voice replies are off: nothing is said until the member asks.
      expect(d.voiceOut.said, isEmpty);
      final read = find.byWidgetPredicate(
        (w) =>
            w.key is ValueKey<String> &&
            (w.key! as ValueKey<String>).value.startsWith('mira-read-'),
      );
      expect(read, findsOneWidget);
      await tester.tap(read);
      await tester.pumpAndSettle();
      expect(d.voiceOut.said, ['Noted. Walks help you.']);

      prefs.voiceReplies = true;
      await tester.enterText(find.byKey(const ValueKey('mira-composer')), 'Evenings');
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip(WellnessMira.send.en));
      await tester.pumpAndSettle();
      expect(d.voiceOut.said, hasLength(2));
    });

    for (final (size, language) in [(phone, 'en'), (laptop, 'fr')]) {
      testWidgets('a voice call: she hears, answers aloud, and listens again ($language)', (
        tester,
      ) async {
        final d = device();
        final core = FakeCore();
        await pumpApp(tester, core: core, size: size, language: language);
        await openMira(tester, french: language == 'fr');
        await tester.enterText(find.byKey(const ValueKey('mira-composer')), 'half a thought');
        await tester.tap(find.byKey(const ValueKey('call-start')));
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('call-strip')), findsOneWidget);
        expect(find.byKey(const ValueKey('mira-composer')), findsNothing);
        expect(d.awake, [true]);
        expect(d.mic.listening, isTrue);

        d.mic.say('I slept badly');
        await tester.pumpAndSettle();
        expect(core.miraLog.where((m) => m.role == 'member').map((m) => m.content), [
          'I slept badly',
        ]);
        // Sentence by sentence, as her reply streamed.
        expect(d.voiceOut.said, ['Noted.', 'Walks help you.']);
        // Her reply is in the conversation too, and the mic is open again.
        // (Her row in the inbox beside it shows the same line, S4.)
        expect(
          find.descendant(
            of: find.bySemanticsLabel(
              language == 'fr' ? WellnessMira.logLabel.fr : WellnessMira.logLabel.en,
            ),
            matching: find.text('Noted. Walks help you.'),
          ),
          findsOneWidget,
        );
        expect(d.mic.listening, isTrue);

        await tester.tap(find.byKey(const ValueKey('call-end')));
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('call-strip')), findsNothing);
        expect(d.awake, [true, false]);
        expect(d.mic.listening, isFalse);
        // What the member had written before the call is back.
        expect(field(tester, 'mira-composer'), 'half a thought');
      });
    }

    testWidgets('the strip says it listens only once the mic is open', (tester) async {
      final d = device();
      d.mic.readyOnOpen = false;
      await pumpApp(tester);
      await openMira(tester);
      await tester.tap(find.byKey(const ValueKey('call-start')));
      await tester.pumpAndSettle();
      // A permission prompt, or the recognizer starting.
      expect(find.text(WellnessVoice.micOpening.en), findsOneWidget);
      expect(find.text(WellnessVoice.listening.en), findsNothing);
      d.mic.ready();
      await tester.pumpAndSettle();
      expect(find.text(WellnessVoice.listening.en), findsOneWidget);
      // The next phrase opens the mic again: the line waits again.
      d.mic.say('I slept badly');
      await tester.pumpAndSettle();
      expect(find.text(WellnessVoice.micOpening.en), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('call-end')));
      await tester.pumpAndSettle();
    });

    testWidgets('muted, she cannot hear; the strip says so', (tester) async {
      final d = device();
      await pumpApp(tester);
      await openMira(tester);
      await tester.tap(find.byKey(const ValueKey('call-start')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('call-mute')));
      await tester.pumpAndSettle();
      expect(find.text(WellnessVoice.muted.en), findsOneWidget);
      expect(d.mic.cancelled, 1);
      await tester.tap(find.byKey(const ValueKey('call-end')));
      await tester.pumpAndSettle();
    });

    testWidgets('no voice on the device, no call', (tester) async {
      device(voice: false);
      await pumpApp(tester);
      await openMira(tester);
      expect(find.byKey(const ValueKey('call-start')), findsNothing);
      expect(find.byKey(const ValueKey('mira-mic')), findsOneWidget);
    });

    testWidgets('a voice that was slow to start is found again on resume', (tester) async {
      final d = device(voice: false);
      await pumpApp(tester);
      await openMira(tester);
      expect(find.byKey(const ValueKey('call-start')), findsNothing);
      d.hasVoice = true;
      final binding = tester.binding;
      binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      await tester.pump();
      binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('call-start')), findsOneWidget);
    });

    testWidgets('leaving mid-call silences her and closes the mic; returning picks the call up', (
      tester,
    ) async {
      final d = device();
      final core = FakeCore();
      await pumpApp(tester, core: core, size: phone);
      await openMira(tester);
      await tester.tap(find.byKey(const ValueKey('call-start')));
      await tester.pumpAndSettle();
      expect(d.mic.listening, isTrue);

      // The app leaves for the background: her voice stops (nothing was
      // playing here — the speaker stops), the mic closes, and the call
      // itself stays on the strip.
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await tester.pumpAndSettle();
      expect(d.mic.listening, isFalse);
      expect(d.mic.cancelled, 1);
      expect(find.byKey(const ValueKey('call-strip')), findsOneWidget);

      // Back in front the mic the machine wanted re-opens, and the call
      // hears again.
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(d.mic.listening, isTrue);
      d.mic.say('I slept badly');
      await tester.pumpAndSettle();
      expect(d.voiceOut.said, isNotEmpty);

      await tester.tap(find.byKey(const ValueKey('call-end')));
      await tester.pumpAndSettle();
    });
  });

  group('June’s voice: the speaking plan and exact speech (C2, ADR-0004)', () {
    const safety = 'If you are thinking of hurting yourself, call or text 9-8-8.';

    /// A device with a player, the platform voice where [voice], and a
    /// recorded pack in june@1 holding her greeting (both languages) and a
    /// safety reply in English.
    FakeSpeechDevice device({bool voice = false}) {
      final d = FakeSpeechDevice(
        hasVoice: voice,
        hasPlayer: true,
        pack: fakePack(
          lines: [
            (WellnessVoice.greeting.en, 'en', false),
            (WellnessVoice.greeting.fr, 'fr', false),
            (safety, 'en', true),
          ],
        ),
      );
      speechDevice = d;
      addTearDown(() => speechDevice = const SpeechDevice());
      return d;
    }

    /// The service speaks [lang] in June's voice (the speak action a test
    /// stands in for: it is not built yet).
    FakeCore june(String lang) => FakeCore()
      ..voice = const VoiceCaps(stt: false, tts: true)
      ..serverVoices[lang] = 'june@1';

    Future<void> openMira(WidgetTester tester, {bool french = false}) async {
      await openMiraTab(tester, french: french);
    }

    MiraEvent delta(String text, {bool safety = false}) => MiraEvent(
      kind: MiraEventKind.delta,
      text: text,
      tools: const [],
      proposals: const [],
      safety: safety,
    );

    /// Lets silent lines run their course on the speaker's clock.
    Future<void> runOut(WidgetTester tester) async {
      for (var i = 0; i < 80; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      await tester.pumpAndSettle();
    }

    for (final (size, language, theme) in [
      (phone, 'en', ThemeMode.light),
      (laptop, 'fr', ThemeMode.dark),
    ]) {
      testWidgets(
        'a video call in June’s voice: her greeting from the recording, her reply from the '
        'server, her lips exact ($language, ${theme.name})',
        (tester) async {
          final d = device(voice: true);
          final core = june(language);
          final fr = language == 'fr';
          await pumpApp(tester, core: core, size: size, language: language, theme: theme);
          await openMira(tester, french: fr);
          // A call in June's voice: the platform voice reads nothing aloud.
          expect(find.byKey(const ValueKey('call-start')), findsOneWidget);
          expect(find.byKey(const ValueKey('mira-mic')), findsOneWidget);
          await tester.tap(find.byKey(const ValueKey('video-start')));
          await tester.pumpAndSettle();
          final greeting = fr ? WellnessVoice.greeting.fr : WellnessVoice.greeting.en;
          expect(core.recordedSaid, [greeting]);
          expect(core.serverSaid, isEmpty);
          expect(d.playerOut.lines.single.ended, isTrue);
          expect(core.lines.single.exact, isTrue);
          expect(
            find.text(fr ? WellnessVoice.captionsOnly.fr : WellnessVoice.captionsOnly.en),
            findsNothing,
          );
          expect(d.mic.listening, isTrue);

          d.mic.say('I slept badly');
          await tester.pumpAndSettle();
          expect(core.serverSaid, ['Noted. Walks help you.']);
          expect(core.serverTrusted, everyElement(isNotNull));
          expect(d.playerOut.lines, hasLength(2));
          expect(core.lines.map((l) => l.exact), [true, true]);
          expect(d.voiceOut.said, isEmpty);
          expect(d.mic.listening, isTrue);
          await tester.tap(find.byKey(const ValueKey('video-end')));
          await tester.pumpAndSettle();
          expect(d.awake, [true, false]);
        },
      );
    }

    testWidgets('the exact server voice does not depend on legacy plain-audio TTS', (tester) async {
      device();
      final core = june('en')
        ..voice = const VoiceCaps(stt: true, tts: false)
        ..miraReply = [delta('Noted. Walks help you.')];
      await pumpApp(tester, core: core);
      await openMira(tester);
      await tester.enterText(find.byKey(const ValueKey('mira-composer')), 'Mornings');
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip(WellnessMira.send.en));
      await tester.pumpAndSettle();
      // Exact server speech is the call's voice; it does not widen the
      // platform-voice read-aloud contract.
      expect(
        find.byWidgetPredicate(
          (w) =>
              w.key is ValueKey<String> &&
              (w.key! as ValueKey<String>).value.startsWith('mira-read-'),
        ),
        findsNothing,
      );
      expect(find.byKey(const ValueKey('call-start')), findsOneWidget);
    });

    /// A device whose local June loads, with facts the core accepts.
    const deviceFacts = LocalFacts(
      freeMemMb: 4000,
      abi64: true,
      powerSaver: false,
      thermal: 0,
      warmupSpeed: 3,
      cpuDotprodFp16: true,
    );

    for (final (size, language, theme) in [
      (phone, 'en', ThemeMode.light),
      (laptop, 'fr', ThemeMode.dark),
    ]) {
      testWidgets('a video call with June on the device: English through the local engine, '
          'French never ($language, ${theme.name})', (tester) async {
        final local = FakeLocalVoice();
        final d = device(voice: true)..juneOut = (local, deviceFacts);
        final core = june(language);
        final fr = language == 'fr';
        await pumpApp(tester, core: core, size: size, language: language, theme: theme);
        await openMira(tester, french: fr);
        expect(find.byKey(const ValueKey('call-start')), findsOneWidget);
        await tester.tap(find.byKey(const ValueKey('video-start')));
        await tester.pumpAndSettle();
        final greeting = fr ? WellnessVoice.greeting.fr : WellnessVoice.greeting.en;
        if (fr) {
          // The local engine is English-only: French keeps the server
          // plan — greeting from the june@1 recording, replies via
          // the server. The local engine is never asked.
          expect(local.said, isEmpty);
          expect(core.serverSaid, isEmpty);
          expect(core.recordedSaid, [greeting]);
        } else {
          expect(local.said, [(greeting, false)]);
          expect(core.serverSaid, isEmpty);
        }
        expect(d.playerOut.lines.single.ended, isTrue);
        expect(
          find.text(fr ? WellnessVoice.captionsOnly.fr : WellnessVoice.captionsOnly.en),
          findsNothing,
        );

        d.mic.say('I slept badly');
        await tester.pumpAndSettle();
        if (fr) {
          expect(core.serverSaid, ['Noted. Walks help you.']);
          expect(core.serverTrusted, everyElement(isNotNull));
          expect(local.said, isEmpty);
        } else {
          expect(core.serverSaid, isEmpty);
          expect(local.said.map((s) => s.$1), [greeting, 'Noted.', 'Walks help you.']);
          expect(local.said.every((s) => !s.$2), isTrue);
        }
        await tester.tap(find.byKey(const ValueKey('video-end')));
        await tester.pumpAndSettle();
        if (!fr) expect(local.cancels, greaterThan(0));
      });
    }

    testWidgets('a server-voice call permits only the final filed replacement', (tester) async {
      final d = device();
      final core = june('en')
        ..miraReply = [
          delta('**Obsolete** streaming words. '),
          MiraEvent(
            kind: MiraEventKind.replace,
            text: '**Final.** Walks help you.',
            messageId: '',
            tools: const [],
            proposals: const [],
            safety: false,
          ),
        ];
      await pumpApp(tester, core: core);
      await openMira(tester);
      await tester.tap(find.byKey(const ValueKey('call-start')));
      await tester.pumpAndSettle();
      d.mic.say('I slept badly');
      await tester.pumpAndSettle();
      final reply = core.miraLog.lastWhere((m) => m.role == 'mira');
      expect(core.serverSaid, ['**Final.** Walks help you.']);
      expect(core.serverTrusted, [reply.id]);
      await tester.tap(find.byKey(const ValueKey('call-end')));
      await tester.pumpAndSettle();
    });

    testWidgets('a line June cannot say finishes in captions; the call goes on in her voice', (
      tester,
    ) async {
      final d = device(voice: true);
      final core = june('en')
        ..serverFails = const Failure(kind: FailureKind.server, code: 'voice_timeout');
      await pumpApp(tester, core: core);
      await openMira(tester);
      await tester.tap(find.byKey(const ValueKey('call-start')));
      await tester.pumpAndSettle();
      // Her voice, not captions: the strip says so.
      expect(find.text(WellnessVoice.callTitle.en), findsWidgets);
      d.mic.say('I slept badly');
      await tester.pump();
      await tester.pump();
      await runOut(tester);
      expect(core.serverSaid, ['Noted. Walks help you.']);
      // It finished in captions, never in the platform voice.
      expect(d.voiceOut.said, isEmpty);
      expect(core.lines.map((l) => (l.caption, l.exact, l.silent)), [
        ('Noted. Walks help you.', true, false),
        ('Noted. Walks help you.', false, true),
      ]);
      // Her voice failed: the strip says so (the core's note), not that she
      // is speaking.
      expect(find.text(WellnessVoice.noVoice.en), findsWidgets);
      expect(d.mic.listening, isTrue);

      // The server answers again: the next line is June's.
      core.serverFails = null;
      d.mic.say('Thanks');
      await tester.pumpAndSettle();
      expect(core.lines.skip(2).map((l) => l.exact), [true]);
      await tester.tap(find.byKey(const ValueKey('call-end')));
      await tester.pumpAndSettle();
    });

    testWidgets('a safety reply is never sent to the server: it plays from the recording', (
      tester,
    ) async {
      final d = device();
      final core = june('en')
        ..miraReply = [
          delta('You matter. ', safety: true),
          MiraEvent(
            kind: MiraEventKind.replace,
            text: safety,
            messageId: '',
            tools: const [],
            proposals: const [],
            safety: false,
          ),
        ];
      await pumpApp(tester, core: core);
      await openMira(tester);
      await tester.tap(find.byKey(const ValueKey('call-start')));
      await tester.pumpAndSettle();
      d.mic.say('I feel unsafe');
      await tester.pumpAndSettle();
      expect(core.serverSaid, isEmpty);
      expect(core.recordedSaid, [safety]);
      expect(d.playerOut.lines, hasLength(1));
      expect(d.voiceOut.said, isEmpty);
      await tester.tap(find.byKey(const ValueKey('call-end')));
      await tester.pumpAndSettle();
    });

    for (final language in ['en', 'fr']) {
      testWidgets(
        'a safety reply with no recording, in a call in June’s voice: the platform voice reads '
        'it, never the server ($language)',
        (tester) async {
          final d = device(voice: true);
          // Worded otherwise than the pack's line, and in two sentences:
          // only the server's mark makes it a safety reply.
          final core = june(language)
            ..miraReply = [
              delta('Noted. '),
              delta('You matter. ', safety: true),
              delta('Call or text 9-8-8 now.'),
            ];
          await pumpApp(tester, core: core, language: language);
          await openMira(tester, french: language == 'fr');
          await tester.tap(find.byKey(const ValueKey('call-start')));
          await tester.pumpAndSettle();
          d.mic.say('I feel unsafe');
          await tester.pumpAndSettle();
          // Buffered exact speech cannot separate a reply that turns unsafe
          // mid-stream, so the whole reply stays out of the generated voice.
          expect(core.serverSaid, isEmpty);
          expect(core.recordedSaid, isEmpty);
          expect(d.voiceOut.said, ['Noted. You matter. Call or text 9 8 8 now.']);
          await tester.tap(find.byKey(const ValueKey('call-end')));
          await tester.pumpAndSettle();
        },
      );
    }

    testWidgets('a safety reply with no recording and no platform voice is captions, never June', (
      tester,
    ) async {
      final d = device();
      final core = june('en')..miraReply = [delta('Stay with me. ', safety: true)];
      await pumpApp(tester, core: core);
      await openMira(tester);
      await tester.tap(find.byKey(const ValueKey('call-start')));
      await tester.pumpAndSettle();
      d.mic.say('I feel unsafe');
      await tester.pump();
      await tester.pump();
      await runOut(tester);
      expect(core.serverSaid, isEmpty, reason: 'never June');
      expect(d.voiceOut.said, isEmpty);
      expect(core.lines.single.silent, isTrue);
      await tester.tap(find.byKey(const ValueKey('call-end')));
      await tester.pumpAndSettle();
    });

    testWidgets(
      'a pack with no approved recipe reports no voice: an untrusted greeting is captions',
      (tester) async {
        final d = FakeSpeechDevice(
          hasVoice: false,
          hasPlayer: true,
          pack: fakePack(approved: false, lines: [(WellnessVoice.greeting.en, 'en', false)]),
        );
        speechDevice = d;
        addTearDown(() => speechDevice = const SpeechDevice());
        final core = june('en');
        await pumpApp(tester, core: core);
        await openMira(tester);
        await tester.tap(find.byKey(const ValueKey('video-start')));
        await tester.pumpAndSettle();
        expect(core.recordedSaid, isEmpty);
        expect(core.serverSaid, isEmpty);
        expect(core.serverTrusted, [null]);
        await tester.tap(find.byKey(const ValueKey('video-end')));
        await tester.pumpAndSettle();
      },
    );

    testWidgets(
      'on the platform voice, a safety reply plays from the recording, and the pace stays the '
      'platform voice’s',
      (tester) async {
        final d = device(voice: true);
        final core = FakeCore()
          ..miraReply = [
            delta('Noted. '),
            delta('$safety ', safety: true),
            delta('Walks help you.'),
          ];
        await pumpApp(tester, core: core);
        await openMira(tester);
        // No June on the server: her ordinary lines are the platform voice's.
        expect(find.byKey(const ValueKey('call-start')), findsOneWidget);
        await tester.tap(find.byKey(const ValueKey('call-start')));
        await tester.pumpAndSettle();
        d.mic.say('I feel unsafe');
        await tester.pumpAndSettle();
        expect(d.voiceOut.said, ['Noted.', 'Walks help you.']);
        expect(core.recordedSaid, [safety]);
        expect(core.serverSaid, isEmpty);
        expect(core.lines.map((l) => (l.exact, l.pace)), [
          (false, 1.0),
          (true, 1.25),
          // Learned from the platform voice's first line; the recorded
          // line between them taught nothing.
          (false, 1.25),
        ]);
        await tester.tap(find.byKey(const ValueKey('call-end')));
        await tester.pumpAndSettle();
      },
    );

    testWidgets('with no player, no pack and no June: the platform voice, as before', (
      tester,
    ) async {
      final d = FakeSpeechDevice(pack: fakePack(lines: [(safety, 'en', true)]));
      speechDevice = d;
      addTearDown(() => speechDevice = const SpeechDevice());
      final core = june('en')..miraReply = [delta(safety, safety: true)];
      await pumpApp(tester, core: core);
      await openMira(tester);
      await tester.tap(find.byKey(const ValueKey('call-start')));
      await tester.pumpAndSettle();
      d.mic.say('I feel unsafe');
      await tester.pumpAndSettle();
      // The device cannot play exact speech: no pack, no June; the
      // platform voice reads even the safety reply.
      expect(core.serverSaid, isEmpty);
      expect(core.recordedSaid, isEmpty);
      expect(d.voiceOut.said, [safety.replaceAll('9-8-8', '9 8 8')]);
      await tester.tap(find.byKey(const ValueKey('call-end')));
      await tester.pumpAndSettle();
    });
  });

  group('Mira’s figure and the video call (C1)', () {
    FakeSpeechDevice device({bool voice = true}) {
      final d = FakeSpeechDevice(hasVoice: voice);
      speechDevice = d;
      addTearDown(() => speechDevice = const SpeechDevice());
      return d;
    }

    Future<void> openMira(WidgetTester tester, {bool french = false}) async {
      await openMiraTab(tester, french: french);
    }

    /// The controller of the figure under [key].
    MiraController figure(WidgetTester tester, String key) => tester
        .widget<MiraFigure>(
          find.descendant(of: find.byKey(ValueKey(key)), matching: find.byType(MiraFigure)),
        )
        .controller;

    /// The caption: what she has said, and what is still to come.
    (String, String) caption(WidgetTester tester) {
      final text = tester.widget<Text>(find.byKey(const ValueKey('video-caption')));
      final spans = (text.textSpan! as TextSpan).children!.cast<TextSpan>();
      return (spans[0].text!, spans[1].text!);
    }

    Finder composer() => find.byKey(const ValueKey('mira-composer'));

    /// Lets her silent lines run their course: they move on her speaker's
    /// clock, which ticks whether or not a frame is drawn.
    Future<void> runOut(WidgetTester tester) async {
      for (var i = 0; i < 80; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      await tester.pumpAndSettle();
    }

    for (final (size, language, theme) in [
      (phone, 'en', ThemeMode.light),
      (laptop, 'fr', ThemeMode.dark),
    ]) {
      testWidgets(
        'a video call: she greets, captions fill as her words arrive, and the call goes on '
        '($language, ${theme.name})',
        (tester) async {
          final d = device()..voiceOut.hold = true;
          final core = FakeCore();
          final fr = language == 'fr';
          await pumpApp(tester, core: core, size: size, language: language, theme: theme);
          await openMira(tester, french: fr);
          expect(find.byKey(const ValueKey('call-start')), findsOneWidget);
          await tester.tap(find.byKey(const ValueKey('video-start')));
          await tester.pumpAndSettle();
          expect(find.byKey(const ValueKey('video-call')), findsOneWidget);

          // She greets before she listens: smiling, waving, her words as
          // captions, none said yet.
          final greeting = fr ? WellnessVoice.greeting.fr : WellnessVoice.greeting.en;
          expect(d.voiceOut.said, [greeting]);
          expect(d.mic.listening, isFalse);
          var face = figure(tester, 'video-figure');
          expect(face.expression, MiraExpression.smile);
          expect(face.gesture, MiraGesture.wave);
          expect(face.voice, isNotNull);
          expect(caption(tester), ('', greeting));
          // A screen reader hears the whole line once, not word by word.
          final live = tester.widget<Semantics>(find.byKey(const ValueKey('video-live')));
          expect(live.properties.liveRegion, isTrue);
          expect(live.properties.label, greeting);
          // Its own node in the tree a screen reader reads, not merged into
          // the panel's tap target.
          expect(
            tester.getSemantics(find.byKey(const ValueKey('video-live'))),
            isSemantics(label: greeting, isLiveRegion: true),
          );

          // Word by word, the part said darkens.
          final at = greeting.indexOf('Mira');
          d.voiceOut.word(at);
          await tester.pump();
          final said = greeting.substring(0, greeting.indexOf(' ', at));
          expect(caption(tester), (said, greeting.substring(said.length)));
          expect(core.lines.single.events, ['start', 'word $at']);
          expect(
            tester.getSemantics(find.byKey(const ValueKey('video-live'))),
            isSemantics(label: greeting, isLiveRegion: true),
          );

          // Her greeting over, she listens.
          d.voiceOut.finish();
          await tester.pumpAndSettle();
          expect(caption(tester), (greeting, ''));
          expect(d.mic.listening, isTrue);
          expect(d.awake, [true]);
          face = figure(tester, 'video-figure');
          expect(face.expression, MiraExpression.listening);
          expect(face.voice, isNull);

          // Her reply, sentence by sentence, each on its own line.
          d.mic.say('I slept badly');
          await tester.pumpAndSettle();
          expect(d.voiceOut.said, [greeting, 'Noted.', 'Walks help you.']);
          expect(caption(tester), ('', 'Noted.'));
          expect(figure(tester, 'video-figure').expression, MiraExpression.neutral);
          expect(figure(tester, 'video-figure').voice, isNotNull);
          // The pace her greeting taught carries to her reply.
          expect(core.lines.map((l) => l.pace), [1.0, 1.25, 1.25]);
          d.voiceOut.finish();
          await tester.pumpAndSettle();
          expect(caption(tester), ('Walks help you.', ''));
          expect(d.mic.listening, isTrue);
          expect(figure(tester, 'video-figure').voice, isNull);

          // Back: the call goes on in the strip, her face beside it.
          await tester.tap(find.byKey(const ValueKey('video-back')));
          await tester.pumpAndSettle();
          expect(find.byKey(const ValueKey('video-call')), findsNothing);
          expect(find.byKey(const ValueKey('call-strip')), findsOneWidget);
          expect(figure(tester, 'call-face').view, MiraView.close);
          expect(figure(tester, 'call-face').expression, MiraExpression.listening);
          expect(d.mic.listening, isTrue);

          // And back to her, with no second greeting; then the call ends.
          await tester.tap(find.byKey(const ValueKey('call-video')));
          await tester.pumpAndSettle();
          expect(find.byKey(const ValueKey('video-call')), findsOneWidget);
          expect(d.voiceOut.said, hasLength(3));
          await tester.tap(find.byKey(const ValueKey('video-end')));
          await tester.pumpAndSettle();
          expect(find.byKey(const ValueKey('video-call')), findsNothing);
          expect(find.byKey(const ValueKey('call-strip')), findsNothing);
          expect(composer(), findsOneWidget);
          expect(d.awake, [true, false]);
          expect(d.mic.listening, isFalse);
        },
      );
    }

    testWidgets('mute and end work; the notice shows in the strip and in the video call', (
      tester,
    ) async {
      final d = device();
      await pumpApp(tester);
      await openMira(tester);
      await tester.tap(find.byKey(const ValueKey('call-start')));
      await tester.pumpAndSettle();
      // The strip carries the notice now that it replaces the composer.
      const notice = WellnessCommon.miraDisclaimer;
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('call-strip')),
          matching: find.text(notice.en),
        ),
        findsOneWidget,
      );
      expect(find.text(notice.en), findsOneWidget);
      expect(figure(tester, 'call-face').expression, MiraExpression.listening);

      // The same call, as the video call: no greeting for a call already on.
      await tester.tap(find.byKey(const ValueKey('call-video')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('video-notice')), findsOneWidget);
      expect(find.text(notice.en), findsOneWidget);
      expect(find.text(WellnessVoice.cameraOff.en), findsOneWidget);
      expect(d.voiceOut.said, isEmpty);

      await tester.tap(find.byKey(const ValueKey('video-mute')));
      await tester.pumpAndSettle();
      expect(find.text(WellnessVoice.muted.en), findsOneWidget);
      expect(d.mic.cancelled, 1);
      expect(d.mic.listening, isFalse);
      // She cannot hear: she does not look as if she does.
      expect(figure(tester, 'video-figure').expression, MiraExpression.neutral);
      await tester.tap(find.byKey(const ValueKey('video-mute')));
      await tester.pumpAndSettle();
      expect(d.mic.listening, isTrue);

      await tester.tap(find.byKey(const ValueKey('video-end')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('video-call')), findsNothing);
      expect(find.byKey(const ValueKey('call-strip')), findsNothing);
      expect(d.awake, [true, false]);
      expect(d.mic.listening, isFalse);
    });

    testWidgets('a tap during her greeting lets the member speak at once', (tester) async {
      final d = device()..voiceOut.hold = true;
      await pumpApp(tester);
      await openMira(tester);
      await tester.tap(find.byKey(const ValueKey('video-start')));
      await tester.pumpAndSettle();
      expect(find.text(WellnessVoice.speaking.en), findsOneWidget);
      expect(d.mic.listening, isFalse);
      await tester.tap(find.byKey(const ValueKey('video-line')));
      await tester.pumpAndSettle();
      expect(d.voiceOut.stops, 1);
      expect(d.mic.listening, isTrue);
      // The caption keeps her whole line.
      expect(caption(tester), (WellnessVoice.greeting.en, ''));
      await tester.tap(find.byKey(const ValueKey('video-end')));
      await tester.pumpAndSettle();
    });

    testWidgets('muted, a tap leaves her greeting alone (taps wait while muted)', (tester) async {
      final d = device()..voiceOut.hold = true;
      await pumpApp(tester);
      await openMira(tester);
      await tester.tap(find.byKey(const ValueKey('video-start')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('video-mute')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('video-line')));
      await tester.pumpAndSettle();
      expect(d.voiceOut.stops, 0);
      expect(d.voiceOut.saying, WellnessVoice.greeting.en);
      expect(d.mic.opened, 0);
      await tester.tap(find.byKey(const ValueKey('video-end')));
      await tester.pumpAndSettle();
    });

    testWidgets('tap-to-talk chosen during her greeting: she finishes, the mic stays closed', (
      tester,
    ) async {
      final d = device()..voiceOut.hold = true;
      await pumpApp(tester);
      await openMira(tester);
      await tester.tap(find.byKey(const ValueKey('video-start')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('video-mode')));
      await tester.pumpAndSettle();
      expect(d.voiceOut.saying, WellnessVoice.greeting.en);
      d.voiceOut.finish();
      await tester.pumpAndSettle();
      expect(d.mic.opened, 0);
      expect(d.mic.listening, isFalse);
      expect(find.text(WellnessVoice.pttHint.en), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('video-end')));
      await tester.pumpAndSettle();
    });

    testWidgets('her lips may stop before her voice; her turn ends with the voice', (tester) async {
      final d = device()..voiceOut.hold = true;
      final core = FakeCore();
      await pumpApp(tester, core: core);
      await openMira(tester);
      await tester.tap(find.byKey(const ValueKey('call-start')));
      await tester.pumpAndSettle();
      d.mic.say('I slept badly');
      await tester.pumpAndSettle();
      expect(d.voiceOut.said, ['Noted.', 'Walks help you.']);
      // The core gives up on her voice (too slow): her lips stop, she is
      // still speaking, and the mic stays closed until the voice ends.
      for (final l in core.lines) {
        l.giveUp();
      }
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump(const Duration(milliseconds: 100));
      expect(d.mic.listening, isFalse);
      expect(d.voiceOut.saying, 'Noted.');
      d.voiceOut.finish();
      await tester.pumpAndSettle();
      expect(d.mic.listening, isTrue);

      // Again, and End: the voice falls silent with the call.
      d.mic.say('Thanks');
      await tester.pumpAndSettle();
      for (final l in core.lines.skip(2)) {
        l.giveUp();
      }
      await tester.pump(const Duration(milliseconds: 100));
      await tester.tap(find.byKey(const ValueKey('call-end')));
      await tester.pumpAndSettle();
      expect(d.voiceOut.stops, 1);
      expect(d.voiceOut.saying, isNull);
    });

    testWidgets('with no voice on the device, the video call is captions alone', (tester) async {
      final d = device(voice: false);
      final core = FakeCore();
      await pumpApp(tester, core: core);
      await openMira(tester);
      expect(find.byKey(const ValueKey('call-start')), findsNothing);
      await tester.tap(find.byKey(const ValueKey('video-start')));
      await tester.pump();
      await tester.pump();
      expect(find.text(WellnessVoice.captionsOnly.en), findsOneWidget);
      // Her greeting runs on the clock, word by word, then she listens.
      final greeting = WellnessVoice.greeting.en;
      final (said, rest) = caption(tester);
      expect(said, isNotEmpty);
      expect(rest, isNotEmpty);
      expect(said + rest, greeting);
      expect(d.mic.listening, isFalse);
      // She replies in captions, and the line says so.
      expect(find.text(WellnessVoice.speakingCaptions.en), findsWidgets);
      expect(find.text(WellnessVoice.speaking.en), findsNothing);
      await runOut(tester);
      expect(caption(tester), (greeting, ''));
      expect(d.mic.listening, isTrue);

      d.mic.say('I slept badly');
      await runOut(tester);
      expect(caption(tester), ('Walks help you.', ''));
      expect(d.mic.listening, isTrue);
      expect(d.voiceOut.said, isEmpty);
      expect(core.lines.map((l) => (l.caption, l.silent)), [
        (WellnessVoice.greeting.en, true),
        ('Noted.', true),
        ('Walks help you.', true),
      ]);
      // Back to the conversation: the strip names a call in captions.
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('call-strip')), findsOneWidget);
      expect(find.text(WellnessVoice.callCaptions.en), findsWidgets);
      expect(find.text(WellnessVoice.callTitle.en), findsNothing);
      await tester.tap(find.byKey(const ValueKey('call-end')));
      await tester.pumpAndSettle();
      expect(d.awake, [true, false]);
    });

    testWidgets('the voice is given the spoken form; the caption keeps her words', (tester) async {
      final d = device()..voiceOut.hold = true;
      final core = FakeCore()
        ..miraReply = [
          MiraEvent(
            kind: MiraEventKind.delta,
            text: 'Call or text 9-8-8 any time.',
            tools: const [],
            proposals: const [],
            safety: false,
          ),
        ];
      await pumpApp(tester, core: core);
      await openMira(tester);
      await tester.tap(find.byKey(const ValueKey('call-start')));
      await tester.pumpAndSettle();
      d.mic.say('Is there someone to call?');
      await tester.pumpAndSettle();
      expect(d.voiceOut.said, ['Call or text 9 8 8 any time.']);
      await tester.tap(find.byKey(const ValueKey('call-video')));
      await tester.pumpAndSettle();
      expect(caption(tester), ('', 'Call or text 9-8-8 any time.'));
      d.voiceOut.word(d.voiceOut.saying!.indexOf('9'));
      await tester.pump();
      expect(caption(tester), ('Call or text 9-8-8', ' any time.'));
      d.voiceOut.finish();
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('video-end')));
      await tester.pumpAndSettle();
    });

    for (final (size, language, theme) in [
      (phone, 'en', ThemeMode.light),
      (laptop, 'fr', ThemeMode.dark),
    ]) {
      testWidgets(
        'her tab: she sits atop an empty conversation, then in the app bar, listening as the '
        'member writes and thinking as she replies ($language, ${theme.name})',
        (tester) async {
          final core = FakeCore();
          final fr = language == 'fr';
          await pumpApp(tester, core: core, size: size, language: language, theme: theme);
          await openMira(tester, french: fr);
          expect(find.byKey(const ValueKey('mira-figure')), findsOneWidget);
          expect(find.byKey(const ValueKey('mira-figure-bar')), findsNothing);
          // One notice on the screen: the composer's.
          expect(
            find.text(
              fr ? WellnessCommon.miraDisclaimer.fr : WellnessCommon.miraDisclaimer.en,
              findRichText: true,
            ),
            findsOneWidget,
          );
          expect(
            find.bySemanticsLabel(fr ? WellnessVoice.figure.fr : WellnessVoice.figure.en),
            findsOneWidget,
          );
          expect(figure(tester, 'mira-figure').expression, MiraExpression.neutral);
          expect(figure(tester, 'mira-figure').view, MiraView.half);

          await tester.enterText(composer(), 'Rough morning.');
          await tester.pump();
          expect(figure(tester, 'mira-figure').expression, MiraExpression.listening);

          core.miraGate = Completer<void>();
          await tester.tap(find.byTooltip(fr ? WellnessMira.send.fr : WellnessMira.send.en));
          await tester.pump();
          await tester.pump();
          expect(find.byKey(const ValueKey('mira-figure')), findsNothing);
          expect(figure(tester, 'mira-figure-bar').expression, MiraExpression.thinking);
          expect(figure(tester, 'mira-figure-bar').view, MiraView.close);
          core.miraGate!.complete();
          await tester.pumpAndSettle();
          // Her reply is in the conversation; her row in the inbox
          // beside it shows the same line as its preview (S4).
          expect(
            find.descendant(
              of: find.bySemanticsLabel(fr ? WellnessMira.logLabel.fr : WellnessMira.logLabel.en),
              matching: find.text('Noted. Walks help you.'),
            ),
            findsOneWidget,
          );
          expect(figure(tester, 'mira-figure-bar').expression, MiraExpression.neutral);
        },
      );
    }

    for (final (size, beside, view) in [
      (const Size(820, 390), true, MiraView.close), // a phone held sideways
      (const Size(768, 1024), false, MiraView.half), // a tablet upright
    ]) {
      testWidgets('${beside ? 'sideways' : 'a tablet upright'}: the call beside her or below', (
        tester,
      ) async {
        device();
        await pumpApp(tester, size: size);
        await openMira(tester);
        await tester.tap(find.byKey(const ValueKey('video-start')));
        await tester.pumpAndSettle();
        final stage = tester.getRect(find.byKey(const ValueKey('video-figure')));
        final panel = tester.getRect(find.byKey(const ValueKey('video-panel')));
        final header = tester.getRect(find.byKey(const ValueKey('video-header')));
        // She fills the screen; the panels sit over her room, on their own
        // surfaces.
        expect(stage.size, size);
        expect(figure(tester, 'video-figure').view, view);
        // Every control is in reach, without scrolling.
        for (final key in ['video-back', 'video-mute', 'video-mode', 'video-end']) {
          final control = tester.getRect(find.byKey(ValueKey(key)));
          expect(Offset.zero & size, _contains(control), reason: key);
        }
        if (beside) {
          expect(panel.left, greaterThan(size.width / 2));
          expect(header.left, panel.left);
          expect(header.bottom, lessThanOrEqualTo(panel.top));
        } else {
          expect(panel.bottom, greaterThan(size.height * .8));
          expect(header.top, lessThan(size.height * .2));
          expect(panel.width, lessThanOrEqualTo(wellnessReadingColumn));
        }
        await tester.tap(find.byKey(const ValueKey('video-end')));
        await tester.pumpAndSettle();
      });
    }

    for (final (size, scale) in [(const Size(390, 760), 1.5), (const Size(360, 640), 2.0)]) {
      testWidgets('upright at ${scale}x text: the panel never covers Back or the notice', (
        tester,
      ) async {
        device().voiceOut.hold = true;
        await pumpApp(tester, size: size);
        await openMira(tester);
        await tester.tap(find.byKey(const ValueKey('video-start')));
        await tester.pumpAndSettle();
        tester.platformDispatcher.textScaleFactorTestValue = scale;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        final panel = tester.getRect(find.byKey(const ValueKey('video-panel')));
        for (final key in ['video-back', 'video-notice']) {
          final r = tester.getRect(find.byKey(ValueKey(key)));
          expect(r.overlaps(panel), isFalse, reason: '$key under the panel');
        }
        expect(find.byKey(const ValueKey('video-back')).hitTestable(), findsOneWidget);
        expect(
          Offset.zero & size,
          _contains(tester.getRect(find.byKey(const ValueKey('video-back')))),
        );
        // Where the two do not fit, the column scrolls to the controls.
        for (final key in ['video-mute', 'video-end']) {
          await tester.ensureVisible(find.byKey(ValueKey(key)));
          await tester.pumpAndSettle();
          expect(
            Offset.zero & size,
            _contains(tester.getRect(find.byKey(ValueKey(key)))),
            reason: key,
          );
        }
        tester.platformDispatcher.clearTextScaleFactorTestValue();
        await tester.tap(find.byKey(const ValueKey('video-end')));
        await tester.pumpAndSettle();
      });
    }

    testWidgets('under reduced motion the call is the same, and her mouth still has a voice', (
      tester,
    ) async {
      tester.platformDispatcher.accessibilityFeaturesTestValue = const FakeAccessibilityFeatures(
        disableAnimations: true,
      );
      addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
      final d = device()..voiceOut.hold = true;
      await pumpApp(tester, size: laptop, language: 'fr', theme: ThemeMode.dark);
      await openMira(tester, french: true);
      await tester.tap(find.byKey(const ValueKey('video-start')));
      await tester.pumpAndSettle();
      final stage = find.byKey(const ValueKey('video-figure'));
      expect(MediaQuery.disableAnimationsOf(tester.element(stage)), isTrue);
      expect(figure(tester, 'video-figure').voice, isNotNull);
      d.voiceOut.finish();
      await tester.pumpAndSettle();
      expect(d.mic.listening, isTrue);
      expect(figure(tester, 'video-figure').expression, MiraExpression.listening);
      await tester.tap(find.byKey(const ValueKey('video-end')));
      await tester.pumpAndSettle();
    });

    testWidgets('with the app lock on, the video call goes as the app does: never over the lock', (
      tester,
    ) async {
      final d = device();
      tester.view.physicalSize = phone;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final answers = [true, false];
      final prefs = Prefs(
        themeMode: ThemeMode.light,
        language: 'en',
        lock: true,
        write: (_, _) async {},
      );
      final vault = Vault(FakeCore(), now: morning);
      await vault.load();
      await tester.pumpWidget(
        WellnessApp(
          boot: Future.value(vault),
          prefs: prefs,
          now: morning,
          unlock: (_) async => answers.removeAt(0),
        ),
      );
      await tester.pumpAndSettle();
      await openMira(tester);
      await tester.tap(find.byKey(const ValueKey('video-start')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('video-call')), findsOneWidget);
      expect(d.mic.listening, isTrue);

      final binding = tester.binding;
      binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      await tester.pump();
      binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('app-locked')), findsOneWidget);
      expect(find.byType(VideoCallScreen, skipOffstage: false), findsNothing);
      expect(find.text(WellnessVoice.greeting.en, skipOffstage: false), findsNothing);
      // The call ended with the screen behind it.
      expect(d.awake, [true, false]);
      expect(d.mic.listening, isFalse);
    });
  });
}

/// A rectangle that wholly holds another.
Matcher _contains(Rect inner) =>
    predicate<Rect>((outer) => outer.intersect(inner) == inner, 'holds $inner');

/// Records what the app asked the browser to open.
class _RecordingLauncher extends UrlLauncherPlatform {
  final urls = <String>[];

  /// What the device can do: false reads as "no phone line" (a tablet).
  bool supportsLaunch = true;

  @override
  LinkDelegate? get linkDelegate => null;

  @override
  Future<bool> canLaunch(String url) async => supportsLaunch;

  @override
  Future<bool> launchUrl(String url, LaunchOptions options) async {
    urls.add(url);
    return true;
  }
}
