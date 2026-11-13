/// Draws Mira's scene tree ([MiraArt]): the still room as one cached
/// picture, and the figure with the rig's per-frame values ([MiraRigFrame])
/// over still subtrees cached as pictures per palette.
library;

import 'dart:collection';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:dutiva_design/wellness.dart' show MiraPalette;
import 'package:flutter/painting.dart';

import '../art.g.dart';
import 'model.dart';
import 'path_data.dart';

/// What the rig decides for one frame, as the painter asks for it. Every
/// default is the markup's rest state, so [MiraRigFrame.rest] draws the
/// still artwork (room pieces, body, head, hair, the irises and palms in
/// their rest places; no eyes, mouth, limbs or hands, which only the rig
/// draws). The rig extends this and overrides what it moves.
abstract class MiraRigFrame {
  const MiraRigFrame();

  /// The rest state.
  static const MiraRigFrame rest = _RestFrame();

  /// The transform of [layer] this frame, replacing its rest transform
  /// ([miraLayerRest]); null keeps the rest one. For [MiraLayer.hairRclip]
  /// it moves the clip geometry, as the prototype's `hf` does.
  MiraAffine? layerTransform(MiraLayer layer) => null;

  /// The opacity of [layer] this frame, replacing its static one (only
  /// [MiraLayer.steam] and [MiraLayer.seatSh] are faded by the rig); null
  /// keeps the static one.
  double? layerOpacity(MiraLayer layer) => null;

  /// The geometry of [slot] this frame, in the slot's own space (eye space,
  /// mouth space, hand space, figure space, as in the markup). Null draws
  /// the slot's rest geometry ([miraSlotRest]) or, without one, nothing; an
  /// empty path draws nothing. An even-odd slot's path gets that fill type.
  Path? slotPath(MiraSlot slot) => null;

  /// Multiplies the paint alpha of [slot] this frame (the markup's static
  /// opacity is already in the paint; no slot the rig fades has one).
  double slotOpacity(MiraSlot slot) => 1;

  /// The tight bounding box of [slot]'s geometry this frame, for the
  /// bounding-box gradients on rig geometry (the eye whites, the chin
  /// shadow); null uses [Path.getBounds].
  Rect? slotBounds(MiraSlot slot) => null;
}

class _RestFrame extends MiraRigFrame {
  const _RestFrame();
}

/// Paints the scene tree, keeping what can be kept: each path parsed once,
/// each still subtree recorded once per palette, the static clips and the
/// dashed strokes computed once. One per figure (or shared: it holds no
/// per-figure state); [dispose] frees the pictures.
class MiraArtPainter {
  MiraArtPainter([this.art = miraArt])
    : _paths = List.filled(art.paths.length, null),
      _evenOddPaths = List.filled(art.paths.length, null);

  final MiraArt art;
  final List<Path?> _paths;
  final List<Path?> _evenOddPaths;
  final _pictures = HashMap<MiraPalette, List<ui.Picture?>>.identity();
  final _clips = HashMap<MiraClip, Path>.identity();
  final _dashed = HashMap<MiraShape, Path>.identity();
  final _matrices = Expando<Float64List>();
  final _shaders = <(MiraPaint, MiraPalette, double), Shader>{};
  final _unions = HashMap<MiraClip, (List<Path>, Path)>.identity();

  /// Path data [index], parsed once.
  Path path(int index, {bool evenOdd = false}) {
    final cache = evenOdd ? _evenOddPaths : _paths;
    return cache[index] ??= miraParsePath(art.paths[index], evenOdd: evenOdd);
  }

  /// Still subtree [key], recorded once for [palette].
  ui.Picture still(int key, MiraPalette palette) {
    final list = _pictures.putIfAbsent(palette, () => List.filled(art.stills.length, null));
    return list[key] ??= _record(art.stills[key], palette);
  }

  ui.Picture _record(MiraGroup g, MiraPalette palette) {
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    _group(canvas, g, _Pass(palette, MiraRigFrame.rest, true), 1);
    return recorder.endRecording();
  }

  /// Records every still for [palette] now (so the first frame does not).
  void warmUp(MiraPalette palette) {
    for (var k = 0; k < art.stills.length; k++) {
      still(k, palette);
    }
  }

  /// The still room (svg#bg), in canvas units.
  void paintRoom(Canvas canvas, MiraPalette palette) =>
      canvas.drawPicture(still(art.room.key, palette));

  /// The figure drawing (svg#art), in canvas units: the seat shadow, plant
  /// and steam, her floor shadow, then Mira as [frame] places her. Without
  /// [fine], the hair strands are left out. Without [props], the room's
  /// things in this drawing (the chair's seat shadow, the plant, the mug's
  /// steam) are left out too: drawn without her room, they would float
  /// beside her.
  void paintFigure(
    Canvas canvas,
    MiraPalette palette, {
    MiraRigFrame frame = MiraRigFrame.rest,
    bool fine = true,
    bool props = true,
  }) => _group(canvas, art.figure, _Pass(palette, frame, fine, props: props), 1);

  /// The layers [paintFigure] leaves out without props.
  static const roomProps = {MiraLayer.seatSh, MiraLayer.plant, MiraLayer.steam};

  /// Frees the recorded pictures and the caches.
  void dispose() {
    for (final list in _pictures.values) {
      for (final p in list) {
        p?.dispose();
      }
    }
    _pictures.clear();
    _shaders.clear();
    _unions.clear();
  }

  void _node(Canvas c, MiraNode n, _Pass p, double alpha) {
    switch (n) {
      case MiraStill(:final key, :final fine):
        if (fine && !p.fine) return;
        assert(alpha == 1, 'a still under a faded group');
        c.drawPicture(still(key, p.palette));
      case MiraGroup():
        _group(c, n, p, alpha);
      case MiraShape():
        _shape(c, n, p, alpha);
    }
  }

  Float64List _matrix(MiraAffine m) => _matrices[m] ??= m.matrix4;

  void _group(Canvas c, MiraGroup g, _Pass p, double alpha) {
    final layer = g.layer;
    if (!p.props && roomProps.contains(layer)) return;
    final m = layer == null ? g.transform : (p.frame.layerTransform(layer) ?? g.transform);
    final op = layer == null ? g.opacity : (p.frame.layerOpacity(layer) ?? g.opacity);
    if (op <= 0 || alpha <= 0) return;
    final saved = m != null || g.clip != null;
    if (saved) c.save();
    if (m != null) c.transform(_matrix(m));
    if (g.clip != null && !_clip(c, g.clip!, p)) {
      c.restore();
      return;
    }
    final isolate = g.isolate && op * alpha < 1;
    if (isolate) c.saveLayer(null, Paint()..color = Color.fromRGBO(0, 0, 0, op * alpha));
    final childAlpha = g.isolate ? 1.0 : alpha * op;
    for (final child in g.children) {
      _node(c, child, p, childAlpha);
    }
    if (isolate) c.restore();
    if (saved) c.restore();
  }

  /// Applies a clip; false when it clips everything away (a rig clip with no
  /// geometry this frame).
  bool _clip(Canvas c, MiraClip clip, _Pass p) {
    final gs = clip.geometries;
    final isStatic = clip.layer == null && gs.every((g) => g is! MiraSlotGeometry);
    if (isStatic && gs.length == 1 && gs.single is MiraRect && (gs.single as MiraRect).rx == 0) {
      c.clipRect((gs.single as MiraRect).rect);
      return true;
    }
    Path? path;
    if (isStatic) {
      path = _clips[clip] ??= _union([for (final g in gs) _geometryPath(g)!]);
    } else {
      final parts = <Path>[];
      for (final g in gs) {
        final part = g is MiraSlotGeometry
            ? (p.frame.slotPath(g.slot) ?? _geometryPath(g.rest))
            : _geometryPath(g);
        if (part != null) parts.add(part);
      }
      if (parts.isEmpty) return false;
      if (parts.length == 1) {
        path = parts.single;
      } else {
        // Unions are cached while the rig hands the same paths again.
        final last = _unions[clip];
        if (last != null && _same(last.$1, parts)) {
          path = last.$2;
        } else {
          path = _union(parts);
          _unions[clip] = (parts, path);
        }
      }
      final layer = clip.layer;
      if (layer != null) {
        final m = p.frame.layerTransform(layer) ?? miraLayerRest[layer];
        if (m != null) path = path.transform(_matrix(m));
      }
    }
    c.clipPath(path, doAntiAlias: true);
    return true;
  }

  static bool _same(List<Path> a, List<Path> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (!identical(a[i], b[i])) return false;
    }
    return true;
  }

  static Path _union(List<Path> parts) {
    var out = parts.first;
    for (final p in parts.skip(1)) {
      out = Path.combine(PathOperation.union, out, p);
    }
    return out;
  }

  Path? _geometryPath(MiraGeometry? g, {bool evenOdd = false}) => switch (g) {
    null => null,
    MiraPathRef(:final index) => path(index, evenOdd: evenOdd),
    MiraRect(:final rect, :final rx) =>
      rx == 0 ? (Path()..addRect(rect)) : (Path()..addRRect(RRect.fromRectXY(rect, rx, rx))),
    MiraOval(:final rect) => Path()..addOval(rect),
    MiraCircle(:final rect) => Path()..addOval(rect),
    MiraSlotGeometry(:final rest) => _geometryPath(rest, evenOdd: evenOdd),
  };

  Rect _bounds(MiraGeometry g) => switch (g) {
    MiraPathRef(:final index) => miraTightBounds(art.paths[index]),
    MiraRect(:final rect) => rect,
    MiraOval(:final rect) => rect,
    MiraCircle(:final rect) => rect,
    MiraSlotGeometry(:final rest) => rest == null ? Rect.zero : _bounds(rest),
  };

  void _shape(Canvas c, MiraShape s, _Pass p, double alpha) {
    var geometry = s.geometry;
    Path? framePath;
    MiraSlot? slot;
    if (geometry is MiraSlotGeometry) {
      slot = geometry.slot;
      framePath = p.frame.slotPath(slot);
      if (framePath == null) {
        if (geometry.rest == null) return;
        geometry = geometry.rest!;
      } else if (s.evenOdd) {
        framePath.fillType = PathFillType.evenOdd;
      }
      alpha *= p.frame.slotOpacity(slot);
    }
    if (alpha <= 0) return;
    final t = s.transform;
    if (t != null) {
      c.save();
      c.transform(_matrix(t));
    }
    Rect bounds() => framePath != null
        ? (p.frame.slotBounds(slot!) ?? framePath.getBounds())
        : _bounds(geometry);
    final fill = s.fill;
    if (fill != null) {
      final paint = _paint(fill, p.palette, alpha, bounds);
      if (paint != null) _draw(c, geometry, framePath, paint, s.evenOdd);
    }
    final st = s.stroke;
    if (st != null) {
      final paint = _paint(st.paint, p.palette, alpha, bounds);
      if (paint != null) {
        paint
          ..style = PaintingStyle.stroke
          ..strokeWidth = st.width
          ..strokeCap = st.cap
          ..strokeJoin = st.join;
        if (st.dash != null && framePath == null) {
          c.drawPath(_dashed[s] ??= _dash(_geometryPath(geometry)!, st.dash!), paint);
        } else {
          _draw(c, geometry, framePath, paint, false);
        }
      }
    }
    if (t != null) c.restore();
  }

  void _draw(Canvas c, MiraGeometry g, Path? framePath, Paint paint, bool evenOdd) {
    if (framePath != null) {
      c.drawPath(framePath, paint);
      return;
    }
    switch (g) {
      case MiraPathRef(:final index):
        c.drawPath(path(index, evenOdd: evenOdd), paint);
      case MiraRect(:final rect, :final rx):
        rx == 0 ? c.drawRect(rect, paint) : c.drawRRect(RRect.fromRectXY(rect, rx, rx), paint);
      case MiraOval(:final rect):
        c.drawOval(rect, paint);
      case MiraCircle(:final cx, :final cy, :final r):
        c.drawCircle(Offset(cx, cy), r, paint);
      case MiraSlotGeometry():
        break; // resolved by the caller
    }
  }

  /// A paint for [mp] at [alpha]; null when a bounding-box gradient has an
  /// empty box (SVG paints nothing then). A gradient's shader is kept unless
  /// it follows the box of geometry the rig rewrites ([MiraRadial.boxed]):
  /// the others are in user space, the same whatever the slot's path.
  Paint? _paint(MiraPaint mp, MiraPalette palette, double alpha, Rect Function() bounds) {
    Color ink(MiraInkPaint i) => i.shade == null ? palette[i.ink] : palette.shade(i.ink, i.shade!);
    switch (mp) {
      case MiraInkPaint():
        final col = ink(mp);
        return Paint()..color = col.withValues(alpha: col.a * mp.alpha * alpha);
      case MiraLinear():
        return Paint()..shader = _shader(mp, palette, alpha, () => _linear(mp, palette, alpha));
      case MiraRadial():
        Float64List? matrix;
        if (mp.box != null) {
          matrix = mp.box!.matrix4;
        } else if (mp.boxed) {
          final b = bounds();
          if (b.width <= 0 || b.height <= 0) return null;
          matrix = MiraBox.boxMatrix(b);
        }
        Shader make() => _radial(mp, palette, alpha, matrix);
        return Paint()..shader = mp.boxed ? make() : _shader(mp, palette, alpha, make);
    }
  }

  Shader _shader(MiraPaint mp, MiraPalette pal, double alpha, Shader Function() make) {
    if (_shaders.length > 256) _shaders.clear();
    return _shaders.putIfAbsent((mp, pal, alpha), make);
  }

  static List<Color> _colors(List<MiraStop> stops, MiraPalette pal, double alpha) => [
    for (final s in stops) pal[s.ink].withValues(alpha: s.alpha * alpha),
  ];

  static Shader _linear(MiraLinear g, MiraPalette pal, double alpha) => ui.Gradient.linear(
    Offset(g.x1, g.y1),
    Offset(g.x2, g.y2),
    _colors(g.stops, pal, alpha),
    [for (final s in g.stops) s.offset],
  );

  static Shader _radial(MiraRadial g, MiraPalette pal, double alpha, Float64List? matrix) =>
      ui.Gradient.radial(
        Offset(g.cx, g.cy),
        g.r,
        _colors(g.stops, pal, alpha),
        [for (final s in g.stops) s.offset],
        TileMode.clamp,
        matrix,
      );

  /// SVG dashing: the pattern runs along each subpath from its start
  /// (an ellipse starts at (cx + rx, cy)), restarting on each one.
  static Path _dash(Path source, List<double> pattern) {
    final out = Path();
    final total = pattern.fold(0.0, (a, b) => a + b);
    if (total <= 0) return source;
    for (final metric in source.computeMetrics()) {
      var d = 0.0;
      var i = 0;
      var on = true;
      while (d < metric.length) {
        final len = pattern[i % pattern.length];
        if (on) out.addPath(metric.extractPath(d, d + len), Offset.zero);
        d += len;
        on = !on;
        i++;
      }
    }
    return out;
  }
}

class _Pass {
  const _Pass(this.palette, this.frame, this.fine, {this.props = true});
  final MiraPalette palette;
  final MiraRigFrame frame;
  final bool fine;
  final bool props;
}
