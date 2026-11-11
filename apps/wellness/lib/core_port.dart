// What the app needs from the core: sign-in, sync, the memory vault and
// the day's check-in.
// Wellness has no ledger. The real one is the Rust core over
// flutter_rust_bridge; tests use an in-memory fake, so every screen can be
// checked in both languages and themes without the native library.

import 'package:dutiva_bridge/dutiva_bridge.dart';

abstract interface class CorePort {
  Future<String?> signedInEmail();
  Future<void> requestCode(String email);
  Future<void> verifyCode(String email, String code);
  Future<void> signOut();
  Future<String?> lastSyncAt();
  Future<void> sync();

  // Memories (docs/specs/memory-record.md).
  Future<List<Memory>> memories();
  Future<List<Memory>> memoriesDueForReview();
  Future<String> remember(NewMemory memory);
  Future<void> confirmMemory(String id);
  Future<void> declineMemory(String id);
  Future<void> forgetMemory(String id);
  Future<void> answerMemoryReview(String id, bool stillTrue);

  // The day's check-in; `day` is `YYYY-MM-DD`, the device's local date.
  Future<Checkin?> checkin(String day);
  Future<Checkin> saveCheckin(String day, {int? mood, int? energy, String? note});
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
  Future<String?> lastSyncAt() => _core.lastSyncAt();
  // `sync` is reserved in Dart; the generated binding is `sync_`.
  @override
  Future<void> sync() => _core.sync_();

  @override
  Future<List<Memory>> memories() => _core.memories();
  @override
  Future<List<Memory>> memoriesDueForReview() => _core.memoriesDueForReview();
  @override
  Future<String> remember(NewMemory memory) => _core.remember(new_: memory);
  @override
  Future<void> confirmMemory(String id) => _core.confirmMemory(id: id);
  @override
  Future<void> declineMemory(String id) => _core.declineMemory(id: id);
  @override
  Future<void> forgetMemory(String id) => _core.forgetMemory(id: id);
  @override
  Future<void> answerMemoryReview(String id, bool stillTrue) =>
      _core.answerMemoryReview(id: id, stillTrue: stillTrue);

  @override
  Future<Checkin?> checkin(String day) => _core.checkin(day: day);
  @override
  Future<Checkin> saveCheckin(String day, {int? mood, int? energy, String? note}) =>
      _core.saveCheckin(day: day, mood: mood, energy: energy, note: note);
}
