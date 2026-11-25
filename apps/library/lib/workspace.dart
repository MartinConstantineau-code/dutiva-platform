// The Library app's state: the shelf as the core last listed it, the
// collections, what the device holds, and the work of moving bytes. Every
// rule is the core's; this only asks it, keeps sealed chunks where the
// platform keeps files, and hands decrypted copies to the viewers.

import 'dart:async';
import 'dart:math';
import 'dart:typed_data';

import 'package:file_selector/file_selector.dart';
import 'package:material_ui/material_ui.dart';

import 'core_port.dart';
import 'files.dart';

/// How many of a file's first bytes the core judges its kind from (the
/// core's `SNIFF_LEN`).
const sniffLen = 64 * 1024;

/// A file being added.
class Adding {
  const Adding(this.name, this.done, this.total);
  final String name;
  final int done;
  final int total;
}

/// What adding a batch came to: how many were kept, and why each other
/// one wasn't (its name and the core's refusal or a read failure).
class AddResult {
  const AddResult(this.added, this.failed);
  final int added;
  final List<(String, Object)> failed;
}

class Workspace extends ChangeNotifier {
  Workspace(this.core, this.files, this.out);

  final CorePort core;
  final ShelfFiles files;
  final PlainOut out;

  List<ShelfItem> items = const [];
  List<ShelfCollection> collections = const [];
  ShelfUsage? usage;

  /// What the shelf shows: a kind (or all) and how it is sorted.
  String? kind;
  String sort = 'added';

  /// The file being added, while one is.
  final adding = ValueNotifier<Adding?>(null);

  final _thumbs = <String, Uint8List?>{};

  /// Removes what waited out Recently deleted, then reads the shelf.
  Future<void> load() async {
    for (final id in await core.sweep()) {
      await files.delete(id);
    }
    await refresh();
  }

  Future<void> refresh() async {
    items = await core.items(ShelfFilter(kind: kind, sort: sort));
    collections = await core.collections();
    usage = await core.usage();
    notifyListeners();
  }

  Future<void> show({String? kind, String? sort}) async {
    this.kind = kind;
    if (sort != null) this.sort = sort;
    await refresh();
  }

  Future<Uint8List?> thumbnail(ShelfItem item) async {
    if (!item.hasThumbnail) return null;
    if (_thumbs.containsKey(item.id)) return _thumbs[item.id];
    return _thumbs[item.id] = await core.thumbnail(item.id);
  }

  // ── adding ────────────────────────────────────────────────────────

  /// Keeps each file: its kind judged from its first bytes, every chunk
  /// sealed in order and appended to its file, then finished. A file that
  /// fails leaves nothing behind.
  Future<AddResult> add(List<XFile> picked) async {
    var added = 0;
    final failed = <(String, Object)>[];
    for (final f in picked) {
      try {
        await _addOne(f);
        added++;
      } on Object catch (e) {
        failed.add((f.name, e));
      }
    }
    adding.value = null;
    await refresh();
    return AddResult(added, failed);
  }

  Future<void> _addOne(XFile f) async {
    final size = await f.length();
    final head = await _range(f, 0, min(size, sniffLen));
    final im = await core.importBegin(f.name, size, head);
    adding.value = Adding(f.name, 0, im.chunks);
    FileSink? sink;
    try {
      sink = await files.create(im.id);
      for (var i = 0; i < im.chunks; i++) {
        final start = i * im.chunkSize;
        final plain = await _range(f, start, min(size, start + im.chunkSize));
        await sink.add(await core.importChunk(im.id, i, plain));
        adding.value = Adding(f.name, i + 1, im.chunks);
      }
      await sink.close();
      sink = null;
      await core.importFinish(im.id);
    } on Object {
      await core.importCancel(im.id);
      try {
        await sink?.close();
      } on Object {
        // Removed below either way.
      }
      await files.delete(im.id);
      rethrow;
    }
  }

  static Future<Uint8List> _range(XFile f, int start, int end) async {
    final b = BytesBuilder(copy: false);
    await for (final part in f.openRead(start, end)) {
      b.add(part);
    }
    return b.takeBytes();
  }

  // ── reading ───────────────────────────────────────────────────────

  /// An item's bytes, opened chunk by chunk, in order.
  Stream<Uint8List> plain(ShelfItem item) async* {
    for (var i = 0; i < item.chunks; i++) {
      final span = await core.chunkSpan(item.id, i);
      final sealed = await files.read(item.id, span.offset.toInt(), span.length);
      yield await core.openChunk(item.id, i, sealed);
    }
  }

  /// An item's whole file, for what is shown at once (a picture, a text,
  /// a book).
  Future<Uint8List> whole(ShelfItem item) async {
    final b = BytesBuilder(copy: false);
    await for (final c in plain(item)) {
      b.add(c);
    }
    return b.takeBytes();
  }

  /// A decrypted copy a player opens; dispose it on close.
  Future<PlainSource> source(ShelfItem item) => out.source(plain(item), item.mime, item.fileName);

  /// Saves a decrypted copy where the person chooses.
  Future<bool> saveCopy(ShelfItem item) => out.saveCopy(plain(item), item.mime, item.fileName);

  Future<void> leftOff(ShelfItem item, String locator, double fraction) async {
    await core.setLeftOff(item.id, locator, fraction);
  }

  // ── changing ──────────────────────────────────────────────────────

  Future<ShelfItem> update(ShelfItem item, ShelfEdit edit) async {
    final done = await core.update(item.id, edit);
    await refresh();
    return done;
  }

  Future<void> delete(ShelfItem item) async {
    await core.delete(item.id);
    await refresh();
  }

  Future<void> restore(String id) async {
    await core.restore(id);
    await refresh();
  }

  Future<void> deleteForever(String id) async {
    await files.delete(await core.deleteForever(id));
    _thumbs.remove(id);
    await refresh();
  }

  Future<ShelfCollection> saveCollection(String? id, String name) async {
    final c = await core.saveCollection(id, name);
    await refresh();
    return c;
  }

  Future<void> deleteCollection(String id) async {
    await core.deleteCollection(id);
    await refresh();
  }

  Future<void> setInCollection(ShelfItem item, String collection, bool member) async {
    await core.setInCollection(item.id, collection, member);
    await refresh();
  }
}
