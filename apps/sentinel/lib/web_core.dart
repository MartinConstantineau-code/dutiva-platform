// The real core in the browser (ADR-0008): Sentinel's copy of the estate kept
// between visits, through the shared `dutiva_web` (its window lock, its
// bytes in the site's private files, its key wrapped by WebCrypto).

import 'package:dutiva_bridge/sentinel.dart';
import 'package:dutiva_web/web_vault.dart';

export 'package:dutiva_web/web_vault.dart' show VaultOpenElsewhere;

/// Opens Sentinel's core in the browser.
Future<SentinelCore> openWebCore({
  required String supabaseUrl,
  required String anonKey,
  bool takeOver = false,
}) => openProductWebVault<SentinelCore>(
  name: 'sentinel',
  dbPath: '/sentinel.db',
  takeOver: takeOver,
  open: (dbPath, key) => SentinelCore.openSentinel(
    dbPath: dbPath,
    key: key,
    supabaseUrl: supabaseUrl,
    anonKey: anonKey,
  ),
  restore: (path, bytes) => SentinelCore.restoreVaultSnapshot(dbPath: path, bytes: bytes),
  snapshot: (core) => core.vaultSnapshot(),
  changes: (core) => core.vaultChanges(),
);
