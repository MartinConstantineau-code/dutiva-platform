import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:dutiva_bridge/wellness.dart';
import 'package:dutiva_voice/dutiva_voice.dart';
import 'package:flutter/foundation.dart' show ValueListenable, ValueNotifier;
import 'package:dutiva_wellness/core_port.dart';
import 'package:dutiva_wellness/june_voice.dart' show LoadedLocal, LocalVoicePort;
import 'package:dutiva_wellness/voice.dart';
import 'package:dutiva_wellness/voice_pack.dart';

// The device's ear and voice, scripted: the test says what the member
// says, and her voice finishes each sentence at once.

class FakeEar implements Ear {
  void Function(EarEvent)? _on;
  int opened = 0;
  int cancelled = 0;
  String lang = '';

  /// Fails the next open with this (`denied`, `no-speech`, `unavailable`,
  /// `transcribe`, `invite-only`), and what the device said ([failDetail]).
  String? failNext;
  String? failDetail;

  bool get listening => _on != null;

  @override
  Future<void> open(String lang, void Function(EarEvent) on) async {
    opened++;
    this.lang = lang;
    if (failNext case final f?) {
      failNext = null;
      on(EarFailed(f, failDetail));
      failDetail = null;
      return;
    }
    _on = on;
    if (readyOnOpen) on(const EarReady());
  }

  /// Whether the mic reports itself open at once (a real one waits for
  /// any permission prompt and the recognizer).
  bool readyOnOpen = true;

  /// The microphone opens now (with [readyOnOpen] off).
  void ready() => _on?.call(const EarReady());

  /// The member says [words], then pauses.
  void say(String words) {
    final on = _on;
    _on = null;
    on?.call(Heard(words, isFinal: true));
    on?.call(const EarEnded());
  }

  @override
  Future<void> stop() async {
    final on = _on;
    _on = null;
    on?.call(const EarEnded());
  }

  @override
  Future<void> cancel() async {
    cancelled++;
    _on = null;
  }
}

class FakeVoice implements Voice {
  final said = <String>[];
  int stops = 0;

  /// Holds each sentence until [finish] (otherwise it ends at once).
  bool hold = false;
  final _held = <_Sentence>[];

  /// Reports the start of every word of each sentence, right after it
  /// starts and before it ends (or is held), as an engine with word timing
  /// does (Android 8 and up). Off, the default, a sentence sends no words,
  /// as on API 24 and 25; a held sentence can still be given some with
  /// [word].
  bool words = false;

  /// The sentence being said: the first one held, if any.
  String? get saying => _held.firstOrNull?.text;

  @override
  Future<void> say(
    String text,
    String lang, {
    void Function()? onStart,
    void Function(int start)? onWord,
    required void Function(bool finished) onEnd,
  }) async {
    said.add(text);
    scheduleMicrotask(() {
      onStart?.call();
      if (words && onWord != null) {
        for (final w in RegExp(r'\S+').allMatches(text)) {
          onWord(w.start);
        }
      }
      hold ? _held.add(_Sentence(text, onWord, onEnd)) : onEnd(true);
    });
  }

  /// The voice reaches the word that starts at [start], a UTF-16 index into
  /// the sentence being said ([saying], e.g. `saying!.indexOf('walk')`).
  /// Only a held sentence can be reached, as only it is still being said.
  void word(int start) {
    final s = _held.firstOrNull;
    if (s == null) throw StateError('No sentence is being said: set hold before she speaks.');
    RangeError.checkValueInInterval(start, 0, s.text.length - 1, 'start');
    s.onWord?.call(start);
  }

  void finish() {
    for (final s in List.of(_held)) {
      s.onEnd(true);
    }
    _held.clear();
  }

  @override
  Future<void> stop() async {
    stops++;
    for (final s in List.of(_held)) {
      s.onEnd(false);
    }
    _held.clear();
  }
}

/// A sentence held by [FakeVoice]: said, not yet ended.
class _Sentence {
  _Sentence(this.text, this.onWord, this.onEnd);
  final String text;
  final void Function(int start)? onWord;
  final void Function(bool finished) onEnd;
}

class FakeSpeechDevice extends SpeechDevice {
  FakeSpeechDevice({
    this.onDevice = true,
    this.platform = false,
    this.hasVoice = true,
    this.hasPlayer = false,
    VoicePack? pack,
  }) : voicePack = pack ?? VoicePack.empty;
  final bool onDevice;
  final bool platform;

  /// Whether the device has a player for exact speech (none, by default).
  final bool hasPlayer;

  /// The recorded pack the app finds in its assets.
  final VoicePack voicePack;
  final playerOut = FakePlayer();

  /// Whether the device's voice is up; a test can bring it up later.
  bool hasVoice;

  final mic = FakeEar();
  final voiceOut = FakeVoice();
  final awake = <bool>[];
  final ears = <String>[];

  /// The local engine the device loads (null: June is not installed).
  LoadedLocal? juneOut;

  /// Gates `june()` until completed — a slow model load.
  Completer<LoadedLocal?>? juneGate;

  /// The facts the device answers [deviceFacts] with (null: no answer).
  DeviceFacts? factsOut;

  /// How often the app re-read the device's facts.
  int factsReads = 0;

  /// How often the app asked for the local engine.
  int juneCalls = 0;

  final _pressure = StreamController<void>.broadcast();

  /// The OS asks for memory back, as Android's `onTrimMemory` reports it.
  void pressMemory() => _pressure.add(null);

  @override
  Stream<void> get memoryPressure => _pressure.stream;

  @override
  Future<DeviceFacts?> deviceFacts() async {
    factsReads++;
    return factsOut;
  }

  @override
  Future<LoadedLocal?> june() {
    juneCalls++;
    return juneGate?.future ?? Future.value(juneOut);
  }

  @override
  Future<DeviceCaps> caps(String lang) async =>
      DeviceCaps(onDeviceEar: onDevice, platformEar: platform, voice: hasVoice, player: hasPlayer);

  /// The fallback the app gave the ear on the device (the service).
  Transcribe? earFallback;

  /// The browser ear's model download (0 to 1), null when none.
  final download = ValueNotifier<double?>(null);

  @override
  ValueListenable<double?> get earDownload => download;

  /// June's packs as the store reports them; [juneUpdates] moves them.
  JunePacks packs = JunePacks.unavailable;

  /// Her files installed for testing (no store).
  bool juneInstalledForTesting = false;
  final juneUpdates = StreamController<JunePacks>.broadcast();
  final packCalls = <String>[];

  @override
  Future<JunePacks> junePacks() async => packs;

  @override
  Future<JunePacks> fetchJune() async {
    packCalls.add('fetch');
    return packs = JunePacks(state: 'downloading', total: packs.total);
  }

  @override
  Future<bool> confirmJune() async {
    packCalls.add('confirm');
    return true;
  }

  @override
  Future<bool> removeJune() async {
    packCalls.add('remove');
    packs = JunePacks(state: 'absent', total: packs.total);
    return true;
  }

  @override
  Stream<JunePacks> get junePackUpdates => juneUpdates.stream;

  @override
  Future<bool> juneOnDevice() async => packs.ready || juneInstalledForTesting;

  @override
  Ear ear({required bool onDevice, Transcribe? fallback}) {
    ears.add(onDevice ? 'device' : 'platform');
    if (onDevice) earFallback = fallback;
    return mic;
  }

  @override
  Ear serverEar(Transcribe transcribe) {
    ears.add('server');
    return mic;
  }

  @override
  Voice voice() => voiceOut;

  @override
  Player player() => playerOut;

  @override
  Future<VoicePack> pack() async => voicePack;

  @override
  Future<void> keepAwake(bool on) async => awake.add(on);
}

/// The core's call, in miniature: listen, send, speak each piece, listen
/// again. The core's own tests hold the real machine.
class FakeCall implements CallMachine {
  FakeCall({this.bufferReplies = false});

  /// As the core: exact server speech waits for the whole trusted reply.
  final bool bufferReplies;
  String _replyBuffer = '';
  bool _replySafety = false;
  String state = 'quiet';
  String? note;
  String heardText = '';
  bool muted = false;
  bool quiet = false;
  int _n = 0;
  int? mic;
  int? turn;
  int pending = 0;
  bool done = false;

  CallAction _a(
    String action, {
    int id = 0,
    String text = '',
    bool on = false,
    bool safety = false,
  }) => CallAction(action: action, id: id, text: text, ms: 0, on_: on, safety: safety);

  /// The turn the server marked a safety reply, once marked (the core's
  /// rule: from the mark on).
  int? safetyTurn;

  /// Her voice failed this turn: nothing more of it is said (the core's
  /// rule, with its `no-voice` note).
  int? silencedTurn;

  List<CallAction> _listen() {
    state = 'listening';
    // Muted, the floor is the member's but nothing listens (as the core).
    if (muted) return const [];
    mic = ++_n;
    return [_a('open_mic', id: mic!)];
  }

  @override
  List<CallAction> start() => [_a('keep_awake', on: true), ..._begin()];

  /// The member has the floor (open mic), or the call parks (tap-to-talk).
  List<CallAction> _begin() {
    if (!quiet) return _listen();
    state = 'quiet';
    return const [];
  }

  /// Her greeting: a turn with one sentence and nothing to wait for.
  @override
  List<CallAction> greet(String text) {
    turn = ++_n;
    pending = 1;
    done = true;
    state = 'greeting';
    return [_a('keep_awake', on: true), _a('speak', id: turn!, text: text)];
  }

  @override
  List<CallAction> heard(int session, String text, {required bool isFinal}) {
    if (session == mic) heardText = text;
    return const [];
  }

  @override
  List<CallAction> earEnded(int session) {
    if (session != mic) return const [];
    mic = null;
    if (heardText.isEmpty) return _listen();
    turn = ++_n;
    _replyBuffer = '';
    _replySafety = false;
    state = 'thinking';
    final text = heardText;
    heardText = '';
    return [_a('send', id: turn!, text: text)];
  }

  @override
  List<CallAction> earFailed(int session, String failure) {
    mic = null;
    note = failure;
    state = 'quiet';
    return const [];
  }

  @override
  List<CallAction> silence(int token) => const [];

  @override
  List<CallAction> replyBusy(int turn, List<String> tools) => const [];

  @override
  List<CallAction> replyDelta(int turn, String text, {required bool safety}) {
    if (turn != this.turn || silencedTurn == turn) return const [];
    if (safety) safetyTurn = turn;
    if (bufferReplies) {
      _replyBuffer += text;
      _replySafety |= safety;
      return const [];
    }
    if (text.trim().isEmpty) return const [];
    pending++;
    return [_a('speak', id: turn, text: text.trim(), safety: safetyTurn == turn)];
  }

  @override
  List<CallAction> replyRestart(int turn) {
    if (turn != this.turn || !bufferReplies) return const [];
    _replyBuffer = '';
    _replySafety = false;
    return const [];
  }

  @override
  List<CallAction> replyReplace(int turn, String text, {required bool safety}) {
    if (turn != this.turn || !bufferReplies) return const [];
    _replyBuffer = text;
    _replySafety |= safety;
    return const [];
  }

  @override
  List<CallAction> replyDone(int turn, {required bool ok}) {
    if (turn != this.turn) return const [];
    done = true;
    if (!ok) note = 'no-reply';
    if (bufferReplies) {
      final text = _replyBuffer.trim();
      _replyBuffer = '';
      if (ok && text.isNotEmpty) {
        pending++;
        return [_a('speak', id: turn, text: text, safety: _replySafety)];
      }
    }
    return _finish();
  }

  @override
  List<CallAction> replyDeadline(int turn) => const [];

  @override
  List<CallAction> speechStarted(int turn) {
    if (turn == this.turn && state != 'greeting') state = 'speaking';
    return const [];
  }

  @override
  List<CallAction> speechEnded(int turn, {required bool finished}) {
    if (turn != this.turn || silencedTurn == turn) return const [];
    pending--;
    if (!finished) {
      silencedTurn = turn;
      pending = 0;
      note = 'no-voice';
      return [_a('stop_speaking'), ..._finish()];
    }
    return _finish();
  }

  List<CallAction> _finish() {
    if (!done || pending > 0) return const [];
    done = false;
    turn = null;
    return _begin();
  }

  /// Only her greeting is cut short here (as the core, never while muted).
  @override
  List<CallAction> tap() {
    if (muted || state != 'greeting') return const [];
    turn = null;
    pending = 0;
    done = false;
    return [_a('stop_speaking'), ..._begin()];
  }

  @override
  List<CallAction> toggleMute() {
    muted = !muted;
    if (muted && mic != null) {
      final s = mic!;
      mic = null;
      return [_a('cancel_mic', id: s)];
    }
    // Unmuted, the mic opens again only where it was listening.
    return !muted && state == 'listening' ? _listen() : const [];
  }

  @override
  List<CallAction> toggleQuiet() {
    quiet = !quiet;
    return const [];
  }

  @override
  List<CallAction> end() {
    state = 'ended';
    final out = [
      if (mic != null) _a('cancel_mic', id: mic!),
      if (turn != null) _a('stop_speaking'),
      _a('keep_awake'),
    ];
    turn = null;
    mic = null;
    return out;
  }

  @override
  CallView view() => CallView(
    state: state,
    note: note,
    heard: heardText,
    busy: const [],
    muted: muted,
    quiet: quiet,
  );
}

/// One of her lines, scripted (the core's own tests hold the real curves
/// and clock). Its spoken form says "9-8-8" as "9 8 8", the same length, so
/// the voice's word starts are the caption's. On the device voice it
/// starts with the voice and reveals each word the voice reaches; silent,
/// it starts with its first frame and reveals a word a frame, then ends.
/// A line that ran its course on the platform voice teaches a pace a
/// quarter faster; a silent or exact one teaches nothing (1, as the
/// core's). As the core's, a device line starts only with its voice. An
/// exact line starts with its first part and reveals its caption as the
/// heard time runs through its parts; once complete, it ends when the
/// last part has been heard.
class FakeLipsync implements LipsyncMachine {
  FakeLipsync(
    this.caption, {
    required this.lang,
    required this.pace,
    required this.silent,
    this.exact = false,
  });
  final String caption;
  final String lang;
  final double pace;
  final bool silent;
  final bool exact;

  /// An exact line's parts: (heard from, seconds long).
  final parts = <(double, double)>[];
  bool complete = false;

  /// What the app told it, in order: `start`, `word 4`, `end true`, `stop`.
  final events = <String>[];
  int frames = 0;

  bool _started = false;
  bool _over = false;
  bool _ok = false;
  bool _tellStart = false;
  bool _tellEnd = false;
  int _chars = 0;

  @override
  String spokenForm() => caption.replaceAll('9-8-8', '9 8 8');

  @override
  void onVoiceStart(double wall) {
    events.add('start');
    _start();
  }

  @override
  void onWord(int spokenIndex, double wall) {
    events.add('word $spokenIndex');
    _chars = math.max(_chars, _wordEnd(spokenIndex));
  }

  @override
  void onVoiceEnd(double wall, {required bool finished}) {
    events.add('end $finished');
    _finish(ok: true);
  }

  @override
  void stop() {
    events.add('stop');
    _finish(ok: false);
  }

  /// The core gives up on the voice (it never started, or ran past the
  /// limit): the line ends ok on its next frame, whatever the voice does.
  void giveUp() => _finish(ok: true);

  @override
  void addPart(String track, double at, int index) {
    if (!exact || _over) return;
    final ms = (jsonDecode(track) as Map<String, Object?>)['dur']! as num;
    events.add('part $at');
    parts.add((at, ms / 1000));
    _start();
  }

  @override
  void setComplete() {
    if (!exact) return;
    events.add('complete');
    complete = true;
  }

  double _heard = 0;

  @override
  LipsyncFrame frameHeard(double heard) {
    if (!exact) return frame(heard);
    _heard = heard;
    if (!_over && parts.isNotEmpty) {
      final (at, dur) = parts.last;
      final end = at + dur;
      final k = (heard / end).clamp(0.0, 1.0);
      _chars = math.max(_chars, (caption.length * k).floor());
      if (complete && heard >= end) _finish(ok: true);
    }
    return _frameNow();
  }

  @override
  LipsyncFrame frame(double wall) {
    if (exact) return frameHeard(_heard);
    frames++;
    if (silent && !_over) {
      if (!_started) {
        _start();
        _chars = _nextWord();
      } else if (_chars >= caption.length) {
        _finish(ok: true);
      } else {
        _chars = _nextWord();
      }
    }
    return _frameNow(count: false);
  }

  LipsyncFrame _frameNow({bool count = true}) {
    if (count) frames++;
    final speaking = _started && !_over;
    final f = LipsyncFrame(
      active: !_over,
      loading: !_started && !_over,
      exact: exact,
      open: speaking ? .5 : 0,
      wide: speaking ? .2 : 0,
      tuck: 0,
      tongue: 0,
      accent: 0,
      level: speaking ? .5 : 0,
      chars: _chars,
      progress: caption.isEmpty ? 1 : _chars / caption.length,
      started: _tellStart,
      sentences: 0,
      ended: _tellEnd,
      ok: _ok,
    );
    _tellStart = _tellEnd = false;
    return f;
  }

  @override
  double learnedPace() => silent || exact
      ? 1
      : _over && _ok
      ? pace * 1.25
      : pace;

  void _start() {
    if (_started) return;
    _started = true;
    _tellStart = true;
  }

  void _finish({required bool ok}) {
    if (_over) return;
    _over = true;
    _ok = ok;
    _tellEnd = true;
    if (ok) _chars = caption.length;
  }

  int _wordEnd(int start) {
    final end = caption.indexOf(RegExp(r'\s'), start);
    return end < 0 ? caption.length : end;
  }

  int _nextWord() {
    final start = caption.indexOf(RegExp(r'\S'), _chars);
    return start < 0 ? caption.length : _wordEnd(start);
  }
}

// ── exact speech, scripted (ADR-0004) ────────────────────────────────────

/// A voice id, as the core reads one (`june@1`).
bool isVoiceId(String id) => RegExp(r'^[a-z][a-z0-9-]{0,31}@[1-9][0-9]{0,8}$').hasMatch(id);

/// A line's key in a pack, as the core's `line_key`: its words, whatever
/// its spacing.
String lineKey(String text) => text.trim().replaceAll(RegExp(r'\s+'), ' ');

/// A speech track for [text], [ms] long (enough for the fake lip line).
String fakeTrack(String text, {int ms = 1000}) => jsonEncode({'v': 1, 'text': text, 'dur': ms});

/// One part of [ms] of silence at 16 kHz saying [text] in [voice].
SpeechPart fakePart(String text, {String voice = 'june@1', String? track, int ms = 1000}) =>
    SpeechPart(
      index: 0,
      voice: voice,
      track: track ?? fakeTrack(text, ms: ms),
      pcm: Uint8List(16 * ms * 2),
      sampleRate: 16000,
      skew: 0,
    );

/// A line's parts as the core's pull stream gives them: ready ones, then
/// none while waiting, then over once [end] was called (or a failure).
class FakeParts implements SpeechParts {
  FakeParts();

  /// Every part at once, then over.
  FakeParts.of(List<SpeechPart> parts) {
    _ready.addAll(parts);
    _ended = true;
  }

  final _ready = <SpeechPart>[];
  bool _ended = false;
  Failure? _failure;
  int cancels = 0;

  void push(SpeechPart p) => _ready.add(p);
  void end() => _ended = true;

  /// The stream stops with [f] after the parts before it.
  void fail(Failure f) => _failure = f;

  @override
  Future<SpeechPart?> next() async {
    if (_ready.isNotEmpty) return _ready.removeAt(0);
    if (_failure case final f?) throw f;
    return null;
  }

  @override
  bool get over => _ready.isEmpty && _failure == null && _ended;

  @override
  void cancel() {
    cancels++;
    _ready.clear();
    _ended = true;
  }
}

/// An approved recipe for [voice], as JSON (the fake core's check reads
/// its id and approval).
String fakeRecipe(String voice) => jsonEncode({'id': voice, 'approval': 'a test listening'});

/// A recorded pack in [voice] with [lines] (key, language, safety), each a
/// second long, with an approved recipe for its voice unless [approved] is
/// false (no recipe, as the index the app ships).
VoicePack fakePack({
  String voice = 'june@1',
  bool approved = true,
  required List<(String, String, bool)> lines,
}) => VoicePack(
  voice: voice,
  recipe: approved ? fakeRecipe(voice) : null,
  lines: [
    for (final (key, lang, safety) in lines)
      PackLine(key: key, lang: lang, safety: safety, track: fakeTrack(key), audio: 'x.wav'),
  ],
  load: (path) async => Uint8List(44),
);

/// The on-device engine, scripted: `said` records what it was asked (and
/// with which mark), `asked` the sentence indexes in issue order, a
/// [Failure] in [fails] is thrown at the call. With [hold], each speak
/// parks "generating" until [finishSpeaks] — `outstanding` then counts
/// the speaks under way, which the queue must keep at one.
class FakeLocalVoice implements LocalVoicePort {
  final said = <(String, bool)>[];

  /// Every `speak`'s sentence index, in the order the calls arrived.
  final asked = <int>[];

  /// Holds every speak until [finishSpeaks] resolves it.
  bool hold = false;
  int outstanding = 0;
  int mostOutstanding = 0;
  final _heldSaid = <(Completer<SpeechPart>, String, int, bool)>[];
  Failure? fails;
  int cancels = 0;
  int disposes = 0;
  (int, int, double, double)? tuned;

  /// Sentences the token budget refuses — `fits` answers false, the way
  /// the engine's own gate would.
  final tooLong = <String>{};

  @override
  Future<SpeechPart> speak({
    required String sentence,
    required String lang,
    required int index,
    required bool safety,
  }) {
    asked.add(index);
    outstanding++;
    mostOutstanding = math.max(mostOutstanding, outstanding);
    final c = Completer<SpeechPart>();
    if (hold) {
      _heldSaid.add((c, sentence, index, safety));
    } else {
      scheduleMicrotask(() => _resolve(c, sentence, index, safety));
    }
    return c.future.whenComplete(() => outstanding--);
  }

  void _resolve(Completer<SpeechPart> c, String sentence, int index, bool safety) {
    if (fails case final f?) {
      c.completeError(f);
      return;
    }
    said.add((sentence, safety));
    c.complete(
      SpeechPart(
        index: index,
        voice: 'june-pocket@1',
        track: fakeTrack(sentence),
        pcm: Uint8List(32000),
        sampleRate: 16000,
        skew: 0,
      ),
    );
  }

  /// Lets every held speak return (any new one holds too, while [hold]).
  void finishSpeaks() {
    for (final (c, sentence, index, safety) in List.of(_heldSaid)) {
      _heldSaid.remove((c, sentence, index, safety));
      _resolve(c, sentence, index, safety);
    }
  }

  @override
  void cancel() => cancels++;

  @override
  bool fits(String sentence) => !tooLong.contains(sentence);

  @override
  void dispose() => disposes++;

  @override
  void tune({
    required int framesAfterEos,
    required int soundLevel,
    required double fadeMs,
    required double padMs,
  }) => tuned = (framesAfterEos, soundLevel, fadeMs, padMs);
}

/// The player, scripted: each line plays through as soon as it is complete,
/// unless [hold] is on (the test says when it sounds, how far it was heard,
/// and when it ends), or [mute] (it never sounds).
class FakePlayer implements Player {
  final lines = <FakePlayerLine>[];
  int stops = 0;
  bool hold = false;
  bool mute = false;

  /// The line sounding or next to: the first one not ended.
  FakePlayerLine? get playing => lines.where((l) => !l.ended).firstOrNull;

  @override
  PlayerLine open({void Function()? onStart, required void Function(bool finished) onEnd}) {
    final l = FakePlayerLine._(this, onStart, onEnd);
    lines.add(l);
    return l;
  }

  @override
  Future<void> stop() async {
    stops++;
    for (final l in List.of(lines)) {
      l._end(false);
    }
  }
}

class FakePlayerLine implements PlayerLine {
  FakePlayerLine._(this._player, this._onStart, this._onEnd);
  final FakePlayer _player;
  void Function()? _onStart;
  void Function(bool)? _onEnd;

  /// The parts given, as (bytes, sample rate).
  final parts = <(int, int)>[];
  bool cancelled = false;

  @override
  double queued = 0;
  @override
  double heard = 0;
  @override
  bool sounding = false;
  @override
  bool completed = false;
  @override
  bool ended = false;

  @override
  void add(Uint8List pcm, int sampleRate) {
    if (ended || completed) return;
    parts.add((pcm.length, sampleRate));
    queued += pcm.length / 2 / sampleRate;
  }

  @override
  void complete() {
    if (ended || completed) return;
    completed = true;
    if (_player.hold || _player.mute) return;
    scheduleMicrotask(() {
      if (ended) return;
      heardTo(queued);
      finish();
    });
  }

  /// The sound has reached [seconds] of the line.
  void heardTo(double seconds) {
    if (ended || _player.mute) return;
    heard = seconds.clamp(0, queued).toDouble();
    if (!sounding && heard > 0) {
      sounding = true;
      final s = _onStart;
      _onStart = null;
      s?.call();
    }
  }

  /// Every part has been heard.
  void finish() {
    heardTo(queued);
    _end(true);
  }

  @override
  void cancel() {
    if (ended) return;
    cancelled = true;
    _end(false);
  }

  void _end(bool finished) {
    if (ended) return;
    ended = true;
    if (finished) heard = queued;
    _onStart = null;
    final e = _onEnd;
    _onEnd = null;
    e?.call(finished);
  }
}
