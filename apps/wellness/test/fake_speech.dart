import 'dart:async';

import 'package:dutiva_bridge/dutiva_bridge.dart';
import 'package:dutiva_voice/dutiva_voice.dart';
import 'package:dutiva_wellness/core_port.dart';
import 'package:dutiva_wellness/voice.dart';

// The device's ear and voice, scripted: the test says what the member
// says, and her voice finishes each sentence at once.

class FakeEar implements Ear {
  void Function(EarEvent)? _on;
  int opened = 0;
  int cancelled = 0;
  String lang = '';

  /// Fails the next open with this (`denied`, `no-speech`, `unavailable`).
  String? failNext;

  bool get listening => _on != null;

  @override
  Future<void> open(String lang, void Function(EarEvent) on) async {
    opened++;
    this.lang = lang;
    if (failNext case final f?) {
      failNext = null;
      on(EarFailed(f));
      return;
    }
    _on = on;
  }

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
  final _held = <void Function(bool)>[];

  @override
  Future<void> say(
    String text,
    String lang, {
    void Function()? onStart,
    required void Function(bool finished) onEnd,
  }) async {
    said.add(text);
    scheduleMicrotask(() {
      onStart?.call();
      hold ? _held.add(onEnd) : onEnd(true);
    });
  }

  void finish() {
    for (final end in List.of(_held)) {
      end(true);
    }
    _held.clear();
  }

  @override
  Future<void> stop() async {
    stops++;
    for (final end in List.of(_held)) {
      end(false);
    }
    _held.clear();
  }
}

class FakeSpeechDevice extends SpeechDevice {
  FakeSpeechDevice({this.onDevice = true, this.platform = false, this.hasVoice = true});
  final bool onDevice;
  final bool platform;
  final bool hasVoice;

  final mic = FakeEar();
  final voiceOut = FakeVoice();
  final awake = <bool>[];
  final ears = <String>[];

  @override
  Future<DeviceCaps> caps(String lang) async =>
      DeviceCaps(onDeviceEar: onDevice, platformEar: platform, voice: hasVoice);

  @override
  Ear ear({required bool onDevice}) {
    ears.add(onDevice ? 'device' : 'platform');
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
  Future<void> keepAwake(bool on) async => awake.add(on);
}

/// The core's call, in miniature: listen, send, speak each piece, listen
/// again. The core's own tests hold the real machine.
class FakeCall implements CallMachine {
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

  CallAction _a(String action, {int id = 0, String text = '', bool on = false}) =>
      CallAction(action: action, id: id, text: text, ms: 0, on_: on);

  List<CallAction> _listen() {
    state = 'listening';
    mic = ++_n;
    return [_a('open_mic', id: mic!)];
  }

  @override
  List<CallAction> start() => [_a('keep_awake', on: true), ..._listen()];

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
  List<CallAction> replyDelta(int turn, String text) {
    if (turn != this.turn || text.trim().isEmpty) return const [];
    pending++;
    return [_a('speak', id: turn, text: text.trim())];
  }

  @override
  List<CallAction> replyDone(int turn, {required bool ok}) {
    if (turn != this.turn) return const [];
    done = true;
    if (!ok) note = 'no-reply';
    return _finish();
  }

  @override
  List<CallAction> replyDeadline(int turn) => const [];

  @override
  List<CallAction> speechStarted(int turn) {
    if (turn == this.turn) state = 'speaking';
    return const [];
  }

  @override
  List<CallAction> speechEnded(int turn, {required bool finished}) {
    if (turn != this.turn) return const [];
    pending--;
    return _finish();
  }

  List<CallAction> _finish() {
    if (!done || pending > 0) return const [];
    done = false;
    turn = null;
    return _listen();
  }

  @override
  List<CallAction> tap() => const [];

  @override
  List<CallAction> toggleMute() {
    muted = !muted;
    if (muted && mic != null) {
      final s = mic!;
      mic = null;
      return [_a('cancel_mic', id: s)];
    }
    return muted ? const [] : _listen();
  }

  @override
  List<CallAction> toggleQuiet() {
    quiet = !quiet;
    return const [];
  }

  @override
  List<CallAction> end() {
    state = 'ended';
    final out = [if (mic != null) _a('cancel_mic', id: mic!), _a('keep_awake')];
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
