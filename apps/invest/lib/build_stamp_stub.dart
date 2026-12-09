// A device build carries no web stamp: see build_stamp_web.dart.

/// This build's own stamp, or null where the web's stamping does not apply.
String? ownBuildStamp() => null;

/// The stamp the server now serves, or null where there is no page to ask.
Future<String?> serverBuildStamp() async => null;

/// Reloads the app so the server's newer build runs; nothing on a device.
void reloadForUpdate() {}
