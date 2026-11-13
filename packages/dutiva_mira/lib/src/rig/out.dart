/// What the rig writes each frame, in the form the art painter reads
/// ([MiraRigFrame]): a path per slot, an opacity per slot, a transform per
/// layer. For the goldens it also writes every attribute as the prototype's
/// rig.js does (the same ids, the same strings).
library;

import 'dart:typed_data';
import 'dart:ui' show Offset, Path, Radius, Rect;

import '../../art.dart';
import 'js.dart';

/// One path the rig builds: its commands with the numbers as the
/// prototype prints them (one decimal), drawn as a [Path] when needed, and,
/// when [svg] is on, the prototype's exact string.
///
/// Commands are separated by a space (`M1.0 2.0 C...`), or glued to the
/// numbers before them with [glued] (the jaw and the legs: `M1.0 2.0C...`).
final class RigPath {
  RigPath({bool svg = false, this.glued = false}) : _s = svg ? StringBuffer() : null;

  final StringBuffer? _s;
  final bool glued;

  /// The commands: a code (0 M, 1 L, 2 C, 3 Q, 4 A, 5 Z), then its numbers.
  final ops = <double>[];
  var _x = 0.0, _y = 0.0;
  var _sx = 0.0, _sy = 0.0;
  var _any = false, _endsSpace = false;
  Path? _path;

  /// The prototype's string (empty when [svg] is off).
  String get svg => _s?.toString() ?? '';

  bool get isEmpty => !_any;

  /// The path, built once.
  Path get path => _path ??= _build();

  Path _build() {
    final p = Path();
    var x = 0.0, y = 0.0, sx = 0.0, sy = 0.0;
    final o = ops;
    for (var i = 0; i < o.length;) {
      switch (o[i].toInt()) {
        case 0:
          p.moveTo(x = sx = o[i + 1], y = sy = o[i + 2]);
          i += 3;
        case 1:
          p.lineTo(x = o[i + 1], y = o[i + 2]);
          i += 3;
        case 2:
          p.cubicTo(o[i + 1], o[i + 2], o[i + 3], o[i + 4], x = o[i + 5], y = o[i + 6]);
          i += 7;
        case 3:
          p.quadraticBezierTo(o[i + 1], o[i + 2], x = o[i + 3], y = o[i + 4]);
          i += 5;
        case 4:
          final ex = o[i + 2], ey = o[i + 3];
          // An arc to its own start draws nothing, as in SVG; a radius too
          // small for its chord is scaled up, as in SVG.
          if (ex != x || ey != y) {
            p.arcToPoint(Offset(ex, ey), radius: Radius.circular(o[i + 1]), clockwise: false);
          }
          x = ex;
          y = ey;
          i += 4;
        default:
          p.close();
          x = sx;
          y = sy;
          i += 1;
      }
    }
    return p;
  }

  void _cmd(String letter) {
    final s = _s;
    if (s != null) {
      if (!glued && _any && !_endsSpace) s.write(' ');
      s.write(letter);
      _endsSpace = false;
    }
    _any = true;
  }

  void _pt(double x, double y, String? text) {
    final s = _s;
    if (s == null) return;
    if (text != null) {
      s.write(text);
    } else {
      s
        ..write(jsFixed(x, 1))
        ..write(' ')
        ..write(jsFixed(y, 1));
    }
  }

  void _sp() => _s?.write(' ');

  /// `M` to (x, y); [text] replaces the printed point (the prototype's
  /// literal numbers, such as `M284 606`).
  void m(double x, double y, [String? text]) {
    _cmd('M');
    _pt(x, y, text);
    ops.addAll([0, _x = _sx = quant(x, 10), _y = _sy = quant(y, 10)]);
  }

  void l(double x, double y, [String? text]) {
    _cmd('L');
    _pt(x, y, text);
    ops.addAll([1, _x = quant(x, 10), _y = quant(y, 10)]);
  }

  /// A relative line, `l`.
  void rl(double dx, double dy, [String? text]) {
    _cmd('l');
    _pt(dx, dy, text);
    ops.addAll([1, _x += quant(dx, 10), _y += quant(dy, 10)]);
  }

  void c(double x1, double y1, double x2, double y2, double x, double y, [String? t1, String? t2]) {
    _cmd('C');
    _pt(x1, y1, t1);
    _sp();
    _pt(x2, y2, t2);
    _sp();
    _pt(x, y, null);
    ops.addAll([
      2,
      quant(x1, 10),
      quant(y1, 10),
      quant(x2, 10),
      quant(y2, 10),
      _x = quant(x, 10),
      _y = quant(y, 10),
    ]);
  }

  void q(double x1, double y1, double x, double y) {
    _cmd('Q');
    _pt(x1, y1, null);
    _sp();
    _pt(x, y, null);
    ops.addAll([3, quant(x1, 10), quant(y1, 10), _x = quant(x, 10), _y = quant(y, 10)]);
  }

  /// A circular arc of radius [r] (printed as [rText]), small and
  /// counterclockwise: `A r r 0 0 0 x y`.
  void a(double r, String rText, double x, double y) {
    _cmd('A');
    _s
      ?..write(rText)
      ..write(' ')
      ..write(rText)
      ..write(' 0 0 0 ');
    _pt(x, y, null);
    ops.addAll([4, r, _x = quant(x, 10), _y = quant(y, 10)]);
  }

  void z() {
    _cmd('Z');
    ops.add(5);
    _x = _sx;
    _y = _sy;
  }

  /// The prototype's trailing space after a group (`'... '`), when the
  /// path has anything in it.
  void space() {
    if (_s != null && _any && !_endsSpace) {
      _s.write(' ');
      _endsSpace = true;
    }
  }
}

/// The rig's output for one frame, read by [MiraArtPainter]: everything the
/// rig moves or writes, kept from frame to frame (a part that did not
/// change keeps its paths, so the painter's caches hold).
class MiraRigOutput extends MiraRigFrame {
  MiraRigOutput({this.svg = false});

  /// Also write the prototype's attribute strings ([attrs]).
  final bool svg;

  final _paths = List<Path?>.filled(MiraSlot.values.length, null);
  final _ops = List<List<double>?>.filled(MiraSlot.values.length, null);
  final _opacity = Float64List(MiraSlot.values.length)..fillRange(0, MiraSlot.values.length, 1);
  final _layers = List<MiraAffine?>.filled(MiraLayer.values.length, null);
  final _layerOpacity = List<double?>.filled(MiraLayer.values.length, null);
  final _bounds = <MiraSlot, Rect>{};

  /// Every attribute written so far, by the prototype's `id.attribute`.
  final attrs = <String, String>{};

  /// When set, collects the attributes written until it is cleared.
  Map<String, String>? writes;

  /// Bumped whenever anything the painter reads changes.
  int version = 0;

  @override
  MiraAffine? layerTransform(MiraLayer layer) => _layers[layer.index];

  @override
  double? layerOpacity(MiraLayer layer) => _layerOpacity[layer.index];

  @override
  Path? slotPath(MiraSlot slot) => _paths[slot.index];

  @override
  double slotOpacity(MiraSlot slot) => _opacity[slot.index];

  @override
  Rect? slotBounds(MiraSlot slot) => _bounds[slot];

  /// A new path for a slot (commit it with [put]).
  RigPath begin({bool glued = false}) => RigPath(svg: svg, glued: glued);

  void attr(String key, String value) {
    attrs[key] = value;
    writes?[key] = value;
  }

  /// [slot] draws [p]. When its commands are the ones the slot already
  /// draws, the slot keeps its old [Path] (so the painter's caches, such as
  /// a clip's union, hold). Returns the path the slot draws.
  Path put(MiraSlot slot, RigPath p) {
    final i = slot.index;
    final old = _paths[i], oldOps = _ops[i];
    Path path;
    if (old != null && oldOps != null && _sameOps(oldOps, p.ops)) {
      path = old;
    } else {
      path = _paths[i] = p.path;
      _ops[i] = p.ops;
      version++;
    }
    if (svg) attr('${slot.name}.d', p.svg);
    return path;
  }

  /// [slot] draws [path] (a path shared with another slot, or a constant);
  /// [text] is its string.
  void putPath(MiraSlot slot, Path path, String text) {
    final i = slot.index;
    if (!identical(_paths[i], path)) {
      _paths[i] = path;
      version++;
    }
    _ops[i] = null;
    if (svg) attr('${slot.name}.d', text);
  }

  static bool _sameOps(List<double> a, List<double> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  /// [slot] draws nothing (the prototype writes an empty `d`).
  void clear(MiraSlot slot) {
    if (_paths[slot.index] != null) version++;
    _paths[slot.index] = null;
    _ops[slot.index] = null;
    if (svg) attr('${slot.name}.d', '');
  }

  /// [slot] draws [path], an ellipse the prototype edits by attribute (the
  /// caller writes those for the goldens).
  void shape(MiraSlot slot, Path path) {
    _paths[slot.index] = path;
    _ops[slot.index] = null;
    version++;
  }

  /// The slot's opacity, printed with [digits] decimals as the prototype
  /// does (or [text], when it writes a literal).
  void opacity(MiraSlot slot, double v, int digits, {String? text}) {
    final q = text != null ? double.parse(text) : quant(v, _scale(digits));
    if (_opacity[slot.index] != q) {
      _opacity[slot.index] = q;
      version++;
    }
    if (svg) attr('${slot.name}.opacity', text ?? jsFixed(v, digits));
  }

  void bounds(MiraSlot slot, Rect r) => _bounds[slot] = r;

  void layer(MiraLayer layer, MiraAffine t, String Function()? text) {
    if (_layers[layer.index] != t) {
      _layers[layer.index] = t;
      version++;
    }
    if (svg && text != null) attr('${layer.name}.transform', text());
  }

  /// The layer's opacity, printed with [digits] decimals.
  void setLayerOpacity(MiraLayer layer, double v, int digits) {
    final q = quant(v, _scale(digits));
    if (_layerOpacity[layer.index] != q) {
      _layerOpacity[layer.index] = q;
      version++;
    }
    if (svg) attr('${layer.name}.opacity', jsFixed(v, digits));
  }

  static double _scale(int digits) => switch (digits) {
    0 => 1,
    1 => 10,
    2 => 100,
    3 => 1000,
    _ => 10000,
  };
}
