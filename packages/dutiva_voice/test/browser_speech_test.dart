// The browser's voice and player (ADR-0008, parity), in a real browser:
// flutter test --platform chrome test/browser_speech_test.dart
@TestOn('browser')
library;

import 'dart:async';
import 'dart:typed_data';

import 'package:dutiva_voice/dutiva_voice.dart';
import 'package:flutter_test/flutter_test.dart';

/// [ms] of silence-level PCM at 16 kHz (the test hears nothing).
Uint8List pcm(int ms) => Uint8List(32 * ms);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('a browser has a player, so the server voice can be asked for', () async {
    final caps = await DeviceSpeech.instance.caps('en');
    expect(caps.player, isTrue);
    // Its platform recognizer sends audio away: never offered. The ear on
    // the device is the browser's own speech model where Chrome supports it.
    expect(caps.platformEar, isFalse);
    expect(caps.onDeviceEar, isTrue);

    final unsupported = await DeviceSpeech.instance.caps('de');
    expect(unsupported.platformEar, isFalse);
    expect(unsupported.onDeviceEar, isFalse);
  });

  test('lines play in the order they were opened, each to its end', () async {
    final player = DevicePlayer();
    final order = <String>[];
    final first = Completer<bool>();
    final second = Completer<bool>();
    final a = player.open(
      onEnd: (f) {
        order.add('a');
        first.complete(f);
      },
    );
    final b = player.open(
      onEnd: (f) {
        order.add('b');
        second.complete(f);
      },
    );
    // The second line's parts arrive first; they wait for the first line.
    b
      ..add(pcm(60), 16000)
      ..complete();
    a
      ..add(pcm(80), 16000)
      ..add(pcm(40), 16000);
    expect(a.queued, closeTo(0.12, 1e-9));
    a.complete();
    expect(await first.future.timeout(const Duration(seconds: 5)), isTrue);
    expect(await second.future.timeout(const Duration(seconds: 5)), isTrue);
    expect(order, ['a', 'b']);
    expect(a.ended && b.ended, isTrue);
  });

  test('a cancelled line ends unfinished and the next one plays', () async {
    final player = DevicePlayer();
    final ends = <String, bool>{};
    final done = Completer<void>();
    final a = player.open(onEnd: (f) => ends['a'] = f);
    final b = player.open(
      onEnd: (f) {
        ends['b'] = f;
        done.complete();
      },
    );
    a.add(pcm(2000), 16000);
    b
      ..add(pcm(50), 16000)
      ..complete();
    a.cancel();
    await done.future.timeout(const Duration(seconds: 5));
    expect(ends, {'a': false, 'b': true});
  });

  test('stop ends every line unfinished', () async {
    final player = DevicePlayer();
    final ends = <bool>[];
    player.open(onEnd: ends.add).add(pcm(500), 16000);
    player.open(onEnd: ends.add);
    await player.stop();
    expect(ends, [false, false]);
  });

  test('a part outside 8 to 48 kHz, or too short, is ignored', () {
    final line = DevicePlayer().open(onEnd: (_) {});
    line
      ..add(pcm(10), 4000)
      ..add(Uint8List(1), 16000);
    expect(line.queued, 0);
    line.cancel();
  });
}
