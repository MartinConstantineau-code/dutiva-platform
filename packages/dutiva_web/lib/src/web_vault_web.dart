// The real core in the browser, its vault kept between visits (ADR-0008,
// decision 5). The core runs the encrypted database in memory; the page's
// `dutivaVault` (web/vault_store.js) keeps its bytes in the site's private
// file system and its key wrapped by a non-extractable WebCrypto key.
//
// - Opening: the saved bytes go back to the core first, then the vault
//   opens with the key, as a file does on a device.
// - Keeping: whenever the core's change count moves (checked every
//   second) and whenever the tab is hidden, the bytes are saved again.
//   They are still encrypted; nothing here reads them.
// - By default a saved vault the key doesn't open starts fresh. A caller
//   can preserve the copy and require a confirmed reset instead.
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

import 'package:dutiva_bridge/dutiva_bridge.dart';
import 'package:flutter/foundation.dart';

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

/// Opens a product core in the browser, with its vault as the member left
/// it. The product passes its own open, restore, snapshot and change-count
/// calls (ADR-0031). With [preserveDeviceCopy], a refused key leaves the
/// saved vault for the caller to recover.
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
  final store = _vault(name);
  if (!(await store.claim(takeOver).toDart).toDart) throw const VaultOpenElsewhere();
  final key = (await store.key().toDart).toDart;
  final saved = (await store.load().toDart)?.toDart;
  if (saved != null && saved.isNotEmpty) {
    await restore(dbPath, saved);
  }
  final T core;
  try {
    core = await open(dbPath, key);
  } on Failure catch (f) {
    if (preserveDeviceCopy || f.kind != FailureKind.storeLocked || saved == null) rethrow;
    // The key no longer opens what was saved: start fresh.
    await store.forget().toDart;
    _location.reload();
    rethrow;
  }
  unawaited(store.persist().toDart);
  _Keeper(core, store, snapshot, changes).start();
  return core;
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
  _Keeper(this.core, this.store, this.snapshot, this.changes);
  final T core;
  final _Store store;
  final VaultSnapshot<T> snapshot;
  final VaultChanges<T> changes;
  Object? _saved;
  Future<void> _pending = Future<void>.value();

  void start() {
    // vault_store.js calls this before a newer window's takeover reloads
    // this one. Returning the save's promise lets it close the sub-second
    // gap between the periodic keeper and the handover.
    globalContext.setProperty('dutivaVaultFlush'.toJS, (() => keep().toJS).toJS);
    Timer.periodic(const Duration(seconds: 1), (_) => keep());
    _document.addEventListener(
      'visibilitychange',
      (() {
        if (_document.visibilityState == 'hidden') keep();
      }).toJS,
    );
    keep();
  }

  Future<void> keep() {
    final run = _pending.then((_) => _keepOnce());
    _pending = run.catchError((_) {});
    return run;
  }

  Future<void> _keepOnce() async {
    try {
      final changes = await this.changes(core);
      if (changes == _saved) return;
      final bytes = await snapshot(core);
      // Handed over as it came, without another copy on the page's thread.
      await store.save(bytes.toJS).toDart;
      _saved = changes;
    } on Object catch (e) {
      // Kept again on the next tick; the vault in memory is whole.
      debugPrint('dutiva_web: vault not kept yet: ${e.runtimeType}');
    }
  }
}
