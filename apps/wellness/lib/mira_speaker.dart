// Mira speaking, sentence by sentence, with her lips (docs/plans/
// mira-avatar.md, releases C1 and C2). The core gives the call's speaking
// plan (ADR-0004) and, per sentence, where it is spoken (`line_source`):
//
// - `platform`: the platform's voice is given the line's spoken form, and
//   its start, word and end signals reach the line stamped with the app's
//   own clock (estimated lips, as in C1);
// - `recorded` and `server`: an exact source. The line's speech parts (a
//   recorded line from the app's pack, or June from `portal-voice`, read
//   by the core's `SpeechStream`) go to the [Player], and her lips follow
//   the player's heard time (`LipsyncLine.exact`);
// - `captions`: the line runs silently on the wall clock.
//
// One voice per call: an exact line that fails (no sound within
// [soundDeadline] of its turn, the next part not there [partGrace] after
// the player ran out, a part the core refused, the server's error) is
// finished in captions, never in another voice, and its end reports the
// failure (`finished: false`, so the call notes that her voice could not
// play). A sentence of a safety reply says so ([MiraSpeaker.say]'s
// `safety`, from the server's mark through the core's call); the core
// answers where it is spoken, never in a generated voice. Her figure
// reads the line once a frame (a MiraVoiceSource), and the captions read
// how far it has got.
//
// Every timing rule for her lips (a voice that never starts, one that
// never ends, the pace it learns) is the core's; this file only carries
// signals, parts and frames between the voice, the player, the line and
// the screen. A line's lips may stop before its sound does; the line
// itself, and so her turn, ends only with the sound's own end, or after
// [voiceGrace] more, when the sound is stopped. Nothing is stored: the
// pace lives in memory, and is learned only when the platform voice spoke.

import 'dart:async';

import 'package:dutiva_bridge/wellness.dart'
    show LipsyncFrame, SpeakFacts, SpeakPlan, SpeakSource, SpeechPart;
import 'package:dutiva_mira/dutiva_mira.dart';
import 'package:dutiva_voice/dutiva_voice.dart';
import 'package:flutter/foundation.dart';

import 'core_port.dart';
import 'june_voice.dart' show LocalVoicePort;
import 'voice_pack.dart';

/// The app's one monotonic clock for her voice, in seconds.
final _clock = Stopwatch()..start();
double miraWall() => _clock.elapsedMicroseconds / 1e6;

/// How fast the platform voice speaks against the estimate (1 until
/// heard), learned line by line from that voice alone, and kept in memory
/// only (one per language).
class VoicePace {
  double k = 1;
}

/// How long a line waits for its sound's own end after her lips stopped
/// before the sound is stopped (a voice that never ends cannot hold the
/// call).
const voiceGrace = Duration(seconds: 15);

/// How long an exact line may take, from its turn, to be heard: past it,
/// the line finishes in captions.
const soundDeadline = Duration(seconds: 3);

/// How long the player may run dry inside an exact line, waiting for its
/// next part: past it, the line finishes in captions.
const partGrace = Duration(milliseconds: 800);

/// A heard time past any line's end: the player has played it all.
const _playedOut = 1e9;

/// What a line sounds through.
enum _Out { voice, player, none }

/// Says her lines one after another and moves her lips with them.
class MiraSpeaker extends ChangeNotifier {
  /// [plan] is the call's (the core's `speak_plan`); without one, the
  /// plan for [voice] alone (the platform voice, else captions).
  MiraSpeaker(
    this._core, {
    required this.lang,
    SpeakPlan? plan,
    this.voice,
    this.player,
    this.local,
    this.onDispose,
    VoicePack? pack,
    VoicePace? pace,
    double Function()? clock,
  }) : plan =
           plan ??
           _core.voiceSpeakPlan(
             SpeakFacts(
               lang: lang,
               packVoice: '',
               serverVoice: '',
               platformVoice: voice != null,
               localVoice: local == null ? '' : 'june-pocket@1',
               localFacts: null,
             ),
           ),
       _pack = pack ?? VoicePack.empty,
       _pace = pace ?? VoicePace(),
       _now = clock ?? miraWall;

  final CorePort _core;
  final String lang;

  /// The call's plan: its one voice and its sources.
  final SpeakPlan plan;

  /// The platform voice, where the device has one.
  final Voice? voice;

  /// The player for exact speech, where the device has one.
  final Player? player;

  /// The on-device engine (June), where the plan may choose `local` —
  /// null without it; the core never sends a marked line here.
  final LocalVoicePort? local;

  /// Runs once, at dispose: the speech layer releases the engine a
  /// memory-pressure event freed when this speaker was its last user.
  /// Nulled as it runs — a double-dispose frees nothing twice.
  VoidCallback? onDispose;
  final VoicePack _pack;
  final VoicePace _pace;
  final double Function() _now;

  final _lines = <_Line>[];

  /// Serializes the on-device engine's `speak` calls: the binding
  /// serializes them on a mutex anyway, but a mutex is not FIFO —
  /// ordering them here keeps the sentences in order, keeps at most one
  /// generation outstanding (sentence n+1's call starts when n's
  /// returns — one call at a time, in order; on a fast device that can
  /// run several sentences ahead of the one playing), and lets `stop`
  /// end the whole turn, not only the running chunk.
  late final _LocalQueue? _localQueue = local == null ? null : _LocalQueue(local!);

  /// Lines handed to the voice or the player whose sound has not ended.
  final _voicing = <_Line>{};
  final _taps = <SpeakerTap>[];
  LipsyncFrame? _frame;
  _Line? _shown;
  Timer? _poll;
  bool _pulled = false;
  bool _disposed = false;

  /// Captions only: the plan has no voice for her ordinary lines.
  bool get silent => !plan.sources.any((s) => s != SpeakSource.captions);

  /// A line is said or waiting to be.
  bool get speaking => _lines.isNotEmpty;

  /// The sentence on screen: the one being said, then the last one said.
  String caption = '';

  /// How much of [caption] has been said, in UTF-16 units.
  int chars = 0;

  /// The whole line for a screen reader, set once as each line starts.
  String announced = '';

  /// Lines started so far.
  int started = 0;

  /// Where each line said so far was spoken, in order: the core's choice,
  /// then `captions` for one that failed.
  final sources = <SpeakSource>[];

  /// Says [text]; [onStart] and [onEnd] as `Voice.say`'s (each once; an
  /// interrupted line, and one whose voice failed, ends unfinished).
  /// [safety]: a sentence of a safety reply (the call's `speak` action
  /// says), which the core never puts in a generated voice.
  void say(
    String text, {
    bool safety = false,
    String? serverText,
    String? trustedTextId,
    VoidCallback? onStart,
    required void Function(bool finished) onEnd,
  }) {
    if (_disposed) return;
    final source = _sourceOf(text, safety: safety);
    final line = _Line(
      text,
      source,
      _machine(text, source),
      onStart,
      onEnd,
      sources.length,
      safety,
      serverText: serverText,
      trustedTextId: trustedTextId,
    );
    _lines.add(line);
    sources.add(source);
    if (line.exact) unawaited(_fetch(line));
    _advance();
    // The first line's clock starts now (a silent one shows 50 ms on).
    if (identical(_lines.first, line)) _pull();
    _poll ??= Timer.periodic(const Duration(milliseconds: 50), (_) => _tick());
  }

  /// Stops at once: every line ends unfinished, the caption shows the
  /// whole sentence, and the voice and the player fall silent.
  void stop() {
    final lines = List.of(_lines);
    _lines.clear();
    for (final l in lines) {
      l.done = true;
      l.cancelTimers();
      l.parts?.cancel();
      l.machine.stop();
    }
    // After the lines are done, so the sound's own late end changes nothing.
    _silence();
    // The engine's queue ends this turn first, so nothing not yet
    // issued is ever issued; then cancel() moves the engine epoch, so
    // what was issued — the running chunk and any call still waiting on
    // the binding's lock — fails cancelled without spending CPU on a
    // turn that ended. The queue itself lives on: the next say() is a
    // new turn.
    _localQueue?.end();
    local?.cancel();
    if (lines.isEmpty) return;
    _quiet();
    _frame = null;
    for (final t in _taps) {
      t._end(ok: false);
    }
    if (_shown != null) chars = caption.length;
    _notify();
    for (final l in lines) {
      l.onEnd(false);
    }
  }

  /// A figure's own view of the voice (each figure hears every event).
  SpeakerTap tap() {
    final t = SpeakerTap._(this);
    _taps.add(t);
    return t;
  }

  void untap(SpeakerTap t) => _taps.remove(t);

  @override
  void dispose() {
    _disposed = true;
    for (final l in _lines) {
      l.done = true;
      l.cancelTimers();
      l.parts?.cancel();
    }
    _localQueue?.kill();
    local?.cancel();
    _silence();
    _quiet();
    _lines.clear();
    onDispose?.call();
    onDispose = null; // runs once — a double-dispose frees nothing twice
    super.dispose();
  }

  // ── where a line is spoken ─────────────────────────────────────────────

  /// The core's choice for [text]; what this device cannot do finishes in
  /// captions, never in another voice. One voice per call (ADR-0004):
  /// a line the local engine's own budget gate refuses *before* the
  /// model runs is a line June can't say — captions, like any line that
  /// fails, never a mid-call switch to the platform voice (founder,
  /// 2026-11-14).
  SpeakSource _sourceOf(String text, {required bool safety}) {
    final s = _core.voiceLineSource(plan, text, _pack.keys(lang), isSafety: safety);
    return switch (s) {
      SpeakSource.platform when voice == null => SpeakSource.captions,
      SpeakSource.recorded || SpeakSource.server when player == null => SpeakSource.captions,
      // June on the device speaks through the same exact path; without
      // the engine or the player she stays captions — never the server.
      SpeakSource.local when local == null || player == null => SpeakSource.captions,
      // Over the primed KV budget: the engine would fail the line
      // `model` mid-call — asked up front so it ends in captions like
      // any line June can't say.
      SpeakSource.local when !local!.fits(text) => SpeakSource.captions,
      SpeakSource.local => SpeakSource.local,
      _ => s,
    };
  }

  LipsyncMachine _machine(String text, SpeakSource source) => _core.newLipsyncLine(
    caption: text,
    lang: lang,
    pace: _pace.k,
    silent: source == SpeakSource.captions,
    exact:
        source == SpeakSource.recorded ||
        source == SpeakSource.server ||
        source == SpeakSource.local,
  );

  // ── exact speech: parts, the player and the deadlines ────────────────

  /// Asks for the line's parts: the pack's recording, or June on the
  /// server. A failure finishes the line in captions.
  Future<void> _fetch(_Line l) async {
    try {
      final SpeechParts parts;
      if (l.source == SpeakSource.recorded) {
        final entry = _pack.line(lang, l.text, key: _core.lipsyncLineKey);
        if (entry == null) throw StateError('The line is not in the pack.');
        final wav = await _pack.audio(entry);
        if (l.over) return;
        parts = await _core.recordedSpeech(voice: plan.packVoice, track: entry.track, wav: wav);
      } else if (l.source == SpeakSource.local) {
        // June on the device: one call per sentence through the queue —
        // at most one generation outstanding, one call at a time, in
        // order. Her mark goes to the engine — it refuses a safety line
        // even if one were ever routed here.
        parts = _LocalParts(_localQueue!, l.text, lang, l.said, l.safety);
      } else {
        parts = await _core.serverSpeech(
          text: l.serverText ?? l.text,
          lang: lang,
          voice: plan.voice,
          trustedTextId: l.trustedTextId,
        );
      }
      if (l.over) return;
      l.parts = parts;
      await _drain(l);
    } on Object {
      _fail(l);
    }
  }

  /// Takes every part that is ready (the stream is a pull, each part
  /// measured by the core off the UI isolate); one pull at a time per line.
  Future<void> _drain(_Line l) async {
    final parts = l.parts;
    if (parts == null || l.over || l.fetched || l.draining) return;
    l.draining = true;
    try {
      for (var p = await parts.next(); p != null; p = await parts.next()) {
        if (l.over) return;
        l.ready.add(p);
        _feed(l);
      }
    } on Object {
      _fail(l);
      return;
    } finally {
      l.draining = false;
    }
    if (l.over) return;
    if (parts.over) l.fetched = true;
    _feed(l);
  }

  /// Gives the player what it has not had, and her lips what the player
  /// has (once it is heard); says when no more will come.
  void _feed(_Line l) {
    final out = l.out;
    if (out == null || l.over) return;
    while (l.played < l.ready.length) {
      final p = l.ready[l.played++];
      l.starts.add(l.scheduled);
      l.scheduled += p.pcm.length / 2 / p.sampleRate;
      out.add(p.pcm, p.sampleRate);
    }
    if (l.voiced) {
      while (l.lips < l.played) {
        final p = l.ready[l.lips];
        l.machine.addPart(p.track, l.starts[l.lips] + p.skew, p.index);
        l.lips++;
      }
    }
    if (l.fetched && l.played == l.ready.length) {
      if (!out.completed) out.complete();
      if (l.voiced && l.lips == l.played) l.machine.setComplete();
    }
  }

  void _soundStarted(_Line l) {
    if (l.over) return;
    l.voiced = true;
    l.soundTimer?.cancel();
    _feed(l);
    if (identical(_lines.firstOrNull, l)) _pull();
    _started(l);
  }

  void _played(_Line l, bool finished) {
    _voicing.remove(l);
    if (l.over) return;
    if (!finished || !l.voiced) {
      // Cut short by the player, or over with nothing heard.
      _fail(l);
      return;
    }
    l.playedOut = true;
    l.voiceFinished = true;
    if (identical(_lines.firstOrNull, l)) _pull();
    _finish(l, true);
  }

  /// The player ran dry inside an exact line: the next part has
  /// [partGrace] to come.
  void _watchParts(_Line l) {
    final out = l.out;
    if (out == null || !l.voiced || l.playedOut || l.over) return;
    final waiting = !(l.fetched && l.played == l.ready.length);
    final dry = waiting && out.heard >= out.queued - 0.02;
    if (!dry) {
      l.lateTimer?.cancel();
      l.lateTimer = null;
    } else {
      l.lateTimer ??= Timer(partGrace, () => _fail(l));
    }
  }

  /// An exact line that failed finishes in captions: its sound stops, and
  /// the rest of its caption runs silently (what was said stays said).
  void _fail(_Line l) {
    if (l.over || !l.exact) return;
    l.failed = true;
    l.cancelTimers();
    l.parts?.cancel();
    _voicing.remove(l);
    l.out?.cancel();
    l.source = SpeakSource.captions;
    sources[l.said] = SpeakSource.captions;
    l.machine = _machine(l.text, SpeakSource.captions);
    l.lipsOver = false;
    if (identical(_lines.firstOrNull, l)) _pull();
    _notify();
  }

  // ── handing lines to their sound ─────────────────────────────────────

  /// Hands lines to their sound in order: a platform line goes to the
  /// voice's own queue behind other platform lines; an exact line goes to
  /// the player at its turn; a captions line needs nothing.
  void _advance() {
    for (var i = 0; i < _lines.length; i++) {
      final l = _lines[i];
      if (l.handed) continue;
      final ahead = _lines.take(i);
      final turn = i == 0 || (l.sound == _Out.voice && ahead.every((p) => p.sound == _Out.voice));
      if (!turn) break;
      _hand(l);
    }
  }

  void _hand(_Line l) {
    l.handed = true;
    switch (l.sound) {
      case _Out.voice:
        _voicing.add(l);
        unawaited(
          voice!.say(
            l.machine.spokenForm(),
            lang,
            onStart: () => _voiceStarted(l),
            onWord: (start) => _word(l, start),
            onEnd: (finished) => _voiceEnded(l, finished),
          ),
        );
      case _Out.player:
        _voicing.add(l);
        l.out = player!.open(onStart: () => _soundStarted(l), onEnd: (f) => _played(l, f));
        l.soundTimer = Timer(soundDeadline, () {
          if (!l.voiced) _fail(l);
        });
        _feed(l);
      case _Out.none:
        break;
    }
  }

  /// Stops the voice and the player if anything handed to them may still
  /// be sounding.
  void _silence() {
    if (_voicing.isEmpty) return;
    final toVoice = _voicing.any((l) => l.sound == _Out.voice);
    final toPlayer = _voicing.any((l) => l.sound == _Out.player);
    _voicing.clear();
    if (toVoice) unawaited(voice?.stop());
    if (toPlayer) unawaited(player?.stop());
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  void _quiet() {
    _poll?.cancel();
    _poll = null;
  }

  // ── the platform voice ───────────────────────────────────────────────

  void _voiceStarted(_Line l) {
    if (l.over) return;
    l.voiced = true;
    l.machine.onVoiceStart(_now());
    if (identical(_lines.firstOrNull, l)) _pull();
    _started(l);
  }

  void _word(_Line l, int start) {
    if (l.over) return;
    l.machine.onWord(start, _now());
    if (identical(_lines.firstOrNull, l)) _pull();
  }

  void _voiceEnded(_Line l, bool finished) {
    _voicing.remove(l);
    if (l.over) return;
    l.machine.onVoiceEnd(_now(), finished: finished);
    // The voice says whether it finished, not the line.
    l.voiceFinished = finished;
    // Its last frame ends it (and teaches the pace).
    if (identical(_lines.firstOrNull, l)) _pull();
    _finish(l, finished);
  }

  // ── frames ───────────────────────────────────────────────────────────

  /// Between frames her figure draws: keeps the clock going for the
  /// captions (and runs a silent line to its end), takes parts as they
  /// arrive, and watches the player.
  void _tick() {
    if (_lines.isEmpty) {
      _quiet();
      return;
    }
    for (final l in List.of(_lines)) {
      if (l.exact) unawaited(_drain(l));
    }
    final head = _lines.firstOrNull;
    if (head != null && head.exact) _watchParts(head);
    if (!_pulled) _pull();
    _pulled = false;
  }

  /// One frame of the line being said, shared by every figure.
  void _pull() {
    _pulled = true;
    final head = _lines.firstOrNull;
    if (head == null || head.lipsOver) {
      _frame = null;
      return;
    }
    final f = head.exact
        ? head.machine.frameHeard(head.playedOut ? _playedOut : (head.out?.heard ?? 0))
        : head.machine.frame(_now());
    _frame = f;
    for (final t in _taps) {
      t._add(f);
    }
    if (f.started) _started(head);
    var changed = false;
    if (!identical(_shown, head) && (head.voiced || head.begun)) {
      _show(head);
      changed = true;
    }
    if (identical(_shown, head) && f.chars > chars) {
      chars = f.chars.clamp(0, caption.length);
      changed = true;
    }
    if (f.ended && _voicing.contains(head) && !head.done) {
      _lipsDone(head);
    } else if (f.ended) {
      _finish(head, head.voiceFinished ?? f.ok);
    } else if (changed) {
      _notify();
    }
  }

  /// Her lips stopped (the core gave up on the voice, or the sound runs
  /// on past its track) but the sound has not said it ended: the caption
  /// shows the whole line, and the line waits for the sound, at most
  /// [voiceGrace].
  void _lipsDone(_Line l) {
    l.lipsOver = true;
    if (!identical(_shown, l)) _show(l);
    chars = caption.length;
    _frame = null;
    _notify();
    l.grace = Timer(voiceGrace, () {
      if (!l.done) stop();
    });
  }

  void _started(_Line l) {
    if (l.begun) return;
    l.begun = true;
    l.onStart?.call();
  }

  void _show(_Line l) {
    _shown = l;
    caption = l.text;
    chars = 0;
    announced = l.text;
    started++;
  }

  void _finish(_Line l, bool finished) {
    if (l.done) return;
    l.done = true;
    l.cancelTimers();
    final head = identical(_lines.firstOrNull, l);
    _lines.remove(l);
    // The pace is the platform voice's: learned only when it spoke.
    if (l.source == SpeakSource.platform && l.voiced) _pace.k = l.machine.learnedPace();
    if (head) {
      if (!identical(_shown, l)) _show(l);
      chars = caption.length;
      _frame = null;
    }
    if (_lines.isEmpty) _quiet();
    _advance();
    _notify();
    // A line whose voice failed (finished in captions) ends unfinished,
    // whatever its captions did: the call notes that her voice could not
    // play.
    l.onEnd(finished && !l.failed);
  }
}

/// One figure's reading of a [MiraSpeaker]: her mouth from the line being
/// said, and the line's events since this figure last looked.
class SpeakerTap implements MiraVoiceSource {
  SpeakerTap._(this._speaker);
  final MiraSpeaker _speaker;

  bool _startedLine = false, _ended = false, _ok = false;
  int _sentences = 0;

  void _add(LipsyncFrame f) {
    _startedLine |= f.started;
    _sentences += f.sentences;
    if (f.ended) _end(ok: f.ok);
  }

  void _end({required bool ok}) {
    _ended = true;
    _ok = ok;
  }

  /// Forgets what happened (her turn is over).
  void clear() {
    _startedLine = _ended = _ok = false;
    _sentences = 0;
  }

  @override
  VoiceFrame sample() {
    _speaker._pull();
    final f = _speaker._frame;
    final out = VoiceFrame(
      active: f?.active ?? false,
      loading: f?.loading ?? false,
      exact: f?.exact ?? false,
      open: f?.open ?? 0,
      wide: f?.wide ?? 0,
      tuck: f?.tuck ?? 0,
      tongue: f?.tongue ?? 0,
      accent: f?.accent ?? 0,
      started: _startedLine,
      sentences: _sentences,
      ended: _ended,
      ok: _ok,
    );
    clear();
    return out;
  }
}

/// The error a queued `speak` fails with once `stop` ended the turn.
class _Stopped implements Exception {}

/// The on-device engine's serial queue: one `speak` outstanding at a
/// time, in issue order (the binding's mutex is not FIFO, so ordering
/// cannot rest on it). Sentence n+1's generation starts as sentence n's
/// returns — one call at a time, in order. `end` refuses the stopped
/// turn's still-queued sentences before they are ever issued: each
/// task carries the turn epoch it was queued under and checks it before
/// speaking, so a stopped turn's sentence can't leak into the next
/// turn — while a `say` after `stop` simply starts a fresh one.
class _LocalQueue {
  _LocalQueue(this._port);
  final LocalVoicePort _port;
  Future<void> _tail = Future.value();
  int _epoch = 0;
  bool _dead = false;

  /// Speaks [sentence] once every earlier one has returned — the port's
  /// own ordering, not the lock's.
  Future<SpeechPart> speak({
    required String sentence,
    required String lang,
    required int index,
    required bool safety,
  }) {
    if (_dead) return Future.error(_Stopped());
    final turn = _epoch;
    final task = _tail.then((_) {
      // The turn may have ended while this task waited: a stale epoch
      // means this sentence belonged to a turn `stop` already ended.
      if (_dead || turn != _epoch) throw _Stopped();
      return _port.speak(sentence: sentence, lang: lang, index: index, safety: safety);
    });
    _tail = task.then((_) {}, onError: (_) {});
    return task;
  }

  /// Ends the turn: its still-queued sentences are never issued; a
  /// `speak` after this starts a fresh turn. The running one ends by
  /// `cancel`'s engine epoch, not by this.
  void end() {
    _epoch++;
  }

  /// Ends the queue for good (`dispose`): nothing is ever issued again.
  void kill() {
    _dead = true;
    _epoch++;
  }
}

/// A local line's parts: the on-device engine's one call per sentence,
/// pulled through the same stream the exact path drains — issued
/// through [_LocalQueue], so generation runs at most one sentence
/// ahead of the one playing.
class _LocalParts implements SpeechParts {
  _LocalParts(this._queue, this._text, this._lang, this._index, this._safety);
  final _LocalQueue _queue;
  final String _text;
  final String _lang;
  final int _index;
  final bool _safety;
  bool _done = false;

  @override
  Future<SpeechPart?> next() async {
    if (_done) return null;
    _done = true;
    return _queue.speak(sentence: _text, lang: _lang, index: _index, safety: _safety);
  }

  @override
  bool get over => _done;

  @override
  void cancel() => _done = true;
}

class _Line {
  _Line(
    this.text,
    this.source,
    this.machine,
    this.onStart,
    this.onEnd,
    this.said,
    this.safety, {
    this.serverText,
    this.trustedTextId,
  });
  final String text;

  /// The exact generated bytes a server permit binds (markdown included),
  /// when they differ from the spoken caption.
  final String? serverText;

  /// The server-recorded trusted generated text identity for a one-use
  /// speech permit.
  final String? trustedTextId;

  /// The server's mark on the reply it came from — the engine refuses
  /// one even if the core's routing were ever wrong.
  final bool safety;

  /// Its place in [MiraSpeaker.sources].
  final int said;

  /// Where it is spoken; `captions` once an exact line failed.
  SpeakSource source;
  LipsyncMachine machine;
  final VoidCallback? onStart;
  final void Function(bool finished) onEnd;

  bool get exact =>
      source == SpeakSource.recorded || source == SpeakSource.server || source == SpeakSource.local;

  _Out get sound => switch (source) {
    SpeakSource.platform => _Out.voice,
    SpeakSource.recorded || SpeakSource.server || SpeakSource.local => _Out.player,
    _ => _Out.none,
  };

  /// Given to its sound (or, in captions, its turn came).
  bool handed = false;

  /// Its sound started (the voice said so, or the player was heard).
  bool voiced = false;

  /// [onStart] has run.
  bool begun = false;

  /// How the sound said it ended, once it has.
  bool? voiceFinished;

  /// Her lips stopped before the sound said it ended.
  bool lipsOver = false;

  /// Stops the sound if it has not ended [voiceGrace] after her lips.
  Timer? grace;
  bool done = false;

  /// An exact line that finished in captions.
  bool failed = false;

  /// Nothing more is done for its exact sound.
  bool get over => done || failed;

  // The exact path.
  SpeechParts? parts;
  final ready = <SpeechPart>[];

  /// Every part has come.
  bool fetched = false;

  /// A pull from its stream is under way.
  bool draining = false;

  /// Parts given to the player, and to her lips.
  int played = 0;
  int lips = 0;

  /// Each part's start on the line's heard clock (s), and the next one's.
  final starts = <double>[];
  double scheduled = 0;
  PlayerLine? out;

  /// The player has played the whole line.
  bool playedOut = false;
  Timer? soundTimer;
  Timer? lateTimer;

  void cancelTimers() {
    grace?.cancel();
    soundTimer?.cancel();
    lateTimer?.cancel();
    soundTimer = lateTimer = null;
  }
}
