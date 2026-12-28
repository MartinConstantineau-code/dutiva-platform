// A device never opens the web's vault: see web_vault_web.dart.

import 'dart:typed_data';

import 'web_vault_common.dart';

/// Only the web build has a browser to keep the vault in.
Future<T> openProductWebVault<T>({
  required String name,
  required String dbPath,
  required ProductVaultOpener<T> open,
  required VaultRestore restore,
  required VaultSnapshot<T> snapshot,
  required VaultChanges<T> changes,
  bool takeOver = false,
  bool preserveDeviceCopy = false,
}) => throw UnsupportedError('openProductWebVault runs only in the browser');

/// Only the web build has another window to take the vault from.
void takeOverVault(String name) {}

/// Only the web build has a browser vault to reset.
Future<void> resetWebVault(
  String name, {
  bool requireClosed = false,
  Future<void> Function()? beforeReload,
}) async {}

/// Only the web build has browser cross-origin isolation state.
bool webVaultCrossOriginIsolated() => false;

/// Only the web build carries destructive-recovery hints across a reload.
bool consumeWebVaultResetHint(String name) => false;

/// Only the web build has a browser vault file to inspect.
Future<bool> webVaultExists(String name) async => false;

/// Only the web build has a browser vault keeper to flush.
Future<void> flushProductWebVault(String name) async {}

/// Only the web build has a browser vault file to publish.
Future<void> writeFreshWebVault(
  String name,
  Uint8List bytes, {
  Future<void> Function()? beforeSave,
}) => throw UnsupportedError('writeFreshWebVault runs only in the browser');

/// Only the web build keeps keys in the browser.
Future<Uint8List> webVaultKey(String name) =>
    throw UnsupportedError('webVaultKey runs only in the browser');

/// Only the web build keeps keys in the browser.
Future<void> replaceWebVaultKey(String name, Uint8List bytes) =>
    throw UnsupportedError('replaceWebVaultKey runs only in the browser');
