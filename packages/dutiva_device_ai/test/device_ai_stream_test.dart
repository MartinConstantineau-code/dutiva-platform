// The stream contract between the package's Dart side and its platform
// code (ADR-0018 amended: the hand-off streams). The platform's channels
// are mocked: `status` and `gemmaState` on the method channel, and each
// turn on the event channel, whose pieces must come out one by one, before
// the end, never as one finished string.

import 'package:dutiva_device_ai/dutiva_device_ai.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  const methods = MethodChannel('dutiva_device_ai');
  const generate = EventChannel('dutiva_device_ai/generate');

  void device({required String builtIn, required String gemma}) {
    messenger.setMockMethodCallHandler(methods, (call) async {
      return switch (call.method) {
        'status' => {'builtIn': builtIn, 'builtInName': 'Gemini Nano', 'gemma': true},
        'gemmaState' => {'state': gemma, 'done': 0, 'total': 0},
        _ => null,
      };
    });
  }

  final asked = <Map<Object?, Object?>>[];
  setUp(() {
    asked.clear();
    messenger.setMockStreamHandler(
      generate,
      MockStreamHandler.inline(
        onListen: (args, sink) {
          asked.add(args as Map<Object?, Object?>);
          sink
            ..success('One ')
            ..success('step ')
            ..success('at a time.')
            ..endOfStream();
        },
      ),
    );
  });

  const lines = [
    (role: 'system', content: 'Rules'),
    (role: 'user', content: 'Hi'),
    (role: 'assistant', content: 'Hello.'),
    (role: 'user', content: 'And now?'),
  ];

  test('the platform\'s own model streams its pieces, the turn flattened', () async {
    device(builtIn: 'available', gemma: 'absent');
    const ai = PlatformDeviceAi();
    expect(await ai.ready(), isTrue);
    final pieces = await ai.reply(lines, lang: 'fr').toList();
    expect(pieces, ['One ', 'step ', 'at a time.']);
    expect(asked.single['engine'], 'builtIn');
    expect(asked.single['system'], 'Rules');
    expect(asked.single['prompt'], endsWith('And now?'));
    expect(asked.single['lang'], 'fr');
  });

  test('Gemma streams its pieces, the conversation as history', () async {
    device(builtIn: 'unavailable', gemma: 'ready');
    const ai = PlatformDeviceAi();
    final pieces = <String>[];
    await for (final p in ai.reply(lines, lang: 'en', temperature: 0.4)) {
      // Each piece arrives on its own, before the reply is whole.
      pieces.add(p);
    }
    expect(pieces, hasLength(3));
    expect(asked.single['engine'], 'gemma');
    expect(asked.single['prompt'], 'And now?');
    expect(asked.single['history'], [
      {'role': 'user', 'content': 'Hi'},
      {'role': 'assistant', 'content': 'Hello.'},
    ]);
    expect(asked.single['temperature'], 0.4);
  });

  test('no model here: an error, and no turn is asked', () async {
    device(builtIn: 'unavailable', gemma: 'absent');
    const ai = PlatformDeviceAi();
    expect(await ai.ready(), isFalse);
    await expectLater(ai.reply(lines, lang: 'en'), emitsError(isStateError));
    expect(asked, isEmpty);
  });
}
