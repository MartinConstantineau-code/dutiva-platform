/// Mira's rig: the prototype's frame loop (avatar/rig.js `frame()`), with
/// everything it keeps from frame to frame, writing each frame into a
/// [MiraRigOutput] the art painter draws.
library;

import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' show Rect;

import '../../art.dart';
import '../names.dart';
import '../voice.dart';
import 'face.dart';
import 'js.dart';
import 'limbs.dart';
import 'out.dart';
import 'tables.dart';

const _rad = math.pi / 180;

/// The figure's state and its frame step. Pure Dart over `dart:ui` paths:
/// the clock ([tick]'s `t`, seconds, monotonic) and the random source are
/// injected, so a run can be replayed exactly.
class MiraRig {
  MiraRig({
    required double t,
    this._expression = MiraExpression.neutral,
    this._gesture = MiraGesture.rest,
    this._pose = MiraPose.crossed,
    this._view = MiraView.half,
    double Function()? random,
    this.snapFirst = true,
    bool svg = false,
    bool fromNeutral = false,
  }) : _random = random ?? math.Random().nextDouble,
       out = MiraRigOutput(svg: svg),
       _camW = miraViews[_view]!.w,
       _camY0 = miraViews[_view]!.y0,
       _camY1 = miraViews[_view]!.y1,
       _last = t,
       _blinkAt = t + 2.5,
       _sacAt = t + 1.5 {
    _cur.setAll(0, miraExpressions[fromNeutral ? MiraExpression.neutral : _expression]!);
    _tgt.setAll(0, miraExpressions[_expression]!);
  }

  /// What the painter draws, rewritten by each [tick].
  final MiraRigOutput out;

  /// The first frame lands on the targets instead of easing in from rest.
  final bool snapFirst;

  /// Reduced motion (the app's rule): blinks kept and the mouth follows the
  /// voice; breath held at half, no idle sway, no glances, no talking hands,
  /// wave, nod or emphasis, and every change of expression, gesture, pose,
  /// view or framing lands at once.
  bool reduceMotion = false;

  final double Function() _random;
  final _cur = Float64List(Ch.count), _tgt = Float64List(Ch.count);
  MiraExpression _expression;
  MiraGesture _gesture;
  MiraPose _pose;
  MiraView _view;
  final _armL = Float64List.fromList(restArms.l), _armR = Float64List.fromList(restArms.r);
  final _legL = LegState(legPoses['crossed']!.l), _legR = LegState(legPoses['crossed']!.r);
  final _handL = HandCache(), _handR = HandCache();
  double _camW, _camY0, _camY1;
  double _stand = 0, _s = 1, _eyeF = 1;
  // The free rectangle now (eased) and its target, as left, top, width,
  // height (kept apart: a Rect's width is right - left, not the stored value).
  final _free = Float64List.fromList([0, 70, 0, 400]),
      _freeT = Float64List.fromList([0, 70, 0, 400]);
  bool _hasFree = false;
  // The stage's own height (null: not given, and any small free height
  // reads as a keyboard, as on the prototype's page).
  double? _stageH;
  double _last, _blinkAt, _sacAt;
  double _blinkS = -1, _sacX = 0, _sacY = 0, _nodAt = -99;
  double _mo = 0, _mw = 0, _mt = 0, _mg = 0, _talk = 0, _breath = 0, _hairLag = 0;
  bool _exact = false;
  bool _speech = false, _begun = false, _pendingSentence = false;
  int _ci = 0;
  double _jawWas = -1;
  bool _ticked = false;
  List<double>? _eyeIn, _mouthIn, _armInL, _armInR;

  MiraExpression get expression => _expression;
  MiraGesture get gesture => _gesture;
  MiraPose get pose => _pose;
  MiraView get view => _view;

  /// A line is in flight (from [lineBegan] to [lineFinished]).
  bool get speaking => _speech;

  /// Pixels per canvas unit at the current framing.
  double get scale => _s;

  /// Eases her face to [e] and brings its gesture, if it has one.
  void setExpr(MiraExpression e) {
    _expression = e;
    _tgt.setAll(0, miraExpressions[e]!);
    final g = miraExpressionGesture[e];
    if (g != null) setGesture(g);
  }

  void setGesture(MiraGesture g) => _gesture = g;

  /// A seated pose; it sits her down if she stands.
  void setPose(MiraPose p) {
    _pose = p;
    if (_view == MiraView.standing) setView(MiraView.seated);
  }

  void setView(MiraView v) => _view = v;

  /// A line starts (before its sound): the expression starts to let go of
  /// her mouth and her head moves with the words.
  void lineBegan() {
    if (_speech) lineFinished();
    _speech = true;
    _begun = false;
    _pendingSentence = false;
  }

  /// Her turn ends (the line ran out, was stopped or replaced): hands rest.
  void lineFinished() {
    if (!_speech) return;
    _speech = false;
    _begun = false;
    _pendingSentence = false;
    setGesture(MiraGesture.rest);
  }

  /// The next frame lands on the targets, as the first one does (when she
  /// is shown again after being hidden).
  void resnap() => _ticked = false;

  /// One short nod, starting at [t].
  void nod(double t) => _nodAt = t;

  /// The rectangle she is framed in (the stage's own coordinates, logical
  /// pixels): eased toward, or set at once with [snap] (and always under
  /// reduced motion). An empty rectangle keeps the last framing. [stage]
  /// is the stage's own height: given, the keyboard close-up needs the
  /// insets to have taken much of it, so a small figure keeps its view.
  void setFree(Rect free, {bool snap = false, double? stage}) {
    if (!(free.width > 0) || !(free.height >= 1)) return;
    _stageH = stage;
    _freeT.setAll(0, [free.left, free.top, free.width, free.height]);
    if (snap || reduceMotion || !_hasFree) _free.setAll(0, _freeT);
    _hasFree = true;
    _applyCam();
  }

  /// The camera: canvas units to the stage's logical pixels.
  MiraAffine get camera {
    final hh = _camY1 - _camY0;
    final s = math.min(_free[3] / hh, _free[2] / _camW);
    return MiraAffine(
      s,
      0,
      0,
      s,
      _free[0] + (_free[2] - 600 * s) / 2,
      _free[1] + (_free[3] - hh * s) / 2 - _camY0 * s,
    );
  }

  void _applyCam() {
    final hh = _camY1 - _camY0;
    final s = _s = math.min(_free[3] / hh, _free[2] / _camW);
    if (out.svg) {
      final left = _free[0] + (_free[2] - 600 * s) / 2;
      final top = _free[1] + (_free[3] - hh * s) / 2 - _camY0 * s;
      final style =
          '${jsNumber(600 * s)}px ${jsNumber(800 * s)}px ${jsNumber(left)}px ${jsNumber(top)}px';
      out
        ..attr('bg.style', style)
        ..attr('art.style', style);
    }
  }

  /// Her hands move on with the next sentence (never under reduced
  /// motion: she holds still).
  void _cycle() {
    if (reduceMotion) return;
    final cy = speakingCycles[_expression] ?? speakingCycle;
    setGesture(cy[_ci++ % cy.length]);
  }

  void _blinkSoon(double t) {
    if (_blinkS < 0 && _random() < .45) _blinkAt = math.min(_blinkAt, t + .1);
  }

  /// One frame at time [t] (seconds), with the voice's [v] (null: no voice
  /// is set; the mouth rests). With [still], a still picture at the
  /// targets: no blink, no sway, no random draw. Returns whether anything
  /// the painter reads changed.
  bool tick(double t, VoiceFrame? v, {bool still = false}) {
    final version = out.version;
    final first = !_ticked;
    _ticked = true;
    final reduce = reduceMotion || still;
    final snap = still || (first && snapFirst);
    final dt = clamp(t - _last, 0, .05);
    _last = t;
    double k(double rate) => snap ? 1 : easeK(dt, rate);
    double kSet(double rate) => snap || reduce ? 1 : easeK(dt, rate);

    // The voice and its events (in the prototype they fire inside the
    // engine's update, before anything else in the frame).
    final voice = v ?? VoiceFrame(exact: _exact);
    if (v != null) {
      if (v.started) _voiceStarted();
      for (var i = 0; i < v.sentences; i++) {
        if (_speech) _cycle();
        _blinkSoon(t);
      }
      if (v.ended && _speech) {
        _blinkSoon(t);
        _pendingSentence = true;
      }
    }
    _exact = voice.exact;
    final vo = voice.open, vw = voice.wide, vt = voice.tuck, vg = voice.tongue;

    final kx = kSet(Rate.expression);
    for (var i = 0; i < Ch.count; i++) {
      _cur[i] = _ease(_cur[i], _tgt[i], kx);
    }
    if (voice.active && voice.exact) {
      _mo = vo;
      _mw = vw;
      _mt = vt;
      _mg = vg;
    } else {
      final km = k(Rate.mouth);
      _mo = _ease(_mo, vo, km);
      _mw = _ease(_mw, vw, km);
      _mt = _ease(_mt, vt, km);
      _mg = _ease(_mg, vg, km);
    }
    final acc = voice.active && voice.exact ? voice.accent : 0.0;

    // Blinks and glances.
    var bl = 0.0;
    if (!still) {
      if (_blinkS < 0 && t > _blinkAt) _blinkS = t;
      if (_blinkS >= 0) {
        final bt = t - _blinkS;
        bl = bt < .07 ? bt / .07 : math.max(0.0, 1 - (bt - .07) / .12);
        if (bt > .19) {
          _blinkS = -1;
          bl = 0;
          _blinkAt = t + (_random() < .16 ? .14 : 2 + _random() * 3.8);
        }
      }
    }
    if (reduce) {
      // Reduced motion: she holds still and only her mouth moves (and she
      // blinks); her gaze rests where her expression puts it, no glances.
      _sacX = 0;
      _sacY = 0;
    } else if (t > _sacAt) {
      _sacAt = t + 1.1 + _random() * 2.6;
      final big = _random() < .25;
      _sacX = (_random() - .5) * (big ? .5 : .14);
      _sacY = (_random() - .5) * (big ? .3 : .1);
    }
    const fx = 0.0, fy = 0.0; // no pointer following in the app
    final gx = clamp(fx * .8 + _sacX + _cur[Ch.gx], -1, 1);
    final gy = clamp(fy * .6 + _sacY + _cur[Ch.gy], -1, 1);
    final open = clamp(_cur[Ch.lid] * (1 - bl) - _cur[Ch.squint] * .16, 0, 1);
    final squint = _cur[Ch.squint];
    if (!_same(_eyeIn, [open, squint, gx, gy])) {
      _eyeIn = [open, squint, gx, gy];
      drawEye(out, EyeParts.left, -1, open, squint, gx, gy);
      drawEye(out, EyeParts.right, 1, open, squint, gx, gy);
    }

    // The jaw follows the voice's opening (not the expression's).
    final drop = jsRound(clamp(_mo, 0, 1) * jawDrop * 10) / 10;
    if (drop != _jawWas) {
      _jawWas = drop;
      drawJaw(out, drop);
    }

    // The expression lets go of the mouth while a line is in flight.
    _talk = _ease(_talk, _speech ? 1 : 0, k(Rate.talk));
    final mOpen = clamp(math.max(_cur[Ch.open] * (1 - .6 * _talk), _mo), 0, 1);
    final mWide = clamp(_cur[Ch.wide] * (1 - .5 * _talk) + _mw * (voice.exact ? 1 : .8), -1, 1);
    final mSmile = _cur[Ch.smile] * (1 - .4 * _mo);
    if (!_same(_mouthIn, [mOpen, mWide, mSmile, _mt, _mg])) {
      _mouthIn = [mOpen, mWide, mSmile, _mt, _mg];
      drawMouth(out, mOpen, mWide, mSmile, _mt, _mg);
    }

    // Brows lift on the stressed words; the cheeks rise with the smile.
    final brow = _cur[Ch.brow] + acc * .16, asym = _cur[Ch.asym], concern = _cur[Ch.concern];
    final byL = 268.5 - brow * 6 - asym * 4.5 + squint * 1.2, rL = -12 * concern + 3 * brow;
    final byR = 268.5 - brow * 6 + squint * 1.2, rR = 12 * concern - 3 * brow;
    out
      ..layer(
        MiraLayer.brL,
        MiraAffine.translate(268, quant(byL, 100)) * MiraAffine.rotate(quant(rL, 100)),
        () => 'translate(268 ${jsFixed(byL, 2)}) rotate(${jsFixed(rL, 2)})',
      )
      ..layer(
        MiraLayer.brR,
        MiraAffine.translate(334, quant(byR, 100)) * MiraAffine.rotate(quant(rR, 100)),
        () => 'translate(334 ${jsFixed(byR, 2)}) rotate(${jsFixed(rR, 2)})',
      );
    final blush = -_cur[Ch.smile] * 3.5;
    out.layer(
      MiraLayer.blush,
      MiraAffine.translate(0, quant(blush, 100)),
      () => 'translate(0 ${jsFixed(blush, 2)})',
    );

    // Breath and head.
    if (reduce) {
      _breath = .5;
    } else {
      final auto = .5 + .5 * math.sin(t * 1.4);
      _breath = _ease(_breath, auto, k(Rate.breath));
    }
    const amp = 1.0;
    final sw = reduce ? 0.0 : 1.0;
    var nod = 0.0;
    final na = t - _nodAt;
    if (na < 1 && !reduce) nod = math.sin(na * 10) * 1 * (1 - na);
    final emph = _speech && !reduce
        ? (voice.exact ? acc * .5 : math.sin(t * 5) * .18 * (.4 + _mo))
        : 0.0;
    final yaw = -.9 + fx * .7 + sw * math.sin(t * .5) * .18;
    final pitch =
        fy * .8 +
        nod +
        emph +
        sw * math.sin(t * .85) * .1 +
        (_expression == MiraExpression.calm ? .5 : 0);
    final tilt = _cur[Ch.tilt] + sw * math.sin(t * .65) * .8 + yaw * 1.5;
    final by = -3.2 * _breath * amp;
    _hairLag = _ease(_hairLag, tilt, kSet(Rate.hair));
    final sxB = 1 + .006 * _breath * amp, syB = 1 + .008 * _breath * amp;
    _transforms(t, sw, yaw, pitch, tilt, by, sxB, syB);

    // Arms, then hands. Under reduced motion a wave is no wave.
    final g =
        miraGestures[reduceMotion && _gesture == MiraGesture.wave ? MiraGesture.rest : _gesture]!;
    final ka = kSet(Rate.arm);
    for (final (side, p, tg, ix, hand) in [
      (LimbParts.l, _armL, g.l, 0, _handL),
      (LimbParts.r, _armR, g.r, 1, _handR),
    ]) {
      final target = tg ?? (side.left ? restArms.l : restArms.r);
      for (var i = 0; i < 8; i++) {
        p[i] = _ease(p[i], target[i], ka);
      }
      final wag = _gesture == MiraGesture.wave && !side.left && !reduce
          ? math.sin(t * 9) * 14
          : 0.0;
      final idle =
          sw * math.sin(t * .8 + ix * 2) +
          (_speech && tg != null && !reduce ? math.sin(t * 4.3 + ix) * 3 * (.3 + _mo) : 0);
      final input = [...p, _breath, wag, idle, sxB, syB, by];
      if (!_same(side.left ? _armInL : _armInR, input)) {
        if (side.left) {
          _armInL = input;
        } else {
          _armInR = input;
        }
        drawArm(out, side, p, (
          wag: wag,
          idle: idle,
          breath: _breath,
          sxB: sxB,
          syB: syB,
          by: by,
        ), hand);
      }
    }

    // Standing up, and the legs.
    final st = _view == MiraView.standing ? 1.0 : 0.0;
    _stand = _ease(_stand, st, kSet(Rate.stand));
    final rise = -102 * _stand;
    out
      ..layer(
        MiraLayer.fig,
        MiraAffine.translate(0, quant(rise, 100)),
        () => 'translate(0 ${jsFixed(rise, 2)})',
      )
      ..setLayerOpacity(MiraLayer.seatSh, .3 * (1 - _stand), 2);
    final lp = legPoses[st == 1 ? 'standing' : _pose.name]!;
    final kl = kSet(Rate.leg);
    for (final (state, target) in [(_legL, lp.l), (_legR, lp.r)]) {
      for (var i = 0; i < 7; i++) {
        state.q[i] = _ease(state.q[i], target[i], kl);
      }
    }
    drawLeg(out, LimbParts.l, _legL, t, reduce: reduce);
    drawLeg(out, LimbParts.r, _legR, t, reduce: reduce);
    final la = _legL, lb = _legR;
    if (la.changed || lb.changed) {
      out
        ..putPath(MiraSlot.clT, la.th!, la.thSvg)
        ..putPath(MiraSlot.clS, la.sn!, la.snSvg)
        ..putPath(MiraSlot.lsT, lb.th!, lb.thSvg)
        ..putPath(MiraSlot.lsS, lb.sn!, lb.snSvg)
        ..putPath(MiraSlot.cLapL, la.th!, la.thSvg)
        ..putPath(MiraSlot.cLapR, lb.th!, lb.thSvg)
        ..put(
          MiraSlot.gBk,
          out.begin()
            ..m(284, 606, '284 606')
            ..l(316, 606, '316 606')
            ..l(lb.kx - .5 * lb.rk, lb.ky + 6)
            ..l(la.kx + .5 * la.rk, la.ky + 6)
            ..z(),
        )
        ..opacity(MiraSlot.gBk, math.min(la.kf, lb.kf), 2);
    }

    // Framing: toward the view, and toward the room the panels leave; with
    // hardly any height left (a keyboard: the insets took most of the
    // stage), in on her face.
    var tw = miraViews[_view]!.w, ty0 = miraViews[_view]!.y0, ty1 = miraViews[_view]!.y1;
    final keyboard = _freeT[3] < 230 && (_stageH == null || _freeT[3] < .6 * _stageH!);
    if (keyboard && _view != MiraView.close) {
      final up = 102 * _stand;
      final c = miraViews[MiraView.close]!;
      tw = c.w;
      ty0 = c.y0 - up;
      ty1 = c.y1 - up;
    }
    final kc = kSet(Rate.camera);
    final dc = (tw - _camW).abs() + (ty0 - _camY0).abs() + (ty1 - _camY1).abs();
    var df = 0.0;
    for (var i = 0; i < 4; i++) {
      df += (_freeT[i] - _free[i]).abs();
    }
    if (dc > .2 || df > .4) {
      _camW = _ease(_camW, tw, kc);
      _camY0 = _ease(_camY0, ty0, kc);
      _camY1 = _ease(_camY1, ty1, kc);
      for (var i = 0; i < 4; i++) {
        _free[i] = _ease(_free[i], _freeT[i], kc);
      }
      _applyCam();
      out.version++;
    }

    // Her eyes are drawn a little larger when she is small on screen.
    final s = _s == 0 || _s.isNaN ? 1.0 : _s;
    final ef = 1 + .12 * clamp((.76 - s) / .2, 0, 1);
    if ((ef - _eyeF).abs() > .002) {
      _eyeF = ef;
      final lx = .95 * ef, ly = 1.06 * ef;
      out
        ..layer(
          MiraLayer.eyeL,
          const MiraAffine.translate(268.5, 290) *
              MiraAffine.scale(quant(lx, 1000), quant(ly, 1000)),
          () => 'translate(268.5 290) scale(${jsFixed(lx, 3)} ${jsFixed(ly, 3)})',
        )
        ..layer(
          MiraLayer.eyeR,
          const MiraAffine.translate(332.5, 290) * MiraAffine.scale(quant(ly, 1000)),
          () => 'translate(332.5 290) scale(${jsFixed(ly, 3)})',
        );
    }

    // The steam over her mug.
    final so = .5 + .3 * (reduce ? 0.0 : math.sin(t * 1.1));
    final sy = -2 + 2 * (reduce ? 0.0 : math.sin(t * .9));
    out
      ..setLayerOpacity(MiraLayer.steam, so, 2)
      ..layer(
        MiraLayer.steam,
        MiraAffine.translate(0, quant(sy, 100)),
        () => 'translate(0 ${jsFixed(sy, 2)})',
      );
    return out.version != version;
  }

  void _voiceStarted() {
    if (!_speech) return;
    if (_begun) {
      // The next line of the same turn: her hands move on.
      if (_pendingSentence) {
        _pendingSentence = false;
        _cycle();
      }
      return;
    }
    _begun = true;
    // Reduced motion: she holds still, and her hands start nothing.
    if (reduceMotion) return;
    if (_gesture == MiraGesture.rest || _gesture == MiraGesture.chin) {
      setGesture(speakingCycle[_ci++ % speakingCycle.length]);
    }
  }

  void _transforms(
    double t,
    double sw,
    double yaw,
    double pitch,
    double tilt,
    double by,
    double sxB,
    double syB,
  ) {
    final bodyY = by * .5;
    out.layer(
      MiraLayer.body,
      MiraAffine.translate(0, quant(bodyY, 100)) *
          const MiraAffine.translate(300, 618) *
          MiraAffine.scale(quant(sxB, 10000), quant(syB, 10000)) *
          const MiraAffine.translate(-300, -618),
      () =>
          'translate(0 ${jsFixed(bodyY, 2)}) translate(300 618) '
          'scale(${jsFixed(sxB, 4)} ${jsFixed(syB, 4)}) translate(-300 -618)',
    );
    final hx = yaw * 5, hy = by + pitch * 4;
    final head =
        MiraAffine.translate(quant(hx, 100), quant(hy, 100)) *
        MiraAffine.rotate(quant(tilt, 100), 300, 398);
    String headText() =>
        'translate(${jsFixed(hx, 2)} ${jsFixed(hy, 2)}) rotate(${jsFixed(tilt, 2)} 300 398)';
    out
      ..layer(MiraLayer.head, head, headText)
      ..layer(MiraLayer.headB, head, headText);
    final skew = -clamp(math.atan(((yaw + .9) * 4 + .24 * tilt) / 36) / _rad, -9, 9);
    out.layer(
      MiraLayer.neck,
      const MiraAffine.translate(0, 352) *
          MiraAffine.skewX(quant(skew, 100)) *
          const MiraAffine.translate(0, -352),
      () => 'translate(0 352) skewX(${jsFixed(skew, 2)}) translate(0 -352)',
    );
    void shift(MiraLayer l, double x, double y) => out.layer(
      l,
      MiraAffine.translate(quant(x, 100), quant(y, 100)),
      () => 'translate(${jsFixed(x, 2)} ${jsFixed(y, 2)})',
    );
    shift(MiraLayer.feat, yaw * 9, pitch * 6);
    shift(MiraLayer.nose, yaw * 3, pitch * 1.5);
    for (final l in [
      MiraLayer.hairFront,
      MiraLayer.hairSide,
      MiraLayer.hairFrontR,
      MiraLayer.hairPart,
      MiraLayer.hairRclip,
    ]) {
      shift(l, yaw * 4, pitch * 2);
    }
    final bx = -yaw * 4, br = (_hairLag - tilt) * .5;
    out.layer(
      MiraLayer.hairBack,
      MiraAffine.translate(quant(bx, 100), 0) * MiraAffine.rotate(quant(br, 100), 300, 200),
      () => 'translate(${jsFixed(bx, 2)} 0) rotate(${jsFixed(br, 2)} 300 200)',
    );
    if (out.svg) {
      // An empty group in the art; written for parity only.
      out.attr(
        'locks.transform',
        'rotate(${jsFixed((_hairLag - tilt) * .6 - tilt * .5, 2)} 300 300)',
      );
    }
    final plant = sw * math.sin(t * .6) * 1.1;
    out.layer(
      MiraLayer.plant,
      MiraAffine.rotate(quant(plant, 100), 549, 752),
      () => 'rotate(${jsFixed(plant, 2)} 549 752)',
    );
  }

  /// One easing step (`v += (target - v) * k`), landing exactly on the
  /// target when [k] is 1.
  static double _ease(double v, double target, double k) => k == 1 ? target : v + (target - v) * k;

  static bool _same(List<double>? a, List<double> b) {
    if (a == null || a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  /// Parts called directly (for the goldens): the prototype's `eye`,
  /// `mouth`, `jaw`, `drawArm` (with its pose), `drawLeg` (with its pose).
  void debugEye(bool left, double open, double squint, double gx, double gy) =>
      drawEye(out, left ? EyeParts.left : EyeParts.right, left ? -1 : 1, open, squint, gx, gy);

  void debugMouth(double open, double wide, double smile, double tuck, double tongue) =>
      drawMouth(out, open, wide, smile, tuck, tongue);

  void debugJaw(double open) {
    final drop = jsRound(clamp(open, 0, 1) * jawDrop * 10) / 10;
    if (drop == _jawWas) return;
    _jawWas = drop;
    drawJaw(out, drop);
  }

  void debugArm(bool left, List<double> pose, ArmFrame f) {
    final p = left ? _armL : _armR;
    p.setAll(0, pose);
    drawArm(out, left ? LimbParts.l : LimbParts.r, p, f, left ? _handL : _handR);
  }

  LegState debugLeg(bool left, List<double> pose, double t, {bool reduce = false}) {
    final st = left ? _legL : _legR;
    st.q.setAll(0, pose);
    drawLeg(out, left ? LimbParts.l : LimbParts.r, st, t, reduce: reduce);
    return st;
  }

  /// State for tests.
  ({double breath, double stand, double talk, double hairLag, double eyeScale}) get debugState =>
      (breath: _breath, stand: _stand, talk: _talk, hairLag: _hairLag, eyeScale: _eyeF);

  List<double> get debugCur => List.unmodifiable(_cur);
  List<double> get debugArmL => List.unmodifiable(_armL);
  List<double> get debugArmR => List.unmodifiable(_armR);
  List<double> get debugLegL => List.unmodifiable(_legL.q);
  List<double> get debugLegR => List.unmodifiable(_legR.q);
  ({double w, double y0, double y1}) get debugCam => (w: _camW, y0: _camY0, y1: _camY1);
  Rect get debugFree => Rect.fromLTWH(_free[0], _free[1], _free[2], _free[3]);
}
