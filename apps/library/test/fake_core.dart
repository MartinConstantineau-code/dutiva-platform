// An in-memory stand-in for the core, for widget tests only: enough of
// the shelf's behaviour to drive every screen. Sealing is the identity
// here; the real sealing, the kinds and every rule are the core's, tested
// in Rust (`shelf.rs`, `shelf_crypt.rs`).

import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:dutiva_assistant/stand_in.dart';
import 'package:dutiva_library/core_port.dart';
import 'package:dutiva_library/device_state.dart';
import 'package:dutiva_library/files.dart';

const chunk = 16;

class _Rec {
  _Rec(this.item);
  ShelfItem item;
}

class FakeCore implements CorePort {
  /// Whether this build repacks images (a device's; a browser's doesn't),
  /// and the person's answer about PNGs.
  var canTransform = false;
  var pngPixels = false;
  var largeUploadsOnMetered = false;

  /// The items read whole through the core (transformed ones).
  final originals = <String>[];

  /// Recompaction: the chunks tried, and those reported kept. The core's
  /// rule is mirrored only as far as the tests need: all three conditions,
  /// two minutes idle, each piece tried once; a "rewrite" is the same bytes.
  final tried = <String>{};
  final keptAfterRecompaction = <String>[];
  final durableRecompactions = <String, Uint8List>{};
  var hostedJobs = <LibraryHostedUpload>[];
  final hostedLargeItems = <String>{};
  final hostedPuts = <String, Uint8List>{};
  final hostedObjects = <String, Uint8List>{};
  final hostedDownloaded = <String, Uint8List>{};
  var hostedCommits = 0;
  var hostedMetadataSyncs = 0;
  final hostedCalls = <String>[];
  final requestedCodes = <String>[];
  final portablePairingCalls = <String>[];
  final portablePairingSteps = <String>[];
  final portableEndpointReplacements = <String>[];
  Object? portablePairingFailure;
  final hostedDeviceRows = <LibraryDevice>[];
  final renameCalls = <(String, String)>[];
  final revokeCalls = <String>[];
  var revokeFailures = 0;
  Object? hostedDevicesFailure;
  Object? hostedSyncFailure;
  var hostedUsageStoredBytes = 0;
  var hostedUsageMetadataBytes = 0;
  var hostedUsageAllowanceBytes = 5000000000;
  Object? hostedUsageFailure;
  final hostedUsageCalls = <String>[];
  var backupPartSize = 8 * 1024 * 1024;
  BackupJob? backupJobValue;
  final backupInfos = <BackupInfo>[];
  final backupCancelled = <String>[];
  var backupSweeps = 0;
  var backupSweepFails = false;
  var backupListFails = false;
  var backupVaultWaits = false;
  var backupVaultFails = false;
  final backupVaultRelease = Completer<void>();
  final backupVaultPuts = <int>[];
  final backupFilePuts = <String, Uint8List>{};
  String? email;
  String? deviceLabel;
  String? currentDeviceServerLabel;
  var currentDeviceRevoked = false;
  var deviceRegistered = false;
  var registrationCalls = 0;
  var registrationFailures = 0;
  String? registrationRefusal;
  final signOutCalls = <String?>[];
  var signOutFailures = 0;
  var eraseCalls = 0;
  var eraseFailures = 0;
  String? eraseRefusal;
  String? eraseInvalid;
  var eraseIncomplete = false;
  final _items = <String, _Rec>{};
  final _imports = <String, (String, String, String, int, BytesBuilder)>{};
  final _collections = <String, String>{};
  final _members = <String, Set<String>>{};
  final leftOffs = <String, (String, double)>{};
  var _n = 0;
  var _now = DateTime.utc(2026, 11, 24, 12);

  String _stamp() => (_now = _now.add(const Duration(minutes: 1))).toIso8601String();

  static (String, String, bool) _sniff(Uint8List b) {
    String s(int n) => latin1.decode(b.sublist(0, b.length < n ? b.length : n));
    if (s(5) == '%PDF-') return ('document', 'application/pdf', true);
    if (s(4) == 'PK\x03\x04' && s(60).contains('application/epub+zip')) {
      return ('book', 'application/epub+zip', true);
    }
    if (b.length > 8 && s(8).endsWith('PNG\r\n\x1a\n')) return ('image', 'image/png', true);
    if (b.length > 3 && b[0] == 0xff && b[1] == 0xd8 && b[2] == 0xff) {
      return ('image', 'image/jpeg', true);
    }
    if (b.length > 8 && s(8).substring(4) == 'ftyp') return ('video', 'video/mp4', true);
    if (b.contains(0)) return ('other', 'application/octet-stream', false);
    return ('document', 'text/plain', true);
  }

  ShelfItem _withCollections(ShelfItem i) => ShelfItem(
    id: i.id,
    kind: i.kind,
    mime: i.mime,
    playable: i.playable,
    title: i.title,
    fileName: i.fileName,
    size: i.size,
    place: i.place,
    format: 2,
    transform: i.transform,
    tags: i.tags,
    notes: i.notes,
    author: i.author,
    pages: i.pages,
    leftOff: switch (leftOffs[i.id]) {
      (final l, final f) => ShelfPosition(locator: l, fraction: f, at: i.updatedAt),
      null => null,
    },
    hasThumbnail: false,
    collections: [
      for (final e in _members.entries)
        if (e.value.contains(i.id)) e.key,
    ],
    addedAt: i.addedAt,
    updatedAt: i.updatedAt,
    deletedAt: i.deletedAt,
    purgeAt: i.purgeAt,
  );

  ShelfItem _copy(
    ShelfItem i, {
    String? title,
    List<String>? tags,
    String? notes,
    String? author,
    String? place,
    String? deletedAt,
    bool clearDeleted = false,
  }) => ShelfItem(
    id: i.id,
    kind: i.kind,
    mime: i.mime,
    playable: i.playable,
    title: title ?? i.title,
    fileName: i.fileName,
    size: i.size,
    place: place ?? i.place,
    format: 2,
    transform: i.transform,
    tags: tags ?? i.tags,
    notes: notes ?? i.notes,
    author: author ?? i.author,
    pages: i.pages,
    hasThumbnail: false,
    collections: const [],
    addedAt: i.addedAt,
    updatedAt: _stamp(),
    deletedAt: clearDeleted ? null : deletedAt ?? i.deletedAt,
    purgeAt: clearDeleted
        ? null
        : (deletedAt ?? i.deletedAt) == null
        ? null
        : DateTime.parse(deletedAt ?? i.deletedAt!).add(const Duration(days: 30)).toIso8601String(),
  );

  Never _refuse(String code) => throw Failure(kind: FailureKind.invalidShelf, code: code);

  // The key flow's shape only; its cryptography is the core's. These codes
  // are deliberately unlike the real prefixes so tests never mistake the fake
  // for a proof of the format.
  static const fakeRecoveryCode = 'FAKE-RECOVERY';
  static const fakeInvitation = 'FAKE-INVITATION';
  static const fakeOffer = 'FAKE-OFFER';
  var keyAdoptions = 0;

  bool get _libraryEmpty => _items.isEmpty && _collections.isEmpty;

  @override
  Future<BackupJob> backupBegin() async {
    if (site == null) throw const Failure(kind: FailureKind.rejected, code: 'not_set');
    if (backupJobValue != null) return backupJobValue!;
    final job = BackupJob(
      id: 'b-test',
      createdAt: _stamp(),
      files: await files(),
      vaultLen: 128,
      vaultParts: 1,
      uploadedParts: 0,
      partSize: backupPartSize,
    );
    backupJobValue = job;
    return job;
  }

  @override
  Future<BackupJob?> backupJob() async => backupJobValue;

  BackupJob _advanceBackup() {
    final current = backupJobValue ?? _refuse('not_found');
    final next = BackupJob(
      id: current.id,
      createdAt: current.createdAt,
      files: current.files,
      vaultLen: current.vaultLen,
      vaultParts: current.vaultParts,
      uploadedParts: current.uploadedParts + 1,
      partSize: current.partSize,
    );
    backupJobValue = next;
    return next;
  }

  @override
  Future<BackupJob> backupPutVaultPart(int index) async {
    if (backupVaultWaits) await backupVaultRelease.future;
    if (backupVaultFails) throw const Failure(kind: FailureKind.offline, code: '');
    backupVaultPuts.add(index);
    return _advanceBackup();
  }

  @override
  Future<BackupJob> backupPutFilePart(String name, int index, int count, Uint8List bytes) async {
    backupFilePuts['$name/$index'] = Uint8List.fromList(bytes);
    return _advanceBackup();
  }

  @override
  Future<void> backupCancel() async {
    if (backupJobValue == null) _refuse('not_found');
    backupCancelled.add(backupJobValue!.id);
    backupJobValue = null;
  }

  @override
  Future<int> backupSweep() async {
    backupSweeps += 1;
    if (backupSweepFails) _refuse('offline');
    return 0;
  }

  @override
  Future<BackupInfo> backupFinish() async {
    final job = backupJobValue ?? _refuse('not_found');
    final info = BackupInfo(
      id: job.id,
      createdAt: _stamp(),
      files: job.files.length,
      bytes: job.vaultLen,
    );
    backupInfos.add(info);
    backupJobValue = null;
    return info;
  }

  @override
  Future<List<BackupInfo>> backupList() async {
    if (backupListFails) throw const Failure(kind: FailureKind.offline, code: '');
    return backupInfos;
  }

  @override
  Future<BackupManifest> backupManifest(String id) async => BackupManifest(
    v: 1,
    createdAt: _stamp(),
    storeKey: 'library-v1',
    scrubbed: const [],
    vault: const BackupPayload(len: 1, parts: []),
    files: const [],
  );

  @override
  Future<Uint8List> backupRestoreVault(String id) async => Uint8List(1);

  @override
  Future<Uint8List> backupRestoreFilePart(String id, String name, int index) async => Uint8List(1);

  @override
  Future<void> backupValidateFilePart(String id, String name, int index, Uint8List bytes) async {}

  @override
  Future<void> requestCode(String address) async {
    if (!address.contains('@')) {
      throw const Failure(kind: FailureKind.rejected, code: 'bad_email');
    }
    requestedCodes.add(address);
  }

  @override
  Future<void> verifyCode(String address, String code) async {
    if (code != '123456') {
      throw const Failure(kind: FailureKind.rejected, code: 'bad_code');
    }
    email = address;
  }

  @override
  Future<String?> signedInEmail() async => email;

  @override
  Future<void> libraryPairPortable(String pairingSecret) async {
    await libraryPreparePortablePairing(pairingSecret);
    await libraryFinishPortablePairing(pairingSecret);
  }

  @override
  Future<String> libraryReplaceUnpairedPortableEndpoint(String endpointUrl) async {
    if (email != null) _refuse('already_signed_in');
    final trimmed = endpointUrl.trim();
    final loopbackHttp =
        trimmed.startsWith('http://localhost') || trimmed.startsWith('http://127.0.0.1');
    if (trimmed.isEmpty ||
        !(trimmed.startsWith('https://') || trimmed.startsWith('http://')) ||
        (trimmed.startsWith('http://') && !loopbackHttp)) {
      throw const Failure(kind: FailureKind.rejected, code: 'bad_endpoint');
    }
    portableEndpointReplacements.add(trimmed);
    return trimmed;
  }

  @override
  Future<void> libraryPreparePortablePairing(String pairingSecret) async {
    portablePairingCalls.add(pairingSecret);
    portablePairingSteps.add('prepare');
    if (portablePairingFailure case final failure?) throw failure;
    if (!pairingSecret.startsWith('DLP1-')) {
      throw const Failure(kind: FailureKind.rejected, code: 'invalid_pairing');
    }
  }

  @override
  Future<void> libraryFinishPortablePairing(String pairingSecret) async {
    portablePairingSteps.add('finish');
    final recovering = deviceLabel != null;
    email = 'portable-endpoint';
    if (recovering) {
      // The real core retires only the local registration identity when a
      // signed-out vault pairs replacement endpoint access. Sync state stays.
      deviceLabel = null;
      deviceRegistered = false;
      currentDeviceServerLabel = null;
    }
  }

  @override
  Future<String> libraryRegisterDevice(String label) async {
    if (email == null) throw const Failure(kind: FailureKind.signedOut, code: '');
    if (deviceLabel != null && deviceLabel != label) _refuse('device_conflict');
    deviceLabel ??= label;
    registrationCalls++;
    if (registrationRefusal case final code?) _refuse(code);
    if (registrationFailures > 0) {
      registrationFailures--;
      throw const Failure(kind: FailureKind.offline, code: '');
    }
    deviceRegistered = true;
    currentDeviceServerLabel = deviceLabel;
    currentDeviceRevoked = false;
    return 'device-1';
  }

  @override
  Future<void> libraryRenameDevice(String deviceId, String label) async {
    if (email == null) throw const Failure(kind: FailureKind.signedOut, code: '');
    if (!deviceRegistered) {
      throw const Failure(kind: FailureKind.server, code: 'device_not_registered');
    }
    if (label.trim().isEmpty) _refuse('bad_label');
    renameCalls.add((deviceId, label.trim()));
    var found = false;
    if (deviceId == 'device-1') {
      deviceLabel = label.trim();
      currentDeviceServerLabel = deviceLabel;
      found = true;
    }
    for (var i = 0; i < hostedDeviceRows.length; i++) {
      final row = hostedDeviceRows[i];
      if (row.id != deviceId) continue;
      if (row.revoked) {
        throw const Failure(kind: FailureKind.rejected, code: 'device_revoked');
      }
      hostedDeviceRows[i] = LibraryDevice(
        id: row.id,
        label: label.trim(),
        registeredAt: row.registeredAt,
        revoked: row.revoked,
      );
      found = true;
    }
    if (!found) _refuse('invalid_device');
  }

  @override
  Future<void> libraryRevokeDevice(String deviceId) async {
    if (email == null) throw const Failure(kind: FailureKind.signedOut, code: '');
    if (!deviceRegistered) {
      throw const Failure(kind: FailureKind.server, code: 'device_not_registered');
    }
    if (deviceId == 'device-1') _refuse('invalid_device');
    revokeCalls.add(deviceId);
    if (revokeFailures > 0) {
      revokeFailures--;
      throw const Failure(kind: FailureKind.offline, code: '');
    }
    for (var i = 0; i < hostedDeviceRows.length; i++) {
      final row = hostedDeviceRows[i];
      if (row.id != deviceId) continue;
      if (row.revoked) {
        throw const Failure(kind: FailureKind.rejected, code: 'device_revoked');
      }
      hostedDeviceRows[i] = LibraryDevice(
        id: row.id,
        label: row.label,
        registeredAt: row.registeredAt,
        revoked: true,
      );
      return;
    }
    _refuse('invalid_device');
  }

  @override
  Future<LibraryDeviceRegistration?> libraryDeviceRegistration() async {
    final label = deviceLabel;
    if (label == null) return null;
    return LibraryDeviceRegistration(id: 'device-1', label: label, registered: deviceRegistered);
  }

  @override
  Future<List<LibraryDevice>> libraryDevices() async {
    if (hostedDevicesFailure case final failure?) throw failure;
    if (email == null) throw const Failure(kind: FailureKind.signedOut, code: '');
    final rows = [
      if (currentDeviceServerLabel case final label?)
        LibraryDevice(
          id: 'device-1',
          label: label,
          registeredAt: '2026-12-18T00:00:00Z',
          revoked: currentDeviceRevoked,
        ),
      ...hostedDeviceRows,
    ];
    if (currentDeviceRevoked) {
      // The real core reconciles authoritative inventory before returning it:
      // a revoked id can never be registered again, so the local triplet is
      // retired and a later activation creates a replacement identity.
      deviceRegistered = false;
      deviceLabel = null;
    }
    return rows;
  }

  @override
  Future<LibraryHostedUsage> libraryHostedUsage() async {
    hostedUsageCalls.add('usage');
    if (hostedUsageFailure case final failure?) throw failure;
    if (email == null) throw const Failure(kind: FailureKind.signedOut, code: '');
    if (!deviceRegistered) throw const Failure(kind: FailureKind.server, code: 'bad_response');
    return LibraryHostedUsage(
      allowanceBytes: hostedUsageAllowanceBytes,
      storedBytes: hostedUsageStoredBytes,
      metadataBytes: hostedUsageMetadataBytes,
      updatedAt: '2026-12-19T00:00:00Z',
    );
  }

  @override
  Future<LibrarySignOutSummary> librarySignOutSummary() async {
    var device = 0;
    var own = 0;
    var synced = 0;
    for (final rec in _items.values) {
      switch (rec.item.place) {
        case 'device':
          device++;
        case 'own':
          own++;
        case 'synced':
          synced++;
      }
    }
    return LibrarySignOutSummary(
      deviceItems: device,
      ownItems: own,
      syncedItems: synced,
      waitingWork: hostedJobs.length,
    );
  }

  @override
  Future<void> librarySignOut() async {
    signOutCalls.add(email);
    if (signOutFailures > 0) {
      signOutFailures--;
      throw const Failure(kind: FailureKind.offline, code: '');
    }
    email = null;
  }

  @override
  Future<void> libraryEraseAccount() async {
    eraseCalls++;
    if (eraseRefusal case final code?) {
      throw Failure(kind: FailureKind.rejected, code: code);
    }
    if (eraseInvalid case final code?) {
      throw Failure(kind: FailureKind.invalidShelf, code: code);
    }
    if (eraseFailures > 0) {
      eraseFailures--;
      throw const Failure(kind: FailureKind.offline, code: '');
    }
    if (email == null) throw const Failure(kind: FailureKind.signedOut, code: '');
    _items.clear();
    _collections.clear();
    _members.clear();
    _words.clear();
    leftOffs.clear();
    hostedJobs = const [];
    hostedPuts.clear();
    hostedObjects.clear();
    hostedDownloaded.clear();
    email = null;
    deviceLabel = null;
    deviceRegistered = false;
    if (eraseIncomplete) {
      throw const Failure(kind: FailureKind.rejected, code: 'delete_incomplete');
    }
  }

  @override
  Future<String> recoveryCode() async => fakeRecoveryCode;

  @override
  Future<Uint8List> recoveryKeyBytes(String code) async {
    if (code != fakeRecoveryCode) _refuse('bad_code');
    return Uint8List(32)..fillRange(0, 32, 9);
  }

  @override
  Future<void> adoptRecoveryCode(String code) async {
    await recoveryKeyBytes(code);
    if (!_libraryEmpty) _refuse('not_empty');
    keyAdoptions++;
  }

  @override
  Future<String> transferBegin() async {
    if (!_libraryEmpty) _refuse('not_empty');
    return fakeInvitation;
  }

  @override
  Future<String> transferOffer(String invitation) async {
    if (invitation != fakeInvitation) _refuse('bad_code');
    return fakeOffer;
  }

  @override
  Future<void> transferAccept(String offer) async {
    if (offer != fakeOffer) _refuse('bad_transfer');
    if (!_libraryEmpty) _refuse('not_empty');
    keyAdoptions++;
  }

  @override
  Future<ShelfImport> importBegin(String fileName, int size, Uint8List head) async {
    if (size == 0) _refuse('empty_file');
    final (kind, mime, _) = _sniff(head);
    final id = 'item-${++_n}';
    _imports[id] = (fileName, kind, mime, size, BytesBuilder());
    return ShelfImport(
      id: id,
      kind: kind,
      mime: mime,
      slices: (size + chunk - 1) ~/ chunk,
      sliceSize: chunk,
    );
  }

  static String pieceName(String id, int index) => '$id-$index.piece';

  @override
  Future<List<ShelfFile>> importChunk(String id, int index, Uint8List plain) async {
    final im = _imports[id] ?? _refuse('no_import');
    im.$5.add(plain);
    return [ShelfFile(name: pieceName(id, index), bytes: plain)];
  }

  @override
  Future<List<ShelfFile>> importFlush(String id) async {
    if (_imports[id] == null) _refuse('no_import');
    return const [];
  }

  @override
  Future<ShelfItem> importFinish(String id) async {
    final (name, kind, mime, size, bytes) = _imports.remove(id) ?? _refuse('no_import');
    final playable = _sniff(bytes.toBytes()).$3;
    final dot = name.lastIndexOf('.');
    final at = _stamp();
    final item = ShelfItem(
      id: id,
      kind: kind,
      mime: mime,
      playable: playable,
      title: dot > 0 ? name.substring(0, dot) : name,
      fileName: name,
      size: size,
      place: site?.byDefault ?? false ? 'own' : 'device',
      format: 2,
      transform: canTransform && mime == 'image/jpeg' ? 'jpeg_jxl' : 'none',
      tags: const [],
      notes: '',
      hasThumbnail: false,
      collections: const [],
      addedAt: at,
      updatedAt: at,
    );
    _items[id] = _Rec(item);
    _words[id] = utf8.decode(bytes.toBytes(), allowMalformed: true);
    return _withCollections(item);
  }

  final _words = <String, String>{};

  @override
  Future<void> importCancel(String id) async => _imports.remove(id);

  List<ShelfPiece> _piecesOf(ShelfItem i) => [
    for (var n = 0; n * chunk < i.size.toInt(); n++)
      ShelfPiece(
        file: pieceName(i.id, n),
        offset: 0,
        length: min(chunk, i.size.toInt() - n * chunk),
        plain: min(chunk, i.size.toInt() - n * chunk),
      ),
  ];

  @override
  Future<List<ShelfPiece>> pieces(String id) async =>
      _piecesOf(_items[id]?.item ?? _refuse('not_found'));

  @override
  Future<Uint8List> openPiece(String id, int index, Uint8List sealed) async => sealed;

  @override
  Future<List<String>> files() async => [
    for (final r in _items.values)
      for (final p in _piecesOf(r.item)) p.file,
  ];

  @override
  Future<List<String>> recompactDue(bool charging, bool unmetered, int idleSecs) async {
    if (!(charging && unmetered && idleSecs >= 120)) return const [];
    final names = await files();
    return names.where((n) => !tried.contains(n)).take(8).toList();
  }

  @override
  Future<ShelfFile?> recompactChunk(String name, Uint8List sealed) async {
    tried.add(name);
    if (sealed.isEmpty) {
      final repair = durableRecompactions[name];
      if (repair == null) throw StateError('unreadable');
      return ShelfFile(name: name, bytes: repair);
    }
    return ShelfFile(name: name, bytes: sealed);
  }

  @override
  Future<void> recompactKept(String name) async => keptAfterRecompaction.add(name);

  @override
  Future<Uint8List> original(String id, Uint8List stored) async {
    originals.add(id);
    return stored;
  }

  @override
  Future<ShelfSettings> settings() async => ShelfSettings(
    canTransform: canTransform,
    pngPixels: pngPixels,
    largeUploadsOnMetered: largeUploadsOnMetered,
  );

  @override
  Future<ShelfSettings> setPngPixels(bool agreed) async {
    pngPixels = agreed;
    return settings();
  }

  @override
  Future<ShelfSettings> setLargeUploadsOnMetered(bool allowed) async {
    largeUploadsOnMetered = allowed;
    return settings();
  }

  @override
  Future<List<ShelfChapter>> bookChapters(Uint8List bytes) async => const [
    ShelfChapter(title: 'Arrival', text: 'Arrival\n\nThe ferry came in at dawn.'),
    ShelfChapter(title: 'Lighthouse', text: 'Lighthouse\n\nA keeper named Odile.'),
  ];

  // Streaming is the core's; the fake has none, so the whole copy plays.
  @override
  Future<ShelfBox?> mp4Box(Uint8List head) async => null;

  @override
  Future<ShelfStream> streamOpen(String id, Uint8List moov) async => _refuse('not_streamable');

  @override
  Future<ShelfFragment> streamFragment(String id, int index) async => _refuse('no_stream');

  @override
  Future<void> streamClose(String id) async {}

  List<ShelfItem> get _live => [
    for (final r in _items.values)
      if (r.item.deletedAt == null) _withCollections(r.item),
  ];

  @override
  Future<List<ShelfItem>> items(ShelfFilter filter) async {
    final all = _live
        .where((i) => filter.kind == null || i.kind == filter.kind)
        .where(
          (i) =>
              filter.collection == null || (_members[filter.collection]?.contains(i.id) ?? false),
        );
    final list = all.toList();
    switch (filter.sort) {
      case 'title':
        list.sort((a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()));
      default:
        list.sort((a, b) => b.addedAt.compareTo(a.addedAt));
    }
    return list;
  }

  @override
  Future<ShelfItem?> item(String id) async =>
      _items[id] == null ? null : _withCollections(_items[id]!.item);

  @override
  Future<Uint8List?> thumbnail(String id) async => null;

  @override
  Future<ShelfItem> update(String id, ShelfEdit edit) async {
    final r = _items[id] ?? _refuse('not_found');
    final title = edit.title.trim();
    if (title.isEmpty) _refuse('blank_title');
    if (edit.tags.length > 20) _refuse('too_many_tags');
    r.item = _copy(
      r.item,
      title: title,
      tags: edit.tags,
      notes: edit.notes.trim(),
      author: (edit.author ?? '').trim().isEmpty ? null : edit.author!.trim(),
    );
    return _withCollections(r.item);
  }

  @override
  Future<void> setLeftOff(String id, String locator, double fraction) async {
    if (_items[id] == null) _refuse('not_found');
    leftOffs[id] = (locator, fraction.clamp(0, 1).toDouble());
  }

  @override
  Future<List<ShelfHit>> search(String query) async {
    final words = query.toLowerCase().split(RegExp(r'\s+')).where((w) => w.isNotEmpty);
    return [
      for (final i in _live)
        if (words.every(
          (w) =>
              i.title.toLowerCase().contains(w) ||
              (_words[i.id] ?? '').toLowerCase().contains(w) ||
              i.tags.any((t) => t.toLowerCase().contains(w)),
        ))
          ShelfHit(item: i, snippet: _words[i.id] ?? ''),
    ];
  }

  @override
  Future<ShelfUsage> usage() async {
    final live = _items.values.where((r) => r.item.deletedAt == null);
    final gone = _items.values.where((r) => r.item.deletedAt != null);
    int sum(Iterable<_Rec> rs) => rs.fold(0, (a, r) => a + r.item.size.toInt());
    return ShelfUsage(
      items: live.length,
      bytes: sum(live),
      deletedItems: gone.length,
      deletedBytes: sum(gone),
      stored: sum(live) + sum(gone),
    );
  }

  @override
  Future<void> delete(String id) async {
    final r = _items[id] ?? _refuse('not_found');
    r.item = _copy(r.item, deletedAt: _stamp());
  }

  @override
  Future<void> restore(String id) async {
    final r = _items[id] ?? _refuse('not_found');
    if (r.item.deletedAt == null) _refuse('not_deleted');
    r.item = _copy(r.item, clearDeleted: true);
  }

  @override
  Future<List<ShelfItem>> deleted() async => [
    for (final r in _items.values)
      if (r.item.deletedAt != null) _withCollections(r.item),
  ];

  @override
  Future<List<String>> deleteForever(String id) async {
    final r = _items[id] ?? _refuse('not_found');
    if (r.item.deletedAt == null) _refuse('not_deleted');
    _items.remove(id);
    for (final m in _members.values) {
      m.remove(id);
    }
    return [for (final p in _piecesOf(r.item)) p.file];
  }

  @override
  Future<List<String>> sweep() async => const [];

  @override
  Future<List<ShelfCollection>> collections() async {
    final live = _live.map((i) => i.id).toSet();
    final list = [
      for (final e in _collections.entries)
        ShelfCollection(
          id: e.key,
          name: e.value,
          items: (_members[e.key] ?? {}).where(live.contains).length,
        ),
    ]..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    return list;
  }

  @override
  Future<ShelfCollection> saveCollection(String? id, String name) async {
    final n = name.trim();
    if (n.isEmpty) _refuse('blank_name');
    if (_collections.entries.any((e) => e.key != id && e.value.toLowerCase() == n.toLowerCase())) {
      _refuse('name_taken');
    }
    final key = id ?? 'collection-${++_n}';
    _collections[key] = n;
    return (await collections()).firstWhere((c) => c.id == key);
  }

  @override
  Future<void> deleteCollection(String id) async {
    if (_collections.remove(id) == null) _refuse('not_found');
    _members.remove(id);
  }

  @override
  Future<void> setInCollection(String item, String collection, bool member) async {
    if (_items[item] == null || _collections[collection] == null) _refuse('not_found');
    final m = _members.putIfAbsent(collection, () => {});
    member ? m.add(item) : m.remove(item);
  }

  // The `own` place, mirrored: a saved site, and the sealed chunk bytes
  // the app sent standing in for the server (`shelf_own.rs`'s rules —
  // address checks, records and tombs — are the core's; the fake only
  // holds bytes so the screens run). `rejected` injects a refusal.
  OwnSite? site;
  String? rejected;
  final sent = <String, Uint8List>{};

  Never _reject(String code) => throw Failure(kind: FailureKind.rejected, code: code);

  /// The core's rule, loosely: https anywhere, http only at a private
  /// address (`shelf_s3.rs`'s `private_host`).
  static bool _privateHost(String host) =>
      host == 'localhost' ||
      host == '127.0.0.1' ||
      host == '::1' ||
      host.startsWith('10.') ||
      host.startsWith('192.168.') ||
      RegExp(r'^172\.(1[6-9]|2[0-9]|3[01])\.').hasMatch(host);

  Uri _checkAddress(String url, String keyId, String secret) {
    if (rejected case final c?) _reject(c);
    final u = Uri.tryParse(url);
    if (u == null || !(u.isScheme('https') || u.isScheme('http')) || u.host.isEmpty) {
      _reject('bad_address');
    }
    if (u.isScheme('http') && !_privateHost(u.host)) _reject('not_private');
    if (keyId.isEmpty || secret.isEmpty) _reject('empty_key');
    return u;
  }

  @override
  Future<OwnSite?> ownSite() async => site;

  @override
  Future<OwnSite> ownSet(
    String url,
    String bucket,
    String prefix,
    String region,
    String keyId,
    String secret,
    bool byDefault,
  ) async {
    _checkAddress(url, keyId, secret);
    return site = OwnSite(
      url: url,
      bucket: bucket,
      prefix: prefix,
      region: region,
      keyId: keyId,
      hasKey: true,
      byDefault: byDefault,
    );
  }

  @override
  Future<void> ownTest() async {
    if (rejected case final c?) _reject(c);
    if (site == null) _reject('not_set');
  }

  @override
  Future<void> ownClear() async {
    site = null;
    sent.clear();
  }

  /// The sealed pieces `own` items need on the server that aren't there.
  List<String> get _pending => [
    for (final r in _items.values)
      if (r.item.deletedAt == null && r.item.place == 'own')
        for (final p in _piecesOf(r.item))
          if (!sent.containsKey(p.file)) p.file,
  ];

  @override
  Future<List<String>> ownUploads() async => _pending;

  @override
  Future<void> ownPut(String name, Uint8List bytes) async {
    if (rejected case final c?) _reject(c);
    sent[name] = bytes;
  }

  @override
  Future<Uint8List> fetch(String id, int index) async {
    if (site == null) _reject('not_set');
    final b = sent[pieceName(id, index)];
    if (b == null) _reject('not_found');
    return b;
  }

  @override
  Future<OwnSync> ownSync() async {
    if (rejected case final c?) _reject(c);
    if (site == null) _reject('not_set');
    return OwnSync(pushed: sent.length, pulled: 0, removed: 0);
  }

  @override
  Future<LibraryMetadataSync> librarySyncMetadata() async {
    hostedMetadataSyncs++;
    hostedCalls.add('metadata');
    if (hostedSyncFailure case final failure?) throw failure;
    if (currentDeviceRevoked) {
      // The real core reconciles authoritative inventory when the server
      // rejects the presented device, then still returns that rejection.
      await libraryDevices();
      throw const Failure(kind: FailureKind.server, code: 'device_not_registered');
    }
    if (hostedJobs.isNotEmpty) {
      throw const Failure(kind: FailureKind.server, code: 'upload_incomplete');
    }
    return const LibraryMetadataSync(pulled: 0, pushed: 0, conflicts: 0);
  }

  @override
  Future<List<LibraryHostedUpload>> libraryHostedUploads() async {
    hostedCalls.add('uploads');
    return hostedJobs;
  }

  @override
  Future<bool> libraryHostedCompletePresent(String itemId, String name) async {
    hostedCalls.add('present:$name');
    if (!hostedObjects.containsKey(name)) return false;
    hostedJobs = [
      for (final job in hostedJobs)
        job.itemId == itemId
            ? LibraryHostedUpload(
                itemId: job.itemId,
                chunks: [
                  for (final chunk in job.chunks)
                    if (chunk != name) chunk,
                ],
              )
            : job,
    ];
    return true;
  }

  @override
  Future<void> libraryHostedPut(String itemId, String name, Uint8List bytes, bool unmetered) async {
    hostedCalls.add('put:$name');
    if (!unmetered && !largeUploadsOnMetered && hostedLargeItems.contains(itemId)) {
      throw const Failure(kind: FailureKind.invalidShelf, code: 'large_upload_waits');
    }
    hostedPuts[name] = bytes;
    hostedJobs = [
      for (final job in hostedJobs)
        job.itemId == itemId
            ? LibraryHostedUpload(
                itemId: job.itemId,
                chunks: [
                  for (final chunk in job.chunks)
                    if (chunk != name) chunk,
                ],
              )
            : job,
    ];
  }

  @override
  Future<int> libraryHostedCommitUploads() async {
    hostedCalls.add('commit');
    hostedJobs = [
      for (final job in hostedJobs)
        if (job.chunks.isNotEmpty) job,
    ];
    return hostedCommits;
  }

  @override
  Future<Uint8List> libraryHostedDownload(String itemId, String name) async {
    final bytes = hostedObjects[name];
    if (bytes == null) _reject('not_found');
    return bytes;
  }

  @override
  Future<void> libraryHostedDownloaded(String itemId, String name, Uint8List bytes) async {
    hostedDownloaded[name] = bytes;
  }

  @override
  Future<ShelfItem> setPlace(String id, String place) async {
    final r = _items[id] ?? _refuse('not_found');
    if (place == 'own' && site == null) _reject('not_set');
    r.item = _copy(r.item, place: place);
    return _withCollections(r.item);
  }

  // ── Library's help (ADR-0034): the queue is the shared stand-in; exact
  // bare copies are what the core would have found. The fake keeps only the
  // shelf-specific apply and undo.

  final _agent = AgentStandIn(now: () => '2026-11-24T12:00:00Z');

  String get agentLevel => _agent.level;
  set agentLevel(String value) => _agent.level = value;
  bool get agentChosen => _agent.chosen;
  set agentChosen(bool value) => _agent.chosen = value;
  bool get agentPaused => _agent.paused;
  set agentPaused(bool value) => _agent.paused = value;
  bool get agentActs => _agent.act.contains('organize');

  Iterable<AgentCandidate> _found() sync* {
    final live = _items.values.map((r) => r.item).where((i) => i.deletedAt == null).toList()
      ..sort((a, b) => a.addedAt.compareTo(b.addedAt));
    for (final copy in live) {
      final keep = live.firstWhere((i) => _words[i.id] == _words[copy.id]);
      final bare = copy.tags.isEmpty && copy.notes.isEmpty && leftOffs[copy.id] == null;
      if (keep.id == copy.id || !bare) continue;
      yield AgentCandidate(
        kind: 'organize',
        action: 'shelf.trash_duplicate',
        dedupe: copy.id,
        subject: [copy.id, keep.id],
        args: [copy.title, keep.title],
      );
    }
  }

  @override
  Future<AgentSettings> agentSettings() async => _agent.settings();
  @override
  Future<AgentSettings> agentSetLevel(String level) async {
    if (!['off', 'suggest', 'prepare'].contains(level)) {
      throw const Failure(kind: FailureKind.rejected, code: 'unknown_level');
    }
    return _agent.setLevel(level);
  }

  @override
  Future<AgentSettings> agentSetPaused(bool paused) async => _agent.setPaused(paused);
  @override
  Future<AgentSettings> agentSetAct(String kind, bool on) async => _agent.setAct(kind, on);
  @override
  Future<AgentProposal> agentLater(String id) async => _agent.later(id);
  @override
  Future<AgentSettings> agentMute(String id) => _agent.mute(id);
  @override
  Future<AgentSettings> agentUnmute(String action) async => _agent.unmute(action);
  @override
  Future<AgentSettings> agentSetWeekly(int? day) async => _agent.setWeekly(day);

  Future<void> _applyCopy(AgentProposal p) => delete(p.subject.first);
  Future<void> _undoCopy(AgentProposal p) => restore(p.subject.first);

  Future<AgentRun> _look({required bool asked}) async {
    final before = _agent.pending().map((p) => p.id).toSet();
    final run = _agent.look(_found(), asked: asked);
    if (asked || !_agent.act.contains('organize')) return run;
    var done = 0;
    for (final p in _agent.pending().where((p) => !before.contains(p.id)).toList()) {
      await _agent.approve(p.id, _applyCopy, undo: _undoCopy, canUndo: (_) => true, by: 'rule');
      done++;
    }
    return AgentRun(proposed: run.proposed - done, done: run.done + done, expired: run.expired);
  }

  @override
  Future<AgentRun> agentRun() => _look(asked: false);
  @override
  Future<AgentRun> agentAsk() => _look(asked: true);
  @override
  Future<List<AgentProposal>> agentProposals() async => _agent.pending();
  @override
  Future<List<AgentProposal>> agentLog(int limit) async => _agent.log(limit);
  @override
  Future<AgentProposal> agentApprove(String id) =>
      _agent.approve(id, _applyCopy, undo: _undoCopy, canUndo: (_) => true);
  @override
  Future<AgentProposal> agentDecline(String id) => _agent.decline(id);
  @override
  Future<AgentProposal> agentUndo(String id) => _agent.undo(id);
}

/// Decrypted copies, for tests: remembered, never written anywhere.
class FakeOut implements PlainOut {
  final saved = <String>[];

  @override
  Future<PlainSource> source(Stream<Uint8List> chunks, String mime, String name) async {
    await chunks.drain<void>();
    return PlainSource(Uri.parse('blob:test/$name'), () async {});
  }

  @override
  Future<bool> saveCopy(Stream<Uint8List> chunks, String mime, String name) async {
    await chunks.drain<void>();
    saved.add(name);
    return true;
  }
}

/// A device that answers as told.
class FakeDevice implements DeviceState {
  const FakeDevice(this._charging, this._unmetered);
  final bool _charging;
  final bool _unmetered;

  @override
  Future<bool> charging() async => _charging;

  @override
  Future<bool> unmetered() async => _unmetered;
}

class MutableDevice implements DeviceState {
  MutableDevice({this.chargingAnswer = false, this.unmeteredAnswer = false});

  bool chargingAnswer;
  bool unmeteredAnswer;

  @override
  Future<bool> charging() async => chargingAnswer;

  @override
  Future<bool> unmetered() async => unmeteredAnswer;
}
