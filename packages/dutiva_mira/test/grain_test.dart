import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:dutiva_design/wellness.dart';
import 'package:dutiva_mira/art.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final px = MiraGrain.pixels();
  const n = MiraPalette.grainTile * MiraPalette.grainTile;

  test('one opaque 256-texel tile, the same every time', () {
    expect(px, hasLength(n * 4));
    for (var i = 3; i < px.length; i += 4) {
      expect(px[i], 255);
    }
    expect(MiraGrain.pixels(), px);
    expect(MiraGrain.pixels(seed: 7), isNot(px));
  });

  test('it darkens and warms as the prototype does on average (measured in Chrome)', () {
    // Mean multiply per channel x 0.9688 / 0.9602 / 0.9527 (port spec, section 3).
    final mean = [0.0, 0.0, 0.0];
    for (var i = 0; i < n; i++) {
      for (var c = 0; c < 3; c++) {
        mean[c] += px[i * 4 + c] / 255 / n;
      }
    }
    expect(mean[0], closeTo(.9688, .002));
    expect(mean[1], closeTo(.9602, .002));
    expect(mean[2], closeTo(.9527, .002));
  });

  test('its noise has the prototype\'s spread (sd about .12, 1-99% about .23-.77)', () {
    // Recover n from the blue channel: M = 1 - k n (1 - C).
    final k = MiraPalette.grainOpacity * MiraPalette.grainAlpha * (1 - MiraPalette.grainInk.b);
    final noise = [for (var i = 0; i < n; i++) (1 - px[i * 4 + 2] / 255) / k]..sort();
    final mean = noise.reduce((a, b) => a + b) / n;
    final sd = math.sqrt(noise.map((v) => (v - mean) * (v - mean)).reduce((a, b) => a + b) / n);
    expect(mean, closeTo(.5, .02));
    expect(sd, closeTo(.12, .02));
    expect(noise[(n * .01).round()], closeTo(.23, .05));
    expect(noise[(n * .99).round()], closeTo(.77, .05));
    // Neighbouring texels are independent.
    var corr = 0.0;
    for (var i = 0; i < n - 1; i++) {
      corr += (px[i * 4 + 2] - 0.0) * px[(i + 1) * 4 + 2];
    }
    final m2 = px.whereIndexed((i, _) => i % 4 == 2).map((v) => v.toDouble()).toList();
    final mu = m2.reduce((a, b) => a + b) / n;
    final varB = m2.map((v) => (v - mu) * (v - mu)).reduce((a, b) => a + b) / n;
    final r1 = (corr / (n - 1) - mu * mu) / varB;
    expect(r1.abs(), lessThan(.05));
  });

  testWidgets('drawn with modulate, it multiplies what is beneath and keeps transparency', (
    tester,
  ) async {
    final result = await tester.runAsync(() async {
      final tile = await MiraGrain.image();
      expect(identical(await MiraGrain.image(), tile), isTrue);
      final recorder = ui.PictureRecorder();
      final canvas = Canvas(recorder);
      canvas.drawRect(const Rect.fromLTWH(0, 0, 8, 4), Paint()..color = Colors.white);
      // The right half: figure and grain in one layer over nothing.
      canvas.saveLayer(const Rect.fromLTWH(8, 0, 8, 4), Paint());
      MiraGrain.paint(canvas, const Rect.fromLTWH(0, 0, 16, 4), tile);
      canvas.restore();
      MiraGrain.paint(canvas, const Rect.fromLTWH(0, 0, 8, 4), tile);
      final image = await recorder.endRecording().toImage(16, 4);
      final data = await image.toByteData(format: ui.ImageByteFormat.rawStraightRgba);
      return data!.buffer.asUint8List();
    });
    // Over white: the tile itself.
    expect(result!.sublist(0, 4), px.sublist(0, 4));
    // Over nothing, inside the layer: still nothing.
    expect(result[(8) * 4 + 3], 0);
  });
}

extension<T> on List<T> {
  Iterable<T> whereIndexed(bool Function(int, T) test) sync* {
    for (var i = 0; i < length; i++) {
      if (test(i, this[i])) yield this[i];
    }
  }
}
