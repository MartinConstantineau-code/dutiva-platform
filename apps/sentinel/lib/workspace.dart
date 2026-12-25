// The app's state over the core: who is signed in, which organization's
// estate they work in, and what the core holds of it (ADR-0024). Reads come
// from the device's copy, so the app opens offline; a change is saved by the
// core at once and sent on the next sync. No rule lives here: the core
// decides, the server writes every verdict, and refusals come back as codes.

import 'dart:async';

import 'package:dutiva_assistant/dutiva_assistant.dart' show AssistantHost;
import 'package:dutiva_l10n/sentinel.dart';
import 'package:flutter/foundation.dart';

import 'core_port.dart';
import 'device_model.dart';

/// Where the person is.
enum Stage {
  /// Opening the device's copy.
  opening,

  /// Nobody signed in on this device.
  signedOut,

  /// Signed in, in no organization yet: the door asks them to name one.
  needsOrganization,

  /// At an organization's estate.
  ready,
}

/// Today as `YYYY-MM-DD`, from [now] or the device's clock.
String dayOf([DateTime? now]) {
  final d = now ?? DateTime.now();
  String two(int n) => n.toString().padLeft(2, '0');
  return '${d.year}-${two(d.month)}-${two(d.day)}';
}

/// One person's view of the estate.
class Workspace extends ChangeNotifier implements AssistantHost {
  Workspace(this.core, {this.now, this.models = const PlatformDeviceModels()});

  final CorePort core;

  /// The models this device can run for Vigil.
  final DeviceModels models;

  /// The clock, for a test; the device's otherwise.
  final DateTime Function()? now;

  DateTime get clock => (now ?? DateTime.now)();

  Stage stage = Stage.opening;
  String? email;
  SentinelMembership? active;
  List<SentinelMembership> memberships = const [];
  List<SentinelAsset> assets = const [];
  List<SentinelCheck> checks = const [];
  List<SentinelWatchItem> watchItems = const [];
  List<SentinelFinding> findings = const [];
  List<SentinelRiskAccept> riskAccepts = const [];
  List<SentinelAttestation> attestations = const [];
  List<SentinelPostureMark> marks = const [];
  List<SentinelSweepRun> runs = const [];
  List<SentinelSuggestion> suggestions = const [];
  List<SentinelIntelItem> intel = const [];
  List<SentinelImport> imports = const [];
  List<SentinelMemory> memories = const [];

  /// How much Vigil may do (ADR-0034), and what it prepared.
  @override
  AgentSettings? agent;
  @override
  List<AgentProposal> proposals = const [];

  /// The review queue's items not already waiting as one of Vigil's
  /// suggestions (those are approved from the suggestions card).
  List<SentinelSuggestion> get reviewQueue => [
    for (final s in suggestions)
      if (!proposals.any(
        (p) => p.action == 'sentinel.server_suggestion' && p.subject.first == s.id,
      ))
        s,
  ];

  /// Why an emailed sign-in link was refused, shown once on the sign-in screen.
  Failure? linkFailure;

  /// The last sync's problem, shown quietly; null when it went through.
  Msg? notice;
  bool syncing = false;

  /// Whether this member is an owner or admin.
  bool get manages => active?.manages ?? false;

  /// Opens from the device's copy, then syncs in the background.
  Future<void> load() async {
    email = await core.signedInEmail();
    if (email == null) {
      stage = Stage.signedOut;
      notifyListeners();
      return;
    }
    await _readLocal();
    stage = active == null ? Stage.needsOrganization : Stage.ready;
    notifyListeners();
    unawaited(sync());
  }

  Future<void> _readLocal() async {
    memberships = await core.memberships();
    active = await core.activeMembership();
    assets = await core.assets(includeArchived: true);
    checks = await core.checks();
    watchItems = await core.watchItems();
    findings = await core.findings();
    riskAccepts = await core.riskAccepts();
    attestations = await core.attestations();
    marks = await core.postureMarks();
    runs = await core.sweepRuns();
    suggestions = await core.suggestions();
    intel = await core.intel();
    imports = await core.imports();
    memories = await core.memories();
    await _readAgent();
  }

  // ── Vigil's suggestions (ADR-0034) ────────────────────────────────

  /// A look the member didn't ask for (the core does nothing below
  /// `prepare` or while paused), then what waits. A failure here never
  /// stops the estate.
  Future<void> _readAgent() async {
    try {
      await core.agentRun();
      agent = await core.agentSettings();
      proposals = await core.agentProposals();
    } on Object {
      // Kept for the next read.
    }
  }

  Future<void> _afterAgent() async {
    await _readLocalQuiet();
    await _readAgent();
    notifyListeners();
  }

  Future<void> _readLocalQuiet() async {
    try {
      findings = await core.findings();
      riskAccepts = await core.riskAccepts();
      attestations = await core.attestations();
      suggestions = await core.suggestions();
    } on Object {
      // The device's copy stays as it was shown.
    }
  }

  @override
  Future<void> setAgentLevel(String level) async {
    await core.agentSetLevel(level);
    await _afterAgent();
  }

  @override
  Future<void> setAgentPaused(bool paused) async {
    await core.agentSetPaused(paused);
    await _afterAgent();
  }

  /// Nothing Vigil prepares may run alone, so the switch is never shown.
  @override
  Future<void> setAgentAct(bool on) async {}

  @override
  Future<AgentRun> agentAsk() async {
    final run = await core.agentAsk();
    await _afterAgent();
    return run;
  }

  @override
  Future<AgentProposal> approve(String id) async {
    final p = await core.agentApprove(id);
    await _afterAgent();
    unawaited(sync());
    return p;
  }

  @override
  Future<void> decline(String id) async {
    await core.agentDecline(id);
    await _afterAgent();
    unawaited(sync());
  }

  @override
  Future<void> later(String id) async {
    await core.agentLater(id);
    await _afterAgent();
  }

  @override
  Future<void> mute(String id) async {
    await core.agentMute(id);
    await _afterAgent();
  }

  @override
  Future<void> unmute(String action) async {
    await core.agentUnmute(action);
    await _afterAgent();
  }

  @override
  Future<void> setWeekly(int? day) async {
    await core.agentSetWeekly(day);
    await _afterAgent();
  }

  @override
  Future<AgentProposal> undo(String id) async {
    final p = await core.agentUndo(id);
    await _afterAgent();
    unawaited(sync());
    return p;
  }

  @override
  Future<List<AgentProposal>> agentLog() => core.agentLog(200);

  /// The asset with [id], if it is here.
  SentinelAsset? asset(String? id) => assets.where((a) => a.id == id).firstOrNull;

  /// Signs in from the emailed link's landing address.
  Future<void> acceptLink(String url) async {
    await core.acceptLink(url);
    final signedInEmail = await core.signedInEmail();
    if (signedInEmail != null) await signedIn(signedInEmail);
  }

  /// After the code is accepted: the door, then the estate.
  Future<void> signedIn(String signedInEmail) async {
    email = signedInEmail;
    final door = await core.door();
    await _readLocal();
    stage = door.needsOrganization ? Stage.needsOrganization : Stage.ready;
    notifyListeners();
    if (stage == Stage.ready) unawaited(sync());
  }

  /// Creates the member's organization. Throws the core's [Failure].
  Future<void> createOrganization(String name) async {
    await core.createOrganization(name);
    await _afterDoor();
  }

  /// Leaves the active organization. Throws the core's [Failure].
  Future<void> leaveOrganization() async {
    await core.leaveOrganization();
    await _afterDoor();
  }

  Future<void> switchTo(String organizationId) async {
    await core.setActiveOrganization(organizationId);
    await _readLocal();
    notifyListeners();
    unawaited(sync());
  }

  Future<void> _afterDoor() async {
    await _readLocal();
    stage = active == null ? Stage.needsOrganization : Stage.ready;
    notifyListeners();
    if (stage == Stage.ready) unawaited(sync());
  }

  /// The door read again (a role, the scan ceiling, a deletion asked).
  Future<void> refreshDoor() async {
    await core.door();
    await changed();
  }

  Future<void> signOut() async {
    await core.signOut();
    email = null;
    active = null;
    memberships = const [];
    assets = const [];
    checks = const [];
    watchItems = const [];
    findings = const [];
    riskAccepts = const [];
    attestations = const [];
    marks = const [];
    runs = const [];
    suggestions = const [];
    intel = const [];
    imports = const [];
    memories = const [];
    notice = null;
    stage = Stage.signedOut;
    notifyListeners();
  }

  /// Deletes the member's own account, then this device's copy: they are
  /// signed out. Throws the core's [Failure] (`last_owner`).
  Future<void> deleteAccount() async {
    await core.deleteAccount();
    await signOut();
  }

  /// A change went through the core: the lists redraw, and it goes to the
  /// server on a sync.
  Future<void> changed() async {
    await _readLocal();
    notifyListeners();
    unawaited(sync());
  }

  /// A sync asked for while one runs follows it once, so a change or
  /// connectivity return meanwhile is never lost.
  bool _again = false;

  /// Sends what is queued and reads the estate again. Offline keeps the
  /// device's copy as it is, with a quiet word.
  Future<void> sync() async {
    if (stage == Stage.signedOut) return;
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
          await core.sync();
          notice = null;
        } on Failure {
          notice = SentinelCommon.syncFailed;
          // A failed attempt settles the triggers that arrived during it;
          // the next connectivity, foreground, periodic or manual trigger tries.
          _again = false;
        }
      } while (_again && stage != Stage.signedOut);
    } finally {
      syncing = false;
      try {
        await _readLocal();
        if (stage == Stage.ready && active == null) stage = Stage.needsOrganization;
        if (stage == Stage.needsOrganization && active != null) stage = Stage.ready;
      } on Failure {
        // The device's copy stays as it was shown.
      }
      notifyListeners();
    }
  }
}
