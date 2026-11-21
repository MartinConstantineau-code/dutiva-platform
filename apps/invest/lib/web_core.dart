// The real core in the browser (ADR-0008): Invest's book kept between
// visits, through the shared `dutiva_web` (its window lock, its bytes in
// the site's private files, its key wrapped by WebCrypto).

import 'package:dutiva_bridge/dutiva_bridge.dart';
import 'package:dutiva_web/web_vault.dart';

/// Opens Invest's core in the browser, its vault named `invest`.
Future<DutivaCore> openWebCore({required String supabaseUrl, required String anonKey}) =>
    openWebVault(
      name: 'invest',
      dbPath: '/invest.db',
      open: (dbPath, key) =>
          DutivaCore.open(dbPath: dbPath, key: key, supabaseUrl: supabaseUrl, anonKey: anonKey),
    );
