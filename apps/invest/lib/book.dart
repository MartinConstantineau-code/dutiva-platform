// The app's view of the book: one ChangeNotifier over the core. Screens
// read from it and call its methods; it never computes a balance itself.

import 'dart:async';

import 'package:dutiva_bridge/dutiva_bridge.dart';
import 'package:flutter/foundation.dart';

import 'core_port.dart';

class Book extends ChangeNotifier {
  Book(this._core, {this.preview = false, DateTime Function()? clock})
    : _clock = clock ?? DateTime.now;

  final CorePort _core;
  final DateTime Function() _clock;

  /// The core's preview book: sample accounts, no sign-in, never syncs.
  final bool preview;

  String? email;
  List<Account> accounts = const [];

  /// Cash per currency across accounts, from the core (exact decimals).
  List<CashTotal> totals = const [];
  String? lastSyncAt;
  bool syncing = false;

  /// The last sync's failure, shown as a banner until the next success.
  Failure? syncFailure;

  /// Bumped whenever ledger rows may have changed, so open lists reload.
  int revision = 0;

  /// Every live memory, newest first, drafts included (from the core).
  List<Memory> memories = const [];
  List<Memory> _due = const [];

  /// Tally's proposals waiting for the holder's OK.
  List<Memory> get memoryDrafts => memories.where((m) => !m.confirmed).toList();

  /// Confirmed memories whose review date has passed: "still true?".
  List<Memory> get memoriesDue => _due;

  /// Confirmed memories not waiting for review.
  List<Memory> get memoriesKept {
    final due = {for (final m in _due) m.id};
    return memories.where((m) => m.confirmed && !due.contains(m.id)).toList();
  }

  bool get signedIn => preview || email != null;

  /// Today as the steadying rules see it (ADR-0013), from the core.
  Steady? steady;

  /// The book marked at the last prices the device read (the core's).
  Portfolio? portfolio;

  /// The last 30 daily values (Today) and the last 400 (Portfolio).
  ValueTrend? trend;
  ValueTrend? longTrend;

  Checkups? _checkupsEn;
  Checkups? _checkupsFr;

  /// Check-ups, goals, topics, alerts and rules, in the holder's language
  /// (the core's copy of the server's rows, scheduled as of now).
  Checkups? checkupsIn({required bool french}) => french ? _checkupsFr : _checkupsEn;

  List<OvernightItem> _overnightEn = const [];
  List<OvernightItem> _overnightFr = const [];

  /// What changed overnight, in the holder's language.
  List<OvernightItem> overnightIn({required bool french}) => french ? _overnightFr : _overnightEn;

  /// The holder's own calendar day, as the device reads it.
  String get today {
    final d = _clock();
    String two(int n) => n.toString().padLeft(2, '0');
    return '${d.year}-${two(d.month)}-${two(d.day)}';
  }

  /// The core says to show states instead of amounts today.
  bool get amountsHidden => steady?.amountsHidden ?? false;

  /// Memories and Tally's drafts waiting for the holder.
  int get waiting => memoryDrafts.length + memoriesDue.length;

  int get pendingCount => accounts.fold(0, (n, a) => n + a.pendingCount);

  Future<void> load() async {
    email = await _core.signedInEmail();
    await _reload();
    if (signedIn) unawaited(sync());
  }

  Future<void> requestCode(String email) => _core.requestCode(email);

  Future<void> verifyCode(String email, String code) async {
    await _core.verifyCode(email, code);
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

  Future<List<Entry>> entries(String accountId) => _core.entries(accountId);

  /// Records on the device (instant, works offline), then tries to sync.
  Future<void> record(String accountId, CashMove kind, String amount, String? note) async {
    await _core.recordCash(accountId, kind, amount, note);
    await _reload();
    unawaited(sync());
  }

  /// Takes back an entry that has not left the device. Throws a [Failure]
  /// (`alreadySent`) if a sync got to it first.
  Future<void> cancel(String opId) async {
    try {
      await _core.cancelPending(opId);
    } finally {
      await _reload();
    }
  }

  Future<void> dismiss(String opId) async {
    await _core.dismissRejected(opId);
    await _reload();
  }

  // ── memories ─────────────────────────────────────────────────────────
  // Each change lands on the device at once and syncs in the background,
  // like a cash entry. Failures (a Failure) reach the caller to explain.

  Future<String> remember(NewMemory memory) => _change(() => _core.remember(memory));
  Future<void> editMemory(String id, String text, String kind) =>
      _change(() => _core.editMemory(id, text, kind));
  Future<void> confirmMemory(String id) => _change(() => _core.confirmMemory(id));
  Future<void> declineMemory(String id) => _change(() => _core.declineMemory(id));
  Future<void> setMemoryConsent(String id, bool allow) =>
      _change(() => _core.setMemoryConsent(id, allow));
  Future<void> revokeAllMemoryConsent() => _change(_core.revokeAllMemoryConsent);

  /// The words to carry to another app (ADR-0002; the core decides which
  /// memories may go).
  Future<String> carryText(String id) => _core.carryText(id);

  /// Keeps what the holder carried in, after "Keep it".
  Future<String> keepCarried(String text, String kind, {required bool deviceOnly}) =>
      _change(() => _core.keepCarried(text, kind, deviceOnly: deviceOnly));

  /// Shared text as the holder will see it; null when nothing is left.
  String? carriedText(String raw) => _core.carriedText(raw);
  Future<String> setMemoryDeviceOnly(String id, bool deviceOnly) =>
      _change(() => _core.setMemoryDeviceOnly(id, deviceOnly));
  Future<void> forgetMemory(String id) => _change(() => _core.forgetMemory(id));
  Future<void> answerMemoryReview(String id, bool stillTrue) =>
      _change(() => _core.answerMemoryReview(id, stillTrue));

  // ── check-ups (straight to the server; never queued) ────────────────
  // A failure (offline, a refusal) reaches the caller to explain; nothing
  // lands on the device until the server has answered.

  Future<void> answerCheck(String thesisId, String checkId, String answer) =>
      _online(() => _core.answerCheck(thesisId, checkId, answer));
  Future<void> addCheck(String thesisId, String question, String bucket) =>
      _online(() => _core.addCheck(thesisId, question, bucket));
  Future<void> removeCheck(String thesisId, String checkId, {String? reason}) =>
      _online(() => _core.removeCheck(thesisId, checkId, reason));
  Future<void> setAlertStatus(String id, String status) =>
      _online(() => _core.setAlertStatus(id, status));

  Future<void> _online(Future<Object?> Function() call) async {
    await call();
    await _reload();
  }

  // ── steadying (on this device only; never synced) ───────────────────

  Future<void> setMoneyFeeling(String feeling) async {
    steady = await _core.setMoneyFeeling(today, feeling);
    notifyListeners();
  }

  Future<void> showAmountsToday() async {
    steady = await _core.showAmountsToday(today);
    notifyListeners();
  }

  Future<void> setSteadySettings({required bool checkinOn, required bool hideAmounts}) async {
    await _core.setSteadySettings(checkinOn: checkinOn, hideAmounts: hideAmounts);
    steady = await _core.steady(today);
    notifyListeners();
  }

  Future<void> forgetMoneyFeelings() async {
    await _core.forgetMoneyFeelings();
    steady = await _core.steady(today);
    notifyListeners();
  }

  Future<T> _change<T>(Future<T> Function() call) async {
    try {
      return await call();
    } finally {
      await _reload();
      unawaited(sync());
    }
  }

  Future<void> sync() async {
    if (syncing || !signedIn || preview) return;
    syncing = true;
    notifyListeners();
    try {
      await _core.sync();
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
    totals = await _core.cashTotals();
    lastSyncAt = await _core.lastSyncAt();
    memories = await _core.memories();
    _due = await _core.memoriesDueForReview();
    steady = await _core.steady(today);
    portfolio = await _core.portfolio();
    trend = await _core.valueTrend(30);
    longTrend = await _core.valueTrend(400);
    final now = _clock().toUtc().toIso8601String();
    _checkupsEn = await _core.checkups('en', now);
    _checkupsFr = await _core.checkups('fr', now);
    _overnightEn = await _core.overnight('en');
    _overnightFr = await _core.overnight('fr');
    revision++;
    notifyListeners();
  }
}
