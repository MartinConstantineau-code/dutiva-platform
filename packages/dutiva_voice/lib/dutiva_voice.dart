/// Mira's ear, voice and player, as the device and the product's own
/// speech service provide them (ADR-0003, ADR-0004). The rules are the
/// core's: where to listen (`voice_listen_route`), where to speak
/// (`voice_speak_plan`, `voice_line_source`), what she says aloud
/// (`voice_spoken_text`), and the call itself (`VoiceCall`). This package
/// only listens, speaks and plays.
///
/// - [Ear]: one phrase at a time, opened by the member. [DeviceEar] is the
///   platform's recognizer (on the device, or the platform's own only when
///   the app has the member's consent); [ServerEar] records 16-bit PCM and
///   lets a [Vad] find the end of the phrase, then has it transcribed by
///   the product's own service. [FallbackEar] moves from the first to the
///   second when the first cannot listen.
/// - [Voice]: says one text after another, and says whether each finished
///   and, where the voice can tell, when it reaches each word (for Mira's
///   lips; the timing rules are the core's `LipsyncLine`).
///   [DeviceVoice] uses a voice installed on the device, never one that
///   needs the network.
/// - [Player]: plays speech parts (16-bit mono PCM and its sample rate,
///   never a URL), the parts of one line after another, and says how much
///   of each line has been heard (for exact lips, the core's
///   `LipsyncLine.exact`). [DevicePlayer] is Android's `AudioTrack`.
///
/// Nothing here writes audio anywhere: a phrase lives in memory until it
/// is recognized or relayed.
library;

import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:record/record.dart';

import 'src/browser_june.dart';
import 'src/browser_speech.dart';

export 'src/browser_june.dart' show browserJune;

/// What an ear reports.
sealed class EarEvent {
  const EarEvent();
}

/// The microphone is open and listening (after any permission prompt).
/// Words may come without it; an ear sends it at most once per phrase.
class EarReady extends EarEvent {
  const EarReady();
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
  const EarFailed(this.failure, [this.detail]);

  /// `denied`, `no-speech`, `unavailable` (this device can't listen),
  /// `transcribe` (the phrase was heard, the speech service didn't answer)
  /// or a code the transcriber gave ([EarFailure]).
  final String failure;

  /// What went wrong, as the platform said it (no words, no audio): for
  /// the member to pass on when the mic fails on a device we can't see.
  final String? detail;
}

/// Thrown by a [Transcribe] to fail the phrase with its own [code] (for
/// example the speech service saying this member can't use it).
class EarFailure implements Exception {
  const EarFailure(this.code, [this.detail]);
  final String code;
  final String? detail;

  @override
  String toString() => detail == null ? code : '$code: $detail';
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
  ///
  /// [onWord] gets the start of each word as the voice reaches it: a
  /// UTF-16 index into [text] (a Dart [String] index), in the order the
  /// voice sends them (normally after [onStart]), and never after [onEnd].
  /// A voice may send none at all (Android before API 26, or an engine
  /// without word timing), so nothing may wait for one.
  Future<void> say(
    String text,
    String lang, {
    void Function()? onStart,
    void Function(int start)? onWord,
    required void Function(bool finished) onEnd,
  });

  /// Stops speaking; everything queued ends unfinished.
  Future<void> stop();
}

/// What the device can do for a language.
class DeviceCaps {
  const DeviceCaps({
    this.onDeviceEar = false,
    this.platformEar = false,
    this.voice = false,
    this.player = false,
  });

  /// It recognizes speech on the device.
  final bool onDeviceEar;

  /// Its platform recognizer exists (it may send audio away).
  final bool platformEar;

  /// It has a voice for the language that needs no network.
  final bool voice;

  /// It can play speech parts ([DevicePlayer]); false where this package
  /// has no player for the platform.
  final bool player;
}

/// What the device reports for the core's local-voice check
/// (ADR-0004 — the app reports, the core decides).
class DeviceFacts {
  const DeviceFacts({
    required this.freeMemMb,
    required this.abi64,
    required this.powerSaver,
    required this.thermal,
    required this.cpuDotprodFp16,
  });

  /// Free RAM the OS reports, in MB.
  final int freeMemMb;

  /// A 64-bit ABI.
  final bool abi64;

  /// The OS is power-saving.
  final bool powerSaver;

  /// The OS's thermal state: 0 nominal, 1 fair, 2 serious, 3 critical;
  /// -1 where the OS does not report one.
  final int thermal;

  /// The CPU has the instructions the engine build pins: dotprod and
  /// FP16 on arm64, the x86-64-v2 baseline on x86_64.
  final bool cpuDotprodFp16;
}

/// June's files from the store (ADR-0004): two on-demand packs Google
/// Play delivers (the model and her voice), reported as one state.
class JunePacks {
  const JunePacks({
    required this.state,
    this.total = 0,
    this.done = 0,
    this.paths = const {},
    this.error,
  });

  /// Off Android, or a build not installed from Play: nothing to offer.
  static const unavailable = JunePacks(state: 'unavailable');

  /// `unavailable` (no store delivers here), `absent`, `downloading`,
  /// `wifi` (waiting for Wi-Fi), `confirm` (the store wants the member's
  /// go-ahead), `failed`, or `ready`.
  final String state;

  /// The download's size in bytes (both packs), once the store says.
  final int total;

  /// Bytes downloaded so far.
  final int done;

  /// Where each of June's files is, once `ready` (`config.json`,
  /// `model.safetensors`, `tokenizer.json`, `june-pocket.safetensors`).
  final Map<String, String> paths;

  /// The store's error code, when it gave one.
  final int? error;

  bool get ready => state == 'ready' && paths.length == 4;

  static JunePacks from(Object? raw) {
    if (raw is! Map) return unavailable;
    final m = Map<String, Object?>.from(raw);
    final paths = m['paths'];
    return JunePacks(
      state: (m['state'] as String?) ?? 'unavailable',
      total: (m['total'] as num?)?.toInt() ?? 0,
      done: (m['done'] as num?)?.toInt() ?? 0,
      paths: paths is Map ? paths.map((k, v) => MapEntry('$k', '$v')) : const {},
      error: (m['error'] as num?)?.toInt(),
    );
  }
}

/// One sentence June said in a browser: what the bridge's `SpeechPart`
/// carries.
typedef BrowserJunePart = ({
  int index,
  String voice,
  String track,
  Uint8List pcm,
  int sampleRate,
  double skew,
});

/// June in a browser (ADR-0004, the web's parity): her files, kept in the
/// browser's cache once downloaded, and her engine in a worker (the web
/// app's `june/`). [browserJune] is null outside a browser.
abstract interface class BrowserJune {
  /// Her files' state, as [JunePacks] (paths name the files once ready).
  Future<JunePacks> state();

  /// Downloads her files; progress on [updates].
  Future<JunePacks> fetch();

  /// Removes her files.
  Future<JunePacks> remove();

  /// Her files as they download.
  Stream<JunePacks> get updates;

  /// Loads her and runs the warm-up: its speed (audio seconds per
  /// second), or null when the engine refused her files.
  Future<double?> load();

  /// One sentence; throws the engine's code when it refuses.
  Future<BrowserJunePart> speak({
    required String sentence,
    required String lang,
    required int index,
    required bool safety,
  });

  /// Ends the sentence under way and every one asked for before.
  void stop();

  /// Whether [sentence] would speak (the engine's gate, at once).
  bool fits(String sentence);

  /// Frees the engine.
  void dispose();

  /// The device's facts as a browser can tell them.
  DeviceFacts facts();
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
  final _words = <int, void Function(int)>{};
  final _ends = <int, void Function(bool)>{};
  final _played = <int, _DeviceLine>{};
  final _clock = Stopwatch()..start();

  final _pressure = StreamController<void>.broadcast();

  /// The OS asking for memory back (Android's `onTrimMemory`; never sent
  /// where the platform does not report it). The app drops what it can
  /// reload — June's engine, about a gigabyte loaded.
  Stream<void> get onMemoryPressure => _pressure.stream;

  /// What this device can do for [lang]; nothing where the platform has
  /// no speech (Linux, tests).
  Future<DeviceCaps> caps(String lang) async {
    if (browserCaps(lang) case final web?) return web;
    try {
      final m = await _channel.invokeMapMethod<String, bool>('caps', {'lang': lang}) ?? {};
      return DeviceCaps(
        onDeviceEar: m['onDevice'] ?? false,
        platformEar: m['platform'] ?? false,
        voice: m['voice'] ?? false,
        player: m['player'] ?? false,
      );
    } on MissingPluginException {
      return const DeviceCaps();
    } on PlatformException {
      return const DeviceCaps();
    }
  }

  /// The device's own facts the core's local-voice check reads
  /// (ADR-0004: reported, not decided). Null where the platform has no
  /// answer (Linux, tests).
  Future<DeviceFacts?> deviceFacts() async {
    if (browserJune case final web?) return web.facts();
    try {
      final m = await _channel.invokeMapMethod<String, Object>('deviceFacts') ?? {};
      if (m.isEmpty) return null;
      return DeviceFacts(
        freeMemMb: (m['freeMemMb'] as int?) ?? 0,
        abi64: (m['abi64'] as bool?) ?? true,
        powerSaver: (m['powerSaver'] as bool?) ?? false,
        thermal: (m['thermal'] as int?) ?? -1,
        // A plugin that does not know the CPU answers no — an engine
        // that might fault never loads.
        cpuDotprodFp16: (m['cpuDotprodFp16'] as bool?) ?? false,
      );
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }

  final _junePacks = StreamController<JunePacks>.broadcast();

  /// June's packs as they move (download progress, done, failed).
  Stream<JunePacks> get junePackUpdates => browserJune?.updates ?? _junePacks.stream;

  Future<JunePacks> _packCall(String method) async {
    try {
      return JunePacks.from(await _channel.invokeMethod<Object>(method));
    } on MissingPluginException {
      return JunePacks.unavailable;
    } on PlatformException {
      return JunePacks.unavailable;
    }
  }

  /// June's packs now; `unavailable` where no store delivers them.
  Future<JunePacks> junePacks() => browserJune?.state() ?? _packCall('junePacks');

  /// Asks the store for June's packs; progress on [junePackUpdates].
  Future<JunePacks> fetchJune() => browserJune?.fetch() ?? _packCall('juneFetch');

  /// The store's own dialog: allow mobile data, or confirm a held
  /// download. True when it was shown.
  Future<bool> confirmJune() async {
    try {
      return await _channel.invokeMethod<bool>('juneConfirm') ?? false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  /// Removes June's packs from the device.
  Future<bool> removeJune() async {
    if (browserJune case final web?) return (await web.remove()).state != 'ready';
    try {
      return await _channel.invokeMethod<bool>('juneRemove') ?? false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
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

  void _speak(
    String text,
    String lang,
    void Function()? onStart,
    void Function(int)? onWord,
    void Function(bool) onEnd,
  ) {
    final id = ++_next;
    if (onStart != null) _starts[id] = onStart;
    if (onWord != null) {
      // Only an index into this text is a word start; anything else the
      // engine reports is dropped.
      _words[id] = (start) {
        if (start >= 0 && start < text.length) onWord(start);
      };
    }
    _ends[id] = onEnd;
    unawaited(_channel.invokeMethod('speak', {'id': id, 'text': text, 'lang': lang}));
  }

  Future<void> _stopSpeaking() => _channel.invokeMethod('stopSpeaking');

  _DeviceLine _open(void Function()? onStart, void Function(bool) onEnd) {
    final line = _DeviceLine(this, ++_next, onStart, onEnd);
    _played[line.id] = line;
    line._call('playerOpen', {'line': line.id});
    return line;
  }

  Future<void> _stopPlaying() async {
    final lines = List.of(_played.values);
    _played.clear();
    for (final l in lines) {
      l._end(false);
    }
    await _channel.invokeMethod<void>('playerStop');
  }

  Future<void> _signal(MethodCall call) async {
    final a = Map<String, Object?>.from(call.arguments as Map);
    switch (call.method) {
      case 'ready':
        _ears[a['session']]?.call(const EarReady());
      case 'heard':
        _ears[a['session']]?.call(Heard(a['text']! as String, isFinal: a['final']! as bool));
      case 'ended':
        _ears.remove(a['session'])?.call(const EarEnded());
      case 'failed':
        _ears.remove(a['session'])?.call(EarFailed(a['failure']! as String));
      case 'spoke':
        _starts.remove(a['id'])?.call();
      case 'word':
        if (a['start'] case final int start) _words[a['id']]?.call(start);
      case 'spoken':
        _starts.remove(a['id']);
        _words.remove(a['id']);
        _ends.remove(a['id'])?.call(a['finished']! as bool);
      case 'playing':
        if (a['ms'] case final num ms) _played[a['line']]?._heardAt(ms / 1000);
      case 'played':
        _played.remove(a['line'])?._end(a['finished'] == true);
      case 'memoryPressure':
        _pressure.add(null);
      case 'junePack':
        _junePacks.add(JunePacks.from(a));
    }
  }
}

/// Whether a voice, by its name, can be Mira's: she is a woman. 2 for a
/// voice known to be a woman's, 1 for one whose name doesn't say, 0 for
/// one known to be a man's (never hers: her words show as captions
/// rather). Platforms don't report a voice's gender, so it goes by the
/// names browsers and systems give their voices ("Microsoft Zira",
/// "Samantha", "Google UK English Female"; "Microsoft David", "Thomas").
int herVoice(String name) {
  final words = name.toLowerCase().split(RegExp(r'[^a-zà-ÿ]+')).toSet();
  if (words.any(_women.contains)) return 2;
  if (words.any(_men.contains)) return 0;
  return 1;
}

const _women = {
  'female',
  'femme',
  'woman',
  'zira',
  'linda',
  'heather',
  'hazel',
  'susan',
  'samantha',
  'allison',
  'ava',
  'karen',
  'moira',
  'tessa',
  'fiona',
  'victoria',
  'serena',
  'kate',
  'aria',
  'jenny',
  'michelle',
  'clara',
  'emma',
  'libby',
  'sonia',
  'natasha',
  'catherine',
  'amélie',
  'amelie',
  'chantal',
  'sylvie',
  'hortense',
  'julie',
  'denise',
  'eloise',
  'audrey',
  'aurélie',
  'aurelie',
  'marie',
  'virginie',
  'caroline',
  'ariane',
  'océane',
  'oceane',
};

const _men = {
  'male',
  'homme',
  'man',
  'david',
  'mark',
  'richard',
  'george',
  'james',
  'daniel',
  'thomas',
  'alex',
  'fred',
  'aaron',
  'arthur',
  'oliver',
  'gordon',
  'lee',
  'tom',
  'rishi',
  'ravi',
  'guy',
  'ryan',
  'liam',
  'william',
  'eric',
  'brian',
  'christopher',
  'paul',
  'claude',
  'nicolas',
  'henri',
  'jean',
  'antoine',
  'guillaume',
  'jérôme',
  'jerome',
  'mathieu',
  'reed',
  'eddy',
  'rocko',
  'grandpa',
};

/// The ear on the device where the device is a browser: a speech model in
/// a worker, with [fallback] (the product's service) only while the model
/// is not on the device yet. Null on a phone or a desktop app, where
/// [DeviceEar] is the device's own.
Ear? modelEar({Transcribe? fallback}) => browserEar(fallback: fallback);

/// How far the browser ear's model has downloaded (0 to 1) while it
/// downloads the first time; null otherwise (and always off the web).
ValueListenable<double?> get modelEarDownload => browserEarProgress;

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

/// A voice on the device. On Android its words come from the engine's
/// `onRangeStart` (API 26 and up; none before); in a browser it is
/// `speechSynthesis`, an on-device voice only, words from `boundary`.
class DeviceVoice implements Voice {
  @override
  Future<void> say(
    String text,
    String lang, {
    void Function()? onStart,
    void Function(int start)? onWord,
    required void Function(bool finished) onEnd,
  }) async {
    if (browserVoice case final web?) {
      return web.say(text, lang, onStart: onStart, onWord: onWord, onEnd: onEnd);
    }
    DeviceSpeech.instance._speak(text, lang, onStart, onWord, onEnd);
  }

  @override
  Future<void> stop() => browserVoice?.stop() ?? DeviceSpeech.instance._stopSpeaking();
}

/// Plays speech parts: 16-bit little-endian mono PCM at a sample rate,
/// the parts of a line one after another, and lines in the order they were
/// opened. It never takes a URL or a file: whoever made the speech (a
/// recorded line, the product's server, later an engine on the device)
/// hands over the samples. Nothing is written anywhere.
abstract class Player {
  /// A new line, heard after every line opened before it. [onStart] once
  /// its first sound is heard; [onEnd] once, when its last part has been
  /// heard after [PlayerLine.complete] (true), or when it was cancelled or
  /// stopped (false).
  PlayerLine open({void Function()? onStart, required void Function(bool finished) onEnd});

  /// Stops at once: every line ends unfinished.
  Future<void> stop();
}

/// One line of a [Player]: its parts, and how far it has been heard.
abstract class PlayerLine {
  /// Queues one part: [pcm] is 16-bit little-endian mono at [sampleRate]
  /// (8 to 48 kHz). Ignored once the line has ended or is complete.
  void add(Uint8List pcm, int sampleRate);

  /// No more parts will come: the line ends once they have been heard.
  void complete();

  /// Ends the line now, unfinished; the lines after it go on.
  void cancel();

  /// Seconds of this line's audio heard so far: the sound reaching the
  /// listener, not the samples handed over. 0 until it is heard; never
  /// more than [queued].
  double get heard;

  /// Seconds of audio handed over so far.
  double get queued;

  /// Its first sound has been heard.
  bool get sounding;

  /// [complete] was called.
  bool get completed;

  /// It ended (finished, cancelled or stopped).
  bool get ended;
}

/// The device's player: in a browser Web Audio; on Android an `AudioTrack` in streaming mode,
/// whose heard time comes from the track's timestamps (or its playback
/// head less the output latency, where the platform tells it). Where this
/// package has no player ([DeviceCaps.player] false), a line never sounds.
class DevicePlayer implements Player {
  @override
  PlayerLine open({void Function()? onStart, required void Function(bool finished) onEnd}) =>
      browserPlayer?.open(onStart: onStart, onEnd: onEnd) ??
      DeviceSpeech.instance._open(onStart, onEnd);

  @override
  Future<void> stop() async {
    if (browserPlayer case final web?) return web.stop();
    try {
      await DeviceSpeech.instance._stopPlaying();
    } on MissingPluginException {
      // No player here: nothing sounds.
    }
  }
}

/// How far past the platform's last report the heard time may run (it
/// reports about every 20 ms while a line sounds).
const _heardLead = 0.1;

class _DeviceLine implements PlayerLine {
  _DeviceLine(this._speech, this.id, this._onStart, this._onEnd);
  final DeviceSpeech _speech;
  final int id;
  void Function()? _onStart;
  void Function(bool)? _onEnd;

  double _queued = 0;
  double _reported = 0;
  double _reportedAt = 0;
  bool _sounding = false;
  bool _completed = false;
  bool _ended = false;
  bool _finished = false;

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
    if (_finished) return _queued;
    if (!_sounding || _ended) return math.min(_reported, _queued);
    final since = _speech._clock.elapsedMicroseconds / 1e6 - _reportedAt;
    return math.min(_reported + since.clamp(0, _heardLead), _queued);
  }

  void _call(String method, Map<String, Object?> args) {
    unawaited(
      DeviceSpeech._channel.invokeMethod<void>(method, args).catchError((Object _) {
        // No player here: the line never sounds (the app's deadline ends it).
      }),
    );
  }

  @override
  void add(Uint8List pcm, int sampleRate) {
    if (_ended || _completed || pcm.length < 2 || sampleRate < 8000 || sampleRate > 48000) {
      return;
    }
    final even = pcm.length.isEven ? pcm : Uint8List.sublistView(pcm, 0, pcm.length - 1);
    _queued += even.length / 2 / sampleRate;
    _call('playerAdd', {'line': id, 'pcm': even, 'rate': sampleRate});
  }

  @override
  void complete() {
    if (_ended || _completed) return;
    _completed = true;
    _call('playerComplete', {'line': id});
  }

  @override
  void cancel() {
    if (_ended) return;
    _speech._played.remove(id);
    _call('playerCancel', {'line': id});
    _end(false);
  }

  void _heardAt(double seconds) {
    if (_ended) return;
    _reported = math.max(_reported, seconds);
    _reportedAt = _speech._clock.elapsedMicroseconds / 1e6;
    if (!_sounding && seconds > 0) {
      _sounding = true;
      final start = _onStart;
      _onStart = null;
      start?.call();
    }
  }

  void _end(bool finished) {
    if (_ended) return;
    _ended = true;
    _finished = finished;
    _onStart = null;
    final end = _onEnd;
    _onEnd = null;
    end?.call(finished);
  }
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

/// A speech model on this device, for an ear that records the phrase
/// itself (the browser's: `ear/worker.js` in the web app, ADR-0008).
abstract class LocalModel {
  /// The model for [lang] is already on the device (downloaded before),
  /// or loaded.
  Future<bool> kept(String lang);

  /// Loads the model for [lang], downloading it the first time; joins a
  /// load already under way.
  Future<void> load(String lang);

  /// One phrase of 16-bit mono PCM to text.
  Future<String> transcribe(Uint8List pcm, int sampleRate, String lang);

  /// The member's browser asks to save data (a metered connection): a
  /// download waits until the model is needed.
  bool get saveData;
}

/// One phrase on the device first ([LocalModel]); the product's service
/// ([fallback]) only while the model is not on the device yet, or when
/// it fails. With no fallback, the phrase waits for the model.
class LocalFirst {
  LocalFirst(this.model, {this.fallback});
  final LocalModel model;
  final Transcribe? fallback;

  /// Readies the model as the ear opens, so the phrase does not wait for
  /// it: loaded from the device when kept; downloaded only when nothing
  /// else could listen, or the connection is not metered.
  Future<void> warm(String lang) async {
    try {
      if (await model.kept(lang) || fallback == null || !model.saveData) {
        await model.load(lang);
      }
    } on Object {
      // The phrase finds out, and falls back.
    }
  }

  Future<String> call(Uint8List pcm, int sampleRate, String lang) async {
    final fallback = this.fallback;
    if (fallback == null) return model.transcribe(pcm, sampleRate, lang);
    if (await model.kept(lang)) {
      try {
        return await model.transcribe(pcm, sampleRate, lang);
      } on Object {
        return fallback(pcm, sampleRate, lang);
      }
    }
    // Still downloading: this phrase goes to the service; if the service
    // can't take it, it waits for the model instead.
    if (!model.saveData) unawaited(model.load(lang).catchError((Object _) {}));
    try {
      return await fallback(pcm, sampleRate, lang);
    } on Object {
      return model.transcribe(pcm, sampleRate, lang);
    }
  }
}

/// The product's own speech service: the microphone through `record`, a
/// [Vad] for the end of the phrase, then [transcribe]. A model on the
/// device uses the same ear ([LocalFirst]), with [warm] to ready it as
/// the microphone opens.
class ServerEar implements Ear {
  ServerEar(
    this.transcribe, {
    this.recorder,
    this.noSpeechAfter = const Duration(seconds: 15),
    this.warm,
  });

  final Transcribe transcribe;

  /// Started (not awaited) as the ear opens for a language.
  final Future<void> Function(String lang)? warm;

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
    if (warm case final w?) unawaited(w(lang));
    final rec = _recorder ??= recorder ?? AudioRecorder();
    try {
      if (!await rec.hasPermission()) {
        _finish(const EarFailed('denied'));
        return;
      }
      final (raw, rate) = await _start(rec);
      // A browser that records only at the device's own rate (Safari) is
      // brought to 16 kHz here, for the detector and the service.
      final stream = rate == sampleRate ? raw : raw.map(Resampler(rate, sampleRate).feed);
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
      on(const EarReady());
    } on Object catch (e) {
      _finish(EarFailed('unavailable', _said(e)));
    }
  }

  /// Rates tried after 16 kHz when a recorder refuses it: the common
  /// rates a phone's microphone runs at.
  static const fallbackRates = [48000, 44100];

  /// Opens the microphone at 16 kHz, else at the device's usual rates.
  Future<(Stream<Uint8List>, int)> _start(AudioRecorder rec) async {
    Object? first;
    for (final rate in [sampleRate, ...fallbackRates]) {
      try {
        final stream = await rec.startStream(
          RecordConfig(
            encoder: AudioEncoder.pcm16bits,
            sampleRate: rate,
            numChannels: 1,
            echoCancel: true,
            noiseSuppress: true,
            autoGain: true,
          ),
        );
        return (stream, rate);
      } on Object catch (e) {
        first ??= e;
        try {
          await rec.stop();
        } on Object {
          // Never started.
        }
      }
    }
    throw first!;
  }

  static String _said(Object e) {
    final s = e.toString();
    return s.length > 300 ? s.substring(0, 300) : s;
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
    } on EarFailure catch (f) {
      on(EarFailed(f.code, f.detail));
    } on Object catch (e) {
      // Heard, but not transcribed: the mic itself works, so it stays
      // offered (`unavailable` would hide it for the session).
      on(EarFailed('transcribe', _said(e)));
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

/// Converts 16-bit mono PCM from one rate to another, chunk by chunk (by
/// linear interpolation, carrying its place across chunks): the browser's
/// microphone at 48 or 44.1 kHz brought to the 16 kHz the detector and
/// the speech service take.
class Resampler {
  Resampler(this.from, this.to) : _step = from / to;
  final int from;
  final int to;
  final double _step;
  double _at = 0;
  int? _last;

  Uint8List feed(Uint8List chunk) {
    final input = ByteData.sublistView(chunk);
    final n = chunk.lengthInBytes ~/ 2;
    // The previous chunk's last sample stands at index -1.
    int sample(int i) => i < 0 ? (_last ?? 0) : input.getInt16(i * 2, Endian.little);
    final count = _at < n - 1 ? ((n - 1 - _at) / _step).ceil() : 0;
    final out = ByteData(count * 2);
    for (var k = 0; k < count; k++) {
      final i = _at.floor();
      final f = _at - i;
      final v = (sample(i) * (1 - f) + sample(i + 1) * f).round().clamp(-32768, 32767);
      out.setInt16(k * 2, v, Endian.little);
      _at += _step;
    }
    if (n > 0) {
      _last = sample(n - 1);
      _at -= n;
    }
    return out.buffer.asUint8List();
  }
}
