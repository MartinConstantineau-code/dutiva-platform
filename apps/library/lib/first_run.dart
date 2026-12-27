// First-run backup restore. A replacement device or browser can restore
// before its vault is first opened, so no open database is ever overwritten.

import 'dart:typed_data';

import 'package:dutiva_bridge/library.dart';

import 'first_run_stub.dart'
    if (dart.library.io) 'first_run_io.dart'
    if (dart.library.js_interop) 'first_run_web.dart'
    as platform;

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

/// The small part of the in-memory core restore orchestration uses. Tests
/// drive it with a fake; production uses `LibraryCore` itself.
abstract interface class BackupRestoreReader {
  Future<List<BackupInfo>> list();
  Future<BackupManifest> manifest(String backupId);
  Future<Uint8List> restoreVault(String backupId);
  Future<Uint8List> restoreFilePart(String backupId, String name, int index);
  Future<void> validateFilePart(String backupId, String name, int index, Uint8List bytes);
}

typedef BackupRestoreReaderFactory = Future<BackupRestoreReader> Function(
  String recoveryCode,
  BackupAccess access,
);

class _CoreBackupRestoreReader implements BackupRestoreReader {
  _CoreBackupRestoreReader(this.core);
  final LibraryCore core;

  @override
  Future<List<BackupInfo>> list() => core.shelfBackupList();

  @override
  Future<BackupManifest> manifest(String backupId) => core.shelfBackupManifest(id: backupId);

  @override
  Future<Uint8List> restoreVault(String backupId) => core.shelfBackupRestoreVault(id: backupId);

  @override
  Future<Uint8List> restoreFilePart(String backupId, String name, int index) =>
      core.shelfBackupRestoreFilePart(id: backupId, name: name, index: index);

  @override
  Future<void> validateFilePart(String backupId, String name, int index, Uint8List bytes) =>
      core.shelfBackupValidateFilePart(id: backupId, name: name, index: index, bytes: bytes);
}

/// Opens the in-memory backup reader for these credentials. The caller owns
/// Rust bridge initialization; the reader itself never becomes the app's vault.
Future<BackupRestoreReader> coreBackupRestoreReader(
  String recoveryCode,
  BackupAccess access,
) async {
  final key = await LibraryCore.shelfRecoveryKeyBytes(code: recoveryCode);
  final reader = await LibraryCore.openBackupReader(libraryKey: key);
  await reader.shelfOwnSet(
    url: access.url,
    bucket: access.bucket,
    prefix: access.prefix,
    region: access.region,
    keyId: access.keyId,
    secret: access.secret,
    byDefault: false,
  );
  return _CoreBackupRestoreReader(reader);
}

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

/// One external sealed-file target, hiding only native-path/OPFS mechanics.
abstract interface class BackupRestoreFile {
  Future<int> length();
  Future<Uint8List> read(int offset, int length);
  Future<void> delete();
  Future<void> write(Stream<Uint8List> chunks);
}

typedef BackupRestoreFileFactory = Future<BackupRestoreFile> Function(String name);

/// Whether every part already at the target opens exactly as the manifest
/// requires. Any read/validation failure means the file is not trusted and
/// must be replaced, never patched blindly.
Future<bool> backupRestoreFileValid(
  BackupRestoreReader reader,
  String backupId,
  BackupFile file,
  BackupRestoreFile target,
) async {
  try {
    if (await target.length() != file.len) return false;
    var offset = 0;
    for (var index = 0; index < file.parts.length; index++) {
      final part = file.parts[index];
      final bytes = await target.read(offset, part.len);
      if (bytes.length != part.len) return false;
      await reader.validateFilePart(backupId, file.name, index, bytes);
      offset += part.len;
    }
    return true;
  } on Object {
    return false;
  }
}

/// Writes every external sealed file before the vault is published. Valid
/// ciphertext already at the target is reused; partial or corrupt ciphertext
/// is replaced atomically by the platform target and reread for validation.
/// Returns the completed progress count after these files.
Future<int> restoreBackupFiles({
  required BackupRestoreReader reader,
  required String backupId,
  required BackupManifest manifest,
  required BackupRestoreFileFactory targetFor,
  required RestoreProgress progress,
  required int done,
  required int total,
}) async {
  for (final file in manifest.files) {
    final target = await targetFor(file.name);
    if (await backupRestoreFileValid(reader, backupId, file, target)) {
      done += file.parts.length;
      progress(done, total);
      continue;
    }
    await target.delete();
    Stream<Uint8List> download() async* {
      for (var index = 0; index < file.parts.length; index++) {
        final part = await reader.restoreFilePart(backupId, file.name, index);
        yield part;
        done++;
        progress(done, total);
      }
    }

    await target.write(download());
    if (!await backupRestoreFileValid(reader, backupId, file, target)) {
      throw StateError('restore_write_unreadable');
    }
  }
  return done;
}

/// Whether this platform can offer first-run restore and the vault is absent.
Future<bool> firstRunRestoreOffered() => platform.firstRunRestoreOffered();

/// This platform's restore implementation, when offered.
LibraryFirstRunRestore firstRunRestore(Future<void> Function() initRust) =>
    platform.firstRunRestore(initRust);
