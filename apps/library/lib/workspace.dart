// The Library app's state: the shelf as the core last listed it, the
// collections, what the device holds, and the work of moving bytes. Every
// rule is the core's; this only asks it, keeps sealed chunks where the
// platform keeps files, and hands decrypted copies to the viewers.

import 'dart:async';
import 'dart:math';
import 'dart:typed_data';

import 'package:dutiva_assistant/dutiva_assistant.dart' show AssistantHost;
import 'package:file_selector/file_selector.dart';
import 'package:material_ui/material_ui.dart';

import 'core_port.dart';
import 'device_state.dart';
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

class Workspace extends ChangeNotifier implements AssistantHost {
  /// The one kind Library lets run without asking: tidying.
  static const agentActKind = 'organize';

  Workspace(
    this.core,
    this.files,
    this.out, {
    this.kept = _deviceKept,
    this.device = const UnknownDevice(),
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now {
    _lastInput = _clock();
  }

  final CorePort core;
  final ShelfFiles files;
  final PlainOut out;

  /// Whether the device is charging and on an unmetered network.
  final DeviceState device;
  final DateTime Function() _clock;
  late DateTime _lastInput;
  Timer? _recompacting;
  bool _recompactBusy = false;

  /// Whether the platform keeps the library (`storageKept`).
  final Future<bool?> Function() kept;

  List<ShelfItem> items = const [];
  List<ShelfCollection> collections = const [];
  ShelfUsage? usage;
  ShelfSettings? settings;

  /// The person's own storage, when it's set up (`own` items sync
  /// through it; ADR-0028, decision 14).
  OwnSite? own;

  /// How much Library's help may do (ADR-0034), and what it suggests now.
  @override
  AgentSettings? agent;
  @override
  List<AgentProposal> proposals = const [];

  /// What the shelf shows: a kind (or all) and how it is sorted.
  String? kind;
  String sort = 'added';

  /// The file being added, while one is.
  final adding = ValueNotifier<Adding?>(null);

  final _thumbs = <String, Uint8List?>{};

  /// Removes what waited out Recently deleted, and any file no item needs
  /// (an import the app was closed in the middle of), then reads the shelf.
  Future<void> load() async {
    for (final name in await core.sweep()) {
      await files.delete(name);
    }
    final known = (await core.files()).toSet();
    for (final name in await files.names()) {
      if (!known.contains(name)) await files.delete(name);
    }
    await _ownQuiet();
    await _agentQuiet();
    await refresh();
  }

  Future<void> refresh() async {
    items = await core.items(ShelfFilter(kind: kind, sort: sort));
    collections = await core.collections();
    usage = await core.usage();
    settings = await core.settings();
    own = await core.ownSite();
    agent = await core.agentSettings();
    proposals = await core.agentProposals();
    notifyListeners();
  }

  /// Records the person's answer to keeping PNGs as their pixels.
  Future<void> setPngPixels(bool agreed) async {
    settings = await core.setPngPixels(agreed);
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

  // ── recompaction ──────────────────────────────────────────────────

  /// The person did something: idle counts from now.
  void touch() => _lastInput = _clock();

  int get _idleSecs => _clock().difference(_lastInput).inSeconds;

  /// Asks the core every minute whether to recompact, while the app is
  /// open. Stopped by [dispose].
  void startRecompaction({Duration every = const Duration(minutes: 1)}) {
    _recompacting ??= Timer.periodic(every, (_) => recompactNow());
  }

  /// One pass, as long as the core names chunks and nothing interrupts:
  /// each chunk read, recompacted by the core, its checked replacement
  /// written over the file (whole or not at all), then reported. Input from
  /// the person stops the pass at the next chunk. Returns how many were
  /// rewritten.
  Future<int> recompactNow() async {
    if (_recompactBusy) return 0;
    _recompactBusy = true;
    final since = _lastInput;
    var rewritten = 0;
    try {
      while (true) {
        final due = await core.recompactDue(
          await device.charging(),
          await device.unmetered(),
          _idleSecs,
        );
        if (due.isEmpty) break;
        for (final name in due) {
          if (_lastInput != since) return rewritten;
          final better = await core.recompactChunk(name, await files.read(name, 0, 0));
          if (better == null) continue;
          await files.put(better.name, better.bytes);
          await core.recompactKept(better.name);
          rewritten++;
        }
      }
    } on Object {
      // A chunk that won't read or open is left as it is; the next pass
      // tries again.
    } finally {
      _recompactBusy = false;
      if (rewritten > 0) {
        usage = await core.usage();
        notifyListeners();
      }
    }
    return rewritten;
  }

  @override
  void dispose() {
    _recompacting?.cancel();
    super.dispose();
  }

  // ── adding ────────────────────────────────────────────────────────

  /// Keeps each file: its kind judged from its first bytes, every slice
  /// handed over in order and the chunks new to the library kept, then
  /// flushed and finished. A file that fails leaves nothing behind.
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
    await _agentQuiet();
    await refresh();
    return AddResult(added, failed);
  }

  Future<void> _addOne(XFile f) async {
    final size = await f.length();
    final reader = await pickedReader(f);
    final head = await reader.read(0, min(size, sniffLen));
    final im = await core.importBegin(f.name, size, head);
    adding.value = Adding(f.name, 0, im.slices);
    final written = <String>[];
    Future<void> keep(List<ShelfFile> fresh) async {
      for (final file in fresh) {
        await files.put(file.name, file.bytes);
        written.add(file.name);
      }
    }

    try {
      for (var i = 0; i < im.slices; i++) {
        final start = i * im.sliceSize;
        final plain = await reader.read(start, min(size, start + im.sliceSize));
        await keep(await core.importChunk(im.id, i, plain));
        adding.value = Adding(f.name, i + 1, im.slices);
      }
      await keep(await core.importFlush(im.id));
      await core.importFinish(im.id);
      // An `own` import queues its chunks for the server; the quiet pass
      // sends what it can now.
      await _ownQuiet();
    } on Object {
      await core.importCancel(im.id);
      // Only chunks new to the library were handed out: none is shared.
      for (final name in written) {
        await files.delete(name);
      }
      rethrow;
    }
  }

  // ── reading ───────────────────────────────────────────────────────

  /// What an item is made of, kept while it is open: each piece and where
  /// it starts in the item.
  final _pieces = <String, (List<ShelfPiece>, List<int>)>{};

  Future<(List<ShelfPiece>, List<int>)> _piecesOf(ShelfItem item) async {
    final kept = _pieces[item.id];
    if (kept != null) return kept;
    final pieces = await core.pieces(item.id);
    final starts = <int>[];
    var at = 0;
    for (final p in pieces) {
      starts.add(at);
      at += p.plain;
    }
    if (_pieces.length > 8) _pieces.clear();
    return _pieces[item.id] = (pieces, starts);
  }

  Future<Uint8List> _open(ShelfItem item, List<ShelfPiece> pieces, int i) async {
    final p = pieces[i];
    if (item.place == 'own') {
      try {
        final sealed = await files.read(p.file, p.offset.toInt(), p.length);
        return await core.openPiece(item.id, i, sealed);
      } on Object {
        // The piece isn't on this device (it came from another through
        // the person's server): the core fetches and opens it.
        return core.fetch(item.id, i);
      }
    }
    final sealed = await files.read(p.file, p.offset.toInt(), p.length);
    return core.openPiece(item.id, i, sealed);
  }

  /// An item's bytes, opened piece by piece, in order. A transformed item
  /// (a JPEG or PNG kept as JPEG XL) comes whole, given back by the core.
  Stream<Uint8List> plain(ShelfItem item) async* {
    final (pieces, _) = await _piecesOf(item);
    if (item.transform != 'none') {
      final stored = BytesBuilder(copy: false);
      for (var i = 0; i < pieces.length; i++) {
        stored.add(await _open(item, pieces, i));
      }
      yield await core.original(item.id, stored.takeBytes());
      return;
    }
    for (var i = 0; i < pieces.length; i++) {
      yield await _open(item, pieces, i);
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

  /// The last pieces opened, newest last: a fragment's ranges fall in the
  /// same pieces or the next ones.
  final _opened = <(String, int), Uint8List>{};

  Future<Uint8List> _piece(ShelfItem item, List<ShelfPiece> pieces, int i) async {
    final key = (item.id, i);
    final kept = _opened.remove(key);
    if (kept != null) return _opened[key] = kept;
    final plain = await _open(item, pieces, i);
    _opened[key] = plain;
    while (_opened.length > 48) {
      _opened.remove(_opened.keys.first);
    }
    return plain;
  }

  /// [length] bytes of an item's decrypted file from [offset].
  Future<Uint8List> range(ShelfItem item, int offset, int length) async {
    final (pieces, starts) = await _piecesOf(item);
    final out = BytesBuilder(copy: false);
    var at = offset;
    final end = offset + length;
    // The piece holding [at]: the last that starts at or before it.
    var lo = 0;
    var hi = starts.length - 1;
    while (lo < hi) {
      final mid = (lo + hi + 1) ~/ 2;
      if (starts[mid] <= at) {
        lo = mid;
      } else {
        hi = mid - 1;
      }
    }
    for (var i = lo; i < pieces.length && at < end; i++) {
      final c = await _piece(item, pieces, i);
      final from = at - starts[i];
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
    await _ownQuiet();
    await refresh();
  }

  Future<void> restore(String id) async {
    await core.restore(id);
    await _ownQuiet();
    await refresh();
  }

  Future<void> deleteForever(String id) async {
    for (final name in await core.deleteForever(id)) {
      await files.delete(name);
    }
    _pieces.remove(id);
    _thumbs.remove(id);
    await _ownQuiet();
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

  // ── the `own` place (ADR-0028, decision 14) ───────────────────────

  /// One pass over the person's own storage: the sealed chunk files the
  /// server lacks (read from the copies this device keeps), then the
  /// records both ways. The core signs; the app only carries bytes it
  /// can't read. Failures travel in the returned error for the caller.
  Future<OwnSync> ownSync() async {
    for (final name in await core.ownUploads()) {
      await core.ownPut(name, await files.read(name, 0, 0));
    }
    final s = await core.ownSync();
    await refresh();
    return s;
  }

  /// [ownSync] where a failure only means the next pass tries again —
  /// opening the app, adding a file, moving an item. The settings
  /// screen's own button surfaces the error instead.
  Future<void> _ownQuiet() async {
    if (await core.ownSite() == null) return;
    try {
      await ownSync();
    } on Object {
      // Can't reach it right now: tombs, uploads and pulls keep.
    }
  }

  /// Where an item is kept: `device` or `own`. Moving to `own` queues
  /// its chunks for the server; taking it back tells the server to
  /// forget it — both on the next pass.
  Future<ShelfItem> setPlace(ShelfItem item, String place) async {
    final done = await core.setPlace(item.id, place);
    await _ownQuiet();
    await refresh();
    return done;
  }

  /// Saves (or replaces) the person's own storage.
  Future<void> ownSave(
    String url,
    String bucket,
    String prefix,
    String region,
    String keyId,
    String secret,
    bool byDefault,
  ) async {
    own = await core.ownSet(url, bucket, prefix, region, keyId, secret, byDefault);
    notifyListeners();
    await _ownQuiet();
  }

  /// "Test the connection": the core's own check, its plain refusal
  /// (`wrong_key`, `no_bucket`, `Offline`) reaching the caller.
  Future<void> ownCheck() => core.ownTest();

  /// Forgets the person's own storage (the secret included). Items
  /// stay where they are; nothing is removed from the server.
  Future<void> ownForget() async {
    await core.ownClear();
    own = null;
    notifyListeners();
  }

  // ── Library's help (ADR-0034) ─────────────────────────────────────

  /// A run the person didn't ask for: the core does nothing below
  /// `prepare` or while paused. A failure here never stops the shelf.
  Future<void> _agentQuiet() async {
    try {
      await core.agentRun();
    } on Object {
      // Kept for the next time the shelf is read.
    }
  }

  @override
  Future<void> setAgentLevel(String level) async {
    agent = await core.agentSetLevel(level);
    await _agentQuiet();
    await refresh();
  }

  @override
  Future<void> setAgentPaused(bool paused) async {
    agent = await core.agentSetPaused(paused);
    if (!paused) await _agentQuiet();
    await refresh();
  }

  /// Lets tidying (the core's `organize` kind) run without asking.
  @override
  Future<void> setAgentAct(bool on) async {
    agent = await core.agentSetAct(agentActKind, on);
    if (on) await _agentQuiet();
    await refresh();
  }

  /// "Look now": suggestions only, never acting on its own.
  @override
  Future<AgentRun> agentAsk() async {
    final run = await core.agentAsk();
    await refresh();
    return run;
  }

  @override
  Future<AgentProposal> approve(String id) async {
    final p = await core.agentApprove(id);
    await refresh();
    return p;
  }

  @override
  Future<void> decline(String id) async {
    await core.agentDecline(id);
    await refresh();
  }

  @override
  Future<void> later(String id) async {
    await core.agentLater(id);
    await refresh();
  }

  @override
  Future<void> mute(String id) async {
    await core.agentMute(id);
    await refresh();
  }

  @override
  Future<void> unmute(String action) async {
    await core.agentUnmute(action);
    await refresh();
  }

  @override
  Future<void> setWeekly(int? day) async {
    await core.agentSetWeekly(day);
    await refresh();
  }

  @override
  Future<AgentProposal> undo(String id) async {
    final p = await core.agentUndo(id);
    await refresh();
    return p;
  }

  /// What became of each decided suggestion, newest first.
  @override
  Future<List<AgentProposal>> agentLog() => core.agentLog(200);
}
