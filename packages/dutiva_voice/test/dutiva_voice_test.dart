import 'dart:math' as math;
import 'dart:typed_data';

import 'package:dutiva_voice/dutiva_voice.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// [ms] of 16 kHz audio at [level] (0 to 1 of full scale): a tone, or near
/// silence at a small level.
Uint8List audio(int ms, double level) {
  final n = 16 * ms;
  final b = ByteData(n * 2);
  for (var i = 0; i < n; i++) {
    b.setInt16(i * 2, (math.sin(i / 3) * level * 32767).round(), Endian.little);
  }
  return b.buffer.asUint8List();
}

/// Feeds [ms] in 20 ms chunks; every signal.
List<VadSignal> feed(Vad vad, int ms, double level) => [
  for (var t = 0; t < ms; t += 20) ...vad.feed(audio(20, level)),
];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('a phrase starts above the room and ends after its pause', () {
    final vad = Vad();
    expect(feed(vad, 500, 0.003), isEmpty, reason: 'a quiet room is not speech');
    final start = feed(vad, 600, 0.2);
    expect(start.first, isA<VadSpeech>());
    expect(vad.speaking, isTrue);
    expect(feed(vad, 400, 0.003), isEmpty, reason: 'a short pause is part of the phrase');
    final end = feed(vad, 600, 0.003);
    final phrase = end.whereType<VadUtterance>().single;
    // The pre-roll, the speech, and its pauses: about 1.9 s at 32 kB/s.
    expect(phrase.pcm.length, greaterThan(32 * 1500));
    expect(vad.speaking, isFalse);
  });

  test('a click is not speech, and a member who ends early is heard', () {
    final vad = Vad();
    feed(vad, 300, 0.003);
    feed(vad, 100, 0.3);
    expect(feed(vad, 1000, 0.003).whereType<VadUtterance>(), isEmpty);
    feed(vad, 400, 0.2);
    expect(vad.flush(), isNotNull);
    expect(vad.flush(), isNull);
  });

  test('a phrase never runs past its limit', () {
    final vad = Vad(maxLength: const Duration(seconds: 2));
    feed(vad, 200, 0.003);
    final signals = feed(vad, 3000, 0.2);
    expect(signals.whereType<VadUtterance>(), hasLength(1));
  });

  test('the fallback ear moves on only when the first cannot listen', () async {
    final first = _Scripted([const EarFailed('unavailable')]);
    final then = _Scripted([const Heard('hello', isFinal: true), const EarEnded()]);
    final got = <EarEvent>[];
    await FallbackEar(first, then).open('en', got.add);
    expect(got.map((e) => e.runtimeType), [Heard, EarEnded]);
    // Denied is the member's answer: never moved past.
    final got2 = <EarEvent>[];
    await FallbackEar(_Scripted([const EarFailed('denied')]), then).open('en', got2.add);
    expect((got2.single as EarFailed).failure, 'denied');
  });

  test('without the platform plugin the device can do nothing', () async {
    expect((await DeviceSpeech.instance.caps('en')).onDeviceEar, isFalse);
    // The channel speaks back: a phrase heard on the device reaches its ear.
    const channel = MethodChannel('ca.dutiva/voice');
    final calls = <MethodCall>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      channel,
      (call) async {
        calls.add(call);
        return switch (call.method) {
          'askMic' => true,
          'caps' => {'onDevice': true, 'platform': true, 'voice': true},
          _ => null,
        };
      },
    );
    expect((await DeviceSpeech.instance.caps('fr')).voice, isTrue);
    final got = <EarEvent>[];
    await DeviceEar(onDevice: true).open('fr', got.add);
    final listen = calls.lastWhere((c) => c.method == 'listen');
    expect((listen.arguments as Map)['onDevice'], isTrue);
    final session = (listen.arguments as Map)['session'];
    Future<void> signal(String m, Map<String, Object?> a) =>
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.handlePlatformMessage(
          'ca.dutiva/voice',
          const StandardMethodCodec().encodeMethodCall(MethodCall(m, a)),
          (_) {},
        );
    await signal('heard', {'session': session, 'text': 'Bonjour', 'final': true});
    await signal('ended', {'session': session});
    await signal('ended', {'session': session});
    expect(got.map((e) => e.runtimeType), [Heard, EarEnded]);
  });
}

class _Scripted implements Ear {
  _Scripted(this.events);
  final List<EarEvent> events;

  @override
  Future<void> open(String lang, void Function(EarEvent) on) async => events.forEach(on);

  @override
  Future<void> stop() async {}

  @override
  Future<void> cancel() async {}
}
