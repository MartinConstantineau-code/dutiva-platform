// Mira's voice on the member's own provider (ADR-0014), over the fake
// core: from "Mira & your data", a preset fills the address and models,
// the key is kept and never shown again, the switches wait until the
// provider is saved and say where speech goes first, a refused address
// says why, and forgetting asks first. Phone and laptop, English and
// French, light and dark.

import 'package:dutiva_l10n/wellness.dart';
import 'package:dutiva_wellness/own_voice_setup.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fake_core.dart';
import 'mira_data_test.dart' show laptop, openMindScreen, pumpApp;

Future<void> openOwnVoice(WidgetTester tester, {bool french = false}) async {
  await openMindScreen(tester, french: french);
  final card = find.byKey(const ValueKey('voice-own'));
  await tester.scrollUntilVisible(card, 200, scrollable: find.byType(Scrollable).first);
  await tester.ensureVisible(card);
  await tester.pumpAndSettle();
  await tester.tap(card);
  await tester.pumpAndSettle();
  expect(find.byType(OwnVoiceScreen), findsOneWidget);
}

Future<void> tapKey(WidgetTester tester, String key) async {
  final f = find.byKey(ValueKey(key));
  final list = find.descendant(of: find.byType(OwnVoiceScreen), matching: find.byType(Scrollable));
  if (f.evaluate().isEmpty) {
    await tester.scrollUntilVisible(f, 200, scrollable: list.first);
  }
  await tester.ensureVisible(f);
  await tester.pumpAndSettle();
  await tester.tap(f);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('OpenRouter with the member\'s key: kept, never shown, then her voice', (
    tester,
  ) async {
    final core = FakeCore();
    await pumpApp(tester, core: core);
    await openOwnVoice(tester);
    // OpenRouter is the first preset, filled already; nothing is used yet.
    expect(find.text('https://openrouter.ai/api/v1'), findsOneWidget);
    expect(find.byKey(const ValueKey('own-voice-speak')), findsNothing);
    await tester.enterText(find.byKey(const ValueKey('own-voice-key')), 'sk-or-member');
    await tapKey(tester, 'own-voice-save');
    expect(core.keptVoiceKey, 'sk-or-member');
    expect(core.keptVoice!.ttsModel, 'openai/gpt-4o-mini-tts');
    expect(core.keptVoice!.speak, isFalse);
    // The key field is empty again, and says one is kept.
    expect(find.text('sk-or-member'), findsNothing);
    expect(find.text(WellnessOwnVoice.keyKept.en), findsOneWidget);
    // Where speech goes, before the switches.
    expect(
      find.text(WellnessOwnVoice.whereItGoes.en.replaceAll('{host}', 'openrouter.ai')),
      findsOneWidget,
    );
    await tapKey(tester, 'own-voice-speak');
    expect(core.keptVoice!.speak, isTrue);
    expect(core.keptVoice!.listen, isFalse);
    await tapKey(tester, 'own-voice-listen');
    expect(core.keptVoice!.listen, isTrue);
    // Back on "Mira & your data", the card says it is on, through whom.
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(
      find.text(WellnessOwnVoice.cardOn.en.replaceAll('{host}', 'openrouter.ai')),
      findsOneWidget,
    );
  });

  testWidgets('a public http address is refused, in French, dark, on a laptop', (tester) async {
    final core = FakeCore();
    await pumpApp(tester, core: core, size: laptop, theme: ThemeMode.dark, language: 'fr');
    await openOwnVoice(tester, french: true);
    await tester.enterText(
      find.byKey(const ValueKey('own-voice-url')),
      'http://api.example.com/v1',
    );
    await tapKey(tester, 'own-voice-save');
    expect(core.keptVoice, isNull);
    expect(find.text(WellnessOwnVoice.errAddress.fr), findsOneWidget);
  });

  testWidgets('a voice on my computer speaks but has no ears; forgetting asks first', (
    tester,
  ) async {
    final core = FakeCore();
    await pumpApp(tester, core: core);
    await openOwnVoice(tester);
    await tapKey(tester, 'own-voice-preset-2');
    await tapKey(tester, 'own-voice-save');
    expect(core.keptVoice!.url, 'http://localhost:8880/v1');
    expect(core.keptVoice!.hasKey, isFalse);
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('own-voice-listen')),
      200,
      scrollable: find
          .descendant(of: find.byType(OwnVoiceScreen), matching: find.byType(Scrollable))
          .first,
    );
    final listen = tester.widget<SwitchListTile>(find.byKey(const ValueKey('own-voice-listen')));
    expect(listen.onChanged, isNull);
    // "Saved." goes before the forget button is reached.
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    await tapKey(tester, 'own-voice-forget');
    expect(find.text(WellnessOwnVoice.forgetBody.en), findsOneWidget);
    await tester.tap(find.text(WellnessOwnVoice.forget.en).last);
    await tester.pumpAndSettle();
    expect(core.keptVoice, isNull);
  });
}
