/// Carrying one memory between Dutiva apps (ADR-0002): the member sends a
/// memory's words through the operating system's share sheet, and the
/// receiving app shows what arrived and keeps it only if they say so.
///
/// This package is the shared mechanism; each app draws its own screens in
/// its own look and keeps the memory through the core
/// (`keep_carried`), which sets the rules. Nothing here stores anything,
/// and no app shares a container with another.
///
/// - [carry] hands plain text, and nothing else, to the share sheet.
/// - [CarryInbox] holds text shared into the app until the app takes it.
///   Android only for now: iOS needs a share extension.
library;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';

/// Hands [text] to the share sheet, as plain text only: no subject, no
/// title, no file. [origin] anchors the sheet on tablets.
Future<void> carry(String text, {Rect? origin}) =>
    SharePlus.instance.share(ShareParams(text: text, sharePositionOrigin: origin));

/// Text shared into this app, waiting to be shown. One piece at a time,
/// in memory only: if the app is closed before the member answers, it is
/// gone, and nothing was kept.
class CarryInbox extends ChangeNotifier {
  CarryInbox._();

  /// The app's inbox.
  static final instance = CarryInbox._();

  static const _channel = MethodChannel('ca.dutiva/carry');

  String? _waiting;
  bool _started = false;

  /// What arrived and has not been taken yet.
  String? get waiting => _waiting;

  /// Starts listening (once). Where the platform cannot receive, nothing
  /// ever arrives.
  Future<void> start() async {
    if (_started) return;
    _started = true;
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'arrived') await _take();
    });
    await _take();
  }

  Future<void> _take() async {
    try {
      final text = await _channel.invokeMethod<String>('take');
      if (text != null) arrive(text);
    } on MissingPluginException {
      // Not a platform that receives.
    } on PlatformException {
      // Nothing to take.
    }
  }

  /// Something arrived (the platform, or a test). A newer arrival replaces
  /// one not yet taken: the member sees the last thing they shared.
  void arrive(String text) {
    _waiting = text;
    notifyListeners();
  }

  /// Takes what waits, once.
  String? claim() {
    final text = _waiting;
    _waiting = null;
    return text;
  }
}
