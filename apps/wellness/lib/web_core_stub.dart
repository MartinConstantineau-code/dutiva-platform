// A device never opens the web's vault: see web_core_web.dart.

import 'package:dutiva_bridge/dutiva_bridge.dart';

/// Only the web build has a browser to keep the vault in.
Future<DutivaCore> openWebCore({
  required String supabaseUrl,
  required String anonKey,
  String vaultName = 'wellness',
}) => throw UnsupportedError('openWebCore runs only in the browser');

/// Another window of the app has the vault open (the browser only).
class VaultOpenElsewhere implements Exception {
  const VaultOpenElsewhere();
}
