import 'package:flutter/foundation.dart';

/// How a product core opens at [dbPath] with [key].
typedef ProductVaultOpener<T> = Future<T> Function(String dbPath, Uint8List key);

/// Puts saved vault bytes back before the product core opens (the browser).
typedef VaultRestore = Future<void> Function(String dbPath, Uint8List bytes);

/// Reads a product core's encrypted vault bytes.
typedef VaultSnapshot<T> = Future<Uint8List> Function(T core);

/// Reads a product core vault's change count; it is only compared for equality.
typedef VaultChanges<T> = Future<Object> Function(T core);

/// The browser's saved vault or wrapped key could not be opened. [cause]
/// stays diagnostic-only; the member-facing recovery never exposes it.
class WebVaultOpenFailure implements Exception {
  const WebVaultOpenFailure({required this.vaultName, required this.cause});

  final String vaultName;
  final Object cause;

  @override
  String toString() => 'browser vault $vaultName did not open: ${cause.runtimeType}';
}

/// The browser or the deployment cannot supply the cross-origin isolation
/// the web core needs. This is never evidence that the saved vault is
/// corrupt, so it must never lead to destructive vault recovery.
class WebVaultUnsupportedFailure implements Exception {
  const WebVaultUnsupportedFailure();

  @override
  String toString() => 'browser vault isolation is unavailable';
}

/// Another window of the app has the vault open; this one opens it once
/// that one closes (the browser only).
class VaultOpenElsewhere implements Exception {
  const VaultOpenElsewhere();
}

/// Whether the browser's latest vault write has failed and not yet succeeded.
/// Only the browser keeper changes this; apps listen and show the recovery
/// warning. On a device it stays false.
final webVaultSaveFailed = ValueNotifier<bool>(false);
