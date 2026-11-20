// MiraFigure as the app uses it: at phone and laptop sizes, in the light
// (day room) and dark (evening room) themes, under reduced motion, as a
// still picture (miraAnimates false), and hidden in an IndexedStack.

import 'package:dutiva_design/wellness.dart';
import 'package:dutiva_mira/art.dart';
import 'package:dutiva_mira/dutiva_mira.dart';
import 'package:dutiva_mira/src/rig/tables.dart';
import 'package:dutiva_mira/src/widget.dart' show MiraFigureState;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

class _Voice implements MiraVoiceSource {
  int samples = 0;
  @override
  VoiceFrame sample() {
    samples++;
    return const VoiceFrame(active: true, open: .5, wide: .2);
  }
}

/// Counts its paints.
class _CountingPainter extends CustomPainter {
  int paints = 0;
  @override
  void paint(Canvas canvas, Size size) => paints++;
  @override
  bool shouldRepaint(_CountingPainter old) => false;
}

const phone = Size(400, 860), laptop = Size(1280, 800);

Widget app(Widget child, {Brightness brightness = Brightness.light, bool reduce = false}) {
  final tokens = brightness == Brightness.dark ? WellnessTokens.dark : WellnessTokens.light;
  return MaterialApp(
    theme: wellnessTheme(tokens, brightness),
    home: Builder(
      builder: (context) => MediaQuery(
        data: MediaQuery.of(context).copyWith(disableAnimations: reduce),
        child: child,
      ),
    ),
  );
}

void setSize(WidgetTester tester, Size size) {
  tester.view
    ..physicalSize = size
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

MiraFigureState figure(WidgetTester tester) =>
    tester.state(find.byType(MiraFigure, skipOffstage: false));

void main() {
  setUp(() => miraAnimates = false);
  tearDown(() => miraAnimates = true);

  for (final (name, size) in [('phone', phone), ('laptop', laptop)]) {
    for (final brightness in Brightness.values) {
      testWidgets('$name, ${brightness.name}: framed in the free space, in the right room', (
        tester,
      ) async {
        setSize(tester, size);
        final c = MiraController(expression: MiraExpression.listening);
        addTearDown(c.dispose);
        // The laptop layout keeps a panel on the right; the phone's at the bottom.
        final insets = size == laptop
            ? const EdgeInsets.only(right: 360)
            : const EdgeInsets.only(bottom: 300);
        await tester.pumpWidget(
          app(
            MiraFigure(controller: c, insets: insets, semanticLabel: 'Mira'),
            brightness: brightness,
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        final state = figure(tester);
        expect(state.debugPalette!.isEvening, brightness == Brightness.dark);
        final free = Rect.fromLTRB(
          insets.left,
          insets.top,
          size.width - insets.right,
          size.height - insets.bottom,
        );
        final s = [free.height / (638 - 146), free.width / 410].reduce((a, b) => a < b ? a : b);
        expect(state.rig.scale, closeTo(s, 1e-9));
        // Canvas x 300 (her centre line) is at the centre of the free space.
        expect(state.rig.camera.apply(const Offset(300, 400)).dx, closeTo(free.center.dx, 1e-9));
        expect(find.bySemanticsLabel('Mira'), findsOneWidget);
        expect(state.rig.debugCur, miraExpressions[MiraExpression.listening]);
      });
    }
  }

  testWidgets('a still picture settles and follows the controller at once', (tester) async {
    setSize(tester, phone);
    final c = MiraController();
    addTearDown(c.dispose);
    await tester.pumpWidget(app(MiraFigure(controller: c)));
    await tester.pumpAndSettle();
    final state = figure(tester);
    expect(state.debugTicks, 0);
    expect(tester.binding.hasScheduledFrame, isFalse);
    c
      ..setExpr(MiraExpression.thinking)
      ..setView(MiraView.standing);
    await tester.pumpAndSettle();
    expect(state.rig.debugCur, miraExpressions[MiraExpression.thinking]);
    expect(state.rig.debugArmL, miraGestures[MiraGesture.chin]!.l);
    expect(state.rig.debugState.stand, 1);
    expect(state.debugTicks, 0);
    expect(find.bySemanticsLabel(RegExp('.')), findsNothing, reason: 'no label: decorative');
  });

  testWidgets('without her room she is drawn on transparent, with the grain on her', (
    tester,
  ) async {
    setSize(tester, const Size(160, 160));
    final c = MiraController(view: MiraView.close);
    addTearDown(c.dispose);
    await tester.pumpWidget(
      app(
        Center(
          child: SizedBox.square(dimension: 120, child: MiraFigure(controller: c, room: false)),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(
      figure(tester).rig.debugState.eyeScale,
      closeTo(1.12, 1e-12),
      reason: 'small: larger eyes',
    );
  });

  testWidgets('an avatar (animate: false) holds still and costs no frames', (tester) async {
    miraAnimates = true;
    setSize(tester, phone);
    final c = MiraController();
    addTearDown(c.dispose);
    await tester.pumpWidget(app(MiraFigure(controller: c, animate: false)));
    final state = figure(tester);
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(state.debugTicks, 0);
    expect(tester.binding.hasScheduledFrame, isFalse, reason: 'nothing asks for frames');
    // Drawn once into an image and shown as that image: anything else
    // moving on the screen doesn't redraw her.
    expect(
      find.descendant(of: find.byType(MiraFigure), matching: find.byType(SnapshotWidget)),
      findsOneWidget,
    );
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a moving figure is painted each frame, never from an image', (tester) async {
    miraAnimates = true;
    setSize(tester, phone);
    final c = MiraController();
    addTearDown(c.dispose);
    await tester.pumpWidget(app(MiraFigure(controller: c)));
    expect(
      find.descendant(of: find.byType(MiraFigure), matching: find.byType(SnapshotWidget)),
      findsNothing,
    );
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('animated: one tick and one voice sample per frame, then her own motion', (
    tester,
  ) async {
    miraAnimates = true;
    setSize(tester, phone);
    final c = MiraController();
    addTearDown(c.dispose);
    final voice = _Voice();
    c.voice = voice;
    await tester.pumpWidget(app(MiraFigure(controller: c)));
    final state = figure(tester);
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(state.debugTicks, inInclusiveRange(10, 11));
    expect(voice.samples, state.debugTicks);
    expect(state.rig.speaking, isTrue);
    final body = state.rig.out.layerTransform(MiraLayer.body);
    await tester.pump(const Duration(milliseconds: 400));
    expect(state.rig.out.layerTransform(MiraLayer.body), isNot(body), reason: 'she breathes');
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('her frames repaint only her: the rest of the screen is left alone', (tester) async {
    miraAnimates = true;
    setSize(tester, phone);
    final c = MiraController();
    addTearDown(c.dispose);
    final beside = _CountingPainter();
    await tester.pumpWidget(
      app(
        Column(
          children: [
            CustomPaint(size: const Size(400, 60), painter: beside),
            Expanded(child: MiraFigure(controller: c)),
          ],
        ),
      ),
    );
    final painted = beside.paints;
    final ticks = figure(tester).debugTicks;
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(figure(tester).debugTicks, greaterThan(ticks + 10), reason: 'she moves');
    expect(beside.paints, painted, reason: 'a widget beside her is not repainted with her');
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('reduced motion: she holds still while silent', (tester) async {
    miraAnimates = true;
    setSize(tester, phone);
    final c = MiraController();
    addTearDown(c.dispose);
    await tester.pumpWidget(app(MiraFigure(controller: c), reduce: true));
    await tester.pump(const Duration(milliseconds: 16));
    final state = figure(tester);
    expect(state.rig.reduceMotion, isTrue);
    final head = state.rig.out.layerTransform(MiraLayer.head);
    final body = state.rig.out.layerTransform(MiraLayer.body);
    for (var i = 0; i < 60; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(state.rig.out.layerTransform(MiraLayer.head), head);
    expect(state.rig.out.layerTransform(MiraLayer.body), body);
    c.setView(MiraView.close);
    await tester.pump(const Duration(milliseconds: 16));
    expect(state.rig.debugCam, (w: 272.0, y0: 148.0, y1: 456.0), reason: 'the view lands at once');
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('hidden in an IndexedStack she does not tick', (tester) async {
    miraAnimates = true;
    setSize(tester, phone);
    final c = MiraController();
    addTearDown(c.dispose);
    final voice = _Voice();
    c.voice = voice;
    Widget stack(int index) => app(
      IndexedStack(
        index: index,
        children: [
          const SizedBox.expand(),
          MiraFigure(controller: c),
        ],
      ),
    );
    await tester.pumpWidget(stack(0));
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    final state = figure(tester);
    expect(state.debugTicks, 0);
    expect(voice.samples, 0);
    expect(tester.binding.transientCallbackCount, 0);
    await tester.pumpWidget(stack(1));
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(state.debugTicks, greaterThanOrEqualTo(9));
    final seen = state.debugTicks;
    await tester.pumpWidget(stack(0));
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(state.debugTicks, lessThanOrEqualTo(seen + 1));
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a panel opening eases her framing; a new size moves it at once', (tester) async {
    miraAnimates = true;
    setSize(tester, laptop);
    final c = MiraController();
    addTearDown(c.dispose);
    Widget at(EdgeInsets insets) => app(MiraFigure(controller: c, insets: insets));
    await tester.pumpWidget(at(EdgeInsets.zero));
    await tester.pump(const Duration(milliseconds: 16));
    final state = figure(tester);
    final s0 = state.rig.scale;
    await tester.pumpWidget(at(const EdgeInsets.only(bottom: 300)));
    await tester.pump(const Duration(milliseconds: 16));
    final s1 = state.rig.scale, target = 500 / 492;
    expect(s1, lessThan(s0));
    expect(s1, greaterThan(target));
    for (var i = 0; i < 90; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(state.rig.scale, closeTo(target, 1e-3));
    tester.view.physicalSize = const Size(1000, 700);
    await tester.pump(const Duration(milliseconds: 16));
    expect(state.rig.scale, closeTo(400 / 492, 1e-9));
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a small figure keeps its view; a keyboard brings her face in', (tester) async {
    setSize(tester, phone);
    final c = MiraController(view: MiraView.half);
    addTearDown(c.dispose);
    // A figure 168 x 196 (the empty thread's) is small, not squeezed.
    await tester.pumpWidget(
      app(
        Center(
          child: SizedBox(width: 168, height: 196, child: MiraFigure(controller: c)),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final half = miraViews[MiraView.half]!;
    expect(figure(tester).rig.debugCam, (w: half.w, y0: half.y0, y1: half.y1));
    // A full stage with a keyboard over most of it: in on her face.
    await tester.pumpWidget(
      app(MiraFigure(controller: c, insets: const EdgeInsets.only(bottom: 660))),
    );
    await tester.pumpAndSettle();
    final close = miraViews[MiraView.close]!;
    expect(figure(tester).rig.debugCam, (w: close.w, y0: close.y0, y1: close.y1));
  });

  testWidgets('a new controller: she takes its state', (tester) async {
    setSize(tester, phone);
    final a = MiraController(), b = MiraController(expression: MiraExpression.joy);
    addTearDown(a.dispose);
    addTearDown(b.dispose);
    await tester.pumpWidget(app(MiraFigure(controller: a)));
    await tester.pumpWidget(app(MiraFigure(controller: b)));
    await tester.pumpAndSettle();
    expect(figure(tester).rig.debugCur, miraExpressions[MiraExpression.joy]);
    a.setExpr(MiraExpression.calm);
    await tester.pumpAndSettle();
    expect(figure(tester).rig.debugCur, miraExpressions[MiraExpression.joy], reason: 'a is gone');
  });
}
