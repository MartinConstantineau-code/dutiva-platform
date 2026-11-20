import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:dutiva_voice/dutiva_voice.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:record/record.dart';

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

const channel = MethodChannel('ca.dutiva/voice');

/// A signal from the platform side, as the Kotlin plugin sends it.
Future<void> signal(String m, Map<String, Object?> a) =>
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.handlePlatformMessage(
      'ca.dutiva/voice',
      const StandardMethodCodec().encodeMethodCall(MethodCall(m, a)),
      (_) {},
    );

/// Answers every call on the channel with nothing, keeping each one.
List<MethodCall> recordCalls() {
  final calls = <MethodCall>[];
  final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  messenger.setMockMethodCallHandler(channel, (call) async {
    calls.add(call);
    return null;
  });
  addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
  return calls;
}

/// The id the last `speak` call gave its line.
int lastSpoken(List<MethodCall> calls) =>
    (calls.lastWhere((c) => c.method == 'speak').arguments as Map)['id']! as int;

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
    await signal('ready', {'session': session});
    await signal('heard', {'session': session, 'text': 'Bonjour', 'final': true});
    await signal('ended', {'session': session});
    await signal('ended', {'session': session});
    expect(got.map((e) => e.runtimeType), [EarReady, Heard, EarEnded]);
  });

  test('her voice reports each word it reaches, until the line is spoken', () async {
    final calls = recordCalls();
    const text = 'Ça va. Très bien, merci.';
    final events = <String>[];
    await DeviceVoice().say(
      text,
      'fr',
      onStart: () => events.add('start'),
      onWord: (start) => events.add('word $start'),
      onEnd: (finished) => events.add('end $finished'),
    );
    final speak = calls.lastWhere((c) => c.method == 'speak').arguments as Map;
    expect(speak['text'], text, reason: 'the engine is given the very text the indices are into');
    expect(speak['lang'], 'fr');
    final id = lastSpoken(calls);
    // A UTF-16 index, as Android reports it and as Dart indexes a String
    // (in UTF-8 bytes "Très" would start at 8).
    final tres = text.indexOf('Très');
    expect(tres, 7);

    await signal('spoke', {'id': id});
    await signal('word', {'id': id, 'start': 0});
    await signal('word', {'id': id + 1, 'start': 3}); // another line's word
    await signal('word', {'id': id, 'start': tres});
    await signal('word', {'id': id, 'start': text.length}); // not in the text
    await signal('word', {'id': id, 'start': -1});
    await signal('word', {'id': id}); // no start at all
    await signal('spoken', {'id': id, 'finished': true});
    await signal('word', {'id': id, 'start': tres}); // after the line ended
    expect(events, ['start', 'word 0', 'word $tres', 'end true']);
  });

  test('a line still ends where the voice sends no words (API 24 and 25)', () async {
    final calls = recordCalls();
    final words = <int>[];
    final ends = <bool>[];
    await DeviceVoice().say('Hello there.', 'en', onWord: words.add, onEnd: ends.add);
    final first = lastSpoken(calls);
    await DeviceVoice().say('Take care.', 'en', onEnd: ends.add);
    final second = lastSpoken(calls);
    expect(second, isNot(first));

    await signal('spoke', {'id': first});
    await signal('spoken', {'id': first, 'finished': true});
    // A word for a line said without onWord reaches nobody, and breaks nothing.
    await signal('spoke', {'id': second});
    await signal('word', {'id': second, 'start': 0});
    await signal('spoken', {'id': second, 'finished': false});
    expect(words, isEmpty);
    expect(ends, [true, false]);
  });

  test('queued lines each hear only their own words', () async {
    final calls = recordCalls();
    final heard = <String>[];
    const first = 'Bonjour.';
    const second = 'On respire ensemble.';
    await DeviceVoice().say(
      first,
      'fr',
      onWord: (start) => heard.add('1:$start'),
      onEnd: (_) => heard.add('1:end'),
    );
    final a = lastSpoken(calls);
    await DeviceVoice().say(
      second,
      'fr',
      onWord: (start) => heard.add('2:$start'),
      onEnd: (_) => heard.add('2:end'),
    );
    final b = lastSpoken(calls);
    final ensemble = second.indexOf('ensemble');

    await signal('spoke', {'id': a});
    await signal('word', {'id': a, 'start': 0});
    // An index valid only in the second text: for the first line it is out
    // of range, for the second it is a word.
    await signal('word', {'id': a, 'start': ensemble});
    await signal('spoken', {'id': a, 'finished': true});
    await signal('spoke', {'id': b});
    await signal('word', {'id': b, 'start': 0});
    await signal('word', {'id': b, 'start': ensemble});
    await signal('spoken', {'id': b, 'finished': true});
    expect(heard, ['1:0', '1:end', '2:0', '2:$ensemble', '2:end']);
  });

  group('the server ear on a browser that records at its own rate', () {
    test('the resampler brings 48 kHz to 16 kHz, the same in chunks as whole', () {
      Uint8List tone(int n, int rate) {
        final b = ByteData(n * 2);
        for (var i = 0; i < n; i++) {
          b.setInt16(
            i * 2,
            (math.sin(2 * math.pi * 440 * i / rate) * 10000).round(),
            Endian.little,
          );
        }
        return b.buffer.asUint8List();
      }

      final input = tone(4800, 48000);
      final whole = Resampler(48000, 16000).feed(input);
      expect(whole.lengthInBytes ~/ 2, closeTo(1600, 1));
      final r = Resampler(48000, 16000);
      final parts = [
        ...r.feed(Uint8List.sublistView(input, 0, 3002)),
        ...r.feed(Uint8List.sublistView(input, 3002)),
      ];
      expect(parts.length ~/ 2, closeTo(1600, 1));
      // Every third sample, as 48 to 16 kHz takes them.
      final w = ByteData.sublistView(whole);
      final i = ByteData.sublistView(input);
      for (var k = 0; k < 100; k++) {
        expect(w.getInt16(k * 2, Endian.little), i.getInt16(k * 6, Endian.little));
      }
      expect(Resampler(44100, 16000).feed(tone(4410, 44100)).lengthInBytes ~/ 2, closeTo(1600, 1));
    });

    test('a recorder that refuses 16 kHz is opened at 48 kHz', () async {
      final rec = _Recorder(refuse16k: true);
      final ear = ServerEar((pcm, rate, lang) async => 'hello', recorder: rec);
      final events = <EarEvent>[];
      await ear.open('en', events.add);
      expect(rec.rates, [16000, 48000]);
      expect(events.single, isA<EarReady>());
      await ear.cancel();
    });

    test('a recorder that opens at no rate fails as unavailable, with what it said', () async {
      final rec = _Recorder(refuseAll: true);
      final ear = ServerEar((pcm, rate, lang) async => '', recorder: rec);
      final events = <EarEvent>[];
      await ear.open('en', events.add);
      final failed = events.single as EarFailed;
      expect(failed.failure, 'unavailable');
      expect(failed.detail, contains('NotSupportedError'));
    });

    for (final (thrown, code) in [
      (const EarFailure('invite-only', 'not_a_member'), 'invite-only'),
      (Exception('offline'), 'transcribe'),
    ]) {
      test('a phrase the service refuses fails as $code, not as a dead mic', () async {
        final rec = _Recorder();
        final ear = ServerEar((pcm, rate, lang) async => throw thrown, recorder: rec);
        final events = <EarEvent>[];
        await ear.open('en', events.add);
        for (var t = 0; t < 30; t++) {
          rec.chunks.add(audio(20, 0.5));
        }
        await Future<void>.delayed(Duration.zero);
        await ear.stop();
        final failed = events.whereType<EarFailed>().single;
        expect(failed.failure, code);
        expect(failed.detail, isNotNull);
      });
    }
  });

  group('the player', () {
    /// [ms] of silence at [rate], as 16-bit mono PCM.
    Uint8List pcm(int ms, {int rate = 16000}) => Uint8List(rate * ms ~/ 1000 * 2);

    Map<String, Object?> args(MethodCall c) => Map<String, Object?>.from(c.arguments as Map);

    test('a line takes parts as PCM and a rate, never a URL, and ends once heard', () async {
      final calls = recordCalls();
      final events = <String>[];
      final line = DevicePlayer().open(
        onStart: () => events.add('start'),
        onEnd: (finished) => events.add('end $finished'),
      );
      await Future<void>.delayed(Duration.zero);
      final open = calls.singleWhere((c) => c.method == 'playerOpen');
      final id = args(open)['line']! as int;

      line.add(pcm(500), 16000);
      line.add(pcm(250, rate: 24000), 24000);
      // Half a sample is dropped; an empty part and a rate out of range are refused.
      line.add(Uint8List(3), 16000);
      line.add(Uint8List(0), 16000);
      line.add(pcm(100, rate: 96000), 96000);
      await Future<void>.delayed(Duration.zero);
      final adds = calls.where((c) => c.method == 'playerAdd').map(args).toList();
      expect(adds.map((a) => (a['line'], a['rate'], (a['pcm']! as Uint8List).length)), [
        (id, 16000, 16000),
        (id, 24000, 12000),
        (id, 16000, 2),
      ]);
      expect(adds.every((a) => a.keys.toSet().containsAll({'line', 'pcm', 'rate'})), isTrue);
      expect(line.queued, closeTo(.75, .001));
      expect((line.heard, line.sounding), (0, false));

      // The platform says how far the sound has reached the listener.
      await signal('playing', {'line': id, 'ms': 0});
      expect(events, isEmpty, reason: 'nothing heard yet');
      await signal('playing', {'line': id, 'ms': 120.0});
      expect(events, ['start']);
      expect(line.sounding, isTrue);
      expect(line.heard, inInclusiveRange(.12, .12 + .1));
      await signal('playing', {'line': id + 1, 'ms': 600}); // another line's
      expect(line.heard, lessThan(.3));
      // Never back, never past what was handed over.
      await signal('playing', {'line': id, 'ms': 80});
      expect(line.heard, greaterThanOrEqualTo(.12));
      await signal('playing', {'line': id, 'ms': 5000});
      expect(line.heard, closeTo(line.queued, 1e-9));

      line.complete();
      line.add(pcm(100), 16000); // after complete: ignored
      await Future<void>.delayed(Duration.zero);
      expect(calls.where((c) => c.method == 'playerComplete').map(args).single['line'], id);
      expect(calls.where((c) => c.method == 'playerAdd'), hasLength(3));
      expect(line.completed, isTrue);
      await signal('played', {'line': id, 'finished': true});
      await signal('played', {'line': id, 'finished': true});
      expect(events, ['start', 'end true']);
      expect((line.ended, line.heard), (true, line.queued));
    });

    test('a cancelled line ends at once; stop ends every line, unfinished', () async {
      final calls = recordCalls();
      final ends = <String>[];
      final a = DevicePlayer().open(onEnd: (f) => ends.add('a $f'));
      final b = DevicePlayer().open(onEnd: (f) => ends.add('b $f'));
      final c = DevicePlayer().open(onEnd: (f) => ends.add('c $f'));
      a.add(pcm(100), 16000);
      b.add(pcm(100), 16000);
      a.cancel();
      a.cancel();
      expect(ends, ['a false']);
      await Future<void>.delayed(Duration.zero);
      final ids = calls.where((x) => x.method == 'playerOpen').map((x) => args(x)['line']).toList();
      expect(calls.where((x) => x.method == 'playerCancel').map((x) => args(x)['line']), [ids[0]]);
      // The platform's own late word for it changes nothing.
      await signal('played', {'line': ids[0], 'finished': true});
      expect(ends, ['a false']);

      await DevicePlayer().stop();
      expect(calls.last.method, 'playerStop');
      expect(ends, ['a false', 'b false', 'c false']);
      expect((b.ended, c.ended, b.heard), (true, true, 0));
      await signal('playing', {'line': ids[1], 'ms': 50});
      expect(b.sounding, isFalse);
    });

    test('the device says whether it has a player; without the plugin, none', () async {
      expect((await DeviceSpeech.instance.caps('en')).player, isFalse);
      final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(
        channel,
        (call) async => {'onDevice': false, 'platform': false, 'voice': false, 'player': true},
      );
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      expect((await DeviceSpeech.instance.caps('fr')).player, isTrue);
      messenger.setMockMethodCallHandler(channel, null);
      // No plugin: a line is opened and never sounds; stop breaks nothing.
      final ends = <bool>[];
      final line = DevicePlayer().open(onEnd: ends.add);
      line.add(pcm(100), 16000);
      line.complete();
      await Future<void>.delayed(Duration.zero);
      expect((line.sounding, line.heard), (false, 0));
      await DevicePlayer().stop();
      expect(ends, [false]);
    });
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

/// A microphone: refuses some rates as a browser might, and hands out
/// whatever chunks the test adds.
class _Recorder implements AudioRecorder {
  _Recorder({this.refuse16k = false, this.refuseAll = false});
  final bool refuse16k;
  final bool refuseAll;
  final rates = <int>[];
  final chunks = StreamController<Uint8List>();

  @override
  Future<bool> hasPermission({bool request = true}) async => true;

  @override
  Future<Stream<Uint8List>> startStream(RecordConfig config) async {
    rates.add(config.sampleRate);
    if (refuseAll || (refuse16k && config.sampleRate == 16000)) {
      throw Exception('NotSupportedError: sample rate ${config.sampleRate}');
    }
    return chunks.stream;
  }

  @override
  Future<String?> stop() async => null;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
