// A device never opens the web's vault: see web_vault_web.dart.

import 'dart:typed_data';

import 'package:dutiva_bridge/dutiva_bridge.dart';

import 'web_vault_common.dart';

/// Only the web build has a browser to keep the vault in.
Future<DutivaCore> openWebVault({
  required String name,
  required String dbPath,
  required VaultOpener open,
  bool takeOver = false,
  bool preserveDeviceCopy = false,
}) => throw UnsupportedError('openWebVault runs only in the browser');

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

/// Only the web build keeps keys in the browser.
Future<Uint8List> webVaultKey(String name) =>
    throw UnsupportedError('webVaultKey runs only in the browser');
