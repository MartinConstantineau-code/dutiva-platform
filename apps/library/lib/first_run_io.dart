import 'dart:io';

import 'package:dutiva_bridge/library.dart';
import 'package:dutiva_files/dutiva_files.dart';
import 'package:flutter/foundation.dart';
import 'package:dutiva_vault/dutiva_vault.dart';
import 'package:path_provider/path_provider.dart';

import 'device_keys.dart';
import 'first_run.dart';

Future<bool> firstRunRestoreOffered() async {
  final path = await deviceVaultPath('library.db');
  return FileSystemEntity.typeSync(path, followLinks: false) == FileSystemEntityType.notFound;
}

LibraryFirstRunRestore firstRunRestore(Future<void> Function() initRust) =>
    _IoFirstRunRestore(initRust);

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

class _IoFirstRunRestore implements LibraryFirstRunRestore {
  _IoFirstRunRestore._(
    this._initRust,
    this._readerFactory,
    this._keyDecoder,
    this._supportDirectory,
    this._writeKey,
    this._writeVault,
  );

  factory _IoFirstRunRestore(Future<void> Function() initRust) =>
      _IoFirstRunRestore._(initRust, null, null, null, null, null);

  final Future<void> Function() _initRust;
  final BackupRestoreReaderFactory? _readerFactory;
  final Future<Uint8List> Function(String recoveryCode)? _keyDecoder;
  final Future<Directory> Function()? _supportDirectory;
  final Future<void> Function(Uint8List key)? _writeKey;
  final Future<void> Function(Uint8List vault)? _writeVault;

  Future<BackupRestoreReader> _reader(String recoveryCode, BackupAccess access) async {
    if (_readerFactory case final factory?) return factory(recoveryCode, access);
    await _initRust();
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

  @override
  Future<List<BackupInfo>> backups(String recoveryCode, BackupAccess access) async {
    final reader = await _reader(recoveryCode, access);
    return reader.list();
  }

  Future<File> _sealedFile(String name) async {
    final support = await (_supportDirectory?.call() ?? getApplicationSupportDirectory());
    final dir = Directory('${support.path}/library');
    await createOwnerOnlyDirectory(dir.path);
    return File('${dir.path}/$name');
  }

  Future<bool> _fileValid(
    BackupRestoreReader reader,
    String backupId,
    BackupFile file,
    File target,
  ) async {
    if (!await target.exists() || await target.length() != file.len) return false;
    final raf = await target.open();
    try {
      for (var index = 0; index < file.parts.length; index++) {
        final part = file.parts[index];
        final bytes = await raf.read(part.len);
        if (bytes.length != part.len) return false;
        await reader.validateFilePart(backupId, file.name, index, bytes);
      }
      return true;
    } on Object {
      return false;
    } finally {
      await raf.close();
    }
  }

  @override
  Future<void> restore(
    String recoveryCode,
    BackupAccess access,
    String backupId,
    RestoreProgress progress,
  ) async {
    final key =
        await (_keyDecoder?.call(recoveryCode) ??
            LibraryCore.shelfRecoveryKeyBytes(code: recoveryCode));
    final reader = await _reader(recoveryCode, access);
    final manifest = await reader.manifest(backupId);
    final total = 1 + manifest.files.fold<int>(0, (sum, file) => sum + file.parts.length);
    var done = 0;
    progress(done, total);

    // The vault is deliberately published last: an interrupted restore leaves
    // no database and the next first run can resume whole ciphertext files
    // already written. Its validated bytes are only restore input in memory.
    final vault = await reader.restoreVault(backupId);
    done++;
    progress(done, total);

    for (final file in manifest.files) {
      final target = await _sealedFile(file.name);
      if (await _fileValid(reader, backupId, file, target)) {
        done += file.parts.length;
        progress(done, total);
        continue;
      }
      if (await target.exists()) await target.delete();
      Stream<Uint8List> download() async* {
        for (var index = 0; index < file.parts.length; index++) {
          final part = await reader.restoreFilePart(backupId, file.name, index);
          yield part;
          done++;
          progress(done, total);
        }
      }

      await writeOwnerOnlyStream(target.path, download());
      if (!await _fileValid(reader, backupId, file, target)) {
        throw StateError('restore_write_unreadable');
      }
    }

    // Keep the library key before publishing its vault. If interrupted after
    // this, the absent vault still brings back first-run restore; if after
    // publication, normal boot opens the restored library with the same key.
    final writeKey =
        _writeKey ?? (key) => writeNativeVaultKey(keyName: libraryItemsKeyName, key: key);
    await writeKey(key);
    final writeVault =
        _writeVault ??
        (vault) async {
          final dbPath = await deviceVaultPath('library.db');
          await LibraryCore.restoreVaultSnapshot(dbPath: dbPath, bytes: vault);
        };
    await writeVault(vault);
    progress(total, total);
  }
}

@visibleForTesting
LibraryFirstRunRestore ioFirstRunRestoreForTest({
  required BackupRestoreReaderFactory readerFactory,
  required Future<Uint8List> Function(String recoveryCode) keyDecoder,
  required Future<Directory> Function() supportDirectory,
  required Future<void> Function(Uint8List key) writeKey,
  required Future<void> Function(Uint8List vault) writeVault,
}) => _IoFirstRunRestore._(
  () async {},
  readerFactory,
  keyDecoder,
  supportDirectory,
  writeKey,
  writeVault,
);
