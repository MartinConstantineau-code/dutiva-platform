/// The figure as a widget: her room, Mira as her controller and voice
/// direct, and the paper grain over both, framed in the space the app's
/// panels leave.
library;

import 'dart:ui' as ui;

import 'package:dutiva_design/wellness.dart' show MiraPalette;
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

import '../art.dart';
import 'controller.dart';
import 'rig/rig.dart';

/// Whether figures animate. Tests set it false: a figure then paints one
/// still frame at her targets (no blinks, no breathing) and
/// `pumpAndSettle` settles.
bool miraAnimates = true;

/// Records Mira's still pictures for [palette] ahead of her first
/// appearance (the room, the chair, the plant: once per palette for the
/// life of the process), so the first screen she is on opens without
/// paying for them. Safe to call more than once.
void warmMiraArt(MiraPalette palette) {
  if (MiraFigureState._warm.add(palette)) MiraFigureState.art.warmUp(palette);
}

/// Mira, drawn in code and animated every frame while she is visible (she
/// stops when hidden, in an inactive [IndexedStack] child or a [Visibility]
/// that hides her, or when [TickerMode] is off). Under reduced motion she holds still: she
/// blinks and her mouth follows her voice, and every change lands at once.
class MiraFigure extends StatefulWidget {
  const MiraFigure({
    super.key,
    required this.controller,
    this.insets = EdgeInsets.zero,
    this.semanticLabel,
    this.room = true,
    this.animate = true,
  });

  /// Whether she moves here. A small figure (an avatar) holds a still
  /// pose instead: it changes when her expression does, and costs no
  /// frames between. Her full drawing redrawn every frame is too much for
  /// a phone's browser to do beside everything else on the screen.
  final bool animate;

  final MiraController controller;

  /// The parts of the figure's box covered by the app's panels: she is
  /// framed in the box minus these (the room still fills the whole box).
  /// A change of insets eases her there; a change of size moves her at once.
  final EdgeInsets insets;

  /// What a screen reader says for the picture; without one she is
  /// decorative and left out of the semantics tree.
  final String? semanticLabel;

  /// Her office behind her (the day room in the light theme, the evening
  /// room in the dark). Without it she is drawn on transparent.
  final bool room;

  @override
  State<MiraFigure> createState() => MiraFigureState();
}

/// The figure's state (public for tests in this package; not exported).
class MiraFigureState extends State<MiraFigure> with SingleTickerProviderStateMixin {
  bool get _animates => miraAnimates && widget.animate;

  /// One art painter for every figure: still pictures are recorded once
  /// per palette for the life of the process.
  static final MiraArtPainter art = MiraArtPainter();
  static final _warm = <MiraPalette>{};

  late final MiraRig rig;
  late MiraDriver _driver;
  late final Ticker _ticker;
  final _figureRepaint = _Repaint(), _roomRepaint = _Repaint();

  /// A still figure (an avatar) is drawn once into an image and shown as
  /// that image until she changes: her full drawing is thousands of path
  /// operations, and in a browser every frame of anything moving on the
  /// screen redrew it (measured: Home and Listeners, each with her avatar,
  /// dropped eight or nine frames after every tab switch).
  final _snapshot = SnapshotController(allowSnapshotting: true);
  double _clock = 0;
  Duration _lastElapsed = Duration.zero;
  Size? _size;
  EdgeInsets? _insets;
  MiraAffine? _camera;
  ui.Image? _grain;
  bool _framed = false;

  /// Frames ticked so far, and the palette drawn last (for tests).
  int debugTicks = 0;
  MiraPalette? debugPalette;

  @override
  void initState() {
    super.initState();
    final c = widget.controller;
    rig = MiraRig(t: 0, expression: c.expression, gesture: c.gesture, pose: c.pose, view: c.view);
    _driver = MiraDriver(rig, c);
    c.addListener(_onController);
    _figureRepaint.addListener(_resnap);
    _roomRepaint.addListener(_resnap);
    _ticker = createTicker(_onTick);
    MiraGrain.image().then((image) {
      if (!mounted) return;
      _grain = image;
      _figureRepaint.ping();
    });
  }

  @override
  void didUpdateWidget(MiraFigure oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.controller, widget.controller)) {
      oldWidget.controller.removeListener(_onController);
      widget.controller.addListener(_onController);
      _driver.reset(widget.controller);
      if (!_animates) _still();
    }
    if (oldWidget.animate != widget.animate && !_animates && _framed) _still();
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onController);
    _ticker.dispose();
    _figureRepaint.dispose();
    _roomRepaint.dispose();
    _snapshot.dispose();
    super.dispose();
  }

  /// She changed: a still figure's image is taken again.
  void _resnap() {
    if (!_animates) _snapshot.clear();
  }

  void _onController() {
    if (!_animates && _framed) _still();
  }

  void _onTick(Duration elapsed) {
    var d = elapsed - _lastElapsed;
    if (d.isNegative) d = elapsed; // the ticker was restarted
    _lastElapsed = elapsed;
    _clock += d.inMicroseconds / 1e6;
    debugTicks++;
    final c = widget.controller;
    _driver.sync(c);
    final v = _driver.sample(c, SchedulerBinding.instance.currentFrameTimeStamp);
    _changed(rig.tick(_clock, v));
  }

  /// A still frame at the targets (when figures do not animate).
  void _still() {
    _driver.sync(widget.controller);
    _changed(rig.tick(_clock, null, still: true));
  }

  void _changed(bool changed) {
    if (changed) _figureRepaint.ping();
    final cam = rig.camera;
    if (cam != _camera) {
      _camera = cam;
      _roomRepaint.ping();
      _figureRepaint.ping();
    }
  }

  /// Frames her in [size] minus [insets]: at once when the size changes
  /// (or first), eased when only the insets change.
  void _stage(Size size, EdgeInsets insets) {
    if (size == _size && insets == _insets) return;
    final snap = size != _size || !_animates;
    _size = size;
    _insets = insets;
    rig.setFree(
      Rect.fromLTRB(
        insets.left,
        insets.top,
        size.width - insets.right,
        size.height - insets.bottom,
      ),
      snap: snap,
      stage: size.height,
    );
    if (_framed && !_animates) _still();
  }

  @override
  Widget build(BuildContext context) {
    rig.reduceMotion = MediaQuery.disableAnimationsOf(context);
    final palette = debugPalette = MiraPalette.of(context);
    warmMiraArt(palette);
    // She ticks only while she can be seen: not in an inactive IndexedStack
    // child (Visibility.of), not where tickers are off (TickerMode), and not
    // in tests that ask for still pictures. Shown again, she lands on her
    // targets rather than easing from where she was hidden.
    final run = _animates && Visibility.of(context) && TickerMode.valuesOf(context).enabled;
    if (run && !_ticker.isActive) {
      if (_framed) rig.resnap();
      _ticker.start();
    } else if (!run && _ticker.isActive) {
      _ticker.stop();
    }
    Widget stage = LayoutBuilder(
      builder: (context, constraints) {
        final size = _boxSize(constraints);
        _stage(size, widget.insets);
        if (!_framed) {
          // The first frame lands on her targets, from wherever the
          // controller has her (no easing in from rest on each visit).
          _framed = true;
          _driver.sync(widget.controller);
          rig.tick(_clock, null, still: !_animates);
          _camera = rig.camera;
        }
        return SizedBox.fromSize(
          size: size,
          child: Stack(
            fit: StackFit.expand,
            children: [
              if (widget.room)
                RepaintBoundary(
                  child: CustomPaint(isComplex: true, painter: _RoomPainter(this, palette)),
                ),
              CustomPaint(willChange: _animates, painter: _FigurePainter(this, palette)),
            ],
          ),
        );
      },
    );
    if (!_animates) {
      // Permissive: where an image can't be taken she is simply painted.
      stage = SnapshotWidget(
        controller: _snapshot,
        mode: SnapshotMode.permissive,
        autoresize: true,
        child: stage,
      );
    }
    final label = widget.semanticLabel;
    stage = label == null
        ? ExcludeSemantics(child: stage)
        : Semantics(image: true, label: label, excludeSemantics: true, child: stage);
    // Her own layer: a frame of hers repaints her, not the screen around her.
    // (It isolates nothing: the grain's modulate still reaches the room.)
    return RepaintBoundary(child: ClipRect(child: stage));
  }

  static Size _boxSize(BoxConstraints c) {
    var w = c.hasBoundedWidth ? c.maxWidth : null;
    var h = c.hasBoundedHeight ? c.maxHeight : null;
    w ??= h != null ? h * .75 : 300;
    h ??= w / .75;
    return c.constrain(Size(w, h));
  }
}

class _Repaint extends ChangeNotifier {
  void ping() => notifyListeners();
}

/// The still room, through the rig's camera. It repaints only when the
/// camera moves, so the engine can keep its raster while she moves.
class _RoomPainter extends CustomPainter {
  _RoomPainter(this.state, this.palette) : super(repaint: state._roomRepaint);
  final MiraFigureState state;
  final MiraPalette palette;

  @override
  void paint(Canvas canvas, Size size) {
    canvas
      ..save()
      ..clipRect(Offset.zero & size)
      ..transform(state.rig.camera.matrix4);
    MiraFigureState.art.paintRoom(canvas, palette);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_RoomPainter old) =>
      !identical(old.state, state) || !identical(old.palette, palette);
}

/// Mira, then the grain over the whole stage (room included: it multiplies
/// what is beneath). Without the room, figure and grain share one layer so
/// the grain stays on her.
class _FigurePainter extends CustomPainter {
  _FigurePainter(this.state, this.palette) : super(repaint: state._figureRepaint);
  final MiraFigureState state;
  final MiraPalette palette;

  @override
  void paint(Canvas canvas, Size size) {
    final box = Offset.zero & size;
    final room = state.widget.room;
    canvas
      ..save()
      ..clipRect(box);
    if (!room) canvas.saveLayer(box, Paint());
    canvas
      ..save()
      ..transform(state.rig.camera.matrix4);
    MiraFigureState.art.paintFigure(canvas, palette, frame: state.rig.out, props: room);
    canvas.restore();
    final grain = state._grain;
    if (grain != null) MiraGrain.paint(canvas, box, grain);
    if (!room) canvas.restore();
    canvas.restore();
  }

  @override
  bool shouldRepaint(_FigurePainter old) =>
      !identical(old.state, state) || !identical(old.palette, palette);
}
