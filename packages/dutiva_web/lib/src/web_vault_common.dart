import 'dart:typed_data';

import 'package:dutiva_bridge/dutiva_bridge.dart';

/// How an app opens its core at [dbPath] with [key].
typedef VaultOpener = Future<DutivaCore> Function(String dbPath, Uint8List key);

/// Another window of the app has the vault open; this one opens it once
/// that one closes (the browser only).
class VaultOpenElsewhere implements Exception {
  const VaultOpenElsewhere();
}
