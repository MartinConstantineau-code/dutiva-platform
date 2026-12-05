// The real core in the browser (ADR-0008): Invest's book kept between
// visits, through the shared `dutiva_web` (its window lock, its bytes in
// the site's private files, its key wrapped by WebCrypto).

import 'package:dutiva_bridge/invest.dart';
import 'package:dutiva_web/web_vault.dart';

/// The browser's name for Invest's vault (its store and window lock).
const webVaultName = 'invest';

/// Opens Invest's core in the browser, its vault named `invest`. With
/// [takeOver] (opened from an emailed sign-in link) it takes the vault
/// from another window of the app instead of waiting for it to close.
Future<InvestCore> openWebCore({
  required String supabaseUrl,
  required String anonKey,
  bool takeOver = false,
  bool preserveDeviceCopy = false,
}) => openProductWebVault<InvestCore>(
  name: webVaultName,
  dbPath: '/invest.db',
  takeOver: takeOver,
  preserveDeviceCopy: preserveDeviceCopy,
  open: (dbPath, key) =>
      InvestCore.openInvest(dbPath: dbPath, key: key, supabaseUrl: supabaseUrl, anonKey: anonKey),
  restore: (path, bytes) => InvestCore.restoreVaultSnapshot(dbPath: path, bytes: bytes),
  snapshot: (core) => core.vaultSnapshot(),
  changes: (core) => core.vaultChanges(),
);
