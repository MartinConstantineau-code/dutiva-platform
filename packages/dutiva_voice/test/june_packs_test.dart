import 'package:dutiva_voice/dutiva_voice.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('ca.dutiva/voice');

  group('June’s packs from the store', () {
    test('reads the store’s answer, and reports ready only with all four files', () {
      final ready = JunePacks.from({
        'state': 'ready',
        'total': 68500000,
        'done': 68500000,
        'paths': {
          'config.json': '/a/config.json',
          'model.safetensors': '/a/model.safetensors',
          'tokenizer.json': '/a/tokenizer.json',
          'june-pocket.safetensors': '/b/june-pocket.safetensors',
        },
        'error': null,
      });
      expect(ready.ready, isTrue);
      expect(ready.paths['june-pocket.safetensors'], '/b/june-pocket.safetensors');
      expect(ready.total, 68500000);

      final partial = JunePacks.from({
        'state': 'ready',
        'paths': {'config.json': '/a/config.json'},
      });
      expect(partial.ready, isFalse);
      expect(JunePacks.from(null).state, 'unavailable');
      expect(JunePacks.from({'state': 'wifi', 'total': 5, 'error': -6}).error, -6);
    });

    test('no plugin (not Android): unavailable, and nothing to remove', () async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
        channel,
        null,
      );
      expect((await DeviceSpeech.instance.junePacks()).state, 'unavailable');
      expect(await DeviceSpeech.instance.removeJune(), isFalse);
    });

    test('the store’s progress arrives as junePack events', () async {
      final seen = <JunePacks>[];
      final sub = DeviceSpeech.instance.junePackUpdates.listen(seen.add);
      await TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.handlePlatformMessage(
        channel.name,
        const StandardMethodCodec().encodeMethodCall(
          const MethodCall('junePack', {'state': 'downloading', 'total': 100, 'done': 40}),
        ),
        (_) {},
      );
      await pumpEventQueue();
      expect(seen.single.state, 'downloading');
      expect(seen.single.done, 40);
      await sub.cancel();
    });
  });
}
