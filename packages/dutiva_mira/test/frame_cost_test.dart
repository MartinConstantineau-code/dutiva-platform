// What one frame costs on the Dart side at phone size: the rig's tick and
// recording the figure's picture (the work the UI thread does each frame).
// Raster cost is the GPU's and needs a device; the CPU raster here is for
// scale only. Printed, and bounded loosely so a regression shows.

import 'dart:ui' as ui;

import 'package:dutiva_design/wellness.dart';
import 'package:dutiva_mira/art.dart';
import 'package:dutiva_mira/dutiva_mira.dart';
import 'package:dutiva_mira/src/rig/rig.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

const _visemes = [
  (.78, .2, 0.0, 0.0),
  (.48, .55, 0.0, 0.0),
  (.6, -.65, 0.0, 0.0),
  (.15, .1, 1.0, 0.0),
  (.22, .1, 0.0, 1.0),
  (0.0, -.05, 0.0, 0.0),
];

({double tick, double paint}) _measure(MiraRig rig, MiraArtPainter art, int frames, bool speak) {
  final tick = Stopwatch(), paint = Stopwatch();
  var t = 0.0;
  for (var i = 0; i < frames; i++) {
    t += 1 / 60;
    final (o, w, tk, tg) = _visemes[(i ~/ 5) % _visemes.length];
    final v = speak
        ? VoiceFrame(active: true, open: o, wide: w, tuck: tk, tongue: tg, started: i == 0)
        : null;
    tick.start();
    rig.tick(t, v);
    tick.stop();
    paint.start();
    final recorder = ui.PictureRecorder();
    final canvas = ui.Canvas(recorder)..transform(rig.camera.matrix4);
    art.paintFigure(canvas, MiraPalette.day, frame: rig.out);
    recorder.endRecording().dispose();
    paint.stop();
  }
  return (tick: tick.elapsedMicroseconds / frames, paint: paint.elapsedMicroseconds / frames);
}

MiraRig _rig({bool reduce = false}) => MiraRig(t: 0, expression: MiraExpression.smile)
  ..reduceMotion = reduce
  ..setFree(const ui.Rect.fromLTWH(0, 0, 400, 860), snap: true)
  ..lineBegan();

void main() {
  testWidgets('one frame at phone size: tick and picture', (tester) async {
    final art = MiraArtPainter();
    addTearDown(art.dispose);
    final warm = Stopwatch()..start();
    art.warmUp(MiraPalette.day);
    warm.stop();
    // Warm the JIT, then measure: speaking with the device voice (mouth,
    // jaw, talking hands and head all moving), and silent under reduced
    // motion (only blinks and glances redraw).
    _measure(_rig(), art, 300, true);
    final speaking = _measure(_rig(), art, 1200, true);
    final still = _measure(_rig(reduce: true)..lineFinished(), art, 1200, false);

    final rig = _rig()..tick(1, const VoiceFrame(active: true, open: .5));
    final recorder = ui.PictureRecorder();
    final canvas = ui.Canvas(recorder)..transform(rig.camera.matrix4);
    art
      ..paintRoom(canvas, MiraPalette.day)
      ..paintFigure(canvas, MiraPalette.day, frame: rig.out);
    final picture = recorder.endRecording();
    final raster = await tester.runAsync(() async {
      final sw = Stopwatch()..start();
      for (var i = 0; i < 5; i++) {
        (await picture.toImage(400, 860)).dispose();
      }
      return sw.elapsedMicroseconds / 5;
    });
    picture.dispose();

    debugPrint(
      'Mira frame cost at 400 x 860 (debug JIT, this machine): '
      'speaking tick ${speaking.tick.toStringAsFixed(0)} us + picture '
      '${speaking.paint.toStringAsFixed(0)} us; reduced-motion silence tick '
      '${still.tick.toStringAsFixed(0)} us + picture ${still.paint.toStringAsFixed(0)} us; '
      'warm-up ${warm.elapsedMilliseconds} ms; CPU raster of room and figure '
      '${(raster! / 1000).toStringAsFixed(1)} ms (software, for scale only).',
    );
    expect(speaking.tick + speaking.paint, lessThan(8000), reason: 'a frame budget is 16 ms');
    expect(still.tick, lessThan(speaking.tick));
  });
}
