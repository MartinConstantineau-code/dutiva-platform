// The widget tests' in-memory core double. It is test-only: production
// builds require the product's live backend and never open it. It keeps the
// estate in memory under the core's own codes, so every screen can be
// tried; nothing is saved past the tab or sent anywhere. It starts empty
// (no app ships a demo, ADR-0019 decision 5). Findings, severities and
// every verdict are the server's (AGENTS.md rule 3): this never makes one
// up. A scan, a probe, a proof, an imported report, Vigil and the export
// say they are not in this build instead. A build with a server never
// reaches this file: main.dart's const check leaves it out. The widget
// tests' fake extends it. The rules themselves are tested in Rust
// (`sentinel_tests.rs`).

import 'dart:typed_data';

import 'package:dutiva_assistant/stand_in.dart';

import 'package:dutiva_sentinel/core_port.dart';

/// The local tester the stand-in is signed in as: no real address.
const localTester = 'tester@local.test';

/// The stand-in's word for a call only the server can answer.
const testingBuildCode = 'testing_build';

/// Thrown for a call only the server (or the core's own turn building)
/// can answer: said plainly, never a made-up result.
const notInThisBuild = Failure(kind: FailureKind.server, code: testingBuildCode);

/// A refusal under the core's code.
Failure refuse(String code) => Failure(kind: FailureKind.invalidSentinel, code: code);

/// The estate kept in memory, under the core's codes.
class LocalCore implements CorePort {
  LocalCore({this.signedIn, this.organization, this.role = 'owner', this.offline = false});

  /// The testing build's stand-in: signed in as [localTester], in no
  /// organization yet, with nothing in it.
  factory LocalCore.standIn() => LocalCore(signedIn: localTester)..stayIn = true;

  /// Signing out opens a fresh, empty stand-in instead of the sign-in
  /// screen (there is no server to send a code).
  bool stayIn = false;

  String? signedIn;
  String? organization;
  String role;
  bool offline;
  int scanMaxTier = 1;
  String? deletionRequestedAt;

  final assetList = <SentinelAsset>[];
  final checkList = <SentinelCheck>[];
  final watchList = <SentinelWatchItem>[];
  final findingList = <SentinelFinding>[];
  final eventList = <SentinelFindingEvent>[];
  final acceptList = <SentinelRiskAccept>[];
  final attestationList = <SentinelAttestation>[];
  final markList = <SentinelPostureMark>[];
  final runList = <SentinelSweepRun>[];
  final suggestionList = <SentinelSuggestion>[];
  final intelList = <SentinelIntelItem>[];
  final controlList = <SentinelControl>[];
  final importList = <SentinelImport>[];
  final probeList = <SentinelProbeRun>[];
  final proofList = <SentinelAddressProof>[];
  final teamList = <SentinelTeamMember>[];
  final inviteList = <SentinelInvite>[];
  final calls = <String>[];
  int _ids = 0;

  /// Now, as the core writes a time.
  String nowIso() => DateTime.now().toUtc().toIso8601String();

  /// A fresh id.
  String newId() => '00000000-0000-4000-8000-${(++_ids).toString().padLeft(12, '0')}';

  /// Owners and admins manage the organization.
  bool get manages => role == 'owner' || role == 'admin';

  /// The membership worked in, as the core gives it.
  SentinelMembership? get membershipNow => organization == null
      ? null
      : SentinelMembership(
          organizationId: 'org-1',
          name: organization!,
          role: role,
          scanMaxTier: scanMaxTier,
          deletionRequestedAt: deletionRequestedAt,
          manages: manages,
        );

  /// The door as it stands.
  SentinelDoor get doorNow =>
      SentinelDoor(needsOrganization: organization == null, memberships: [?membershipNow]);

  /// Refuses as the core does when the device is offline.
  void online() {
    if (offline) throw Failure(kind: FailureKind.offline, code: '');
  }

  @override
  Future<String?> signedInEmail() async => signedIn;

  /// No code is sent or checked here: the stand-in is signed in already.
  @override
  Future<void> requestCode(String email) async => throw notInThisBuild;
  @override
  Future<void> verifyCode(String email, String code) async => throw notInThisBuild;
  @override
  Future<void> acceptLink(String url) async => throw notInThisBuild;

  @override
  Future<void> signOut() async {
    signedIn = stayIn ? localTester : null;
    organization = null;
    if (stayIn) {
      // A fresh stand-in: nothing of the last tester's session stays.
      role = 'owner';
      scanMaxTier = 1;
      deletionRequestedAt = null;
      for (final l in <List<Object>>[
        assetList, checkList, watchList, findingList, eventList, acceptList, attestationList, //
        markList, runList, suggestionList, intelList, controlList, importList, probeList,
        proofList, teamList, inviteList, calls, memoryList,
      ]) {
        l.clear();
      }
    }
  }

  /// Nothing is sent: what is queued stays queued, as it would offline.
  @override
  Future<SyncResult> sync() async {
    online();
    return const SyncResult(pushed: 0, rejected: 0, accounts: 0, events: 0);
  }

  @override
  Future<SentinelDoor> door() async => doorNow;
  @override
  Future<SentinelDoor> createOrganization(String name) async {
    if (name.trim().isEmpty) throw refuse('blank_name');
    organization = name.trim();
    role = 'owner';
    return doorNow;
  }

  @override
  Future<SentinelDoor> leaveOrganization() async {
    if (role == 'owner') throw refuse('last_owner');
    organization = null;
    return doorNow;
  }

  @override
  Future<List<SentinelMembership>> memberships() async => [?membershipNow];
  @override
  Future<SentinelMembership?> activeMembership() async => membershipNow;
  @override
  Future<void> setActiveOrganization(String organizationId) async {}

  @override
  Future<List<SentinelAsset>> assets({bool includeArchived = false}) async => [
    for (final a in assetList)
      if (includeArchived || a.archivedAt == null) a,
  ];

  @override
  Future<String> saveAsset(SentinelAsset a) async {
    final before = assetList.where((x) => x.id == a.id).firstOrNull;
    final identifier = before?.identifier ?? a.identifier.trim().toLowerCase();
    if (identifier.isEmpty || (a.kind == 'domain' && !identifier.contains('.'))) {
      throw refuse('bad_identifier');
    }
    final widens =
        a.probeMaxTier > (before?.probeMaxTier ?? 0) ||
        a.probePorts.any((p) => !(before?.probePorts ?? Uint32List(0)).contains(p)) ||
        a.internal != (before?.internal ?? false);
    if (widens && !manages) throw refuse('admin_only');
    final id = before?.id ?? newId();
    final saved = SentinelAsset(
      id: id,
      kind: a.kind,
      identifier: identifier,
      verification: before?.verification ?? 'unverified',
      verificationMethod: before?.verificationMethod,
      verifiedAt: before?.verifiedAt,
      criticality: a.criticality,
      stack: a.stack,
      probeMaxTier: a.probeMaxTier,
      probePorts: a.probePorts,
      internal: a.internal,
      tags: a.tags,
      note: a.note,
      source: 'manual',
      archivedAt: a.archivedAt,
      pendingSync: true,
    );
    assetList
      ..removeWhere((x) => x.id == id)
      ..add(saved);
    return id;
  }

  @override
  Future<void> archiveAsset(String id, bool archived) async {
    final a = assetList.firstWhere((x) => x.id == id);
    assetList[assetList.indexOf(a)] = SentinelAsset(
      id: a.id,
      kind: a.kind,
      identifier: a.identifier,
      verification: a.verification,
      criticality: a.criticality,
      stack: a.stack,
      probeMaxTier: a.probeMaxTier,
      probePorts: a.probePorts,
      internal: a.internal,
      tags: a.tags,
      note: a.note,
      source: a.source,
      archivedAt: archived ? nowIso() : null,
      pendingSync: true,
    );
  }

  @override
  Future<void> deleteAsset(String id) async {
    if (!manages) throw refuse('admin_only');
    assetList.removeWhere((a) => a.id == id);
  }

  @override
  Future<List<SentinelVerification>> verifications(String assetId) async => const [];
  @override
  Future<List<SentinelAddressProof>> addressProofs(String assetId) async => [
    for (final p in proofList)
      if (p.assetId == assetId) p,
  ];

  /// Proving an asset is the server's to check (DNS, a file, a mail).
  @override
  Future<SentinelChallenge> startVerification(String assetId, String method) async =>
      throw notInThisBuild;
  @override
  Future<SentinelVerifyOutcome> checkVerification(String assetId) async => throw notInThisBuild;

  @override
  Future<SentinelManagedExecutionStatus> managedExecutionStatus() async => throw notInThisBuild;
  @override
  Future<void> setManagedExecutionPaused(bool paused) async => throw notInThisBuild;

  @override
  Future<SentinelManagedEnrollmentStatus> managedEnrollmentStatus(String assetId) async =>
      throw notInThisBuild;
  @override
  Future<SentinelManagedInvitation> managedInvite(String assetId) async => throw notInThisBuild;
  @override
  Future<void> withdrawManagedInvitation(String assetId, String invitationId) async =>
      throw notInThisBuild;
  @override
  Future<void> revokeManagedEnrollment(String assetId, String enrollmentId) async =>
      throw notInThisBuild;

  @override
  Future<void> offboardManagedAsset(String assetId) async => throw notInThisBuild;

  @override
  Future<SentinelManagedPlanPage> managedPlanPage(
    String assetId, {
    int? beforeEpoch,
    String? beforeId,
    int limit = 20,
  }) async => throw notInThisBuild;

  @override
  Future<String> approveManagedPlan(SentinelManagedPlan plan) async => throw notInThisBuild;

  @override
  Future<void> reserveManagedPlanReview(SentinelManagedPlan plan) async => throw notInThisBuild;

  @override
  Future<void> withdrawManagedPlanApproval(SentinelManagedPlan plan) async => throw notInThisBuild;

  @override
  Future<String> managedAuditExportJson() async => throw notInThisBuild;

  @override
  Future<SentinelGate> gate(String assetId, String checkKind) async =>
      const SentinelGate(allowed: true, tier: 0, allowedTier: 1);

  @override
  Future<List<SentinelCheck>> checks() async => [...checkList];
  @override
  Future<String> saveCheck(SentinelCheck c) async {
    if (c.title.trim().isEmpty) throw refuse('blank_title');
    final before = checkList.where((x) => x.id == c.id).firstOrNull;
    final probing = c.kind == 'http_surface' || c.kind == 'port_surface';
    if (c.enabled && !(before?.enabled ?? false) && probing && !manages) {
      throw refuse('admin_only');
    }
    final id = before?.id ?? newId();
    checkList
      ..removeWhere((x) => x.id == id)
      ..add(
        SentinelCheck(
          id: id,
          kind: c.kind,
          title: c.title.trim(),
          scope: c.scope,
          params: c.params,
          enabled: c.enabled,
          cadence: c.cadence,
          template: c.template,
          pendingSync: true,
        ),
      );
    return id;
  }

  @override
  Future<void> deleteCheck(String id) async => checkList.removeWhere((c) => c.id == id);
  @override
  Future<List<SentinelAsset>> checkTargets(String checkId) async => const [];

  @override
  Future<List<SentinelWatchItem>> watchItems() async => [...watchList];
  @override
  Future<String> saveWatchItem(SentinelWatchItem w) async {
    if (w.value.trim().isEmpty) throw refuse('blank_value');
    final id = newId();
    watchList.add(
      SentinelWatchItem(
        id: id,
        kind: w.kind,
        value: w.value.trim(),
        minSeverity: w.minSeverity,
        pendingSync: true,
      ),
    );
    return id;
  }

  /// The conflict resolutions the tests saw, as `use server kind id` or
  /// `keep local kind id`.
  final resolutions = <String>[];

  void resolve(String kind, String id, bool keepLocal) {
    if (kind != 'watch') return;
    final at = watchList.indexWhere((x) => x.id == id);
    if (at < 0) return;
    final x = watchList[at];
    watchList[at] = SentinelWatchItem(
      id: x.id,
      kind: x.kind,
      value: x.value,
      minSeverity: x.minSeverity,
      pendingSync: keepLocal,
    );
  }

  @override
  Future<void> useServerRow(String kind, String id) async {
    resolutions.add('use server $kind $id');
    resolve(kind, id, false);
  }

  @override
  Future<void> keepLocalRow(String kind, String id) async {
    resolutions.add('keep local $kind $id');
    resolve(kind, id, true);
  }

  @override
  Future<void> deleteWatchItem(String id) async => watchList.removeWhere((w) => w.id == id);

  @override
  Future<List<SentinelFinding>> findings() async => [...findingList];
  @override
  Future<List<SentinelFindingEvent>> findingEvents(String findingId) async => [
    for (final e in eventList)
      if (e.findingId == findingId) e,
  ];

  // Findings are the server's: only its sweep writes one, with its
  // severity (AGENTS.md rule 3). None exists here, so there is nothing to
  // triage or accept.
  @override
  Future<void> triage(String id, String status, String note) async => throw notInThisBuild;
  @override
  Future<String> acceptRisk(String findingId, String reason, String expiresAt) async =>
      throw notInThisBuild;

  @override
  Future<List<SentinelRiskAccept>> riskAccepts() async => [...acceptList];
  @override
  Future<void> revokeRiskAccept(String id) async => throw notInThisBuild;

  @override
  Future<List<SentinelIntelItem>> intel() async => [...intelList];
  @override
  Future<List<SentinelControl>> controls(String framework) async => [
    for (final c in controlList)
      if (c.framework == framework) c,
  ];

  /// The controls' catalogue comes from the server: none is here.
  @override
  Future<void> assessControl(String controlId, String status, String note) async =>
      throw notInThisBuild;

  @override
  Future<List<SentinelAttestation>> attestations() async => [...attestationList];
  @override
  Future<String> saveAttestation(SentinelAttestation a) async {
    if (a.assetId == null && a.subject.trim().isEmpty) throw refuse('no_subject');
    final id = newId();
    attestationList.add(
      SentinelAttestation(
        id: id,
        assetId: a.assetId,
        subject: a.subject.trim(),
        claim: a.claim,
        attestedUntil: '2027-02-21T12:00:00Z',
        note: a.note,
        pendingSync: true,
      ),
    );
    return id;
  }

  @override
  Future<void> deleteAttestation(String id) async => attestationList.removeWhere((a) => a.id == id);
  @override
  Future<List<SentinelPostureMark>> postureMarks() async => [...markList];
  @override
  Future<List<SentinelSweepRun>> sweepRuns() async => [...runList];
  @override
  Future<List<SentinelProbeRun>> probeRuns({String? assetId}) async => [
    for (final p in probeList)
      if (assetId == null || p.assetId == assetId) p,
  ];
  @override
  Future<List<SentinelImport>> imports() async => [...importList];

  @override
  Future<SentinelWatchSummary> watchSummary(String now) async {
    final open = findingList.where(
      (f) => const {'new', 'acknowledged', 'reopened'}.contains(f.status),
    );
    int sev(String s) => open.where((f) => f.severity == s).length;
    return SentinelWatchSummary(
      mark: markList.firstOrNull,
      previousScore: markList.length > 1 ? markList[1].score : null,
      openBySeverity: Uint32List.fromList([
        sev('critical'),
        sev('high'),
        sev('medium'),
        sev('low'),
        sev('info'),
      ]),
      newToday: findingList.where((f) => f.status == 'new').length,
      reopened: findingList.where((f) => f.status == 'reopened').length,
      resolvedToday: findingList.where((f) => f.status == 'resolved').length,
      attestationsExpiring: 0,
      riskAcceptsExpiring: 0,
      pendingSuggestions: suggestionList.length,
      unverifiedAssets: assetList.where((a) => a.verification != 'verified' && !a.internal).length,
      lastRunAt: runList.firstOrNull?.startedAt,
      heartbeatLate: runList.isEmpty,
    );
  }

  @override
  Future<List<SentinelSuggestion>> suggestions() async => [...suggestionList];
  @override
  Future<void> dismissSuggestion(String id) async => suggestionList.removeWhere((s) => s.id == id);
  // Suggestions, scans, probes and imported reports are the server's (the
  // sweep reads the estate and writes what it found): a scan asked for here
  // is not in this build, and nothing is made up instead.
  @override
  Future<String?> acceptSuggestion(String id) async => throw notInThisBuild;
  @override
  Future<String?> runChecks() async => throw notInThisBuild;
  @override
  Future<SentinelImport> importReport(String fileName, String content) async =>
      throw notInThisBuild;

  @override
  Future<void> setScanCeiling(int tier) async {
    online();
    if (!manages) throw refuse('admin_only');
    scanMaxTier = tier;
  }

  @override
  Future<List<SentinelTeamMember>> team() async {
    online();
    return [...teamList];
  }

  @override
  Future<List<SentinelInvite>> invites() async {
    online();
    return [...inviteList];
  }

  /// Invitations are the server's to send.
  @override
  Future<void> invite(String email, String role) async => throw notInThisBuild;

  @override
  Future<void> withdrawInvite(String id) async => inviteList.removeWhere((i) => i.id == id);
  @override
  Future<void> setRole(String userId, String role) async {}
  @override
  Future<void> removeMember(String userId) async => teamList.removeWhere((t) => t.userId == userId);
  @override
  Future<void> requestDeletion(String typedName) async {
    if (role != 'owner') throw refuse('not_allowed');
    if (typedName.trim() != organization) throw refuse('name_mismatch');
    deletionRequestedAt = nowIso();
  }

  @override
  Future<void> cancelDeletion() async => deletionRequestedAt = null;

  /// The export is the core's, whole: an empty one here would mislead.
  @override
  Future<String> exportJson() async => throw notInThisBuild;

  final memoryList = <SentinelMemory>[];
  @override
  Future<List<SentinelMemory>> memories() async => [...memoryList];
  @override
  Future<String> saveMemory(SentinelMemory m) async {
    if (m.text.trim().isEmpty) throw refuse('blank_value');
    final id = newId();
    memoryList.insert(
      0,
      SentinelMemory(
        id: id,
        kind: m.kind,
        assetId: m.assetId,
        text: m.text.trim(),
        source: 'manual',
        pendingSync: true,
      ),
    );
    return id;
  }

  @override
  Future<void> deleteMemory(String id) async => memoryList.removeWhere((m) => m.id == id);

  /// Deleting the account is the server's. Signing out starts afresh here.
  @override
  Future<void> deleteAccount() async => throw notInThisBuild;

  // Vigil's turns are built by the core and answered by the server or a
  // model, a crisis turn checked first: none of it can be honestly done
  // here, so each call says so. There is nothing to read back either.
  @override
  Future<String> vigilBrain() async => 'dutiva';
  @override
  Future<void> setVigilBrain(String brain) async => throw notInThisBuild;
  @override
  Future<SentinelOwnModel?> vigilOwnModel() async => null;
  @override
  Future<void> setVigilOwnModel(String url, String model, String? key) async =>
      throw notInThisBuild;
  @override
  Future<void> clearVigilOwnModel() async {}
  @override
  Future<List<String>> vigilOwnProbe(String url, String? key) async => throw notInThisBuild;
  @override
  Future<List<SentinelVigilThread>> vigilThreads() async => const [];
  @override
  Future<List<SentinelVigilMessage>> vigilMessages(String threadId) async => const [];
  @override
  Future<SentinelVigilReply> vigilSend(
    String? threadId,
    String text,
    String lang, [
    List<SentinelAttachment> files = const [],
  ]) async => throw notInThisBuild;
  @override
  Future<SentinelVigilTurn> vigilLocalTurn(
    String? threadId,
    String text,
    String lang, [
    List<SentinelAttachment> files = const [],
  ]) async => throw notInThisBuild;
  @override
  Future<SentinelVigilReply> vigilLocalAnswer(
    String? threadId,
    String text,
    String reply, [
    List<String> fileNames = const [],
  ]) async => throw notInThisBuild;
  @override
  Future<void> forgetVigilThread(String threadId) async {}

  // ── Vigil's suggestions (ADR-0034): the shared stand-in's queue holds
  // the review queue's items, each a proposal (a risk-accept a verdict,
  // only when asked), approved by accepting it and declined by dismissing
  // it. The core (`sentinel_book.rs`) also prepares renewals and
  // acknowledgements; the stand-in leaves those to it.

  late final _agent = AgentStandIn(now: nowIso);

  String get agentLevel => _agent.level;
  set agentLevel(String value) => _agent.level = value;
  bool get agentChosen => _agent.chosen;
  set agentChosen(bool value) => _agent.chosen = value;
  bool get agentPaused => _agent.paused;
  set agentPaused(bool value) => _agent.paused = value;

  /// The organization's ceiling, kept by the stand-in so its looks and
  /// approvals honour it as the core does.
  List<AgentCap> get agentCaps => _agent.orgCaps;
  set agentCaps(List<AgentCap> value) => _agent.orgCaps = value;

  static const _ceilingOrder = ['off', 'suggest', 'prepare', 'act'];

  @override
  Future<List<AgentCap>> agentCeiling() async => agentCaps;

  @override
  Future<List<AgentCap>> setAgentCeiling(List<AgentCap> caps) async {
    if (!manages) throw refuse('admin_only');
    for (final c in caps) {
      final ceiling = agentCeilings[c.kind];
      if (ceiling == null) throw refuse('unknown_kind');
      if (!_ceilingOrder.contains(c.level)) throw refuse('unknown_level');
    }
    agentCaps = [
      for (final c in caps)
        if (_ceilingOrder.indexOf(c.level) < _ceilingOrder.indexOf(agentCeilings[c.kind]!)) c,
    ];
    return agentCaps;
  }

  Iterable<AgentCandidate> _agentFound() sync* {
    for (final s in suggestionList) {
      yield AgentCandidate(
        kind: s.kind == 'risk_accept' ? 'verdict' : 'record',
        action: 'sentinel.server_suggestion',
        dedupe: s.id,
        subject: [s.id],
        args: [s.titleEn, s.titleFr, s.kind],
      );
    }
  }

  @override
  Future<AgentSettings> agentSettings() async => _agent.settings();
  @override
  Future<AgentSettings> agentSetLevel(String level) async => _agent.setLevel(level);
  @override
  Future<AgentSettings> agentSetPaused(bool paused) async => _agent.setPaused(paused);
  @override
  Future<AgentRun> agentRun() async => _agent.look(_agentFound(), asked: false);
  @override
  Future<AgentRun> agentAsk() async => _agent.look(_agentFound(), asked: true);
  @override
  Future<List<AgentProposal>> agentProposals() async => _agent.pending();
  @override
  Future<List<AgentProposal>> agentLog(int limit) async => _agent.log(limit);
  @override
  Future<AgentProposal> agentApprove(String id) =>
      _agent.approve(id, (p) => acceptSuggestion(p.subject.first));
  @override
  Future<AgentProposal> agentDecline(String id) =>
      _agent.decline(id, (p) => dismissSuggestion(p.subject.first));
  @override
  Future<AgentSettings> agentMute(String id) => _agent.mute(id);
  @override
  Future<AgentSettings> agentUnmute(String action) async => _agent.unmute(action);
  @override
  Future<AgentSettings> agentSetWeekly(int? day) async => _agent.setWeekly(day);
  @override
  Future<AgentProposal> agentLater(String id) async => _agent.later(id);
  @override
  Future<AgentProposal> agentUndo(String id) => _agent.undo(id);
}
