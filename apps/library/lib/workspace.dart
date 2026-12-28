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

/// What self-serve hosted erasure finished. Server object/Auth cleanup may
/// honestly remain server-owned work after the account row is erased; sealed
/// file deletion and platform-key persistence are this device's part.
class HostedEraseResult {
  const HostedEraseResult({required this.serverFinished, required this.deviceFinished});
  final bool serverFinished;
  final bool deviceFinished;

  bool get complete => serverFinished && deviceFinished;
}

Future<bool?> _deviceKept() async => null;
Future<void> _keepNoLibraryKey(Uint8List key) async {}

/// Writes the library key into the platform's key store after recovery or
/// device transfer.
typedef LibraryKeyWriter = Future<void> Function(Uint8List key);

class Workspace extends ChangeNotifier implements AssistantHost {
  /// The one kind Library lets run without asking: tidying.
  static const agentActKind = 'organize';

  Workspace(
    this.core,
    this.files,
    this.out, {
    this.kept = _deviceKept,
    this.saveLibraryKey = _keepNoLibraryKey,
    this.device = const UnknownDevice(),
    this.hostedOffered = false,
    this.syncUploadsOffered = false,
    this.flushVault,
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
  bool _hostedNetworkRetrying = false;
  final _recompactUnreadable = <String>{};
  Future<void> _ownTurn = Future<void>.value();
  Future<void> _hostedTurn = Future<void>.value();
  var _ownWanted = 0;
  var _ownLooping = false;
  var _hostedWanted = 0;
  var _hostedLooping = false;

  /// Whether this build has Library's hosted backend configured.
  final bool hostedOffered;

  /// Whether this vault has any remote sync upload path, hosted or portable.
  final bool syncUploadsOffered;

  /// Commits the platform's encrypted vault copy when it is asynchronously
  /// kept (the browser). Exact-retry preparation awaits it before network use.
  final Future<void> Function()? flushVault;

  /// Whether the platform keeps the library (`storageKept`).
  final Future<bool?> Function() kept;

  /// Persists an adopted library key in the platform's key store.
  final LibraryKeyWriter saveLibraryKey;

  List<ShelfItem> items = const [];
  List<ShelfCollection> collections = const [];
  ShelfUsage? usage;
  ShelfSettings? settings;

  /// The person's own storage, when it's set up (`own` items sync
  /// through it; ADR-0028, decision 14).
  OwnSite? own;

  /// The hosted account/device state as this vault last proved it.
  String? hostedEmail;
  LibraryDeviceRegistration? hostedRegistration;

  /// The server-maintained synced-storage gauge as last read, or none when
  /// there is no current successful read. It is presentation evidence only:
  /// the server remains the upload enforcement boundary.
  LibraryHostedUsage? hostedUsage;

  /// Whether the latest synced-storage gauge read failed. A stale gauge is
  /// never presented as current.
  bool hostedUsageUnavailable = false;

  /// Signed in and this device's exact registration has server evidence.
  bool get hostedActive => hostedEmail != null && hostedRegistration?.registered == true;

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

  /// The active object-only backup job, restored exactly after interruption.
  BackupJob? backupJob;

  /// How many vault/file parts that job has in all, for its progress bar.
  int backupTotalParts = 0;

  /// Whether this process is publishing the job now. The durable job remains
  /// resumable after an offline failure or restart.
  bool backupRunning = false;

  final _thumbs = <String, Uint8List?>{};

  /// An orphan sealed file survived its deletion and its immediate retry.
  /// Maintenance retries it whenever the shelf is opened or synced.
  bool fileCleanupFailed = false;

  /// Whether an endpoint-sync item over 100 MB is waiting because this device is on
  /// a metered network and the person has not allowed large uploads there.
  bool hostedLargeUploadsWaiting = false;

  /// Removes what waited out Recently deleted, and any file no item needs
  /// (an import the app was closed in the middle of), then reads the shelf.
  Future<void> load() async {
    // An interrupted backup pins its point-in-time files until it is finished
    // or cancelled. Sweeping then would either be refused by the core or, for
    // local orphan cleanup, mistake those pinned names for garbage.
    final backupActive = await core.backupJob() != null;
    if (!backupActive) {
      // Expired trash is metadata-first too: once `core.sweep` removes those
      // rows, its files are ordinary orphans for the same retryable sweep.
      await core.sweep();
      try {
        await _sweepFiles();
      } on ShelfFileDeleteFailure {
        // Cleanup is still owed, but it must not lock the person out of the
        // encrypted library. Settings carries the honest incomplete state.
      }
    }
    await _syncQuiet();
    await _agentQuiet();
    await _readHosted();
    await refresh();
  }

  Future<void> _sweepFiles() async {
    final known = (await core.files()).toSet();
    final failed = <String>[];
    for (final name in await files.names()) {
      if (known.contains(name)) continue;
      try {
        await files.delete(name);
      } on Object {
        // Storage failures are often transient (a locked file, an OPFS
        // interruption): try once more before telling the person.
        try {
          await files.delete(name);
        } on Object {
          failed.add(name);
        }
      }
    }
    final stillFailed = failed.isNotEmpty;
    if (fileCleanupFailed != stillFailed) {
      fileCleanupFailed = stillFailed;
      notifyListeners();
    }
    if (stillFailed) throw const ShelfFileDeleteFailure();
  }

  Future<void> refresh() async {
    items = await core.items(ShelfFilter(kind: kind, sort: sort));
    collections = await core.collections();
    usage = await core.usage();
    settings = await core.settings();
    own = await core.ownSite();
    backupJob = await core.backupJob();
    backupTotalParts = 0;
    if (backupJob case final job?) {
      try {
        backupTotalParts = await _backupTotalParts(job);
      } on Object {
        // A damaged/missing ciphertext file must not make the whole library
        // unreadable. Backup publication reports it when the person resumes.
      }
    }
    agent = await core.agentSettings();
    proposals = await core.agentProposals();
    notifyListeners();
  }

  // ── object-only backup ───────────────────────────────────────────

  Future<int> _backupTotalParts(BackupJob job) async {
    var total = job.vaultParts;
    for (final name in job.files) {
      final len = await files.length(name);
      total += (len + job.partSize - 1) ~/ job.partSize;
    }
    return total;
  }

  /// Publishes or exactly resumes the durable object-only backup job. Every
  /// part is ciphertext already sealed by the core; interrupted jobs keep
  /// their completion rows and byte-identical retry in the core.
  Future<BackupInfo> backupNow() async {
    if (backupRunning) throw StateError('backup_busy');
    backupRunning = true;
    notifyListeners();
    try {
      var job = await core.backupBegin();
      backupJob = job;
      backupTotalParts = await _backupTotalParts(job);
      notifyListeners();
      for (var index = 0; index < job.vaultParts; index++) {
        job = await core.backupPutVaultPart(index);
        backupJob = job;
        notifyListeners();
      }
      for (final name in job.files) {
        final len = await files.length(name);
        final count = (len + job.partSize - 1) ~/ job.partSize;
        for (var index = 0; index < count; index++) {
          final at = index * job.partSize;
          final take = min(job.partSize, len - at);
          final bytes = await files.read(name, at, take);
          job = await core.backupPutFilePart(name, index, count, bytes);
          backupJob = job;
          notifyListeners();
        }
      }
      final info = await core.backupFinish();
      backupJob = null;
      backupTotalParts = 0;
      return info;
    } finally {
      backupRunning = false;
      notifyListeners();
    }
  }

  /// Cancels the active incomplete backup exactly, object by object.
  Future<void> backupCancel() async {
    await core.backupCancel();
    backupJob = null;
    backupTotalParts = 0;
    notifyListeners();
  }

  /// Best-effort expired incomplete-prefix cleanup. The core decides what is
  /// safe to remove; the app does not infer backup state from object names.
  Future<int> backupSweep() => core.backupSweep();

  /// Complete backups visible under this library's own-storage root.
  Future<List<BackupInfo>> backupList() => core.backupList();

  // ── the library key ───────────────────────────────────────────────

  /// The recovery code for the person's own key. It is shown only when
  /// they ask; nothing writes it down for them.
  Future<String> recoveryCode() => core.recoveryCode();

  /// Adopts a recovery code in this empty library and persists it for
  /// later opens. Decoding is the core's rule; the platform only stores
  /// the bytes it already trusts itself with at open time.
  Future<void> adoptRecoveryCode(String code) async {
    final bytes = await core.recoveryKeyBytes(code);
    // The platform key is replaced only after the core accepts the vault:
    // a valid code for another library must never strand this one's key.
    await core.adoptRecoveryCode(code);
    await saveLibraryKey(bytes);
    await refresh();
  }

  /// Starts this empty library receiving its key from another device.
  Future<String> transferBegin() => core.transferBegin();

  /// Wraps this library's key for another device's invitation.
  Future<String> transferOffer(String invitation) => core.transferOffer(invitation);

  /// Accepts the transfer reply, then persists the adopted key by decoding
  /// the core's own recovery encoding of it.
  Future<void> transferAccept(String offer) async {
    await core.transferAccept(offer);
    final code = await core.recoveryCode();
    await saveLibraryKey(await core.recoveryKeyBytes(code));
    await refresh();
  }

  /// Records the person's answer to keeping PNGs as their pixels.
  Future<void> setPngPixels(bool agreed) async {
    settings = await core.setPngPixels(agreed);
    notifyListeners();
  }

  /// Records this device's answer for large endpoint-sync uploads on
  /// metered networks. Saying yes immediately retries work already waiting.
  Future<void> setLargeUploadsOnMetered(bool allowed) async {
    settings = await core.setLargeUploadsOnMetered(allowed);
    if (allowed && hostedLargeUploadsWaiting) {
      hostedLargeUploadsWaiting = false;
      unawaited(_hostedQuiet());
    }
    notifyListeners();
  }

  Future<void> show({String? kind, String? sort}) async {
    this.kind = kind;
    if (sort != null) this.sort = sort;
    await refresh();
  }

  Future<Uint8List?> thumbnail(ShelfItem item) async {
    if (!item.hasThumbnail) return null;
    if (_thumbs.containsKey(item.id)) {
      final kept = _thumbs.remove(item.id);
      return _thumbs[item.id] = kept;
    }
    final bytes = await core.thumbnail(item.id);
    _thumbs[item.id] = bytes;
    while (_thumbs.length > 200) {
      _thumbs.remove(_thumbs.keys.first);
    }
    return bytes;
  }

  // ── recompaction ──────────────────────────────────────────────────

  /// The person did something: idle counts from now.
  void touch() => _lastInput = _clock();

  int get _idleSecs => _clock().difference(_lastInput).inSeconds;

  /// Runs device maintenance every minute while the app is open: hosted
  /// metered-upload retry, then the core's recompaction question. Stopped by
  /// [dispose].
  void startRecompaction({Duration every = const Duration(minutes: 1)}) {
    _recompacting ??= Timer.periodic(every, (_) {
      unawaited(retryHostedLargeUploads());
      unawaited(recompactNow());
    });
  }

  /// Retries deferred large endpoint-sync chunks once the network is unmetered.
  /// The minute maintenance timer calls this while the app is open; sync
  /// remains serialized through the same hosted turn as every other pass.
  Future<void> retryHostedLargeUploads() async {
    if (!hostedLargeUploadsWaiting || _hostedNetworkRetrying || !await device.unmetered()) return;
    _hostedNetworkRetrying = true;
    try {
      await hostedSync();
    } on Object {
      // Offline or server work stays durable; the next minute can retry it.
    } finally {
      _hostedNetworkRetrying = false;
    }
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
        final names = due.where((n) => !_recompactUnreadable.contains(n)).toList();
        if (names.isEmpty) break;
        for (final name in names) {
          if (_lastInput != since) return rewritten;
          Uint8List sealed = Uint8List(0);
          var readable = true;
          try {
            sealed = await files.read(name, 0, 0);
          } on Object {
            readable = false;
          }
          final ShelfFile? better;
          try {
            // A hosted rewrite keeps its replacement bytes in the vault, so
            // asking the core even when the file is missing can repair that
            // file. Without such a row the core refuses the empty input and
            // the chunk is retried on a later launch.
            better = await core.recompactChunk(name, sealed);
          } on Object {
            if (readable) rethrow;
            _recompactUnreadable.add(name);
            continue;
          }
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
        unawaited(_syncQuiet());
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

  Future<void> _addTurn = Future<void>.value();

  /// Keeps each file: its kind judged from its first bytes, every slice
  /// handed over in order and the chunks new to the library kept, then
  /// flushed and finished. A file that fails leaves nothing behind.
  Future<AddResult> add(List<XFile> picked) async {
    // Imports cut the same plaintext to the same chunk names. One at a
    // time, a duplicate is committed before the next import cuts it, so
    // cancel cleanup can never delete a chunk another import still needs.
    final before = _addTurn;
    final turn = Completer<void>();
    _addTurn = turn.future;
    await before;
    try {
      return await _addBatch(picked);
    } finally {
      turn.complete();
    }
  }

  Future<AddResult> _addBatch(List<XFile> picked) async {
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
      unawaited(_syncQuiet());
    } on Object {
      try {
        await core.importCancel(im.id);
      } on Object {
        // A failure at finish may already have dropped the import state;
        // cleanup of the files it wrote must still run.
      }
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
        // the person's server): fetch it sealed, prove it opens, then
        // keep that copy. Offline use and moving it back depend on the
        // copy being here, not only on having read it once.
        return _fetchPiece(item, p, i, mustCache: false);
      }
    }
    try {
      final sealed = await files.read(p.file, p.offset.toInt(), p.length);
      return await core.openPiece(item.id, i, sealed);
    } on Object {
      if (item.place != 'synced') rethrow;
      // A missing or damaged hosted chunk is repaired from the server's
      // ciphertext. The core signs, authenticates and confirms the bytes
      // actually written before they are opened here.
      await hostedChunkDownload(item.id, p.file);
      final sealed = await files.read(p.file, p.offset.toInt(), p.length);
      return core.openPiece(item.id, i, sealed);
    }
  }

  /// Fetches one remote piece, validates it before it is trusted, and
  /// caches the sealed object. A cache failure doesn't keep the person
  /// from reading while the server answers, but [mustCache] makes it a
  /// failure when the bytes are needed on this device for good.
  Future<Uint8List> _fetchPiece(
    ShelfItem item,
    ShelfPiece p,
    int i, {
    required bool mustCache,
  }) async {
    final sealed = await core.fetch(item.id, i);
    final plain = await core.openPiece(item.id, i, sealed);
    try {
      // shelf@2 names the whole chunk; shelf@1 never moves to `own`, so
      // a ranged legacy piece cannot arrive here.
      if (p.offset == 0) {
        await files.put(p.file, sealed);
        _recompactUnreadable.remove(p.file);
      } else if (mustCache) {
        throw StateError('ranged piece');
      }
    } on Object {
      if (mustCache) rethrow;
    }
    return plain;
  }

  /// Every piece present and valid on this device, downloading what came
  /// only from the server. Moving an item back must never leave a
  /// `device` item whose bytes exist nowhere once the server forgets.
  Future<void> _download(ShelfItem item) async {
    final pieces = await core.pieces(item.id);
    for (var i = 0; i < pieces.length; i++) {
      final p = pieces[i];
      var here = false;
      try {
        final sealed = await files.read(p.file, p.offset.toInt(), p.length);
        await core.openPiece(item.id, i, sealed);
        here = true;
      } on Object {
        // Missing or corrupt: the server copy is the one to trust after
        // the core proves it.
      }
      if (!here) {
        if (item.place == 'synced') {
          await hostedChunkDownload(item.id, p.file);
          final sealed = await files.read(p.file, p.offset.toInt(), p.length);
          await core.openPiece(item.id, i, sealed);
        } else {
          await _fetchPiece(item, p, i, mustCache: true);
        }
      }
    }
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
    unawaited(_syncQuiet());
  }

  // ── changing ──────────────────────────────────────────────────────

  Future<ShelfItem> update(ShelfItem item, ShelfEdit edit) async {
    final done = await core.update(item.id, edit);
    unawaited(_syncQuiet());
    await refresh();
    return done;
  }

  Future<void> delete(ShelfItem item) async {
    await core.delete(item.id);
    unawaited(_syncQuiet());
    await refresh();
  }

  Future<void> restore(String id) async {
    await core.restore(id);
    unawaited(_syncQuiet());
    await refresh();
  }

  Future<void> deleteForever(String id) async {
    await core.deleteForever(id);
    // The core's rows are already gone, so every byte it named is now an
    // orphan. The sweep is the retryable cleanup boundary; if it fails the
    // file's presence remains the durable signal that cleanup is still owed.
    Object? cleanupFailure;
    try {
      await _sweepFiles();
    } on Object catch (e) {
      cleanupFailure = e;
    }
    _pieces.remove(id);
    _thumbs.remove(id);
    unawaited(_syncQuiet());
    await refresh();
    if (cleanupFailure != null) throw cleanupFailure;
  }

  Future<ShelfCollection> saveCollection(String? id, String name) async {
    final c = await core.saveCollection(id, name);
    unawaited(_syncQuiet());
    await refresh();
    return c;
  }

  Future<void> deleteCollection(String id) async {
    await core.deleteCollection(id);
    unawaited(_syncQuiet());
    await refresh();
  }

  Future<void> setInCollection(ShelfItem item, String collection, bool member) async {
    await core.setInCollection(item.id, collection, member);
    unawaited(_syncQuiet());
    await refresh();
  }

  // ── the `own` place (ADR-0028, decision 14) ───────────────────────

  /// One pass over the person's own storage: the sealed chunk files the
  /// server lacks (read from the copies this device keeps), then the
  /// records both ways. The core signs; the app only carries bytes it
  /// can't read. Failures travel in the returned error for the caller.
  Future<OwnSync> ownSync() async {
    // Uploads, merges and garbage collection assume the mirror moves in
    // one order. A button press and a quiet pass must queue behind each
    // other, not interleave their network calls.
    final before = _ownTurn;
    final turn = Completer<void>();
    _ownTurn = turn.future;
    await before;
    try {
      return await _ownSyncOnce();
    } finally {
      turn.complete();
    }
  }

  Future<OwnSync> _ownSyncOnce() async {
    Object? unreadableUpload;
    Future<int> upload() async {
      var sent = 0;
      for (final name in await core.ownUploads()) {
        final Uint8List bytes;
        try {
          bytes = await files.read(name, 0, 0);
        } on Object {
          // A piece pulled from another device need not be held here. It
          // stays queued for the device that holds it; its absence must not
          // stop every record after it from syncing.
          continue;
        }
        try {
          await core.ownPut(name, bytes);
          sent++;
        } on Failure catch (e) {
          // A corrupt local chunk must not stop unrelated uploads. It
          // stays queued; a valid mirror copy (or a repaired local one)
          // can still prove the chunk later.
          if (e.kind != FailureKind.invalidShelf || e.code != 'unreadable') rethrow;
          unreadableUpload ??= e;
        }
      }
      return sent;
    }

    await upload();
    var s = await core.ownSync();
    // The sweep can discover that the mirror lost a chunk this device still
    // references; those become uploads only then. Once repaired, the records
    // waiting on them may arrive, so run the core's merge once more.
    if (await upload() > 0) {
      final again = await core.ownSync();
      s = OwnSync(
        pushed: s.pushed + again.pushed,
        pulled: s.pulled + again.pulled,
        removed: s.removed + again.removed,
      );
    }
    // A forget that arrived here can make rows leave the core. Their sealed
    // files are no longer part of the library, even when this device first
    // wrote them.
    await _sweepFiles();
    await refresh();
    if (unreadableUpload case final e?) throw e;
    return s;
  }

  Future<int> _hostedObjectSyncOnce() async {
    Object? unreadableUpload;
    var largeWaiting = false;
    for (final job in await core.libraryHostedUploads()) {
      for (final name in job.chunks) {
        final Uint8List bytes;
        try {
          bytes = await files.read(name, 0, 0);
        } on Object {
          // A pulled item can name ciphertext another device already
          // uploaded. The server ledger, not local possession, is object
          // completion evidence; the core still authenticates those bytes if
          // they are ever downloaded for use.
          await core.libraryHostedCompletePresent(job.itemId, name);
          continue;
        }
        try {
          await core.libraryHostedPut(job.itemId, name, bytes, await device.unmetered());
        } on Failure catch (e) {
          if (e.kind != FailureKind.invalidShelf) rethrow;
          if (e.code == 'large_upload_waits') {
            largeWaiting = true;
            break;
          }
          if (e.code != 'unreadable') rethrow;
          unreadableUpload ??= e;
        }
      }
    }
    final committed = await core.libraryHostedCommitUploads();
    hostedLargeUploadsWaiting = largeWaiting;
    if (unreadableUpload case final e?) throw e;
    return committed;
  }

  /// One hosted object-upload pass. The core owns the manifest, signing,
  /// exact retry and commit decisions; this only reads the sealed chunk
  /// files it names and carries their ciphertext bytes back to it. A chunk
  /// another device holds is left queued, as in `own` sync.
  Future<int> hostedObjectSync() async {
    final before = _hostedTurn;
    final turn = Completer<void>();
    _hostedTurn = turn.future;
    await before;
    try {
      return await _hostedObjectSyncOnce();
    } finally {
      turn.complete();
    }
  }

  /// One serialized hosted pass: object bytes first, because the server
  /// admits an item metadata record only after the manifest that record names
  /// is committed; then collection/item metadata in the core's dependency
  /// order. Object bytes never interleave with another hosted operation. The
  /// answer is complete only when no upload work remains queued afterward.
  Future<({LibraryMetadataSync metadata, int objects, bool complete})> hostedSync() async {
    final before = _hostedTurn;
    final turn = Completer<void>();
    _hostedTurn = turn.future;
    await before;
    try {
      var objects = 0;
      var metadata = const LibraryMetadataSync(pulled: 0, pushed: 0, conflicts: 0);
      var uploadIncomplete = false;
      try {
        objects = await _hostedObjectSyncOnce();
        metadata = await core.librarySyncMetadata();
      } on Failure catch (e) {
        // The core uses this stable answer when a dirty synced item is
        // still waiting for ciphertext pieces this device does not hold.
        // That is pending work, not a server malfunction or a successful
        // up-to-date pass.
        if (e.kind != FailureKind.server || e.code != 'upload_incomplete') rethrow;
        uploadIncomplete = true;
      }
      final remaining = uploadIncomplete ? null : await core.libraryHostedUploads();
      final complete = !uploadIncomplete && remaining != null && remaining.isEmpty;
      return (metadata: metadata, objects: objects, complete: complete);
    } finally {
      // A server rejection may have reconciled registration inside the core
      // even though the pass itself failed. Keep the screen's cached sign-in
      // state with the vault without masking the pass's own result.
      try {
        await _readHosted();
      } on Object {
        // Local cache reconciliation is not evidence about the hosted pass.
      }
      await _readHostedUsageQuiet();
      turn.complete();
    }
  }

  /// Downloads one hosted sealed chunk the core names, writes it by that
  /// name, then lets the core authenticate the bytes actually read back.
  Future<void> hostedChunkDownload(String itemId, String name) async {
    final before = _hostedTurn;
    final turn = Completer<void>();
    _hostedTurn = turn.future;
    await before;
    try {
      final downloaded = await core.libraryHostedDownload(itemId, name);
      await files.put(name, downloaded);
      final stored = await files.read(name, 0, 0);
      await core.libraryHostedDownloaded(itemId, name, stored);
    } finally {
      turn.complete();
    }
  }

  /// Reads the hosted sign-in/registration state the encrypted vault holds.
  Future<void> _readHosted() async {
    final email = await core.signedInEmail();
    final registration = await core.libraryDeviceRegistration();
    final inactiveUsage = email == null || registration?.registered != true;
    if (email == hostedEmail && registration == hostedRegistration) {
      if (inactiveUsage && (hostedUsage != null || hostedUsageUnavailable)) {
        hostedUsage = null;
        hostedUsageUnavailable = false;
        notifyListeners();
      }
      return;
    }
    hostedEmail = email;
    hostedRegistration = registration;
    if (!hostedActive) {
      hostedUsage = null;
      hostedUsageUnavailable = false;
    }
    notifyListeners();
  }

  /// Refreshes the server-maintained synced-storage gauge without letting a
  /// read failure masquerade as a successful hosted sync or as current usage.
  Future<void> _readHostedUsageQuiet() async {
    if (!hostedActive) {
      if (hostedUsage != null || hostedUsageUnavailable) {
        hostedUsage = null;
        hostedUsageUnavailable = false;
        notifyListeners();
      }
      return;
    }
    try {
      final next = await core.libraryHostedUsage();
      if (hostedUsage != next || hostedUsageUnavailable) {
        hostedUsage = next;
        hostedUsageUnavailable = false;
        notifyListeners();
      }
    } on Object {
      if (hostedUsage != null || !hostedUsageUnavailable) {
        hostedUsage = null;
        hostedUsageUnavailable = true;
        notifyListeners();
      }
    }
  }

  /// Completes this device's durable registration when its exact first send
  /// is still owed. Returns false before sign-in or before a first label.
  Future<bool> _ensureHostedRegistered([String? firstLabel]) async {
    final email = await core.signedInEmail();
    var registration = await core.libraryDeviceRegistration();
    if (email != null && registration == null && firstLabel != null) {
      await core.libraryRegisterDevice(firstLabel);
      registration = await core.libraryDeviceRegistration();
    }
    if (email == null || registration == null) {
      await _readHosted();
      return false;
    }
    if (!registration.registered) {
      // The core reuses the first id/ciphertext byte-for-byte; calling this
      // after a lost answer never creates a second device generation.
      await core.libraryRegisterDevice(registration.label);
      registration = await core.libraryDeviceRegistration();
    }
    final active = email == hostedEmail && registration == hostedRegistration;
    hostedEmail = email;
    hostedRegistration = registration;
    if (!active) notifyListeners();
    return registration?.registered == true;
  }

  /// Replaces the portable endpoint before pairing. The core abandons any
  /// unfinished exact claim locally; committing that vault write first keeps a
  /// browser restart from resurrecting it against the corrected endpoint.
  Future<String> replaceUnpairedPortableEndpoint(String endpoint) async {
    final canonical = await core.libraryReplaceUnpairedPortableEndpoint(endpoint);
    await flushVault?.call();
    return canonical;
  }

  /// Claims portable endpoint access for this vault. Pairing writes no
  /// key-sealed content and is therefore deliberately separate from first
  /// encrypted device registration.
  Future<void> pairPortable(String pairingSecret) async {
    if (await core.signedInEmail() == null) {
      await core.libraryPreparePortablePairing(pairingSecret);
      await flushVault?.call();
      await core.libraryFinishPortablePairing(pairingSecret);
    }
    await _readHosted();
  }

  /// Finishes the credential-bound encrypted device registration. The core
  /// reuses the first durable ciphertext byte-for-byte after an interruption.
  Future<void> finishPortableRegistration(String label) async {
    try {
      if (!await _ensureHostedRegistered(label)) {
        throw StateError('portable device is not ready');
      }
    } on Object {
      // Pairing can already have succeeded when key-bound registration fails.
      // Keep the signed-in/pending state visible rather than misrepresenting
      // the exact retry as an unpaired first attempt.
      await _readHosted();
      rethrow;
    }
    await _readHosted();
    unawaited(_hostedQuiet());
  }

  /// Reads this account's device inventory through the core. Labels are
  /// opened locally from ciphertext; the server never sees them clear. The
  /// core may reconcile this vault's registration while reading (a rename
  /// elsewhere, or retirement of a revoked id), so the workspace state is
  /// read back before the rows are published.
  Future<List<LibraryDevice>> hostedDevices() async {
    final devices = await core.libraryDevices();
    await _readHosted();
    return devices;
  }

  /// Renames one active hosted device. The core owns label rules,
  /// ciphertext, exact retry and this vault's current-device consistency.
  Future<void> renameHostedDevice(String deviceId, String label) async {
    await core.libraryRenameDevice(deviceId, label);
    await _ensureHostedRegistered();
  }

  /// Revokes another hosted device's current registration. This is access
  /// housekeeping, not key replacement or remote erasure.
  Future<void> revokeHostedDevice(String deviceId) async {
    await core.libraryRevokeDevice(deviceId);
  }

  /// Counts what safe sign-out confirmation must distinguish. The core owns
  /// the local truth; nothing in the confirmation decides deletion.
  Future<LibrarySignOutSummary> hostedSignOutSummary() => core.librarySignOutSummary();

  /// Ends only this hosted sign-in. The encrypted library, its device
  /// registration and any owed sync work stay on this device.
  Future<void> hostedSignOut() async {
    await core.librarySignOut();
    hostedUsage = null;
    hostedUsageUnavailable = false;
    await _readHosted();
  }

  /// Erases the hosted account and every library byte this app can reach on
  /// this device. The core wipes the vault and adopts a fresh random library
  /// key before this returns or reports post-commit incomplete cleanup. This
  /// workspace then persists that fresh key and uses ordinary orphan-file
  /// maintenance to remove every sealed chunk file; because the vault's file
  /// list is empty, every remaining file is orphan ciphertext. A pre-commit
  /// refusal or uncertain network effect is rethrown with nothing forgotten.
  Future<HostedEraseResult> eraseHostedAccount() async {
    var serverFinished = true;
    try {
      await core.libraryEraseAccount();
    } on Failure catch (e) {
      if (e.kind != FailureKind.rejected || e.code != 'delete_incomplete') rethrow;
      serverFinished = false;
    }

    var deviceFinished = true;
    try {
      final code = await core.recoveryCode();
      await saveLibraryKey(await core.recoveryKeyBytes(code));
    } on Object {
      deviceFinished = false;
    }
    try {
      await _sweepFiles();
    } on Object {
      deviceFinished = false;
    }

    // Opened plaintext and decrypted thumbnails are process state too. Drop
    // every cached piece before the empty shelf is published.
    _thumbs.clear();
    _pieces.clear();
    _opened.clear();
    adding.value = null;
    hostedLargeUploadsWaiting = false;
    try {
      await _readHosted();
      await refresh();
    } on Object {
      items = const [];
      collections = const [];
      usage = null;
      settings = null;
      own = null;
      proposals = const [];
      hostedEmail = null;
      hostedRegistration = null;
      hostedUsage = null;
      hostedUsageUnavailable = false;
      notifyListeners();
    }
    // Post-commit server erasure is never allowed to masquerade as device
    // completion when local rows, auth state or registration evidence survived
    // a partial store failure.
    if (items.isNotEmpty ||
        collections.isNotEmpty ||
        hostedEmail != null ||
        hostedRegistration != null) {
      deviceFinished = false;
    }
    try {
      if ((await core.deleted()).isNotEmpty ||
          (await core.files()).isNotEmpty ||
          (await files.names()).isNotEmpty) {
        deviceFinished = false;
      }
    } on Object {
      deviceFinished = false;
    }
    return HostedEraseResult(serverFinished: serverFinished, deviceFinished: deviceFinished);
  }

  /// Starts the emailed sign-in code for Library's own account.
  Future<void> requestHostedCode(String email) => core.requestCode(email);

  /// Verifies the code and registers this device with its first label. If
  /// registration fails after sign-in, the screen can finish that exact
  /// durable registration without making the person sign in again.
  Future<void> activateHosted(String email, String code, String label) async {
    try {
      await core.verifyCode(email, code);
      final existing = await core.libraryDeviceRegistration();
      await core.libraryRegisterDevice(existing?.label ?? label);
    } finally {
      await _readHosted();
    }
    unawaited(_hostedQuiet());
  }

  /// Finishes registration after activation was interrupted. The core owns
  /// the label's immutability and the exact ciphertext retry.
  Future<void> finishHostedRegistration([String? firstLabel]) async {
    if (!await _ensureHostedRegistered(firstLabel)) {
      throw StateError('hosted device is not ready');
    }
    unawaited(_hostedQuiet());
  }

  /// A manual hosted pass whose error the screen may show.
  Future<({LibraryMetadataSync metadata, int objects, bool complete})> hostedSyncNow() async {
    if (!await _ensureHostedRegistered()) {
      throw StateError('hosted device is not ready');
    }
    final result = await hostedSync();
    await refresh();
    return result;
  }

  /// Hosted sync in the background, coalesced. Registration uses the
  /// vault's durable exact ciphertext first; server evidence, not merely
  /// the presence of that row, lets object/metadata sync start.
  Future<void> _hostedQuiet() {
    _hostedWanted++;
    if (_hostedLooping) return Future<void>.value();
    _hostedLooping = true;
    unawaited(() async {
      try {
        while (_hostedWanted > 0) {
          _hostedWanted = 0;
          try {
            if (await _ensureHostedRegistered()) {
              final pass = await hostedSync();
              final metadata = pass.metadata;
              if (metadata.pulled + metadata.pushed + metadata.conflicts + pass.objects > 0) {
                await refresh();
              }
            }
          } on Object {
            // Offline, a revoked/expired session and server refusals all
            // keep their durable work for the next pass.
          }
        }
      } finally {
        _hostedLooping = false;
        if (_hostedWanted > 0) unawaited(_hostedQuiet());
      }
    }());
    return Future<void>.value();
  }

  /// The app's background sync, coalesced across hosted and own storage.
  /// Connectivity return, foreground resume and the periodic trigger use this;
  /// manual buttons surface their own errors instead.
  Future<void> sync() => _syncQuiet();

  /// Sync in the background, coalesced: a failure only means the next pass
  /// tries again — opening the app, adding a file, moving an item. Manual
  /// buttons surface their errors instead.
  Future<void> _syncQuiet() {
    unawaited(_hostedQuiet());
    _ownWanted++;
    if (_ownLooping) return Future<void>.value();
    _ownLooping = true;
    unawaited(() async {
      try {
        while (_ownWanted > 0) {
          // Every pass starts after the latest mutation: one pass covers
          // every change that asked while an earlier one was running.
          _ownWanted = 0;
          var enabled = false;
          try {
            enabled = await core.ownSite() != null;
          } on Object {
            // A store error is retried when the next change asks.
          }
          if (!enabled) continue;
          try {
            await ownSync();
          } on Object {
            // Can't reach it right now: tombs, uploads and pulls keep.
          }
        }
      } finally {
        _ownLooping = false;
        // A change can land after the loop's last check but before the
        // flag drops. Don't erase that signal: run one more pass.
        if (_ownWanted > 0) unawaited(_syncQuiet());
      }
    }());
    return Future<void>.value();
  }

  /// Where an item is kept. Moving to `own` queues its chunks for the
  /// person's server; taking any remote item back first brings every piece
  /// home. For `own`, telling the server to forget is the next pass's write.
  Future<ShelfItem> setPlace(ShelfItem item, String place) async {
    if (place == 'device' && item.place != 'device') await _download(item);
    final done = await core.setPlace(item.id, place);
    unawaited(_syncQuiet());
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
    unawaited(_syncQuiet());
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
      unawaited(_syncQuiet());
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
    unawaited(_syncQuiet());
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
    unawaited(_syncQuiet());
    await refresh();
    return p;
  }

  /// What became of each decided suggestion, newest first.
  @override
  Future<List<AgentProposal>> agentLog() => core.agentLog(200);
}
