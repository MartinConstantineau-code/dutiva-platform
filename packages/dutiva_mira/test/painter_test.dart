// The painter against SVG's own rules, by rendering and reading pixels back:
// solid fills, user-space and bounding-box gradients (an ellipse's gradient
// is an ellipse), the day and evening rooms, the rig's layers, slots and
// clips, and group opacity composited as one layer.

import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:dutiva_design/wellness.dart';
import 'package:dutiva_mira/art.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

/// The straight RGBA of canvas point [p] after [draw], on transparent.
Future<List<int>> sample(WidgetTester tester, Offset p, void Function(Canvas) draw) async {
  final bytes = await tester.runAsync(() async {
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder)..translate(1.5 - p.dx, 1.5 - p.dy);
    draw(canvas);
    final image = await recorder.endRecording().toImage(3, 3);
    final data = await image.toByteData(format: ui.ImageByteFormat.rawStraightRgba);
    image.dispose();
    return data!.buffer.asUint8List();
  });
  const i = (1 * 3 + 1) * 4;
  return bytes!.sublist(i, i + 4);
}

/// Colour [r g b] at alpha [a] (0..255), compared premultiplied, so that a
/// faint pixel's 8-bit rounding does not swamp its colour.
Matcher rgba(num r, num g, num b, num a, {num tolerance = 2}) => predicate<List<int>>((px) {
  bool near(num got, num want) => (got - want).abs() <= tolerance;
  final pa = px[3] / 255, wa = a / 255;
  return near(px[0] * pa, r * wa) &&
      near(px[1] * pa, g * wa) &&
      near(px[2] * pa, b * wa) &&
      near(px[3], a);
}, 'rgba($r, $g, $b, $a) premultiplied, within $tolerance');

List<int> rgbOf(Color c) => [(c.r * 255).round(), (c.g * 255).round(), (c.b * 255).round()];

/// A frame that moves her up, draws a few slots and fades one.
class _Frame extends MiraRigFrame {
  _Frame({this.rise = 0, this.slots = const {}, this.opacity = const {}});
  final double rise;
  final Map<MiraSlot, Path> slots;
  final Map<MiraSlot, double> opacity;

  @override
  MiraAffine? layerTransform(MiraLayer layer) =>
      layer == MiraLayer.fig ? MiraAffine.translate(0, -rise) : null;

  @override
  Path? slotPath(MiraSlot slot) => slots[slot];

  @override
  double slotOpacity(MiraSlot slot) => opacity[slot] ?? 1;
}

/// A resting frame that notes every layer the painter asks it to place.
class _Asked extends MiraRigFrame {
  final Set<MiraLayer> asked = {};

  @override
  MiraAffine? layerTransform(MiraLayer layer) {
    asked.add(layer);
    return null;
  }
}

Path rect(double l, double t, double r, double b) => Path()..addRect(Rect.fromLTRB(l, t, r, b));

/// Counts the stills a painter replays.
class _Counting extends MiraArtPainter {
  final keys = <int>{};
  @override
  ui.Picture still(int key, MiraPalette palette) {
    keys.add(key);
    return super.still(key, palette);
  }
}

void main() {
  late MiraArtPainter art;
  setUp(() => art = MiraArtPainter());
  tearDown(() => art.dispose());

  testWidgets('the chair seat, in the day and evening rooms', (tester) async {
    const seat = Offset(300, 645);
    final day = await sample(tester, seat, (c) => art.paintRoom(c, MiraPalette.day));
    final evening = await sample(tester, seat, (c) => art.paintRoom(c, MiraPalette.evening));
    expect(day, rgba(0x79, 0xB1, 0xC1, 255, tolerance: 1));
    expect(evening, rgba(0x4C, 0x64, 0x67, 255, tolerance: 1));
  });

  testWidgets('far up the wall: the wall\'s gradient clamped, under the vignette\'s last stop', (
    tester,
  ) async {
    // wallTop under #8a6238 at .24: past the vignette's radius (1150 from 420, 330).
    const p = Offset(-1000, -1000);
    for (final (palette, top, vig) in [
      (MiraPalette.day, 0xF8F0E4, 0x8A6238),
      (MiraPalette.evening, 0x9C887A, 0x57371E),
    ]) {
      final px = await sample(tester, p, (c) => art.paintRoom(c, palette));
      double ch(int s) => ((top >> s) & 0xFF) * .76 + ((vig >> s) & 0xFF) * .24;
      expect(px, rgba(ch(16), ch(8), ch(0), 255));
    }
  });

  testWidgets('a bounding-box gradient on a flat ellipse is a flat ellipse', (tester) async {
    // Her floor shadow: 260 x 32, stops .45 -> 0 over the unit radius .5.
    // 12 units below its centre is .75 of the way out: alpha .45 * .25.
    // (A circular gradient would give about .41 there.)
    final below = await sample(
      tester,
      const Offset(290, 858),
      (c) => art.paintFigure(c, MiraPalette.day),
    );
    final [r, g, b] = rgbOf(MiraPalette.day[MiraInk.floorHerShadow]);
    expect(below, rgba(r, g, b, .45 * .25 * 255, tolerance: 4));
    // 100 units to the side is .385 / .5 = .769 of the way out.
    final side = await sample(
      tester,
      const Offset(390, 846),
      (c) => art.paintFigure(c, MiraPalette.day),
    );
    expect(side[3], closeTo(.45 * (1 - .3846 / .5) * 255, 2));
  });

  testWidgets('the rig moves layers and writes slots', (tester) async {
    final gap = rgbOf(MiraPalette.day[MiraInk.trousersGap]);
    final frame = _Frame(slots: {MiraSlot.gBk: rect(280, 700, 320, 720)});
    expect(
      await sample(
        tester,
        const Offset(300, 710),
        (c) => art.paintFigure(c, MiraPalette.day, frame: frame),
      ),
      rgba(gap[0], gap[1], gap[2], 255, tolerance: 1),
    );
    // Standing up moves everything in #fig, gBk included.
    final risen = _Frame(rise: 50, slots: frame.slots);
    expect(
      await sample(
        tester,
        const Offset(300, 660),
        (c) => art.paintFigure(c, MiraPalette.day, frame: risen),
      ),
      rgba(gap[0], gap[1], gap[2], 255, tolerance: 1),
    );
    // A slot's opacity multiplies its paint.
    final faded = _Frame(slots: frame.slots, opacity: {MiraSlot.gBk: .5});
    final px = await sample(
      tester,
      const Offset(300, 710),
      (c) => art.paintFigure(c, MiraPalette.day, frame: faded),
    );
    expect(px[3], closeTo(128, 2));
  });

  testWidgets('a group\'s opacity is one layer: overlapping shadows do not darken twice', (
    tester,
  ) async {
    // The leg-on-leg shadow: lsT and lsS at .2 together, clipped to the union
    // of clT and clS, shifted by translate(-3 6). (Away from her body and
    // the seat shadow, where the rest of the figure draws nothing.)
    final frame = _Frame(
      slots: {
        MiraSlot.clT: rect(50, 450, 150, 550),
        MiraSlot.clS: rect(100, 450, 200, 550),
        MiraSlot.lsT: rect(80, 470, 140, 530),
        MiraSlot.lsS: rect(110, 470, 170, 530),
      },
    );
    final overlap = await sample(
      tester,
      const Offset(120, 500),
      (c) => art.paintFigure(c, MiraPalette.day, frame: frame),
    );
    final c = rgbOf(MiraPalette.day[MiraInk.trousersCastShadow]);
    expect(overlap, rgba(c[0], c[1], c[2], .2 * 255, tolerance: 3));
    // Outside the union of the clips nothing is drawn.
    final outside = _Frame(
      slots: {...frame.slots, MiraSlot.clT: rect(0, 0, 1, 1), MiraSlot.clS: rect(0, 0, 1, 1)},
    );
    expect(
      (await sample(
        tester,
        const Offset(120, 500),
        (c) => art.paintFigure(c, MiraPalette.day, frame: outside),
      ))[3],
      0,
    );
  });

  testWidgets('stills are recorded once per palette; fine detail can be left out', (tester) async {
    final a = art.still(3, MiraPalette.day);
    expect(art.still(3, MiraPalette.day), same(a));
    expect(art.still(3, MiraPalette.evening), isNot(same(a)));
    final counting = _Counting();
    addTearDown(counting.dispose);
    await tester.runAsync(() async {
      final canvas = Canvas(ui.PictureRecorder());
      counting.paintFigure(canvas, MiraPalette.day, fine: false);
      final coarse = {...counting.keys};
      counting.keys.clear();
      counting.paintFigure(canvas, MiraPalette.day);
      expect(counting.keys.difference(coarse), hasLength(2)); // the two strand stills
    });
  });

  testWidgets('without props, the room\'s things in her drawing are left out', (tester) async {
    Future<Set<MiraLayer>> layers({required bool props}) async {
      final frame = _Asked();
      await tester.runAsync(() async {
        art.paintFigure(Canvas(ui.PictureRecorder()), MiraPalette.day, frame: frame, props: props);
      });
      return frame.asked;
    }

    final all = await layers(props: true);
    expect(all, containsAll(MiraArtPainter.roomProps));
    final bare = await layers(props: false);
    expect(bare.intersection(MiraArtPainter.roomProps), isEmpty);
    expect(bare, contains(MiraLayer.fig));
  });

  for (final (name, size) in [('phone', Size(400, 860)), ('laptop', Size(1280, 800))]) {
    for (final brightness in Brightness.values) {
      testWidgets('the room paints at $name size, ${brightness.name}', (tester) async {
        tester.view
          ..physicalSize = size
          ..devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        final tokens = brightness == Brightness.dark ? WellnessTokens.dark : WellnessTokens.light;
        await tester.pumpWidget(
          MaterialApp(
            theme: wellnessTheme(tokens, brightness),
            home: Builder(
              builder: (context) => ExcludeSemantics(
                child: RepaintBoundary(
                  child: CustomPaint(
                    size: Size.infinite,
                    isComplex: true,
                    painter: MiraRoomPainter(
                      art: art,
                      palette: MiraPalette.of(context),
                      camera: miraStillCamera(size),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        expect(tester.takeException(), isNull);
        final painter =
            tester.widget<CustomPaint>(find.byType(CustomPaint).last).painter! as MiraRoomPainter;
        expect(painter.palette.isEvening, brightness == Brightness.dark);
      });
    }
  }

  test('a still camera covers the box and centres the canvas', () {
    final cam = miraStillCamera(const Size(400, 860));
    expect(cam.a, 860 / 800);
    expect(cam.apply(const Offset(300, 400)), const Offset(200, 430));
    final fit = miraStillCamera(const Size(1280, 800), cover: false);
    expect(fit.a, 1);
  });

  test('Float64List matrices are column-major', () {
    final m = const MiraAffine(1, 2, 3, 4, 5, 6).matrix4;
    expect(m, Float64List.fromList([1, 2, 0, 0, 3, 4, 0, 0, 0, 0, 1, 0, 5, 6, 0, 1]));
  });
}
