/// Mira's still artwork as data: a tree of groups, shapes and cached still
/// subtrees that tool/gen_mira.dart generates into `art.g.dart` from a port
/// of the prototype's generators. Colours are [MiraInk] roles, resolved
/// against a [MiraPalette] when drawn; geometry is the generators' own path
/// data, parsed once.
///
/// Coordinates are the prototype's canvas units: 600 x 800, x right, y
/// down, painted far beyond that box (the room runs from x -3000 to 3600).
library;

import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' show Offset, Rect, StrokeCap, StrokeJoin;

import 'package:dutiva_design/wellness.dart' show MiraInk, MiraPalette;
import 'package:flutter/foundation.dart' show immutable;

import '../art.g.dart' show MiraLayer, MiraSlot;

/// A 2-D affine transform `[a b c d e f]`, as SVG writes it:
/// (x, y) -> (a x + c y + e, b x + d y + f).
@immutable
final class MiraAffine {
  const MiraAffine(this.a, this.b, this.c, this.d, this.e, this.f);

  const MiraAffine.translate(double x, double y) : this(1, 0, 0, 1, x, y);

  const MiraAffine.scale(double sx, [double? sy]) : this(sx, 0, 0, sy ?? sx, 0, 0);

  /// SVG's `rotate(deg cx cy)`: degrees, clockwise on screen, about (cx, cy).
  factory MiraAffine.rotate(double degrees, [double cx = 0, double cy = 0]) {
    final r = degrees * (math.pi / 180), cos = math.cos(r), sin = math.sin(r);
    return MiraAffine(cos, sin, -sin, cos, cx - cos * cx + sin * cy, cy - sin * cx - cos * cy);
  }

  /// SVG's `skewX(deg)`.
  factory MiraAffine.skewX(double degrees) =>
      MiraAffine(1, 0, math.tan(degrees * (math.pi / 180)), 1, 0, 0);

  final double a, b, c, d, e, f;

  static const identity = MiraAffine(1, 0, 0, 1, 0, 0);

  /// This transform after [other] is applied: `this * other` maps a point
  /// through [other] first, as an SVG transform list reads left to right.
  MiraAffine operator *(MiraAffine o) => MiraAffine(
    a * o.a + c * o.b,
    b * o.a + d * o.b,
    a * o.c + c * o.d,
    b * o.c + d * o.d,
    a * o.e + c * o.f + e,
    b * o.e + d * o.f + f,
  );

  Offset apply(Offset p) => Offset(a * p.dx + c * p.dy + e, b * p.dx + d * p.dy + f);

  /// Column-major 4 x 4, for `Canvas.transform` and `Path.transform`.
  Float64List get matrix4 => Float64List.fromList([
    a, b, 0, 0, //
    c, d, 0, 0,
    0, 0, 1, 0,
    e, f, 0, 1,
  ]);

  @override
  bool operator ==(Object other) =>
      other is MiraAffine &&
      other.a == a &&
      other.b == b &&
      other.c == c &&
      other.d == d &&
      other.e == e &&
      other.f == f;

  @override
  int get hashCode => Object.hash(a, b, c, d, e, f);

  @override
  String toString() => 'MiraAffine($a, $b, $c, $d, $e, $f)';
}

/// A node of the scene tree.
@immutable
sealed class MiraNode {
  const MiraNode();
}

/// A group. When it has a [layer], the rig may replace its [transform] and
/// its [opacity] every frame. A clip applies after the transform, before
/// the children, in the group's own space.
final class MiraGroup extends MiraNode {
  const MiraGroup(
    this.children, {
    this.layer,
    this.transform,
    this.clip,
    this.opacity = 1,
    this.isolate = false,
  });

  final List<MiraNode> children;

  /// The prototype's id for a group the rig moves.
  final MiraLayer? layer;

  /// The group's transform at rest (the markup's); null is identity.
  final MiraAffine? transform;
  final MiraClip? clip;

  /// Group opacity. With [isolate] the children are composited in a layer
  /// (they overlap: the two cast-shadow groups); without it the opacity
  /// folds into each child's paint, which is exact because the generator
  /// only leaves it so where the children do not overlap (`steam`) or there
  /// is one child (`seatSh`). Such a group never holds a [MiraStill].
  final double opacity;
  final bool isolate;
}

/// A still subtree, drawn once per palette into a picture and replayed:
/// `MiraArt.stills[key]`. Equal subtrees share a key (the near-side hair
/// drawn twice, the two irises, the two palms).
final class MiraStill extends MiraNode {
  const MiraStill(this.key, {this.fine = false});
  final int key;

  /// Fine detail (the hair strands): a painter may leave it out where she
  /// is drawn small.
  final bool fine;
}

/// One shape: geometry, then its fill, then its stroke (SVG's paint order).
final class MiraShape extends MiraNode {
  const MiraShape(this.geometry, {this.fill, this.stroke, this.evenOdd = false, this.transform});
  final MiraGeometry geometry;
  final MiraPaint? fill;
  final MiraStroke? stroke;

  /// `fill-rule="evenodd"`.
  final bool evenOdd;

  /// The shape's own transform (three shapes carry one); never baked into
  /// its coordinates, because a non-uniform scale also squashes strokes.
  final MiraAffine? transform;
}

/// Geometry of a shape or a clip.
@immutable
sealed class MiraGeometry {
  const MiraGeometry();
}

/// Path data `MiraArt.paths[index]`: the generators' own string.
final class MiraPathRef extends MiraGeometry {
  const MiraPathRef(this.index);
  final int index;
}

/// SVG's `<rect>`; `ry` is [rx].
final class MiraRect extends MiraGeometry {
  const MiraRect(this.x, this.y, this.width, this.height, {this.rx = 0});
  final double x, y, width, height, rx;
  Rect get rect => Rect.fromLTWH(x, y, width, height);
}

/// SVG's `<ellipse>`.
final class MiraOval extends MiraGeometry {
  const MiraOval(this.cx, this.cy, this.rx, this.ry);
  final double cx, cy, rx, ry;
  Rect get rect => Rect.fromLTRB(cx - rx, cy - ry, cx + rx, cy + ry);
}

/// SVG's `<circle>`.
final class MiraCircle extends MiraGeometry {
  const MiraCircle(this.cx, this.cy, this.r);
  final double cx, cy, r;
  Rect get rect => Rect.fromCircle(center: Offset(cx, cy), radius: r);
}

/// Geometry the rig writes every frame. [rest] is what the markup gives
/// (the face outline, the attributes of the ellipses the rig edits), drawn
/// when the rig gives nothing; null draws nothing.
final class MiraSlotGeometry extends MiraGeometry {
  const MiraSlotGeometry(this.slot, {this.rest});
  final MiraSlot slot;
  final MiraGeometry? rest;
}

/// A fill or stroke paint.
@immutable
sealed class MiraPaint {
  const MiraPaint();
}

/// One palette colour. [shade] is room.py's `shade()` factor
/// ([MiraPalette.shade]); [alpha] holds the element's static opacity.
final class MiraInkPaint extends MiraPaint {
  const MiraInkPaint(this.ink, {this.shade, this.alpha = 1});
  final MiraInk ink;
  final double? shade;
  final double alpha;
}

/// A linear gradient in the shape's own user space (bounding-box gradients
/// are already resolved there by the generator). Pads at both ends.
final class MiraLinear extends MiraPaint {
  const MiraLinear(this.x1, this.y1, this.x2, this.y2, this.stops);
  final double x1, y1, x2, y2;
  final List<MiraStop> stops;
}

/// A radial gradient. Without a [box], centre and radius are in user space.
/// With one, they are in the unit square of that box (SVG's
/// `objectBoundingBox`), so a non-square box makes the gradient an ellipse:
/// draw it with the box as the shader's matrix ([MiraBox.matrix4]). A
/// radial gradient on a slot whose box changes ([boxed] true, [box] null)
/// takes the box of the geometry drawn that frame.
final class MiraRadial extends MiraPaint {
  const MiraRadial(this.cx, this.cy, this.r, this.stops, {this.box, this.boxed = false});
  final double cx, cy, r;
  final List<MiraStop> stops;
  final MiraBox? box;
  final bool boxed;
}

/// A gradient stop; [alpha] holds `stop-opacity` times the element's static
/// opacity.
final class MiraStop {
  const MiraStop(this.offset, this.ink, {this.alpha = 1});
  final double offset;
  final MiraInk ink;
  final double alpha;
}

/// A bounding box for a radial gradient.
final class MiraBox {
  const MiraBox(this.x, this.y, this.width, this.height);
  final double x, y, width, height;

  /// The unit square to this box, as a shader's local matrix.
  Float64List get matrix4 => boxMatrix(Rect.fromLTWH(x, y, width, height));

  static Float64List boxMatrix(Rect r) => Float64List.fromList([
    r.width, 0, 0, 0, //
    0, r.height, 0, 0,
    0, 0, 1, 0,
    r.left, r.top, 0, 1,
  ]);
}

/// A stroke: paint, width in user units, cap and join (round unless the
/// markup says otherwise), and an optional dash pattern.
final class MiraStroke {
  const MiraStroke(
    this.paint,
    this.width, {
    this.cap = StrokeCap.round,
    this.join = StrokeJoin.round,
    this.dash,
  });
  final MiraPaint paint;
  final double width;
  final StrokeCap cap;
  final StrokeJoin join;
  final List<double>? dash;
}

/// A clip: the union of its geometries (each nonzero). With a [layer], the
/// rig's transform for that layer moves the geometry (`hairRclip`).
final class MiraClip {
  const MiraClip(this.geometries, {this.layer});
  final List<MiraGeometry> geometries;
  final MiraLayer? layer;
}

/// The whole artwork.
final class MiraArt {
  const MiraArt({
    required this.paths,
    required this.stills,
    required this.room,
    required this.figure,
  });

  /// Every distinct path string, once.
  final List<String> paths;

  /// The still subtrees, by key.
  final List<MiraGroup> stills;

  /// The still room (svg#bg): one still.
  final MiraStill room;

  /// The figure drawing (svg#art), back to front: the seat shadow, plant
  /// and steam, her floor shadow, then Mira.
  final MiraGroup figure;
}
