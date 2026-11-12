/// Mira's ear and voice, as the device and the product's own speech
/// service provide them (ADR-0003). The rules are the core's: which route
/// to use (`voice_listen_route`, `voice_speak_route`), what she says
/// aloud (`voice_spoken_text`), and the call itself (`VoiceCall`). This
/// package only listens and speaks.
///
/// - [Ear]: one phrase at a time, opened by the member. [DeviceEar] is the
///   platform's recognizer (on the device, or the platform's own only when
///   the app has the member's consent); [ServerEar] records 16-bit PCM and
///   lets a [Vad] find the end of the phrase, then has it transcribed by
///   the product's own service. [FallbackEar] moves from the first to the
///   second when the first cannot listen.
/// - [Voice]: says one text after another, and says whether each finished.
///   [DeviceVoice] uses a voice installed on the device, never one that
///   needs the network.
///
/// Nothing here writes audio anywhere: a phrase lives in memory until it
/// is recognized or relayed.
library;

import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:record/record.dart';

/// What an ear reports.
sealed class EarEvent {
  const EarEvent();
}

/// Words heard: a phrase still forming, or a finished one.
class Heard extends EarEvent {
  const Heard(this.text, {required this.isFinal});
  final String text;
  final bool isFinal;
}

/// The phrase is over (the member paused, or the ear was stopped).
class EarEnded extends EarEvent {
  const EarEnded();
}

/// The ear could not listen: `denied`, `no-speech` or `unavailable`.
class EarFailed extends EarEvent {
  const EarFailed(this.failure);
  final String failure;
}

/// One phrase at a time.
abstract class Ear {
  /// Opens for one phrase in [lang] (`en` or `fr`); what happens goes to
  /// [on], ending with [EarEnded] or [EarFailed].
  Future<void> open(String lang, void Function(EarEvent) on);

  /// Ends the phrase now and delivers what was heard.
  Future<void> stop();

  /// Ends the phrase and drops it.
  Future<void> cancel();
}

/// Says one text after another.
abstract class Voice {
  /// Says [text] in [lang] after anything queued; [onStart] when it is
  /// heard, [onEnd] when it finished (true) or was cut short (false).
  Future<void> say(
    String text,
    String lang, {
    void Function()? onStart,
    required void Function(bool finished) onEnd,
  });

  /// Stops speaking; everything queued ends unfinished.
  Future<void> stop();
}

/// What the device can do for a language.
class DeviceCaps {
  const DeviceCaps({this.onDeviceEar = false, this.platformEar = false, this.voice = false});

  /// It recognizes speech on the device.
  final bool onDeviceEar;

  /// Its platform recognizer exists (it may send audio away).
  final bool platformEar;

  /// It has a voice for the language that needs no network.
  final bool voice;
}

/// The platform side (Android): one channel for the ear and the voice.
class DeviceSpeech {
  DeviceSpeech._() {
    _channel.setMethodCallHandler(_signal);
  }

  /// The app's device speech.
  static final instance = DeviceSpeech._();

  static const _channel = MethodChannel('ca.dutiva/voice');

  int _next = 0;
  final _ears = <int, void Function(EarEvent)>{};
  final _starts = <int, void Function()>{};
  final _ends = <int, void Function(bool)>{};

  /// What this device can do for [lang]; nothing where the platform has
  /// no speech (Linux, tests).
  Future<DeviceCaps> caps(String lang) async {
    try {
      final m = await _channel.invokeMapMethod<String, bool>('caps', {'lang': lang}) ?? {};
      return DeviceCaps(
        onDeviceEar: m['onDevice'] ?? false,
        platformEar: m['platform'] ?? false,
        voice: m['voice'] ?? false,
      );
    } on MissingPluginException {
      return const DeviceCaps();
    } on PlatformException {
      return const DeviceCaps();
    }
  }

  /// Asks for the microphone (the system asks the member once).
  Future<bool> askMic() async {
    try {
      return await _channel.invokeMethod<bool>('askMic') ?? false;
    } on MissingPluginException {
      return false;
    }
  }

  int _listen(String lang, {required bool onDevice, required void Function(EarEvent) on}) {
    final id = ++_next;
    _ears
      ..clear()
      ..[id] = on;
    unawaited(_channel.invokeMethod('listen', {'session': id, 'lang': lang, 'onDevice': onDevice}));
    return id;
  }

  Future<void> _stopListening() => _channel.invokeMethod('stopListening');

  Future<void> _cancelListening() {
    _ears.clear();
    return _channel.invokeMethod('cancelListening');
  }

  void _speak(String text, String lang, void Function()? onStart, void Function(bool) onEnd) {
    final id = ++_next;
    if (onStart != null) _starts[id] = onStart;
    _ends[id] = onEnd;
    unawaited(_channel.invokeMethod('speak', {'id': id, 'text': text, 'lang': lang}));
  }

  Future<void> _stopSpeaking() => _channel.invokeMethod('stopSpeaking');

  Future<void> _signal(MethodCall call) async {
    final a = Map<String, Object?>.from(call.arguments as Map);
    switch (call.method) {
      case 'heard':
        _ears[a['session']]?.call(Heard(a['text']! as String, isFinal: a['final']! as bool));
      case 'ended':
        _ears.remove(a['session'])?.call(const EarEnded());
      case 'failed':
        _ears.remove(a['session'])?.call(EarFailed(a['failure']! as String));
      case 'spoke':
        _starts.remove(a['id'])?.call();
      case 'spoken':
        _starts.remove(a['id']);
        _ends.remove(a['id'])?.call(a['finished']! as bool);
    }
  }
}

/// The platform's recognizer: on the device ([onDevice]), or the
/// platform's own, which may send audio away (only with consent; the app
/// decides through the core's route).
class DeviceEar implements Ear {
  DeviceEar({required this.onDevice});
  final bool onDevice;

  @override
  Future<void> open(String lang, void Function(EarEvent) on) async {
    if (!await DeviceSpeech.instance.askMic()) {
      on(const EarFailed('denied'));
      return;
    }
    DeviceSpeech.instance._listen(lang, onDevice: onDevice, on: on);
  }

  @override
  Future<void> stop() => DeviceSpeech.instance._stopListening();

  @override
  Future<void> cancel() => DeviceSpeech.instance._cancelListening();
}

/// A voice on the device.
class DeviceVoice implements Voice {
  @override
  Future<void> say(
    String text,
    String lang, {
    void Function()? onStart,
    required void Function(bool finished) onEnd,
  }) async => DeviceSpeech.instance._speak(text, lang, onStart, onEnd);

  @override
  Future<void> stop() => DeviceSpeech.instance._stopSpeaking();
}

/// Moves to [then] when [first] cannot listen before hearing anything (a
/// language not on the device, a recognizer that will not start).
class FallbackEar implements Ear {
  FallbackEar(this.first, this.then);
  final Ear first;
  final Ear then;
  Ear? _live;

  @override
  Future<void> open(String lang, void Function(EarEvent) on) {
    var heard = false;
    _live = first;
    return first.open(lang, (e) {
      if (e is Heard) heard = true;
      if (e is EarFailed && e.failure == 'unavailable' && !heard) {
        _live = then;
        unawaited(then.open(lang, on));
        return;
      }
      on(e);
    });
  }

  @override
  Future<void> stop() async => _live?.stop();

  @override
  Future<void> cancel() async => _live?.cancel();
}

/// Turns one phrase of 16-bit mono PCM into text (the core's `transcribe`).
typedef Transcribe = Future<String> Function(Uint8List pcm, int sampleRate, String lang);

/// The product's own speech service: the microphone through `record`, a
/// [Vad] for the end of the phrase, then [transcribe].
class ServerEar implements Ear {
  ServerEar(this.transcribe, {this.recorder, this.noSpeechAfter = const Duration(seconds: 15)});

  final Transcribe transcribe;

  /// The microphone; one of its own when none is given.
  final AudioRecorder? recorder;

  /// With nothing said for this long, the ear gives up (`no-speech`).
  final Duration noSpeechAfter;

  static const sampleRate = 16000;

  AudioRecorder? _recorder;
  StreamSubscription<Uint8List>? _sub;
  Vad? _vad;
  Timer? _quiet;
  void Function(EarEvent)? _on;
  String _lang = 'en';

  @override
  Future<void> open(String lang, void Function(EarEvent) on) async {
    await cancel();
    _on = on;
    _lang = lang;
    final rec = _recorder ??= recorder ?? AudioRecorder();
    try {
      if (!await rec.hasPermission()) {
        _finish(const EarFailed('denied'));
        return;
      }
      final stream = await rec.startStream(
        const RecordConfig(
          encoder: AudioEncoder.pcm16bits,
          sampleRate: sampleRate,
          numChannels: 1,
          echoCancel: true,
          noiseSuppress: true,
          autoGain: true,
        ),
      );
      final vad = _vad = Vad(sampleRate: sampleRate);
      _quiet = Timer(noSpeechAfter, () {
        if (!vad.speaking) unawaited(_close(const EarFailed('no-speech')));
      });
      _sub = stream.listen((chunk) {
        for (final s in vad.feed(chunk)) {
          if (s is VadSpeech) _quiet?.cancel();
          if (s is VadUtterance) unawaited(_deliver(s.pcm));
        }
      });
    } on Object {
      _finish(const EarFailed('unavailable'));
    }
  }

  @override
  Future<void> stop() async {
    final pcm = _vad?.flush();
    if (pcm == null) {
      await _close(const EarEnded());
    } else {
      await _deliver(pcm);
    }
  }

  @override
  Future<void> cancel() async {
    _on = null;
    await _halt();
  }

  Future<void> _deliver(Uint8List pcm) async {
    final on = _on;
    _on = null;
    await _halt();
    if (on == null) return;
    try {
      final text = (await transcribe(pcm, sampleRate, _lang)).trim();
      if (text.isNotEmpty) on(Heard(text, isFinal: true));
      on(const EarEnded());
    } on Object {
      on(const EarFailed('unavailable'));
    }
  }

  Future<void> _close(EarEvent last) async {
    await _halt();
    _finish(last);
  }

  void _finish(EarEvent last) {
    final on = _on;
    _on = null;
    on?.call(last);
  }

  Future<void> _halt() async {
    _quiet?.cancel();
    _quiet = null;
    await _sub?.cancel();
    _sub = null;
    _vad = null;
    try {
      await _recorder?.stop();
    } on Object {
      // Already stopped.
    }
  }
}

/// What the voice detector found.
sealed class VadSignal {
  const VadSignal();
}

/// Speech began.
class VadSpeech extends VadSignal {
  const VadSpeech();
}

/// A phrase ended: its audio, with a moment before it.
class VadUtterance extends VadSignal {
  const VadUtterance(this.pcm);
  final Uint8List pcm;
}

/// Finds a phrase in 16-bit mono PCM, as the web's `startVadRecorder`:
/// speech starts at [onsetRatio] times a noise floor learned while nobody
/// talks; it ends after [endSilence] below it; anything shorter than
/// [minSpeech] is a click, not speech. A phrase never runs past [maxLength].
class Vad {
  Vad({
    this.sampleRate = 16000,
    this.onsetRatio = 3,
    this.endSilence = const Duration(milliseconds: 900),
    this.minSpeech = const Duration(milliseconds: 250),
    this.preRoll = const Duration(milliseconds: 300),
    this.maxLength = const Duration(seconds: 60),
  });

  final int sampleRate;
  final double onsetRatio;
  final Duration endSilence;
  final Duration minSpeech;
  final Duration preRoll;
  final Duration maxLength;

  /// The quietest a room is taken to be (full scale is 1).
  static const minFloor = 0.004;

  double _floor = minFloor;
  bool _speaking = false;
  int _voiced = 0;
  int _silent = 0;
  final _before = BytesBuilder(copy: false);
  final _phrase = BytesBuilder();

  /// Speech is under way.
  bool get speaking => _speaking;

  int _samples(Duration d) => sampleRate * d.inMilliseconds ~/ 1000;

  /// Takes the next piece of audio; what it found.
  List<VadSignal> feed(Uint8List chunk) {
    final out = <VadSignal>[];
    final n = chunk.length ~/ 2;
    if (n == 0) return out;
    final data = ByteData.sublistView(chunk);
    var sum = 0.0;
    for (var i = 0; i < n; i++) {
      final v = data.getInt16(i * 2, Endian.little) / 32768;
      sum += v * v;
    }
    final rms = math.sqrt(sum / n);
    final loud = rms >= _floor * onsetRatio;
    if (!_speaking) {
      if (loud) {
        _speaking = true;
        _voiced = n;
        _silent = 0;
        _phrase
          ..clear()
          ..add(_before.takeBytes())
          ..add(chunk);
        out.add(const VadSpeech());
      } else {
        // Learn the room only while nobody talks.
        _floor = math.max(minFloor, _floor * 0.95 + rms * 0.05);
        _before.add(chunk);
        final keep = _samples(preRoll) * 2;
        if (_before.length > keep) {
          final all = _before.takeBytes();
          _before.add(Uint8List.sublistView(all, all.length - keep));
        }
      }
      return out;
    }
    _phrase.add(chunk);
    if (loud) {
      _voiced += n;
      _silent = 0;
    } else {
      _silent += n;
    }
    final ended = _silent >= _samples(endSilence);
    final tooLong = _phrase.length >= _samples(maxLength) * 2;
    if (ended || tooLong) {
      _speaking = false;
      final pcm = _phrase.takeBytes();
      if (_voiced >= _samples(minSpeech)) out.add(VadUtterance(pcm));
    }
    return out;
  }

  /// What was caught so far, when the member ends the phrase themself;
  /// null when nothing was said.
  Uint8List? flush() {
    if (!_speaking || _voiced < _samples(minSpeech)) return null;
    _speaking = false;
    return _phrase.takeBytes();
  }
}
