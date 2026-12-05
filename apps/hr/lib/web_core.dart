// The real core in the browser (ADR-0008): HR's copy of the workspace kept
// between visits, through the shared `dutiva_web` (its window lock, its
// bytes in the site's private files, its key wrapped by WebCrypto).

import 'package:dutiva_bridge/hr.dart';
import 'package:dutiva_web/web_vault.dart';

export 'package:dutiva_web/web_vault.dart' show VaultOpenElsewhere;

/// Opens HR's core in the browser.
Future<HrCore> openWebCore({required String supabaseUrl, required String anonKey}) =>
    openProductWebVault<HrCore>(
      name: 'hr',
      dbPath: '/hr.db',
      open: (dbPath, key) =>
          HrCore.openHr(dbPath: dbPath, key: key, supabaseUrl: supabaseUrl, anonKey: anonKey),
      restore: (path, bytes) => HrCore.restoreVaultSnapshot(dbPath: path, bytes: bytes),
      snapshot: (core) => core.vaultSnapshot(),
      changes: (core) => core.vaultChanges(),
    );
