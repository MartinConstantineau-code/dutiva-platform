// Native push registration through Firebase Messaging. Android saves the
// FCM registration token as `fcm`. iOS asks the plugin for the underlying
// APNs device token and saves that as `apns`, so the server's direct APNs
// channel remains the delivery path ADR-0001 names. Firebase is only the
// operating-system registration layer here; no analytics or member data
// goes through it.
//
// The Firebase application details are build configuration, not provider
// secrets: they identify the Firebase project to the client. APNs signing
// keys, FCM service-account credentials and every provider key stay on
// the server. A development or release build passes:
//   --dart-define=FIREBASE_PROJECT_ID=…
//   --dart-define=FIREBASE_SENDER_ID=…
//   --dart-define=FIREBASE_ANDROID_API_KEY=…
//   --dart-define=FIREBASE_ANDROID_APP_ID=…
//   --dart-define=FIREBASE_IOS_API_KEY=…
//   --dart-define=FIREBASE_IOS_APP_ID=…

import 'dart:io';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';

const _projectId = String.fromEnvironment('FIREBASE_PROJECT_ID');
const _senderId = String.fromEnvironment('FIREBASE_SENDER_ID');
const _androidApiKey = String.fromEnvironment('FIREBASE_ANDROID_API_KEY');
const _androidAppId = String.fromEnvironment('FIREBASE_ANDROID_APP_ID');
const _iosApiKey = String.fromEnvironment('FIREBASE_IOS_API_KEY');
const _iosAppId = String.fromEnvironment('FIREBASE_IOS_APP_ID');

/// A device's native push registration.
class DevicePush {
  const DevicePush();

  bool get _android => Platform.isAndroid;
  bool get _ios => Platform.isIOS;

  /// The build carries the Firebase app details registration needs.
  bool get configured =>
      _projectId.isNotEmpty &&
      _senderId.isNotEmpty &&
      ((_android && _androidApiKey.isNotEmpty && _androidAppId.isNotEmpty) ||
          (_ios && _iosApiKey.isNotEmpty && _iosAppId.isNotEmpty));

  /// This device can register a native push address.
  bool get supported => (_android || _ios) && configured;

  /// The address's backend channel.
  String? get platform => _android ? 'fcm' : (_ios ? 'apns' : null);

  static Future<void>? _initializing;

  Future<void> _init() async {
    if (!supported || Firebase.apps.isNotEmpty) return;
    if (_initializing case final ready?) return ready;
    final initializing = Firebase.initializeApp(
      options: _android
          ? const FirebaseOptions(
              apiKey: _androidApiKey,
              appId: _androidAppId,
              projectId: _projectId,
              messagingSenderId: _senderId,
            )
          : const FirebaseOptions(
              apiKey: _iosApiKey,
              appId: _iosAppId,
              projectId: _projectId,
              messagingSenderId: _senderId,
              iosBundleId: 'ca.dutiva.dutivaWellness',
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
    await _init();
    final settings = await FirebaseMessaging.instance.getNotificationSettings();
    return settings.authorizationStatus == AuthorizationStatus.denied;
  }

  /// Notifications are already allowed; no prompt is needed.
  Future<bool> allowed() async {
    if (!supported) return false;
    await _init();
    return _allows(await FirebaseMessaging.instance.getNotificationSettings());
  }

  /// Asks for permission if needed; the device's token, or null when refused.
  Future<String?> subscribe() async {
    if (!supported) return null;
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

    // APNs registration is asynchronous after the permission prompt. The
    // plugin exposes null until UIApplication answers, so give it a few
    // short turns before treating the registration as unavailable.
    for (var attempt = 0; attempt < 8; attempt++) {
      final token = await messaging.getAPNSToken();
      if (token != null && token.isNotEmpty) return token.toLowerCase();
      await Future<void>.delayed(const Duration(milliseconds: 150));
    }
    return null;
  }
}
