// Native push registration. Android uses Firebase Messaging and saves
// the FCM registration token as `fcm`. iOS uses Runner's small platform
// channel for the operating system's own APNs registration and saves that
// device token as `apns`, so an iPhone never needs Firebase configured or
// initialized for reminders. The server's direct APNs channel remains the
// delivery path ADR-0001 names.
//
// Android's Firebase application details are build configuration, not
// provider secrets: they identify the Firebase project to the client. APNs
// signing keys, FCM service-account credentials and every provider key
// stay on the server. A development or release build passes:
//   --dart-define=FIREBASE_PROJECT_ID=…
//   --dart-define=FIREBASE_SENDER_ID=…
//   --dart-define=FIREBASE_ANDROID_API_KEY=…
//   --dart-define=FIREBASE_ANDROID_APP_ID=…

import 'dart:io';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/services.dart';

const _projectId = String.fromEnvironment('FIREBASE_PROJECT_ID');
const _senderId = String.fromEnvironment('FIREBASE_SENDER_ID');
const _androidApiKey = String.fromEnvironment('FIREBASE_ANDROID_API_KEY');
const _androidAppId = String.fromEnvironment('FIREBASE_ANDROID_APP_ID');

/// A device's native push registration.
class DevicePush {
  const DevicePush();

  bool get _android => Platform.isAndroid;
  bool get _ios => Platform.isIOS;

  /// The build carries the Firebase app details registration needs.
  bool get configured {
    // iOS registers with APNs directly through Runner's method channel;
    // Firebase is Android's registration layer only.
    if (_ios) return true;
    return _android &&
        _projectId.isNotEmpty &&
        _senderId.isNotEmpty &&
        _androidApiKey.isNotEmpty &&
        _androidAppId.isNotEmpty;
  }

  /// This device can register a native push address.
  bool get supported => (_android || _ios) && configured;

  /// The address's backend channel.
  String? get platform => _android ? 'fcm' : (_ios ? 'apns' : null);

  static Future<void>? _initializing;

  static const _apns = MethodChannel('ca.dutiva.wellness/apns');

  Future<void> _init() async {
    if (!_android || !supported || Firebase.apps.isNotEmpty) return;
    if (_initializing case final ready?) return ready;
    final initializing = Firebase.initializeApp(
      options: const FirebaseOptions(
        apiKey: _androidApiKey,
        appId: _androidAppId,
        projectId: _projectId,
        messagingSenderId: _senderId,
      ),
    );
    _initializing = initializing;
    try {
      await initializing;
    } catch (_) {
      _initializing = null;
      rethrow;
    }
  }

  static bool _allows(NotificationSettings settings) =>
      settings.authorizationStatus == AuthorizationStatus.authorized ||
      settings.authorizationStatus == AuthorizationStatus.provisional;

  /// The system refused notifications for this app.
  Future<bool> denied() async {
    if (!supported) return false;
    if (_ios) return await _apns.invokeMethod<String>('settings') == 'denied';
    await _init();
    final settings = await FirebaseMessaging.instance.getNotificationSettings();
    return settings.authorizationStatus == AuthorizationStatus.denied;
  }

  /// Notifications are already allowed; no prompt is needed.
  Future<bool> allowed() async {
    if (!supported) return false;
    if (_ios) return await _apns.invokeMethod<String>('settings') == 'allowed';
    await _init();
    return _allows(await FirebaseMessaging.instance.getNotificationSettings());
  }

  /// Asks for permission if needed; the device's token, or null when refused.
  Future<String?> subscribe() async {
    if (!supported) return null;
    if (_ios) {
      final yes = await _apns.invokeMethod<bool>('permission') ?? false;
      return yes ? token() : null;
    }
    await _init();
    final settings = await FirebaseMessaging.instance.requestPermission(sound: true);
    return _allows(settings) ? token() : null;
  }

  /// The device's current token without asking for permission.
  Future<String?> token() async {
    if (!supported) return null;
    await _init();
    final messaging = FirebaseMessaging.instance;
    if (_android) {
      // `portal-notify` sends an FCM v1 registration token. firebase_messaging
      // 17 deprecates this accessor in favour of installation IDs for a newer
      // direct-send contract; the server contract still needs the token.
      // ignore: deprecated_member_use
      return messaging.getToken();
    }

    // APNs registration is asynchronous after the permission prompt.
    // Runner keeps UIApplication's answer; asking also starts the next
    // registration, so give it a few short turns before treating the
    // registration as unavailable.
    for (var attempt = 0; attempt < 8; attempt++) {
      final token = await _apns.invokeMethod<String>('register');
      if (token != null && token.isNotEmpty) return token.toLowerCase();
      await Future<void>.delayed(const Duration(milliseconds: 150));
    }
    return null;
  }
}
