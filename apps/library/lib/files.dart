// Where an item's sealed bytes are kept, and how a decrypted copy reaches
// a player or the person (ADR-0028, decisions 2 and 13).
//
// - The core seals and opens; the app only keeps what it is handed: one
//   file per item, its `shelf@1` chunks one after another. On a device it
//   is a file in the app's own folder; in a browser, a file in the site's
//   private file system (OPFS). Neither holds a key or a readable byte.
// - A video, a song or a PDF is opened from a decrypted copy the player
//   can read: in a browser a Blob the page holds (the browser keeps large
//   ones on disk) behind a `blob:` address, revoked on close; on a device
//   a file in the app's cache, removed on close. No server runs anywhere
//   (ADR-0018, amendment 1).
// - "Save a copy" decrypts to where the person chooses: the browser's
//   download, or a save dialog on a device.

import 'dart:async';
import 'dart:typed_data';

import 'files_stub.dart'
    if (dart.library.io) 'files_io.dart'
    if (dart.library.js_interop) 'files_web.dart'
    as platform;

/// The sealed files, one per item.
abstract interface class ShelfFiles {
  /// A new, empty file for item [id].
  Future<FileSink> create(String id);

  /// [length] bytes of item [id]'s file from [offset].
  Future<Uint8List> read(String id, int offset, int length);

  /// Removes item [id]'s file; nothing if it is gone.
  Future<void> delete(String id);

  /// The ids of every item file kept.
  Future<List<String>> ids();
}

/// A file being written, sealed chunk after sealed chunk.
abstract interface class FileSink {
  Future<void> add(Uint8List sealed);
  Future<void> close();
}

/// A decrypted copy a player or viewer opens, and how to drop it.
class PlainSource {
  const PlainSource(this.uri, this._dispose);
  final Uri uri;
  final Future<void> Function() _dispose;

  Future<void> dispose() => _dispose();
}

/// Decrypted copies out of the app.
abstract interface class PlainOut {
  /// A copy a player can open, made from [chunks] in order.
  Future<PlainSource> source(Stream<Uint8List> chunks, String mime, String name);

  /// Saves a copy where the person chooses; false when they cancel.
  Future<bool> saveCopy(Stream<Uint8List> chunks, String mime, String name);
}

/// This platform's sealed files.
ShelfFiles shelfFiles() => platform.shelfFiles();

/// This platform's way out for decrypted copies.
PlainOut plainOut() => platform.plainOut();

/// Whether the browser has promised to keep this site's storage (`null`
/// on a device, where the app's own folder is kept). A browser that
/// hasn't may clear it when the device runs short of space.
Future<bool?> storageKept() => platform.storageKept();

/// Files in memory: the tests', where no platform storage runs.
class MemoryFiles implements ShelfFiles {
  final files = <String, BytesBuilder>{};

  @override
  Future<FileSink> create(String id) async => _MemorySink(files[id] = BytesBuilder());

  @override
  Future<Uint8List> read(String id, int offset, int length) async {
    final f = files[id];
    if (f == null) throw StateError('no file');
    final all = f.toBytes();
    if (offset + length > all.length) throw StateError('short file');
    return Uint8List.sublistView(all, offset, offset + length);
  }

  @override
  Future<void> delete(String id) async => files.remove(id);

  @override
  Future<List<String>> ids() async => files.keys.toList();
}

class _MemorySink implements FileSink {
  _MemorySink(this._b);
  final BytesBuilder _b;

  @override
  Future<void> add(Uint8List sealed) async => _b.add(sealed);

  @override
  Future<void> close() async {}
}
