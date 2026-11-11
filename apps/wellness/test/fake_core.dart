// An in-memory stand-in for the Rust core, with the memory rules the
// screens rely on. The core's own tests hold the real rules.

import 'package:dutiva_bridge/dutiva_bridge.dart';
import 'package:dutiva_wellness/core_port.dart';

class FakeCore implements CorePort {
  String? email = 'm@example.ca';
  int syncs = 0;

  /// Check-ins by day, as the core keeps them.
  final Map<String, Checkin> checkins = {};

  /// Thrown by [saveCheckin] while set.
  Failure? saveFailure;

  /// Thrown by [sync] while set.
  Failure? syncFailure;

  /// Thrown by [verifyCode] for any code but 123456.
  static const goodCode = '123456';

  // Memories: one the member typed, one Mira proposed and the member kept,
  // one only on this device, a draft Mira proposed, and one due for
  // "Still true?".
  final List<Memory> memoryList = [
    _memory('m1', 'Mornings go better after a short walk.'),
    _memory('m2', 'Sunday calls help me reset.', source: 'model_proposed'),
    _memory('m3', 'I sleep better with the window open.', deviceOnly: true),
    _memory(
      'd1',
      'Evenings with friends leave you rested.',
      source: 'model_proposed',
      confirmed: false,
    ),
    _memory(
      'r1',
      'Off screens by 22:00 on weeknights.',
      kind: 'plan',
      review: '2020-01-01T00:00:00Z',
    ),
  ];

  static Memory _memory(
    String id,
    String text, {
    String kind = 'fact',
    String source = 'member_entered',
    bool confirmed = true,
    String? review,
    bool deviceOnly = false,
  }) => Memory(
    id: id,
    kind: kind,
    text: text,
    source: source,
    deviceOnly: deviceOnly,
    assistantMayRead: confirmed && !deviceOnly,
    confirmed: confirmed,
    reviewAt: review,
    createdAt: '2026-11-01T12:00:00Z',
    pendingSync: false,
  );

  int _find(String id) {
    final i = memoryList.indexWhere((m) => m.id == id);
    if (i < 0) throw const Failure(kind: FailureKind.memoryNotFound, code: '');
    return i;
  }

  Memory _kept(Memory m, {required bool read}) => Memory(
    id: m.id,
    kind: m.kind,
    text: m.text,
    source: m.source,
    deviceOnly: m.deviceOnly,
    assistantMayRead: read,
    confirmed: true,
    createdAt: m.createdAt,
    pendingSync: true,
  );

  @override
  Future<String?> signedInEmail() async => email;
  @override
  Future<void> requestCode(String email) async {
    if (email.startsWith('stranger')) {
      throw const Failure(kind: FailureKind.rejected, code: 'otp_disabled');
    }
  }

  @override
  Future<void> verifyCode(String email, String code) async {
    if (code != goodCode) throw const Failure(kind: FailureKind.rejected, code: 'otp_expired');
    this.email = email;
  }

  @override
  Future<void> signOut() async => email = null;
  @override
  Future<String?> lastSyncAt() async => null;
  @override
  Future<void> sync() async {
    syncs++;
    if (syncFailure != null) throw syncFailure!;
  }

  @override
  Future<List<Memory>> memories() async => List.of(memoryList);
  @override
  Future<List<Memory>> memoriesDueForReview() async =>
      memoryList.where((m) => m.confirmed && m.reviewAt != null).toList();
  @override
  Future<String> remember(NewMemory memory) async {
    final m = Memory(
      id: 'new${memoryList.length}',
      kind: memory.kind,
      text: memory.text.trim(),
      source: 'member_entered',
      deviceOnly: memory.deviceOnly,
      assistantMayRead: memory.assistantMayRead && !memory.deviceOnly,
      confirmed: true,
      createdAt: '2026-11-10T12:00:00Z',
      pendingSync: !memory.deviceOnly,
    );
    memoryList.insert(0, m);
    return m.id;
  }

  @override
  Future<void> confirmMemory(String id) async {
    final i = _find(id);
    memoryList[i] = _kept(memoryList[i], read: true);
  }

  @override
  Future<void> declineMemory(String id) async => memoryList.removeAt(_find(id));
  @override
  Future<void> forgetMemory(String id) async => memoryList.removeAt(_find(id));
  @override
  Future<void> answerMemoryReview(String id, bool stillTrue) async {
    final i = _find(id);
    if (!stillTrue) {
      memoryList.removeAt(i);
      return;
    }
    memoryList[i] = _kept(memoryList[i], read: memoryList[i].assistantMayRead);
  }

  @override
  Future<Checkin?> checkin(String day) async => checkins[day];

  /// The core's rules: the scales, something said, the note trimmed.
  @override
  Future<Checkin> saveCheckin(String day, {int? mood, int? energy, String? note}) async {
    if (saveFailure != null) throw saveFailure!;
    final n = note?.trim();
    final text = n == null || n.isEmpty ? null : n;
    bool bad(int? v) => v != null && (v < 1 || v > 5);
    if (bad(mood) || bad(energy) || (mood == null && energy == null && text == null)) {
      throw const Failure(kind: FailureKind.invalidCheckin, code: '');
    }
    return checkins[day] = Checkin(
      day: day,
      mood: mood,
      energy: energy,
      note: text,
      pendingSync: true,
    );
  }
}
