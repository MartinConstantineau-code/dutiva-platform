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

  Future<Directory> _folder() async {
    final dir = _dir ??= Directory('${(await getApplicationSupportDirectory()).path}/library');
    await dir.create(recursive: true);
    return dir;
  }

  Future<File> _file(String name) async => File('${(await _folder()).path}/$name');

  @override
  Future<void> put(String name, Uint8List bytes) async {
    // Written beside, then renamed: a file is whole or not there.
    final f = await _file(name);
    final part = File('${f.path}.part');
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

class _IoPlainOut implements PlainOut {
  @override
  Future<PlainSource> source(Stream<Uint8List> chunks, String mime, String name) async {
    final dir = Directory('${(await getTemporaryDirectory()).path}/library-open');
    await dir.create(recursive: true);
    final file = File('${dir.path}/${DateTime.now().microsecondsSinceEpoch}-${_safe(name)}');
    final sink = file.openWrite();
    try {
      await sink.addStream(chunks);
    } finally {
      await sink.close();
    }
    return PlainSource(file.uri, () async {
      if (await file.exists()) await file.delete();
    });
  }

  @override
  Future<bool> saveCopy(Stream<Uint8List> chunks, String mime, String name) async {
    final where = await getSaveLocation(suggestedName: name);
    if (where == null) return false;
    final sink = File(where.path).openWrite();
    try {
      await sink.addStream(chunks);
    } finally {
      await sink.close();
    }
    return true;
  }
}

String _safe(String name) => name.replaceAll(RegExp(r'[^\w.\- ]'), '_');
