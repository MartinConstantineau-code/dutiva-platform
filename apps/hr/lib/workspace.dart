// The app's state over the core: who is signed in, which organization they
// work in, and its people and cases as the core holds them (ADR-0020).
// Reads come from the device's copy, so the app opens offline; a change is
// saved by the core at once and sent on the next sync. No rule lives here:
// the core decides what a member may see and change.

import 'dart:async';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:dutiva_assistant/dutiva_assistant.dart' show AssistantHost;
import 'package:dutiva_l10n/hr.dart';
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

  /// In an organization's workspace.
  ready,
}

/// One person's view of the workspace.
class Workspace extends ChangeNotifier implements AssistantHost {
  Workspace(
    this.core, {
    this.models = const PlatformDeviceModels(),
    Stream<List<ConnectivityResult>>? connectivity,
  }) {
    // Connectivity's return sends queued work without waiting for the next
    // manual retry, foreground transition or periodic sync.
    _connectivitySub = connectivity?.listen((results) {
      if (results.any((r) => r != ConnectivityResult.none)) unawaited(sync());
    });
  }

  StreamSubscription<List<ConnectivityResult>>? _connectivitySub;

  final CorePort core;

  /// What this device can run for the Advisor (ADR-0021).
  final DeviceModels models;

  Stage stage = Stage.opening;
  String? email;
  HrMembership? active;
  List<HrMembership> memberships = const [];

  /// The organizations this owner asked to delete, still theirs to keep.
  List<HrClosingOrganization> closing = const [];
  List<HrPerson> people = const [];
  List<HrCase> cases = const [];
  List<HrTask> tasks = const [];
  List<HrPolicy> policies = const [];
  List<HrFinding> findings = const [];
  List<HrObligation> obligations = const [];
  List<HrScoreSnapshot> scoreHistory = const [];
  List<HrNotification> notifications = const [];
  HrScore? score;

  /// How much the Advisor may do (ADR-0034), and what it prepared.
  @override
  AgentSettings? agent;
  @override
  List<AgentProposal> proposals = const [];

  /// The organization's documents, in the member's language as last read.
  List<HrDocument> documents = const [];
  String _docLang = 'en';

  /// The last sync's problem, shown as a quiet banner; null when it went
  /// through.
  Msg? notice;
  bool syncing = false;

  /// Whether the member may change the organization's records.
  bool get writes => active?.writes ?? false;

  /// Whether the member may open [module] (the core's scope rule).
  bool opens(String module) => active?.modules.contains(module) ?? false;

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
    people = await core.people();
    cases = await core.cases();
    await _readCompliance();
    notifications = await core.notifications();
    documents = await core.documents(_docLang);
    await _readAgent();
  }

  // ── The Advisor's suggestions (ADR-0034) ──────────────────────────

  /// A look the person didn't ask for (the core does nothing below
  /// `prepare` or while paused), then what waits. A failure here never
  /// stops the workspace.
  Future<void> _readAgent() async {
    try {
      await core.agentRun();
      agent = await core.agentSettings();
      proposals = await core.agentProposals();
    } on Object {
      // Kept for the next read.
    }
  }

  /// After a change the Advisor made or took back: the tasks again, the
  /// suggestions again, and the change on its way to the server.
  Future<void> _afterAgent() async {
    await _readCompliance();
    agent = await core.agentSettings();
    proposals = await core.agentProposals();
    notifyListeners();
  }

  @override
  Future<void> setAgentLevel(String level) async {
    await core.agentSetLevel(level);
    await core.agentRun();
    await _afterAgent();
  }

  @override
  Future<void> setAgentPaused(bool paused) async {
    await core.agentSetPaused(paused);
    if (!paused) await core.agentRun();
    await _afterAgent();
  }

  /// Nothing the Advisor prepares may run alone (each is a `record`), so
  /// the switch is never shown; kept for the shared screens.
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

  /// The language document titles are read in.
  Future<void> readDocumentsIn(String lang) async {
    if (lang == _docLang && documents.isNotEmpty) return;
    _docLang = lang;
    documents = await core.documents(lang);
    notifyListeners();
  }

  /// Something was saved through the core directly: lists redraw, and the
  /// change goes to the server.
  void changed() {
    notifyListeners();
    unawaited(sync());
  }

  /// Resolves one sync conflict through the core, rereads the workspace at
  /// once for screens that use its cache, then sends a reapplied change.
  Future<void> resolveConflict(String kind, String id, {required bool useServer}) async {
    if (useServer) {
      await core.useServerRow(kind, id);
    } else {
      await core.keepLocalRow(kind, id);
    }
    await _readLocal();
    notifyListeners();
    unawaited(sync());
  }

  /// People still employed: the headcount templates apply to.
  int get headcount => people.where((p) => p.status != 'terminated').length;

  Future<String> createDocument(HrNewDocument doc) async {
    final id = await core.createDocument(doc);
    documents = await core.documents(_docLang);
    notifyListeners();
    unawaited(sync());
    return id;
  }

  Future<void> _docChanged(Future<void> change) async {
    await change;
    documents = await core.documents(_docLang);
    notifyListeners();
  }

  Future<void> approveDocument(String id) async {
    await _docChanged(core.approveDocument(id));
    unawaited(sync());
  }

  Future<void> archiveDocument(String id) async {
    await _docChanged(core.archiveDocument(id));
    unawaited(sync());
  }

  /// Online; throws the core's [Failure].
  Future<void> sendForSignature(String id, List<HrSigner> signers, String lang) =>
      _docChanged(core.sendForSignature(id, signers, lang));

  /// Online; throws the core's [Failure].
  Future<void> voidSignature(String id) => _docChanged(core.voidSignature(id));

  Future<void> _readCompliance() async {
    tasks = await core.tasks();
    policies = await core.policies();
    findings = await core.findings();
    obligations = await core.obligations();
    score = await core.complianceScore();
    scoreHistory = await core.scoreHistory();
  }

  /// Notifications not read yet.
  int get unread => notifications.where((n) => n.readAt == null).length;

  /// After the code is accepted: the door, then the workspace.
  Future<void> signedIn(String signedInEmail) async {
    email = signedInEmail;
    final door = await core.door();
    await _readLocal();
    stage = door.needsOrganization ? Stage.needsOrganization : Stage.ready;
    notifyListeners();
    if (stage == Stage.ready) unawaited(sync());
    unawaited(readClosing());
  }

  /// Reads the organizations this owner asked to delete (online; nothing
  /// shown when it cannot be read).
  Future<void> readClosing() async {
    try {
      closing = await core.closingOrganizations();
    } on Failure {
      return;
    }
    notifyListeners();
  }

  /// Deletes the active organization (its owner, typing its name): it
  /// leaves this device and the member's list at once. Throws the core's
  /// [Failure].
  Future<void> closeOrganization(String confirmName) async {
    await core.closeOrganization(confirmName);
    await _afterDoor();
  }

  /// Keeps an organization its owner asked to delete; it is the one worked
  /// in again. Throws the core's [Failure].
  Future<void> keepOrganization(String organizationId) async {
    await core.keepOrganization(organizationId);
    await _afterDoor();
  }

  /// Leaves the active organization: it leaves this device at once.
  /// Throws the core's [Failure].
  Future<void> leaveOrganization() async {
    await core.leaveOrganization();
    await _afterDoor();
  }

  Future<void> _afterDoor() async {
    await _readLocal();
    stage = active == null ? Stage.needsOrganization : Stage.ready;
    notifyListeners();
    await readClosing();
    if (stage == Stage.ready) unawaited(sync());
  }

  /// Creates the member's organization. Throws the core's [Failure]
  /// (`rejected` with `waitlist` or `capacity_reached` when full).
  Future<void> createOrganization(String name, String? legalName) async {
    await core.createOrganization(name, legalName);
    await _readLocal();
    stage = active == null ? Stage.needsOrganization : Stage.ready;
    notifyListeners();
    unawaited(sync());
  }

  Future<void> switchTo(String organizationId) async {
    await core.setActiveOrganization(organizationId);
    await _readLocal();
    notifyListeners();
    unawaited(sync());
  }

  Future<void> signOut() async {
    await core.signOut();
    _signedOut();
  }

  /// Deletes the member's account online, then wipes this device. Throws
  /// the core's [Failure] (`last_owner` while one open organization has no
  /// other active owner); post-commit `delete_incomplete` wipes too because
  /// the account is already closed.
  Future<void> deleteAccount() async {
    try {
      await core.deleteAccount();
    } on Failure catch (f) {
      if (f.code == 'delete_incomplete') _signedOut();
      rethrow;
    }
    _signedOut();
  }

  void _signedOut() {
    email = null;
    active = null;
    memberships = const [];
    people = const [];
    cases = const [];
    tasks = const [];
    policies = const [];
    findings = const [];
    obligations = const [];
    scoreHistory = const [];
    notifications = const [];
    documents = const [];
    score = null;
    notice = null;
    stage = Stage.signedOut;
    notifyListeners();
  }

  /// A sync was asked for while one ran: it runs again when that ends, so
  /// a change or connectivity return meanwhile is never lost.
  bool _again = false;

  /// Sends what is queued and reads the organization again. Offline keeps
  /// everything queued and says so; a lost session sends them to sign in
  /// without losing anything.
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
        } on Failure catch (f) {
          notice = switch (f.kind) {
            FailureKind.offline => HrAccess.offline,
            FailureKind.signedOut => HrAccess.signedOut,
            FailureKind.store || FailureKind.storeLocked => HrAccess.storeError,
            _ => HrAccess.serverError,
          };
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

  @override
  void dispose() {
    unawaited(_connectivitySub?.cancel());
    super.dispose();
  }

  Future<String> savePerson(HrPerson person) async {
    final id = await core.savePerson(person);
    people = await core.people();
    notifyListeners();
    unawaited(sync());
    return id;
  }

  Future<String> saveCase(HrCase c) async {
    final id = await core.saveCase(c);
    cases = await core.cases();
    notifyListeners();
    unawaited(sync());
    return id;
  }

  Future<List<HrCaseNote>> caseNotes(String caseId) => core.caseNotes(caseId);

  Future<String> _saved(Future<String> save) async {
    final id = await save;
    await _readCompliance();
    notifyListeners();
    unawaited(sync());
    return id;
  }

  Future<String> saveTask(HrTask t) => _saved(core.saveTask(t));
  Future<String> savePolicy(HrPolicy p) => _saved(core.savePolicy(p));
  Future<String> saveFinding(HrFinding f) => _saved(core.saveFinding(f));
  Future<String> saveObligation(HrObligation o) => _saved(core.saveObligation(o));

  /// Marks one notification read, or all. Throws the core's [Failure]
  /// (offline: it needs the network).
  Future<void> markRead(String? id) async {
    await core.markNotificationsRead(id);
    notifications = await core.notifications();
    notifyListeners();
  }

  Future<void> addCaseNote(String caseId, String body) async {
    await core.addCaseNote(caseId, body);
    notifyListeners();
    unawaited(sync());
  }

  HrPerson? person(String? id) {
    if (id == null) return null;
    for (final p in people) {
      if (p.id == id) return p;
    }
    return null;
  }
}

/// The sentence for a rule the core refused, by its code.
Msg ruleMessage(Failure f) {
  if (f.kind != FailureKind.invalidHr) return HrAccess.ruleGeneric;
  return switch (f.code) {
    'blank_name' => HrAccess.ruleBlankName,
    'blank_title' => HrAccess.ruleBlankTitle,
    'blank_note' => HrAccess.ruleBlankNote,
    'bad_email' => HrAccess.ruleBadEmail,
    'bad_date' => HrAccess.ruleBadDate,
    'ends_before_start' => HrAccess.ruleEndsBeforeStart,
    'not_allowed' => HrAccess.ruleNotAllowed,
    'too_long' => HrAccess.ruleTooLong,
    'bad_manager' => HrAccess.ruleBadManager,
    'not_conflicted' => HrAccess.conflictResolved,
    'application_withdrawn' => HrHiring.withdrawnNote,
    'bad_status' => HrHiring.badStatus,
    _ => HrAccess.ruleGeneric,
  };
}
