// What the app needs from the core. The real one is the Rust core over
// flutter_rust_bridge; tests use an in-memory fake, so every screen can be
// checked in both languages and themes without the native library.

import 'package:dutiva_bridge/dutiva_bridge.dart';

abstract interface class CorePort {
  Future<String?> signedInEmail();
  Future<void> requestCode(String email);
  Future<void> verifyCode(String email, String code);
  Future<void> signOut();
  Future<List<Account>> accounts();
  Future<List<CashTotal>> cashTotals();
  Future<List<Entry>> entries(String accountId);
  Future<String> recordCash(String accountId, CashMove kind, String amount, String? note);
  Future<void> cancelPending(String opId);
  Future<void> dismissRejected(String opId);
  Future<String?> lastSyncAt();
  Future<void> sync();
}

/// The Rust core.
class RustCore implements CorePort {
  RustCore(this._core);
  final DutivaCore _core;

  @override
  Future<String?> signedInEmail() => _core.signedInEmail();
  @override
  Future<void> requestCode(String email) => _core.requestCode(email: email);
  @override
  Future<void> verifyCode(String email, String code) => _core.verifyCode(email: email, code: code);
  @override
  Future<void> signOut() => _core.signOut();
  @override
  Future<List<Account>> accounts() => _core.accounts();
  @override
  Future<List<CashTotal>> cashTotals() => _core.cashTotals();
  @override
  Future<List<Entry>> entries(String accountId) => _core.entries(accountId: accountId);
  @override
  Future<String> recordCash(String accountId, CashMove kind, String amount, String? note) =>
      _core.recordCash(accountId: accountId, kind: kind, amount: amount, note: note);
  @override
  Future<void> cancelPending(String opId) => _core.cancelPending(opId: opId);
  @override
  Future<void> dismissRejected(String opId) => _core.dismissRejected(opId: opId);
  @override
  Future<String?> lastSyncAt() => _core.lastSyncAt();
  // `sync` is reserved in Dart; the generated binding is `sync_`.
  @override
  Future<void> sync() => _core.sync_();
}
