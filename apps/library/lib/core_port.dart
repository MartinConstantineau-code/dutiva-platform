// What the Library app needs from the core. The real one is the Rust core
// over flutter_rust_bridge (`BridgeCore`); tests use an in-memory fake, so
// every screen is checked in both languages and themes without the native
// library. Every rule is the core's (`shelf.rs`, `shelf_crypt.rs`;
// ADR-0028): the kinds, the limits, the keys, Recently deleted, search.
// The app only asks, and keeps the sealed bytes the core hands it.

import 'dart:typed_data';

import 'package:dutiva_bridge/dutiva_bridge.dart';

export 'package:dutiva_bridge/dutiva_bridge.dart'
    show
        DutivaCore,
        Failure,
        FailureKind,
        RustLib,
        ShelfBox,
        ShelfChapter,
        ShelfCollection,
        ShelfEdit,
        ShelfFilter,
        ShelfFragment,
        ShelfHit,
        ShelfImport,
        ShelfItem,
        ShelfPosition,
        ShelfSpan,
        ShelfStream,
        ShelfUsage;

abstract interface class CorePort {
  // Adding a file: its first bytes judge its kind; every chunk is sealed
  // in order; the app appends what comes back to the item's file.
  Future<ShelfImport> importBegin(String fileName, int size, Uint8List head);
  Future<Uint8List> importChunk(String id, int index, Uint8List plain);
  Future<ShelfItem> importFinish(String id);
  Future<void> importCancel(String id);

  // Reading an item back, chunk by chunk.
  Future<ShelfSpan> chunkSpan(String id, int index);
  Future<Uint8List> openChunk(String id, int index, Uint8List sealed);
  Future<List<ShelfChapter>> bookChapters(Uint8List bytes);

  // Streaming an MP4 in fragments over its own index (`shelf_media.rs`):
  // the box headers to find the index, then a fragment at a time.
  Future<ShelfBox?> mp4Box(Uint8List head);
  Future<ShelfStream> streamOpen(String id, Uint8List moov);
  Future<ShelfFragment> streamFragment(String id, int index);
  Future<void> streamClose(String id);

  // The shelf.
  Future<List<ShelfItem>> items(ShelfFilter filter);
  Future<ShelfItem?> item(String id);
  Future<Uint8List?> thumbnail(String id);
  Future<ShelfItem> update(String id, ShelfEdit edit);
  Future<void> setLeftOff(String id, String locator, double fraction);
  Future<List<ShelfHit>> search(String query);
  Future<ShelfUsage> usage();

  // Recently deleted: the ids returned are files the app removes.
  Future<void> delete(String id);
  Future<void> restore(String id);
  Future<List<ShelfItem>> deleted();
  Future<String> deleteForever(String id);
  Future<List<String>> sweep();

  // Collections.
  Future<List<ShelfCollection>> collections();
  Future<ShelfCollection> saveCollection(String? id, String name);
  Future<void> deleteCollection(String id);
  Future<void> setInCollection(String item, String collection, bool member);
}

/// The real core.
class BridgeCore implements CorePort {
  BridgeCore(this._core);
  final DutivaCore _core;

  @override
  Future<ShelfImport> importBegin(String fileName, int size, Uint8List head) =>
      _core.shelfImportBegin(fileName: fileName, size: PlatformInt64Util.from(size), head: head);

  @override
  Future<Uint8List> importChunk(String id, int index, Uint8List plain) =>
      _core.shelfImportChunk(id: id, index: index, plain: plain);

  @override
  Future<ShelfItem> importFinish(String id) => _core.shelfImportFinish(id: id);

  @override
  Future<void> importCancel(String id) => _core.shelfImportCancel(id: id);

  @override
  Future<ShelfSpan> chunkSpan(String id, int index) => _core.shelfChunkSpan(id: id, index: index);

  @override
  Future<Uint8List> openChunk(String id, int index, Uint8List sealed) =>
      _core.shelfOpenChunk(id: id, index: index, sealed: sealed);

  @override
  Future<List<ShelfChapter>> bookChapters(Uint8List bytes) => _core.shelfBookChapters(bytes: bytes);

  @override
  Future<ShelfBox?> mp4Box(Uint8List head) => _core.shelfMp4Box(head: head);

  @override
  Future<ShelfStream> streamOpen(String id, Uint8List moov) =>
      _core.shelfStreamOpen(id: id, moov: moov);

  @override
  Future<ShelfFragment> streamFragment(String id, int index) =>
      _core.shelfStreamFragment(id: id, index: index);

  @override
  Future<void> streamClose(String id) => _core.shelfStreamClose(id: id);

  @override
  Future<List<ShelfItem>> items(ShelfFilter filter) => _core.shelfItems(filter: filter);

  @override
  Future<ShelfItem?> item(String id) => _core.shelfItem(id: id);

  @override
  Future<Uint8List?> thumbnail(String id) => _core.shelfThumbnail(id: id);

  @override
  Future<ShelfItem> update(String id, ShelfEdit edit) => _core.shelfUpdate(id: id, edit: edit);

  @override
  Future<void> setLeftOff(String id, String locator, double fraction) =>
      _core.shelfSetLeftOff(id: id, locator: locator, fraction: fraction);

  @override
  Future<List<ShelfHit>> search(String query) => _core.shelfSearch(query: query);

  @override
  Future<ShelfUsage> usage() => _core.shelfUsage();

  @override
  Future<void> delete(String id) => _core.shelfDelete(id: id);

  @override
  Future<void> restore(String id) => _core.shelfRestore(id: id);

  @override
  Future<List<ShelfItem>> deleted() => _core.shelfDeleted();

  @override
  Future<String> deleteForever(String id) => _core.shelfDeleteForever(id: id);

  @override
  Future<List<String>> sweep() => _core.shelfSweep();

  @override
  Future<List<ShelfCollection>> collections() => _core.shelfCollections();

  @override
  Future<ShelfCollection> saveCollection(String? id, String name) =>
      _core.shelfSaveCollection(id: id, name: name);

  @override
  Future<void> deleteCollection(String id) => _core.shelfDeleteCollection(id: id);

  @override
  Future<void> setInCollection(String item, String collection, bool member) =>
      _core.shelfSetInCollection(item: item, collection: collection, member: member);
}
