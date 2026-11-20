// June on the device — the founder's listening board (debug builds only,
// reached from the settings sheet under kDebugMode). Speaks a fixed set
// of test sentences through the local engine and changes the ending
// numbers (frames after end-of-speech, sound level, fade, pad) without
// rebuilding. Nothing spoken is written down or logged.

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import 'june_voice.dart';
import 'voice.dart';

/// The listening set: the crisis-style line, a clock line (respelled),
/// a long sentence, a question, and one that ends on 's'.
const _sentences = [
  'Call or text 9-8-8.',
  'The time is 7:30.',
  'A short walk after lunch can help you feel more settled through '
      'the afternoon and sleep a little better tonight.',
  'How did you sleep last night?',
  'She practices mindfulness.',
];

class JuneDebugScreen extends StatefulWidget {
  const JuneDebugScreen({super.key});

  @override
  State<JuneDebugScreen> createState() => _JuneDebugScreenState();
}

class _JuneDebugScreenState extends State<JuneDebugScreen> {
  LoadedLocal? _loaded;
  String _status = 'loading…';
  int _index = 0;
  int? _busy;

  final _frames = TextEditingController(text: '6');
  final _level = TextEditingController(text: '4');
  final _fade = TextEditingController(text: '24');
  final _pad = TextEditingController(text: '200');

  @override
  void initState() {
    super.initState();
    speechDevice.june().then((j) {
      if (!mounted) return;
      setState(() {
        _loaded = j;
        _status = j == null
            ? 'June is not installed on this device.'
            : 'june-pocket@1 loaded — '
                  'freeMem ${j.$2.freeMemMb} MB, abi64 ${j.$2.abi64}, '
                  'powerSaver ${j.$2.powerSaver}, thermal ${j.$2.thermal}, '
                  'warmup speed ${j.$2.warmupSpeed.toStringAsFixed(2)}';
      });
    });
  }

  @override
  void dispose() {
    _frames.dispose();
    _level.dispose();
    _fade.dispose();
    _pad.dispose();
    super.dispose();
  }

  void _applyTune() {
    final local = _loaded;
    if (local == null) return;
    local.$1.tune(
      framesAfterEos: int.tryParse(_frames.text) ?? 6,
      soundLevel: int.tryParse(_level.text) ?? 4,
      fadeMs: double.tryParse(_fade.text) ?? 24,
      padMs: double.tryParse(_pad.text) ?? 200,
    );
    setState(
      () => _status =
          'tuned: frames=${_frames.text} level=${_level.text} fade=${_fade.text} pad=${_pad.text}',
    );
  }

  Future<void> _speak(int i) async {
    final local = _loaded;
    if (local == null || _busy != null) return;
    setState(() {
      _busy = i;
      _status = 'generating…';
    });
    final started = DateTime.now();
    try {
      final part = await local.$1.speak(
        sentence: _sentences[i],
        lang: 'en',
        index: _index++,
        safety: false,
      );
      final genMs = DateTime.now().difference(started).inMilliseconds;
      final seconds = part.pcm.length / 2 / part.sampleRate;
      final line = speechDevice.player().open(
        onStart: () {
          final firstSound = DateTime.now().difference(started).inMilliseconds;
          debugPrint('june first-sound $i: ${firstSound}ms after speak');
          if (mounted) {
            setState(
              () => _status =
                  'first sound ${(firstSound / 1000).toStringAsFixed(1)} s after speak — playing',
            );
          }
        },
        onEnd: (_) {},
      );
      line.add(part.pcm, part.sampleRate);
      line.complete();
      if (mounted) {
        setState(
          () => _status =
              '${seconds.toStringAsFixed(2)} s of audio in '
              '${(genMs / 1000).toStringAsFixed(1)} s '
              '(×${(seconds * 1000 / genMs).toStringAsFixed(2)}) — playing',
        );
      }
    } on Object catch (e) {
      if (mounted) setState(() => _status = 'refused/failed: ${e.runtimeType}');
    } finally {
      if (mounted) setState(() => _busy = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    assert(kDebugMode);
    final t = Theme.of(context).textTheme;
    return Scaffold(
      appBar: AppBar(title: const Text('June voice (debug)')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text(_status, style: t.bodySmall),
          const SizedBox(height: 16),
          Wrap(
            spacing: 12,
            runSpacing: 8,
            children: [
              for (final (label, c) in [
                ('frames after EOS', _frames),
                ('sound level', _level),
                ('fade ms', _fade),
                ('pad ms', _pad),
              ])
                SizedBox(
                  width: 150,
                  child: TextField(
                    controller: c,
                    keyboardType: TextInputType.number,
                    decoration: InputDecoration(labelText: label, isDense: true),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 8),
          FilledButton.tonal(
            onPressed: _loaded == null ? null : _applyTune,
            child: const Text('Apply ending'),
          ),
          const Divider(height: 32),
          for (var i = 0; i < _sentences.length; i++)
            ListTile(
              dense: true,
              title: Text(_sentences[i]),
              trailing: _busy == i
                  ? const SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : IconButton(
                      icon: const Icon(Icons.play_arrow),
                      onPressed: _loaded == null ? null : () => _speak(i),
                    ),
            ),
        ],
      ),
    );
  }
}
