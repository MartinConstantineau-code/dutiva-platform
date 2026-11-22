// Mira's own voice on this phone (ADR-0004, 2026-11-21): June's packs
// from Google Play, offered only where a store delivers them; the
// download with its size and progress, Wi-Fi first, Remove after a
// confirm; once her files land she loads, and the screen says what the
// core decided. Phone and laptop, English and French, light and dark.

import 'dart:async';

import 'package:dutiva_bridge/dutiva_bridge.dart';
import 'package:dutiva_l10n/wellness.dart';
import 'package:dutiva_voice/dutiva_voice.dart';
import 'package:dutiva_wellness/june_setup.dart';
import 'package:dutiva_wellness/voice.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'fake_speech.dart';
import 'mira_data_test.dart' show laptop, m, openMindScreen, phone, pumpApp, reveal;

const facts = LocalFacts(
  freeMemMb: 4000,
  abi64: true,
  powerSaver: false,
  thermal: 0,
  warmupSpeed: 3,
  cpuDotprodFp16: true,
);

const paths = {
  'config.json': '/packs/june_model/config.json',
  'model.safetensors': '/packs/june_model/model.safetensors',
  'tokenizer.json': '/packs/june_model/tokenizer.json',
  'june-pocket.safetensors': '/packs/june_voice/june-pocket.safetensors',
};

FakeSpeechDevice device({JunePacks packs = JunePacks.unavailable}) {
  final d = FakeSpeechDevice(onDevice: false, platform: false, hasVoice: true)..packs = packs;
  speechDevice = d;
  addTearDown(() => speechDevice = const SpeechDevice());
  return d;
}

Future<void> openJune(WidgetTester tester, {bool french = false}) async {
  await openMindScreen(tester, french: french);
  final card = find.byKey(const ValueKey('voice-june'));
  await reveal(tester, card);
  await tester.tap(card);
  await tester.pumpAndSettle();
  expect(find.byType(JuneScreen), findsOneWidget);
}

/// Opens [screen] over the app (the route's future ends only when it closes).
void pushOver(WidgetTester tester, Widget screen) => unawaited(
  tester
      .state<NavigatorState>(find.byType(Navigator).first)
      .push(MaterialPageRoute<void>(builder: (_) => screen)),
);

void main() {
  testWidgets('no store and nothing installed: no offer', (tester) async {
    device();
    await pumpApp(tester);
    await openMindScreen(tester);
    await reveal(tester, find.byKey(const ValueKey('voice-own')));
    expect(find.byKey(const ValueKey('voice-june')), findsNothing);
  });

  for (final (size, language, theme) in [
    (phone, 'en', ThemeMode.light),
    (phone, 'fr', ThemeMode.dark),
    (laptop, 'en', ThemeMode.dark),
  ]) {
    final fr = language == 'fr';
    testWidgets('download, progress, then her own voice on this phone '
        '($language, ${theme.name}, ${size.width.round()})', (tester) async {
      final d = device(packs: const JunePacks(state: 'absent', total: 68500000));
      await pumpApp(tester, size: size, language: language, theme: theme);
      await openJune(tester, french: fr);
      expect(find.text(m(WellnessJune.wifiOnly, fr)), findsOneWidget);
      final mb = fr ? '69 Mo' : '69 MB';
      expect(find.text(m(WellnessJune.download, fr).replaceAll('{size}', mb)), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('june-download')));
      await tester.pumpAndSettle();
      expect(d.packCalls, ['fetch']);
      d.juneUpdates.add(const JunePacks(state: 'downloading', total: 68500000, done: 30000000));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('june-progress')), findsOneWidget);
      expect(
        find.text(
          m(
            WellnessJune.downloading,
            fr,
          ).replaceAll('{done}', fr ? '30 Mo' : '30 MB').replaceAll('{total}', mb),
        ),
        findsOneWidget,
      );

      // Her files land: she loads, and the core's plan lets her speak.
      d.juneOut = (FakeLocalVoice(), facts);
      d.packs = const JunePacks(state: 'ready', total: 68500000, done: 68500000, paths: paths);
      d.juneUpdates.add(d.packs);
      await tester.pumpAndSettle();
      expect(d.packCalls, ['fetch']);
      expect(find.byKey(const ValueKey('june-on')), findsOneWidget);
      expect(find.text(m(WellnessJune.englishOnly, fr)), findsOneWidget);
      expect(tester.takeException(), isNull);

      // Remove asks first, then she is gone and the offer is back.
      await tester.tap(find.byKey(const ValueKey('june-remove')));
      await tester.pumpAndSettle();
      expect(find.text(m(WellnessJune.removeAsk, fr)), findsOneWidget);
      await tester.tap(find.text(m(WellnessJune.remove, fr)).last);
      await tester.pump();
      d.juneOut = null;
      await tester.pumpAndSettle();
      expect(d.packCalls, ['fetch', 'remove']);
      expect(find.text(m(WellnessJune.removed, fr)), findsOneWidget);
      expect(find.byKey(const ValueKey('june-download')), findsOneWidget);
    });
  }

  testWidgets('waiting for Wi-Fi: the member may allow mobile data', (tester) async {
    final d = device(packs: const JunePacks(state: 'wifi', total: 68500000));
    await pumpApp(tester);
    await openJune(tester);
    expect(find.text(WellnessJune.waitingWifi.en), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('june-allow')));
    await tester.pumpAndSettle();
    expect(d.packCalls, ['confirm']);
  });

  testWidgets('a failed download says so and offers to try again', (tester) async {
    final d = device(packs: const JunePacks(state: 'failed', total: 68500000));
    await pumpApp(tester, language: 'fr');
    await openJune(tester, french: true);
    expect(find.text(WellnessJune.failed.fr), findsOneWidget);
    await tester.tap(find.text(WellnessJune.retry.fr));
    await tester.pumpAndSettle();
    expect(d.packCalls, ['fetch']);
  });

  testWidgets('on a phone the core turns down, she uses the phoneâ€™s voice and it says why', (
    tester,
  ) async {
    device(
      packs: const JunePacks(state: 'ready', total: 68500000, paths: paths),
    ).juneOut = (
      FakeLocalVoice(),
      const LocalFacts(
        freeMemMb: 4000,
        abi64: true,
        powerSaver: true,
        thermal: 0,
        warmupSpeed: 3,
        cpuDotprodFp16: true,
      ),
    );
    await pumpApp(tester);
    await openJune(tester);
    expect(find.byKey(const ValueKey('june-cant')), findsOneWidget);
    expect(find.byKey(const ValueKey('june-on')), findsNothing);
  });

  testWidgets('installed for testing (no store): shown, with no Remove', (tester) async {
    final d = device()..juneInstalledForTesting = true;
    d.juneOut = (FakeLocalVoice(), facts);
    await pumpApp(tester);
    await openJune(tester);
    expect(find.byKey(const ValueKey('june-testing')), findsOneWidget);
    expect(find.byKey(const ValueKey('june-remove')), findsNothing);
  });

  for (final (size, language, theme) in [
    (phone, 'fr', ThemeMode.light),
    (laptop, 'en', ThemeMode.dark),
  ]) {
    final fr = language == 'fr';
    testWidgets('in a browser: her voice on this device, in its own words '
        '($language, ${theme.name}, ${size.width.round()})', (tester) async {
      final d = device(packs: const JunePacks(state: 'absent', total: 219787425));
      final (vault, _) = await pumpApp(tester, size: size, language: language, theme: theme);
      pushOver(tester, JuneScreen(vault: vault, web: true));
      await tester.pumpAndSettle();
      expect(find.text(m(WellnessJune.introWeb, fr)), findsOneWidget);
      expect(find.text(m(WellnessJune.keepOpen, fr)), findsOneWidget);
      expect(find.text(m(WellnessJune.wifiOnly, fr)), findsNothing);
      await tester.tap(find.byKey(const ValueKey('june-download')));
      await tester.pumpAndSettle();
      expect(d.packCalls, ['fetch']);

      d.juneOut = (FakeLocalVoice(), facts);
      d.packs = const JunePacks(state: 'ready', total: 219787425, done: 219787425, paths: paths);
      d.juneUpdates.add(d.packs);
      await tester.pumpAndSettle();
      expect(find.text(m(WellnessJune.onWeb, fr)), findsOneWidget);
      expect(find.text(m(WellnessJune.englishOnlyWeb, fr)), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('june-remove')));
      await tester.pumpAndSettle();
      expect(find.text(m(WellnessJune.removeAskWeb, fr)), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }
}
