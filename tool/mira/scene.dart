// From the generators' SVG text to the scene tree the painter draws
// (packages/dutiva_mira/lib/src/art.g.dart), per the port spec, sections
// 1.5, 4 and 5.2:
// - paint inherited from groups is resolved onto every shape;
// - transform lists become one matrix, on groups and on the three shapes
//   that carry one (never baked into coordinates);
// - bounding-box gradients are baked into the shape's own user space (tight
//   bounds, curve extrema), except on rig-drawn geometry, where the painter
//   takes the box each frame (the face fill keeps its rest box);
// - element opacity folds into paint alpha; groups with an opacity become
//   isolated layers; the seat shadow keeps its opacity as a rig input;
// - layers (groups the rig moves) and slots (geometry the rig writes) are
//   named by the prototype's ids;
// - maximal still subtrees become one MiraStill each, equal ones sharing a
//   key; the hair strands are marked fine;
// - unreferenced defs and the empty groups #locks and #earL are dropped.

import 'dart:io';

import 'figure.dart';
import 'palette.dart';
import 'svg.dart';

/// Groups (and three shapes) the rig moves, by the prototype's ids.
const layerIds = {
  'fig', 'headB', 'hairBack', 'body', 'neck', 'head', 'feat', 'blush', 'eyeL', 'irL', //
  'eyeR', 'irR', 'brL', 'brR', 'nose', 'hairSide', 'hairFront', 'hairFrontR', 'hairRclip',
  'hairPart', 'handL', 'handR', 'sHL', 'sHR', 'plant', 'steam', 'seatSh',
};

/// Layers whose opacity the rig drives; their children are never stills.
const foldLayers = {'steam', 'seatSh'};

/// Empty groups the rig touches to no visible effect.
const droppedIds = {'locks', 'earL'};

/// Shapes with markup geometry that the rig rewrites or moves every frame.
const restSlots = {
  'faceFill',
  'faceClip',
  'faceLine',
  'fSL',
  'fSR',
  'tongue',
  'mch',
  'etdL',
  'etdR',
};

// ---------------------------------------------------------------- the tree

sealed class Node {}

class GNode extends Node {
  GNode(
    this.children, {
    this.layer,
    this.transform,
    this.clip,
    this.opacity = 1,
    this.isolate = false,
  });
  List<Node> children;
  final String? layer;
  final Affine? transform;
  final ClipSpec? clip;
  final double opacity;
  final bool isolate;
}

class ShNode extends Node {
  ShNode(
    this.geom, {
    this.fill,
    this.stroke,
    this.evenOdd = false,
    this.transform,
    this.fine = false,
  });
  final Geom geom;
  final PaintSpec? fill;
  final StrokeSpec? stroke;
  final bool evenOdd;
  final Affine? transform;
  final bool fine;
}

class StillNode extends Node {
  StillNode(this.key, {this.fine = false});
  final int key;
  final bool fine;
}

sealed class Geom {}

class PathGeom extends Geom {
  PathGeom(this.d);
  final String d;
}

class RectGeom extends Geom {
  RectGeom(this.x, this.y, this.w, this.h, this.rx);
  final double x, y, w, h, rx;
}

class OvalGeom extends Geom {
  OvalGeom(this.cx, this.cy, this.rx, this.ry);
  final double cx, cy, rx, ry;
}

class CircleGeom extends Geom {
  CircleGeom(this.cx, this.cy, this.r);
  final double cx, cy, r;
}

class SlotGeom extends Geom {
  SlotGeom(this.slot, this.rest);
  final String slot;
  final Geom? rest;
}

sealed class PaintSpec {}

class InkSpec extends PaintSpec {
  InkSpec(this.ink, this.shade, this.alpha);
  final String ink;
  final double? shade;
  final double alpha;
}

class Stop {
  Stop(this.offset, this.ink, this.alpha);
  final double offset;
  final String ink;
  final double alpha;
}

class LinearSpec extends PaintSpec {
  LinearSpec(this.x1, this.y1, this.x2, this.y2, this.stops);
  final double x1, y1, x2, y2;
  final List<Stop> stops;
}

class RadialSpec extends PaintSpec {
  RadialSpec(this.cx, this.cy, this.r, this.stops, {this.box, this.boxed = false});
  final double cx, cy, r;
  final List<Stop> stops;
  final Box? box;
  final bool boxed;
}

class StrokeSpec {
  StrokeSpec(this.paint, this.width, this.cap, this.join, this.dash);
  final PaintSpec paint;
  final double width;
  final String cap;
  final String join;
  final List<double>? dash;
}

class ClipSpec {
  ClipSpec(this.geoms, this.layer);
  final List<Geom> geoms;
  final String? layer;
  bool get isStatic => layer == null && geoms.every((g) => g is! SlotGeom);
}

/// Inherited presentation attributes (SVG initial values).
class Style {
  const Style({
    this.fill = '#000',
    this.stroke = 'none',
    this.width = 1,
    this.cap = 'butt',
    this.join = 'miter',
    this.fillRule = 'nonzero',
    this.dash,
  });
  final String fill, stroke, cap, join, fillRule;
  final double width;
  final String? dash;

  Style apply(El e) => Style(
    fill: e['fill'] ?? fill,
    stroke: e['stroke'] ?? stroke,
    width: e['stroke-width'] != null ? double.parse(e['stroke-width']!) : width,
    cap: e['stroke-linecap'] ?? cap,
    join: e['stroke-linejoin'] ?? join,
    fillRule: e['fill-rule'] ?? fillRule,
    dash: e['stroke-dasharray'] ?? dash,
  );
}

// ---------------------------------------------------------------- building

class SceneBuilder {
  SceneBuilder(this.tokens, this.strands);
  final MiraTokens tokens;
  final Set<String> strands;

  final layers = <String>[];
  final slots = <String>[];
  final layerRest = <String, Affine>{};
  final slotRest = <String, Geom>{};
  final usedDefs = <String>{};
  late Map<String, El> _defs;

  /// One drawing: the root group after `<defs>`.
  GNode build(El svg) {
    final defs = svg.children.where((e) => e.tag == 'defs').single;
    _defs = {for (final e in defs.children) e.id!: e};
    final root = svg.children.where((e) => e.tag == 'g').single;
    final node = _group(root, const Style());
    final unused = _defs.keys.where((id) => !usedDefs.contains(id)).toList();
    if (unused.isNotEmpty) stderr.writeln('gen_mira: unreferenced defs dropped: $unused');
    return node;
  }

  void _addLayer(String id, Affine? rest) {
    if (layers.contains(id)) throw StateError('layer $id twice');
    layers.add(id);
    if (rest != null) layerRest[id] = rest;
  }

  void _addSlot(String id, Geom? rest) {
    if (slots.contains(id)) throw StateError('slot $id twice');
    slots.add(id);
    if (rest != null) slotRest[id] = rest;
  }

  GNode _group(El g, Style inherited) {
    final style = inherited.apply(g);
    final id = g.id;
    final layer = id != null && layerIds.contains(id) ? id : null;
    final transform = g['transform'] == null ? null : parseTransform(g['transform']!);
    if (layer != null) _addLayer(layer, transform);
    final clip = g['clip-path'] == null ? null : _clip(g['clip-path']!);
    final opacity = g['opacity'] == null ? 1.0 : double.parse(g['opacity']!);
    final children = <Node>[];
    for (final c in g.children) {
      if (c.tag == 'g') {
        if (droppedIds.contains(c.id)) {
          if (c.children.isNotEmpty) throw StateError('#${c.id} is not empty');
          continue;
        }
        children.add(_group(c, style));
      } else {
        children.add(_shapeOrLayer(c, style));
      }
    }
    return GNode(
      children,
      layer: layer,
      transform: transform,
      clip: clip,
      opacity: opacity,
      // A static group opacity: its children overlap (the two cast shadows).
      isolate: opacity != 1 && !foldLayers.contains(layer),
    );
  }

  Node _shapeOrLayer(El e, Style inherited) {
    final id = e.id;
    if (id != null && layerIds.contains(id)) {
      // A shape the rig moves (sHL, sHR) or fades (seatSh): a one-child layer.
      final transform = e['transform'] == null ? null : parseTransform(e['transform']!);
      _addLayer(id, transform);
      final opacity = e['opacity'] == null ? 1.0 : double.parse(e['opacity']!);
      if (opacity != 1 && !foldLayers.contains(id)) throw StateError('#$id: opacity on a layer');
      final shape = _shape(e, inherited, skipOpacity: true, skipTransform: true);
      return GNode([shape], layer: id, transform: transform, opacity: opacity);
    }
    return _shape(e, inherited);
  }

  ShNode _shape(El e, Style inherited, {bool skipOpacity = false, bool skipTransform = false}) {
    final style = inherited.apply(e);
    final id = e.id;
    final raw = _geometry(e);
    final isSlot = id != null && (restSlots.contains(id) || (e.tag == 'path' && e['d'] == null));
    if (isSlot) _addSlot(id, raw);
    Geom geom = isSlot ? SlotGeom(id, raw) : (raw ?? (throw StateError('${e.tag}: no geometry')));
    final opacity = skipOpacity || e['opacity'] == null ? 1.0 : double.parse(e['opacity']!);
    final strokeOpacity = e['stroke-opacity'] == null ? 1.0 : double.parse(e['stroke-opacity']!);
    Box? ownBox() => _box(geom);
    final fill = _paint(style.fill, opacity, ownBox, geom);
    final stroke = _paint(style.stroke, opacity * strokeOpacity, ownBox, geom);
    if (opacity != 1 && fill != null && stroke != null) {
      throw StateError('${e.tag}#$id: opacity on a shape with fill and stroke needs a layer');
    }
    if (style.fill == '#000') throw StateError('${e.tag}#$id falls back to SVG\'s black fill');
    final dash = style.dash?.trim().split(RegExp(r'[\s,]+')).map(double.parse).toList();
    if (dash != null && geom is OvalGeom) {
      // As explicit arcs starting at (cx + rx, cy) and running as SVG's
      // ellipse does, so the dash pattern starts where the browser's does.
      final g = geom;
      String n(double v) => _n(v);
      final a = 'A${n(g.rx)} ${n(g.ry)} 0 0 1';
      geom = PathGeom(
        'M${n(g.cx + g.rx)} ${n(g.cy)} $a ${n(g.cx)} ${n(g.cy + g.ry)} $a ${n(g.cx - g.rx)} ${n(g.cy)} '
        '$a ${n(g.cx)} ${n(g.cy - g.ry)} $a ${n(g.cx + g.rx)} ${n(g.cy)} Z',
      );
    }
    return ShNode(
      geom,
      fill: fill,
      stroke: stroke == null ? null : StrokeSpec(stroke, style.width, style.cap, style.join, dash),
      evenOdd: style.fillRule == 'evenodd',
      transform: skipTransform || e['transform'] == null ? null : parseTransform(e['transform']!),
      fine: geom is PathGeom && strands.contains(geom.d),
    );
  }

  double _attr(El e, String name) => e[name] == null ? 0 : double.parse(e[name]!);

  Geom? _geometry(El e) => switch (e.tag) {
    'path' => e['d'] == null ? null : PathGeom(e['d']!),
    'rect' => RectGeom(
      _attr(e, 'x'),
      _attr(e, 'y'),
      _attr(e, 'width'),
      _attr(e, 'height'),
      _attr(e, 'rx'),
    ),
    'ellipse' => OvalGeom(_attr(e, 'cx'), _attr(e, 'cy'), _attr(e, 'rx'), _attr(e, 'ry')),
    'circle' => CircleGeom(_attr(e, 'cx'), _attr(e, 'cy'), _attr(e, 'r')),
    _ => throw StateError('unsupported element <${e.tag}>'),
  };

  /// A shape's tight box in its own coordinates (before its transform).
  Box? _box(Geom? g) => switch (g) {
    PathGeom(:final d) => pathBounds(d),
    RectGeom(:final x, :final y, :final w, :final h) => (x, y, w, h),
    OvalGeom(:final cx, :final cy, :final rx, :final ry) => (cx - rx, cy - ry, 2 * rx, 2 * ry),
    CircleGeom(:final cx, :final cy, :final r) => (cx - r, cy - r, 2 * r, 2 * r),
    SlotGeom(:final slot, :final rest) =>
      // The face fill keeps its rest box: the jaw grows it by at most 3.4
      // units, an invisible 1.7% (port spec, 1.5). Other slots: per frame.
      slot == 'faceFill' ? _box(rest) : null,
    null => null,
  };

  PaintSpec? _paint(String value, double alpha, Box? Function() boxOf, Geom? geom) {
    if (value == 'none') return null;
    if (value.startsWith('@')) {
      final (ink, f) = tokens.parseRef(value);
      return InkSpec(ink.name, f, alpha);
    }
    final m = RegExp(r'^url\(#([A-Za-z0-9]+)\)$').firstMatch(value);
    if (m == null) throw StateError('paint "$value" is not a colour reference or a gradient');
    final g = _defs[m[1]!];
    if (g == null) throw StateError('no gradient ${m[1]}');
    usedDefs.add(g.id!);
    final user = g['gradientUnits'] == 'userSpaceOnUse';
    final stops = [
      for (final s in g.children)
        Stop(
          double.parse(s['offset']!),
          tokens.parseRef(s['stop-color']!).$1.name,
          (s['stop-opacity'] == null ? 1.0 : double.parse(s['stop-opacity']!)) * alpha,
        ),
    ];
    if (tokens.parseRef(g.children.first['stop-color']!).$2 != null) {
      throw StateError('a shaded colour in a gradient');
    }
    double at(String name, double dflt) => g[name] == null ? dflt : double.parse(g[name]!);
    final slot = geom is SlotGeom;
    final box = user ? null : boxOf();
    if (g.tag == 'linearGradient') {
      final (x1, y1, x2, y2) = (at('x1', 0), at('y1', 0), at('x2', 1), at('y2', 0));
      if (user) return LinearSpec(x1, y1, x2, y2, stops);
      if (box == null) throw StateError('a bounding-box linear gradient on rig geometry');
      if (x1 != x2 && y1 != y2) throw StateError('a diagonal bounding-box gradient');
      final (bx, by, bw, bh) = box;
      return LinearSpec(bx + x1 * bw, by + y1 * bh, bx + x2 * bw, by + y2 * bh, stops);
    }
    final (cx, cy, r) = (at('cx', .5), at('cy', .5), at('r', .5));
    if (g['fx'] != null || g['fy'] != null) throw StateError('a focal point');
    if (user) return RadialSpec(cx, cy, r, stops);
    if (box == null && !slot) throw StateError('no box for ${g.id}');
    return RadialSpec(cx, cy, r, stops, box: box, boxed: box == null);
  }

  ClipSpec _clip(String value) {
    final m = RegExp(r'^url\(#([A-Za-z0-9]+)\)$').firstMatch(value)!;
    final c = _defs[m[1]!]!;
    usedDefs.add(c.id!);
    String? layer;
    final geoms = <Geom>[];
    for (final e in c.children) {
      final id = e.id;
      if (e['transform'] != null) throw StateError('a transformed clip child');
      final g = _geometry(e);
      if (id != null && layerIds.contains(id)) {
        if (!layers.contains(id)) _addLayer(id, null);
        layer = id;
        geoms.add(g!);
      } else if (id != null) {
        if (!slots.contains(id)) _addSlot(id, g);
        geoms.add(SlotGeom(id, g));
      } else {
        geoms.add(g!);
      }
    }
    return ClipSpec(geoms, layer);
  }
}

// ---------------------------------------------------------------- stills

bool isStill(Node n) => switch (n) {
  ShNode(:final geom) => geom is! SlotGeom,
  GNode(:final layer, :final clip, :final children) =>
    layer == null && (clip == null || clip.isStatic) && children.every(isStill),
  StillNode() => false,
};

class Stills {
  Stills(this.emitter);
  final Emitter emitter;
  final keys = <String, int>{};
  final contents = <String>[];

  int key(List<Node> nodes) {
    final text = emitter.group(GNode(nodes));
    return keys.putIfAbsent(text, () {
      contents.add(text);
      return contents.length - 1;
    });
  }

  /// Replaces every maximal run of still children (of one fineness) by a
  /// reference to a shared still.
  Node extract(Node n) {
    if (n is! GNode) return n;
    if (foldLayers.contains(n.layer)) return n; // shapes stay shapes: the rig fades them
    final out = <Node>[];
    var run = <Node>[];
    var runFine = false;
    void flush() {
      if (run.isNotEmpty) out.add(StillNode(key(run), fine: runFine));
      run = [];
    }

    for (final c in n.children) {
      if (isStill(c)) {
        final fine = c is ShNode && c.fine;
        if (run.isNotEmpty && fine != runFine) flush();
        runFine = fine;
        run.add(c);
      } else {
        flush();
        out.add(extract(c));
      }
    }
    flush();
    n.children = out;
    return n;
  }
}

// ---------------------------------------------------------------- Dart text

/// A number as a short Dart literal: geometry to 1e-6, ints without `.0`.
String _n(num v) {
  final r = (v * 1e6).round() / 1e6;
  if (r == r.roundToDouble() && r.abs() < 1e15) return '${r.toInt()}';
  final s = r.toString();
  return s.startsWith('0.') ? s.substring(1) : (s.startsWith('-0.') ? '-${s.substring(2)}' : s);
}

class Emitter {
  final paths = <String>[];
  final _pathIndex = <String, int>{};

  int pathRef(String d) => _pathIndex.putIfAbsent(d, () {
    paths.add(d);
    return paths.length - 1;
  });

  String node(Node n) => switch (n) {
    GNode() => group(n),
    ShNode() => shape(n),
    StillNode(:final key, :final fine) => 'MiraStill($key${fine ? ', fine: true' : ''})',
  };

  String group(GNode g) {
    final args = [
      '[${g.children.map(node).join(', ')}${g.children.isEmpty ? '' : ','}]',
      if (g.layer != null) 'layer: MiraLayer.${g.layer}',
      if (g.transform != null) 'transform: ${affine(g.transform!)}',
      if (g.clip != null) 'clip: ${clip(g.clip!)}',
      if (g.opacity != 1) 'opacity: ${_n(g.opacity)}',
      if (g.isolate) 'isolate: true',
    ];
    return 'MiraGroup(${args.join(', ')})';
  }

  String shape(ShNode s) {
    final args = [
      geom(s.geom),
      if (s.fill != null) 'fill: ${paint(s.fill!)}',
      if (s.stroke != null) 'stroke: ${stroke(s.stroke!)}',
      if (s.evenOdd) 'evenOdd: true',
      if (s.transform != null) 'transform: ${affine(s.transform!)}',
    ];
    return 'MiraShape(${args.join(', ')})';
  }

  String affine(Affine m) => 'MiraAffine(${m.map(_n).join(', ')})';

  String geom(Geom g) => switch (g) {
    PathGeom(:final d) => 'MiraPathRef(${pathRef(d)})',
    RectGeom(:final x, :final y, :final w, :final h, :final rx) =>
      'MiraRect(${_n(x)}, ${_n(y)}, ${_n(w)}, ${_n(h)}${rx != 0 ? ', rx: ${_n(rx)}' : ''})',
    OvalGeom(:final cx, :final cy, :final rx, :final ry) =>
      'MiraOval(${_n(cx)}, ${_n(cy)}, ${_n(rx)}, ${_n(ry)})',
    CircleGeom(:final cx, :final cy, :final r) => 'MiraCircle(${_n(cx)}, ${_n(cy)}, ${_n(r)})',
    SlotGeom(:final slot) => 'MiraSlotGeometry(MiraSlot.$slot${_restArg(slot)})',
  };

  /// Slot rest geometry lives in [miraSlotRest]; the tree refers to it.
  final slotRest = <String, Geom>{};
  String _restArg(String slot) => slotRest.containsKey(slot) ? ', rest: _rest${_cap(slot)}' : '';

  String paint(PaintSpec p) => switch (p) {
    InkSpec(:final ink, :final shade, :final alpha) =>
      'MiraInkPaint(MiraInk.$ink${shade != null ? ', shade: ${_n(shade)}' : ''}'
          '${alpha != 1 ? ', alpha: ${_n(alpha)}' : ''})',
    LinearSpec(:final x1, :final y1, :final x2, :final y2, :final stops) =>
      'MiraLinear(${_n(x1)}, ${_n(y1)}, ${_n(x2)}, ${_n(y2)}, ${_stops(stops)})',
    RadialSpec(:final cx, :final cy, :final r, :final stops, :final box, :final boxed) =>
      'MiraRadial(${_n(cx)}, ${_n(cy)}, ${_n(r)}, ${_stops(stops)}'
          '${box != null ? ', box: MiraBox(${_n(box.$1)}, ${_n(box.$2)}, ${_n(box.$3)}, ${_n(box.$4)})' : ''}'
          '${boxed ? ', boxed: true' : ''})',
  };

  String _stops(List<Stop> stops) =>
      '[${stops.map((s) => 'MiraStop(${_n(s.offset)}, MiraInk.${s.ink}${s.alpha != 1 ? ', alpha: ${_n(s.alpha)}' : ''})').join(', ')}]';

  String stroke(StrokeSpec s) {
    final args = [
      paint(s.paint),
      _n(s.width),
      if (s.cap != 'round') 'cap: StrokeCap.${s.cap}',
      if (s.join != 'round') 'join: StrokeJoin.${s.join}',
      if (s.dash != null) 'dash: [${s.dash!.map(_n).join(', ')}]',
    ];
    return 'MiraStroke(${args.join(', ')})';
  }

  String clip(ClipSpec c) =>
      'MiraClip([${c.geoms.map(geom).join(', ')}]${c.layer != null ? ', layer: MiraLayer.${c.layer}' : ''})';
}

String _cap(String s) => '${s[0].toUpperCase()}${s.substring(1)}';

/// A long path string as adjacent literals broken at commands, so the
/// generated file stays within the format width and diffs stay local.
String _pathLiteral(String d) {
  const width = 84;
  final parts = <String>[];
  var start = 0;
  while (d.length - start > width) {
    var cut = -1;
    for (var i = start + width; i > start + 20; i--) {
      if (RegExp('[A-Za-z]').hasMatch(d[i]) && d[i - 1] == ' ') {
        cut = i;
        break;
      }
    }
    if (cut < 0) {
      cut = d.lastIndexOf(' ', start + width);
      if (cut <= start) break;
      cut += 1;
    }
    parts.add(d.substring(start, cut));
    start = cut;
  }
  parts.add(d.substring(start));
  return parts.map((p) => "'$p'").join('\n      ');
}

// ---------------------------------------------------------------- art.g.dart

String buildArtDart(Drawings d, MiraTokens tokens, {String Function(String)? format}) {
  final b = SceneBuilder(tokens, d.strands.toSet());
  final room = b.build(parseSvg(d.room));
  final figure = b.build(parseSvg(d.figure));
  if (!isStill(room)) throw StateError('the room has moving parts');
  for (final id in layerIds) {
    if (!b.layers.contains(id)) throw StateError('layer $id not found');
  }
  final e = Emitter()..slotRest.addAll(b.slotRest);
  final stills = Stills(e);
  final roomKey = stills.key(room.children);
  stills.extract(figure);
  final figureText = e.group(figure);

  final out = StringBuffer()
    ..writeln(
      '// GENERATED by tool/gen_mira.dart (a port of the Mira handoff\'s avatar generators, '
      '2026-11-12;',
    )
    ..writeln('// original artwork, no third-party art) from tool/mira/*.dart and')
    ..writeln('// packages/dutiva_design/tokens/mira.json. Do not edit.')
    ..writeln()
    ..writeln("import 'dart:ui' show StrokeCap;")
    ..writeln()
    ..writeln("import 'package:dutiva_design/wellness.dart' show MiraInk;")
    ..writeln()
    ..writeln("import 'art/model.dart';")
    ..writeln()
    ..writeln('/// Groups the rig moves, by the prototype\'s ids, in drawing order. The rig')
    ..writeln('/// replaces a layer\'s transform (and, for `steam` and `seatSh`, its opacity);')
    ..writeln('/// [miraLayerRest] holds each one\'s markup transform.')
    ..writeln('enum MiraLayer { ${b.layers.join(', ')} }')
    ..writeln()
    ..writeln('/// Shapes and clip children whose geometry the rig writes every frame, in')
    ..writeln('/// drawing order. [miraSlotRest] holds what the markup gives some of them.')
    ..writeln('enum MiraSlot { ${b.slots.join(', ')} }')
    ..writeln()
    ..writeln('/// The face outline (face.py\'s `FACE`), the jaw\'s input: the rig lowers')
    ..writeln('/// every y below 326 and writes the result to [MiraSlot.faceFill],')
    ..writeln('/// [MiraSlot.faceClip] and [MiraSlot.faceLine].')
    ..writeln('const miraFaceOutline =')
    ..writeln('    ${_pathLiteral(d.faceOutline)};')
    ..writeln()
    ..writeln('/// Each layer\'s transform at rest (the markup\'s), for the layers that have one.')
    ..writeln('const miraLayerRest = <MiraLayer, MiraAffine>{');
  for (final MapEntry(:key, :value) in b.layerRest.entries) {
    out.writeln('  MiraLayer.$key: ${e.affine(value)},');
  }
  out
    ..writeln('};')
    ..writeln()
    ..writeln('/// What the markup gives a slot: the face outline, the ellipses and circles')
    ..writeln('/// the rig edits (it writes some of their attributes and keeps the rest).')
    ..writeln('const miraSlotRest = <MiraSlot, MiraGeometry>{');
  for (final key in b.slotRest.keys) {
    out.writeln('  MiraSlot.$key: _rest${_cap(key)},');
  }
  out.writeln('};');
  out.writeln();
  for (final MapEntry(:key, :value) in b.slotRest.entries) {
    out.writeln('const _rest${_cap(key)} = ${e.geom(value)};');
  }
  out
    ..writeln()
    ..writeln('/// Mira\'s still artwork: the room (svg#bg) and the figure (svg#art).')
    ..writeln('const miraArt = MiraArt(')
    ..writeln('  paths: _paths,')
    ..writeln('  stills: _stills,')
    ..writeln('  room: MiraStill($roomKey),')
    ..writeln('  figure: _figure,')
    ..writeln(');')
    ..writeln()
    ..writeln('const _figure = $figureText;')
    ..writeln()
    ..writeln('const _stills = <MiraGroup>[');
  for (final (i, s) in stills.contents.indexed) {
    out.writeln('  // $i');
    out.writeln('  $s,');
  }
  out
    ..writeln('];')
    ..writeln()
    ..writeln('const _paths = <String>[');
  for (final (i, p) in e.paths.indexed) {
    out.writeln('  // $i');
    out.writeln('  ${_pathLiteral(p)},');
  }
  out.writeln('];');
  final text = out.toString();
  return format == null ? text : format(text);
}
