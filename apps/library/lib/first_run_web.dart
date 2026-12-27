import 'dart:typed_data';

import 'package:dutiva_bridge/library.dart';
import 'package:dutiva_web/web_vault.dart';

import 'files.dart';
import 'first_run.dart';

Future<bool> firstRunRestoreOffered() async {
  if (!webVaultCrossOriginIsolated()) return false;
  if (consumeWebVaultResetHint('library')) return false;
  return !(await webVaultExists('library'));
}

LibraryFirstRunRestore firstRunRestore(Future<void> Function() initRust) =>
    _WebFirstRunRestore(initRust);

class _WebRestoreFile implements BackupRestoreFile {
  _WebRestoreFile(this.files, this.name);

  final ShelfFiles files;
  final String name;

  @override
  Future<int> length() => files.length(name);

  @override
  Future<Uint8List> read(int offset, int length) => files.read(name, offset, length);

  @override
  Future<void> delete() => files.delete(name);

  @override
  Future<void> write(Stream<Uint8List> chunks) => files.putStream(name, chunks);
}

class _WebFirstRunRestore implements LibraryFirstRunRestore {
  _WebFirstRunRestore(this._initRust);

  final Future<void> Function() _initRust;

  Future<BackupRestoreReader> _reader(String recoveryCode, BackupAccess access) async {
    await _initRust();
    return coreBackupRestoreReader(recoveryCode, access);
  }

  @override
  Future<List<BackupInfo>> backups(String recoveryCode, BackupAccess access) async {
    final reader = await _reader(recoveryCode, access);
    return reader.list();
  }

  @override
  Future<void> restore(
    String recoveryCode,
    BackupAccess access,
    String backupId,
    RestoreProgress progress,
  ) async {
    final key = await LibraryCore.shelfRecoveryKeyBytes(code: recoveryCode);
    final reader = await _reader(recoveryCode, access);
    final manifest = await reader.manifest(backupId);
    final total = 1 + manifest.files.fold<int>(0, (sum, file) => sum + file.parts.length);
    var done = 0;
    progress(done, total);

    // As on native, the vault is published last. OPFS writable streams keep
    // each external sealed file whole-or-previous on close; the shared web
    // vault write below is likewise atomic at the file level.
    final vault = await reader.restoreVault(backupId);
    done++;
    progress(done, total);

    final files = shelfFiles();
    done = await restoreBackupFiles(
      reader: reader,
      backupId: backupId,
      manifest: manifest,
      targetFor: (name) async => _WebRestoreFile(files, name),
      progress: progress,
      done: done,
      total: total,
    );

    // Key replacement and first vault publication must be inside the vault's
    // window lock: a concurrent fresh boot reads its library key only after
    // claiming that lock, so neither window can strand the other with a key
    // for a different vault.
    await writeFreshWebVault(
      'library',
      vault,
      beforeSave: () => replaceWebVaultKey('library-items', key),
    );
    progress(total, total);
  }
}
