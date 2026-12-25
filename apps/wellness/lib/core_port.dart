// What the app needs from the core: sign-in, sync, the memory vault and
// the day's check-in.
// Wellness has no ledger. The real one is the Rust core over
// flutter_rust_bridge; tests use an in-memory fake, so every screen can be
// checked in both languages and themes without the native library.

import 'dart:async';
import 'dart:typed_data';

import 'package:dutiva_bridge/wellness.dart';

abstract interface class CorePort {
  Future<String?> signedInEmail();
  Future<void> requestCode(String email);
  Future<void> verifyCode(String email, String code);
  Future<void> signOut();
  Future<String?> lastSyncAt();
  Future<void> sync();

  // How much Mira may do (ADR-0034; the core's `agent.rs`).
  Future<AgentSettings> agentSettings();
  Future<AgentSettings> agentSetLevel(String level);
  Future<AgentSettings> agentSetPaused(bool paused);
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

  // Memories (docs/specs/memory-record.md).
  Future<List<Memory>> memories();
  Future<List<Memory>> memoriesDueForReview();
  Future<String> remember(NewMemory memory);
  Future<void> setMemoryConsent(String id, bool allow);
  Future<void> retryMemorySync(String id);

  // Carrying one memory between Dutiva apps (ADR-0002).
  Future<String> carryText(String id);
  Future<String> keepCarried(String text, String kind, {required bool deviceOnly});
  String? carriedText(String raw);
  Future<void> confirmMemory(String id);
  Future<void> declineMemory(String id);
  Future<void> forgetMemory(String id);
  Future<void> answerMemoryReview(String id, bool stillTrue);

  // The day's check-in; `day` is `YYYY-MM-DD`, the device's local date.
  Future<Checkin?> checkin(String day);

  /// The check-ins the device keeps, newest first (twelve weeks, S3a):
  /// what Story's mood chart reads.
  Future<List<Checkin>> recentCheckins();

  Future<List<Habit>> habits(String day);
  Future<Glance> glance(String today);
  Future<List<DayCard>> yourDays(String today, int count, int offsetMinutes);

  // The journal, the Sunday letter and Your record.
  Future<String> addJournalEntry(String body);
  Future<void> editJournalEntry(String id, String body);
  Future<void> shareJournalEntry(String id, bool shared);
  Future<void> deleteJournalEntry(String id);
  Future<Letter?> sundayLetter(String today, String lang, {required bool write});
  Future<List<RecordItem>> recordItems();
  Future<String> addRecordItem(String kind, String title, {String? note, String? occurredOn});
  Future<void> shareRecordItem(String id, bool shared);
  Future<void> removeRecordItem(String id);
  Future<String?> memberName();

  // Your data, and the review desk's index.
  Future<int> sharedWithMiraCount();
  Future<int> stopSharingEverything();

  /// Which parts of the journey Mira may read (S7).
  Future<JourneyPrivacy> journeyPrivacy();
  Future<void> setJourneyPrivacy(String part, bool allowed);
  Future<String?> journeySyncError(String part);
  Future<bool> cloudAiConsent();
  Future<void> setCloudAiConsent(bool on);
  Future<String> exportData();
  Future<void> deleteAccount();
  Future<int> indexReviewedKnowledge();
  Future<String> addHabit(String name);
  Future<void> setHabitDone(String id, String day, bool done);
  Future<void> setHabitSmallVersion(String id, String text);
  Future<void> removeHabit(String id);
  Future<Checkin> saveCheckin(
    String day, {
    int? mood,
    int? energy,
    String? note,
    int? sensoryLoad,
    bool miraReads = true,
  });

  // The day's mode (picked on Today) and the field guide.
  Future<Checkin> setDayMode(String day, String? mode);
  Future<Guide> guide();
  List<String> guideSectionKinds(String section);
  GentleChecks guideGentleChecks(String body, String kind);
  LinkCandidate? guideSuggestLink(
    String body,
    List<(String, String)> habits,
    List<String> slugs,
    List<String> titles,
  );
  Future<void> setGuideLineLink(String id, String? linkType, String? linkRef);
  Future<void> pairGuideLine(String id, String? signId);
  Future<void> setGuideLineProvider(String id, bool include);
  Future<void> saveGuideVersion();
  Future<List<GuideVersion>> guideVersions();
  Future<void> restoreGuideVersion(String versionId);
  Future<ProviderNote> providerNote(String today, int days);
  Future<String> addGuideLine(String section, String body, {String? kind, String? mode});
  Future<void> editGuideLine(String id, String body, String kind);
  Future<void> affirmGuideLine(String id);
  Future<void> removeGuideLine(String id);
  Future<void> setGuideSectionShared(String section, bool shared);
  Future<String> keepMiraGuideLine(String messageId, int index, String body);

  // Exercises, paths and the community (online; the server holds them).
  Future<String?> miraGreeting(String lang);

  /// Mira's reflection on the check-in just saved, or `null` when she
  /// has nothing (or nothing was said): the card shows nothing then,
  /// never an error. A failure is a `Failure`, and the card treats it
  /// the same way — the save stands, the reflection stays absent.
  Future<String?> miraCheckinReflection({
    int? mood,
    int? energy,
    int? sensoryLoad,
    String? note,
    required String lang,
  });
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
  Future<CommunityPulse> communityPulse();
  Future<bool> hideBots();
  Future<void> setHideBots(bool hide);
  Future<List<CommunitySpace>> spaces();
  Future<void> setSpaceJoined(String spaceId, bool joined);
  Future<List<CommunityPost>> threads(String spaceId, {String? before});
  Future<CommunityThread> thread(String postId);
  Future<void> createHandle(String handle);
  Future<PostOutcome> post(
    String spaceId,
    String body, {
    String? parentId,
    String? mediaPath,
    String audience = 'square',
  });

  // Private notes, photos, the library.
  Future<NotesInbox> notes();
  Future<NoteThreadView> noteThread(String threadId, {String? before});
  Future<NoteRequestOutcome> requestNote(String postId, String body, {String? mediaPath});
  Future<NoteRequestOutcome> requestNoteToHandle(String handle, String body, {String? mediaPath});
  Future<String?> respondNote(String requestId, bool accept);
  Future<PostOutcome> sendNote(String threadId, String body, {String? mediaPath});
  Future<void> blockInThread(String threadId);
  Future<void> unblock(String key);
  Future<String> uploadPhoto(Uint8List bytes);

  // Reminders: one quiet daily push (reminders.rs).
  Future<ReminderPrefs> reminderPrefs();
  Future<void> saveReminderPrefs(ReminderPrefs prefs);
  Future<void> savePushEndpoint(String endpoint, String p256dh, String auth);
  Future<void> dropPushEndpoint(String endpoint);

  /// This device's native push address (`fcm` or `apns`; reminders.rs).
  Future<void> saveDeviceToken(String platform, String token);
  Future<void> dropDeviceToken(String token);
  Future<String> photoUrl(String path);
  Future<List<LibraryRead>> libraryReads(String lang);
  Future<List<KnowledgeTopic>> knowledgeTopics();
  Future<bool> knowledgeStaff();
  Future<ReviewDesk> knowledgeReview();
  Future<void> reviewKnowledgeItem(String kind, String key, String action, {String? note});
  Stream<LiveEvent> liveWatch(String topic, {String? id});
  Future<void> deletePost(String postId);
  Future<List<CommunityPost>> searchRoom(String spaceId, String query);
  Future<PostOutcome> shareToSquare(String note);
  Future<void> reportPost(String postId, String reason, String? note);
  Future<PostOutcome> editPost(String postId, String body);

  // The feed (ADR-0009): For you ranked on the device and Following in
  // posting order, each whole with the private moments woven in; `today`
  // is `YYYY-MM-DD`, the device's local date. Held and Save are the post
  // card's quiet gestures; muting a handle and "not interested" stay on
  // this device.
  Future<List<FeedItemView>> forYouFeed(String today);
  Future<List<FeedItemView>> followingFeed(String today);
  Future<List<FeedItemView>> followingFeedPage(String today, String? before);
  Future<void> setPostHeld(String postId, bool held);
  Future<void> setPostSaved(String postId, bool saved);
  Future<void> setHandleMuted(String handle, bool muted);
  Future<List<String>> mutedHandles();
  Future<void> blockTopic(String key);
  Future<void> unblockTopic(String key);
  Future<List<String>> topicBlocks();

  // The check-in row, profiles and quiet following (ADR-0009, decisions
  // 4-6). Opened rings stay on this device; nobody is told who follows
  // or holds, and no counts cross the core.
  Future<List<SharedCheckin>> sharedCheckins();
  Future<void> markCheckinOpened(String id);
  Future<PostOutcome> shareCheckin(String mood, String? line, String lang);
  Future<void> setCheckinHeld(String checkinId, bool held);
  Future<void> takeDownCheckin(String checkinId);
  Future<CommunityProfile> profile(String handle);
  Future<void> setHandleFollowing(String handle, bool following);
  Future<void> setHandleBlocked(String handle, bool blocked);
  Future<PostOutcome> shareMilestone(String spaceId, String milestoneId, String audience);
  Future<PostOutcome> setAbout(String about);

  // Phase 5's member-owned shelves and switches: topics, saved posts,
  // milestones and private moments (ADR-0009, decisions 2, 3 and 5).
  Future<List<CommunityTopic>> topicList();
  Future<List<TopicView>> topics();
  Future<void> addTopic(String key, String source);
  Future<void> removeTopic(String key);
  Future<List<CommunityPost>> savedPosts();
  Future<String> markMilestone(String text, String day);
  Future<void> unmarkMilestone(String id);
  Future<void> milestoneShared(String id, String postId);
  Future<List<MilestoneView>> milestones();
  Future<bool> privateMomentsOn();
  Future<void> setPrivateMomentsOn(bool on);
  Future<void> appeal(String kind, String id, {String? note});
  Future<void> reportNote(String messageId, String reason, String? note);

  // Where Mira thinks (ADR-0012, ADR-0018) and where the member's words
  // are kept. On a mind other than `dutiva`, every Mira call below answers
  // from the device's vault, in the core; a crisis turn never reaches a
  // model. A turn on this device's model is handed off: the core builds it
  // (`assistantTurn`), the app's engine writes it, the core files it
  // (`assistantAnswer`), as `mira_device.dart` does.

  /// `dutiva` (the product's server), `device` or `own`.
  Future<String> assistantBrain();

  /// Chooses Mira's mind; `own` needs a model kept (`Rejected`
  /// `no_own_model`).
  Future<void> setAssistantBrain(String brain);

  /// The member's own model, if one is kept (never its key).
  Future<OwnModel?> ownModel();

  /// Keeps the member's own model. [key] null keeps the kept one, `''`
  /// forgets it. `Rejected` `not_private` / `bad_address`;
  /// `InvalidMessage` for a bad name.
  Future<void> setOwnModel(String url, String model, {String? key});

  /// Forgets the member's own model (Mira goes back to the cloud); its
  /// conversations go too when [forgetTalks].
  Future<void> clearOwnModel({required bool forgetTalks});

  /// The models a server of the member's own offers. `Rejected`
  /// `not_private` / `bad_address` / `needs_key`; `Offline` when nothing
  /// answers.
  Future<List<String>> ownModelProbe(String url, {String? key});

  /// Where a member's own model usually listens, for "Find it for me".
  List<String> ownModelSuggestions();

  /// A cloud provider's address: what the member types goes to it.
  bool ownModelIsCloud(String url);

  /// A turn for the model on this device; the member's words are filed (a
  /// crisis turn files the fixed reply and has no lines).
  Future<AssistantTurn> assistantTurn(String threadId, String text, String lang);

  /// Files the device model's whole reply.
  Future<AssistantReply> assistantAnswer(String threadId, String messageId, String reply);

  /// Takes the member's words back (the model could not answer).
  Future<String> assistantTakeBack(String threadId, String messageId);

  /// A one-off ask of the device's model (`greeting`, `letter`): its lines,
  /// or none when there is nothing to ask.
  Future<List<ChatLine>> assistantAsk(String kind, String lang, String today);

  /// Files what the device's model answered to it.
  Future<String?> assistantAsked(String kind, String lang, String today, String reply);

  // Mira's voice and ears on the member's own provider (ADR-0014). The key
  // is typed by the member and kept in the vault; it is never read back.

  /// The member's own speech provider, if one is kept (never its key).
  Future<OwnVoice?> ownVoice();

  /// Keeps it: [key] null keeps the kept one, `''` forgets it. `Rejected`
  /// `bad_address` / `not_private`; `InvalidMessage` for no model.
  Future<void> setOwnVoice(
    String url, {
    String? key,
    required String ttsModel,
    required String voice,
    required String sttModel,
  });

  /// Her voice and her ears on it. `Rejected` `no_own_voice` / `no_model`.
  Future<void> setOwnVoiceUse({required bool speak, required bool listen});

  /// Forgets it, its key and both switches.
  Future<void> clearOwnVoice();

  /// `synced` or `device`: where the member's own records are kept.
  Future<String> storageMode();
  Future<void> setStorageMode(String mode);

  /// Whether the server lets this member use its cloud AI (invite-only,
  /// ADR-0011). Fails offline or signed out.
  Future<bool> cloudAiAccess();

  /// Whether Dutiva's cloud AI answers on this build at all (the core's
  /// switch, off for now; no network), unlike [cloudAiAccess], the
  /// server's word on this member.
  Future<bool> cloudAiOn();

  // Mira's conversation (online only; the server keeps it).
  // Crisis detection on the member's words is the core's (ADR-0005,
  // decision 3): no network, no model — the send path asks first, and
  // `thinkSource` is the seam a later device model enters through.
  CrisisSignal crisisSignal(String text);
  int crisisWindow();
  bool threadCrisis(List<String> recent);
  ThinkSource thinkSource({
    required CrisisSignal signal,
    required bool deviceOk,
    required bool online,
  });
  Future<String> miraThread();
  Future<List<MiraThreadSummary>> miraThreads();
  Future<String> miraNewThread();
  Future<void> deleteMiraThread(String threadId);
  Future<String> miraTakeBack(String threadId, String messageId);
  Future<void> miraFeedback(String messageId, String signal);
  Future<List<MiraFeedback>> miraFeedbackFor(List<String> messageIds);
  Future<MiraPage> miraMessages(String threadId, {String? before});
  Stream<MiraEvent> miraSend(String threadId, String message, String lang);
  Stream<MiraEvent> miraSendWithPhotos(
    String threadId,
    String message,
    String lang,
    List<Uint8List> photos,
  );

  // A held crisis turn (ADR-0005, decision 3): the vault keeps at most
  // one unsent message per thread, so the words survive a restart and go
  // when the network returns. The app reads it before any network call.
  Future<void> miraHoldUnsent({
    required String threadId,
    required String message,
    required String lang,
    required List<Uint8List> photos,
    required CrisisSignal signal,
  });
  Future<MiraUnsent?> miraUnsent({String? threadId});
  Future<void> miraClearUnsent(String threadId);
  Stream<MiraEvent> miraRetryUnsent(String threadId, {bool force = false});
  Future<void> renameMiraThread(String threadId, String title);
  Future<String> keepMiraProposal(String messageId, int index, {required bool deviceOnly});
  Future<void> declineMiraProposal(String messageId, int index);

  // Mira's voice (ADR-0003): what the product's speech service can do, one
  // phrase to text, and the core's rules for where to listen, what is said
  // aloud, and the call.
  Future<VoiceCaps> voiceCaps();
  Future<String> transcribe(Uint8List pcm, int sampleRate, String lang);
  String? voiceListenRoute({
    required bool onDevice,
    required bool server,
    required bool platform,
    required bool consent,
  });
  String voiceSpokenText(String markdown);
  CallMachine newVoiceCall({bool bufferReplies = false});

  // Where she speaks (ADR-0004): the app reports the facts for a call's
  // language and the core gives the call's plan, then picks each line's
  // source (a safety reply never in a generated voice).
  SpeakPlan voiceSpeakPlan(SpeakFacts facts);
  SpeakSource voiceLineSource(
    SpeakPlan plan,
    String caption,
    List<String> packKeys, {
    required bool isSafety,
  });

  /// The voice `portal-voice` speaks [lang] in now (`june@1`); empty when
  /// it speaks none.
  Future<String> voiceServerVoice(String lang);

  /// The voice the recorded pack may report: [voice] when its [recipe]
  /// (JSON, null when the pack has none) is an approved recipe for it,
  /// else empty (the core's `pack_voice`).
  String voicePackVoice(String voice, String? recipe);

  /// A line's key in the recorded pack: its words, whatever its spacing
  /// (the core's `line_key`).
  String lipsyncLineKey(String text);

  // Exact speech as the core's parts (`SpeechStream`): a recorded line
  // (its track and WAV, in the pack's [voice]), or June on the server
  // saying [text] in the call's [voice].
  Future<SpeechParts> recordedSpeech({
    required String voice,
    required String track,
    required Uint8List wav,
  });
  Future<SpeechParts> serverSpeech({
    required String text,
    required String lang,
    required String voice,
    String? trustedTextId,
  });

  // Mira's lips (feature `lipsync`): one line per sentence she says, on the
  // platform voice ([pace] is what the voice has shown so far, 1 when
  // unheard), [silent] as captions alone at reading pace, or [exact] from
  // speech parts on the player's heard clock.
  LipsyncMachine newLipsyncLine({
    required String caption,
    required String lang,
    required double pace,
    bool silent = false,
    bool exact = false,
  });
}

/// A line's speech parts, as the core reads them (`SpeechStream`): pulled
/// one at a time.
abstract interface class SpeechParts {
  /// The next part when one is ready; null while waiting for more, and once
  /// [over]. Throws the core's [Failure] (`invalid_speech`, or the
  /// server's error) after the parts before it. Asynchronous: the core
  /// measures the part off the UI isolate.
  Future<SpeechPart?> next();

  /// Every part has been taken and no more will come.
  bool get over;

  /// No more parts are needed. Implementations abandon upstream work or
  /// network input where their transport permits it; cancellation is
  /// idempotent and does not change parts already taken.
  void cancel();
}

/// One sentence of Mira's on her mouth (the core's `LipsyncLine`): the app
/// gives the voice [spokenForm], reports the voice's start, words and end
/// with its own monotonic seconds, and asks for a [frame] whenever it draws.
/// The timing rules (when a line starts without its voice, when it ends,
/// the pace learned) are the core's.
abstract interface class LipsyncMachine {
  /// What the voice must be given (numbers and signs said as words).
  String spokenForm();
  void onVoiceStart(double wall);

  /// The voice reached [spokenIndex], in UTF-16 units of [spokenForm].
  void onWord(int spokenIndex, double wall);
  void onVoiceEnd(double wall, {required bool finished});

  /// Her mouth and the caption at [wall], and what happened since the
  /// previous frame.
  LipsyncFrame frame(double wall);

  /// The device voice's pace after this line, for the next one.
  double learnedPace();

  /// An exact line's speech part ([track] as JSON), heard from [at] on the
  /// heard clock (its scheduled start plus the part's skew, s); [index] is
  /// the part's (`SpeechPart.index`), the sentence of the line it says.
  void addPart(String track, double at, int index);

  /// No more parts will come to this exact line.
  void setComplete();

  /// Her mouth and the caption when the player has been heard to [heard]
  /// (s, on the line's heard clock).
  LipsyncFrame frameHeard(double heard);

  /// Cuts the line short: the next frame ends it, not ok.
  void stop();
}

/// The core's voice call: the app reports what happened and does the
/// actions it gets back (`CallAction.action`). No audio passes through it.
abstract interface class CallMachine {
  List<CallAction> start();

  /// Starts the call with her greeting, said before the mic opens.
  List<CallAction> greet(String text);
  List<CallAction> heard(int session, String text, {required bool isFinal});
  List<CallAction> earEnded(int session);
  List<CallAction> earFailed(int session, String failure);
  List<CallAction> silence(int token);
  List<CallAction> replyBusy(int turn, List<String> tools);

  /// More of her reply; [safety] as the event's (`MiraEvent.safety`).
  List<CallAction> replyDelta(int turn, String text, {required bool safety});

  /// What streamed of her reply so far is discarded.
  List<CallAction> replyRestart(int turn);

  /// Her reply is this whole text instead; [safety] as the event's.
  List<CallAction> replyReplace(int turn, String text, {required bool safety});
  List<CallAction> replyDone(int turn, {required bool ok});
  List<CallAction> replyDeadline(int turn);
  List<CallAction> speechStarted(int turn);
  List<CallAction> speechEnded(int turn, {required bool finished});
  List<CallAction> tap();
  List<CallAction> toggleMute();
  List<CallAction> toggleQuiet();
  List<CallAction> end();
  CallView view();
}

/// The Rust core.
/// The member's own voice for a call (the core's `OWN_VOICE`, ADR-0014).
const ownVoiceId = 'own@1';

class RustCore implements CorePort {
  RustCore(this._core);
  final WellnessCore _core;

  @override
  Future<AgentSettings> agentSettings() => _core.agentSettings();
  @override
  Future<AgentSettings> agentSetLevel(String level) => _core.agentSetLevel(level: level);
  @override
  Future<AgentSettings> agentSetPaused(bool paused) => _core.agentSetPaused(paused: paused);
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
  Future<void> setMemoryConsent(String id, bool allow) =>
      _core.setMemoryConsent(id: id, allow: allow);
  @override
  Future<void> retryMemorySync(String id) => _core.retryMemorySync(id: id);
  @override
  Future<String> carryText(String id) => _core.carryText(id: id);
  @override
  Future<String> keepCarried(String text, String kind, {required bool deviceOnly}) =>
      _core.keepCarried(text: text, kind: kind, deviceOnly: deviceOnly);
  @override
  String? carriedText(String raw) => _carried(raw);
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
  Future<List<Checkin>> recentCheckins() => _core.recentCheckins();
  @override
  Future<List<Habit>> habits(String day) => _core.habits(day: day);
  @override
  Future<Glance> glance(String today) => _core.glance(today: today);
  @override
  Future<List<DayCard>> yourDays(String today, int count, int offsetMinutes) =>
      _core.yourDays(today: today, count: count, offsetMinutes: offsetMinutes);
  @override
  Future<String> addJournalEntry(String body) => _core.addJournalEntry(body: body);
  @override
  Future<void> editJournalEntry(String id, String body) =>
      _core.editJournalEntry(id: id, body: body);
  @override
  Future<void> shareJournalEntry(String id, bool shared) =>
      _core.shareJournalEntry(id: id, shared: shared);
  @override
  Future<void> deleteJournalEntry(String id) => _core.deleteJournalEntry(id: id);
  @override
  Future<Letter?> sundayLetter(String today, String lang, {required bool write}) =>
      _core.sundayLetter(today: today, lang: lang, write: write);
  @override
  Future<List<RecordItem>> recordItems() => _core.recordItems();
  @override
  Future<String> addRecordItem(String kind, String title, {String? note, String? occurredOn}) =>
      _core.addRecordItem(kind: kind, title: title, note: note, occurredOn: occurredOn);
  @override
  Future<void> shareRecordItem(String id, bool shared) =>
      _core.shareRecordItem(id: id, shared: shared);
  @override
  Future<void> removeRecordItem(String id) => _core.removeRecordItem(id: id);
  @override
  Future<String?> memberName() => _core.memberName();
  @override
  Future<int> sharedWithMiraCount() => _core.sharedWithMiraCount();
  @override
  Future<int> stopSharingEverything() => _core.stopSharingEverything();
  @override
  Future<JourneyPrivacy> journeyPrivacy() => _core.journeyPrivacy();
  @override
  Future<void> setJourneyPrivacy(String part, bool allowed) =>
      _core.setJourneyPrivacy(part_: part, allowed: allowed);
  @override
  Future<String?> journeySyncError(String part) => _core.journeySyncError(part_: part);
  @override
  Future<String> assistantBrain() => _core.assistantBrain();
  @override
  Future<void> setAssistantBrain(String brain) => _core.setAssistantBrain(brain: brain);
  @override
  Future<OwnModel?> ownModel() => _core.ownModel();
  @override
  Future<void> setOwnModel(String url, String model, {String? key}) =>
      _core.setOwnModel(url: url, model: model, key: key);
  @override
  Future<void> clearOwnModel({required bool forgetTalks}) =>
      _core.clearOwnModel(forgetTalks: forgetTalks);
  @override
  Future<List<String>> ownModelProbe(String url, {String? key}) =>
      _core.ownModelProbe(url: url, key: key);
  @override
  List<String> ownModelSuggestions() => _suggestions();
  @override
  bool ownModelIsCloud(String url) => _isCloud(url);
  @override
  Future<AssistantTurn> assistantTurn(String threadId, String text, String lang) =>
      _core.assistantTurn(threadId: threadId, text: text, lang: lang);
  @override
  Future<AssistantReply> assistantAnswer(String threadId, String messageId, String reply) =>
      _core.assistantAnswer(threadId: threadId, messageId: messageId, reply: reply);
  @override
  Future<String> assistantTakeBack(String threadId, String messageId) =>
      _core.assistantTakeBack(threadId: threadId, messageId: messageId);
  @override
  Future<List<ChatLine>> assistantAsk(String kind, String lang, String today) =>
      _core.assistantAsk(kind: kind, lang: lang, today: today);
  @override
  Future<String?> assistantAsked(String kind, String lang, String today, String reply) =>
      _core.assistantAsked(kind: kind, lang: lang, today: today, reply: reply);
  @override
  Future<OwnVoice?> ownVoice() => _core.ownVoice();
  @override
  Future<void> setOwnVoice(
    String url, {
    String? key,
    required String ttsModel,
    required String voice,
    required String sttModel,
  }) => _core.setOwnVoice(url: url, key: key, ttsModel: ttsModel, voice: voice, sttModel: sttModel);
  @override
  Future<void> setOwnVoiceUse({required bool speak, required bool listen}) =>
      _core.setOwnVoiceUse(speak: speak, listen: listen);
  @override
  Future<void> clearOwnVoice() => _core.clearOwnVoice();
  @override
  Future<String> storageMode() => _core.storageMode();
  @override
  Future<void> setStorageMode(String mode) => _core.setStorageMode(mode: mode);
  @override
  Future<bool> cloudAiAccess() => _core.cloudAiAccess();
  @override
  Future<bool> cloudAiOn() => _core.cloudAiOn();
  @override
  Future<bool> cloudAiConsent() => _core.cloudAiConsent();
  @override
  Future<void> setCloudAiConsent(bool on) => _core.setCloudAiConsent(allow: on);
  @override
  Future<String> exportData() => _core.exportData();
  @override
  Future<void> deleteAccount() => _core.deleteAccount();
  @override
  Future<int> indexReviewedKnowledge() => _core.indexReviewedKnowledge();
  @override
  Future<String> addHabit(String name) => _core.addHabit(name: name);
  @override
  Future<void> setHabitDone(String id, String day, bool done) =>
      _core.setHabitDone(id: id, day: day, done: done);
  @override
  Future<void> setHabitSmallVersion(String id, String text) =>
      _core.setHabitSmallVersion(id: id, text: text);
  @override
  Future<void> removeHabit(String id) => _core.removeHabit(id: id);
  @override
  Future<Checkin> saveCheckin(
    String day, {
    int? mood,
    int? energy,
    String? note,
    int? sensoryLoad,
    bool miraReads = true,
  }) => _core.saveCheckin(
    day: day,
    mood: mood,
    energy: energy,
    note: note,
    sensoryLoad: sensoryLoad,
    miraReads: miraReads,
  );

  @override
  Future<Checkin> setDayMode(String day, String? mode) => _core.setDayMode(day: day, mode: mode);
  @override
  Future<Guide> guide() => _core.guide();
  @override
  List<String> guideSectionKinds(String section) => _sectionKinds(section);
  @override
  GentleChecks guideGentleChecks(String body, String kind) => _gentle(body, kind);
  @override
  LinkCandidate? guideSuggestLink(
    String body,
    List<(String, String)> habits,
    List<String> slugs,
    List<String> titles,
  ) => _suggest(body, habits, slugs, titles);
  @override
  Future<void> setGuideLineLink(String id, String? linkType, String? linkRef) =>
      _core.setGuideLineLink(id: id, linkType: linkType, linkRef: linkRef);
  @override
  Future<void> pairGuideLine(String id, String? signId) =>
      _core.pairGuideLine(id: id, signId: signId);
  @override
  Future<void> setGuideLineProvider(String id, bool include) =>
      _core.setGuideLineProvider(id: id, include: include);
  @override
  Future<void> saveGuideVersion() => _core.saveGuideVersion();
  @override
  Future<List<GuideVersion>> guideVersions() => _core.guideVersions();
  @override
  Future<void> restoreGuideVersion(String versionId) =>
      _core.restoreGuideVersion(versionId: versionId);
  @override
  Future<ProviderNote> providerNote(String today, int days) =>
      _core.providerNote(today: today, days: days);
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
  CrisisSignal crisisSignal(String text) => _signal(text);
  @override
  int crisisWindow() => _crisisSpan();
  @override
  bool threadCrisis(List<String> recent) => _marked(recent);
  @override
  ThinkSource thinkSource({
    required CrisisSignal signal,
    required bool deviceOk,
    required bool online,
  }) => _think(signal, deviceOk, online);

  @override
  Future<String?> miraGreeting(String lang) => _core.miraGreeting(lang: lang);
  @override
  Future<String?> miraCheckinReflection({
    int? mood,
    int? energy,
    int? sensoryLoad,
    String? note,
    required String lang,
  }) => _core.miraCheckinReflection(
    mood: mood,
    energy: energy,
    sensoryLoad: sensoryLoad,
    note: note ?? '',
    lang: lang,
  );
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
  Future<CommunityPulse> communityPulse() => _core.communityPulse();
  @override
  Future<bool> hideBots() => _core.hideBots();
  @override
  Future<void> setHideBots(bool hide) => _core.setHideBots(hidden: hide);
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
  Future<PostOutcome> post(
    String spaceId,
    String body, {
    String? parentId,
    String? mediaPath,
    String audience = 'square',
  }) => _core.post(
    spaceId: spaceId,
    parentId: parentId,
    body: body,
    mediaPath: mediaPath,
    audience: audience,
  );
  @override
  Future<NotesInbox> notes() => _core.notes();
  @override
  Future<NoteThreadView> noteThread(String threadId, {String? before}) =>
      _core.noteThread(threadId: threadId, before: before);
  @override
  Future<NoteRequestOutcome> requestNote(String postId, String body, {String? mediaPath}) =>
      _core.requestNote(postId: postId, body: body, mediaPath: mediaPath);

  @override
  Future<NoteRequestOutcome> requestNoteToHandle(String handle, String body, {String? mediaPath}) =>
      _core.requestNoteToHandle(handle: handle, body: body, mediaPath: mediaPath);
  @override
  Future<String?> respondNote(String requestId, bool accept) =>
      _core.respondNote(requestId: requestId, accept: accept);
  @override
  Future<PostOutcome> sendNote(String threadId, String body, {String? mediaPath}) =>
      _core.sendNote(threadId: threadId, body: body, mediaPath: mediaPath);
  @override
  Future<void> blockInThread(String threadId) => _core.blockInThread(threadId: threadId);
  @override
  Future<void> unblock(String key) => _core.unblock(key: key);
  @override
  Future<ReminderPrefs> reminderPrefs() => _core.reminderPrefs();
  @override
  Future<void> saveReminderPrefs(ReminderPrefs prefs) => _core.saveReminderPrefs(prefs: prefs);
  @override
  Future<void> savePushEndpoint(String endpoint, String p256dh, String auth) =>
      _core.savePushEndpoint(endpoint: endpoint, p256Dh: p256dh, auth: auth);
  @override
  Future<void> dropPushEndpoint(String endpoint) => _core.dropPushEndpoint(endpoint: endpoint);
  @override
  Future<void> saveDeviceToken(String platform, String token) =>
      _core.saveDeviceToken(platform: platform, token: token);
  @override
  Future<void> dropDeviceToken(String token) => _core.dropDeviceToken(token: token);
  @override
  Future<String> uploadPhoto(Uint8List bytes) => _core.uploadPhoto(bytes: bytes);
  @override
  Future<String> photoUrl(String path) => _core.photoUrl(path: path);
  @override
  Future<List<LibraryRead>> libraryReads(String lang) => _core.libraryReads(lang: lang);
  @override
  Future<List<KnowledgeTopic>> knowledgeTopics() => _core.knowledgeTopics();
  @override
  Future<bool> knowledgeStaff() => _core.knowledgeStaff();
  @override
  Future<ReviewDesk> knowledgeReview() => _core.knowledgeReview();
  @override
  Future<void> reviewKnowledgeItem(String kind, String key, String action, {String? note}) =>
      _core.reviewKnowledgeItem(kind: kind, key: key, action: action, note: note);
  @override
  Stream<LiveEvent> liveWatch(String topic, {String? id}) => _core.liveWatch(topic: topic, id: id);
  @override
  Future<void> deletePost(String postId) => _core.deletePost(postId: postId);
  @override
  Future<List<CommunityPost>> searchRoom(String spaceId, String query) =>
      _core.searchRoom(spaceId: spaceId, query: query);
  @override
  Future<PostOutcome> shareToSquare(String note) => _core.shareToSquare(note: note);
  @override
  Future<void> reportPost(String postId, String reason, String? note) =>
      _core.reportPost(postId: postId, reason: reason, note: note);
  @override
  Future<PostOutcome> editPost(String postId, String body) =>
      _core.editPost(postId: postId, body: body);
  @override
  Future<List<FeedItemView>> forYouFeed(String today) => _core.forYouFeed(today: today);
  @override
  Future<List<FeedItemView>> followingFeed(String today) => _core.followingFeed(today: today);
  @override
  Future<List<FeedItemView>> followingFeedPage(String today, String? before) =>
      _core.followingFeedPage(today: today, before: before);

  @override
  Future<void> setPostHeld(String postId, bool held) =>
      _core.setPostHeld(postId: postId, held: held);
  @override
  Future<void> setPostSaved(String postId, bool saved) =>
      _core.setPostSaved(postId: postId, saved: saved);
  @override
  Future<void> setHandleMuted(String handle, bool muted) =>
      _core.setHandleMuted(handle: handle, muted: muted);
  @override
  Future<List<String>> mutedHandles() => _core.mutedHandles();
  @override
  Future<void> blockTopic(String key) => _core.blockTopic(key: key);
  @override
  Future<void> unblockTopic(String key) => _core.unblockTopic(key: key);
  @override
  Future<List<String>> topicBlocks() => _core.topicBlocks();
  @override
  Future<List<SharedCheckin>> sharedCheckins() => _core.sharedCheckins();
  @override
  Future<void> markCheckinOpened(String id) => _core.markCheckinOpened(id: id);
  @override
  Future<PostOutcome> shareCheckin(String mood, String? line, String lang) =>
      _core.shareCheckin(mood: mood, line: line, lang: lang);
  @override
  Future<void> setCheckinHeld(String checkinId, bool held) =>
      _core.setCheckinHeld(checkinId: checkinId, held: held);
  @override
  Future<void> takeDownCheckin(String checkinId) => _core.takeDownCheckin(checkinId: checkinId);
  @override
  Future<CommunityProfile> profile(String handle) => _core.profile(handle: handle);
  @override
  Future<void> setHandleFollowing(String handle, bool following) =>
      _core.setHandleFollowing(handle: handle, following: following);

  @override
  Future<void> setHandleBlocked(String handle, bool blocked) =>
      _core.setHandleBlocked(handle: handle, blocked: blocked);

  @override
  Future<PostOutcome> shareMilestone(String spaceId, String milestoneId, String audience) =>
      _core.shareMilestone(spaceId: spaceId, milestoneId: milestoneId, audience: audience);

  @override
  Future<PostOutcome> setAbout(String about) => _core.setAbout(about: about);
  @override
  Future<List<CommunityTopic>> topicList() => _core.topicList();
  @override
  Future<List<TopicView>> topics() => _core.topics();
  @override
  Future<void> addTopic(String key, String source) => _core.addTopic(key: key, source: source);
  @override
  Future<void> removeTopic(String key) => _core.removeTopic(key: key);
  @override
  Future<List<CommunityPost>> savedPosts() => _core.savedPosts();
  @override
  Future<String> markMilestone(String text, String day) =>
      _core.markMilestone(text: text, day: day);
  @override
  Future<void> unmarkMilestone(String id) => _core.unmarkMilestone(id: id);
  @override
  Future<void> milestoneShared(String id, String postId) =>
      _core.milestoneShared(id: id, postId: postId);
  @override
  Future<List<MilestoneView>> milestones() => _core.milestones();
  @override
  Future<bool> privateMomentsOn() => _core.privateMomentsOn();
  @override
  Future<void> setPrivateMomentsOn(bool on) => _core.setPrivateMomentsOn(on_: on);
  @override
  Future<void> appeal(String kind, String id, {String? note}) =>
      _core.appeal(kind: kind, id: id, note: note);
  @override
  Future<void> reportNote(String messageId, String reason, String? note) =>
      _core.reportNote(messageId: messageId, reason: reason, note: note);

  @override
  Future<String> miraThread() => _core.miraThread();
  @override
  Future<List<MiraThreadSummary>> miraThreads() => _core.miraThreads();
  @override
  Future<String> miraNewThread() => _core.miraNewThread();
  @override
  Future<void> deleteMiraThread(String threadId) => _core.deleteMiraThread(threadId: threadId);
  @override
  Future<String> miraTakeBack(String threadId, String messageId) =>
      _core.miraTakeBack(threadId: threadId, messageId: messageId);
  @override
  Future<void> miraFeedback(String messageId, String signal) =>
      _core.miraFeedback(messageId: messageId, signal: signal);
  @override
  Future<List<MiraFeedback>> miraFeedbackFor(List<String> messageIds) =>
      _core.miraFeedbackFor(messageIds: messageIds);
  @override
  Future<MiraPage> miraMessages(String threadId, {String? before}) =>
      _core.miraMessages(threadId: threadId, before: before);
  @override
  Stream<MiraEvent> miraSendWithPhotos(
    String threadId,
    String message,
    String lang,
    List<Uint8List> photos,
  ) => _core.miraSendWithPhotos(threadId: threadId, message: message, lang: lang, photos: photos);
  @override
  Future<void> renameMiraThread(String threadId, String title) =>
      _core.renameMiraThread(threadId: threadId, title: title);
  @override
  Stream<MiraEvent> miraSend(String threadId, String message, String lang) =>
      _core.miraSend(threadId: threadId, message: message, lang: lang);
  @override
  Future<void> miraHoldUnsent({
    required String threadId,
    required String message,
    required String lang,
    required List<Uint8List> photos,
    required CrisisSignal signal,
  }) => _core.miraHoldUnsent(
    threadId: threadId,
    message: message,
    lang: lang,
    photos: photos,
    signal: signal,
  );
  @override
  Future<MiraUnsent?> miraUnsent({String? threadId}) => _core.miraUnsent(threadId: threadId);
  @override
  Future<void> miraClearUnsent(String threadId) => _core.miraClearUnsent(threadId: threadId);
  @override
  Stream<MiraEvent> miraRetryUnsent(String threadId, {bool force = false}) =>
      _core.miraRetryUnsent(threadId: threadId, force: force);
  @override
  Future<String> keepMiraProposal(String messageId, int index, {required bool deviceOnly}) =>
      _core.keepMiraProposal(messageId: messageId, index: index, deviceOnly: deviceOnly);
  @override
  Future<void> declineMiraProposal(String messageId, int index) =>
      _core.declineMiraProposal(messageId: messageId, index: index);
  @override
  Future<VoiceCaps> voiceCaps() => _core.voiceCaps();
  @override
  Future<String> transcribe(Uint8List pcm, int sampleRate, String lang) =>
      _core.transcribe(pcm: pcm, sampleRate: sampleRate, lang: lang);
  @override
  String? voiceListenRoute({
    required bool onDevice,
    required bool server,
    required bool platform,
    required bool consent,
  }) => _listenRoute(onDevice, server, platform, consent);
  @override
  String voiceSpokenText(String markdown) => _spoken(markdown);
  @override
  CallMachine newVoiceCall({bool bufferReplies = false}) {
    final call = VoiceCall();
    if (bufferReplies) call.setBufferReplies(on_: true);
    return _RustCall(call);
  }

  @override
  SpeakPlan voiceSpeakPlan(SpeakFacts facts) => _plan(facts);
  @override
  SpeakSource voiceLineSource(
    SpeakPlan plan,
    String caption,
    List<String> packKeys, {
    required bool isSafety,
  }) => _lineSource(plan, caption, packKeys, isSafety);

  /// The core's answer: the member's own voice (`own@1`, ADR-0014) while
  /// it speaks, otherwise the product server's configured exact-speech voice.
  @override
  Future<String> voiceServerVoice(String lang) => _core.voiceServerVoice(lang: lang);
  @override
  String voicePackVoice(String voice, String? recipe) => _packVoice(voice, recipe);
  @override
  String lipsyncLineKey(String text) => _lineKey(text);
  @override
  Future<SpeechParts> recordedSpeech({
    required String voice,
    required String track,
    required Uint8List wav,
  }) async {
    final stream = SpeechStream(voice: voice);
    await stream.pushWav(index: 0, voice: voice, track: track, wav: wav);
    stream.finish();
    return _RustParts(stream);
  }

  @override
  Future<SpeechParts> serverSpeech({
    required String text,
    required String lang,
    required String voice,
    String? trustedTextId,
  }) async {
    if (voice == ownVoiceId) {
      // The member's own provider (ADR-0014): one part per sentence, each
      // its lip track estimated by the core from the words.
      final parts = await _core.ownSpeech(text: text, lang: lang);
      final stream = SpeechStream(voice: voice);
      for (final (i, p) in parts.indexed) {
        await stream.pushWav(index: i, voice: voice, track: p.track, wav: p.wav);
      }
      stream.finish();
      return _RustParts(stream);
    }
    if (trustedTextId == null) {
      throw StateError('Generated server speech requires a trusted text identity.');
    }
    final permit = await _core.voicePermit(
      trustedTextId: trustedTextId,
      route: 'parts',
      lang: lang,
    );
    if (permit.voice != voice) {
      throw StateError('The server voice changed before the permit was used.');
    }
    // Feed the server's NDJSON as the transport exposes it: where chunks are
    // incremental, exact playback can start with the first sentence instead
    // of waiting for the whole reply to synthesize.
    final stream = SpeechStream(voice: voice);
    return _ServerSpeechParts(
      stream,
      _core.synthesizeWithPermitStream(text: text, lang: lang, permit: permit),
    );
  }

  @override
  LipsyncMachine newLipsyncLine({
    required String caption,
    required String lang,
    required double pace,
    bool silent = false,
    bool exact = false,
  }) => _RustLipsync(
    exact
        ? LipsyncLine.exact(caption: caption, lang: lang)
        : silent
        ? LipsyncLine.silent(caption: caption, lang: lang)
        : LipsyncLine.device(caption: caption, lang: lang, pace: pace),
  );
}

class _RustParts implements SpeechParts {
  _RustParts(this._stream);
  final SpeechStream _stream;

  @override
  Future<SpeechPart?> next() => _stream.nextPart();
  @override
  bool get over => _stream.isOver();
  @override
  void cancel() => _stream.finish();
}

/// A server speech stream whose upstream bytes can be abandoned when the
/// line is stopped. Chunks are pushed one at a time so wire order is exact.
class _ServerSpeechParts implements SpeechParts {
  _ServerSpeechParts(this._stream, Stream<Uint8List> source) {
    _subscription = source.listen(
      (chunk) {
        _subscription.pause();
        _stream.pushBytes(chunk: chunk).catchError((_) {}).whenComplete(() {
          if (!_cancelled) _subscription.resume();
        });
      },
      onError: (_) => _stream.finish(),
      onDone: _stream.finish,
      cancelOnError: true,
    );
  }

  final SpeechStream _stream;
  late final StreamSubscription<Uint8List> _subscription;
  var _cancelled = false;

  @override
  Future<SpeechPart?> next() => _stream.nextPart();
  @override
  bool get over => _stream.isOver();

  @override
  void cancel() {
    if (_cancelled) return;
    _cancelled = true;
    unawaited(_subscription.cancel());
    _stream.finish();
  }
}

class _RustLipsync implements LipsyncMachine {
  _RustLipsync(this._line);
  final LipsyncLine _line;

  @override
  String spokenForm() => _line.spokenForm();
  @override
  void onVoiceStart(double wall) => _line.onVoiceStart(wall: wall);
  @override
  void onWord(int spokenIndex, double wall) => _line.onWord(spokenIndex: spokenIndex, wall: wall);
  @override
  void onVoiceEnd(double wall, {required bool finished}) =>
      _line.onVoiceEnd(wall: wall, finished: finished);
  @override
  LipsyncFrame frame(double wall) => _line.frame(wall: wall);
  @override
  double learnedPace() => _line.learnedPace();
  @override
  void addPart(String track, double at, int index) =>
      _line.addPart(track: track, at: at, index: index);
  @override
  void setComplete() => _line.setComplete();
  @override
  LipsyncFrame frameHeard(double heard) => _line.frameHeard(heard: heard);
  @override
  void stop() => _line.stop();
}

class _RustCall implements CallMachine {
  _RustCall(this._call);
  final VoiceCall _call;

  @override
  List<CallAction> start() => _call.start();
  @override
  List<CallAction> greet(String text) => _call.greet(text: text);
  @override
  List<CallAction> heard(int session, String text, {required bool isFinal}) =>
      _call.heard(session: session, text: text, isFinal: isFinal);
  @override
  List<CallAction> earEnded(int session) => _call.earEnded(session: session);
  @override
  List<CallAction> earFailed(int session, String failure) =>
      _call.earFailed(session: session, failure: failure);
  @override
  List<CallAction> silence(int token) => _call.silence(token: token);
  @override
  List<CallAction> replyBusy(int turn, List<String> tools) =>
      _call.replyBusy(turn: turn, tools: tools);
  @override
  List<CallAction> replyDelta(int turn, String text, {required bool safety}) =>
      _call.replyDelta(turn: turn, text: text, safety: safety);
  @override
  List<CallAction> replyRestart(int turn) => _call.replyRestart(turn: turn);
  @override
  List<CallAction> replyReplace(int turn, String text, {required bool safety}) =>
      _call.replyReplace(turn: turn, text: text, safety: safety);
  @override
  List<CallAction> replyDone(int turn, {required bool ok}) => _call.replyDone(turn: turn, ok: ok);
  @override
  List<CallAction> replyDeadline(int turn) => _call.replyDeadline(turn: turn);
  @override
  List<CallAction> speechStarted(int turn) => _call.speechStarted(turn: turn);
  @override
  List<CallAction> speechEnded(int turn, {required bool finished}) =>
      _call.speechEnded(turn: turn, finished: finished);
  @override
  List<CallAction> tap() => _call.tap();
  @override
  List<CallAction> toggleMute() => _call.toggleMute();
  @override
  List<CallAction> toggleQuiet() => _call.toggleQuiet();
  @override
  List<CallAction> end() => _call.end();
  @override
  CallView view() => _call.view();
}

/// The core's own table (a synchronous call), kept outside the class so the
/// name reaches the binding's function, not the method.
List<String> _sectionKinds(String section) => guideSectionKinds(section: section);
List<String> _suggestions() => ownModelSuggestions();
bool _isCloud(String url) => ownModelIsCloud(url: url);
GentleChecks _gentle(String body, String kind) => guideGentleChecks(body: body, kind: kind);
String? _carried(String raw) => carriedText(raw: raw);
CrisisSignal _signal(String text) => crisisSignal(text: text);
int _crisisSpan() => crisisWindow();
bool _marked(List<String> recent) => threadCrisis(recent: recent);
ThinkSource _think(CrisisSignal signal, bool deviceOk, bool online) =>
    thinkSource(signal: signal, deviceOk: deviceOk, online: online);
String? _listenRoute(bool onDevice, bool server, bool platform, bool consent) =>
    voiceListenRoute(onDevice: onDevice, server: server, platform: platform, consent: consent);
SpeakPlan _plan(SpeakFacts facts) => voiceSpeakPlan(facts: facts);
SpeakSource _lineSource(SpeakPlan plan, String caption, List<String> keys, bool isSafety) =>
    voiceLineSource(plan: plan, caption: caption, packKeys: keys, isSafety: isSafety);
String _spoken(String markdown) => voiceSpokenText(markdown: markdown);
String _packVoice(String voice, String? recipe) => voicePackVoice(voice: voice, recipe: recipe);
String _lineKey(String text) => lipsyncLineKey(text: text);
LinkCandidate? _suggest(
  String body,
  List<(String, String)> habits,
  List<String> slugs,
  List<String> titles,
) => guideSuggestLink(
  body: body,
  habitIds: [for (final h in habits) h.$1],
  habitNames: [for (final h in habits) h.$2],
  exerciseSlugs: slugs,
  exerciseTitles: titles,
);
