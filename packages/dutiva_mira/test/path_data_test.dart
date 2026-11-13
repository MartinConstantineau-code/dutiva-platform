import 'dart:ui';

import 'package:dutiva_mira/art.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('tight bounds follow the curve, not its control points', () {
    // Controls at y = 40, a peak at y = 30 (120 t (1 - t) at t = .5).
    final b = miraTightBounds('M0 0 C0 40 100 40 100 0');
    expect(b.left, 0);
    expect(b.right, 100);
    expect(b.top, 0);
    expect(b.bottom, closeTo(30, 1e-9));
  });

  test('relative and shorthand commands, as the generators write them', () {
    // The basket weave: l; the steam: q; clipHairTop: H and V.
    expect(miraTightBounds('M500.0 769 l5.5 -6 l5.5 6'), const Rect.fromLTRB(500, 763, 511, 769));
    final steam = miraTightBounds('M61 632 q-6 -10 0 -18 q6 -8 0 -18');
    expect(steam.top, 596);
    expect(steam.bottom, 632);
    expect(steam.left, closeTo(58, 1e-9));
    expect(steam.right, closeTo(64, 1e-9));
    expect(
      miraTightBounds('M280 100 H460 V271.3 H378.5 L280 290 Z'),
      const Rect.fromLTRB(280, 100, 460, 290),
    );
    // mir() output keeps a space between a command and its numbers.
    expect(miraTightBounds('M 488.0 560 L 412.0 700'), const Rect.fromLTRB(412, 560, 488, 700));
  });

  test('arcs: the torso\'s shoulders and the iris crescent', () {
    // A half circle of radius 10 from (0, 0) to (20, 0), sweeping clockwise
    // on screen (through y = -10).
    final b = miraTightBounds('M0 0 A10 10 0 0 1 20 0');
    expect(b.top, closeTo(-10, 1e-9));
    expect(b.bottom, closeTo(0, 1e-9));
    final p = miraParsePath('M0 0 A10 10 0 0 1 20 0 Z');
    expect(p.contains(const Offset(10, -5)), isTrue);
    expect(p.contains(const Offset(10, 5)), isFalse);
    final iris = miraParsePath('M-6.3 2.4 A6.8 6.8 0 0 0 6.3 2.4 A8.1 8.1 0 0 1 -6.3 2.4 Z');
    // A thin crescent along the bottom of the iris, about y 5.4 to 6.6.
    expect(iris.contains(const Offset(0, 6)), isTrue);
    expect(iris.contains(const Offset(0, 0)), isFalse);
  });

  test('even-odd paths, for the window frame and the leg shading', () {
    // Both squares wind the same way: nonzero fills the middle, even-odd not.
    const frame = 'M0 0 L10 0 L10 10 L0 10 Z M2 2 L8 2 L8 8 L2 8 Z';
    expect(miraParsePath(frame).contains(const Offset(5, 5)), isTrue);
    expect(miraParsePath(frame, evenOdd: true).contains(const Offset(5, 5)), isFalse);
  });

  test('bad data is refused', () {
    expect(() => miraParsePath('10 10 L 0 0'), throwsFormatException);
    expect(() => miraParsePath('M0 0 S1 1 2 2'), throwsFormatException);
  });

  test('MiraAffine composes as SVG transform lists do', () {
    // translate(300 330) scale(.72) translate(-300 -393): (300, 393) -> (300, 330)
    final hw =
        const MiraAffine.translate(300, 330) *
        const MiraAffine.scale(.72) *
        const MiraAffine.translate(-300, -393);
    expect(hw.apply(const Offset(300, 393)), const Offset(300, 330));
    final r = MiraAffine.rotate(90, 10, 0);
    final p = r.apply(const Offset(20, 0));
    expect(p.dx, closeTo(10, 1e-9));
    expect(p.dy, closeTo(10, 1e-9));
    expect(MiraAffine.skewX(45).apply(const Offset(0, 1)).dx, closeTo(1, 1e-9));
    expect(hw.matrix4, hasLength(16));
  });
}
