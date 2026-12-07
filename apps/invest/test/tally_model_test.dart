// Where Tally thinks (ADR-0015, ADR-0018): the shared screen in Invest's
// words. The holder's own model with their key, a model on this device
// (its words streamed), and the conversations they keep here. Phone and
// laptop, English and French, light and dark.

import 'dart:async';

import 'package:dutiva_bridge/invest.dart';
import 'package:dutiva_device_ai/dutiva_device_ai.dart';
import 'package:dutiva_invest/book.dart';
import 'package:dutiva_invest/main.dart';
import 'package:dutiva_invest/settings.dart';
import 'package:dutiva_invest/strings.dart';
import 'package:dutiva_invest/tally_thinks.dart';
import 'package:dutiva_l10n/invest.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'app_test.dart' show laptop, openTab, phone;
import 'fake_core.dart';

/// A device with a model of its own and Gemma, as a test scripts them.
class FakeDeviceAi implements DeviceAi {
  FakeDeviceAi({
    this.builtIn = 'unavailable',
    this.builtInName = '',
    this.gemmaHere = true,
    this.pieces = const ['From ', 'this ', 'phone.'],
  });
  String builtIn;
  final String builtInName;
  final bool gemmaHere;
  final List<String> pieces;
  GemmaState gemma = const GemmaState(state: 'absent');
  String? tokenSent;
  final asked = <List<DeviceLine>>[];

  /// When set, the reply waits here after its first piece.
  Completer<void>? hold;
  bool fail = false;
  final _updates = StreamController<GemmaState>.broadcast();

  @override
  Future<DeviceAiStatus> status() async =>
      DeviceAiStatus(builtIn: builtIn, builtInName: builtInName, gemma: gemmaHere);
  @override
  Future<void> prepareBuiltIn() async => builtIn = 'available';
  @override
  Future<GemmaState> gemmaState() async => gemma;
  @override
  Stream<GemmaState> get gemmaUpdates => _updates.stream;
  @override
  Future<GemmaState> downloadGemma({bool wifiOnly = true, String? token}) async {
    tokenSent = token;
    _updates.add(gemma = const GemmaState(state: 'downloading', done: 1, total: 2));
    _updates.add(gemma = const GemmaState(state: 'ready', done: 2, total: 2));
    return gemma;
  }

  @override
  Future<GemmaState> removeGemma() async =>
      gemma = GemmaState(state: 'absent', sharing: sharing, keptBy: removeKeptBy);
  @override
  Future<bool> modelsSharing() async => sharing;
  @override
  Future<GemmaState> setModelsSharing(bool on) async {
    sharing = on;
    return gemma = GemmaState(
      state: gemma.state,
      done: gemma.done,
      total: gemma.total,
      why: gemma.why,
      sharing: sharing,
      apps: gemma.apps,
      held: gemma.held,
      keptBy: gemma.keptBy,
    );
  }

  bool sharing = true;
  List<String> removeKeptBy = const [];
  @override
  EmbeddingModels get embeddings => const UnsupportedEmbeddingModels();

  @override
  int get gemmaBytes => GemmaModel.gemma4E2B.deviceBytes;
  @override
  bool get wifiChoice => true;
  @override
  Future<bool> ready() async => builtIn == 'available' || (gemmaHere && gemma.ready);
  @override
  Stream<String> reply(
    List<DeviceLine> lines, {
    required String lang,
    double temperature = 0.7,
  }) async* {
    asked.add(lines);
    if (fail) throw StateError('device_unavailable');
    for (final (i, p) in pieces.indexed) {
      yield p;
      if (i == 0 && hold != null) await hold!.future;
    }
  }
}

Future<void> pumpTally(
  WidgetTester tester, {
  required FakeCore core,
  DeviceAi device = const NoDeviceAi(),
  Size size = phone,
  String language = 'en',
  ThemeMode theme = ThemeMode.light,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final book = Book(core, deviceAi: device);
  await book.load();
  final prefs = Prefs(themeMode: theme, language: language, write: (_, _) async {});
  await tester.pumpWidget(InvestApp(boot: Future.value(book), prefs: prefs));
  await tester.pumpAndSettle();
  await openTab(tester, S.tallyTab, french: language == 'fr');
}

/// Types into a field that may sit below the fold (opening Advanced first).
Future<void> type(WidgetTester tester, String key, String text) async {
  final f = find.byKey(ValueKey(key));
  if (f.evaluate().isEmpty) {
    final advanced = find.byKey(
      ValueKey(key.startsWith('device-') ? 'device-gemma-advanced' : 'own-advanced'),
    );
    await tester.scrollUntilVisible(advanced, 120, scrollable: find.byType(Scrollable).last);
    await tester.ensureVisible(advanced);
    await tester.pumpAndSettle();
    await tester.tap(advanced);
    await tester.pumpAndSettle();
  }
  await tester.scrollUntilVisible(f, 120, scrollable: find.byType(Scrollable).last);
  await tester.enterText(f, text);
  await tester.pumpAndSettle();
}

Future<void> tap(WidgetTester tester, Finder f) async {
  if (f.evaluate().isEmpty) {
    // Below the fold of a list that builds lazily.
    await tester.scrollUntilVisible(f, 120, scrollable: find.byType(Scrollable).last);
  }
  await tester.ensureVisible(f);
  await tester.pumpAndSettle();
  await tester.tap(f);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('their own provider, with their key, keeps the conversation here', (tester) async {
    final core = FakeCore();
    await pumpTally(tester, core: core);
    await tap(tester, find.byKey(const ValueKey('tally-brain')));
    expect(find.byType(WhereItThinks), findsOneWidget);
    expect(find.text(S.brainTitle.en), findsOneWidget);
    // No model on this device in this build: offered, not chosen.
    expect(find.text(S.brainDeviceNone.en), findsOneWidget);
    await tap(tester, find.byKey(const ValueKey('brain-own')));

    await type(tester, 'own-url', 'https://openrouter.ai/api/v1');
    await type(tester, 'own-key', 'sk-or-test');
    expect(find.text(S.ownCloudNote.en), findsOneWidget);
    await tap(tester, find.byKey(const ValueKey('own-find')));
    await tap(tester, find.byKey(const ValueKey('found-llama3.2')));
    await tap(tester, find.byKey(const ValueKey('own-save')));
    expect(core.brain, 'own');
    expect((core.own!.model, core.own!.hasKey, core.own!.cloud), ('llama3.2', true, true));
    expect(find.text(S.ownSaved.en, skipOffstage: false), findsOneWidget);

    // A new conversation goes to that model and stays on the device.
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tap(tester, find.byKey(const ValueKey('tally-new')));
    core.ownHold = Completer<void>();
    await tester.enterText(find.byKey(const ValueKey('chat-input')), 'Is VTI too big?');
    await tester.tap(find.byKey(const ValueKey('chat-send')));
    await tester.pump();
    await tester.pump();
    // Her first words show while the rest is still being written.
    expect(find.text('From '), findsOneWidget);
    core.ownHold!.complete();
    await tester.pumpAndSettle();
    expect(core.tallyCalls.last, ('own', 'Is VTI too big?'));
    expect(find.text('From your model.'), findsOneWidget);
    expect(find.text(S.onDevice.en), findsOneWidget);
    // Reactions and undo are the server's: none here.
    expect(find.byKey(const ValueKey('react-l1')), findsNothing);
  });

  testWidgets('"Find it for me" tries the usual local addresses (French, laptop)', (tester) async {
    final core = FakeCore();
    await pumpTally(tester, core: core, language: 'fr', size: laptop);
    await tap(tester, find.byKey(const ValueKey('tally-brain')));
    await tap(tester, find.byKey(const ValueKey('brain-own')));
    await tap(tester, find.byKey(const ValueKey('own-find')));
    final found = find.text('gemma4 trouvé à http://localhost:11434.');
    await tester.scrollUntilVisible(found, 120, scrollable: find.byType(Scrollable).last);
    expect(found, findsOneWidget);
    expect(find.text(S.ownLocalNote.fr), findsOneWidget);
    await tap(tester, find.byKey(const ValueKey('own-save')));
    expect(
      (core.brain, core.own!.url, core.own!.model),
      ('own', 'http://localhost:11434', 'gemma4'),
    );
  });

  testWidgets('back on Dutiva, a device conversation reads but does not send (French, dark)', (
    tester,
  ) async {
    final core = FakeCore()
      ..localThreads['local-1'] = [('user', 'Combien de VTI?'), ('assistant', 'Environ 20 %.')];
    await pumpTally(tester, core: core, language: 'fr', theme: ThemeMode.dark);
    expect(find.textContaining(S.onDevice.fr), findsWidgets);
    await tap(tester, find.byKey(const ValueKey('thread-local-1')));
    expect(find.text('Environ 20 %.'), findsOneWidget);
    expect(find.byKey(const ValueKey('chat-read-only')), findsOneWidget);
    expect(find.byKey(const ValueKey('chat-input')), findsNothing);
    await tap(tester, find.byKey(const ValueKey('chat-forget')));
    expect(core.localThreads, isEmpty);
  });

  testWidgets('a model on this device streams its words; a crisis turn reaches none (laptop)', (
    tester,
  ) async {
    final device = FakeDeviceAi(builtIn: 'available', builtInName: 'Gemini Nano')
      ..hold = Completer<void>();
    final core = FakeCore();
    await pumpTally(tester, core: core, device: device, size: laptop);
    await tap(tester, find.byKey(const ValueKey('tally-brain')));
    expect(find.text(S.brainDeviceHint.en), findsOneWidget);
    await tap(tester, find.byKey(const ValueKey('brain-device')));
    expect(core.brain, 'device');
    final ready = find.text('Gemini Nano is ready on this device.');
    if (ready.evaluate().isEmpty) {
      await tester.scrollUntilVisible(ready, 120, scrollable: find.byType(Scrollable).last);
    }
    expect(ready, findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();

    await tap(tester, find.byKey(const ValueKey('tally-new')));
    await tester.enterText(find.byKey(const ValueKey('chat-input')), 'I want to kill myself');
    await tap(tester, find.byKey(const ValueKey('chat-send')));
    expect(find.byKey(const ValueKey('crisis-card')), findsOneWidget);
    expect(device.asked, isEmpty);

    await tester.enterText(find.byKey(const ValueKey('chat-input')), 'How big is XEQT?');
    await tester.tap(find.byKey(const ValueKey('chat-send')));
    await tester.pump();
    await tester.pump();
    // Her first words show while the rest is still being written.
    expect(find.text('From '), findsOneWidget);
    device.hold!.complete();
    await tester.pumpAndSettle();
    expect(device.asked.single.last.content, 'How big is XEQT?');
    expect(find.text('From this phone.'), findsOneWidget);
    expect(core.tallyCalls, isEmpty);
  });

  testWidgets('a device model that fails gives the words back', (tester) async {
    final device = FakeDeviceAi(builtIn: 'available')..fail = true;
    final core = FakeCore()..brain = 'device';
    await pumpTally(tester, core: core, device: device);
    await tap(tester, find.byKey(const ValueKey('tally-new')));
    await tester.enterText(find.byKey(const ValueKey('chat-input')), 'How big is XEQT?');
    await tap(tester, find.byKey(const ValueKey('chat-send')));
    expect(core.takenBack, ['How big is XEQT?']);
    expect(find.text(S.brainDeviceNone.en), findsWidgets);
    expect(find.widgetWithText(TextField, 'How big is XEQT?'), findsOneWidget);
  });

  testWidgets('Gemma downloads on this device, then Tally thinks there (French, dark)', (
    tester,
  ) async {
    final device = FakeDeviceAi();
    final core = FakeCore();
    await pumpTally(tester, core: core, device: device, language: 'fr', theme: ThemeMode.dark);
    await tap(tester, find.byKey(const ValueKey('tally-brain')));
    await tap(tester, find.byKey(const ValueKey('brain-device')));
    expect(core.brain, 'dutiva');
    final get = find.byKey(const ValueKey('device-gemma-get'));
    await tester.scrollUntilVisible(get, 120, scrollable: find.byType(Scrollable).last);
    // The size first, in the holder's language.
    expect(find.text('Télécharger Gemma 4 E2B (2,6 Go)'), findsOneWidget);
    expect(find.byKey(const ValueKey('device-gemma-wifi')), findsOneWidget);
    await type(tester, 'device-gemma-token', 'hf_test');
    await tap(tester, get);
    expect(device.tokenSent, 'hf_test');
    expect(core.brain, 'device');
    final gemmaReady = find.text('Gemma 4 E2B est sur cet appareil.', skipOffstage: false);
    if (gemmaReady.evaluate().isEmpty) {
      await tester.scrollUntilVisible(gemmaReady, 120, scrollable: find.byType(Scrollable).last);
    }
    expect(gemmaReady, findsOneWidget);

    await tap(tester, find.byKey(const ValueKey('device-gemma-remove')));
    // Asked first, in the platform's own dialog.
    await tap(tester, find.text('Retirer Gemma 4 E2B').last);
    expect(device.gemma.ready, isFalse);
    expect(core.brain, 'dutiva');
  });

  testWidgets('one shared copy: the switch, "also used by", removal keeps it for Wellness '
      '(French, dark, laptop)', (tester) async {
    final device = FakeDeviceAi()
      ..gemma = const GemmaState(state: 'ready', apps: ['ca.dutiva.wellness'])
      ..removeKeptBy = ['ca.dutiva.wellness'];
    final core = FakeCore();
    await pumpTally(
      tester,
      core: core,
      device: device,
      language: 'fr',
      theme: ThemeMode.dark,
      size: laptop,
    );
    await tap(tester, find.byKey(const ValueKey('tally-brain')));
    // On by default, with its one-line explanation.
    final share = find.byKey(const ValueKey('device-share-models'));
    await tester.scrollUntilVisible(share, 120, scrollable: find.byType(Scrollable).last);
    expect(find.text(S.deviceShareModels.fr), findsOneWidget);
    expect(find.text(S.deviceShareModelsHint.fr), findsOneWidget);
    await tap(tester, share);
    expect(device.sharing, isFalse);
    await tap(tester, share);
    expect(device.sharing, isTrue);

    // The model shows once, with the other app it serves.
    await tap(tester, find.byKey(const ValueKey('brain-device')));
    final shared = find.text(
      'Gemma 4 E2B (2,6 Go) est sur cet appareil, utilisé aussi par Wellness.',
    );
    await tester.scrollUntilVisible(shared, 120, scrollable: find.byType(Scrollable).last);
    expect(shared, findsOneWidget);

    // Removal frees this app; the file stays for Wellness.
    await tap(tester, find.byKey(const ValueKey('device-gemma-remove')));
    await tap(tester, find.text('Retirer Gemma 4 E2B').last);
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('thinks-note')),
      120,
      scrollable: find.byType(Scrollable).last,
    );
    expect(
      find.text('Toujours utilisé par Wellness; il reste jusqu’à ce que vous l’y retiriez.'),
      findsOneWidget,
    );
    expect(core.brain, 'dutiva');
  });

  testWidgets('a phone with Gemini Nano to fetch gets it on a tap', (tester) async {
    final device = FakeDeviceAi(
      builtIn: 'downloadable',
      builtInName: 'Gemini Nano',
      gemmaHere: false,
    );
    final core = FakeCore();
    await pumpTally(tester, core: core, device: device);
    await tap(tester, find.byKey(const ValueKey('tally-brain')));
    await tap(tester, find.byKey(const ValueKey('brain-device')));
    expect(core.brain, 'dutiva');
    await tap(tester, find.byKey(const ValueKey('device-builtin-get')));
    expect(device.builtIn, 'available');
    expect(core.brain, 'device');
  });

  testWidgets('a local reply\'s proposals apply only when kept (laptop, dark)', (tester) async {
    final core = FakeCore()
      ..brain = 'device'
      ..localThreads['local-1'] = [('user', 'Anything to keep?'), ('assistant', 'Yes.')]
      ..localProposals['local-1'] = [
        const LocalProposal(
          messageId: 'l1',
          index: 0,
          kind: 'memory',
          value: 'Saves for a house',
          state: 'open',
        ),
        const LocalProposal(
          messageId: 'l1',
          index: 1,
          kind: 'watch',
          value: 'VFV.TO',
          state: 'open',
        ),
      ];
    await pumpTally(
      tester,
      core: core,
      device: FakeDeviceAi(builtIn: 'available'),
      size: laptop,
      theme: ThemeMode.dark,
    );
    await tap(tester, find.byKey(const ValueKey('thread-local-1')));
    expect(find.text('Keep in memory: Saves for a house'), findsOneWidget);
    expect(find.text('Watch VFV.TO'), findsOneWidget);
    await tap(tester, find.byKey(const ValueKey('proposal-keep-0')));
    expect(core.settled, [('l1', 0, true)]);
    expect(find.text(S.proposalKept.en), findsOneWidget);
    // Watching goes through the watchlist form, pre-filled; nothing is
    // marked until it's saved.
    await tap(tester, find.byKey(const ValueKey('proposal-keep-1')));
    expect(find.widgetWithText(TextField, 'VFV.TO'), findsOneWidget);
    expect(core.settled.length, 1);
  });

  testWidgets('a public http address is refused, in French', (tester) async {
    final core = FakeCore();
    await pumpTally(tester, core: core, language: 'fr');
    await tap(tester, find.byKey(const ValueKey('tally-brain')));
    await tap(tester, find.byKey(const ValueKey('brain-own')));
    await type(tester, 'own-url', 'http://api.example.com/v1');
    await type(tester, 'own-model', 'gpt');
    await tap(tester, find.byKey(const ValueKey('own-save')));
    expect(find.text(S.errNotPrivate.fr), findsOneWidget);
    expect(core.brain, 'dutiva');
    expect(find.text(S.ownLocalNote.fr), findsOneWidget);
  });

  test('Tally\'s words fill every place on the shared screen', () {
    expect(tallyThinksWords.title, S.brainTitle);
    expect(InvestTally.newChat.en, isNotEmpty);
  });
}
