// No native push outside Android and iOS (or before the native build's
// Firebase configuration is given).

/// A device's native push registration.
class DevicePush {
  const DevicePush();

  /// The build carries the Firebase app details registration needs.
  bool get configured => false;

  /// This device can register a native push address.
  bool get supported => false;

  /// The address's backend channel (`fcm` or `apns`), when supported.
  String? get platform => null;

  /// The system refused notifications for this app.
  Future<bool> denied() async => false;

  /// Notifications are already allowed; no prompt is needed.
  Future<bool> allowed() async => false;

  /// Asks for permission if needed; the device's token, or null when refused.
  Future<String?> subscribe() async => null;

  /// The device's current token without asking for permission.
  Future<String?> token() async => null;
}
