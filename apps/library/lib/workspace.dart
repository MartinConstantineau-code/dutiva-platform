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
import 'picked.dart';
import 'stream.dart';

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

Future<bool?> _deviceKept() async => null;

class Workspace extends ChangeNotifier {
  Workspace(this.core, this.files, this.out, {this.kept = _deviceKept});

  final CorePort core;
  final ShelfFiles files;
  final PlainOut out;

  /// Whether the platform keeps the library (`storageKept`).
  final Future<bool?> Function() kept;

  List<ShelfItem> items = const [];
  List<ShelfCollection> collections = const [];
  ShelfUsage? usage;

  /// What the shelf shows: a kind (or all) and how it is sorted.
  String? kind;
  String sort = 'added';

  /// The file being added, while one is.
  final adding = ValueNotifier<Adding?>(null);

  final _thumbs = <String, Uint8List?>{};

  /// Removes what waited out Recently deleted, and any file no item owns
  /// (an import the app was closed in the middle of), then reads the shelf.
  Future<void> load() async {
    for (final id in await core.sweep()) {
      await files.delete(id);
    }
    final known = {
      for (final i in await core.items(const ShelfFilter())) i.id,
      for (final i in await core.deleted()) i.id,
    };
    for (final id in await files.ids()) {
      if (!known.contains(id)) await files.delete(id);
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
    final reader = await pickedReader(f);
    final head = await reader.read(0, min(size, sniffLen));
    final im = await core.importBegin(f.name, size, head);
    adding.value = Adding(f.name, 0, im.chunks);
    FileSink? sink;
    try {
      sink = await files.create(im.id);
      for (var i = 0; i < im.chunks; i++) {
        final start = i * im.chunkSize;
        final plain = await reader.read(start, min(size, start + im.chunkSize));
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

  // ── streaming ─────────────────────────────────────────────────────

  /// The last few chunks opened, newest last: a fragment's ranges fall in
  /// the same chunk or the next one.
  final _opened = <(String, int), Uint8List>{};

  Future<Uint8List> _chunk(ShelfItem item, int index) async {
    final key = (item.id, index);
    final kept = _opened.remove(key);
    if (kept != null) return _opened[key] = kept;
    final span = await core.chunkSpan(item.id, index);
    final sealed = await files.read(item.id, span.offset.toInt(), span.length);
    final plain = await core.openChunk(item.id, index, sealed);
    _opened[key] = plain;
    while (_opened.length > 6) {
      _opened.remove(_opened.keys.first);
    }
    return plain;
  }

  /// [length] bytes of an item's decrypted file from [offset].
  Future<Uint8List> range(ShelfItem item, int offset, int length) async {
    const size = 1 << 20;
    final out = BytesBuilder(copy: false);
    var at = offset;
    final end = offset + length;
    while (at < end) {
      final c = await _chunk(item, at ~/ size);
      final from = at % size;
      final to = min(c.length, from + (end - at));
      if (to <= from) break;
      out.add(Uint8List.sublistView(c, from, to));
      at += to - from;
    }
    return out.takeBytes();
  }

  /// A stream for a film or song, where this browser takes one: the
  /// file's index found by walking its top-level boxes (a few chunks
  /// opened, wherever the index is), then fragments as they are needed.
  /// `null` when it can't stream: the whole copy plays instead.
  Future<Streamer?> stream(ShelfItem item) async {
    if (item.mime != 'video/mp4' && item.mime != 'audio/mp4') return null;
    final size = item.size.toInt();
    Uint8List? moov;
    var at = 0;
    for (var n = 0; n < 64 && at + 8 <= size; n++) {
      final b = await core.mp4Box(await range(item, at, min(16, size - at)));
      if (b == null) break;
      final whole = b.size.toInt() == 0 ? size - at : b.size.toInt();
      if (b.kind == 'moov') {
        // An index past 64 MiB is not a file to stream.
        if (whole > 64 << 20) break;
        moov = await range(item, at, whole);
        break;
      }
      at += whole;
    }
    if (moov == null) return null;
    final ShelfStream s;
    try {
      s = await core.streamOpen(item.id, moov);
    } on Failure {
      return null;
    }
    final streamer = openStream(
      StreamPlan(
        mime: s.mime,
        init: s.init,
        durationMs: s.durationMs,
        startsMs: s.startsMs,
        fragment: (n) async {
          final f = await core.streamFragment(item.id, n);
          final out = BytesBuilder(copy: false)..add(f.head);
          for (final r in f.ranges) {
            out.add(await range(item, r.offset.toInt(), r.length));
          }
          return out.takeBytes();
        },
      ),
    );
    if (streamer == null) await core.streamClose(item.id);
    return streamer;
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
