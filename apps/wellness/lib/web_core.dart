// The real core in the browser (ADR-0008): Wellness's vault kept between
// visits, through the shared `dutiva_web` (its window lock, its bytes in
// the site's private files, its key wrapped by WebCrypto).

import 'package:dutiva_bridge/dutiva_bridge.dart';
import 'package:dutiva_web/web_vault.dart';

export 'package:dutiva_web/web_vault.dart' show VaultOpenElsewhere;

/// Opens Wellness's core in the browser. [vaultName] is `wellness` for
/// Dutiva's server, another for a server of the member's own (ADR-0012).
Future<DutivaCore> openWebCore({
  required String supabaseUrl,
  required String anonKey,
  String vaultName = 'wellness',
}) => openWebVault(
  name: vaultName,
  dbPath: '/wellness.db',
  open: (dbPath, key) =>
      DutivaCore.openWellness(dbPath: dbPath, key: key, supabaseUrl: supabaseUrl, anonKey: anonKey),
);
