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

  // The day's mode (picked on Today) and the field guide.
  Future<Checkin> setDayMode(String day, String? mode);
  Future<Guide> guide();
  List<String> guideSectionKinds(String section);
  Future<String> addGuideLine(String section, String body, {String? kind, String? mode});
  Future<void> editGuideLine(String id, String body, String kind);
  Future<void> affirmGuideLine(String id);
  Future<void> removeGuideLine(String id);
  Future<void> setGuideSectionShared(String section, bool shared);
  Future<String> keepMiraGuideLine(String messageId, int index, String body);

  // Exercises, paths and the community (online; the server holds them).
  Future<String?> miraGreeting(String lang);
  Future<List<Exercise>> exercises();
  Future<String> startExercise(String exerciseId, {required bool byMira});
  Future<void> finishExercise(String runId, List<ExerciseAnswer> answers, String? closing);
  Future<Paths> paths();
  Future<String> startPath(String pathId);
  Future<void> setPathStep(String enrollmentId, int position, bool done);
  Future<void> leavePath(String enrollmentId);
  Future<ExerciseRun> keepMiraExercise(String messageId, int index);
  Future<String> keepMiraPath(String messageId, int index);
  Future<CommunityMe> communityMe();
  Future<List<CommunitySpace>> spaces();
  Future<void> setSpaceJoined(String spaceId, bool joined);
  Future<List<CommunityPost>> threads(String spaceId, {String? before});
  Future<CommunityThread> thread(String postId);
  Future<void> createHandle(String handle);
  Future<PostOutcome> post(String spaceId, String body, {String? parentId});
  Future<void> deletePost(String postId);
  Future<void> reportPost(String postId, String reason, String? note);

  // Mira's conversation (online only; the server keeps it).
  Future<String> miraThread();
  Future<MiraPage> miraMessages(String threadId, {String? before});
  Stream<MiraEvent> miraSend(String threadId, String message, String lang);
  Future<String> keepMiraProposal(String messageId, int index, {required bool deviceOnly});
  Future<void> declineMiraProposal(String messageId, int index);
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

  @override
  Future<Checkin> setDayMode(String day, String? mode) => _core.setDayMode(day: day, mode: mode);
  @override
  Future<Guide> guide() => _core.guide();
  @override
  List<String> guideSectionKinds(String section) => _sectionKinds(section);
  @override
  Future<String> addGuideLine(String section, String body, {String? kind, String? mode}) =>
      _core.addGuideLine(section: section, kind: kind, body: body, mode: mode);
  @override
  Future<void> editGuideLine(String id, String body, String kind) =>
      _core.editGuideLine(id: id, body: body, kind: kind);
  @override
  Future<void> affirmGuideLine(String id) => _core.affirmGuideLine(id: id);
  @override
  Future<void> removeGuideLine(String id) => _core.removeGuideLine(id: id);
  @override
  Future<void> setGuideSectionShared(String section, bool shared) =>
      _core.setGuideSectionShared(section: section, shared: shared);
  @override
  Future<String> keepMiraGuideLine(String messageId, int index, String body) =>
      _core.keepMiraGuideLine(messageId: messageId, index: index, body: body);

  @override
  Future<String?> miraGreeting(String lang) => _core.miraGreeting(lang: lang);
  @override
  Future<List<Exercise>> exercises() => _core.exercises();
  @override
  Future<String> startExercise(String exerciseId, {required bool byMira}) =>
      _core.startExercise(exerciseId: exerciseId, proposedByMira: byMira);
  @override
  Future<void> finishExercise(String runId, List<ExerciseAnswer> answers, String? closing) =>
      _core.finishExercise(runId: runId, answers: answers, closing: closing);
  @override
  Future<Paths> paths() => _core.paths();
  @override
  Future<String> startPath(String pathId) => _core.startPath(pathId: pathId);
  @override
  Future<void> setPathStep(String enrollmentId, int position, bool done) =>
      _core.setPathStep(enrollmentId: enrollmentId, position: position, done: done);
  @override
  Future<void> leavePath(String enrollmentId) => _core.leavePath(enrollmentId: enrollmentId);
  @override
  Future<ExerciseRun> keepMiraExercise(String messageId, int index) =>
      _core.keepMiraExercise(messageId: messageId, index: index);
  @override
  Future<String> keepMiraPath(String messageId, int index) =>
      _core.keepMiraPath(messageId: messageId, index: index);
  @override
  Future<CommunityMe> communityMe() => _core.communityMe();
  @override
  Future<List<CommunitySpace>> spaces() => _core.spaces();
  @override
  Future<void> setSpaceJoined(String spaceId, bool joined) =>
      _core.setSpaceJoined(spaceId: spaceId, joined: joined);
  @override
  Future<List<CommunityPost>> threads(String spaceId, {String? before}) =>
      _core.threads(spaceId: spaceId, before: before);
  @override
  Future<CommunityThread> thread(String postId) => _core.thread(postId: postId);
  @override
  Future<void> createHandle(String handle) => _core.createHandle(handle: handle);
  @override
  Future<PostOutcome> post(String spaceId, String body, {String? parentId}) =>
      _core.post(spaceId: spaceId, parentId: parentId, body: body);
  @override
  Future<void> deletePost(String postId) => _core.deletePost(postId: postId);
  @override
  Future<void> reportPost(String postId, String reason, String? note) =>
      _core.reportPost(postId: postId, reason: reason, note: note);

  @override
  Future<String> miraThread() => _core.miraThread();
  @override
  Future<MiraPage> miraMessages(String threadId, {String? before}) =>
      _core.miraMessages(threadId: threadId, before: before);
  @override
  Stream<MiraEvent> miraSend(String threadId, String message, String lang) =>
      _core.miraSend(threadId: threadId, message: message, lang: lang);
  @override
  Future<String> keepMiraProposal(String messageId, int index, {required bool deviceOnly}) =>
      _core.keepMiraProposal(messageId: messageId, index: index, deviceOnly: deviceOnly);
  @override
  Future<void> declineMiraProposal(String messageId, int index) =>
      _core.declineMiraProposal(messageId: messageId, index: index);
}

/// The core's own table (a synchronous call), kept outside the class so the
/// name reaches the binding's function, not the method.
List<String> _sectionKinds(String section) => guideSectionKinds(section: section);
