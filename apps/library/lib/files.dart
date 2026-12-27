// Where an item's sealed bytes are kept, and how a decrypted copy reaches
// a player or the person (ADR-0028, decisions 2 and 13).
//
// - The core seals and opens; the app only keeps the files it is handed,
//   by the names the core gives: a `shelf@2` chunk the library stores once
//   (`<id>.chunk`), or an older item's one file (`<item>.shelf`). On a
//   device they are owner-only files in the app's own folder on desktop
//   filesystems; in a browser, files in the site's private file system
//   (OPFS). None holds a key or a readable byte.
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

/// The sealed files, by name.
abstract interface class ShelfFiles {
  /// Keeps [bytes] as the file [name], replacing one there.
  Future<void> put(String name, Uint8List bytes);

  /// Streams [chunks] as the file [name], replacing one there only when the
  /// stream completes. Large restored files never have to be whole in memory.
  Future<void> putStream(String name, Stream<Uint8List> chunks);

  /// The file [name]'s exact length in bytes.
  Future<int> length(String name);

  /// [length] bytes of the file [name] from [offset]; the whole file when
  /// [length] is 0 (a `shelf@2` chunk, whose size recompaction may change).
  Future<Uint8List> read(String name, int offset, int length);

  /// Removes the file [name]; nothing if it is gone.
  Future<void> delete(String name);

  /// Every file kept.
  Future<List<String>> names();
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

/// Sealed file deletion was attempted and retried, but at least one file
/// still could not be removed. Library's orphan-file maintenance retries it.
class ShelfFileDeleteFailure implements Exception {
  const ShelfFileDeleteFailure();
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
  final files = <String, Uint8List>{};

  /// The test's one transient storage failure.
  bool failNextDelete = false;

  /// Files the test keeps failing to delete.
  final blockedDeletes = <String>{};

  @override
  Future<void> put(String name, Uint8List bytes) async => files[name] = bytes;

  @override
  Future<void> putStream(String name, Stream<Uint8List> chunks) async {
    final out = BytesBuilder(copy: false);
    await for (final chunk in chunks) {
      out.add(chunk);
    }
    files[name] = out.takeBytes();
  }

  @override
  Future<int> length(String name) async {
    final f = files[name];
    if (f == null) throw StateError('no file');
    return f.length;
  }

  @override
  Future<Uint8List> read(String name, int offset, int length) async {
    final f = files[name];
    if (f == null) throw StateError('no file');
    if (length == 0) return f;
    if (offset + length > f.length) throw StateError('short file');
    return Uint8List.sublistView(f, offset, offset + length);
  }

  @override
  Future<void> delete(String name) async {
    if (failNextDelete) {
      failNextDelete = false;
      throw StateError('delete failed');
    }
    if (blockedDeletes.contains(name)) throw StateError('delete blocked');
    files.remove(name);
  }

  @override
  Future<List<String>> names() async => files.keys.toList();
}
