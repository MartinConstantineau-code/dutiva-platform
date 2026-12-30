// The real core in the browser: Économie's private ledger kept between
// visits through the shared `dutiva_web` vault machinery. The vault stays
// product-scoped as `economie`; it is never a shared Dutiva container.

import 'package:dutiva_bridge/economie.dart';
import 'package:dutiva_web/web_vault.dart';

/// The browser's name for Économie's vault, its store and window lock.
const webVaultName = 'economie';

/// Opens Économie's core in the browser. With [takeOver], it takes the
/// vault from another window of the same app instead of waiting for it to
/// close; it never crosses into another product's vault.
Future<EconomieCore> openWebCore({bool takeOver = false}) => openProductWebVault<EconomieCore>(
  name: 'economie',
  dbPath: '/economie.db',
  takeOver: takeOver,
  preserveDeviceCopy: true,
  open: (dbPath, key) => EconomieCore.open(dbPath: dbPath, key: key),
  restore: (dbPath, bytes) => EconomieCore.restoreVaultSnapshot(dbPath: dbPath, bytes: bytes),
  snapshot: (core) => core.vaultSnapshot(),
  changes: (core) => core.vaultChanges(),
);
