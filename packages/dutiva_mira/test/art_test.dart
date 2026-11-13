// The generated scene tree (lib/src/art.g.dart): its structure is what the
// rig relies on. The SVG goldens beside it are checked by
// `dart run tool/gen_mira.dart --check`.

import 'package:dutiva_mira/art.dart';
import 'package:flutter_test/flutter_test.dart';

/// Every shape under [n], stills expanded.
Iterable<MiraShape> shapes(MiraNode n) sync* {
  switch (n) {
    case MiraShape():
      yield n;
    case MiraGroup(:final children):
      for (final c in children) {
        yield* shapes(c);
      }
    case MiraStill(:final key):
      yield* shapes(miraArt.stills[key]);
  }
}

Iterable<MiraNode> nodes(MiraNode n) sync* {
  yield n;
  if (n is MiraGroup) {
    for (final c in n.children) {
      yield* nodes(c);
    }
  }
}

MiraGroup layer(MiraLayer l) =>
    nodes(miraArt.figure).whereType<MiraGroup>().singleWhere((g) => g.layer == l);

List<int> stillKeys(MiraGroup g) => [
  for (final n in nodes(g))
    if (n is MiraStill) n.key,
];

void main() {
  test('both drawings have every shape of the prototype', () {
    // svg#bg: 554 shapes; svg#art: 361, of which the rig writes 136 empty
    // paths, the face fill and line, and six ellipses and circles it edits.
    expect(shapes(miraArt.room).length, 554);
    final figure = shapes(miraArt.figure).toList();
    expect(figure, hasLength(361));
    expect(figure.where((s) => s.geometry is MiraSlotGeometry), hasLength(136 + 2 + 6));
  });

  test('the layers the rig moves', () {
    expect(MiraLayer.values.map((l) => l.name).toSet(), {
      'fig', 'headB', 'hairBack', 'body', 'neck', 'head', 'feat', 'blush', 'eyeL', 'irL', //
      'eyeR', 'irR', 'brL', 'brR', 'nose', 'hairSide', 'hairFront', 'hairFrontR', 'hairRclip',
      'hairPart', 'handL', 'handR', 'sHL', 'sHR', 'plant', 'steam', 'seatSh',
    });
    for (final l in MiraLayer.values.where((l) => l != MiraLayer.hairRclip)) {
      expect(layer(l).layer, l);
    }
    // hairRclip moves a clip, not a group.
    final clips = nodes(miraArt.figure).whereType<MiraGroup>().map((g) => g.clip).nonNulls;
    expect(clips.where((c) => c.layer == MiraLayer.hairRclip), hasLength(1));
    // The eyes and brows rest where the markup puts them.
    expect(miraLayerRest[MiraLayer.eyeL], const MiraAffine(.95, 0, 0, 1.06, 268.5, 290));
    expect(miraLayerRest[MiraLayer.eyeR], const MiraAffine(1.06, 0, 0, 1.06, 332.5, 290));
  });

  test('the slots the rig writes, per side where the prototype has sides', () {
    final names = MiraSlot.values.map((s) => s.name).toSet();
    for (final s in ['L', 'R']) {
      for (final id in [
        'gSo', 'gSh', 'gHi', 'gOp', 'gAn', 'gAnl', 'gSn', 'gSnd', 'gSnh', 'gKs', 'gSnl', //
        'gHm', 'gTh', 'gThp', 'gThd', 'gThh', 'gSno', 'gThl', 'gKn', 'gFd', 'cTh', 'cSn', 'fS',
        'sU', 'sF', 'eld', 'ecr', 'ew', 'ec', 'etd', 'esh', 'eb', 'el', 'ela', 'nl', 'aU',
        'aUd', 'aUh', 'aUl', 'aF', 'aFd', 'aFh', 'aFl', 'aFo', 'aFw', 'aC', 'hoT', 'hoF3',
        'hoF2', 'hoF1', 'hoF0', 'hoU', 'hfT', 'hlT', 'hsP', 'hpl', 'hfF3', 'hlF3', 'hfF2',
        'hlF2', 'hfF1', 'hlF1', 'hfF0', 'hlF0', 'hfU', 'hlU', 'hnl', 'hcr',
      ]) {
        expect(names, contains('$id$s'));
      }
    }
    for (final id in [
      'gBk', 'clT', 'clS', 'lsT', 'lsS', 'cLapL', 'cLapR', 'mc', 'mf', 'teeth', 'tongue', //
      'lipl', 'lph', 'lipu', 'ml', 'mcr', 'mch', 'faceFill', 'faceClip', 'faceLine',
    ]) {
      expect(names, contains(id));
    }
    expect(names, isNot(contains('hoPL')), reason: 'the palm is still art');
  });

  test('what the markup gives the slots it fixes', () {
    expect(miraSlotRest[MiraSlot.tongue], isA<MiraOval>().having((o) => o.ry, 'ry', 5));
    expect(miraSlotRest[MiraSlot.mch], isA<MiraOval>().having((o) => o.rx, 'rx', 13));
    expect(miraSlotRest[MiraSlot.fSL], isA<MiraOval>().having((o) => o.ry, 'ry', 5.5));
    expect(miraSlotRest[MiraSlot.etdL], isA<MiraCircle>().having((c) => c.r, 'r', 2.5));
    for (final s in [MiraSlot.faceFill, MiraSlot.faceClip, MiraSlot.faceLine]) {
      final rest = miraSlotRest[s]! as MiraPathRef;
      expect(miraArt.paths[rest.index], miraFaceOutline);
    }
    expect(miraFaceOutline, startsWith('M237 264 C236 224 264 196 300 196'));
    expect(miraFaceOutline, endsWith('C239 312 237 288 237 264 Z'));
  });

  test('stills hold no rig input, and equal stills share one picture', () {
    for (final still in miraArt.stills) {
      for (final n in nodes(still)) {
        if (n is MiraGroup) {
          expect(n.layer, isNull);
          expect(n.clip?.layer, isNull);
          expect(n.clip?.geometries.whereType<MiraSlotGeometry>(), anyOf(isNull, isEmpty));
        }
        if (n is MiraShape) expect(n.geometry, isNot(isA<MiraSlotGeometry>()));
        expect(n, isNot(isA<MiraStill>()));
      }
    }
    // The near-side hair is drawn twice from one piece; the irises and palms are twins.
    expect(stillKeys(layer(MiraLayer.hairFrontR)), stillKeys(layer(MiraLayer.hairSide)));
    expect(stillKeys(layer(MiraLayer.irL)), stillKeys(layer(MiraLayer.irR)));
    expect(stillKeys(layer(MiraLayer.handL)), stillKeys(layer(MiraLayer.handR)));
    // Faded layers keep plain shapes, so the fade reaches their paint.
    expect(stillKeys(layer(MiraLayer.steam)), isEmpty);
    expect(stillKeys(layer(MiraLayer.seatSh)), isEmpty);
  });

  test('the hair strands are fine detail, in their own stills', () {
    final fine = nodes(miraArt.figure).whereType<MiraStill>().where((s) => s.fine).toList();
    expect(fine.map((s) => s.key).toSet(), hasLength(2)); // the near side (twice) and the far side
    expect(fine.expand((s) => shapes(s)).length, 4 * 3);
    for (final s in fine.expand(shapes)) {
      expect(s.fill, isNull);
      expect(s.stroke, isNotNull);
    }
  });

  test('every path parses, and the room keeps its two dashed rings', () {
    for (final d in miraArt.paths) {
      final b = miraTightBounds(d);
      expect(b.isFinite, isTrue, reason: d);
      expect(miraParsePath(d).getBounds().isFinite, isTrue, reason: d);
    }
    final dashed = shapes(miraArt.room).where((s) => s.stroke?.dash != null).toList();
    expect(dashed.map((s) => s.stroke!.dash), [
      [15, 11],
      [2, 12],
    ]);
  });

  test('bounding-box gradients are baked where the box is still', () {
    // The floor shadow: a flat ellipse, so its gradient is a flat ellipse too.
    final shadow = shapes(miraArt.figure)
        .firstWhere((s) => s.geometry is MiraOval && (s.geometry as MiraOval).cy == 846);
    final g = shadow.fill! as MiraRadial;
    expect([g.box!.x, g.box!.y, g.box!.width, g.box!.height], [160, 830, 260, 32]);
    // The face fill keeps its rest box (the jaw grows it by at most 3.4).
    final face = shapes(miraArt.figure).firstWhere(
      (s) =>
          s.geometry is MiraSlotGeometry &&
          (s.geometry as MiraSlotGeometry).slot == MiraSlot.faceFill,
    );
    final box = (face.fill! as MiraRadial).box!;
    final tight = miraTightBounds(miraFaceOutline);
    expect(box.x, closeTo(tight.left, 1e-6));
    expect(box.y, closeTo(tight.top, 1e-6));
    expect(box.width, closeTo(tight.width, 1e-6));
    expect(box.height, closeTo(tight.height, 1e-6));
    // The eye whites take their box from the rig every frame.
    final white = shapes(miraArt.figure).firstWhere(
      (s) =>
          s.geometry is MiraSlotGeometry && (s.geometry as MiraSlotGeometry).slot == MiraSlot.ewL,
    );
    expect((white.fill! as MiraRadial).boxed, isTrue);
  });
}
