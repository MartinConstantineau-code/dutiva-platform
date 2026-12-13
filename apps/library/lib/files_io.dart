// On a device: each item's sealed file in the app's own support folder,
// and decrypted copies in its cache, removed on close.

import 'dart:io';
import 'dart:typed_data';

import 'package:file_selector/file_selector.dart';
import 'package:path_provider/path_provider.dart';

import 'files.dart';

ShelfFiles shelfFiles() => _IoFiles();

PlainOut plainOut() => _IoPlainOut();

/// The app's own folder is kept.
Future<bool?> storageKept() async => null;

class _IoFiles implements ShelfFiles {
  Directory? _dir;
  bool _partsSwept = false;

  Future<Directory> _folder() async {
    final dir = _dir ??= Directory('${(await getApplicationSupportDirectory()).path}/library');
    await dir.create(recursive: true);
    if (!_partsSwept) {
      _partsSwept = true;
      final before = DateTime.now();
      // A write interrupted before its rename is incomplete by design;
      // keeping it forever would only spend the device's space. Only files
      // already there when this process began its sweep go: a concurrent
      // write in this process is newer and must not be swept under itself.
      await for (final e in dir.list()) {
        if (e is File && e.path.endsWith('.part') && (await e.lastModified()).isBefore(before)) {
          try {
            await e.delete();
          } on Object {
            // Already gone, or the platform is still writing it.
          }
        }
      }
    }
    return dir;
  }

  Future<File> _file(String name) async => File('${(await _folder()).path}/$name');

  @override
  Future<void> put(String name, Uint8List bytes) async {
    // Written beside, then renamed: a file is whole or not there. The
    // temporary name is unique because two imports can deduplicate to the
    // same new chunk at once.
    final f = await _file(name);
    final part = File('${f.path}.${DateTime.now().microsecondsSinceEpoch}-${_partSeq++}.part');
    await part.writeAsBytes(bytes, flush: true);
    await part.rename(f.path);
  }

  @override
  Future<Uint8List> read(String name, int offset, int length) async {
    if (length == 0) return (await _file(name)).readAsBytes();
    final raf = await (await _file(name)).open();
    try {
      await raf.setPosition(offset);
      final bytes = await raf.read(length);
      if (bytes.length != length) throw StateError('short file');
      return bytes;
    } finally {
      await raf.close();
    }
  }

  @override
  Future<void> delete(String name) async {
    final f = await _file(name);
    if (await f.exists()) await f.delete();
  }

  @override
  Future<List<String>> names() async => [
    await for (final e in (await _folder()).list())
      if (e is File && !e.path.endsWith('.part')) e.uri.pathSegments.last,
  ];
}

int _partSeq = 0;
bool _openSwept = false;

class _IoPlainOut implements PlainOut {
  @override
  Future<PlainSource> source(Stream<Uint8List> chunks, String mime, String name) async {
    final dir = Directory('${(await getTemporaryDirectory()).path}/library-open');
    await dir.create(recursive: true);
    if (Platform.isLinux) {
      // On desktop Linux the temporary folder is the shared `/tmp`. The
      // plaintext copies here are only for a viewer's lifetime, and no
      // other account on the machine may even list their names. Refuse the
      // copy rather than falling back to a shared folder's permissions.
      final chmod = await Process.run('chmod', ['700', dir.path]);
      if (chmod.exitCode != 0) throw StateError('private_cache_unavailable');
    }
    if (!_openSwept) {
      _openSwept = true;
      final before = DateTime.now();
      // A viewer's plaintext cache is removed when it closes; a copy left
      // because the app died there is not part of the library and must not
      // wait for the OS to notice it. As with sealed writes, only files
      // already there when the sweep began are stale.
      await for (final e in dir.list()) {
        if (e is File && (await e.lastModified()).isBefore(before)) {
          try {
            await e.delete();
          } on Object {
            // Already gone, or still open where the platform allows that.
          }
        }
      }
    }
    final file = File('${dir.path}/${DateTime.now().microsecondsSinceEpoch}-${_safe(name)}');
    final sink = file.openWrite();
    try {
      await sink.addStream(chunks);
    } on Object {
      await sink.close();
      if (await file.exists()) await file.delete();
      rethrow;
    }
    await sink.close();
    return PlainSource(file.uri, () async {
      if (await file.exists()) await file.delete();
    });
  }

  @override
  Future<bool> saveCopy(Stream<Uint8List> chunks, String mime, String name) async {
    final where = await getSaveLocation(suggestedName: name);
    if (where == null) return false;
    final out = File(where.path);
    final sink = out.openWrite();
    try {
      await sink.addStream(chunks);
    } on Object {
      await sink.close();
      if (await out.exists()) await out.delete();
      rethrow;
    }
    await sink.close();
    return true;
  }
}

String _safe(String name) => name.replaceAll(RegExp(r'[^\w.\- ]'), '_');
