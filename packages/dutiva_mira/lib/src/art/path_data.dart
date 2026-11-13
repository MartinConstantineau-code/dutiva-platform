/// SVG path data as the generators and the rig write it: `M L H V C Q A Z`
/// and their relative forms, numbers separated by spaces or commas.
library;

import 'dart:math' as math;
import 'dart:ui' show Offset, Path, PathFillType, Radius, Rect;

final _token = RegExp(r'[A-Za-z]|-?(?:\d+\.?\d*|\.\d+)(?:[eE][-+]?\d+)?');

/// Parses path data into a [Path]. SVG arcs map to [Path.arcToPoint]
/// (sweep 1 is clockwise on screen, y down); a radius too small for its
/// chord is scaled up, as SVG does.
Path miraParsePath(String d, {bool evenOdd = false}) {
  final path = Path()..fillType = evenOdd ? PathFillType.evenOdd : PathFillType.nonZero;
  _walk(d, _PathSink(path));
  return path;
}

/// The tight bounds of path data: endpoints and curve extrema, not control
/// points (what SVG's bounding box for a gradient is). Arcs count their end
/// points and the extremes of their circle where the arc passes them.
Rect miraTightBounds(String d) {
  final b = _BoundsSink();
  _walk(d, b);
  return b.rect;
}

abstract class _Sink {
  void moveTo(double x, double y);
  void lineTo(double x, double y);
  void cubicTo(double x1, double y1, double x2, double y2, double x3, double y3);
  void quadTo(double x1, double y1, double x2, double y2);
  void arcTo(double rx, double ry, double rot, bool large, bool sweep, double x, double y);
  void close();
}

void _walk(String d, _Sink sink) {
  final t = _token.allMatches(d).map((m) => m[0]!).toList();
  var i = 0;
  var cmd = '';
  var x = 0.0, y = 0.0, sx = 0.0, sy = 0.0;
  double n() => double.parse(t[i++]);
  bool isCmd(String s) => s.length == 1 && RegExp('[A-Za-z]').hasMatch(s);
  while (i < t.length) {
    if (isCmd(t[i])) {
      cmd = t[i++];
    } else if (cmd.isEmpty) {
      throw FormatException('path data starts with a number', d);
    }
    final rel = cmd.toLowerCase() == cmd;
    final ox = rel ? x : 0.0, oy = rel ? y : 0.0;
    switch (cmd.toUpperCase()) {
      case 'M':
        x = ox + n();
        y = oy + n();
        sx = x;
        sy = y;
        sink.moveTo(x, y);
        cmd = rel ? 'l' : 'L';
      case 'L':
        x = ox + n();
        y = oy + n();
        sink.lineTo(x, y);
      case 'H':
        x = ox + n();
        sink.lineTo(x, y);
      case 'V':
        y = oy + n();
        sink.lineTo(x, y);
      case 'C':
        final x1 = ox + n(), y1 = oy + n(), x2 = ox + n(), y2 = oy + n();
        x = ox + n();
        y = oy + n();
        sink.cubicTo(x1, y1, x2, y2, x, y);
      case 'Q':
        final x1 = ox + n(), y1 = oy + n();
        x = ox + n();
        y = oy + n();
        sink.quadTo(x1, y1, x, y);
      case 'A':
        final rx = n(), ry = n(), rot = n(), large = n() != 0, sweep = n() != 0;
        final from = (x, y);
        x = ox + n();
        y = oy + n();
        if (from == (x, y)) break; // SVG: an arc to its own start draws nothing
        sink.arcTo(rx, ry, rot, large, sweep, x, y);
      case 'Z':
        sink.close();
        x = sx;
        y = sy;
      default:
        throw FormatException('unsupported path command "$cmd"', d);
    }
  }
}

class _PathSink implements _Sink {
  _PathSink(this.p);
  final Path p;
  @override
  void moveTo(double x, double y) => p.moveTo(x, y);
  @override
  void lineTo(double x, double y) => p.lineTo(x, y);
  @override
  void cubicTo(double x1, double y1, double x2, double y2, double x3, double y3) =>
      p.cubicTo(x1, y1, x2, y2, x3, y3);
  @override
  void quadTo(double x1, double y1, double x2, double y2) => p.quadraticBezierTo(x1, y1, x2, y2);
  @override
  void arcTo(double rx, double ry, double rot, bool large, bool sweep, double x, double y) {
    if (rx == 0 || ry == 0) {
      p.lineTo(x, y);
    } else {
      p.arcToPoint(
        Offset(x, y),
        radius: Radius.elliptical(rx.abs(), ry.abs()),
        rotation: rot,
        largeArc: large,
        clockwise: sweep,
      );
    }
  }

  @override
  void close() => p.close();
}

class _BoundsSink implements _Sink {
  var _minX = double.infinity, _minY = double.infinity;
  var _maxX = double.negativeInfinity, _maxY = double.negativeInfinity;
  var _x = 0.0, _y = 0.0, _sx = 0.0, _sy = 0.0;

  Rect get rect => _minX > _maxX ? Rect.zero : Rect.fromLTRB(_minX, _minY, _maxX, _maxY);

  void _add(double x, double y) {
    _minX = math.min(_minX, x);
    _maxX = math.max(_maxX, x);
    _minY = math.min(_minY, y);
    _maxY = math.max(_maxY, y);
  }

  @override
  void moveTo(double x, double y) {
    _add(x, y);
    _x = _sx = x;
    _y = _sy = y;
  }

  @override
  void lineTo(double x, double y) {
    _add(x, y);
    _x = x;
    _y = y;
  }

  @override
  void cubicTo(double x1, double y1, double x2, double y2, double x3, double y3) {
    _extrema(_x, x1, x2, x3, _y, y1, y2, y3);
    lineTo(x3, y3);
  }

  @override
  void quadTo(double x1, double y1, double x2, double y2) => cubicTo(
    _x + 2 / 3 * (x1 - _x),
    _y + 2 / 3 * (y1 - _y),
    x2 + 2 / 3 * (x1 - x2),
    y2 + 2 / 3 * (y1 - y2),
    x2,
    y2,
  );

  void _extrema(
    double x0,
    double x1,
    double x2,
    double x3,
    double y0,
    double y1,
    double y2,
    double y3,
  ) {
    for (final (p0, p1, p2, p3, isX) in [(x0, x1, x2, x3, true), (y0, y1, y2, y3, false)]) {
      final a = p1 - p0, b = p2 - p1, c = p3 - p2;
      final qa = a - 2 * b + c, qb = 2 * (b - a);
      final roots = <double>[];
      if (qa.abs() < 1e-12) {
        if (qb.abs() > 1e-12) roots.add(-a / qb);
      } else {
        final disc = qb * qb - 4 * qa * a;
        if (disc >= 0) {
          final s = math.sqrt(disc);
          roots
            ..add((-qb + s) / (2 * qa))
            ..add((-qb - s) / (2 * qa));
        }
      }
      for (final r in roots) {
        if (r <= 0 || r >= 1) continue;
        final u = 1 - r;
        final v = u * u * u * p0 + 3 * u * u * r * p1 + 3 * u * r * r * p2 + r * r * r * p3;
        if (isX) {
          _minX = math.min(_minX, v);
          _maxX = math.max(_maxX, v);
        } else {
          _minY = math.min(_minY, v);
          _maxY = math.max(_maxY, v);
        }
      }
    }
  }

  @override
  void arcTo(double rx, double ry, double rot, bool large, bool sweep, double x, double y) {
    // Circular, unrotated arcs only in this art; others count their end
    // points and the box of their full ellipse, which bounds them.
    if (rot == 0 && rx == ry && rx > 0) {
      final c = _arcCentre(_x, _y, x, y, rx, large, sweep);
      if (c != null) {
        final (cx, cy, r, a0, sweepAngle) = c;
        for (final (px, py, ang) in [
          (cx + r, cy, 0.0),
          (cx, cy + r, math.pi / 2),
          (cx - r, cy, math.pi),
          (cx, cy - r, 3 * math.pi / 2),
        ]) {
          if (_onArc(ang, a0, sweepAngle)) _add(px, py);
        }
      }
    } else {
      final r = math.max(rx, ry);
      _add((_x + x) / 2 - r, (_y + y) / 2 - r);
      _add((_x + x) / 2 + r, (_y + y) / 2 + r);
    }
    lineTo(x, y);
  }

  @override
  void close() {
    _x = _sx;
    _y = _sy;
  }
}

/// SVG's arc to centre parameterisation for a circle of radius [r] (scaled
/// up if too small): centre, radius, start angle and signed sweep.
(double, double, double, double, double)? _arcCentre(
  double x1,
  double y1,
  double x2,
  double y2,
  double r,
  bool large,
  bool sweep,
) {
  final dx = (x1 - x2) / 2, dy = (y1 - y2) / 2;
  final d2 = dx * dx + dy * dy;
  if (d2 == 0) return null;
  var rr = r;
  if (d2 > rr * rr) rr = math.sqrt(d2);
  var k = math.sqrt(math.max(0, (rr * rr - d2) / d2));
  if (large == sweep) k = -k;
  final cxp = k * dy, cyp = -k * dx;
  final cx = cxp + (x1 + x2) / 2, cy = cyp + (y1 + y2) / 2;
  final a0 = math.atan2(y1 - cy, x1 - cx);
  final a1 = math.atan2(y2 - cy, x2 - cx);
  var delta = a1 - a0;
  if (sweep && delta < 0) delta += 2 * math.pi;
  if (!sweep && delta > 0) delta -= 2 * math.pi;
  return (cx, cy, rr, a0, delta);
}

bool _onArc(double angle, double start, double sweep) {
  var t = (angle - start) % (2 * math.pi);
  if (sweep < 0) t = (start - angle) % (2 * math.pi);
  return t > 0 && t < sweep.abs();
}
