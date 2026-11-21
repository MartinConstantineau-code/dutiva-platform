import 'dart:async';
import 'dart:typed_data';

import 'package:dutiva_voice/dutiva_voice.dart';
import 'package:flutter_test/flutter_test.dart';

/// A model on the device, in miniature: kept or not, loading on demand.
class FakeModel implements LocalModel {
  FakeModel({this.isKept = false, this.saveData = false});

  bool isKept;
  @override
  bool saveData;

  /// Set: the next load waits for it.
  Completer<void>? gate;
  bool fails = false;
  int loads = 0;
  final heard = <String>[];

  @override
  Future<bool> kept(String lang) async => isKept;

  @override
  Future<void> load(String lang) async {
    loads++;
    await gate?.future;
    isKept = true;
  }

  @override
  Future<String> transcribe(Uint8List pcm, int sampleRate, String lang) async {
    await load(lang);
    if (fails) throw StateError('model');
    heard.add(lang);
    return 'on the device';
  }
}

final pcm = Uint8List(3200);

void main() {
  group('LocalFirst', () {
    test('a model kept on the device hears the phrase; the service is not asked', () async {
      final model = FakeModel(isKept: true);
      var asked = 0;
      final hear = LocalFirst(
        model,
        fallback: (_, _, _) async {
          asked++;
          return 'service';
        },
      );
      expect(await hear(pcm, 16000, 'fr'), 'on the device');
      expect(asked, 0);
      expect(model.heard, ['fr']);
    });

    test('the first time, the service hears the phrase while the model downloads', () async {
      final model = FakeModel()..gate = Completer<void>();
      final hear = LocalFirst(model, fallback: (_, _, _) async => 'service');
      expect(await hear(pcm, 16000, 'en'), 'service');
      expect(model.loads, 1, reason: 'the download starts');
      model.gate!.complete();
      await pumpEventQueue();
      expect(await hear(pcm, 16000, 'en'), 'on the device');
    });

    test('a service that fails (down, or invite-only) waits for the model instead', () async {
      final model = FakeModel();
      final hear = LocalFirst(model, fallback: (_, _, _) async => throw StateError('down'));
      expect(await hear(pcm, 16000, 'en'), 'on the device');
    });

    test('a model that fails falls back to the service', () async {
      final model = FakeModel(isKept: true)..fails = true;
      final hear = LocalFirst(model, fallback: (_, _, _) async => 'service');
      expect(await hear(pcm, 16000, 'en'), 'service');
    });

    test('with no service, the phrase waits for the model', () async {
      final model = FakeModel();
      expect(await LocalFirst(model)(pcm, 16000, 'en'), 'on the device');
    });

    test('saving data: no download while the service can hear', () async {
      final model = FakeModel(saveData: true);
      final hear = LocalFirst(model, fallback: (_, _, _) async => 'service');
      expect(await hear(pcm, 16000, 'en'), 'service');
      await hear.warm('en');
      expect(model.loads, 0);
    });

    test('warm loads a kept model, or downloads one when nothing else listens', () async {
      final kept = FakeModel(isKept: true, saveData: true);
      await LocalFirst(kept, fallback: (_, _, _) async => '').warm('en');
      expect(kept.loads, 1);

      final alone = FakeModel(saveData: true);
      await LocalFirst(alone).warm('fr');
      expect(alone.loads, 1);

      final fresh = FakeModel();
      await LocalFirst(fresh, fallback: (_, _, _) async => '').warm('fr');
      expect(fresh.loads, 1, reason: 'not metered: the download starts as the mic opens');
    });

    test('modelEar is null off the web: the device keeps its own recognizer', () {
      expect(modelEar(fallback: (_, _, _) async => ''), isNull);
      expect(modelEarDownload.value, isNull);
    });
  });

  test('Mira speaks only in a voice that can be a woman’s', () {
    for (final woman in [
      'Microsoft Zira Desktop - English (United States)',
      'Microsoft Linda - English (Canada)',
      'Samantha',
      'Amélie',
      'Google UK English Female',
    ]) {
      expect(herVoice(woman), 2, reason: woman);
    }
    for (final man in [
      'Microsoft David Desktop - English (United States)',
      'Microsoft Richard - English (Canada)',
      'Thomas',
      'Google UK English Male',
      'Microsoft Claude - French (Canada)',
    ]) {
      expect(herVoice(man), 0, reason: man);
    }
    for (final unsaid in ['English (United States)', 'français (Canada)', 'en-us-x-sfg-local']) {
      expect(herVoice(unsaid), 1, reason: unsaid);
    }
  });
}
