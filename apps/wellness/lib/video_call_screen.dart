// The video call (docs/plans/mira-avatar.md, release C1): the voice call
// with Mira in front of it, full screen, with captions. It is the same call
// as the strip (the same machine, the same turns in the conversation): Back
// returns to the strip with the call still on, End ends it. She greets the
// member as it opens. The member's camera is never opened.
//
// Layouts: a phone upright has the call's panel at the bottom and a header
// at the top, Mira between them; a phone held sideways, a tablet or a
// laptop window puts both in a column on the right, Mira on the left. Text
// and controls sit on panels, never straight on her room, and the 9-8-8
// notice is in the header in every layout.
//
// Captions: the sentence she is saying, the words said dark and the rest
// lighter; a screen reader gets each whole line once. With no voice on
// the device the captions are all there is, and the panel says so.
//
// The app lock: this route sits above the lock, so with the lock on it
// closes as the app goes to the background (the call ends with the screen
// behind it), and nothing of the conversation shows over the lock.

import 'dart:async';
import 'dart:math' as math;

import 'package:dutiva_design/wellness.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:dutiva_l10n/wellness.dart';
import 'package:dutiva_mira/dutiva_mira.dart' show MiraView;
import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';

import 'adaptive.dart';
import 'mira_figure.dart';
import 'mira_speaker.dart';
import 'reach_988.dart';
import 'settings.dart';
import 'voice.dart';

/// Shows [call] as the video call, over the whole app. [onEnd] ends the
/// call (its owner disposes it); Back keeps it going on the strip.
Future<void> openVideoCall(
  BuildContext context,
  CallController call, {
  required VoidCallback onEnd,
}) => Navigator.of(context, rootNavigator: true).push(
  MaterialPageRoute<void>(
    builder: (_) => VideoCallScreen(call: call, onEnd: onEnd),
  ),
);

class VideoCallScreen extends StatefulWidget {
  const VideoCallScreen({super.key, required this.call, required this.onEnd});
  final CallController call;

  /// Ends the call; the screen never disposes it.
  final VoidCallback onEnd;

  @override
  State<VideoCallScreen> createState() => _VideoCallScreenState();
}

class _VideoCallScreenState extends State<VideoCallScreen> {
  late final AppLifecycleListener _lifecycle;

  /// The call and her voice, as one: the same object every build, so a
  /// call that has ended (and been disposed) is never listened to again.
  late Listenable _changes = Listenable.merge([widget.call, widget.call.speaker]);
  ModalRoute<Object?>? _route;
  Prefs? _prefs;
  bool _closing = false;

  /// What the header and the panel cover of her, upright.
  double _top = 0;
  double _bottom = 0;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(onHide: _hidden);
    widget.call.addListener(_changed);
    widget.call.mira.addListener(_crisis);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _route = ModalRoute.of(context);
    _prefs = PrefsScope.maybeOf(context);
  }

  @override
  void didUpdateWidget(VideoCallScreen old) {
    super.didUpdateWidget(old);
    if (!identical(old.call, widget.call)) {
      old.call.removeListener(_changed);
      old.call.mira.removeListener(_crisis);
      widget.call.addListener(_changed);
      widget.call.mira.addListener(_crisis);
      _changes = Listenable.merge([widget.call, widget.call.speaker]);
    }
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    widget.call.removeListener(_changed);
    widget.call.mira.removeListener(_crisis);
    super.dispose();
  }

  /// The lock covers the app when it returns: this screen goes now, with
  /// no transition, so it never shows above the lock.
  void _hidden() {
    if (_prefs?.lock ?? false) _close(animate: false);
  }

  /// A crisis turn (the device's rule or the server's safety mark): the
  /// full screen steps aside so the conversation's 9-8-8 card is in front
  /// of the member at once. The call goes on, on the strip.
  void _crisis() {
    if (widget.call.mira.crisis == null || _closing) return;
    scheduleMicrotask(() => _close(animate: true));
  }

  /// The call ended elsewhere (the screen behind it closed): so does this.
  void _changed() {
    if (!widget.call.ended || _closing) return;
    _closing = true;
    // Not while the tree behind is being taken down.
    scheduleMicrotask(() => _close(animate: true));
  }

  void _close({required bool animate}) {
    _closing = true;
    final route = _route;
    if (route == null || !route.isActive) return;
    if (animate && route.isCurrent) {
      route.navigator?.pop();
    } else {
      route.navigator?.removeRoute(route);
    }
  }

  void _end() {
    _close(animate: true);
    widget.onEnd();
  }

  void _measured({double? top, double? bottom}) {
    if (!mounted || ((top ?? _top) == _top && (bottom ?? _bottom) == _bottom)) return;
    setState(() {
      _top = top ?? _top;
      _bottom = bottom ?? _bottom;
    });
  }

  @override
  Widget build(BuildContext context) {
    final t = WellnessTokens.of(context);
    final size = MediaQuery.sizeOf(context);
    final wide = size.width >= wellnessWideBreakpoint;
    final sideways = !wide && size.width > size.height;
    final call = widget.call;
    final Widget body;
    if (wide || sideways) {
      // Sideways or a wide window: her on the left, the call on the right.
      final column = wide ? 400.0 : math.min(400.0, size.width * .45);
      body = Stack(
        children: [
          Positioned.fill(
            child: CallFigure(
              key: const ValueKey('video-figure'),
              call: call,
              view: sideways ? MiraView.close : MiraView.half,
              insets: EdgeInsets.only(right: column),
            ),
          ),
          Positioned(
            top: 0,
            right: 0,
            bottom: 0,
            width: column,
            child: SafeArea(
              left: false,
              child: Padding(
                padding: const EdgeInsets.all(WellnessSpace.md),
                // The controls stay in reach however short the window: only
                // what she says scrolls.
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _Header(call: call),
                    const SizedBox(height: WellnessSpace.sm),
                    Flexible(
                      child: _Panel(call: call, changes: _changes, onEnd: _end),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      );
    } else {
      // Upright: the header above her, the call below, in one column that
      // scrolls only when the two do not fit (very large text): the panel
      // never covers Back or the notice, which come first.
      final pad = MediaQuery.paddingOf(context);
      body = Stack(
        children: [
          Positioned.fill(
            child: CallFigure(
              key: const ValueKey('video-figure'),
              call: call,
              view: MiraView.half,
              insets: EdgeInsets.only(top: pad.top + _top, bottom: pad.bottom + _bottom),
            ),
          ),
          Positioned.fill(
            child: SafeArea(
              child: LayoutBuilder(
                builder: (context, box) => SingleChildScrollView(
                  child: ConstrainedBox(
                    constraints: BoxConstraints(minHeight: box.maxHeight),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _Measured(
                          onHeight: (h) => _measured(top: h),
                          child: Padding(
                            padding: const EdgeInsets.fromLTRB(
                              WellnessSpace.md,
                              WellnessSpace.sm,
                              WellnessSpace.md,
                              WellnessSpace.sm,
                            ),
                            child: _Header(call: call),
                          ),
                        ),
                        _Measured(
                          onHeight: (h) => _measured(bottom: h),
                          child: Align(
                            alignment: Alignment.bottomCenter,
                            child: ConstrainedBox(
                              constraints: const BoxConstraints(maxWidth: wellnessReadingColumn),
                              child: Padding(
                                padding: const EdgeInsets.fromLTRB(
                                  WellnessSpace.md,
                                  0,
                                  WellnessSpace.md,
                                  WellnessSpace.md,
                                ),
                                child: _Panel(call: call, changes: _changes, onEnd: _end),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      );
    }
    return Scaffold(key: const ValueKey('video-call'), backgroundColor: t.floor, body: body);
  }
}

/// Back, the call's title, that the member's camera stays off, and the
/// 9-8-8 notice.
class _Header extends StatelessWidget {
  const _Header({required this.call});
  final CallController call;

  @override
  Widget build(BuildContext context) {
    final t = WellnessTokens.of(context);
    return Card(
      key: const ValueKey('video-header'),
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          WellnessSpace.xs,
          WellnessSpace.xs,
          WellnessSpace.lg,
          WellnessSpace.md,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                const BackButton(key: ValueKey('video-back')),
                const SizedBox(width: WellnessSpace.xs),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        context.t(WellnessVoice.videoTitle),
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      Text(
                        context.t(WellnessVoice.cameraOff),
                        style: TextStyle(color: t.text3, fontSize: WellnessTypeScale.label),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            Padding(
              padding: const EdgeInsets.only(left: WellnessSpace.md),
              child: Text988(
                context.t(WellnessCommon.miraDisclaimer),
                key: const ValueKey('video-notice'),
                style: TextStyle(color: t.text3, fontSize: WellnessTypeScale.label),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// What the call is doing, what she heard, her caption, and the
/// controls. Tapping it is the call's one gesture, as on the strip.
class _Panel extends StatelessWidget {
  const _Panel({required this.call, required this.changes, required this.onEnd});
  final CallController call;

  /// The call and its speaker.
  final Listenable changes;
  final VoidCallback onEnd;

  @override
  Widget build(BuildContext context) {
    final t = WellnessTokens.of(context);
    return ListenableBuilder(
      listenable: changes,
      builder: (context, _) {
        final v = call.view;
        final note = callNote(v.note);
        final line = callLine(call);
        final speaker = call.speaker;
        return Card(
          key: const ValueKey('video-panel'),
          margin: EdgeInsets.zero,
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: () {
              Feel.selection();
              call.tap();
            },
            child: Padding(
              padding: const EdgeInsets.all(WellnessSpace.lg),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Flexible(
                    child: SingleChildScrollView(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Semantics(
                            liveRegion: true,
                            child: Text(
                              context.t(note ?? line ?? WellnessVoice.videoTitle),
                              key: const ValueKey('video-line'),
                              style: TextStyle(
                                color: note == null ? t.text2 : t.clay,
                                height: 1.45,
                              ),
                            ),
                          ),
                          if (note != null)
                            Text(
                              context.t(WellnessVoice.retry),
                              style: TextStyle(color: t.text3, fontSize: WellnessTypeScale.label),
                            ),
                          if (speaker.silent)
                            Text(
                              context.t(WellnessVoice.captionsOnly),
                              key: const ValueKey('video-silent'),
                              style: TextStyle(color: t.text3, fontSize: WellnessTypeScale.label),
                            ),
                          const SizedBox(height: WellnessSpace.sm),
                          if (v.heard.isNotEmpty && !call.speaking)
                            Text(
                              v.heard,
                              key: const ValueKey('video-heard'),
                              style: TextStyle(
                                color: t.text2,
                                fontStyle: FontStyle.italic,
                                height: 1.5,
                              ),
                            )
                          else
                            _Caption(speaker: speaker),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: WellnessSpace.md),
                  CallControls(call: call, onEnd: onEnd, id: 'video'),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

/// Her sentence: the words said so far dark, the rest lighter, in a box
/// that keeps its height so nothing jumps as lines change. A screen
/// reader hears the whole line once, as it starts.
class _Caption extends StatelessWidget {
  const _Caption({required this.speaker});
  final MiraSpeaker speaker;

  @override
  Widget build(BuildContext context) {
    final t = WellnessTokens.of(context);
    final text = speaker.caption;
    var n = speaker.chars.clamp(0, text.length);
    // Never between the two halves of a surrogate pair.
    if (n > 0 && n < text.length && _lowSurrogate(text.codeUnitAt(n))) n--;
    const size = WellnessTypeScale.bodyLarge;
    return Semantics(
      key: const ValueKey('video-live'),
      liveRegion: true,
      label: speaker.announced,
      child: ExcludeSemantics(
        child: ConstrainedBox(
          // Three lines, whatever is said.
          constraints: BoxConstraints(
            minHeight: MediaQuery.textScalerOf(context).scale(size) * 1.45 * 3,
          ),
          child: Text.rich(
            TextSpan(
              children: [
                TextSpan(
                  text: text.substring(0, n),
                  style: TextStyle(color: t.text1),
                ),
                TextSpan(
                  text: text.substring(n),
                  style: TextStyle(color: t.text3),
                ),
              ],
            ),
            key: const ValueKey('video-caption'),
            style: const TextStyle(fontSize: size, height: 1.45),
          ),
        ),
      ),
    );
  }

  static bool _lowSurrogate(int unit) => unit >= 0xDC00 && unit <= 0xDFFF;
}

/// Tells its parent how tall its child is, after each layout that
/// changes it (her framing leaves that much free).
class _Measured extends SingleChildRenderObjectWidget {
  const _Measured({required this.onHeight, required super.child});
  final ValueChanged<double> onHeight;

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderMeasured(onHeight);

  @override
  void updateRenderObject(BuildContext context, _RenderMeasured renderObject) =>
      renderObject.onHeight = onHeight;
}

class _RenderMeasured extends RenderProxyBox {
  _RenderMeasured(this.onHeight);
  ValueChanged<double> onHeight;
  double? _last;

  @override
  void performLayout() {
    super.performLayout();
    final h = size.height;
    if (h == _last) return;
    _last = h;
    SchedulerBinding.instance.addPostFrameCallback((_) => onHeight(h));
  }
}
