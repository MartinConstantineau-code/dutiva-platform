// In a browser: each item's sealed file in the site's private file system
// (OPFS, `library/<id>.shelf`), and decrypted copies as Blobs behind a
// `blob:` address, revoked on close. Nothing leaves the page.

import 'dart:async';
import 'dart:js_interop';
import 'dart:typed_data';

import 'package:web/web.dart' as web;

import 'files.dart';

ShelfFiles shelfFiles() => _WebFiles();

PlainOut plainOut() => _WebPlainOut();

/// Asks for persistence (granted to an installed app, or one the
/// person uses often), and says whether the browser has it.
Future<bool?> storageKept() async {
  final storage = web.window.navigator.storage;
  try {
    if ((await storage.persisted().toDart).toDart) return true;
    return (await storage.persist().toDart).toDart;
  } on Object {
    return false;
  }
}

class _WebFiles implements ShelfFiles {
  Future<web.FileSystemDirectoryHandle>? _dir;

  Future<web.FileSystemDirectoryHandle> _folder() => _dir ??= () async {
    final root = await web.window.navigator.storage.getDirectory().toDart;
    return root
        .getDirectoryHandle('library', web.FileSystemGetDirectoryOptions(create: true))
        .toDart;
  }();

  String _name(String id) => '$id.shelf';

  @override
  Future<FileSink> create(String id) async {
    final dir = await _folder();
    final handle = await dir
        .getFileHandle(_name(id), web.FileSystemGetFileOptions(create: true))
        .toDart;
    return _WebSink(await handle.createWritable().toDart);
  }

  @override
  Future<Uint8List> read(String id, int offset, int length) async {
    final dir = await _folder();
    final handle = await dir.getFileHandle(_name(id)).toDart;
    final file = await handle.getFile().toDart;
    if (offset + length > file.size) throw StateError('short file');
    final buffer = await file.slice(offset, offset + length).arrayBuffer().toDart;
    return buffer.toDart.asUint8List();
  }

  @override
  Future<void> delete(String id) async {
    try {
      final dir = await _folder();
      await dir.removeEntry(_name(id)).toDart;
    } on Object {
      // Already gone.
    }
  }

  @override
  Future<List<String>> ids() async {
    final dir = await _folder();
    final names = <String>[];
    final keys = _Names(dir).keys();
    while (true) {
      final next = await keys.next().toDart;
      if (next.done) break;
      final name = (next.value! as JSString).toDart;
      if (name.endsWith('.shelf')) names.add(name.substring(0, name.length - 6));
    }
    return names;
  }
}

class _WebSink implements FileSink {
  _WebSink(this._w);
  final web.FileSystemWritableFileStream _w;

  @override
  Future<void> add(Uint8List sealed) async {
    await _w.write(sealed.toJS).toDart;
  }

  @override
  Future<void> close() async {
    await _w.close().toDart;
  }
}

/// A Blob from decrypted chunks, each its own part so the bytes move out
/// of the app's memory as they come.
Future<web.Blob> _blob(Stream<Uint8List> chunks, String mime) async {
  final parts = <web.Blob>[];
  await for (final c in chunks) {
    parts.add(web.Blob([c.toJS].toJS));
  }
  return web.Blob(parts.toJS, web.BlobPropertyBag(type: mime));
}

class _WebPlainOut implements PlainOut {
  @override
  Future<PlainSource> source(Stream<Uint8List> chunks, String mime, String name) async {
    final url = web.URL.createObjectURL(await _blob(chunks, mime));
    return PlainSource(Uri.parse(url), () async => web.URL.revokeObjectURL(url));
  }

  @override
  Future<bool> saveCopy(Stream<Uint8List> chunks, String mime, String name) async {
    final url = web.URL.createObjectURL(await _blob(chunks, mime));
    (web.HTMLAnchorElement()
          ..href = url
          ..download = name)
        .click();
    // The download has its own copy once it starts.
    Timer(const Duration(minutes: 1), () => web.URL.revokeObjectURL(url));
    return true;
  }
}

/// The directory's names, an async iterator `package:web` doesn't declare.
extension type _Names(web.FileSystemDirectoryHandle _) implements JSObject {
  external _Iterator keys();
}

extension type _Iterator(JSObject _) implements JSObject {
  external JSPromise<_Step> next();
}

extension type _Step(JSObject _) implements JSObject {
  external bool get done;
  external JSAny? get value;
}
