/// The still room as a [CustomPainter].
library;

import 'package:dutiva_design/wellness.dart' show MiraPalette;
import 'package:flutter/rendering.dart';

import 'model.dart';
import 'painter.dart';

/// Paints Mira's still room (svg#bg) through [camera] (canvas units to the
/// painter's logical pixels), clipped to its size. The room is one cached
/// picture per palette; put this painter behind a [RepaintBoundary] (with
/// `isComplex: true`) so the engine can keep its raster while she moves in
/// front of it. The room is decorative: wrap it in `ExcludeSemantics`.
class MiraRoomPainter extends CustomPainter {
  MiraRoomPainter({required this.art, required this.palette, required this.camera});

  final MiraArtPainter art;
  final MiraPalette palette;
  final MiraAffine camera;

  @override
  void paint(Canvas canvas, Size size) {
    canvas
      ..save()
      ..clipRect(Offset.zero & size)
      ..transform(camera.matrix4);
    art.paintRoom(canvas, palette);
    canvas.restore();
  }

  @override
  bool shouldRepaint(MiraRoomPainter old) =>
      !identical(old.art, art) || !identical(old.palette, palette) || old.camera != camera;
}

/// A camera for a still view: the 600 x 800 canvas scaled to cover [size]
/// (or to fit it, with [cover] false), centred on canvas point [focus].
/// The rig's camera (views, the free rectangle) replaces this for the
/// moving figure.
MiraAffine miraStillCamera(Size size, {Offset focus = const Offset(300, 400), bool cover = true}) {
  final sx = size.width / 600, sy = size.height / 800;
  final s = cover ? (sx > sy ? sx : sy) : (sx < sy ? sx : sy);
  return MiraAffine(s, 0, 0, s, size.width / 2 - focus.dx * s, size.height / 2 - focus.dy * s);
}
