// A device never opens the web's vault: see web_vault_web.dart.

import 'package:dutiva_bridge/dutiva_bridge.dart';

import 'web_vault_common.dart';

/// Only the web build has a browser to keep the vault in.
Future<DutivaCore> openWebVault({
  required String name,
  required String dbPath,
  required VaultOpener open,
  bool takeOver = false,
}) => throw UnsupportedError('openWebVault runs only in the browser');

/// Only the web build has another window to take the vault from.
void takeOverVault(String name) {}
