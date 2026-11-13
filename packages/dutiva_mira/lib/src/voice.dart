/// What the figure reads from the voice each frame.
library;

import 'package:flutter/foundation.dart' show immutable;

/// One frame of the voice that speaks for her, as the core's lipsync line
/// gives it (`LipsyncFrame`): her mouth already blended and slewed, and the
/// events since the previous frame.
@immutable
class VoiceFrame {
  const VoiceFrame({
    this.active = false,
    this.loading = false,
    this.exact = false,
    this.open = 0,
    this.wide = 0,
    this.tuck = 0,
    this.tongue = 0,
    this.accent = 0,
    this.started = false,
    this.sentences = 0,
    this.ended = false,
    this.ok = false,
  });

  /// No line in flight: the mouth at rest.
  static const idle = VoiceFrame();

  /// A line is in flight (loading or sounding).
  final bool active;

  /// In flight, no sound yet (captions only; the figure does not read it).
  final bool loading;

  /// The mouth comes from exact timing (a recorded or server voice) rather
  /// than an estimate (the device voice): used as it is, not smoothed.
  final bool exact;

  /// Mouth channels: opening 0..1, width -1 (rounded) to 1 (spread), the
  /// lower lip tucked under the teeth (f, v) and the tongue tip (th, l),
  /// each 0..1. All 0 while idle or loading.
  final double open, wide, tuck, tongue;

  /// Emphasis 0..1, peaking as a stressed word begins (exact voices only).
  final double accent;

  /// The voice started since the previous frame: her hands start to move.
  final bool started;

  /// Sentences that ended inside the line since the previous frame: her
  /// hands move on, and she may blink.
  final int sentences;

  /// The line ended since the previous frame ([ok]: it ran its course).
  /// While her controller keeps its voice, the figure takes this as the end
  /// of a sentence (the next line's start moves her hands on); clearing
  /// `MiraController.voice` ends her turn.
  final bool ended, ok;

  @override
  bool operator ==(Object other) =>
      other is VoiceFrame &&
      other.active == active &&
      other.loading == loading &&
      other.exact == exact &&
      other.open == open &&
      other.wide == wide &&
      other.tuck == tuck &&
      other.tongue == tongue &&
      other.accent == accent &&
      other.started == started &&
      other.sentences == sentences &&
      other.ended == ended &&
      other.ok == ok;

  @override
  int get hashCode => Object.hash(
    active,
    loading,
    exact,
    open,
    wide,
    tuck,
    tongue,
    accent,
    started,
    sentences,
    ended,
    ok,
  );

  @override
  String toString() =>
      'VoiceFrame(active: $active, loading: $loading, exact: $exact, open: $open, '
      'wide: $wide, tuck: $tuck, tongue: $tongue, accent: $accent, started: $started, '
      'sentences: $sentences, ended: $ended, ok: $ok)';
}

/// The voice speaking for her: the figure calls [sample] once per frame it
/// draws (not while it is hidden), and only while it is set on her
/// controller.
abstract interface class MiraVoiceSource {
  VoiceFrame sample();
}
