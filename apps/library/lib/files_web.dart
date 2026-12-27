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

  @override
  Future<void> put(String name, Uint8List bytes) async {
    final dir = await _folder();
    final handle = await dir.getFileHandle(name, web.FileSystemGetFileOptions(create: true)).toDart;
    // A writable stream writes to a copy kept apart until it is closed: a
    // file is whole or as it was.
    final w = await handle.createWritable().toDart;
    await w.write(bytes.toJS).toDart;
    await w.close().toDart;
  }

  @override
  Future<void> putStream(String name, Stream<Uint8List> chunks) async {
    final dir = await _folder();
    final handle = await dir.getFileHandle(name, web.FileSystemGetFileOptions(create: true)).toDart;
    final w = await handle.createWritable().toDart;
    try {
      await for (final chunk in chunks) {
        await w.write(chunk.toJS).toDart;
      }
    } on Object {
      await w.abort().toDart;
      rethrow;
    }
    await w.close().toDart;
  }

  @override
  Future<int> length(String name) async {
    final dir = await _folder();
    final handle = await dir.getFileHandle(name).toDart;
    return (await handle.getFile().toDart).size;
  }

  @override
  Future<Uint8List> read(String name, int offset, int length) async {
    final dir = await _folder();
    final handle = await dir.getFileHandle(name).toDart;
    final file = await handle.getFile().toDart;
    if (length == 0) return (await file.arrayBuffer().toDart).toDart.asUint8List();
    if (offset + length > file.size) throw StateError('short file');
    final buffer = await file.slice(offset, offset + length).arrayBuffer().toDart;
    return buffer.toDart.asUint8List();
  }

  @override
  Future<void> delete(String name) async {
    final dir = await _folder();
    try {
      await dir.removeEntry(name).toDart;
    } on Object catch (e) {
      if (e.isA<web.DOMException>() && (e as web.DOMException).name == 'NotFoundError') return;
      rethrow;
    }
  }

  @override
  Future<List<String>> names() async {
    final dir = await _folder();
    final names = <String>[];
    final keys = _Names(dir).keys();
    while (true) {
      final next = await keys.next().toDart;
      if (next.done) break;
      names.add((next.value! as JSString).toDart);
    }
    return names;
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
