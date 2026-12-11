/// A mouse wheel glides, as it does on every other page in the browser.
///
/// Flutter moves a scroll view by a wheel notch's whole delta in one frame
/// (about 100 px on the web), so a page in a Flutter web app jumps where
/// the browser's own pages glide. [WheelGlide] spreads each notch over a
/// few frames instead; notches that come quickly add up, so a fast spin
/// travels further, as in the browser. Only a mouse wheel: a trackpad
/// already sends small, continuous deltas, and touch has its own physics.
/// With reduced motion a notch moves at once.
///
/// It is behaviour copied from the platform, not brand motion, so it is
/// not a design token. [GlideBinding] installs it for a whole app; it is
/// on in the browser only (ADR-0008), where the pages around the app set
/// the expectation.
library;

import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

import 'motion.dart' show MotionPreference;

/// How quickly a notch arrives: the time constant of its ease-out. Most of
/// a notch has moved within three of these (about 150 ms, as in Chrome).
const wheelGlideTau = Duration(milliseconds: 50);

/// Spreads mouse wheel notches over frames, handing each step to [emit] as
/// a smaller [PointerScrollEvent] at the same place.
class WheelGlide {
  WheelGlide({required this.emit, bool Function()? reducedMotion})
    : _reduced =
          reducedMotion ??
          (() => PlatformDispatcher.instance.accessibilityFeatures.disableAnimations);

  /// Where the glided steps go: the binding's own pointer handling.
  final void Function(PointerEvent event) emit;
  final bool Function() _reduced;

  PointerScrollEvent? _last;
  Offset _left = Offset.zero;
  Duration? _then;
  bool _scheduled = false;

  /// Whether [event] is taken to glide; when false, handle it as it is.
  bool take(PointerEvent event) {
    if (event is! PointerScrollEvent || event.kind != PointerDeviceKind.mouse) return false;
    if (_reduced()) return false;
    // Another device's notch: the glide under way finishes at once. The
    // same mouse moving keeps gliding, from where the pointer is now.
    final last = _last;
    if (last != null && last.device != event.device) _flush();
    _last = event;
    _left += event.scrollDelta;
    _schedule();
    return true;
  }

  void _schedule() {
    if (_scheduled) return;
    _scheduled = true;
    SchedulerBinding.instance.scheduleFrameCallback(_frame);
    SchedulerBinding.instance.scheduleFrame();
  }

  void _frame(Duration now) {
    _scheduled = false;
    final then = _then ?? now - const Duration(milliseconds: 16);
    _then = now;
    final dt = (now - then).inMicroseconds.clamp(0, 100000);
    final share = 1 - math.exp(-dt / wheelGlideTau.inMicroseconds);
    var step = _left * share;
    // The last half pixel goes at once: no endless tail.
    if ((_left - step).distance < 0.5) step = _left;
    _send(step);
    if (_left == Offset.zero) {
      _then = null;
    } else {
      _schedule();
    }
  }

  void _flush() => _send(_left);

  void _send(Offset step) {
    final last = _last;
    if (last == null || step == Offset.zero) return;
    _left -= step;
    emit(
      PointerScrollEvent(
        timeStamp: last.timeStamp,
        kind: last.kind,
        device: last.device,
        position: last.position,
        embedderId: last.embedderId,
        scrollDelta: step,
      ),
    );
  }
}

/// The app's binding with [WheelGlide] in the browser. Call
/// [GlideBinding.ensureInitialized] where `WidgetsFlutterBinding.ensureInitialized`
/// would be: first in `main`, before anything else makes a binding.
class GlideBinding extends WidgetsFlutterBinding {
  static bool _made = false;

  /// The app's own Reduce Motion setting. Apps assign this after reading
  /// their preferences; the platform's setting applies whether or not they do.
  static bool Function()? get appReducedMotion => MotionPreference.reducedMotion;
  static set appReducedMotion(bool Function()? value) => MotionPreference.reducedMotion = value;

  /// The binding, made the first time.
  static WidgetsBinding ensureInitialized() {
    if (!_made) {
      _made = true;
      GlideBinding();
    }
    return WidgetsBinding.instance;
  }

  late final WheelGlide _glide = WheelGlide(
    emit: _pass,
    reducedMotion: () => MotionPreference.isReduced,
  );

  void _pass(PointerEvent event) => super.handlePointerEvent(event);

  @override
  void handlePointerEvent(PointerEvent event) {
    if (kIsWeb && _glide.take(event)) return;
    super.handlePointerEvent(event);
  }
}
