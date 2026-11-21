// Mira's voice in a browser (ADR-0008, parity with the device):
//
// - caps: a voice when the browser has an on-device one (`localService`)
//   for the language, so her words never go to a third party's speech
//   service; a player wherever Web Audio exists. The browser's own
//   recognizer is not offered (it sends audio away); the product's speech
//   service listens instead.
// - the voice: `speechSynthesis`, with word starts from its `boundary`
//   events where the browser sends them.
// - the player: Web Audio. Lines play in the order they were opened, the
//   parts of a line one after another; "heard" is the audio clock, not
//   what was handed over.

import 'dart:async';
import 'dart:js_interop';
import 'dart:math' as math;
import 'dart:typed_data';

import '../dutiva_voice.dart';

// ── speechSynthesis ──────────────────────────────────────────────────

@JS('speechSynthesis')
external _Synth? get _synth;

extension type _Synth(JSObject _) implements JSObject {
  external JSArray<_SynthVoice> getVoices();
  external void speak(_Utterance utterance);
  external void cancel();
}

extension type _SynthVoice(JSObject _) implements JSObject {
  external String get lang;
  external bool get localService;
}

@JS('SpeechSynthesisUtterance')
extension type _Utterance._(JSObject _) implements JSObject {
  external factory _Utterance(String text);
  external set lang(String value);
  external set voice(_SynthVoice? value);
  external set onstart(JSFunction? f);
  external set onend(JSFunction? f);
  external set onerror(JSFunction? f);
  external set onboundary(JSFunction? f);
}

extension type _Boundary(JSObject _) implements JSObject {
  external String get name;
  external int get charIndex;
}

String _base(String lang) => lang.split(RegExp('[-_]')).first.toLowerCase();

/// The browser's voices, once it has listed them: some browsers list none
/// until a moment after the page opens.
Future<List<_SynthVoice>> _voices() async {
  final synth = _synth;
  if (synth == null) return const [];
  for (var i = 0; i < 15; i++) {
    final list = synth.getVoices().toDart;
    if (list.isNotEmpty) return list;
    await Future<void>.delayed(const Duration(milliseconds: 100));
  }
  return const [];
}

/// An on-device voice for [lang], a Canadian one first.
Future<_SynthVoice?> _voiceFor(String lang) async {
  final base = _base(lang);
  final local = (await _voices()).where((v) => v.localService && _base(v.lang) == base).toList();
  if (local.isEmpty) return null;
  return local.firstWhere((v) => v.lang.toUpperCase().endsWith('CA'), orElse: () => local.first);
}

class _BrowserVoice implements Voice {
  @override
  Future<void> say(
    String text,
    String lang, {
    void Function()? onStart,
    void Function(int start)? onWord,
    required void Function(bool finished) onEnd,
  }) async {
    final synth = _synth;
    final voice = await _voiceFor(lang);
    if (synth == null || voice == null) {
      onEnd(false);
      return;
    }
    var ended = false;
    void end(bool finished) {
      if (ended) return;
      ended = true;
      onEnd(finished);
    }

    final u = _Utterance(text)
      ..lang = voice.lang
      ..voice = voice
      ..onstart = ((JSObject _) => onStart?.call()).toJS
      ..onend = ((JSObject _) => end(true)).toJS
      ..onerror = ((JSObject _) => end(false)).toJS;
    if (onWord != null) {
      u.onboundary = ((_Boundary e) {
        if (!ended && e.name == 'word' && e.charIndex >= 0 && e.charIndex < text.length) {
          onWord(e.charIndex);
        }
      }).toJS;
    }
    synth.speak(u);
  }

  @override
  Future<void> stop() async => _synth?.cancel();
}

// ── Web Audio ────────────────────────────────────────────────────────

@JS('AudioContext')
external JSFunction? get _audioContextClass;

@JS('AudioContext')
extension type _Ctx._(JSObject _) implements JSObject {
  external factory _Ctx();
  external double get currentTime;
  external String get state;
  external JSPromise<JSAny?> resume();
  external _Buffer createBuffer(int channels, int length, num sampleRate);
  external _Source createBufferSource();
  external JSObject get destination;
}

extension type _Buffer(JSObject _) implements JSObject {
  external void copyToChannel(JSFloat32Array source, int channel);
}

extension type _Source(JSObject _) implements JSObject {
  external set buffer(_Buffer value);
  external void connect(JSObject destination);
  external void start(num when);
  external void stop();
}

/// How far ahead of the audio clock a part starts when nothing is queued,
/// so its first samples are never clipped.
const _lead = 0.05;

class _BrowserPlayer implements Player {
  _Ctx? _ctx;

  /// Lines not yet ended, in the order they were opened; the first one is
  /// the one sounding.
  final _lines = <_BrowserLine>[];

  /// Where on the audio clock the next part may start.
  double _tail = 0;

  _Ctx get ctx {
    final c = _ctx ??= _Ctx();
    // Opened from a tap (a call starts with one): browsers keep audio
    // suspended until then.
    if (c.state == 'suspended') unawaited(c.resume().toDart.catchError((Object _) => null));
    return c;
  }

  @override
  PlayerLine open({void Function()? onStart, required void Function(bool finished) onEnd}) {
    final line = _BrowserLine(this, onStart, onEnd);
    _lines.add(line);
    ctx; // wake the context while the tap is still fresh
    if (_lines.length == 1) line._becomeHead();
    return line;
  }

  @override
  Future<void> stop() async {
    final lines = List.of(_lines);
    _lines.clear();
    for (final l in lines) {
      l._stopSources();
      l._end(false);
    }
    if (_ctx case final c?) _tail = c.currentTime;
  }

  void _ended(_BrowserLine line) {
    final wasHead = _lines.isNotEmpty && identical(_lines.first, line);
    _lines.remove(line);
    if (wasHead && _lines.isNotEmpty) _lines.first._becomeHead();
  }

  /// Schedules one part on the clock; returns when it starts.
  ({double start, _Source source}) _schedule(Float32List samples, int rate) {
    final c = ctx;
    final buffer = c.createBuffer(1, samples.length, rate)..copyToChannel(samples.toJS, 0);
    final source = c.createBufferSource()
      ..buffer = buffer
      ..connect(c.destination);
    final start = math.max(_tail, c.currentTime + _lead);
    source.start(start);
    _tail = start + samples.length / rate;
    return (start: start, source: source);
  }
}

class _BrowserLine implements PlayerLine {
  _BrowserLine(this._player, this._onStart, this._onEnd);
  final _BrowserPlayer _player;
  final void Function()? _onStart;
  final void Function(bool) _onEnd;

  final _waiting = <(Float32List, int)>[];
  final _scheduled = <({double start, double length, _Source source})>[];
  bool _head = false;
  double _queued = 0;
  bool _sounding = false;
  bool _completed = false;
  bool _ended = false;
  Timer? _startTimer;
  Timer? _endTimer;

  @override
  double get queued => _queued;
  @override
  bool get sounding => _sounding;
  @override
  bool get completed => _completed;
  @override
  bool get ended => _ended;

  @override
  double get heard {
    if (_scheduled.isEmpty || _player._ctx == null) return 0;
    final now = _player._ctx!.currentTime;
    var heard = 0.0;
    for (final p in _scheduled) {
      heard += (now - p.start).clamp(0, p.length);
    }
    return math.min(heard, _queued);
  }

  @override
  void add(Uint8List pcm, int sampleRate) {
    if (_ended || _completed || pcm.length < 2 || sampleRate < 8000 || sampleRate > 48000) {
      return;
    }
    final count = pcm.length ~/ 2;
    final data = ByteData.sublistView(pcm);
    final samples = Float32List(count);
    for (var i = 0; i < count; i++) {
      samples[i] = data.getInt16(i * 2, Endian.little) / 32768;
    }
    _queued += count / sampleRate;
    if (_head) {
      _play(samples, sampleRate);
    } else {
      _waiting.add((samples, sampleRate));
    }
  }

  void _play(Float32List samples, int rate) {
    final s = _player._schedule(samples, rate);
    _scheduled.add((start: s.start, length: samples.length / rate, source: s.source));
    if (_scheduled.length == 1) {
      final wait = s.start - _player._ctx!.currentTime;
      _startTimer = Timer(Duration(microseconds: (math.max(wait, 0) * 1e6).round()), () {
        if (_ended || _sounding) return;
        _sounding = true;
        _onStart?.call();
      });
    }
    if (_completed) _armEnd();
  }

  void _becomeHead() {
    if (_ended) return;
    _head = true;
    for (final (samples, rate) in _waiting) {
      _play(samples, rate);
    }
    _waiting.clear();
    if (_completed) _armEnd();
  }

  /// Ends the line, finished, once its last part has been heard.
  void _armEnd() {
    if (!_head || _ended) return;
    _endTimer?.cancel();
    if (_scheduled.isEmpty) {
      _finish(true);
      return;
    }
    final last = _scheduled.last;
    final wait = last.start + last.length - _player._ctx!.currentTime;
    _endTimer = Timer(Duration(microseconds: (math.max(wait, 0) * 1e6).round()), () {
      if (!_sounding && !_ended) {
        _sounding = true;
        _onStart?.call();
      }
      _finish(true);
    });
  }

  @override
  void complete() {
    if (_ended || _completed) return;
    _completed = true;
    _armEnd();
  }

  @override
  void cancel() {
    if (_ended) return;
    _stopSources();
    if (_head) _player._tail = _player._ctx?.currentTime ?? 0;
    _finish(false);
  }

  void _stopSources() {
    for (final p in _scheduled) {
      try {
        p.source.stop();
      } on Object {
        // Already over.
      }
    }
  }

  void _finish(bool finished) {
    if (_ended) return;
    _end(finished);
    _player._ended(this);
  }

  void _end(bool finished) {
    if (_ended) return;
    _ended = true;
    _startTimer?.cancel();
    _endTimer?.cancel();
    _waiting.clear();
    _onEnd(finished);
  }
}

// ── what the rest of the package asks for ────────────────────────────

/// What this browser can do for [lang].
Future<DeviceCaps>? browserCaps(String lang) async =>
    DeviceCaps(voice: await _voiceFor(lang) != null, player: _audioContextClass != null);

final _voice = _BrowserVoice();
final _player = _BrowserPlayer();

/// The browser's own voice.
Voice? get browserVoice => _voice;

/// The browser's player (one for the page, so lines keep their order).
Player? get browserPlayer => _player;
