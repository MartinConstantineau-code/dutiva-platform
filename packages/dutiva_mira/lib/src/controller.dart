/// What the app tells the figure: the prototype's calls (speech stays with
/// the app), and the voice speaking for her.
library;

import 'package:flutter/foundation.dart';

import 'names.dart';
import 'rig/rig.dart';
import 'rig/tables.dart';
import 'voice.dart';

/// Drives one or more [MiraFigure]s. Any call at any time eases her from
/// wherever she is (or lands at once under reduced motion); calls never
/// queue and unknown names are the caller's to drop
/// ([MiraExpression.tryParse]).
class MiraController extends ChangeNotifier {
  MiraController({
    this._expression = MiraExpression.neutral,
    this._gesture = MiraGesture.rest,
    this._pose = MiraPose.crossed,
    this._view = MiraView.half,
  });

  MiraExpression _expression;
  MiraGesture _gesture;
  MiraPose _pose;
  MiraView _view;
  MiraVoiceSource? _voice;
  int _serial = 0, _gestureSerial = 0, _exprSerial = 0, _voiceSerial = 0;
  Duration? _sampledAt;
  VoiceFrame? _sample;

  MiraExpression get expression => _expression;
  MiraGesture get gesture => _gesture;
  MiraPose get pose => _pose;
  MiraView get view => _view;

  /// Her face, and the gesture that comes with it (thinking: a hand to her
  /// chin; empathy: a hand on her heart; joy: both hands open; neutral,
  /// listening and calm: hands at rest; smile keeps the gesture).
  void setExpr(MiraExpression e) {
    _expression = e;
    _exprSerial = ++_serial;
    final g = miraExpressionGesture[e];
    if (g != null) {
      _gesture = g;
      _gestureSerial = _serial;
    }
    notifyListeners();
  }

  /// Her hands. While she speaks they also move on by themselves: at the
  /// voice's start and at each sentence end.
  void setGesture(MiraGesture g) {
    _gesture = g;
    _gestureSerial = ++_serial;
    notifyListeners();
  }

  /// How she sits; choosing a pose while she stands sits her down.
  void setPose(MiraPose p) {
    _pose = p;
    if (_view == MiraView.standing) _view = MiraView.seated;
    notifyListeners();
  }

  void setView(MiraView v) {
    _view = v;
    notifyListeners();
  }

  /// The voice speaking for her: set while a line (or a turn of lines) is
  /// in flight, null when she is silent. Setting it starts her turn (her
  /// expression lets go of her mouth, her head moves with the words);
  /// clearing it ends the turn and her hands go back to rest.
  MiraVoiceSource? get voice => _voice;
  set voice(MiraVoiceSource? v) {
    if (identical(v, _voice)) return;
    _voice = v;
    _voiceSerial = ++_serial;
    _sampledAt = null;
    _sample = null;
    notifyListeners();
  }
}

/// Applies a controller's calls to one rig, in the order they were made.
class MiraDriver {
  MiraDriver(this.rig, MiraController c) : _voice = c._voice, _seen = c._serial {
    if (c._voice != null) rig.lineBegan();
  }

  final MiraRig rig;
  MiraVoiceSource? _voice;
  int _seen;

  /// Brings the rig up to date with [c].
  void sync(MiraController c) {
    final voiceChanged = !identical(c._voice, _voice);
    void voice() {
      if (!voiceChanged) return;
      if (_voice != null) rig.lineFinished();
      _voice = c._voice;
      if (_voice != null) rig.lineBegan();
    }

    void calls() {
      if (c._exprSerial > _seen) rig.setExpr(c._expression);
      if (c._gestureSerial > _seen) rig.setGesture(c._gesture);
    }

    if (c._voiceSerial > c._gestureSerial) {
      calls();
      voice();
    } else {
      voice();
      calls();
    }
    if (rig.pose != c._pose) rig.setPose(c._pose);
    rig.setView(c._view);
    _seen = c._serial;
  }

  /// The voice's frame for the frame stamped [at]: sampled once per frame,
  /// however many figures share the controller (null: no voice).
  VoiceFrame? sample(MiraController c, Duration at) {
    final v = c._voice;
    if (v == null) return null;
    if (c._sampledAt != at || c._sample == null) {
      c._sample = v.sample();
      c._sampledAt = at;
    }
    return c._sample;
  }

  /// A new controller: take its state as it is.
  void reset(MiraController c) {
    // Another voice is another turn, even when both controllers have one.
    if (!identical(_voice, c._voice)) {
      if (_voice != null) rig.lineFinished();
      if (c._voice != null) rig.lineBegan();
    }
    _voice = c._voice;
    rig
      ..setExpr(c._expression)
      ..setGesture(c._gesture)
      ..setPose(c._pose)
      ..setView(c._view);
    _seen = c._serial;
  }
}
