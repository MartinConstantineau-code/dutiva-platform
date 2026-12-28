// The real core in the browser (ADR-0008): the encrypted store kept
// between visits through the shared `dutiva_web` (its window lock, its
// bytes in the site's private files, its key wrapped by WebCrypto), and
// the library's own key kept the same way under a name of its own.

import 'package:dutiva_bridge/library.dart';
import 'package:dutiva_web/web_vault.dart';

export 'package:dutiva_web/web_vault.dart' show VaultOpenElsewhere;

/// Opens Library's core in the browser. A configured portable endpoint takes
/// precedence over compile-time hosted access because it is the person's
/// explicit sync choice for this vault.
Future<LibraryCore> openWebCore({
  String? supabaseUrl,
  String? anonKey,
  String? portableEndpoint,
}) async {
  return openProductWebVault<LibraryCore>(
    name: 'library',
    dbPath: '/library.db',
    // Read or create the item key only after the vault window lock is held:
    // first-run restore replaces that key under the same lock before saving
    // the restored vault, so a concurrent boot cannot keep a stale key.
    open: (dbPath, key) async {
      final libraryKey = await webVaultKey('library-items');
      if (portableEndpoint != null && portableEndpoint.trim().isNotEmpty) {
        return LibraryCore.openPortable(
          dbPath: dbPath,
          key: key,
          libraryKey: libraryKey,
          endpointUrl: portableEndpoint,
        );
      }
      return supabaseUrl == null || anonKey == null
          ? LibraryCore.openLibrary(dbPath: dbPath, key: key, libraryKey: libraryKey)
          : LibraryCore.openHosted(
              dbPath: dbPath,
              key: key,
              libraryKey: libraryKey,
              url: supabaseUrl,
              anonKey: anonKey,
            );
    },
    restore: (dbPath, bytes) => LibraryCore.restoreVaultSnapshot(dbPath: dbPath, bytes: bytes),
    snapshot: (core) => core.vaultSnapshot(),
    changes: (core) => core.vaultChanges(),
    // Library has no server-side escape for a mistaken reset: even an
    // unreadable device copy is preserved for recovery, never forgotten.
    preserveDeviceCopy: true,
  );
}
