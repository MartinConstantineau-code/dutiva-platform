// The app's view of the member's vault: one ChangeNotifier over the core.
// Screens read from it and call its methods; the core holds the rules.

import 'dart:async';
import 'dart:io';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:dutiva_bridge/wellness.dart';
import 'package:dutiva_device_ai/dutiva_device_ai.dart' show DeviceAi, NoDeviceAi;
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import 'core_port.dart';
import 'mira_device.dart';
import 'native_push.dart';
import 'mira.dart';
import 'voice.dart';

class Vault extends ChangeNotifier {
  Vault(
    this._core, {
    this.preview = false,
    DateTime Function()? now,
    this.connectivity,
    this.device = const NoDeviceAi(),
    this.nativePush,
  }) : _now = now ?? DateTime.now {
    // The network's return sends the held crisis turn (ADR-0005,
    // decision 3) — it never waits for the next sync.
    _connSub = connectivity?.listen((results) {
      if (results.any((r) => r != ConnectivityResult.none)) unawaited(mira.retryUnsent());
    });
  }

  StreamSubscription<List<ConnectivityResult>>? _connSub;

  /// The connectivity events the app's sync trigger shares. The platform's
  /// stream is broadcast; tests inject a broadcast stream too.
  final Stream<List<ConnectivityResult>>? connectivity;

  final CorePort _core;
  final DateTime Function() _now;

  /// The model on this device (ADR-0018): Mira's mind when she thinks
  /// here, and the shared "Where Mira thinks" screen's.
  final DeviceAi device;

  /// Native push registration on Android/iOS; null in tests or previews.
  final NativePushPort? nativePush;

  /// The clock (a fixed one in tests).
  DateTime get now => _now();

  /// How much Mira may do (ADR-0034), and what she offers this week. The
  /// shared screens reach these through `MiraHost` (assistant.dart): a
  /// memory's own `decline` is already the vault's.
  AgentSettings? agent;
  List<AgentProposal> proposals = const [];

  /// Mira's conversation: online, held by the server. A guide line she
  /// proposes is added through the vault, so the guide shows it at once.
  late final mira = MiraConversation(
    _core,
    preview: preview,
    addGuideLine: keepMiraGuideLine,
    device: device,
  );

  /// Where the app listens and speaks (ADR-0003), and what it reads aloud.
  late final speech = Speech(_core, preview: preview);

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

  /// The member's habits, each ticked or not today.
  List<Habit> habits = const [];

  /// The last seven days, and the days before today ([dayCount] of them).
  Glance? glance;
  List<DayCard> days = const [];
  int dayCount = 7;

  /// The check-ins the device keeps (twelve weeks, S3a): what Story's
  /// mood chart reads, newest first.
  List<Checkin> history = const [];

  /// "Earlier days": fourteen more.
  Future<void> moreDays() async {
    // The count moves only once the days are in: a failed fetch leaves
    // "Earlier days" there to try again.
    final next = dayCount + 14;
    days = await _core.yourDays(todayKey, next, _offset);
    dayCount = next;
    notifyListeners();
  }

  /// The member's offset from UTC, so a journal entry falls on their day.
  int get _offset => _now().timeZoneOffset.inMinutes;

  /// Your record, newest first.
  List<RecordItem> record = const [];

  /// How many pages, record items and check-ins Mira may read (Your
  /// data). A part whose journey switch is off counts nothing.
  int sharedCount = 0;

  /// Which parts of the journey Mira may read (S7): one switch per part,
  /// all open until the member closes one.
  JourneyPrivacy journeyPrivacy = const JourneyPrivacy(
    moodChart: true,
    milestones: true,
    journal: true,
    patterns: true,
  );

  /// The server refusal currently held for each conflicted journey part,
  /// keyed by part. Transport state, never member-facing copy itself.
  Map<String, String> journeySyncErrors = const {};

  /// Opens or closes one part of the journey to Mira; the count and the
  /// switches reload with it.
  Future<void> setJourneyPrivacy(String part, bool allowed) =>
      _change(() => _core.setJourneyPrivacy(part, allowed));

  /// Stops Mira reading all of them at once; each page is withdrawn from
  /// her index with the sync that follows.
  Future<int> stopSharingEverything() => _change(_core.stopSharingEverything);

  /// Erases the account on the server; then this device forgets it all.
  Future<void> deleteAccount() async {
    try {
      await _core.deleteAccount();
    } on Failure catch (f) {
      if (f.code == 'delete_incomplete') await _afterAccountErasure();
      rethrow;
    }
    await _afterAccountErasure();
  }

  Future<void> _afterAccountErasure() async {
    try {
      await nativePush?.forgetLocal();
    } finally {
      await _forget();
    }
  }

  /// What the app held for the member beyond the core's vault: Mira's
  /// conversation, the greeting, the letter, a guide edit not yet kept,
  /// how far back the days go, and a "Download my data" copy left in the
  /// device's cache.
  Future<void> _forget() async {
    mira
      ..threadId = null
      ..messages = const []
      ..unsent = null
      ..draft.clear();
    email = null;
    syncFailure = null;
    greeting = null;
    letter = null;
    guideChanged = false;
    dayCount = 7;
    unawaited(_forgetExports());
    await _reload();
  }

  /// The share sheet's copy waits in the cache for the app that took it;
  /// signing out or erasing the account clears it (a device only: the
  /// browser hands the copy over from memory).
  static Future<void> _forgetExports() async {
    if (kIsWeb) return;
    try {
      final dir = await getTemporaryDirectory();
      await for (final old in dir.list()) {
        if (old is File && old.path.contains('dutiva-wellness-export-')) await old.delete();
      }
    } on Object catch (e) {
      debugPrint('wellness: export copies not cleared: ${e.runtimeType}');
    }
  }

  /// This week's Sunday letter, when the member has it turned on.
  Letter? letter;

  /// Asks for the week's letter: Mira writes it the first time the app
  /// opens on a Sunday (with the letter on); the week after keeps it.
  Future<void> loadLetter(String lang, {required bool on}) async {
    if (!on || preview || !signedIn) {
      if (letter != null) {
        letter = null;
        notifyListeners();
      }
      return;
    }
    try {
      letter = await _core.sundayLetter(todayKey, lang, write: true);
      // On this device's model the app writes it (the core asks, keeps).
      if (letter == null && await _core.assistantBrain() == 'device') {
        if (await deviceMiraAsk(_core, device, 'letter', lang, todayKey) != null) {
          letter = await _core.sundayLetter(todayKey, lang, write: false);
        }
      }
    } on Failure {
      letter = null;
    }
    notifyListeners();
  }

  /// The core, for the online screens (exercises, paths, the community),
  /// which read from the server each time they open.
  CorePort get core => _core;

  /// Mira's greeting for the member arriving, once fetched (none while it
  /// loads or when she has nothing: Today shows its own line then).
  String? greeting;

  /// Asks Mira for her greeting, as the web does each time Today opens.
  Future<void> loadGreeting(String lang) async {
    if (preview || !signedIn) return;
    try {
      greeting = await _core.assistantBrain() == 'device'
          ? await deviceMiraAsk(_core, device, 'greeting', lang, todayKey)
          : await _core.miraGreeting(lang);
    } on Failure {
      greeting = null;
    }
    notifyListeners();
  }

  /// The member's field guide.
  Guide guide = const Guide(lines: [], shared: []);

  List<GuideLine> linesIn(String section) =>
      guide.lines.where((l) => l.section == section).toList();

  /// Day modes have lines: Today offers the day's mode (the web's hasModes).
  bool get hasModes => linesIn('s4').isNotEmpty;

  /// The hard-day card has something on it: Today links to it.
  bool get hasHardDayCard => linesIn('s6').isNotEmpty;

  /// The member's notes for a day mode (a line with no mode counts as
  /// steady, as on the web).
  List<GuideLine> modeLines(String mode) =>
      linesIn('s4').where((l) => (l.mode ?? 'steady') == mode).toList();

  /// The kinds a section takes, from the core (the default first).
  List<String> sectionKinds(String section) => _core.guideSectionKinds(section);

  /// The core's gentle checks on a line being written.
  GentleChecks gentleChecks(String body, String kind) => _core.guideGentleChecks(body, kind);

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
    // The server row belongs to the account being left: this device must
    // stop receiving its wakes even when another account signs in later.
    // A network failure never traps the member in the account.
    try {
      await nativePush?.unsubscribe();
    } on Object catch (e) {
      debugPrint('wellness: native push not dropped before sign-out: ${e.runtimeType}');
    }
    await _core.signOut();
    await _forget();
  }

  // Each change lands on the device at once and syncs in the background.
  // Failures (a Failure) reach the caller to explain.

  Future<String> remember(NewMemory memory) => _change(() => _core.remember(memory));
  Future<void> setMemoryConsent(String id, bool allow) =>
      _change(() => _core.setMemoryConsent(id, allow));
  Future<void> retryMemorySync(String id) => _change(() => _core.retryMemorySync(id));

  /// The words to carry to another app (ADR-0002; the core decides which
  /// memories may go).
  Future<String> carryText(String id) => _core.carryText(id);

  /// Keeps what the member carried in, after "Keep it".
  Future<String> keepCarried(String text, String kind, {required bool deviceOnly}) =>
      _change(() => _core.keepCarried(text, kind, deviceOnly: deviceOnly));

  /// Shared text as the member will see it; null when nothing is left.
  String? carriedText(String raw) => _core.carriedText(raw);
  Future<void> confirm(String id) => _change(() => _core.confirmMemory(id));
  Future<void> decline(String id) => _change(() => _core.declineMemory(id));
  Future<void> forget(String id) => _change(() => _core.forgetMemory(id));
  Future<void> answerReview(String id, bool stillTrue) =>
      _change(() => _core.answerMemoryReview(id, stillTrue));

  /// Picks today's mode (or clears it). Only the mode goes out.
  Future<Checkin> setDayMode(String? mode) => _change(() => _core.setDayMode(todayKey, mode));
  Future<String> addHabit(String name) => _change(() => _core.addHabit(name));
  Future<void> setHabitDone(String id, bool done) =>
      _change(() => _core.setHabitDone(id, todayKey, done));
  Future<void> setHabitSmallVersion(String id, String text) =>
      _change(() => _core.setHabitSmallVersion(id, text));
  Future<void> removeHabit(String id) => _change(() => _core.removeHabit(id));

  Future<String> addJournalEntry(String body) => _change(() => _core.addJournalEntry(body));
  Future<void> editJournalEntry(String id, String body) =>
      _change(() => _core.editJournalEntry(id, body));
  Future<void> shareJournalEntry(String id, bool shared) =>
      _change(() => _core.shareJournalEntry(id, shared));
  Future<void> deleteJournalEntry(String id) => _change(() => _core.deleteJournalEntry(id));

  Future<String> addRecordItem(String kind, String title, {String? note, String? occurredOn}) =>
      _change(() => _core.addRecordItem(kind, title, note: note, occurredOn: occurredOn));
  Future<void> shareRecordItem(String id, bool shared) =>
      _change(() => _core.shareRecordItem(id, shared));
  Future<void> removeRecordItem(String id) => _change(() => _core.removeRecordItem(id));

  Future<String> addGuideLine(String section, String body, {String? kind, String? mode}) =>
      _guide(() => _core.addGuideLine(section, body, kind: kind, mode: mode));
  Future<void> editGuideLine(String id, String body, String kind) =>
      _guide(() => _core.editGuideLine(id, body, kind));
  Future<void> affirmGuideLine(String id) => _guide(() => _core.affirmGuideLine(id));
  Future<void> removeGuideLine(String id) => _guide(() => _core.removeGuideLine(id));
  Future<void> setGuideLineLink(String id, String? linkType, String? linkRef) =>
      _guide(() => _core.setGuideLineLink(id, linkType, linkRef));
  Future<void> pairGuideLine(String id, String? signId) =>
      _guide(() => _core.pairGuideLine(id, signId));
  Future<void> setGuideLineProvider(String id, bool include) =>
      _guide(() => _core.setGuideLineProvider(id, include));

  /// The guide changed since its last kept version.
  bool guideChanged = false;

  Future<T> _guide<T>(Future<T> Function() call) {
    guideChanged = true;
    return _change(call);
  }

  /// Keeps a version when the guide changed (on leaving it, as the web).
  Future<void> keepGuideVersion() async {
    if (!guideChanged || preview) return;
    guideChanged = false;
    try {
      await _core.saveGuideVersion();
    } on Failure {
      guideChanged = true;
    }
  }

  Future<void> restoreGuideVersion(String id) => _change(() => _core.restoreGuideVersion(id));

  /// FG5: what a move being written names that it could link to.
  LinkCandidate? suggestLink(String body, List<String> slugs, List<String> titles) =>
      _core.guideSuggestLink(body, [for (final h in habits) (h.id, h.name)], slugs, titles);
  Future<void> setSectionShared(String section, bool shared) =>
      _guide(() => _core.setGuideSectionShared(section, shared));

  /// Adds a line Mira proposed, in the member's final words.
  Future<String> keepMiraGuideLine(String messageId, int index, String body) =>
      _guide(() => _core.keepMiraGuideLine(messageId, index, body));

  /// Saves today's check-in, replacing its mood, energy, sensory load and note.
  Future<Checkin> saveCheckin({
    int? mood,
    int? energy,
    String? note,
    int? sensoryLoad,
    bool miraReads = true,
  }) => _change(
    () => _core.saveCheckin(
      todayKey,
      mood: mood,
      energy: energy,
      note: note,
      sensoryLoad: sensoryLoad,
      miraReads: miraReads,
    ),
  );

  Future<T> _change<T>(Future<T> Function() call) async {
    try {
      return await call();
    } finally {
      await _reload();
      unawaited(sync());
    }
  }

  /// A sync was asked for while one ran: it runs again when that ends, so
  /// a change made meanwhile is never left waiting for the next trigger.
  bool _again = false;

  Future<void> sync() async {
    if (!signedIn || preview || closed) return;
    if (syncing) {
      _again = true;
      return;
    }
    syncing = true;
    notifyListeners();
    try {
      do {
        _again = false;
        try {
          await _core.sync();
          syncFailure = null;
          // A sync that landed proves the network: the held crisis turn goes.
          unawaited(mira.retryUnsent());
          unawaited(nativePush?.syncRegistered());
        } on Failure catch (f) {
          syncFailure = f;
          _again = false;
          if (f.kind == FailureKind.signedOut) {
            // The vault and its queue stay; signing in again resumes them.
            email = await _core.signedInEmail();
          }
        }
      } while (_again && signedIn);
    } finally {
      syncing = false;
      await _reload();
    }
  }

  Future<void> _reload() async {
    lastSyncAt = await _core.lastSyncAt();
    unawaited(mira.refreshUnsent());
    memories = await _core.memories();
    _due = await _core.memoriesDueForReview();
    today = await _core.checkin(todayKey);
    history = await _core.recentCheckins();
    guide = await _core.guide();
    habits = await _core.habits(todayKey);
    glance = await _core.glance(todayKey);
    days = await _core.yourDays(todayKey, dayCount, _offset);
    record = await _core.recordItems();
    sharedCount = await _core.sharedWithMiraCount();
    journeyPrivacy = await _core.journeyPrivacy();
    final journeyErrors = <String, String>{};
    for (final part in const ['mood_chart', 'milestones', 'journal', 'patterns']) {
      final error = await _core.journeySyncError(part);
      if (error != null) journeyErrors[part] = error;
    }
    journeySyncErrors = journeyErrors;
    await _readAgent();
    notifyListeners();
  }

  // ── Mira's suggestions (ADR-0034) ───────────────────────────────────

  /// A look the member didn't ask for (the core does nothing below
  /// `prepare` or while paused), then what waits. Never in the preview,
  /// and never in the way of the day.
  Future<void> _readAgent() async {
    if (preview || !signedIn) return;
    try {
      await _core.agentRun();
      agent = await _core.agentSettings();
      proposals = await _core.agentProposals();
    } on Object {
      // Kept for the next read.
    }
  }

  Future<void> setAgentLevel(String level) async {
    await _core.agentSetLevel(level);
    await _reload();
  }

  Future<void> setAgentPaused(bool paused) async {
    await _core.agentSetPaused(paused);
    await _reload();
  }

  Future<AgentRun> agentAsk() async {
    final run = await _core.agentAsk();
    await _reload();
    return run;
  }

  Future<AgentProposal> agentApprove(String id) async {
    try {
      return await _core.agentApprove(id);
    } finally {
      await _reload();
    }
  }

  Future<void> agentDecline(String id) async {
    await _core.agentDecline(id);
    await _reload();
  }

  Future<void> agentLater(String id) async {
    try {
      await _core.agentLater(id);
    } finally {
      await _reload();
    }
  }

  Future<void> agentMute(String id) async {
    try {
      await _core.agentMute(id);
    } finally {
      await _reload();
    }
  }

  Future<void> agentUnmute(String action) async {
    try {
      await _core.agentUnmute(action);
    } finally {
      await _reload();
    }
  }

  Future<void> agentSetWeekly(int? day) async {
    try {
      await _core.agentSetWeekly(day);
    } finally {
      await _reload();
    }
  }

  Future<AgentProposal> agentUndo(String id) async {
    try {
      return await _core.agentUndo(id);
    } finally {
      await _reload();
    }
  }

  Future<List<AgentProposal>> agentLog() => _core.agentLog(200);

  /// Stops everything this vault runs on its own (the reconnect retry,
  /// Mira's timers and turn, the voice) without disposing it: the app is
  /// leaving this server (ADR-0012), and widgets may still read it until
  /// the next boot replaces them. After it, no request goes out from it.
  Future<void> close() async {
    closed = true;
    await _connSub?.cancel();
    _connSub = null;
    await mira.stop();
    mira.unwatchUnsent();
    // Her voice and the mic stop, as when the app goes to the background.
    speech.appPaused();
    await speech.stopReading();
  }

  /// Closed ([close]): it no longer syncs.
  bool closed = false;

  @override
  void dispose() {
    unawaited(_connSub?.cancel());
    super.dispose();
  }
}
