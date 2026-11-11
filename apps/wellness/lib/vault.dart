// The app's view of the member's vault: one ChangeNotifier over the core.
// Screens read from it and call its methods; the core holds the rules.

import 'dart:async';

import 'package:dutiva_bridge/dutiva_bridge.dart';
import 'package:flutter/foundation.dart';

import 'core_port.dart';
import 'mira.dart';

class Vault extends ChangeNotifier {
  Vault(this._core, {this.preview = false, DateTime Function()? now}) : _now = now ?? DateTime.now;

  final CorePort _core;
  final DateTime Function() _now;

  /// The clock (a fixed one in tests).
  DateTime get now => _now();

  /// Mira's conversation: online, held by the server. A guide line she
  /// proposes is added through the vault, so the guide shows it at once.
  late final mira = MiraConversation(_core, preview: preview, addGuideLine: keepMiraGuideLine);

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
      greeting = await _core.miraGreeting(lang);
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
    await _core.signOut();
    mira
      ..threadId = null
      ..messages = const []
      ..draft.clear();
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

  /// Picks today's mode (or clears it). Only the mode goes out.
  Future<Checkin> setDayMode(String? mode) => _change(() => _core.setDayMode(todayKey, mode));

  Future<String> addGuideLine(String section, String body, {String? kind, String? mode}) =>
      _change(() => _core.addGuideLine(section, body, kind: kind, mode: mode));
  Future<void> editGuideLine(String id, String body, String kind) =>
      _change(() => _core.editGuideLine(id, body, kind));
  Future<void> affirmGuideLine(String id) => _change(() => _core.affirmGuideLine(id));
  Future<void> removeGuideLine(String id) => _change(() => _core.removeGuideLine(id));
  Future<void> setGuideLineLink(String id, String? linkType, String? linkRef) =>
      _change(() => _core.setGuideLineLink(id, linkType, linkRef));
  Future<void> pairGuideLine(String id, String? signId) =>
      _change(() => _core.pairGuideLine(id, signId));

  /// FG5: what a move being written names that it could link to.
  LinkCandidate? suggestLink(String body, List<String> slugs, List<String> titles) =>
      _core.guideSuggestLink(body, slugs, titles);
  Future<void> setSectionShared(String section, bool shared) =>
      _change(() => _core.setGuideSectionShared(section, shared));

  /// Adds a line Mira proposed, in the member's final words.
  Future<String> keepMiraGuideLine(String messageId, int index, String body) =>
      _change(() => _core.keepMiraGuideLine(messageId, index, body));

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
    guide = await _core.guide();
    notifyListeners();
  }
}
