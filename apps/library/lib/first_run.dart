// First-run backup restore. Native only for now: a replacement device can
// restore before its vault is first opened, so no open database is ever
// overwritten. The browser keeps its vault through the shared web keeper and
// is a separate implementation task.

import 'package:dutiva_bridge/library.dart';

import 'first_run_stub.dart' if (dart.library.io) 'first_run_io.dart' as platform;

/// The object-storage location and credentials needed to reach a backup.
/// They are used in an in-memory reader only; restore never writes them into
/// the restored vault because `DLB1` deliberately scrubs operational secrets.
class BackupAccess {
  const BackupAccess({
    required this.url,
    required this.bucket,
    required this.prefix,
    required this.region,
    required this.keyId,
    required this.secret,
  });

  final String url;
  final String bucket;
  final String prefix;
  final String region;
  final String keyId;
  final String secret;
}

/// Reports completed and total validated restore units (the vault plus every
/// external ciphertext file part).
typedef RestoreProgress = void Function(int done, int total);

/// The platform's first-run restore implementation.
abstract interface class LibraryFirstRunRestore {
  /// Lists complete backups reachable with these credentials.
  Future<List<BackupInfo>> backups(String recoveryCode, BackupAccess access);

  /// Downloads, writes and validates one backup, then publishes the vault
  /// last. An interrupted run leaves no vault and can resume valid ciphertext
  /// files already written.
  Future<void> restore(
    String recoveryCode,
    BackupAccess access,
    String backupId,
    RestoreProgress progress,
  );
}

/// Whether this platform can offer first-run restore and the vault is absent.
Future<bool> firstRunRestoreOffered() => platform.firstRunRestoreOffered();

/// This platform's restore implementation, when offered.
LibraryFirstRunRestore firstRunRestore(Future<void> Function() initRust) =>
    platform.firstRunRestore(initRust);
