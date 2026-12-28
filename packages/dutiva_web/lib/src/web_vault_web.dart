// The real core in the browser, its vault kept between visits (ADR-0008,
// decision 5). The core runs the encrypted database in memory; the page's
// `dutivaVault` (web/vault_store.js) keeps its bytes in the site's private
// file system and its key wrapped by a non-extractable WebCrypto key.
//
// - Opening: the saved bytes go back to the core first, then the vault
//   opens with the key, as a file does on a device.
// - Keeping: whenever the core's change count moves (checked every
//   second) and whenever the tab is hidden, the bytes are saved again.
//   They are still encrypted; nothing here reads them. Opening does not
//   rewrite bytes identical to the copy just restored: a redundant write
//   would only widen the interruption window without changing the vault.
//   After a write failure even unchanged bytes are written again, because
//   the durable copy's state is uncertain.
// - A saved vault the key doesn't open is always preserved; only an
//   explicit confirmed reset may remove it.
// - One window at a time (a Web Lock, `claim`): a second tab would keep
//   its own copy in memory and save it over the first's, or bring back a
//   vault the first signed out of. It says the app is open elsewhere
//   ([VaultOpenElsewhere]) and opens once that window closes, or takes
//   the vault over at once: with `takeOver` (a window opened from an
//   emailed sign-in link) or when the member asks ([takeOverVault]). The
//   window that lost it makes one best-effort final save, then saves
//   nothing more and reloads to wait.
//
// Shared by every app's web build: each passes its own name and how its
// core opens (Wellness's `openWellness`, Invest's `open`).

import 'dart:async';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:flutter/foundation.dart';
import 'package:web/web.dart' as web;

import 'web_vault_common.dart';

@JS('dutivaVault')
external _Store _vault(String name);

extension type _Store(JSObject _) implements JSObject {
  external JSPromise<JSBoolean> claim(bool take);
  external void takeOver();
  external JSPromise<JSUint8Array> key();
  external JSPromise<JSAny?> replaceKey(JSUint8Array bytes);
  external JSPromise<JSUint8Array?> load();
  external JSPromise<JSAny?> save(JSUint8Array bytes);
  external JSPromise<JSAny?> forget();
  external JSPromise<JSBoolean> forgetIfClosed();
  external JSPromise<JSAny?> persist();
}

@JS('crossOriginIsolated')
external JSBoolean? get _crossOriginIsolated;

@JS('document')
external _Document get _document;

extension type _Document(JSObject _) implements JSObject {
  external String get visibilityState;
  external void addEventListener(String type, JSFunction listener);
}

@JS('location')
external _Location get _location;

extension type _Location(JSObject _) implements JSObject {
  external void reload();
}

/// Whether this browser context has the cross-origin isolation the vault's
/// compiled core requires. The raw window property may be absent in older
/// browsers, so absence is false rather than an interop type failure.
bool webVaultCrossOriginIsolated() => _crossOriginIsolated?.toDart == true;

String _resetHint(String name) => 'dutiva-vault-reset-$name';

/// Consumes the one-reload hint left by confirmed destructive vault recovery.
/// Library uses it so “start fresh” really starts fresh instead of re-asking
/// the first-run empty-or-restore question after the reload.
bool consumeWebVaultResetHint(String name) {
  try {
    final key = _resetHint(name);
    final storage = web.window.sessionStorage;
    if (storage.getItem(key) != '1') return false;
    storage.removeItem(key);
    return true;
  } on Object {
    return false;
  }
}

/// Whether a non-empty saved vault exists for [name]. An absent or zero-length
/// file is first-run state; a non-empty unreadable one is never overwritten.
Future<bool> webVaultExists(String name) async {
  final saved = (await _vault(name).load().toDart)?.toDart;
  return saved != null && saved.isNotEmpty;
}

/// Saves [bytes] only while no saved vault exists, under the same Web Lock
/// open vault windows use. First-run restore uses this before the ordinary
/// boot claims the vault; it fails closed instead of overwriting another
/// window's first save.
Future<void> writeFreshWebVault(
  String name,
  Uint8List bytes, {
  Future<void> Function()? beforeSave,
}) async {
  if (bytes.isEmpty) throw ArgumentError.value(bytes.length, 'bytes', 'empty vault');
  final store = _vault(name);
  Future<void> writeIfEmpty() async {
    final existing = (await store.load().toDart)?.toDart;
    if (existing != null && existing.isNotEmpty) throw StateError('vault_not_empty');
    await beforeSave?.call();
    await store.save(bytes.toJS).toDart;
  }

  final callback = ((web.Lock? lock) {
    if (lock == null) throw const VaultOpenElsewhere();
    return writeIfEmpty().toJS;
  }).toJS;
  await web.window.navigator.locks
      .request('dutiva-vault-$name', web.LockOptions(ifAvailable: true), callback)
      .toDart;
}

final _keepers = <String, Future<void> Function()>{};

/// Waits until the named product vault's current encrypted bytes are committed
/// to the browser's private file system. Exact-retry preparations use this
/// before their first network send; a missing or failed durable write must
/// stop that send, never silently pass.
Future<void> flushProductWebVault(String name) async {
  final keep = _keepers[name];
  if (keep == null) throw StateError('browser vault keeper is not open: $name');
  await keep();
}

/// Opens a product core in the browser, with its vault as the member left
/// it. The product passes its own open, restore, snapshot and change-count
/// calls (ADR-0031). A refused key always leaves the saved vault for
/// recovery. [preserveDeviceCopy] is retained for source compatibility.
Future<T> openProductWebVault<T>({
  required String name,
  required String dbPath,
  required ProductVaultOpener<T> open,
  required VaultRestore restore,
  required VaultSnapshot<T> snapshot,
  required VaultChanges<T> changes,
  bool takeOver = false,
  bool preserveDeviceCopy = false,
}) async {
  if (_crossOriginIsolated?.toDart != true) {
    throw const WebVaultUnsupportedFailure();
  }
  final store = _vault(name);
  try {
    if (!(await store.claim(takeOver).toDart).toDart) throw const VaultOpenElsewhere();
    final key = (await store.key().toDart).toDart;
    final saved = (await store.load().toDart)?.toDart;
    if (saved != null && saved.isNotEmpty) {
      await restore(dbPath, saved);
    }
    final core = await open(dbPath, key);
    unawaited(store.persist().toDart);
    final keeper = _Keeper(
      core,
      store,
      snapshot,
      changes,
      saved != null && saved.isNotEmpty ? saved : null,
    );
    _keepers[name] = keeper.flush;
    keeper.start();
    return core;
  } on VaultOpenElsewhere {
    rethrow;
  } on Object catch (e) {
    throw WebVaultOpenFailure(vaultName: name, cause: e);
  }
}

/// Opens the app in this window after [VaultOpenElsewhere]: the page
/// reloads and takes the vault named [name] from the other window.
void takeOverVault(String name) => _vault(name).takeOver();

/// Forgets the vault named [name] and reloads into a fresh one. Only a
/// confirmed recovery action may call it: entries not yet synced never
/// reach the server.
Future<void> resetWebVault(
  String name, {
  bool requireClosed = false,
  Future<void> Function()? beforeReload,
}) async {
  final store = _vault(name);
  if (requireClosed) {
    if (!(await store.forgetIfClosed().toDart).toDart) throw const VaultOpenElsewhere();
  } else {
    await store.forget().toDart;
  }
  try {
    web.window.sessionStorage.setItem(_resetHint(name), '1');
  } on Object {
    // Storage can be blocked; the reload remains safe, only less specific.
  }
  await beforeReload?.call();
  _location.reload();
}

/// A second key of the app's own, kept as the vault's is (32 random bytes,
/// wrapped by a non-extractable WebCrypto key) under its own [name]:
/// Library's key for its items (ADR-0028, decision 2), apart from its
/// store's. Made on first use; the same bytes every visit after.
Future<Uint8List> webVaultKey(String name) async => (await _vault(name).key().toDart).toDart;

/// Replaces a browser-kept key after a confirmed recovery or device
/// transfer. Only a key the app itself names is touched.
Future<void> replaceWebVaultKey(String name, Uint8List bytes) async {
  await _vault(name).replaceKey(bytes.toJS).toDart;
}

/// Saves the vault's bytes whenever they change.
class _Keeper<T> {
  _Keeper(this.core, this.store, this.snapshot, this.changes, this._restoredBytes);
  final T core;
  final _Store store;
  final VaultSnapshot<T> snapshot;
  final VaultChanges<T> changes;
  final Uint8List? _restoredBytes;
  Object? _saved;
  bool _writeFailed = false;
  Future<void> _pending = Future<void>.value();

  void start() {
    // vault_store.js calls this before a newer window's takeover reloads
    // this one. Returning the save's promise lets it close the sub-second
    // gap between the periodic keeper and the handover.
    globalContext.setProperty('dutivaVaultFlush'.toJS, (() => flush().toJS).toJS);
    Timer.periodic(const Duration(seconds: 1), (_) => keep());
    _document.addEventListener(
      'visibilitychange',
      (() {
        if (_document.visibilityState == 'hidden') keep();
      }).toJS,
    );
    keep();
  }

  Future<void> _queueKeep() {
    final run = _pending.then((_) => _keepOnce());
    _pending = run.catchError((_) {});
    return run;
  }

  /// Periodic/event-driven retention retries quietly; the visible warning
  /// stays set until a later write succeeds.
  Future<void> keep() => _queueKeep().catchError((_) {});

  /// An exact-retry flush must know whether the durable write really finished.
  Future<void> flush() => _queueKeep();

  Future<void> _keepOnce() async {
    try {
      final changes = await this.changes(core);
      if (changes == _saved) return;
      final bytes = await snapshot(core);
      if (!_writeFailed &&
          _saved == null &&
          _restoredBytes != null &&
          listEquals(bytes, _restoredBytes)) {
        _saved = changes;
        webVaultSaveFailed.value = false;
        return;
      }
      // Handed over as it came, without another copy on the page's thread.
      await store.save(bytes.toJS).toDart;
      _saved = changes;
      _writeFailed = false;
      webVaultSaveFailed.value = false;
    } on Object catch (e) {
      // Kept again on the next tick; the vault in memory is whole. The
      // member sees the warning until a write succeeds. Even an unchanged
      // restored snapshot is written after that: the failed write leaves the
      // durable copy's state uncertain.
      _writeFailed = true;
      webVaultSaveFailed.value = true;
      debugPrint('dutiva_web: vault not kept yet: ${e.runtimeType}');
      rethrow;
    }
  }
}
