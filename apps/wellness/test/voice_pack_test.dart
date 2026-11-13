// The recorded pack's loader (ADR-0004): its index, over a tiny fixture
// (test/fixtures/voice: one line of a tone, not a recording), and the
// index the app ships (assets/voice/index.json). Whether a line plays,
// and the WAV itself, are the core's (its own tests read WAV and parts).

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dutiva_wellness/voice_pack.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fake_speech.dart' show lineKey;

/// The app's assets, served from [dir] on disk (`assets/voice/x` is
/// `dir/x`).
class _DiskBundle extends CachingAssetBundle {
  _DiskBundle(this.dir);
  final String dir;
  final asked = <String>[];

  @override
  Future<ByteData> load(String key) async {
    asked.add(key);
    const base = 'assets/voice/';
    if (!key.startsWith(base)) throw StateError('No asset $key');
    final file = File('$dir/${key.substring(base.length)}');
    if (!file.existsSync()) throw StateError('No asset $key');
    return ByteData.sublistView(file.readAsBytesSync());
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('the pack names its voice and its lines, and fetches a line’s WAV', () async {
    final bundle = _DiskBundle('test/fixtures/voice');
    final pack = await VoicePack.load(bundle);
    expect(pack.voice, 'june@1');
    expect(pack.recipe, isNull, reason: 'no recipe is approved yet');
    // A line without a track is no line.
    expect(pack.lines.map((l) => l.key), ['Hello there.']);
    expect(pack.voiceFor('en'), 'june@1');
    expect(pack.voiceFor('fr'), isEmpty, reason: 'no French lines: no pack in French');
    expect(pack.keys('en'), ['Hello there.']);
    expect(pack.safetyKeys('en'), isEmpty);

    // The track is the line's own, as JSON, version 1.
    final line = pack.line('en', '  Hello   there. ', key: lineKey)!;
    final track = jsonDecode(line.track) as Map<String, Object?>;
    expect((track['v'], track['text'], track['voice']), (1, 'Hello there.', 'june@1'));
    expect(pack.line('fr', 'Hello there.', key: lineKey), isNull);
    expect(pack.line('en', 'Hello', key: lineKey), isNull);

    // Its audio, a WAV of 16-bit mono PCM, fetched only when asked.
    expect(bundle.asked, ['assets/voice/index.json']);
    final wav = await pack.audio(line);
    expect(bundle.asked.last, 'assets/voice/en/hello.wav');
    expect(ascii.decode(wav.sublist(0, 4)), 'RIFF');
    final fmt = ByteData.sublistView(wav);
    expect((fmt.getUint16(22, Endian.little), fmt.getUint16(34, Endian.little)), (1, 16));
  });

  test('no index, an index that cannot be read, or another version: no pack', () async {
    final none = await VoicePack.load(_DiskBundle('test/fixtures/none'));
    expect((none.voice, none.lines.length), ('', 0));
    for (final bad in ['', '[]', '{"lines": 3}', '{"v": 2, "voice": "june@2", "lines": []}']) {
      final p = VoicePack.parse(bad);
      expect((p.voice, p.lines.length, p.voiceFor('en')), ('', 0, ''), reason: bad);
    }
    // A safety reply is marked so; an audio with no loader fails, never plays.
    final p = VoicePack.parse(
      jsonEncode({
        'voice': 'june@1',
        'recipe': {'id': 'june@1'},
        'lines': [
          {
            'key': 'Call or text 9-8-8.',
            'lang': 'fr',
            'safety': true,
            'track': {'v': 1, 'text': 'Call or text 9-8-8.', 'dur': 900},
            'audio': 'fr/988.wav',
          },
        ],
      }),
    );
    expect(p.safetyKeys('fr'), ['Call or text 9-8-8.']);
    expect(jsonDecode(p.recipe!), {'id': 'june@1'});
    expect(p.audio(p.lines.single), throwsStateError);
  });

  test('the app ships the pack’s place and index, in june@1, with no line recorded yet', () {
    final index = File('assets/voice/index.json').readAsStringSync();
    final pack = VoicePack.parse(index);
    expect(pack.voice, 'june@1');
    expect(pack.lines, isEmpty);
    expect((pack.voiceFor('en'), pack.voiceFor('fr')), ('', ''));
    final pubspec = File('pubspec.yaml').readAsStringSync();
    expect(pubspec, contains('- assets/voice/'));
    // The pack is the app's, not the figure's package.
    expect(Directory('../../packages/dutiva_mira/assets').existsSync(), isFalse);
  });
}
