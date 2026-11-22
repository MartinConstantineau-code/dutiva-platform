// Where Tally thinks (ADR-0015): the holder's own model with their key,
// a model on this device, and the conversations they keep here. Phone and
// laptop, English and French, light and dark.

import 'package:dutiva_bridge/dutiva_bridge.dart';
import 'package:dutiva_device_ai/dutiva_device_ai.dart' show DeviceAiStatus, GemmaModel;
import 'package:dutiva_invest/book.dart';
import 'package:dutiva_invest/device_model.dart';
import 'package:dutiva_invest/main.dart';
import 'package:dutiva_invest/settings.dart';
import 'package:dutiva_invest/strings.dart';
import 'package:dutiva_invest/tally_model_screen.dart';
import 'package:dutiva_l10n/invest.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'app_test.dart' show laptop, openTab, phone;
import 'fake_core.dart';

class FakeEngine implements TallyDeviceEngine {
  FakeEngine({this.ready = true, this.setup});
  final bool ready;

  /// When given, ready once Gemma's file is "downloaded" there.
  final FakeDeviceSetup? setup;
  final asked = <List<ChatLine>>[];

  @override
  String get name => 'Gemma';
  @override
  Future<bool> available() async => setup?.here ?? ready;
  @override
  Future<String> answer(List<ChatLine> lines, {required String lang}) async {
    asked.add(lines);
    return 'From this phone.';
  }
}

class FakeDeviceSetup implements DeviceSetup {
  FakeDeviceSetup({this.builtIn = 'unavailable', this.builtInName = '', this.gemmaHere = true});
  String builtIn;
  final String builtInName;
  final bool gemmaHere;
  bool here = false;
  String? tokenSent;

  @override
  GemmaModel get gemma => GemmaModel.gemma4E2B;
  @override
  Future<DeviceAiStatus> status() async =>
      DeviceAiStatus(builtIn: builtIn, builtInName: builtInName, gemma: gemmaHere);
  @override
  Future<bool> gemmaReady() async => here;
  @override
  Future<void> prepareBuiltIn() async => builtIn = 'available';
  @override
  Stream<double> downloadGemma({String? token}) async* {
    tokenSent = token;
    yield 0.5;
    here = true;
    yield 1;
  }

  @override
  Future<void> removeGemma() async => here = false;
}

Future<void> pumpTally(
  WidgetTester tester, {
  required FakeCore core,
  List<TallyDeviceEngine> engines = const [],
  DeviceSetup setup = const NoDeviceSetup(),
  Size size = phone,
  String language = 'en',
  ThemeMode theme = ThemeMode.light,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final book = Book(core, deviceEngines: engines, deviceSetup: setup);
  await book.load();
  final prefs = Prefs(themeMode: theme, language: language, write: (_, _) async {});
  await tester.pumpWidget(InvestApp(boot: Future.value(book), prefs: prefs));
  await tester.pumpAndSettle();
  await openTab(tester, S.tallyTab, french: language == 'fr');
}

/// Types into a field that may sit below the fold.
Future<void> type(WidgetTester tester, String key, String text) async {
  final f = find.byKey(ValueKey(key));
  await tester.scrollUntilVisible(f, 120, scrollable: find.byType(Scrollable).last);
  await tester.enterText(f, text);
  await tester.pumpAndSettle();
}

Future<void> tap(WidgetTester tester, Finder f) async {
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
    expect(find.byType(TallyModelScreen), findsOneWidget);
    // No model on this device in this build: offered, not chosen.
    expect(find.text(S.brainDeviceNone.en), findsOneWidget);

    await type(tester, 'own-url', 'https://openrouter.ai/api/v1');
    await type(tester, 'own-key', 'sk-or-test');
    await tester.pumpAndSettle();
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
    await tester.enterText(find.byKey(const ValueKey('chat-input')), 'Is VTI too big?');
    await tap(tester, find.byKey(const ValueKey('chat-send')));
    expect(core.tallyCalls.last, ('own', 'Is VTI too big?'));
    expect(find.text('From your model.'), findsOneWidget);
    expect(find.text(S.onDevice.en), findsOneWidget);
    // Reactions and undo are the server's: none here.
    expect(find.byKey(const ValueKey('react-l1')), findsNothing);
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

  testWidgets('a model on this device answers; a crisis turn reaches none (laptop)', (
    tester,
  ) async {
    final engine = FakeEngine();
    final core = FakeCore();
    await pumpTally(
      tester,
      core: core,
      engines: [engine],
      setup: FakeDeviceSetup(builtIn: 'available', builtInName: 'Gemini Nano'),
      size: laptop,
    );
    await tap(tester, find.byKey(const ValueKey('tally-brain')));
    expect(find.text(S.brainDeviceHint.en), findsOneWidget);
    await tap(tester, find.byKey(const ValueKey('brain-device')));
    expect(core.brain, 'device');
    await tester.pageBack();
    await tester.pumpAndSettle();

    await tap(tester, find.byKey(const ValueKey('tally-new')));
    await tester.enterText(find.byKey(const ValueKey('chat-input')), 'I want to kill myself');
    await tap(tester, find.byKey(const ValueKey('chat-send')));
    expect(find.byKey(const ValueKey('crisis-card')), findsOneWidget);
    expect(engine.asked, isEmpty);

    await tester.enterText(find.byKey(const ValueKey('chat-input')), 'How big is XEQT?');
    await tap(tester, find.byKey(const ValueKey('chat-send')));
    expect(engine.asked.single.last.content, 'How big is XEQT?');
    expect(find.text('From this phone.'), findsOneWidget);
    expect(core.tallyCalls, isEmpty);
  });

  testWidgets('Gemma downloads on this device, then Tally thinks there (French, dark)', (
    tester,
  ) async {
    final setup = FakeDeviceSetup();
    final engine = FakeEngine(setup: setup);
    final core = FakeCore();
    await pumpTally(
      tester,
      core: core,
      engines: [engine],
      setup: setup,
      language: 'fr',
      theme: ThemeMode.dark,
    );
    await tap(tester, find.byKey(const ValueKey('tally-brain')));
    await tap(tester, find.byKey(const ValueKey('brain-device')));
    expect(core.brain, 'dutiva');
    final get = find.byKey(const ValueKey('device-gemma-get'));
    await tester.scrollUntilVisible(get, 120, scrollable: find.byType(Scrollable).last);
    expect(find.text('Télécharger Gemma 4 E2B (2,6 Go)'), findsOneWidget);
    await type(tester, 'device-gemma-token', 'hf_test');
    await tap(tester, get);
    expect(setup.tokenSent, 'hf_test');
    expect(core.brain, 'device');
    expect(find.text('Gemma 4 E2B est sur cet appareil.', skipOffstage: false), findsOneWidget);

    await tap(tester, find.byKey(const ValueKey('device-gemma-remove')));
    expect(setup.here, isFalse);
    expect(core.brain, 'dutiva');
  });

  testWidgets('a phone with Gemini Nano to fetch gets it on a tap', (tester) async {
    final setup = FakeDeviceSetup(
      builtIn: 'downloadable',
      builtInName: 'Gemini Nano',
      gemmaHere: false,
    );
    final core = FakeCore();
    await pumpTally(tester, core: core, engines: [FakeEngine(ready: true)], setup: setup);
    await tap(tester, find.byKey(const ValueKey('tally-brain')));
    await tap(tester, find.byKey(const ValueKey('brain-device')));
    expect(core.brain, 'device');
    expect(setup.builtIn, 'downloadable');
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
      engines: [FakeEngine()],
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
    await type(tester, 'own-url', 'http://api.example.com/v1');
    await type(tester, 'own-model', 'gpt');
    await tap(tester, find.byKey(const ValueKey('own-save')));
    expect(find.text(S.errNotPrivate.fr), findsOneWidget);
    expect(core.brain, 'dutiva');
    expect(find.text(S.ownLocalNote.fr), findsOneWidget);
  });

  test('only a public https address reads as a cloud provider', () {
    expect(looksCloud('https://openrouter.ai/api/v1'), isTrue);
    expect(looksCloud('http://localhost:11434'), isFalse);
    expect(looksCloud('https://192.168.1.4:8443'), isFalse);
    expect(InvestTally.newChat.en, isNotEmpty);
  });
}
