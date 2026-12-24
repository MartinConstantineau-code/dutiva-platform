// Fail-closed native-vault quarantine. The unreadable bytes are moved aside,
// never overwritten or silently deleted; any partial move remains on disk for
// the next explicit retry or for support-guided recovery.

import 'dart:io';

import 'package:dutiva_files/dutiva_files.dart';
import 'package:path_provider/path_provider.dart';

/// The application-support path for one product vault file. [fileName] is a
/// file name, never a caller-controlled path fragment.
Future<String> deviceVaultPath(String fileName) async {
  final windowsDeviceName = {
    'con',
    'prn',
    'aux',
    'nul',
    for (var i = 1; i <= 9; i++) ...{'com$i', 'lpt$i'},
  }.contains(fileName.split('.').first.toLowerCase());
  if (!RegExp(r'^[A-Za-z0-9][A-Za-z0-9_-]*(?:\.[A-Za-z0-9][A-Za-z0-9_-]*)*$').hasMatch(fileName) ||
      windowsDeviceName) {
    throw ArgumentError.value(fileName, 'fileName', 'vault_file_name');
  }
  final dir = await getApplicationSupportDirectory();
  return '${dir.path}/$fileName';
}

FileSystemEntity _entity(String path) =>
    switch (FileSystemEntity.typeSync(path, followLinks: false)) {
      FileSystemEntityType.file => File(path),
      FileSystemEntityType.directory => Directory(path),
      FileSystemEntityType.link => Link(path),
      _ => File(path),
    };

bool _exists(String path) =>
    FileSystemEntity.typeSync(path, followLinks: false) != FileSystemEntityType.notFound;

String _fileName(String path) {
  final slash = path.lastIndexOf('/');
  final backslash = path.lastIndexOf(r'\');
  final at = slash > backslash ? slash : backslash;
  return path.substring(at + 1);
}

/// Moves aside `path` and SQLite's `-wal`, `-shm` and `-journal` sidecars.
///
/// The quarantine directory is created exclusively and owner-only before any
/// byte moves. That atomic creation is the no-replace boundary: two attempts
/// can never publish over one another. Missing parts are ignored. A rename
/// failure is rethrown before the caller reboots: a new empty copy is opened
/// only after the unreadable copy is out of the original path.
Future<void> quarantineNativeVault(String path) async {
  final stamp = DateTime.now().microsecondsSinceEpoch;
  var index = 0;
  late final String targetDir;
  while (true) {
    targetDir = '$path.quarantined-$stamp${index == 0 ? '' : '-$index'}';
    if (await createOwnerOnlyDirectoryExclusive(targetDir)) break;
    index += 1;
  }
  for (final part in [path, '$path-wal', '$path-shm', '$path-journal']) {
    if (!_exists(part)) continue;
    await _entity(part).rename('$targetDir/${_fileName(part)}');
  }
}
