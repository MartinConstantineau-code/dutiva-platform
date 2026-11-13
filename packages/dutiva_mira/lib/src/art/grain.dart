/// The paper grain over Mira's room and figure: the prototype's
/// feTurbulence overlay (a multiply of #B39E8B at 0.55 x noise, at 38%),
/// as one opaque tile computed once at run time and drawn with
/// [BlendMode.modulate] (src x dst, in the fixed-function set, so no
/// advanced-blend pass), one texel per logical pixel, fixed to the screen.
/// No binary asset.
library;

import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:dutiva_design/wellness.dart' show MiraPalette;
import 'package:flutter/rendering.dart';

/// The grain tile and how to draw it.
abstract final class MiraGrain {
  /// The tile's texels, RGBA, opaque: per channel
  /// `M = 1 - opacity * alpha * n * (1 - C)` with `n` the noise (mean 0.5,
  /// standard deviation about 0.12: the mean of six uniform draws per texel,
  /// independent texels, so the tile repeats without a seam) and `C` the
  /// grain ink. Drawn with modulate over an opaque picture, this is exactly
  /// the prototype's multiply. The same [seed] gives the same tile.
  static Uint8List pixels({int size = MiraPalette.grainTile, int seed = 0x6d697261}) {
    final out = Uint8List(size * size * 4);
    final ink = MiraPalette.grainInk;
    final k = MiraPalette.grainOpacity * MiraPalette.grainAlpha;
    final dr = k * (1 - ink.r), dg = k * (1 - ink.g), db = k * (1 - ink.b);
    for (var i = 0; i < size * size; i++) {
      var sum = 0.0;
      for (var j = 0; j < 6; j++) {
        sum += _hash((seed ^ (i * 6 + j)) & 0xFFFFFFFF) / 4294967296.0;
      }
      final n = sum / 6;
      out[i * 4] = ((1 - dr * n) * 255).round();
      out[i * 4 + 1] = ((1 - dg * n) * 255).round();
      out[i * 4 + 2] = ((1 - db * n) * 255).round();
      out[i * 4 + 3] = 255;
    }
    return out;
  }

  /// A 32-bit integer hash (lowbias32), multiplication kept within 32 bits.
  static int _hash(int x) {
    x ^= x >>> 16;
    x = _mul32(x, 0x7feb352d);
    x ^= x >>> 15;
    x = _mul32(x, 0x846ca68b);
    x ^= x >>> 16;
    return x;
  }

  static int _mul32(int a, int b) =>
      ((((a >>> 16) * b) & 0xFFFF) << 16) + (a & 0xFFFF) * b & 0xFFFFFFFF;

  static Future<ui.Image>? _image;

  /// The tile as an image, made once per process.
  static Future<ui.Image> image() => _image ??= _decode();

  static Future<ui.Image> _decode() {
    final done = Completer<ui.Image>();
    const size = MiraPalette.grainTile;
    ui.decodeImageFromPixels(pixels(), size, size, ui.PixelFormat.rgba8888, done.complete);
    return done.future;
  }

  static final _identity = Float64List.fromList([1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1]);

  /// Draws the grain over [rect] (logical pixels; the tile repeats from the
  /// canvas origin). It multiplies whatever is beneath, so where the figure
  /// is drawn without the room, draw figure and grain inside one
  /// `saveLayer` bounded by the figure: modulate with an opaque tile keeps
  /// transparent pixels transparent.
  static void paint(Canvas canvas, Rect rect, ui.Image tile) {
    canvas.drawRect(
      rect,
      Paint()
        ..blendMode = BlendMode.modulate
        ..filterQuality = FilterQuality.low
        ..shader = ImageShader(
          tile,
          TileMode.repeated,
          TileMode.repeated,
          _identity,
          filterQuality: FilterQuality.low,
        ),
    );
  }
}

/// The grain as a painter, for a [CustomPaint] stacked over the room and
/// the figure.
class MiraGrainPainter extends CustomPainter {
  const MiraGrainPainter(this.tile);
  final ui.Image tile;

  @override
  void paint(Canvas canvas, Size size) => MiraGrain.paint(canvas, Offset.zero & size, tile);

  @override
  bool shouldRepaint(MiraGrainPainter old) => !identical(old.tile, tile);
}
