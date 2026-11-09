// The app's view of the book: one ChangeNotifier over the core. Screens
// read from it and call its methods; it never computes a balance itself.

import 'dart:async';

import 'package:dutiva_bridge/dutiva_bridge.dart';
import 'package:flutter/foundation.dart';

class Book extends ChangeNotifier {
  Book(this._core);

  final DutivaCore _core;

  String? email;
  List<Account> accounts = const [];
  String? lastSyncAt;
  bool syncing = false;

  /// The last sync's failure, shown as a banner until the next success.
  Failure? syncFailure;

  /// Bumped whenever ledger rows may have changed, so open lists reload.
  int revision = 0;

  bool get signedIn => email != null;

  int get pendingCount => accounts.fold(0, (n, a) => n + a.pendingCount);

  Future<void> load() async {
    email = await _core.signedInEmail();
    await _reload();
    if (signedIn) unawaited(sync());
  }

  Future<void> requestCode(String email) => _core.requestCode(email: email);

  Future<void> verifyCode(String email, String code) async {
    await _core.verifyCode(email: email, code: code);
    this.email = await _core.signedInEmail();
    await _reload();
    await sync();
  }

  Future<void> signOut() async {
    await _core.signOut();
    email = null;
    syncFailure = null;
    await _reload();
  }

  Future<List<Entry>> entries(String accountId) => _core.entries(accountId: accountId);

  /// Records on the device (instant, works offline), then tries to sync.
  Future<void> record(String accountId, CashMove kind, String amount, String? note) async {
    await _core.recordCash(accountId: accountId, kind: kind, amount: amount, note: note);
    await _reload();
    unawaited(sync());
  }

  Future<void> dismiss(String opId) async {
    await _core.dismissRejected(opId: opId);
    await _reload();
  }

  Future<void> sync() async {
    if (syncing || !signedIn) return;
    syncing = true;
    notifyListeners();
    try {
      // `sync` is reserved in Dart; the generated binding is `sync_`.
      await _core.sync_();
      syncFailure = null;
    } on Failure catch (f) {
      syncFailure = f;
      if (f.kind == FailureKind.signedOut) {
        // The book and queue stay; the member signs in again to resume.
        email = await _core.signedInEmail();
      }
    } finally {
      syncing = false;
      await _reload();
    }
  }

  Future<void> _reload() async {
    accounts = await _core.accounts();
    lastSyncAt = await _core.lastSyncAt();
    revision++;
    notifyListeners();
  }
}
