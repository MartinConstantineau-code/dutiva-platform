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

  Future<File> _file(String id) async {
    final dir = _dir ??= Directory('${(await getApplicationSupportDirectory()).path}/library');
    await dir.create(recursive: true);
    return File('${dir.path}/$id.shelf');
  }

  @override
  Future<FileSink> create(String id) async => _IoSink((await _file(id)).openWrite());

  @override
  Future<Uint8List> read(String id, int offset, int length) async {
    final raf = await (await _file(id)).open();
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
  Future<void> delete(String id) async {
    final f = await _file(id);
    if (await f.exists()) await f.delete();
  }

  @override
  Future<List<String>> ids() async {
    final dir = (await _file('x')).parent;
    return [
      await for (final e in dir.list())
        if (e is File && e.path.endsWith('.shelf'))
          e.uri.pathSegments.last.replaceAll('.shelf', ''),
    ];
  }
}

class _IoSink implements FileSink {
  _IoSink(this._sink);
  final IOSink _sink;

  @override
  Future<void> add(Uint8List sealed) async => _sink.add(sealed);

  @override
  Future<void> close() async {
    await _sink.flush();
    await _sink.close();
  }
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
