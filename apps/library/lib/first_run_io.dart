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

class _IoRestoreFile implements BackupRestoreFile {
  _IoRestoreFile(this.file);

  final File file;

  @override
  Future<int> length() => file.length();

  @override
  Future<Uint8List> read(int offset, int length) async {
    final raf = await file.open();
    try {
      await raf.setPosition(offset);
      return await raf.read(length);
    } finally {
      await raf.close();
    }
  }

  @override
  Future<void> delete() async {
    if (await file.exists()) await file.delete();
  }

  @override
  Future<void> write(Stream<Uint8List> chunks) => writeOwnerOnlyStream(file.path, chunks);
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
    return coreBackupRestoreReader(recoveryCode, access);
  }

  @override
  Future<List<BackupInfo>> backups(String recoveryCode, BackupAccess access) async {
    final reader = await _reader(recoveryCode, access);
    return reader.list();
  }

  Future<BackupRestoreFile> _sealedFile(String name) async {
    final support = await (_supportDirectory?.call() ?? getApplicationSupportDirectory());
    final dir = Directory('${support.path}/library');
    await createOwnerOnlyDirectory(dir.path);
    return _IoRestoreFile(File('${dir.path}/$name'));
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

    done = await restoreBackupFiles(
      reader: reader,
      backupId: backupId,
      manifest: manifest,
      targetFor: _sealedFile,
      progress: progress,
      done: done,
      total: total,
    );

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
