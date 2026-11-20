// The figure in its own layer (a RepaintBoundary, so her frames repaint
// only her) still grains the room beneath her: the grain's modulate reaches
// the room's layer. Its own file: the grain tile is made once per process,
// and here it is made outside any test's fake clock.

import 'dart:ui' as ui;

import 'package:dutiva_design/wellness.dart';
import 'package:dutiva_mira/art.dart';
import 'package:dutiva_mira/dutiva_mira.dart';
import 'package:dutiva_mira/src/widget.dart' show MiraFigureState;
import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:flutter_test/flutter_test.dart';

void main() {
  setUp(() => miraAnimates = false);
  tearDown(() => miraAnimates = true);

  testWidgets('in her own layer, the grain still multiplies the room beneath', (tester) async {
    tester.view
      ..physicalSize = const Size(300, 300)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.runAsync(MiraGrain.image);
    final c = MiraController();
    addTearDown(c.dispose);
    await tester.pumpWidget(
      MaterialApp(
        theme: wellnessTheme(WellnessTokens.light, Brightness.light),
        home: MiraFigure(controller: c),
      ),
    );
    await tester.pumpAndSettle();
    // The tile was made outside the fake clock; let its callback land.
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    await tester.pump();
    final MiraFigureState state = tester.state(find.byType(MiraFigure));
    final boundary = tester.renderObject<RenderRepaintBoundary>(
      find.descendant(of: find.byType(MiraFigure), matching: find.byType(RepaintBoundary)).first,
    );
    // A wall pixel near the top left, well away from her.
    const x = 3, y = 5;
    final pixels = await tester.runAsync(() async {
      Future<List<int>> at(ui.Image image) async {
        final data = await image.toByteData(format: ui.ImageByteFormat.rawStraightRgba);
        final i = (y * image.width + x) * 4;
        return data!.buffer.asUint8List().sublist(i, i + 4);
      }

      final shown = await boundary.toImage();
      final recorder = ui.PictureRecorder();
      final canvas = Canvas(recorder)..transform(state.rig.camera.matrix4);
      MiraFigureState.art.paintRoom(canvas, MiraPalette.day);
      final alone = await recorder.endRecording().toImage(300, 300);
      return (await at(shown), await at(alone));
    });
    final (shown, alone) = pixels!;
    final grain = MiraGrain.pixels();
    final t = (y * MiraPalette.grainTile + x) * 4;
    for (var ch = 0; ch < 3; ch++) {
      expect(shown[ch], closeTo(alone[ch] * grain[t + ch] / 255, 1.5), reason: 'channel $ch');
    }
    expect(grain[t], lessThan(255));
    expect(shown[0], lessThan(alone[0]), reason: 'the grain darkens the wall');
  });
}
