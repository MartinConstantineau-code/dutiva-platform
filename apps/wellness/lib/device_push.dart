// The device's native push address: Firebase Cloud Messaging on Android,
// the Apple Push Notification service on iPhone and iPad. The browser's
// Web Push subscription stays `push_offer.dart`; this export keeps the
// Firebase implementation out of web and desktop test builds.

export 'device_push_stub.dart' if (dart.library.io) 'device_push_io.dart';
