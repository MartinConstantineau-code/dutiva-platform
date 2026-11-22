// Mira on this phone (ADR-0016): Gemma 4 offered only where the phone can
// run it (or saying why not), downloaded on Wi-Fi by default, its
// progress and check shown, then used as the member's own model through
// the phone's server; the server's address follows its port at launch;
// Remove sends Mira back to the cloud and keeps her conversations. Phone
// and laptop, English and French, light and dark.

import 'dart:async';

import 'package:dutiva_bridge/dutiva_bridge.dart';
import 'package:dutiva_l10n/wellness.dart';
import 'package:dutiva_mind/dutiva_mind.dart';
import 'package:dutiva_wellness/mira_data_screen.dart' show ChoiceCard;
import 'package:dutiva_wellness/phone_mind.dart';
import 'package:dutiva_wellness/phone_mind_setup.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'fake_core.dart';
import 'mira_data_test.dart' show laptop, m, openMindScreen, phone, pumpApp, reveal;

class FakePhoneMind implements PhoneMindPort {
  FakePhoneMind(this.now);
  PhoneMindState now;
  final updatesOut = StreamController<PhoneMindState>.broadcast();
  final calls = <String>[];
  int port = 47321;
  bool startFails = false;

  @override
  Future<PhoneMindState> state() async => now;

  @override
  Future<PhoneMindState> download({bool wifiOnly = true}) async {
    calls.add('download wifiOnly=$wifiOnly');
    return now = const PhoneMindState(state: 'downloading', total: PhoneMind.size);
  }

  @override
  Future<PhoneMindState> remove() async {
    calls.add('remove');
    return now = const PhoneMindState(state: 'absent', total: PhoneMind.size);
  }

  @override
  Future<PhoneMindServer?> start() async {
    calls.add('start');
    if (startFails || !now.ready) return null;
    return (url: 'http://127.0.0.1:$port', token: 'tok', model: PhoneMind.model);
  }

  @override
  Stream<PhoneMindState> get updates => updatesOut.stream;
}

FakePhoneMind fakePhone(PhoneMindState s) {
  final f = FakePhoneMind(s);
  phoneMind = f;
  addTearDown(() => phoneMind = PhoneMindDefault.device);
  return f;
}

Future<void> openPhone(WidgetTester tester, {bool french = false}) async {
  await openMindScreen(tester, french: french);
  final card = find.byKey(const ValueKey('mind-phone'));
  await reveal(tester, card);
  await tester.tap(
    find.descendant(of: card, matching: find.text(m(WellnessPhoneMind.cardTitle, french))),
  );
  await tester.pumpAndSettle();
  expect(find.byType(PhoneMindScreen), findsOneWidget);
}

/// Opens [screen] over the app (the route's future ends only when it closes).
void pushOver(WidgetTester tester, Widget screen) => unawaited(
  tester
      .state<NavigatorState>(find.byType(Navigator).first)
      .push(MaterialPageRoute<void>(builder: (_) => screen)),
);

void main() {
  testWidgets('no runtime on this platform: no offer', (tester) async {
    fakePhone(PhoneMindState.unsupported);
    await pumpApp(tester);
    await openMindScreen(tester);
    expect(find.byKey(const ValueKey('mind-phone')), findsNothing);
  });

  for (final (size, language, theme) in [
    (phone, 'en', ThemeMode.light),
    (phone, 'fr', ThemeMode.dark),
    (laptop, 'en', ThemeMode.dark),
  ]) {
    final fr = language == 'fr';
    testWidgets('download on Wi-Fi, its progress and check, then Mira thinks on the phone '
        '($language, ${theme.name}, ${size.width.round()})', (tester) async {
      final p = fakePhone(const PhoneMindState(state: 'absent', total: PhoneMind.size));
      final core = FakeCore();
      await pumpApp(tester, core: core, size: size, language: language, theme: theme);
      await openPhone(tester, french: fr);
      final gb = fr ? '2,6 Go' : '2.6 GB';
      expect(find.text(m(WellnessPhoneMind.download, fr).replaceAll('{size}', gb)), findsOneWidget);
      expect(find.text(m(WellnessPhoneMind.safety, fr)), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('phone-mind-download')));
      await tester.pumpAndSettle();
      expect(p.calls, ['download wifiOnly=true']);
      p.updatesOut.add(
        const PhoneMindState(state: 'waiting', done: 1000000000, total: PhoneMind.size),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('phone-mind-progress')), findsOneWidget);
      expect(find.text(m(WellnessPhoneMind.waiting, fr)), findsOneWidget);
      p.updatesOut.add(
        const PhoneMindState(state: 'checking', done: PhoneMind.size, total: PhoneMind.size),
      );
      // The check's bar runs without an end: pumped, not settled.
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text(m(WellnessPhoneMind.checking, fr)), findsOneWidget);
      p.now = const PhoneMindState(state: 'ready', done: PhoneMind.size, total: PhoneMind.size);
      p.updatesOut.add(p.now);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('phone-mind-ready')), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('phone-mind-use')));
      await tester.pumpAndSettle();
      expect(core.brain, 'local');
      expect(core.keptModel?.url, 'http://127.0.0.1:47321');
      expect(core.keptModel?.model, PhoneMind.model);
      expect(core.keptToken, 'tok');
      // Back on Mira & your data: the phone is where she thinks.
      expect(find.byType(PhoneMindScreen), findsNothing);
      await reveal(tester, find.byKey(const ValueKey('mind-phone')));
      final card = tester.widget<ChoiceCard>(find.byKey(const ValueKey('mind-phone')));
      expect(card.selected, isTrue);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('the member may allow mobile data before downloading', (tester) async {
    final p = fakePhone(const PhoneMindState(state: 'absent', total: PhoneMind.size));
    await pumpApp(tester);
    await openPhone(tester);
    await tester.tap(find.byKey(const ValueKey('phone-mind-wifi')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('phone-mind-download')));
    await tester.pumpAndSettle();
    expect(p.calls, ['download wifiOnly=false']);
  });

  testWidgets('a phone short of memory is told why, and offered nothing', (tester) async {
    fakePhone(const PhoneMindState(state: 'unsupported', why: 'memory'));
    await pumpApp(tester, language: 'fr');
    await openPhone(tester, french: true);
    expect(find.text(WellnessPhoneMind.noMemory.fr), findsOneWidget);
    expect(find.byKey(const ValueKey('phone-mind-download')), findsNothing);
  });

  testWidgets('Remove, while Mira thinks there, sends her back to the cloud and keeps her talks', (
    tester,
  ) async {
    final p = fakePhone(const PhoneMindState(state: 'ready', total: PhoneMind.size));
    final core = FakeCore()
      ..keptModel = const LocalModel(
        url: 'http://127.0.0.1:47321',
        model: PhoneMind.model,
        hasToken: true,
      )
      ..brain = 'local';
    await pumpApp(tester, core: core);
    await openPhone(tester);
    expect(find.text(WellnessPhoneMind.inUse.en), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('phone-mind-remove')));
    await tester.pumpAndSettle();
    expect(find.text(WellnessPhoneMind.removeAsk.en), findsOneWidget);
    await tester.tap(find.text(WellnessPhoneMind.remove.en).last);
    await tester.pumpAndSettle();
    expect(p.calls, contains('remove'));
    expect(core.brain, 'dutiva');
    expect(core.clearedLocal, 1);
    expect(core.forgotLocalTalks, isFalse);
    expect(find.text(WellnessPhoneMind.removed.en), findsOneWidget);
  });

  test('at launch the coreâ€™s address follows the serverâ€™s port', () async {
    final p = fakePhone(const PhoneMindState(state: 'ready', total: PhoneMind.size))..port = 47322;
    final core = FakeCore()
      ..keptModel = const LocalModel(
        url: 'http://127.0.0.1:47321',
        model: PhoneMind.model,
        hasToken: true,
      )
      ..brain = 'local';
    await startPhoneMind(core);
    expect(p.calls, ['start']);
    expect(core.keptModel?.url, 'http://127.0.0.1:47322');

    // A model of the member's own elsewhere: the phone's server stays off.
    final other = FakeCore()
      ..keptModel = const LocalModel(
        url: 'http://192.168.1.4:11434',
        model: 'llama3',
        hasToken: false,
      );
    p.calls.clear();
    await startPhoneMind(other);
    expect(p.calls, isEmpty);
  });

  for (final (size, language, theme) in [
    (phone, 'fr', ThemeMode.dark),
    (laptop, 'en', ThemeMode.light),
  ]) {
    final fr = language == 'fr';
    testWidgets('in a browser: its own words, no Wi-Fi switch, then Mira thinks on this device '
        '($language, ${theme.name}, ${size.width.round()})', (tester) async {
      const web = 2008432640;
      final p = fakePhone(const PhoneMindState(state: 'absent', total: web));
      final core = FakeCore();
      final (vault, _) = await pumpApp(
        tester,
        core: core,
        size: size,
        language: language,
        theme: theme,
      );
      pushOver(tester, PhoneMindScreen(vault: vault, web: true));
      await tester.pumpAndSettle();
      expect(find.text(m(WellnessPhoneMind.titleWeb, fr)), findsOneWidget);
      expect(find.text(m(WellnessPhoneMind.introWeb, fr)), findsOneWidget);
      await reveal(
        tester,
        find.byKey(const ValueKey('phone-mind-download')),
        screen: PhoneMindScreen,
      );
      expect(find.text(m(WellnessPhoneMind.keepOpen, fr)), findsOneWidget);
      expect(find.byKey(const ValueKey('phone-mind-wifi')), findsNothing);
      final gb = fr ? '2,0 Go' : '2.0 GB';
      expect(find.text(m(WellnessPhoneMind.download, fr).replaceAll('{size}', gb)), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('phone-mind-download')));
      await tester.pumpAndSettle();
      expect(p.calls, ['download wifiOnly=true']);

      p.now = const PhoneMindState(state: 'ready', done: web, total: web);
      p.updatesOut.add(p.now);
      await tester.pumpAndSettle();
      expect(find.text(m(WellnessPhoneMind.readyWeb, fr)), findsOneWidget);
      await reveal(tester, find.byKey(const ValueKey('phone-mind-use')), screen: PhoneMindScreen);
      await tester.tap(find.byKey(const ValueKey('phone-mind-use')));
      await tester.pumpAndSettle();
      expect(core.brain, 'local');
      expect(core.keptModel?.url, PhoneMind.webAddress);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('a browser without WebGPU is told why, and offered nothing', (tester) async {
    fakePhone(const PhoneMindState(state: 'unsupported', why: 'webgpu'));
    final (vault, _) = await pumpApp(tester);
    pushOver(tester, PhoneMindScreen(vault: vault, web: true));
    await tester.pumpAndSettle();
    expect(find.text(WellnessPhoneMind.noWebGpu.en), findsOneWidget);
    expect(find.byKey(const ValueKey('phone-mind-download')), findsNothing);
  });
}
