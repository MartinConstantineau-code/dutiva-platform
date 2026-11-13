// The SVG subset Mira's generators write (port spec, section 1.5), read back
// for the scene builder: elements and attributes, transform lists, and path
// data with its tight bounds (curve extrema, not control points).

import 'dart:math' as math;

/// One element: its tag, attributes in source order, and children.
class El {
  El(this.tag, this.attrs);
  final String tag;
  final Map<String, String> attrs;
  final children = <El>[];

  String? operator [](String name) => attrs[name];
  String? get id => attrs['id'];

  @override
  String toString() => '<$tag${id == null ? '' : '#$id'}>';
}

final _tag = RegExp(r'<(/?)([A-Za-z]+)((?:\s+[A-Za-z][A-Za-z0-9:-]*="[^"]*")*)\s*(/?)>');
final _attr = RegExp(r'([A-Za-z][A-Za-z0-9:-]*)="([^"]*)"');

/// Parses the generators' SVG text. Anything outside the subset (text
/// content, comments, unbalanced tags) is an error.
El parseSvg(String text) {
  final stack = <El>[];
  El? root;
  var pos = 0;
  for (final m in _tag.allMatches(text)) {
    final between = text.substring(pos, m.start);
    if (between.trim().isNotEmpty) throw FormatException('text in the svg', between);
    pos = m.end;
    if (m[1] == '/') {
      final open = stack.removeLast();
      if (open.tag != m[2]) throw FormatException('</${m[2]}> closes <${open.tag}>');
      continue;
    }
    final el = El(m[2]!, {for (final a in _attr.allMatches(m[3]!)) a[1]!: a[2]!});
    if (stack.isEmpty) {
      if (root != null) throw const FormatException('two root elements');
      root = el;
    } else {
      stack.last.children.add(el);
    }
    if (m[4] != '/') stack.add(el);
  }
  if (stack.isNotEmpty || root == null || text.substring(pos).trim().isNotEmpty) {
    throw const FormatException('the svg is not one balanced element');
  }
  return root;
}

/// An affine matrix [a b c d e f]: (x, y) -> (a x + c y + e, b x + d y + f).
typedef Affine = List<double>;

const Affine identity = [1, 0, 0, 1, 0, 0];

Affine multiply(Affine m, Affine n) => [
  m[0] * n[0] + m[2] * n[1],
  m[1] * n[0] + m[3] * n[1],
  m[0] * n[2] + m[2] * n[3],
  m[1] * n[2] + m[3] * n[3],
  m[0] * n[4] + m[2] * n[5] + m[4],
  m[1] * n[4] + m[3] * n[5] + m[5],
];

/// A transform list (`translate(300 330) scale(.72) rotate(-11 133.4 322)`)
/// as one matrix, applied left to right as SVG does.
Affine parseTransform(String s) {
  var m = identity;
  final fns = RegExp(r'([a-zA-Z]+)\(([^)]*)\)').allMatches(s).toList();
  if (fns.isEmpty || s.replaceAll(RegExp(r'([a-zA-Z]+)\(([^)]*)\)'), '').trim().isNotEmpty) {
    throw FormatException('not a transform list', s);
  }
  for (final f in fns) {
    final a = f[2]!.trim().split(RegExp(r'[\s,]+')).map(double.parse).toList();
    final Affine t = switch ((f[1], a.length)) {
      ('translate', 1) => [1, 0, 0, 1, a[0], 0],
      ('translate', 2) => [1, 0, 0, 1, a[0], a[1]],
      ('scale', 1) => [a[0], 0, 0, a[0], 0, 0],
      ('scale', 2) => [a[0], 0, 0, a[1], 0, 0],
      ('rotate', 1) => _rotate(a[0]),
      ('rotate', 3) => multiply(multiply([1, 0, 0, 1, a[1], a[2]], _rotate(a[0])), [
        1,
        0,
        0,
        1,
        -a[1],
        -a[2],
      ]),
      ('skewX', 1) => [1, 0, math.tan(a[0] * math.pi / 180), 1, 0, 0],
      ('matrix', 6) => a,
      _ => throw FormatException('unsupported transform', f[0]),
    };
    m = multiply(m, t);
  }
  return m;
}

Affine _rotate(double deg) {
  final r = deg * math.pi / 180, c = math.cos(r), s = math.sin(r);
  return [c, s, -s, c, 0, 0];
}

/// A box: x, y, width, height.
typedef Box = (double, double, double, double);

final _pathToken = RegExp(r'[A-Za-z]|-?(?:\d+\.?\d*|\.\d+)(?:[eE][-+]?\d+)?');

/// The tight bounds of path data (endpoints and curve extrema). Arcs never
/// carry a bounding-box gradient in this art, so they are refused here.
Box pathBounds(String d) {
  final t = _pathToken.allMatches(d).map((m) => m[0]!).toList();
  var i = 0;
  var cmd = '';
  var x = 0.0, y = 0.0, sx = 0.0, sy = 0.0;
  var minX = double.infinity, minY = double.infinity;
  var maxX = double.negativeInfinity, maxY = double.negativeInfinity;
  void add(double px, double py) {
    minX = math.min(minX, px);
    maxX = math.max(maxX, px);
    minY = math.min(minY, py);
    maxY = math.max(maxY, py);
  }

  double num() => double.parse(t[i++]);
  bool isCmd(String s) => RegExp(r'^[A-Za-z]$').hasMatch(s);

  void cubic(
    double x0,
    double y0,
    double x1,
    double y1,
    double x2,
    double y2,
    double x3,
    double y3,
  ) {
    add(x3, y3);
    for (final (p0, p1, p2, p3, isX) in [(x0, x1, x2, x3, true), (y0, y1, y2, y3, false)]) {
      final a = p1 - p0, b = p2 - p1, c = p3 - p2;
      final qa = a - 2 * b + c, qb = 2 * (b - a), qc = a;
      final roots = <double>[];
      if (qa.abs() < 1e-12) {
        if (qb.abs() > 1e-12) roots.add(-qc / qb);
      } else {
        final disc = qb * qb - 4 * qa * qc;
        if (disc >= 0) {
          final sq = math.sqrt(disc);
          roots
            ..add((-qb + sq) / (2 * qa))
            ..add((-qb - sq) / (2 * qa));
        }
      }
      for (final r in roots) {
        if (r <= 0 || r >= 1) continue;
        final u = 1 - r;
        final v = u * u * u * p0 + 3 * u * u * r * p1 + 3 * u * r * r * p2 + r * r * r * p3;
        if (isX) {
          minX = math.min(minX, v);
          maxX = math.max(maxX, v);
        } else {
          minY = math.min(minY, v);
          maxY = math.max(maxY, v);
        }
      }
    }
  }

  void quad(double x0, double y0, double x1, double y1, double x2, double y2) => cubic(
    x0,
    y0,
    x0 + 2 / 3 * (x1 - x0),
    y0 + 2 / 3 * (y1 - y0),
    x2 + 2 / 3 * (x1 - x2),
    y2 + 2 / 3 * (y1 - y2),
    x2,
    y2,
  );

  while (i < t.length) {
    if (isCmd(t[i])) cmd = t[i++];
    final rel = cmd == cmd.toLowerCase();
    final ox = rel ? x : 0.0, oy = rel ? y : 0.0;
    switch (cmd.toUpperCase()) {
      case 'M':
        x = ox + num();
        y = oy + num();
        sx = x;
        sy = y;
        add(x, y);
        cmd = rel ? 'l' : 'L'; // further pairs are lines
      case 'L':
        x = ox + num();
        y = oy + num();
        add(x, y);
      case 'H':
        x = ox + num();
        add(x, y);
      case 'V':
        y = oy + num();
        add(x, y);
      case 'C':
        final x1 = ox + num(), y1 = oy + num(), x2 = ox + num(), y2 = oy + num();
        final x3 = ox + num(), y3 = oy + num();
        cubic(x, y, x1, y1, x2, y2, x3, y3);
        x = x3;
        y = y3;
      case 'Q':
        final x1 = ox + num(), y1 = oy + num(), x2 = ox + num(), y2 = oy + num();
        quad(x, y, x1, y1, x2, y2);
        x = x2;
        y = y2;
      case 'Z':
        x = sx;
        y = sy;
      default:
        throw FormatException('no bounds for "$cmd" in a bounding-box gradient shape', d);
    }
  }
  return (minX, minY, maxX - minX, maxY - minY);
}
