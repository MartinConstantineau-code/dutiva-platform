import 'package:dutiva_design/wheel_glide.dart';
import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  Future<ScrollController> list(WidgetTester tester) async {
    final controller = ScrollController();
    await tester.pumpWidget(
      MaterialApp(
        home: ListView(
          controller: controller,
          children: [for (var i = 0; i < 100; i++) SizedBox(height: 50, child: Text('$i'))],
        ),
      ),
    );
    return controller;
  }

  PointerScrollEvent notch(double dy, {PointerDeviceKind kind = PointerDeviceKind.mouse}) =>
      PointerScrollEvent(position: const Offset(200, 200), kind: kind, scrollDelta: Offset(0, dy));

  testWidgets('a wheel notch glides over a few frames, then lands whole', (tester) async {
    final controller = await list(tester);
    final glide = WheelGlide(emit: tester.binding.handlePointerEvent, reducedMotion: () => false);

    expect(glide.take(notch(100)), isTrue);
    expect(controller.offset, 0, reason: 'nothing moves before the next frame');
    await tester.pump(const Duration(milliseconds: 16));
    await tester.pump(const Duration(milliseconds: 16));
    expect(controller.offset, inExclusiveRange(0, 100), reason: 'part of the way, not all at once');
    await tester.pump(const Duration(milliseconds: 500));
    for (var i = 0; i < 30; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(controller.offset, moreOrLessEquals(100));
  });

  testWidgets('quick notches add up', (tester) async {
    final controller = await list(tester);
    final glide = WheelGlide(emit: tester.binding.handlePointerEvent, reducedMotion: () => false);
    glide.take(notch(100));
    await tester.pump(const Duration(milliseconds: 16));
    glide.take(notch(100));
    glide.take(notch(-50));
    for (var i = 0; i < 60; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(controller.offset, moreOrLessEquals(150));
  });

  testWidgets('a trackpad, and reduced motion, move as they are', (tester) async {
    await list(tester);
    final glide = WheelGlide(emit: tester.binding.handlePointerEvent, reducedMotion: () => false);
    expect(glide.take(notch(100, kind: PointerDeviceKind.trackpad)), isFalse);
    expect(glide.take(const PointerMoveEvent(position: Offset(200, 200))), isFalse);
    final still = WheelGlide(emit: tester.binding.handlePointerEvent, reducedMotion: () => true);
    expect(still.take(notch(100)), isFalse);
  });
}
