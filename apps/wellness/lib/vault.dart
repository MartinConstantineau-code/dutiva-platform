// The app's view of the member's vault: one ChangeNotifier over the core.
// Screens read from it and call its methods; the core holds the rules.

import 'dart:async';

import 'package:dutiva_bridge/dutiva_bridge.dart';
import 'package:flutter/foundation.dart';

import 'core_port.dart';

class Vault extends ChangeNotifier {
  Vault(this._core, {this.preview = false, DateTime Function()? now}) : _now = now ?? DateTime.now;

  final CorePort _core;
  final DateTime Function() _now;

  /// The core's preview vault: sample memories, no sign-in, never syncs.
  final bool preview;

  String? email;
  String? lastSyncAt;
  bool syncing = false;

  /// The last sync's failure, shown as a chip until the next success.
  Failure? syncFailure;

  /// Every live memory, newest first, drafts included (from the core).
  List<Memory> memories = const [];
  List<Memory> _due = const [];

  /// Mira's proposals waiting for the member's yes.
  List<Memory> get drafts => memories.where((m) => !m.confirmed).toList();

  /// Kept memories whose review date has passed: "Still true?".
  List<Memory> get due => _due;

  /// Kept memories not waiting for review.
  List<Memory> get kept {
    final waiting = {for (final m in _due) m.id};
    return memories.where((m) => m.confirmed && !waiting.contains(m.id)).toList();
  }

  /// Today's check-in, if the member made one.
  Checkin? today;

  /// Today as the device's local calendar reads it (`YYYY-MM-DD`), as the
  /// web decides the day.
  String get todayKey {
    final d = _now();
    String two(int n) => n.toString().padLeft(2, '0');
    return '${d.year.toString().padLeft(4, '0')}-${two(d.month)}-${two(d.day)}';
  }

  /// What waits on the member: proposals and review questions.
  int get waiting => drafts.length + due.length;

  bool get signedIn => preview || email != null;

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

  // Each change lands on the device at once and syncs in the background.
  // Failures (a Failure) reach the caller to explain.

  Future<String> remember(NewMemory memory) => _change(() => _core.remember(memory));
  Future<void> confirm(String id) => _change(() => _core.confirmMemory(id));
  Future<void> decline(String id) => _change(() => _core.declineMemory(id));
  Future<void> forget(String id) => _change(() => _core.forgetMemory(id));
  Future<void> answerReview(String id, bool stillTrue) =>
      _change(() => _core.answerMemoryReview(id, stillTrue));

  /// Saves today's check-in, replacing its mood, energy and note.
  Future<Checkin> saveCheckin({int? mood, int? energy, String? note}) =>
      _change(() => _core.saveCheckin(todayKey, mood: mood, energy: energy, note: note));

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
        // The vault and its queue stay; signing in again resumes them.
        email = await _core.signedInEmail();
      }
    } finally {
      syncing = false;
      await _reload();
    }
  }

  Future<void> _reload() async {
    lastSyncAt = await _core.lastSyncAt();
    memories = await _core.memories();
    _due = await _core.memoriesDueForReview();
    today = await _core.checkin(todayKey);
    notifyListeners();
  }
}
