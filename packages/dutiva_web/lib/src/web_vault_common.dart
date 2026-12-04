import 'dart:typed_data';

import 'package:dutiva_bridge/dutiva_bridge.dart';

/// How an app opens its core at [dbPath] with [key].
typedef VaultOpener = Future<DutivaCore> Function(String dbPath, Uint8List key);

/// How a product core opens at [dbPath] with [key].
typedef ProductVaultOpener<T> = Future<T> Function(String dbPath, Uint8List key);

/// Puts saved vault bytes back before the product core opens (the browser).
typedef VaultRestore = Future<void> Function(String dbPath, Uint8List bytes);

/// Reads a product core's encrypted vault bytes.
typedef VaultSnapshot<T> = Future<Uint8List> Function(T core);

/// Reads a product core vault's change count. The monolith still exposes
/// it as a platform integer while Library's mirrored product surface exposes
/// a plain Dart int; it is only compared for equality.
typedef VaultChanges<T> = Future<Object> Function(T core);

/// Another window of the app has the vault open; this one opens it once
/// that one closes (the browser only).
class VaultOpenElsewhere implements Exception {
  const VaultOpenElsewhere();
}
