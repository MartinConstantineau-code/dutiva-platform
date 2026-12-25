// Mira & your data (ADR-0012, ADR-0018): where Mira thinks (one card,
// opening the shared "Where Mira thinks" screen: Dutiva's cloud, a model
// on this device, or the member's own) and where the words are kept
// (synced, this device only, or a server of the member's own), over the
// fake core. "Find it for me" finds a model and uses it; the technical
// fields wait under Advanced and refuse http to a public address; a cloud
// provider is said plainly; Gemma downloads with its size first and Mira's
// words stream from it; the choices that lose something ask first; a
// connect link fills the own server's fields; Mira says when her mind is
// not Dutiva's and leaves photos out. Phone and laptop, English and
// French, light and dark.

import 'dart:async';
import 'dart:math' as math;

import 'package:dutiva_bridge/wellness.dart';
import 'package:dutiva_device_ai/dutiva_device_ai.dart';
import 'package:dutiva_design/wellness.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart' show ConversationText;
import 'package:dutiva_l10n/wellness.dart';
import 'package:dutiva_wellness/main.dart';
import 'package:dutiva_wellness/mira.dart';
import 'package:dutiva_wellness/mira_data_screen.dart';
import 'package:dutiva_wellness/mira_thinks.dart';
import 'package:dutiva_wellness/own_server.dart';
import 'package:dutiva_wellness/settings.dart';
import 'package:dutiva_wellness/strings.dart';
import 'package:dutiva_wellness/vault.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fake_core.dart';
import 'fake_device_ai.dart';

const phone = Size(400, 932);
const laptop = Size(1280, 800);

DateTime morning() => DateTime(2026, 11, 10, 9);

Future<(Vault, Prefs)> pumpApp(
  WidgetTester tester, {
  FakeCore? core,
  Size size = phone,
  ThemeMode theme = ThemeMode.light,
  String language = 'en',
  OwnServer? own,
  Uri? address,
  DeviceAi device = const NoDeviceAi(),
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final prefs = Prefs(themeMode: theme, language: language, ownServer: own, write: (_, _) async {});
  final vault = Vault(core ?? FakeCore(), now: morning, device: device);
  await vault.load();
  await tester.pumpWidget(
    WellnessApp(boot: Future.value(vault), prefs: prefs, now: morning, address: address),
  );
  await tester.pumpAndSettle();
  return (vault, prefs);
}

Future<void> goTo(WidgetTester tester, Msg place, {bool french = false}) async {
  if (identical(place, WellnessCommon.you)) {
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
}

/// You, then its "Mira & your data" row.
Future<void> openMindScreen(WidgetTester tester, {bool french = false}) async {
  await goTo(tester, S.placeHome, french: french);
  await goTo(tester, S.placeHome, french: french);
  await goTo(tester, WellnessCommon.you, french: french);
  final row = find.byKey(const ValueKey('you-mira-data'));
  await tester.scrollUntilVisible(row, 200, scrollable: find.byType(Scrollable).first);
  await tester.ensureVisible(row);
  await tester.pumpAndSettle();
  await tester.tap(row);
  await tester.pumpAndSettle();
  expect(find.byType(MiraDataScreen), findsOneWidget);
}

/// Brings [finder] into view inside the screen of type [screen].
Future<void> reveal(WidgetTester tester, Finder finder, {Type screen = MiraDataScreen}) async {
  final list = find.descendant(of: find.byType(screen), matching: find.byType(Scrollable)).first;
  await tester.scrollUntilVisible(finder, 200, scrollable: list);
  await tester.pumpAndSettle();
}

/// The app bar's back button, in either language.
Future<void> goBack(WidgetTester tester) async {
  await tester.tap(find.byType(BackButton));
  await tester.pumpAndSettle();
}

/// The card for where Mira thinks, then the shared screen it opens.
Future<void> openThinks(WidgetTester tester, {bool french = false}) async {
  final card = find.byKey(const ValueKey('mind-where'));
  await reveal(tester, card);
  await tester.tap(card);
  await tester.pumpAndSettle();
  expect(find.byType(MiraThinksScreen), findsOneWidget);
}

/// Brings [finder] into view on the shared screen.
Future<void> revealIn(WidgetTester tester, Finder finder) async {
  if (finder.evaluate().isEmpty) {
    await reveal(tester, finder, screen: WhereItThinks);
  }
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
}

Future<void> tapIn(WidgetTester tester, Finder finder) async {
  await revealIn(tester, finder);
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

/// Types into a field on the shared screen, opening Advanced first.
Future<void> typeIn(WidgetTester tester, String key, String text) async {
  final f = find.byKey(ValueKey(key));
  if (f.evaluate().isEmpty) await tapIn(tester, find.byKey(const ValueKey('own-advanced')));
  await revealIn(tester, f);
  await tester.enterText(f, text);
  await tester.pumpAndSettle();
}

/// Taps a choice card on its title (its middle may hold a button).
Future<void> choose(WidgetTester tester, String key, Msg title, {bool french = false}) async {
  final card = find.byKey(ValueKey(key));
  await reveal(tester, card);
  await tester.tap(find.descendant(of: card, matching: find.text(french ? title.fr : title.en)));
  await tester.pumpAndSettle();
}

String m(Msg msg, bool french) => french ? msg.fr : msg.en;

/// Mira, opened from Listeners as the app's own tests do.
Future<void> openMira(WidgetTester tester, {bool french = false}) async {
  await goTo(tester, S.placeTalk, french: french);
  await tester.tap(find.byKey(const ValueKey('talk-mira')));
  await tester.pumpAndSettle();
}

/// WCAG's contrast ratio.
double contrast(Color a, Color b) {
  double lum(Color c) {
    double ch(double v) => v <= 0.03928 ? v / 12.92 : math.pow((v + 0.055) / 1.055, 2.4).toDouble();
    return 0.2126 * ch(c.r) + 0.7152 * ch(c.g) + 0.0722 * ch(c.b);
  }

  final (x, y) = (lum(a), lum(b));
  return (math.max(x, y) + 0.05) / (math.min(x, y) + 0.05);
}

void main() {
  testWidgets('Mira pages earlier messages with a composite cursor', (tester) async {
    const newerId = '00000000-0000-4000-8000-000000000002';
    const olderId = '00000000-0000-4000-8000-000000000001';
    const at = '2026-11-10T09:00:00Z';
    final core = FakeCore()
      ..miraHasMore = true
      ..miraLog.add(
        const MiraMessage(
          imageCount: 0,
          id: newerId,
          role: 'member',
          content: 'The newest message.',
          createdAt: at,
          proposals: [],
          sources: [],
        ),
      )
      ..earlierMiraLog.add(
        const MiraMessage(
          imageCount: 0,
          id: olderId,
          role: 'mira',
          content: 'The equal-time earlier message.',
          createdAt: at,
          proposals: [],
          sources: [],
        ),
      );
    final conversation = MiraConversation(core, preview: false);
    addTearDown(conversation.dispose);

    await conversation.load();
    expect(conversation.messages.map((m) => m.id), [newerId]);
    expect(conversation.hasMore, isTrue);
    await conversation.loadEarlier();

    expect(core.miraBefores, ['', '$at|$newerId']);
    expect(conversation.messages.map((m) => m.id), [olderId, newerId]);
    expect(conversation.hasMore, isFalse);

    await conversation.load();
    expect(conversation.messages.map((m) => m.id), [olderId, newerId]);
    expect(conversation.hasMore, isFalse);

    core.miraLog.insert(0, conversation.messages.first);
    await conversation.load();
    expect(conversation.messages.map((m) => m.id), [olderId, newerId]);
  });

  testWidgets('a Mira refresh after a page-sized jump does not hide older history', (tester) async {
    const firstId = '00000000-0000-4000-8000-000000000001';
    const arrivingOlderId = '00000000-0000-4000-8000-000000000002';
    const arrivingNewestId = '00000000-0000-4000-8000-000000000003';
    MiraMessage message(String id, String createdAt) => MiraMessage(
      imageCount: 0,
      id: id,
      role: 'mira',
      content: 'Message $id.',
      createdAt: createdAt,
      proposals: const [],
      sources: const [],
    );
    final core = FakeCore()..miraLog.add(message(firstId, '2026-11-10T09:00:00Z'));
    final conversation = MiraConversation(core, preview: false);
    addTearDown(conversation.dispose);

    await conversation.load();
    expect(conversation.hasMore, isFalse);

    core.miraLog
      ..clear()
      ..addAll([
        message(arrivingOlderId, '2026-11-10T09:01:00Z'),
        message(arrivingNewestId, '2026-11-10T09:02:00Z'),
      ]);
    core.miraHasMore = true;
    await conversation.load();

    expect(conversation.messages.map((m) => m.id), [firstId, arrivingOlderId, arrivingNewestId]);
    expect(conversation.hasMore, isTrue);
  });

  testWidgets('a stale earlier Mira page is not applied to another thread', (tester) async {
    const newerId = '00000000-0000-4000-8000-000000000002';
    const olderId = '00000000-0000-4000-8000-000000000001';
    const at = '2026-11-10T09:00:00Z';
    const newer = MiraMessage(
      imageCount: 0,
      id: newerId,
      role: 'member',
      content: 'The newest message.',
      createdAt: at,
      proposals: [],
      sources: [],
    );
    const older = MiraMessage(
      imageCount: 0,
      id: olderId,
      role: 'mira',
      content: 'A held earlier page.',
      createdAt: at,
      proposals: [],
      sources: [],
    );
    final core = FakeCore()
      ..miraHasMore = true
      ..miraLog.add(newer);
    final conversation = MiraConversation(core, preview: false);
    addTearDown(conversation.dispose);

    await conversation.load();
    final gate = Completer<MiraPage>();
    core.nextMiraPage = gate.future;
    final earlier = conversation.loadEarlier();
    await conversation.switchTo('other-thread');
    gate.complete(MiraPage(messages: const [older], hasMore: false));
    await earlier;

    expect(conversation.threadId, 'other-thread');
    expect(conversation.messages.map((m) => m.id), [newerId]);
    expect(conversation.hasMore, isTrue);
  });

  testWidgets('a held earlier Mira page overlapping a refresh is shown once', (tester) async {
    const olderId = '00000000-0000-4000-8000-000000000001';
    const overlapId = '00000000-0000-4000-8000-000000000002';
    const newestId = '00000000-0000-4000-8000-000000000003';
    MiraMessage message(String id, String createdAt) => MiraMessage(
      imageCount: 0,
      id: id,
      role: 'mira',
      content: 'Message $id.',
      createdAt: createdAt,
      proposals: const [],
      sources: const [],
    );
    final older = message(olderId, '2026-11-10T09:00:00Z');
    final overlap = message(overlapId, '2026-11-10T09:01:00Z');
    final newest = message(newestId, '2026-11-10T09:02:00Z');
    final core = FakeCore()
      ..miraHasMore = true
      ..miraLog.add(newest);
    final conversation = MiraConversation(core, preview: false);
    addTearDown(conversation.dispose);

    await conversation.load();
    final earlierGate = Completer<MiraPage>();
    core.nextMiraPage = earlierGate.future;
    final earlier = conversation.loadEarlier();

    final refreshGate = Completer<MiraPage>();
    core.nextMiraPage = refreshGate.future;
    final refresh = conversation.load();
    refreshGate.complete(MiraPage(messages: [overlap, newest], hasMore: true));
    await refresh;
    earlierGate.complete(MiraPage(messages: [older, overlap], hasMore: false));
    await earlier;

    expect(conversation.messages.map((m) => m.id), [olderId, overlapId, newestId]);
  });

  testWidgets('a Mira refresh does not drop the boundary newest pages move past', (tester) async {
    const olderId = '00000000-0000-4000-8000-000000000001';
    const boundaryId = '00000000-0000-4000-8000-000000000002';
    const newestId = '00000000-0000-4000-8000-000000000003';
    const arrivingId = '00000000-0000-4000-8000-000000000004';
    MiraMessage message(String id, String createdAt) => MiraMessage(
      imageCount: 0,
      id: id,
      role: 'mira',
      content: 'Message $id.',
      createdAt: createdAt,
      proposals: const [],
      sources: const [],
    );
    final older = message(olderId, '2026-11-10T09:00:00Z');
    final boundary = message(boundaryId, '2026-11-10T09:01:00Z');
    final newest = message(newestId, '2026-11-10T09:02:00Z');
    final arriving = message(arrivingId, '2026-11-10T09:03:00Z');
    final core = FakeCore()
      ..miraHasMore = true
      ..miraLog.addAll([boundary, newest])
      ..earlierMiraLog.add(older);
    final conversation = MiraConversation(core, preview: false);
    addTearDown(conversation.dispose);

    await conversation.load();
    await conversation.loadEarlier();
    expect(conversation.messages.map((m) => m.id), [olderId, boundaryId, newestId]);

    core.miraLog
      ..clear()
      ..addAll([newest, arriving]);
    await conversation.load();

    expect(conversation.messages.map((m) => m.id), [olderId, boundaryId, newestId, arrivingId]);
  });

  testWidgets('a Mira refresh does not keep a row the newest page shows was taken back', (
    tester,
  ) async {
    const olderId = '00000000-0000-4000-8000-000000000001';
    const boundaryId = '00000000-0000-4000-8000-000000000002';
    const newestId = '00000000-0000-4000-8000-000000000003';
    MiraMessage message(String id, String createdAt) => MiraMessage(
      imageCount: 0,
      id: id,
      role: 'mira',
      content: 'Message $id.',
      createdAt: createdAt,
      proposals: const [],
      sources: const [],
    );
    final older = message(olderId, '2026-11-10T09:00:00Z');
    final boundary = message(boundaryId, '2026-11-10T09:01:00Z');
    final newest = message(newestId, '2026-11-10T09:02:00Z');
    final core = FakeCore()
      ..miraHasMore = true
      ..miraLog.addAll([boundary, newest])
      ..earlierMiraLog.add(older);
    final conversation = MiraConversation(core, preview: false);
    addTearDown(conversation.dispose);

    await conversation.load();
    await conversation.loadEarlier();
    core.miraLog
      ..clear()
      ..addAll([older, boundary]);
    await conversation.load();

    expect(conversation.messages.map((m) => m.id), [olderId, boundaryId]);
  });

  group('where Mira thinks', () {
    for (final (size, french, theme) in [
      (phone, false, ThemeMode.light),
      (phone, true, ThemeMode.dark),
      (laptop, false, ThemeMode.dark),
      (laptop, true, ThemeMode.light),
    ]) {
      final where = '${size == phone ? 'phone' : 'laptop'}, ${french ? 'FR' : 'EN'}, ${theme.name}';
      testWidgets('one card opens the shared screen; Find it for me finds Ollama ($where)', (
        tester,
      ) async {
        final core = FakeCore();
        final (vault, _) = await pumpApp(
          tester,
          core: core,
          size: size,
          theme: theme,
          language: french ? 'fr' : 'en',
        );
        await openMindScreen(tester, french: french);
        expect(find.text(m(WellnessMind.thinksTitle, french)), findsOneWidget);
        // The cloud is on; nothing technical shows here.
        final card = find.byKey(const ValueKey('mind-where'));
        expect(
          find.descendant(of: card, matching: find.text(m(WellnessMind.cloudTitle, french))),
          findsOneWidget,
        );
        expect(
          find.descendant(of: card, matching: find.text(m(WellnessMind.chipOn, french))),
          findsOneWidget,
        );
        expect(find.byType(TextField), findsNothing);

        await openThinks(tester, french: french);
        expect(find.byType(WhereItThinks), findsOneWidget);
        await tapIn(tester, find.byKey(const ValueKey('brain-own')));
        // Advanced starts folded: its fields aren't shown.
        expect(find.byKey(const ValueKey('own-url')), findsNothing);
        await tapIn(tester, find.byKey(const ValueKey('own-find')));
        await revealIn(tester, find.byKey(const ValueKey('thinks-note')));
        expect(
          find.text(
            french
                ? 'llama3.2:3b trouvé à http://localhost:11434.'
                : 'Found llama3.2:3b at http://localhost:11434.',
          ),
          findsOneWidget,
        );
        expect(core.probed.first, 'http://localhost:11434/v1');
        await tapIn(tester, find.byKey(const ValueKey('found-mistral:7b')));
        expect(core.brain, 'dutiva'); // finding never switches
        await tapIn(tester, find.byKey(const ValueKey('own-save')));
        expect(core.brain, 'own');
        expect(core.keptModel?.model, 'mistral:7b');

        await goBack(tester);
        await tester.pumpAndSettle();
        expect(vault.mira.local, isTrue);
        expect(vault.mira.localModelName, 'mistral:7b');
        expect(find.byType(MiraDataScreen), findsOneWidget);
        expect(find.text(m(WellnessMind.switchedLocal, french)), findsOneWidget);
        expect(find.text(french ? 'Modèle : mistral:7b' : 'Model: mistral:7b'), findsOneWidget);

        // And back to the cloud.
        await openThinks(tester, french: french);
        await tapIn(tester, find.byKey(const ValueKey('brain-dutiva')));
        expect(core.brain, 'dutiva');
        expect(vault.mira.local, isFalse);
      });
    }

    testWidgets('Dutiva shows off while the build’s cloud AI is, and a failed check offers it', (
      tester,
    ) async {
      final core = FakeCore()..cloudOn = false;
      await pumpApp(tester, core: core);
      await openMindScreen(tester);
      await openThinks(tester);
      expect(find.text(ConversationText.cloudOff.en), findsOneWidget);
      final dutiva = tester.widget<ListTile>(find.byKey(const ValueKey('brain-dutiva')));
      expect(dutiva.enabled, isFalse);
    });

    testWidgets('nothing found says so kindly', (tester) async {
      final core = FakeCore()..probeOffline = true;
      await pumpApp(tester, core: core);
      await openMindScreen(tester);
      await openThinks(tester);
      await tapIn(tester, find.byKey(const ValueKey('brain-own')));
      await tapIn(tester, find.byKey(const ValueKey('own-find')));
      await revealIn(tester, find.byKey(const ValueKey('thinks-note')));
      expect(find.text(WellnessThinks.noneFound.en), findsOneWidget);
      expect(core.probed, [for (final s in core.ownModelSuggestions()) '$s/v1']);
    });

    testWidgets('a server that wants a key says where to add it (FR, dark)', (tester) async {
      final core = FakeCore()..tokenServers = {'http://localhost:11434/v1'};
      await pumpApp(tester, core: core, language: 'fr', theme: ThemeMode.dark);
      await openMindScreen(tester, french: true);
      await openThinks(tester, french: true);
      await tapIn(tester, find.byKey(const ValueKey('brain-own')));
      await typeIn(tester, 'own-url', 'http://localhost:11434');
      await tapIn(tester, find.byKey(const ValueKey('own-find')));
      await revealIn(tester, find.byKey(const ValueKey('thinks-error')));
      expect(find.text(WellnessThinks.errNeedsKey.fr), findsOneWidget);
    });

    for (final (size, french, theme) in [
      (phone, false, ThemeMode.dark),
      (laptop, true, ThemeMode.light),
    ]) {
      testWidgets('http to a public address is refused; https says the provider receives it '
          '(${french ? 'FR' : 'EN'}, ${theme.name})', (tester) async {
        final core = FakeCore();
        await pumpApp(tester, core: core, size: size, theme: theme, language: french ? 'fr' : 'en');
        await openMindScreen(tester, french: french);
        await openThinks(tester, french: french);
        await tapIn(tester, find.byKey(const ValueKey('brain-own')));
        await typeIn(tester, 'own-url', 'http://api.example.com');
        await typeIn(tester, 'own-model', 'gpt');
        await tapIn(tester, find.byKey(const ValueKey('own-save')));
        await revealIn(tester, find.byKey(const ValueKey('thinks-error')));
        expect(find.text(m(WellnessThinks.errNotPrivate, french)), findsOneWidget);
        expect(core.brain, 'dutiva');

        // A provider the member chose, with their key: said plainly.
        await typeIn(tester, 'own-url', 'https://openrouter.ai/api/v1');
        await typeIn(tester, 'own-key', 'sk-or-test');
        await revealIn(tester, find.byKey(const ValueKey('own-note-cloud')));
        expect(find.text(m(WellnessThinks.cloudNote, french)), findsOneWidget);
        await tapIn(tester, find.byKey(const ValueKey('own-save')));
        expect(core.brain, 'own');
        expect((core.keptModel!.hasKey, core.keptModel!.cloud), (true, true));
        // The key field is never filled back in.
        expect(
          tester.widget<TextField>(find.byKey(const ValueKey('own-key'))).controller!.text,
          isEmpty,
        );
      });
    }

    testWidgets('forgetting the model asks first, and can take the conversations too', (
      tester,
    ) async {
      final core = FakeCore()
        ..keptModel = const OwnModel(
          url: 'http://localhost:11434/v1',
          model: 'llama3.2:3b',
          hasKey: false,
          cloud: false,
        )
        ..brain = 'own';
      final (vault, _) = await pumpApp(tester, core: core, size: laptop, theme: ThemeMode.dark);
      await openMindScreen(tester);
      await openThinks(tester);
      await tapIn(tester, find.byKey(const ValueKey('own-forget')));
      expect(find.text(WellnessMind.forgetTitle.en), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('mind-forget-cancel')));
      await tester.pumpAndSettle();
      expect(core.clearedLocal, 0);
      expect(core.brain, 'own');

      await tapIn(tester, find.byKey(const ValueKey('own-forget')));
      await tester.tap(find.byKey(const ValueKey('mind-forget-all')));
      await tester.pumpAndSettle();
      expect(core.clearedLocal, 1);
      expect(core.forgotLocalTalks, isTrue);
      expect(core.brain, 'dutiva');
      await goBack(tester);
      await tester.pumpAndSettle();
      expect(vault.mira.local, isFalse);
    });

    testWidgets('the cloud says invite only, and the way on, when the server says no', (
      tester,
    ) async {
      final core = FakeCore()..cloudAccess = false;
      await pumpApp(tester, core: core, language: 'fr');
      await openMindScreen(tester, french: true);
      expect(find.text(WellnessMind.chipInviteOnly.fr), findsOneWidget);
      expect(find.text(WellnessMind.cloudNotInvited.fr), findsOneWidget);
    });

    for (final (size, french, theme) in [
      (phone, true, ThemeMode.light),
      (laptop, false, ThemeMode.dark),
    ]) {
      testWidgets('Gemma downloads, then Mira thinks on this device and her words stream '
          '(${french ? 'FR' : 'EN'}, ${theme.name})', (tester) async {
        final core = FakeCore();
        final device = FakeDeviceAi()..hold = Completer<void>();
        final (vault, _) = await pumpApp(
          tester,
          core: core,
          size: size,
          theme: theme,
          language: french ? 'fr' : 'en',
          device: device,
        );
        await openMindScreen(tester, french: french);
        await openThinks(tester, french: french);
        await tapIn(tester, find.byKey(const ValueKey('brain-device')));
        expect(core.brain, 'dutiva'); // nothing on the device yet
        await revealIn(tester, find.byKey(const ValueKey('device-gemma-get')));
        // The size first, in the member's language.
        expect(
          find.text(french ? 'Télécharger Gemma 4 E2B (2,0 Go)' : 'Download Gemma 4 E2B (2.0 GB)'),
          findsOneWidget,
        );
        await tapIn(tester, find.byKey(const ValueKey('device-gemma-get')));
        expect(core.brain, 'device');
        await goBack(tester);
        await tester.pumpAndSettle();
        // Back on Mira & your data, her conversations are this mind's.
        expect(vault.mira.brain, 'device');
        // Let the change notice finish: while it floats at the bottom it
        // covers the composer's Send control it is reporting about.
        await tester.pump(const Duration(seconds: 5));
        await tester.pumpAndSettle();

        await openMira(tester, french: french);
        expect(find.text(m(WellnessThinks.onDevice, french)), findsOneWidget);
        expect(find.byKey(const ValueKey('mira-attach')), findsNothing);
        await tester.enterText(find.byKey(const ValueKey('mira-composer')), 'Long day.');
        await tester.pump();
        await tester.tap(find.byTooltip(m(WellnessMira.send, french)));
        await tester.pump();
        await tester.pump();
        await tester.pump();
        // Her first words show while the rest is still being written.
        expect(find.textContaining('Here'), findsWidgets);
        device.hold!.complete();
        await tester.pumpAndSettle();
        expect(find.text('Here with you.'), findsOneWidget);
        expect(device.asked.last.last.content, 'Long day.');
        final asked = device.asked.length;
        expect(core.localLog.map((m) => m.content), ['Long day.', 'Here with you.']);
        expect(core.miraSendCalls, 0);

        // A crisis turn reaches no model: the core's fixed reply answers.
        await tester.enterText(
          find.byKey(const ValueKey('mira-composer')),
          'I want to kill myself',
        );
        await tester.pump();
        await tester.tap(find.byTooltip(m(WellnessMira.send, french)));
        await tester.pumpAndSettle();
        expect(device.asked, hasLength(asked));
        expect(find.textContaining('9-8-8'), findsWidgets);
      });
    }

    testWidgets('one shared copy: the switch and "also used by" (EN, phone)', (tester) async {
      final core = FakeCore();
      final device = FakeDeviceAi()
        ..gemma = const GemmaState(state: 'ready', apps: ['ca.dutiva.invest']);
      await pumpApp(tester, core: core, device: device);
      await openMindScreen(tester);
      await openThinks(tester);
      // On by default, with its one-line explanation.
      await revealIn(tester, find.byKey(const ValueKey('device-share-models')));
      expect(find.text(WellnessThinks.shareModels.en), findsOneWidget);
      expect(find.text(WellnessThinks.shareModelsHint.en), findsOneWidget);
      await tapIn(tester, find.byKey(const ValueKey('device-share-models')));
      expect(device.sharing, isFalse);
      // The model shows once, with the other app it serves.
      await tapIn(tester, find.byKey(const ValueKey('brain-device')));
      await revealIn(
        tester,
        find.text('Gemma 4 E2B (2.0 GB) is on this device, also used by Invest.'),
      );
      expect(
        find.text('Gemma 4 E2B (2.0 GB) is on this device, also used by Invest.'),
        findsOneWidget,
      );
    });

    testWidgets('a device model that fails gives the words back', (tester) async {
      final core = FakeCore()..brain = 'device';
      final device = FakeDeviceAi(builtIn: 'available')..fail = true;
      await pumpApp(tester, core: core, device: device);
      await openMira(tester);
      await tester.enterText(find.byKey(const ValueKey('mira-composer')), 'Long day.');
      await tester.pump();
      await tester.tap(find.byTooltip(WellnessMira.send.en));
      await tester.pumpAndSettle();
      expect(core.localLog, isEmpty);
      expect(find.text(WellnessThinks.errDevice.en), findsOneWidget);
      expect(
        tester.widget<TextField>(find.byKey(const ValueKey('mira-composer'))).controller!.text,
        'Long day.',
      );
    });

    testWidgets('her greeting and Sunday letter come from the device model', (tester) async {
      final core = FakeCore()..brain = 'device';
      final device = FakeDeviceAi(builtIn: 'available')..pieces = ['Good ', 'morning.'];
      final (vault, _) = await pumpApp(tester, core: core, device: device);
      await vault.loadGreeting('en');
      expect(vault.greeting, 'Good morning.');
      expect(core.deviceAsked.first, ('greeting', 'Good morning.'));
      await vault.loadLetter('en', on: true);
      expect(vault.letter?.body, 'Good morning.');
      expect(core.deviceAsks.map((a) => a.$1), containsAll(['greeting', 'letter']));
    });
  });

  group('where the words are kept', () {
    for (final (size, french, theme) in [
      (phone, true, ThemeMode.light),
      (laptop, false, ThemeMode.dark),
    ]) {
      testWidgets('this device only asks first (${french ? 'FR' : 'EN'}, ${theme.name})', (
        tester,
      ) async {
        final core = FakeCore();
        await pumpApp(tester, core: core, size: size, theme: theme, language: french ? 'fr' : 'en');
        await openMindScreen(tester, french: french);
        await choose(tester, 'kept-device', WellnessMind.deviceTitle, french: french);
        expect(find.text(m(WellnessMind.deviceConfirmTitle, french)), findsOneWidget);
        await tester.tap(find.text(m(WellnessCommon.cancel, french)));
        await tester.pumpAndSettle();
        expect(core.storageSets, isEmpty);

        await choose(tester, 'kept-device', WellnessMind.deviceTitle, french: french);
        await tester.tap(find.text(m(WellnessMind.deviceConfirmYes, french)));
        await tester.pumpAndSettle();
        expect(core.storageSets, ['device']);
        expect(find.text(m(WellnessMind.deviceOn, french)), findsOneWidget);

        // Back to synced, without a question: nothing is lost that way.
        await choose(tester, 'kept-synced', WellnessMind.syncedTitle, french: french);
        expect(core.storageSets, ['device', 'synced']);
      });
    }

    testWidgets('a connect link fills the own server’s fields; Connect keeps it', (tester) async {
      final (_, prefs) = await pumpApp(tester, theme: ThemeMode.dark);
      await openMindScreen(tester);
      await choose(tester, 'kept-own', WellnessMind.ownTitle);
      final link = find.byKey(const ValueKey('server-link'));
      expect(link, findsOneWidget);
      expect(
        tester.widget<FilledButton>(find.byKey(const ValueKey('server-save'))).onPressed,
        isNull,
      );

      await tester.enterText(link, 'http://db.example.ca/app/?server=http://db.example.ca&key=k1');
      await tester.pumpAndSettle();
      expect(find.text(WellnessMind.connectLinkBad.en), findsOneWidget);

      await tester.enterText(
        link,
        'https://db.example.ca/app/?server=https://db.example.ca/&key=anon-123',
      );
      await tester.pumpAndSettle();
      expect(find.text('Server: db.example.ca'), findsOneWidget);
      await tester.tap(find.text(WellnessMind.advanced.en));
      await tester.pumpAndSettle();
      String field(String key) =>
          tester.widget<TextField>(find.byKey(ValueKey(key))).controller!.text;
      expect(field('server-url'), 'https://db.example.ca');
      expect(field('server-key'), 'anon-123');

      await tester.tap(find.byKey(const ValueKey('server-save')));
      await tester.pumpAndSettle();
      expect(prefs.ownServer, const OwnServer(url: 'https://db.example.ca', key: 'anon-123'));
      await reveal(tester, find.byKey(const ValueKey('kept-own-back')));
      expect(find.text('Connected to db.example.ca'), findsOneWidget);
    });

    testWidgets('back to Dutiva’s server asks first, then forgets the own server', (tester) async {
      const own = OwnServer(url: 'https://db.example.ca', key: 'k');
      final (_, prefs) = await pumpApp(tester, own: own, size: laptop);
      await openMindScreen(tester);
      await reveal(tester, find.byKey(const ValueKey('kept-own-back')));
      await tester.tap(find.byKey(const ValueKey('kept-own-back')));
      await tester.pumpAndSettle();
      expect(find.text(WellnessMind.ownBackTitle.en), findsOneWidget);
      expect(prefs.ownServer, own);
      await tester.tap(find.text(WellnessMind.ownBack.en).last);
      await tester.pumpAndSettle();
      expect(prefs.ownServer, isNull);
    });
  });

  group('the own server at sign-in and as the address', () {
    testWidgets('sign-in says which server, and offers Dutiva’s', (tester) async {
      final core = FakeCore()..email = null;
      const own = OwnServer(url: 'https://db.example.ca', key: 'k');
      final (_, prefs) = await pumpApp(tester, core: core, own: own, language: 'fr');
      expect(find.text('Connexion à votre propre serveur : db.example.ca'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('sign-in-use-dutiva')));
      await tester.pumpAndSettle();
      expect(prefs.ownServer, isNull);
      expect(find.byKey(const ValueKey('sign-in-own-server')), findsNothing);
    });

    testWidgets('no line for Dutiva’s own server', (tester) async {
      await pumpApp(tester, core: FakeCore()..email = null);
      expect(find.byKey(const ValueKey('sign-in-own-server')), findsNothing);
    });

    testWidgets('a connect link as the address is offered, never applied unasked', (tester) async {
      final (_, prefs) = await pumpApp(
        tester,
        address: Uri.parse(
          'https://wellness.dutiva.ca/app/?server=https://db.example.ca&key=anon-1',
        ),
      );
      expect(find.text(WellnessMind.connectTitle.en), findsOneWidget);
      expect(prefs.ownServer, isNull);
      await tester.tap(find.text(WellnessMind.notNow.en));
      await tester.pumpAndSettle();
      expect(prefs.ownServer, isNull);
    });

    testWidgets('saying yes to the address’s link keeps the server', (tester) async {
      final (_, prefs) = await pumpApp(
        tester,
        size: laptop,
        theme: ThemeMode.dark,
        address: Uri.parse('https://wellness.dutiva.ca/app/?server=https://db.example.ca&key=k2'),
      );
      await tester.tap(find.text(WellnessMind.connect.en));
      await tester.pumpAndSettle();
      expect(prefs.ownServer, const OwnServer(url: 'https://db.example.ca', key: 'k2'));
    });

    testWidgets('a link to a server in the clear is refused', (tester) async {
      final (_, prefs) = await pumpApp(
        tester,
        address: Uri.parse('https://wellness.dutiva.ca/app/?server=http://db.example.ca&key=k'),
      );
      expect(find.text(WellnessMind.connectTitle.en), findsNothing);
      expect(find.text(WellnessMind.serverUrlBad.en), findsOneWidget);
      expect(prefs.ownServer, isNull);
    });
  });

  group('Mira on the member’s own model', () {
    FakeCore localCore() => FakeCore()
      ..keptModel = const OwnModel(
        url: 'http://localhost:11434/v1',
        model: 'llama3.2:3b',
        hasKey: false,
        cloud: false,
      )
      ..brain = 'own';

    for (final (size, french, theme) in [
      (phone, false, ThemeMode.light),
      (laptop, true, ThemeMode.dark),
    ]) {
      testWidgets('says “On your computer” and has no photo button '
          '(${french ? 'FR' : 'EN'}, ${theme.name})', (tester) async {
        final core = localCore();
        await pumpApp(tester, core: core, size: size, theme: theme, language: french ? 'fr' : 'en');
        await openMira(tester, french: french);
        expect(find.byKey(const ValueKey('mira-local-line')), findsOneWidget);
        expect(
          find.text(
            french ? 'Sur votre ordinateur · llama3.2:3b' : 'On your computer · llama3.2:3b',
          ),
          findsOneWidget,
        );
        expect(find.byKey(const ValueKey('mira-attach')), findsNothing);

        await tester.enterText(find.byKey(const ValueKey('mira-composer')), 'Long day.');
        await tester.pumpAndSettle();
        await tester.tap(find.byTooltip(m(WellnessMira.send, french)));
        await tester.pumpAndSettle();
        expect(find.text(core.localReply), findsOneWidget);
        expect(core.localLog, hasLength(2));
      });
    }

    testWidgets('the cloud keeps the photo button and no local line', (tester) async {
      await pumpApp(tester);
      await openMira(tester);
      expect(find.byKey(const ValueKey('mira-local-line')), findsNothing);
      expect(find.byKey(const ValueKey('mira-attach')), findsOneWidget);
    });
  });

  group('the rules under the screen', () {
    test('a connect link names an https server and a key, nothing else', () {
      expect(
        parseConnectLink('https://x.ca/app/?server=https://DB.example.ca/&key=abc'),
        const OwnServer(url: 'https://db.example.ca', key: 'abc'),
      );
      expect(parseConnectLink('https://x.ca/app/?server=http://db.example.ca&key=abc'), isNull);
      expect(parseConnectLink('https://x.ca/app/?server=https://db.example.ca'), isNull);
      expect(parseConnectLink('https://x.ca/app/?server=https://u:p@db.example.ca&key=a'), isNull);
      expect(parseConnectLink('hello'), isNull);
      expect(ownServerAddress('https://db.example.ca:8443/'), 'https://db.example.ca:8443');
      expect(ownServerAddress('ftp://db.example.ca'), isNull);
    });

    test('each server has its own vault, the same one each time', () {
      const a = OwnServer(url: 'https://a.example.ca', key: 'k');
      const b = OwnServer(url: 'https://b.example.ca', key: 'k');
      expect(vaultFileName(null), 'wellness.db');
      expect(webVaultName(null), 'wellness');
      expect(vaultFileName(a), startsWith('wellness-a.example.ca-'));
      expect(vaultFileName(a), isNot(vaultFileName(b)));
      expect(webVaultName(a), isNot(webVaultName(b)));
      expect(webVaultName(a), webVaultName(const OwnServer(url: 'https://a.example.ca', key: 'x')));
      expect(webVaultName(a), matches(RegExp(r'^wellness-[0-9a-f]{8}$')));
    });

    test('the build’s server unless a whole own server is kept', () {
      final d = serverFor(defaultUrl: 'https://d', defaultKey: 'dk');
      expect((d.url, d.key, d.own), ('https://d', 'dk', null));
      final half = serverFor(savedUrl: 'https://o.ca', defaultUrl: 'https://d', defaultKey: 'dk');
      expect(half.own, isNull);
      final own = serverFor(
        savedUrl: 'https://o.ca',
        savedKey: 'ok',
        defaultUrl: 'https://d',
        defaultKey: 'dk',
      );
      expect((own.url, own.key), ('https://o.ca', 'ok'));
    });

    test('a model’s failures read as plain words', () {
      Msg of(FailureKind k, [String code = '']) => miraThinksError(Failure(kind: k, code: code));
      expect(of(FailureKind.rejected, 'not_private'), WellnessThinks.errNotPrivate);
      expect(of(FailureKind.rejected, 'bad_address'), WellnessMind.errBadAddress);
      expect(of(FailureKind.rejected, 'needs_key'), WellnessThinks.errNeedsKey);
      expect(of(FailureKind.offline), WellnessMind.errOffline);
      expect(miraThinksError(StateError('device_unavailable')), WellnessThinks.errDevice);
      expect(miraThinksWords.title, WellnessMind.thinksTitle);
    });

    test('the screen’s colours keep the contrast floor in both themes', () {
      for (final t in [WellnessTokens.light, WellnessTokens.dark]) {
        // Text: 4.5:1.
        for (final (fg, bg) in [
          (t.text1, Color.alphaBlend(t.signalSoft, t.panel)), // a chosen card's title
          (t.text2, Color.alphaBlend(t.signalSoft, t.panel)), // its line
          (t.text2, t.panel), // a card's line, a quiet chip
          (t.signal, t.panel), // an on chip
          (t.text2, t.void_), // a quiet note
          (t.text3, t.panel), // sign-in's server line
          (t.text3, t.floor), // Mira's local line
          (t.clay, t.panel), // an error, Forget
        ]) {
          expect(contrast(fg, bg), greaterThanOrEqualTo(4.5), reason: '$fg on $bg');
        }
        // Control borders: 3:1.
        for (final (edge, bg) in [
          (t.lineStrong, t.panel), // a card not chosen
          (t.signal, Color.alphaBlend(t.signalSoft, t.panel)), // the chosen card
          (t.lineStrong, t.floor),
        ]) {
          expect(contrast(edge, bg), greaterThanOrEqualTo(3), reason: '$edge on $bg');
        }
      }
    });
  });
}
