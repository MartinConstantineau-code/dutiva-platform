// Mira as an Android conversation bubble (Android 11+): her conversation
// floats over other apps in a small window, when the member asks for it
// from Mira's menu; the app never floats her on its own.
//
// The bubble's window draws the same Flutter engine as the app (one vault,
// one conversation, one app lock; MainActivity and MiraBubbleActivity share
// it, see WellnessEngine.kt). The native side tells this side which window
// it is drawing in, and the app draws only Mira's conversation in the
// bubble. Nothing about the member's record goes into the notification:
// only her name, her presence line and her face.

import 'dart:async';
import 'dart:ui' as ui;

import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:dutiva_l10n/wellness.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// What the device offers for Mira's bubble.
enum BubbleState {
  /// Not Android 11+, not Android, or the web: no menu item.
  unsupported,

  /// The member turned bubbles off for the app: the item says so and
  /// offers the system's settings.
  off,

  /// Mira can float.
  ready,
}

/// What a float request did.
enum FloatResult { floating, permission, refused }

/// The platform seam (a fake in tests).
abstract class BubblePort {
  /// True while this engine draws in the bubble's window.
  ValueListenable<bool> get inBubble;

  /// Whether to draw Mira's face for the bubble's icon (the platform's
  /// port does; a test's fake can't rasterize off screen).
  bool get wantsAvatar;
  Future<BubbleState> state();
  Future<FloatResult> float({
    required String name,
    required String you,
    required String line,
    required String channel,
    Uint8List? avatar,
  });
  Future<void> close();
  Future<void> openSettings();
}

/// The app's port: the native channel on Android, nothing elsewhere.
class PlatformBubble implements BubblePort {
  PlatformBubble._() {
    if (_supported) {
      _channel.setMethodCallHandler((call) async {
        if (call.method == 'surface') _inBubble.value = call.arguments == 'bubble';
      });
    }
  }

  static final instance = PlatformBubble._();

  static const _channel = MethodChannel('ca.dutiva.wellness/bubble');
  static bool get _supported => !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  final _inBubble = ValueNotifier(false);

  @override
  ValueListenable<bool> get inBubble => _inBubble;

  @override
  bool get wantsAvatar => true;

  @override
  Future<BubbleState> state() async {
    if (!_supported) return BubbleState.unsupported;
    try {
      return switch (await _channel.invokeMethod<String>('state')) {
        'ready' => BubbleState.ready,
        'off' => BubbleState.off,
        _ => BubbleState.unsupported,
      };
    } on Object {
      return BubbleState.unsupported;
    }
  }

  @override
  Future<FloatResult> float({
    required String name,
    required String you,
    required String line,
    required String channel,
    Uint8List? avatar,
  }) async {
    try {
      final r = await _channel.invokeMethod<String>('float', {
        'name': name,
        'you': you,
        'line': line,
        'channel': channel,
        'avatar': avatar,
      });
      return switch (r) {
        'floating' => FloatResult.floating,
        'permission' => FloatResult.permission,
        _ => FloatResult.refused,
      };
    } on Object {
      return FloatResult.refused;
    }
  }

  @override
  Future<void> close() async {
    if (_supported) await _channel.invokeMethod<void>('close');
  }

  @override
  Future<void> openSettings() async {
    if (_supported) await _channel.invokeMethod<bool>('settings');
  }
}

/// The bubble port for the app's subtree (the platform's by default).
class BubbleScope extends InheritedWidget {
  const BubbleScope({super.key, required this.port, required super.child});
  final BubblePort port;

  static BubblePort of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<BubbleScope>()?.port ?? PlatformBubble.instance;

  @override
  bool updateShouldNotify(BubbleScope old) => old.port != port;
}

/// Floats Mira, saying what stopped it if something did. [avatar] draws
/// her face for the bubble's icon (rendered off screen; the app's icon
/// stands in when it can't be).
Future<void> floatMira(BuildContext context, {required Widget avatar}) async {
  final port = BubbleScope.of(context);
  final messenger = ScaffoldMessenger.of(context);
  final say = context.t;
  final state = await port.state();
  if (state == BubbleState.off) {
    messenger.showSnackBar(
      SnackBar(
        content: Text(say(WellnessMira.bubblesOff)),
        action: SnackBarAction(
          label: say(WellnessMira.bubbleSettings),
          onPressed: port.openSettings,
        ),
      ),
    );
    return;
  }
  if (state != BubbleState.ready || !context.mounted) return;
  final face = port.wantsAvatar ? await renderAvatar(context, avatar) : null;
  if (!context.mounted) return;
  final r = await port.float(
    name: say(WellnessCommon.mira),
    you: say(WellnessMira.bubbleYou),
    line: say(WellnessMira.presence),
    channel: say(WellnessMira.bubbleChannel),
    avatar: face,
  );
  switch (r) {
    case FloatResult.floating:
      break;
    case FloatResult.permission:
      messenger.showSnackBar(SnackBar(content: Text(say(WellnessMira.bubbleAllow))));
    case FloatResult.refused:
      messenger.showSnackBar(SnackBar(content: Text(say(WellnessMira.bubbleRefused))));
  }
}

/// Draws [child] off screen, [size] logical pixels square at 3x, as PNG.
/// Null when it can't be drawn.
Future<Uint8List?> renderAvatar(BuildContext context, Widget child, {double size = 96}) async {
  try {
    final view = View.of(context);
    final boundary = RenderRepaintBoundary();
    final renderView = RenderView(
      view: view,
      child: RenderPositionedBox(child: boundary),
      configuration: ViewConfiguration(
        logicalConstraints: BoxConstraints.tight(Size.square(size)),
        devicePixelRatio: 1,
      ),
    );
    final pipeline = PipelineOwner()..rootNode = renderView;
    renderView.prepareInitialFrame();
    final build = BuildOwner(focusManager: FocusManager());
    final root = RenderObjectToWidgetAdapter<RenderBox>(
      container: boundary,
      child: InheritedTheme.captureAll(
        context,
        MediaQuery(
          data: MediaQuery.of(context).copyWith(disableAnimations: true),
          child: Localizations.override(
            context: context,
            child: Directionality(
              textDirection: Directionality.of(context),
              child: SizedBox.square(dimension: size, child: child),
            ),
          ),
        ),
      ),
    ).attachToRenderTree(build);
    build
      ..buildScope(root)
      ..finalizeTree();
    pipeline
      ..flushLayout()
      ..flushCompositingBits()
      ..flushPaint();
    final image = await boundary.toImage(pixelRatio: 3);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    return bytes?.buffer.asUint8List();
  } on Object {
    return null;
  }
}
