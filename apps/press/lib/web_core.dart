// The real core in the browser (ADR-0008): Press's copy of the desk kept
// between visits, through the shared `dutiva_web` (its window lock, its
// bytes in the site's private files, its key wrapped by WebCrypto).

import 'package:dutiva_bridge/press.dart';
import 'package:dutiva_web/web_vault.dart';

export 'package:dutiva_web/web_vault.dart' show VaultOpenElsewhere;

/// Opens Press's core in the browser.
Future<PressCore> openWebCore({required String supabaseUrl, required String anonKey}) =>
    openProductWebVault<PressCore>(
      name: 'press',
      dbPath: '/press.db',
      open: (dbPath, key) =>
          PressCore.openPress(dbPath: dbPath, key: key, supabaseUrl: supabaseUrl, anonKey: anonKey),
      restore: (path, bytes) => PressCore.restoreVaultSnapshot(dbPath: path, bytes: bytes),
      snapshot: (core) => core.vaultSnapshot(),
      changes: (core) => core.vaultChanges(),
    );
