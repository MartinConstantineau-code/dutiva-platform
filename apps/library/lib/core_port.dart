// What the Library app needs from the core. The real one is the Rust core
// over flutter_rust_bridge (`BridgeCore`); tests use an in-memory fake, so
// every screen is checked in both languages and themes without the native
// library. Every rule is the core's (`shelf.rs`, `shelf_crypt.rs`;
// ADR-0028): the kinds, the limits, the keys, Recently deleted, search.
// The app only asks, and keeps the sealed bytes the core hands it.

import 'dart:typed_data';

import 'package:dutiva_bridge/library.dart';

export 'package:dutiva_bridge/library.dart'
    show
        AgentProposal,
        AgentRun,
        AgentSettings,
        AgentStep,
        BackupFile,
        BackupInfo,
        BackupJob,
        BackupManifest,
        BackupPart,
        BackupPayload,
        LibraryCore,
        LibraryDevice,
        LibraryDeviceRegistration,
        LibraryMetadataSync,
        LibraryHostedUpload,
        LibraryHostedUsage,
        LibrarySignOutSummary,
        Failure,
        FailureKind,
        OwnSite,
        OwnSync,
        RustLibLibrary,
        ShelfBox,
        ShelfChapter,
        ShelfCollection,
        ShelfEdit,
        ShelfFile,
        ShelfFilter,
        ShelfFragment,
        ShelfHit,
        ShelfImport,
        ShelfItem,
        ShelfPiece,
        ShelfPosition,
        ShelfSettings,
        ShelfSpan,
        ShelfStream,
        ShelfUsage;

abstract interface class CorePort {
  // Adding a file: its first bytes judge its kind; every 1 MiB slice goes
  // in order and comes back as the chunks new to the library (`shelf@2`),
  // which the app keeps; then flush (the last chunks) and finish.
  Future<ShelfImport> importBegin(String fileName, int size, Uint8List head);
  Future<List<ShelfFile>> importChunk(String id, int index, Uint8List plain);
  Future<List<ShelfFile>> importFlush(String id);
  Future<ShelfItem> importFinish(String id);
  Future<void> importCancel(String id);

  // Reading an item back, piece by piece; and every file the library keeps.
  Future<List<ShelfPiece>> pieces(String id);
  Future<Uint8List> openPiece(String id, int index, Uint8List sealed);
  Future<List<String>> files();
  Future<List<ShelfChapter>> bookChapters(Uint8List bytes);

  // A transformed item (`ShelfItem.transform` not `none`: a JPEG or PNG
  // kept as JPEG XL) read whole: its pieces end to end, given back as the
  // original file by the core, checked.
  Future<Uint8List> original(String id, Uint8List stored);

  // Settings the core keeps: whether this build repacks images, and the
  // person's agreement to keep PNGs as their pixels.
  Future<ShelfSettings> settings();
  Future<ShelfSettings> setPngPixels(bool agreed);
  Future<ShelfSettings> setLargeUploadsOnMetered(bool allowed);

  // Streaming an MP4 in fragments over its own index (`shelf_media.rs`):
  // the box headers to find the index, then a fragment at a time.
  Future<ShelfBox?> mp4Box(Uint8List head);
  Future<ShelfStream> streamOpen(String id, Uint8List moov);
  Future<ShelfFragment> streamFragment(String id, int index);
  Future<void> streamClose(String id);

  // The library key's recovery and device transfer (ADR-0028, decision
  // 3). The core seals every transfer; the app only carries the codes and
  // persists an adopted key in the platform key store.
  Future<String> recoveryCode();
  Future<Uint8List> recoveryKeyBytes(String code);
  Future<void> adoptRecoveryCode(String code);
  Future<String> transferBegin();
  Future<String> transferOffer(String invitation);
  Future<void> transferAccept(String offer);

  // The shelf.
  Future<List<ShelfItem>> items(ShelfFilter filter);
  Future<ShelfItem?> item(String id);
  Future<Uint8List?> thumbnail(String id);
  Future<ShelfItem> update(String id, ShelfEdit edit);
  Future<void> setLeftOff(String id, String locator, double fraction);
  Future<List<ShelfHit>> search(String query);
  Future<ShelfUsage> usage();

  // Recompaction (ADR-0029, step 4): the core names the chunks to try given
  // the device's state, hands back each checked replacement, and is told
  // once the app has written it over the file.
  Future<List<String>> recompactDue(bool charging, bool unmetered, int idleSecs);
  Future<ShelfFile?> recompactChunk(String name, Uint8List sealed);
  Future<void> recompactKept(String name);

  // Recently deleted: the names returned are files the app removes.
  Future<void> delete(String id);
  Future<void> restore(String id);
  Future<List<ShelfItem>> deleted();
  Future<List<String>> deleteForever(String id);
  Future<List<String>> sweep();

  // Collections.
  Future<List<ShelfCollection>> collections();
  Future<ShelfCollection> saveCollection(String? id, String name);
  Future<void> deleteCollection(String id);
  Future<void> setInCollection(String item, String collection, bool member);

  // The `own` place (ADR-0028, decision 14): the person's own S3-compatible
  // server. The core checks the address (`http` only at a private one),
  // keeps the secret in the vault and syncs sealed records; the app only
  // moves the chunk files it names, and asks for a piece it doesn't hold.
  Future<OwnSite?> ownSite();
  Future<OwnSite> ownSet(
    String url,
    String bucket,
    String prefix,
    String region,
    String keyId,
    String secret,
    bool byDefault,
  );
  Future<void> ownTest();
  Future<void> ownClear();
  Future<List<String>> ownUploads();
  Future<void> ownPut(String name, Uint8List bytes);
  Future<Uint8List> fetch(String id, int index);
  Future<OwnSync> ownSync();

  // Object-only backup publication and restore input (`DLB1`). The core
  // validates ciphertext and durable exactness; the app only reads local
  // sealed files, moves the parts named, and shows progress.
  Future<BackupJob> backupBegin();
  Future<BackupJob?> backupJob();
  Future<BackupJob> backupPutVaultPart(int index);
  Future<BackupJob> backupPutFilePart(String name, int index, int count, Uint8List bytes);
  Future<void> backupCancel();
  Future<int> backupSweep();
  Future<BackupInfo> backupFinish();
  Future<List<BackupInfo>> backupList();
  Future<BackupManifest> backupManifest(String id);
  Future<Uint8List> backupRestoreVault(String id);
  Future<Uint8List> backupRestoreFilePart(String id, String name, int index);
  Future<void> backupValidateFilePart(String id, String name, int index, Uint8List bytes);

  // Dutiva-hosted sign-in and this device's exact registration state. The
  // session lives in the encrypted vault; labels leave the device only as
  // ciphertext.
  Future<void> requestCode(String email);
  Future<void> verifyCode(String email, String code);
  Future<String?> signedInEmail();
  Future<void> libraryPairPortable(String pairingSecret);
  Future<String> libraryReplaceUnpairedPortableEndpoint(String endpointUrl);
  Future<void> libraryPreparePortablePairing(String pairingSecret);
  Future<void> libraryFinishPortablePairing(String pairingSecret);
  Future<String> libraryRegisterDevice(String label);
  Future<void> libraryRenameDevice(String deviceId, String label);
  Future<void> libraryRevokeDevice(String deviceId);
  Future<LibraryDeviceRegistration?> libraryDeviceRegistration();
  Future<List<LibraryDevice>> libraryDevices();
  Future<LibraryHostedUsage> libraryHostedUsage();
  Future<LibrarySignOutSummary> librarySignOutSummary();
  Future<void> librarySignOut();
  Future<void> libraryEraseAccount();

  // Dutiva-hosted metadata/object transfer. The core prepares and certifies
  // every server step; the app only reads and writes the sealed chunk files
  // it names.
  Future<LibraryMetadataSync> librarySyncMetadata();
  Future<List<LibraryHostedUpload>> libraryHostedUploads();
  Future<bool> libraryHostedCompletePresent(String itemId, String name);
  Future<void> libraryHostedPut(String itemId, String name, Uint8List bytes, bool unmetered);
  Future<int> libraryHostedCommitUploads();
  Future<Uint8List> libraryHostedDownload(String itemId, String name);
  Future<void> libraryHostedDownloaded(String itemId, String name, Uint8List bytes);
  Future<ShelfItem> setPlace(String id, String place);

  // How much Library's help may do (ADR-0034; the core's `agent.rs`).
  Future<AgentSettings> agentSettings();
  Future<AgentSettings> agentSetLevel(String level);
  Future<AgentSettings> agentSetPaused(bool paused);
  Future<AgentSettings> agentSetAct(String kind, bool on);
  Future<AgentRun> agentRun();
  Future<AgentRun> agentAsk();
  Future<List<AgentProposal>> agentProposals();
  Future<List<AgentProposal>> agentLog(int limit);
  Future<AgentProposal> agentApprove(String id);
  Future<AgentProposal> agentDecline(String id);
  Future<AgentProposal> agentUndo(String id);
  Future<AgentProposal> agentLater(String id);
  Future<AgentSettings> agentMute(String id);
  Future<AgentSettings> agentUnmute(String action);
  Future<AgentSettings> agentSetWeekly(int? day);
}

/// The real core.
class BridgeCore implements CorePort {
  BridgeCore(this._core);
  final LibraryCore _core;

  @override
  Future<ShelfImport> importBegin(String fileName, int size, Uint8List head) =>
      _core.shelfImportBegin(fileName: fileName, size: size, head: head);

  @override
  Future<List<ShelfFile>> importChunk(String id, int index, Uint8List plain) =>
      _core.shelfImportChunk(id: id, index: index, plain: plain);

  @override
  Future<List<ShelfFile>> importFlush(String id) => _core.shelfImportFlush(id: id);

  @override
  Future<ShelfItem> importFinish(String id) => _core.shelfImportFinish(id: id);

  @override
  Future<void> importCancel(String id) => _core.shelfImportCancel(id: id);

  @override
  Future<List<ShelfPiece>> pieces(String id) => _core.shelfPieces(id: id);

  @override
  Future<Uint8List> openPiece(String id, int index, Uint8List sealed) =>
      _core.shelfOpenPiece(id: id, index: index, sealed: sealed);

  @override
  Future<List<String>> files() => _core.shelfFiles();

  @override
  Future<List<ShelfChapter>> bookChapters(Uint8List bytes) => _core.shelfBookChapters(bytes: bytes);

  @override
  Future<Uint8List> original(String id, Uint8List stored) =>
      _core.shelfOriginal(id: id, stored: stored);

  @override
  Future<ShelfSettings> settings() => _core.shelfSettings();

  @override
  Future<ShelfSettings> setPngPixels(bool agreed) => _core.shelfSetPngPixels(agreed: agreed);

  @override
  Future<ShelfSettings> setLargeUploadsOnMetered(bool allowed) =>
      _core.shelfSetLargeUploadsOnMetered(allowed: allowed);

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
  Future<String> recoveryCode() => _core.shelfRecoveryCode();

  @override
  Future<Uint8List> recoveryKeyBytes(String code) => LibraryCore.shelfRecoveryKeyBytes(code: code);

  @override
  Future<void> adoptRecoveryCode(String code) => _core.shelfAdoptRecoveryCode(code: code);

  @override
  Future<String> transferBegin() => _core.shelfTransferBegin();

  @override
  Future<String> transferOffer(String invitation) =>
      _core.shelfTransferOffer(invitation: invitation);

  @override
  Future<void> transferAccept(String offer) => _core.shelfTransferAccept(offer: offer);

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
  Future<List<String>> recompactDue(bool charging, bool unmetered, int idleSecs) =>
      _core.shelfRecompactDue(charging: charging, unmetered: unmetered, idleSecs: idleSecs);

  @override
  Future<ShelfFile?> recompactChunk(String name, Uint8List sealed) =>
      _core.shelfRecompactChunk(name: name, sealed: sealed);

  @override
  Future<void> recompactKept(String name) => _core.shelfRecompactKept(name: name);

  @override
  Future<void> delete(String id) => _core.shelfDelete(id: id);

  @override
  Future<void> restore(String id) => _core.shelfRestore(id: id);

  @override
  Future<List<ShelfItem>> deleted() => _core.shelfDeleted();

  @override
  Future<List<String>> deleteForever(String id) => _core.shelfDeleteForever(id: id);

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

  @override
  Future<OwnSite?> ownSite() => _core.shelfOwn();

  @override
  Future<OwnSite> ownSet(
    String url,
    String bucket,
    String prefix,
    String region,
    String keyId,
    String secret,
    bool byDefault,
  ) => _core.shelfOwnSet(
    url: url,
    bucket: bucket,
    prefix: prefix,
    region: region,
    keyId: keyId,
    secret: secret,
    byDefault: byDefault,
  );

  @override
  Future<void> ownTest() => _core.shelfOwnTest();

  @override
  Future<void> ownClear() => _core.shelfOwnClear();

  @override
  Future<List<String>> ownUploads() => _core.shelfOwnUploads();

  @override
  Future<void> ownPut(String name, Uint8List bytes) => _core.shelfOwnPut(name: name, bytes: bytes);

  @override
  Future<Uint8List> fetch(String id, int index) => _core.shelfFetch(id: id, index: index);

  @override
  Future<OwnSync> ownSync() => _core.shelfOwnSync();

  @override
  Future<BackupJob> backupBegin() => _core.shelfBackupBegin();

  @override
  Future<BackupJob?> backupJob() => _core.shelfBackupJob();

  @override
  Future<BackupJob> backupPutVaultPart(int index) => _core.shelfBackupPutVaultPart(index: index);

  @override
  Future<BackupJob> backupPutFilePart(String name, int index, int count, Uint8List bytes) =>
      _core.shelfBackupPutFilePart(name: name, index: index, count: count, bytes: bytes);

  @override
  Future<void> backupCancel() => _core.shelfBackupCancel();

  @override
  Future<int> backupSweep() => _core.shelfBackupSweep();

  @override
  Future<BackupInfo> backupFinish() => _core.shelfBackupFinish();

  @override
  Future<List<BackupInfo>> backupList() => _core.shelfBackupList();

  @override
  Future<BackupManifest> backupManifest(String id) => _core.shelfBackupManifest(id: id);

  @override
  Future<Uint8List> backupRestoreVault(String id) => _core.shelfBackupRestoreVault(id: id);

  @override
  Future<Uint8List> backupRestoreFilePart(String id, String name, int index) =>
      _core.shelfBackupRestoreFilePart(id: id, name: name, index: index);

  @override
  Future<void> backupValidateFilePart(String id, String name, int index, Uint8List bytes) =>
      _core.shelfBackupValidateFilePart(id: id, name: name, index: index, bytes: bytes);

  @override
  Future<void> requestCode(String email) => _core.requestCode(email: email);

  @override
  Future<void> verifyCode(String email, String code) => _core.verifyCode(email: email, code: code);

  @override
  Future<String?> signedInEmail() => _core.signedInEmail();

  @override
  Future<void> libraryPairPortable(String pairingSecret) =>
      _core.libraryPairPortable(pairingSecret: pairingSecret);

  @override
  Future<String> libraryReplaceUnpairedPortableEndpoint(String endpointUrl) =>
      _core.libraryReplaceUnpairedPortableEndpoint(endpointUrl: endpointUrl);

  @override
  Future<void> libraryPreparePortablePairing(String pairingSecret) =>
      _core.libraryPreparePortablePairing(pairingSecret: pairingSecret);

  @override
  Future<void> libraryFinishPortablePairing(String pairingSecret) =>
      _core.libraryFinishPortablePairing(pairingSecret: pairingSecret);

  @override
  Future<String> libraryRegisterDevice(String label) => _core.libraryRegisterDevice(label: label);

  @override
  Future<void> libraryRenameDevice(String deviceId, String label) =>
      _core.libraryRenameDevice(deviceId: deviceId, label: label);

  @override
  Future<void> libraryRevokeDevice(String deviceId) =>
      _core.libraryRevokeDevice(deviceId: deviceId);

  @override
  Future<LibraryDeviceRegistration?> libraryDeviceRegistration() =>
      _core.libraryDeviceRegistration();

  @override
  Future<List<LibraryDevice>> libraryDevices() => _core.libraryDevices();

  @override
  Future<LibraryHostedUsage> libraryHostedUsage() => _core.libraryHostedUsage();

  @override
  Future<LibrarySignOutSummary> librarySignOutSummary() => _core.librarySignOutSummary();

  @override
  Future<void> librarySignOut() => _core.librarySignOut();

  @override
  Future<void> libraryEraseAccount() => _core.libraryEraseAccount();

  @override
  Future<LibraryMetadataSync> librarySyncMetadata() => _core.librarySyncMetadata();

  @override
  Future<List<LibraryHostedUpload>> libraryHostedUploads() => _core.libraryHostedUploads();

  @override
  Future<bool> libraryHostedCompletePresent(String itemId, String name) =>
      _core.libraryHostedCompletePresent(itemId: itemId, name: name);

  @override
  Future<void> libraryHostedPut(String itemId, String name, Uint8List bytes, bool unmetered) =>
      _core.libraryHostedPut(itemId: itemId, name: name, bytes: bytes, unmetered: unmetered);

  @override
  Future<int> libraryHostedCommitUploads() => _core.libraryHostedCommitUploads();

  @override
  Future<Uint8List> libraryHostedDownload(String itemId, String name) =>
      _core.libraryHostedDownload(itemId: itemId, name: name);

  @override
  Future<void> libraryHostedDownloaded(String itemId, String name, Uint8List bytes) =>
      _core.libraryHostedDownloaded(itemId: itemId, name: name, bytes: bytes);

  @override
  Future<ShelfItem> setPlace(String id, String place) => _core.shelfSetPlace(id: id, place: place);

  @override
  Future<AgentSettings> agentSettings() => _core.agentSettings();

  @override
  Future<AgentSettings> agentSetLevel(String level) => _core.agentSetLevel(level: level);

  @override
  Future<AgentSettings> agentSetPaused(bool paused) => _core.agentSetPaused(paused: paused);

  @override
  Future<AgentSettings> agentSetAct(String kind, bool on) => _core.agentSetAct(kind: kind, on_: on);

  @override
  Future<AgentRun> agentRun() => _core.agentRun();

  @override
  Future<AgentRun> agentAsk() => _core.agentAsk();

  @override
  Future<List<AgentProposal>> agentProposals() => _core.agentProposals();

  @override
  Future<List<AgentProposal>> agentLog(int limit) => _core.agentLog(limit: limit);

  @override
  Future<AgentProposal> agentApprove(String id) => _core.agentApprove(id: id);

  @override
  Future<AgentProposal> agentDecline(String id) => _core.agentDecline(id: id);

  @override
  Future<AgentProposal> agentUndo(String id) => _core.agentUndo(id: id);
  @override
  Future<AgentProposal> agentLater(String id) => _core.agentLater(id: id, days: 0);
  @override
  Future<AgentSettings> agentMute(String id) => _core.agentMute(id: id);
  @override
  Future<AgentSettings> agentUnmute(String action) => _core.agentUnmute(action: action);
  @override
  Future<AgentSettings> agentSetWeekly(int? day) => _core.agentSetWeekly(day: day);
}
