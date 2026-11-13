// The rig's own rules, beyond the prototype's goldens: the JS arithmetic it
// keeps, its tables, the controller's calls and the voice's events, and the
// app's rules (first frame on target, reduced motion, still frames, the
// clock).

import 'dart:ui' show Offset, Rect;

import 'package:dutiva_mira/art.dart';
import 'package:dutiva_mira/dutiva_mira.dart';
import 'package:dutiva_mira/src/controller.dart' show MiraDriver;
import 'package:dutiva_mira/src/rig/js.dart';
import 'package:dutiva_mira/src/rig/rig.dart';
import 'package:dutiva_mira/src/rig/tables.dart';
import 'package:flutter_test/flutter_test.dart';

/// A voice that returns what the test sets, counting its samples.
class _Voice implements MiraVoiceSource {
  VoiceFrame next = const VoiceFrame(active: true);
  int samples = 0;
  @override
  VoiceFrame sample() {
    samples++;
    final f = next;
    // Events are reported once.
    next = VoiceFrame(
      active: f.active,
      exact: f.exact,
      open: f.open,
      wide: f.wide,
      tuck: f.tuck,
      tongue: f.tongue,
      accent: f.accent,
    );
    return f;
  }
}

/// A rig and a driver over [c], ticking at 60 fps from t = 0.
class _Run {
  _Run(this.c, {bool reduce = false, double Function()? random})
    : rig = MiraRig(
        t: 0,
        expression: c.expression,
        gesture: c.gesture,
        pose: c.pose,
        view: c.view,
        random: random ?? () => .5,
      ) {
    rig
      ..reduceMotion = reduce
      ..setFree(const Rect.fromLTWH(0, 0, 400, 860), snap: true);
    driver = MiraDriver(rig, c);
  }

  final MiraController c;
  final MiraRig rig;
  late final MiraDriver driver;
  double t = 0;
  int n = 0;

  void frames(int count, {double dt = 1 / 60}) {
    for (var i = 0; i < count; i++) {
      driver.sync(c);
      final v = driver.sample(c, Duration(microseconds: n++));
      rig.tick(t, v);
      t += dt;
    }
  }

  MiraAffine? layer(MiraLayer l) => rig.out.layerTransform(l);
}

void main() {
  group('JS arithmetic', () {
    test('toFixed, String(), Math.round', () {
      expect(jsFixed(1.25, 1), '1.3');
      expect(jsFixed(-1.25, 1), '-1.3');
      expect(jsFixed(.15, 1), '0.1');
      expect(jsFixed(.25, 1), '0.3');
      expect(jsFixed(2.5, 0), '3');
      expect(jsFixed(1.005, 2), '1.00');
      expect(jsFixed(-0.0, 1), '0.0');
      expect(jsFixed(-.04, 1), '-0.0');
      expect(jsNumber(33), '33');
      expect(jsNumber(29.282552299351366), '29.282552299351366');
      expect(jsRound(.49999999999999994), 0);
      expect(jsRound(-2.5), -2);
      expect(jsRound(2.5), 3);
    });

    test("V8's exp and hypot, bit for bit", () {
      const v8 = [
        (-0.14400000000000002, 0.865887748059205),
        (-0.384, 0.6811314271795471),
        (-0.07200000000000001, 0.9305308958112057),
        (-0.35000000000000003, 0.7046880897187134),
        (-0.3, 0.7408182206817179),
        (-1.2345, 0.29098021610944064),
        (0.7, 2.0137527074704766),
        (-5.0, 0.006737946999085467),
      ];
      for (final (x, want) in v8) {
        expect(jsExp(x), want, reason: 'exp($x)');
      }
      expect(jsHypot(12, -21.5), 24.62214450449026);
      expect(jsHypot(.3, .4), .5);
      expect(jsHypot(-3, 4), 5);
      expect(jsHypot(0, 0), 0);
    });
  });

  test('the tables are the prototype\'s (a change here is a tuning decision)', () {
    expect(miraExpressions[MiraExpression.calm]![Ch.lid], 0, reason: 'calm closes her eyes');
    expect(miraExpressions[MiraExpression.thinking], [
      .3,
      .1,
      .95,
      .15,
      .1,
      0,
      -.45,
      -4,
      .7,
      -.7,
      .8,
    ]);
    expect(miraExpressionGesture[MiraExpression.smile], isNull);
    expect(miraGestures[MiraGesture.chin]!.l, [35, -176.3, .3, .95, 6.3, 0, .5, -1]);
    expect(speakingCycle, [
      MiraGesture.openR,
      MiraGesture.rest,
      MiraGesture.both,
      MiraGesture.openL,
    ]);
    expect(legPoses['crossed']!.r, [262, 660, 232, 758, 44, .92, 1]);
    expect(miraViews[MiraView.standing], (w: 540.0, y0: 42.0, y1: 872.0));
    expect(fingers, hasLength(4));
  });

  group('names', () {
    test('tryParse takes the server\'s names and ignores others', () {
      expect(MiraExpression.tryParse('listening'), MiraExpression.listening);
      expect(MiraExpression.tryParse('Listening'), isNull);
      expect(MiraGesture.tryParse('wave'), MiraGesture.wave);
      expect(MiraPose.tryParse('standing'), isNull, reason: 'standing is a view');
      expect(MiraView.tryParse(null), isNull);
    });
  });

  group('controller', () {
    test('an expression brings its gesture; smile keeps the one she has', () {
      final c = MiraController()..setGesture(MiraGesture.openL);
      c.setExpr(MiraExpression.smile);
      expect(c.gesture, MiraGesture.openL);
      c.setExpr(MiraExpression.thinking);
      expect(c.gesture, MiraGesture.chin);
      c.setExpr(MiraExpression.empathy);
      expect(c.gesture, MiraGesture.heart);
    });

    test('a pose while standing sits her down', () {
      final c = MiraController()..setView(MiraView.standing);
      c.setPose(MiraPose.planted);
      expect(c.view, MiraView.seated);
      expect(c.pose, MiraPose.planted);
    });

    test('the rig follows the calls, easing from wherever she is', () {
      final r = _Run(MiraController())..frames(2);
      expect(r.rig.debugCur[Ch.smile], .3, reason: 'neutral, on target from the first frame');
      r.c.setExpr(MiraExpression.joy);
      r.frames(1);
      final s1 = r.rig.debugCur[Ch.smile];
      expect(s1, greaterThan(.3));
      expect(s1, lessThan(1));
      r.frames(120);
      expect(r.rig.debugCur[Ch.smile], closeTo(1, 1e-6));
      expect(r.rig.gesture, MiraGesture.both);
    });
  });

  group('voice', () {
    test('her turn: hands start at the voice, move on each sentence, rest at the end', () {
      final voice = _Voice();
      final r = _Run(MiraController());
      r.frames(1);
      r.c.voice = voice;
      r.frames(1);
      expect(r.rig.speaking, isTrue);
      expect(r.rig.gesture, MiraGesture.rest, reason: 'not before the sound starts');
      voice.next = const VoiceFrame(active: true, started: true, open: .5);
      r.frames(1);
      expect(r.rig.gesture, MiraGesture.openR);
      // A sentence inside the line.
      voice.next = const VoiceFrame(active: true, sentences: 1);
      r.frames(1);
      expect(r.rig.gesture, MiraGesture.rest);
      // One line per sentence (the call): the line ends, the next starts.
      voice.next = const VoiceFrame(ended: true, ok: true);
      r.frames(1);
      expect(r.rig.gesture, MiraGesture.rest, reason: 'hands move on with the next line');
      voice.next = const VoiceFrame(active: true, started: true);
      r.frames(1);
      expect(r.rig.gesture, MiraGesture.both);
      r.c.voice = null;
      r.frames(1);
      expect(r.rig.speaking, isFalse);
      expect(r.rig.gesture, MiraGesture.rest);
    });

    test('an empathetic turn keeps her hands small and close', () {
      final voice = _Voice();
      final r = _Run(MiraController(expression: MiraExpression.empathy));
      r.c
        ..setExpr(MiraExpression.empathy)
        ..voice = voice;
      voice.next = const VoiceFrame(active: true, started: true);
      r.frames(1);
      expect(r.rig.gesture, MiraGesture.heart, reason: 'her hand on her heart is not at rest');
      voice.next = const VoiceFrame(active: true, sentences: 2);
      r.frames(1);
      expect(r.rig.gesture, MiraGesture.rest, reason: 'heart, rest, openL, rest: two on');
    });

    test('a gesture set during her turn still gives way to rest when it ends', () {
      final r = _Run(MiraController())..frames(1);
      r.c
        ..voice = _Voice()
        ..setGesture(MiraGesture.wave);
      r.frames(1);
      expect(r.rig.gesture, MiraGesture.wave);
      r.c.voice = null;
      r.frames(1);
      expect(r.rig.gesture, MiraGesture.rest);
      // And the other way round: rest, then a new gesture, wins.
      r.c
        ..voice = _Voice()
        ..voice = null
        ..setGesture(MiraGesture.openL);
      r.frames(1);
      expect(r.rig.gesture, MiraGesture.openL);
    });

    test('a new controller with another voice starts another turn', () {
      final a = _Voice(), b = _Voice();
      final r = _Run(MiraController()..voice = a);
      a.next = const VoiceFrame(active: true, started: true);
      r.frames(1);
      a.next = const VoiceFrame(active: true, sentences: 1);
      r.frames(1);
      expect(r.rig.gesture, MiraGesture.rest, reason: 'openR, then rest');
      final c = MiraController()..voice = b;
      r.driver.reset(c);
      b.next = const VoiceFrame(active: true, started: true);
      r.driver.sync(c);
      r.rig.tick(r.t, r.driver.sample(c, const Duration(seconds: 9)));
      expect(r.rig.speaking, isTrue);
      expect(r.rig.gesture, MiraGesture.both, reason: 'her hands start with the new voice');
    });

    test('a shared controller samples its voice once per frame', () {
      final voice = _Voice();
      final c = MiraController()..voice = voice;
      final a = _Run(c), b = _Run(c);
      for (var i = 0; i < 5; i++) {
        final at = Duration(milliseconds: 16 * i);
        a.rig.tick(i / 60, a.driver.sample(c, at));
        b.rig.tick(i / 60, b.driver.sample(c, at));
      }
      expect(voice.samples, 5);
    });

    test('a device voice drives the mouth smoothed, the jaw with it', () {
      final voice = _Voice();
      final r = _Run(MiraController())..frames(1);
      final jaw0 = r.rig.out.slotPath(MiraSlot.faceFill);
      r.c.voice = voice;
      voice.next = const VoiceFrame(active: true, open: .78, wide: .2);
      r.frames(1);
      final jaw1 = r.rig.out.slotPath(MiraSlot.faceFill);
      expect(jaw1, isNot(same(jaw0)), reason: 'the chin drops');
      r.frames(30);
      final jaw2 = r.rig.out.slotPath(MiraSlot.faceFill);
      r.frames(1);
      expect(r.rig.out.slotPath(MiraSlot.faceFill), same(jaw2), reason: 'cached at 0.1 units');
    });
  });

  group('the first frame', () {
    test('lands on her targets: no easing in from rest on each visit', () {
      final c = MiraController(
        expression: MiraExpression.joy,
        gesture: MiraGesture.both,
        pose: MiraPose.planted,
        view: MiraView.standing,
      );
      final r = _Run(c)..frames(1);
      expect(r.rig.debugCur, miraExpressions[MiraExpression.joy]);
      expect(r.rig.debugArmL, miraGestures[MiraGesture.both]!.l);
      expect(r.rig.debugArmR, miraGestures[MiraGesture.both]!.r);
      expect(r.rig.debugLegL, legPoses['standing']!.l);
      expect(r.rig.debugState.stand, 1);
      expect(r.rig.debugCam, (w: 540.0, y0: 42.0, y1: 872.0));
      expect(r.rig.debugState.talk, 0);
    });
  });

  group('reduced motion', () {
    test('she holds still: no sway, breath held, changes land at once', () {
      final r = _Run(MiraController(), reduce: true)..frames(1);
      final head = r.layer(MiraLayer.head), arm = r.rig.out.slotPath(MiraSlot.aUL);
      final plant = r.layer(MiraLayer.plant), body = r.layer(MiraLayer.body);
      r.frames(200);
      expect(r.layer(MiraLayer.head), head);
      expect(r.layer(MiraLayer.plant), plant);
      expect(r.layer(MiraLayer.body), body);
      expect(r.rig.out.slotPath(MiraSlot.aUL), same(arm), reason: 'the arm is not redrawn');
      expect(r.rig.debugState.breath, .5);
      r.c
        ..setExpr(MiraExpression.thinking)
        ..setView(MiraView.standing);
      r.frames(1);
      expect(r.rig.debugCur, miraExpressions[MiraExpression.thinking]);
      expect(r.rig.debugArmL, miraGestures[MiraGesture.chin]!.l);
      expect(r.rig.debugState.stand, 1);
      expect(r.rig.debugCam, (w: 540.0, y0: 42.0, y1: 872.0));
    });

    test('she still blinks, and her mouth still follows the voice', () {
      final r = _Run(MiraController(), reduce: true);
      var crease = 1.0;
      for (var i = 0; i < 240; i++) {
        r.frames(1);
        crease = crease < r.rig.out.slotOpacity(MiraSlot.ecrL)
            ? crease
            : r.rig.out.slotOpacity(MiraSlot.ecrL);
      }
      expect(crease, lessThan(.5), reason: 'the lid crease fades as she blinks, at about 2.5 s');
      final voice = _Voice();
      final head = r.layer(MiraLayer.head);
      r.c
        ..setGesture(MiraGesture.wave)
        ..voice = voice;
      voice.next = const VoiceFrame(active: true, started: true, open: .6, wide: -.65);
      r.frames(1);
      final arm = r.rig.out.slotPath(MiraSlot.aFR);
      final mouth = r.rig.out.slotPath(MiraSlot.mf);
      r.frames(10);
      expect(r.rig.out.slotPath(MiraSlot.mf), isNot(same(mouth)), reason: 'the mouth moves');
      expect(r.rig.out.slotPath(MiraSlot.aFR), same(arm), reason: 'no wave, no talking hands');
      expect(r.layer(MiraLayer.head), head, reason: 'no nod, no emphasis');
    });

    test('her hands start nothing as she speaks, line after line', () {
      final r = _Run(MiraController(), reduce: true)..frames(2);
      final voice = _Voice();
      r.c.voice = voice;
      void rest() {
        expect(r.rig.gesture, MiraGesture.rest);
        expect(r.rig.debugArmL, restArms.l);
        expect(r.rig.debugArmR, restArms.r);
      }

      voice.next = const VoiceFrame(active: true, started: true, open: .5);
      r.frames(1);
      rest();
      voice.next = const VoiceFrame(active: true, sentences: 1, open: .4);
      r.frames(3);
      rest();
      voice.next = const VoiceFrame(ended: true, ok: true);
      r.frames(1);
      voice.next = const VoiceFrame(active: true, started: true, open: .5);
      r.frames(3);
      rest();
      r.c.voice = null;
      // A wave asked for is no wave either.
      r.c.setGesture(MiraGesture.wave);
      r.frames(2);
      expect(r.rig.debugArmR, restArms.r);
    });

    test('her gaze holds: no glances (she glances without reduced motion)', () {
      Set<double> irisX({required bool reduce}) {
        var i = 0;
        final r = _Run(MiraController(), reduce: reduce, random: () => (i++ * .37) % 1);
        final xs = <double>{};
        for (var f = 0; f < 600; f++) {
          r.frames(1);
          xs.add(r.layer(MiraLayer.irL)!.e);
        }
        return xs;
      }

      expect(irisX(reduce: false).length, greaterThan(1));
      expect(irisX(reduce: true), {0});
    });

    test('silent and still, most frames change nothing (no repaint)', () {
      final r = _Run(MiraController(), reduce: true)..frames(2);
      var changed = 0;
      for (var i = 0; i < 600; i++) {
        r.driver.sync(r.c);
        if (r.rig.tick(r.t, null)) changed++;
        r.t += 1 / 60;
      }
      // Ten seconds: a few blinks (a dozen frames each) and a few glances.
      expect(changed, lessThan(60));
      expect(changed, greaterThan(0));
    });
  });

  test('a still frame: on target, eyes open, no random draw', () {
    var draws = 0;
    final rig = MiraRig(
      t: 0,
      expression: MiraExpression.listening,
      random: () {
        draws++;
        return .5;
      },
    )..setFree(const Rect.fromLTWH(0, 0, 400, 860), snap: true);
    for (final t in [0.0, 3.0, 10.0, 20.0]) {
      rig.tick(t, null, still: true);
    }
    expect(draws, 0);
    expect(rig.debugCur, miraExpressions[MiraExpression.listening]);
    expect(rig.debugState.breath, .5);
  });

  group('the clock', () {
    test('a clock that stops or goes back moves nothing backwards', () {
      final r = _Run(MiraController())..frames(10);
      r.rig
        ..setExpr(MiraExpression.joy)
        ..tick(r.t, null);
      final s = r.rig.debugCur[Ch.smile];
      r.rig.tick(r.t, null); // the same instant again
      expect(r.rig.debugCur[Ch.smile], s);
      r.rig.tick(r.t - 5, null); // a clock gone back
      expect(r.rig.debugCur[Ch.smile], s);
      r.rig.tick(r.t + 10, null); // a long gap: one 50 ms step
      expect(r.rig.debugCur[Ch.smile], closeTo(1 + (s - 1) * jsExp(-.05 * 9), 1e-12));
    });

    test('easing does not depend on the frame rate', () {
      final ends = <List<double>>[];
      for (final fps in [30, 60, 120]) {
        final r = _Run(MiraController())..frames(1, dt: 1 / fps);
        r.c
          ..setExpr(MiraExpression.joy)
          ..setPose(MiraPose.planted);
        r.frames(2 * fps, dt: 1 / fps);
        ends.add([...r.rig.debugCur, ...r.rig.debugArmL, ...r.rig.debugLegR]);
      }
      for (var i = 0; i < ends[0].length; i++) {
        expect(ends[1][i], closeTo(ends[0][i], 1e-6), reason: 'value $i at 60 fps');
        expect(ends[2][i], closeTo(ends[0][i], 1e-6), reason: 'value $i at 120 fps');
      }
    });
  });

  group('framing', () {
    test('the free rectangle eases; a resize or reduced motion moves her at once', () {
      final r = _Run(MiraController())
        ..rig.setFree(const Rect.fromLTWH(0, 0, 1280, 800), snap: true)
        ..frames(1);
      final s0 = r.rig.scale;
      expect(s0, closeTo(800 / (638 - 146), 1e-9));
      r.rig.setFree(const Rect.fromLTWH(0, 0, 1280, 560));
      r.frames(1);
      expect(r.rig.scale, inExclusiveRange(560 / 492, s0));
      r.frames(120);
      expect(r.rig.scale, closeTo(560 / 492, 1e-3));
      // With under 230 px of height left (a keyboard): in on her face.
      r.rig.setFree(const Rect.fromLTWH(0, 0, 1280, 200), snap: true);
      r.frames(120);
      expect(r.rig.debugCam.w, closeTo(272, .3));
    });

    test('she is centred in the free rectangle, and her eyes grow when she is small', () {
      final r = _Run(MiraController(view: MiraView.standing))
        ..rig.setFree(const Rect.fromLTWH(100, 20, 300, 300), snap: true)
        ..frames(1);
      final cam = r.rig.camera;
      final s = 300 / (872 - 42);
      expect(cam.a, closeTo(s, 1e-12));
      expect(cam.apply(const Offset(300, 42)).dy, closeTo(20, 1e-9));
      expect(cam.apply(const Offset(300, 0)).dx, closeTo(250, 1e-9));
      expect(r.rig.debugState.eyeScale, closeTo(1.12, 1e-12));
    });
  });
}
