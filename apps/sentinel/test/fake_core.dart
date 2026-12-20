// The widget tests' core: the test-only core double (`test/local_core.dart`), with what
// a screen's test leans on that only the server or a model would answer
// (findings and their triage, scans, proofs, suggestions, Vigil's scripted
// turns). The rules themselves are tested in Rust (`sentinel_tests.rs`).

import 'package:dutiva_device_ai/dutiva_device_ai.dart' as ai;
import 'package:dutiva_sentinel/core_port.dart';
import 'package:dutiva_sentinel/device_model.dart';

import 'local_core.dart';

export 'local_core.dart';

/// A device whose model answers at once, or has none.
class FakeDeviceModels implements DeviceModels {
  FakeDeviceModels({this.hasModel = true});
  bool hasModel;
  final asked = <List<SentinelChatLine>>[];

  @override
  Future<DeviceEngine?> ready() async => hasModel ? _Engine(this) : null;
  @override
  ai.GemmaModel get gemma => ai.GemmaModel.gemma4E2B;
  @override
  Future<ai.DeviceAiStatus> status() async =>
      const ai.DeviceAiStatus(builtIn: 'unavailable', builtInName: '', gemma: true);
  @override
  Future<bool> gemmaReady() async => hasModel;
  @override
  Future<void> prepareBuiltIn() async {}
  @override
  Stream<double> downloadGemma() => Stream.fromIterable([0.5, 1.0]);
  @override
  Future<void> removeGemma() async => hasModel = false;
}

class _Engine implements DeviceEngine {
  _Engine(this.models);
  final FakeDeviceModels models;
  @override
  String get name => 'Gemma 4 E2B';
  @override
  Future<bool> available() async => true;
  @override
  Future<String> answer(List<SentinelChatLine> lines, {required String lang}) async {
    models.asked.add(lines);
    return 'DMARC tells receivers what to do with mail that fails.';
  }
}

class FakeCore extends LocalCore {
  FakeCore({super.signedIn, super.organization, super.role, super.offline});

  /// The tests' clock.
  @override
  String nowIso() => '2026-11-23T12:00:00Z';

  @override
  Future<void> requestCode(String email) async => online();
  @override
  Future<void> verifyCode(String email, String code) async {
    online();
    if (code != '123456') throw Failure(kind: FailureKind.rejected, code: 'otp_expired');
    signedIn = email;
  }

  @override
  Future<SyncResult> sync() async {
    online();
    // The server accepts what was queued.
    for (var i = 0; i < assetList.length; i++) {
      final a = assetList[i];
      if (!a.pendingSync) continue;
      assetList[i] = SentinelAsset(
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
        archivedAt: a.archivedAt,
        pendingSync: false,
      );
    }
    return const SyncResult(pushed: 0, rejected: 0, accounts: 0, events: 0);
  }

  @override
  Future<SentinelChallenge> startVerification(String assetId, String method) async {
    online();
    calls.add('start:$method');
    final a = assetList.firstWhere((x) => x.id == assetId);
    return SentinelChallenge(
      verificationId: 'v-1',
      token: 'ab' * 20,
      recordName: method == 'dns_txt' ? '_sentinel-verify.${a.identifier}' : null,
      recordValue: method == 'dns_txt' ? 'sentinel-verification=${'ab' * 20}' : null,
      filePath: method == 'file_challenge' ? '/.well-known/sentinel-verify.txt' : null,
      expiresAt: '2026-11-25T12:00:00Z',
    );
  }

  @override
  Future<SentinelVerifyOutcome> checkVerification(String assetId) async {
    online();
    calls.add('check');
    return const SentinelVerifyOutcome(verified: false, result: 'not_found', provenAddresses: []);
  }

  /// The server-side managed-authority states the test has established.
  final managedStatuses = <String, SentinelManagedEnrollmentStatus>{};

  /// Exact managed-plan review rows by asset, newest first or not; the fake
  /// server orders them the way the backend contract does.
  final managedPlanRows = <String, List<SentinelManagedPlan>>{};
  bool failManagedPlanPage = false;

  /// Make the post-invitation reread fail, after the one-time secret exists.
  bool failManagedStatusAfterInvite = false;
  bool _managedStatusFails = false;

  /// Let a test restore connectivity after the injected reread failure.
  void healManagedStatus() {
    _managedStatusFails = false;
  }

  /// Server-side emergency pause state for settings tests.
  bool managedExecutionPaused = false;
  int? managedExecutionPausedAtEpochMicroseconds;
  bool failManagedExecutionStatus = false;

  @override
  Future<SentinelManagedExecutionStatus> managedExecutionStatus() async {
    online();
    if (!manages) throw refuse('admin_only');
    if (failManagedExecutionStatus) throw const Failure(kind: FailureKind.offline, code: '');
    return SentinelManagedExecutionStatus(
      paused: managedExecutionPaused,
      pausedAtEpochMicroseconds: managedExecutionPaused
          ? managedExecutionPausedAtEpochMicroseconds
          : null,
    );
  }

  @override
  Future<void> setManagedExecutionPaused(bool paused) async {
    online();
    if (!manages) throw refuse('admin_only');
    calls.add('managed-execution-paused:$paused');
    if (paused && !managedExecutionPaused) {
      managedExecutionPausedAtEpochMicroseconds = 1800000000000000;
    }
    managedExecutionPaused = paused;
    if (!paused) managedExecutionPausedAtEpochMicroseconds = null;
  }

  SentinelManagedEnrollmentStatus _managedEmpty(String assetId) {
    final asset = assetList.where((x) => x.id == assetId).firstOrNull;
    return SentinelManagedEnrollmentStatus(
      enrollable:
          asset != null &&
          (asset.kind == 'host' || asset.kind == 'device') &&
          asset.archivedAt == null,
      offboarded: false,
      enrollmentState: 'none',
      invitationState: 'none',
    );
  }

  SentinelManagedEnrollmentStatus _managedCopy(
    SentinelManagedEnrollmentStatus before, {
    String? enrollmentState,
    String? enrollmentId,
    String? enrollmentExpiresAt,
    String? invitationState,
    String? invitationId,
    String? invitationExpiresAt,
  }) => SentinelManagedEnrollmentStatus(
    enrollable: before.enrollable,
    offboarded: before.offboarded,
    enrollmentState: enrollmentState ?? before.enrollmentState,
    enrollmentId: enrollmentId,
    enrollmentExpiresAt: enrollmentExpiresAt,
    invitationState: invitationState ?? before.invitationState,
    invitationId: invitationId,
    invitationExpiresAt: invitationExpiresAt,
  );

  @override
  Future<SentinelManagedEnrollmentStatus> managedEnrollmentStatus(String assetId) async {
    online();
    if (!manages) throw refuse('admin_only');
    if (_managedStatusFails) throw const Failure(kind: FailureKind.offline, code: '');
    return managedStatuses[assetId] ?? _managedEmpty(assetId);
  }

  @override
  Future<SentinelManagedInvitation> managedInvite(String assetId) async {
    online();
    if (!manages) throw refuse('admin_only');
    final before = managedStatuses[assetId] ?? _managedEmpty(assetId);
    if (!before.enrollable) throw refuse('not_found');
    final id = newId();
    final expires = DateTime.parse(nowIso())
        .toUtc()
        .add(const Duration(minutes: 10))
        .toIso8601String();
    managedStatuses[assetId] = _managedCopy(
      before,
      enrollmentState: before.enrollmentState,
      enrollmentId: before.enrollmentId,
      enrollmentExpiresAt: before.enrollmentExpiresAt,
      invitationState: 'outstanding',
      invitationId: id,
      invitationExpiresAt: expires,
    );
    if (failManagedStatusAfterInvite) _managedStatusFails = true;
    return SentinelManagedInvitation(id: id, token: 'ab' * 32);
  }

  @override
  Future<void> withdrawManagedInvitation(String assetId, String invitationId) async {
    online();
    if (!manages) throw refuse('admin_only');
    final before = managedStatuses[assetId] ?? _managedEmpty(assetId);
    if (before.invitationState != 'outstanding' || before.invitationId != invitationId) {
      throw refuse('managed_state_changed');
    }
    managedStatuses[assetId] = _managedCopy(
      before,
      enrollmentState: before.enrollmentState,
      enrollmentId: before.enrollmentId,
      enrollmentExpiresAt: before.enrollmentExpiresAt,
      invitationState: 'withdrawn',
    );
  }

  @override
  Future<void> revokeManagedEnrollment(String assetId, String enrollmentId) async {
    online();
    if (!manages) throw refuse('admin_only');
    final before = managedStatuses[assetId] ?? _managedEmpty(assetId);
    if (before.enrollmentState != 'active' || before.enrollmentId != enrollmentId) {
      throw refuse('managed_state_changed');
    }
    final invitationWithdrawn = before.invitationState == 'outstanding';
    managedStatuses[assetId] = SentinelManagedEnrollmentStatus(
      enrollable: before.enrollable,
      offboarded: before.offboarded,
      enrollmentState: 'revoked',
      invitationState: invitationWithdrawn ? 'withdrawn' : before.invitationState,
      invitationId: invitationWithdrawn ? null : before.invitationId,
      invitationExpiresAt: invitationWithdrawn ? null : before.invitationExpiresAt,
    );
  }

  @override
  Future<void> offboardManagedAsset(String assetId) async {
    online();
    if (!manages) throw refuse('admin_only');
    final index = assetList.indexWhere((x) => x.id == assetId);
    final before = managedStatuses[assetId] ?? _managedEmpty(assetId);
    if (index < 0) throw refuse('managed_state_changed');
    final asset = assetList[index];
    if (asset.kind != 'host' && asset.kind != 'device') throw refuse('managed_state_changed');
    if (before.offboarded) return;
    managedStatuses[assetId] = SentinelManagedEnrollmentStatus(
      enrollable: false,
      offboarded: true,
      enrollmentState: before.enrollmentState == 'active' ? 'revoked' : before.enrollmentState,
      invitationState: before.invitationState == 'outstanding'
          ? 'withdrawn'
          : before.invitationState,
      invitationId: before.invitationState == 'outstanding' ? null : before.invitationId,
      invitationExpiresAt: before.invitationState == 'outstanding'
          ? null
          : before.invitationExpiresAt,
    );
    assetList[index] = SentinelAsset(
      id: asset.id,
      kind: asset.kind,
      identifier: asset.identifier,
      verification: asset.verification,
      criticality: asset.criticality,
      stack: asset.stack,
      probeMaxTier: asset.probeMaxTier,
      probePorts: asset.probePorts,
      internal: asset.internal,
      tags: asset.tags,
      note: asset.note,
      source: asset.source,
      archivedAt: nowIso(),
      pendingSync: false,
    );
  }

  @override
  Future<void> triage(String id, String status, String note) async {
    final f = findingList.firstWhere((x) => x.id == id);
    if (f.status == 'resolved') throw refuse('resolved');
    if (status != 'acknowledged' && status != 'dismissed') throw refuse('bad_status');
    findingList[findingList.indexOf(f)] = finding(
      id: f.id,
      status: status,
      severity: f.severity,
      title: f.titleEn,
      note: note,
      pending: true,
    );
    eventList.add(
      SentinelFindingEvent(
        id: newId(),
        findingId: id,
        at: '2026-11-23T12:00:00Z',
        fromStatus: f.status,
        toStatus: status,
        actor: 'user',
        note: note,
      ),
    );
  }

  @override
  Future<String> acceptRisk(String findingId, String reason, String expiresAt) async {
    if (!manages) throw refuse('admin_only');
    if (reason.trim().isEmpty) throw refuse('blank_reason');
    final id = newId();
    acceptList.add(
      SentinelRiskAccept(
        id: id,
        findingId: findingId,
        reason: reason,
        expiresAt: expiresAt,
        pendingSync: true,
      ),
    );
    final f = findingList.firstWhere((x) => x.id == findingId);
    findingList[findingList.indexOf(f)] = finding(
      id: f.id,
      status: 'dismissed',
      severity: f.severity,
      title: f.titleEn,
      riskAcceptId: id,
    );
    return id;
  }

  @override
  Future<void> revokeRiskAccept(String id) async {
    online();
    final r = acceptList.firstWhere((x) => x.id == id);
    acceptList[acceptList.indexOf(r)] = SentinelRiskAccept(
      id: r.id,
      findingId: r.findingId,
      reason: r.reason,
      expiresAt: r.expiresAt,
      revokedAt: '2026-11-23T12:00:00Z',
      pendingSync: false,
    );
  }

  @override
  Future<void> assessControl(String controlId, String status, String note) async {
    if (!manages) throw refuse('admin_only');
    final c = controlList.firstWhere((x) => x.id == controlId);
    controlList[controlList.indexOf(c)] = control(
      id: c.id,
      framework: c.framework,
      code: c.code,
      title: c.titleEn,
      status: status,
      assessedBy: 'user',
      note: note,
    );
  }

  @override
  Future<String?> acceptSuggestion(String id) async {
    online();
    calls.add('accept:$id');
    suggestionList.removeWhere((s) => s.id == id);
    return 'c-1';
  }

  @override
  Future<String?> runChecks() async {
    online();
    calls.add('run');
    return 'r-1';
  }

  @override
  Future<SentinelImport> importReport(String fileName, String content) async =>
      throw refuse('bad_format');

  @override
  Future<void> invite(String email, String role) async {
    online();
    if (!email.contains('@')) throw refuse('bad_email');
    inviteList.add(SentinelInvite(id: newId(), email: email.trim().toLowerCase(), role: role));
  }

  @override
  Future<SentinelManagedPlanPage> managedPlanPage(
    String assetId, {
    int? beforeEpoch,
    String? beforeId,
    int limit = 20,
  }) async {
    online();
    calls.add('managed-plan-page');
    if (!manages) throw refuse('admin_only');
    if (failManagedPlanPage) throw refuse('bad_managed_plan_page');
    final rows = List<SentinelManagedPlan>.of(managedPlanRows[assetId] ?? const []);
    rows.sort((a, b) {
      final created = b.createdAtEpochMicroseconds.compareTo(a.createdAtEpochMicroseconds);
      return created != 0 ? created : b.planId.compareTo(a.planId);
    });
    var start = 0;
    if (beforeEpoch != null && beforeId != null) {
      final at = rows.indexWhere(
        (row) =>
            row.createdAtEpochMicroseconds < beforeEpoch ||
            (row.createdAtEpochMicroseconds == beforeEpoch && row.planId.compareTo(beforeId) < 0),
      );
      start = at < 0 ? rows.length : at;
    }
    final pageRows = rows.skip(start).take(limit).toList();
    final last = pageRows.lastOrNull;
    return SentinelManagedPlanPage(
      organizationId: organization ?? 'org',
      assetId: assetId,
      beforeCreatedAtEpochMicroseconds: beforeEpoch,
      beforeId: beforeId,
      limit: limit,
      nextBeforeCreatedAtEpochMicroseconds: last?.createdAtEpochMicroseconds,
      nextBeforeId: last?.planId,
      hasMore: start + pageRows.length < rows.length,
      rows: pageRows,
    );
  }

  @override
  Future<String> approveManagedPlan(SentinelManagedPlan plan) async {
    online();
    calls.add('managed-plan-approve');
    if (!manages) throw refuse('admin_only');
    if (plan.approvalWithdrawnAtEpochMicroseconds != null) throw refuse('managed_state_changed');
    final rows = managedPlanRows[plan.assetId] ?? const [];
    final index = rows.indexWhere((row) => row.planId == plan.planId);
    if (index < 0) throw refuse('managed_state_changed');
    final row = rows[index];
    if (row.parametersDigest != plan.parametersDigest ||
        row.expiresAtEpochMicroseconds != plan.expiresAtEpochMicroseconds) {
      throw refuse('managed_state_changed');
    }
    final approval = row.approvalId ?? 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa';
    rows[index] = SentinelManagedPlan(
      planId: row.planId,
      assetId: row.assetId,
      enrollmentId: row.enrollmentId,
      grantId: row.grantId,
      actorMembershipId: row.actorMembershipId,
      enrolledByMembershipId: row.enrolledByMembershipId,
      grantedByMembershipId: row.grantedByMembershipId,
      enrollmentExpiresAtEpochMicroseconds: row.enrollmentExpiresAtEpochMicroseconds,
      enrollmentRevokedAtEpochMicroseconds: row.enrollmentRevokedAtEpochMicroseconds,
      grantExpiresAtEpochMicroseconds: row.grantExpiresAtEpochMicroseconds,
      grantRevokedAtEpochMicroseconds: row.grantRevokedAtEpochMicroseconds,
      capability: row.capability,
      policyVersion: row.policyVersion,
      parameterFormat: row.parameterFormat,
      operation: row.operation,
      servicePort: row.servicePort,
      managementPort: row.managementPort,
      parametersHex: row.parametersHex,
      parametersDigest: row.parametersDigest,
      createdAtEpochMicroseconds: row.createdAtEpochMicroseconds,
      expiresAtEpochMicroseconds: row.expiresAtEpochMicroseconds,
      approvalId: approval,
      approvedByMembershipId: row.approvedByMembershipId ?? '99999999-9999-4999-8999-999999999999',
      approvalCreatedAtEpochMicroseconds:
          row.approvalCreatedAtEpochMicroseconds ?? row.createdAtEpochMicroseconds + 100,
      approvalExpiresAtEpochMicroseconds:
          row.approvalExpiresAtEpochMicroseconds ?? plan.expiresAtEpochMicroseconds,
      approvalWithdrawnAtEpochMicroseconds: null,
      reviewReservedAtEpochMicroseconds: row.reviewReservedAtEpochMicroseconds,
    );
    return approval;
  }

  @override
  Future<void> reserveManagedPlanReview(SentinelManagedPlan plan) async {
    online();
    calls.add('managed-plan-reserve-review');
    if (!manages) throw refuse('admin_only');
    final rows = managedPlanRows[plan.assetId] ?? const [];
    final index = rows.indexWhere((row) => row.planId == plan.planId);
    if (index < 0) throw refuse('managed_state_changed');
    final row = rows[index];
    if (row.approvalId == null ||
        row.approvalWithdrawnAtEpochMicroseconds != null ||
        row.parametersDigest != plan.parametersDigest) {
      throw refuse('managed_state_changed');
    }
    if (row.reviewReservedAtEpochMicroseconds != null) return;
    rows[index] = SentinelManagedPlan(
      planId: row.planId,
      assetId: row.assetId,
      enrollmentId: row.enrollmentId,
      grantId: row.grantId,
      actorMembershipId: row.actorMembershipId,
      enrolledByMembershipId: row.enrolledByMembershipId,
      grantedByMembershipId: row.grantedByMembershipId,
      enrollmentExpiresAtEpochMicroseconds: row.enrollmentExpiresAtEpochMicroseconds,
      enrollmentRevokedAtEpochMicroseconds: row.enrollmentRevokedAtEpochMicroseconds,
      grantExpiresAtEpochMicroseconds: row.grantExpiresAtEpochMicroseconds,
      grantRevokedAtEpochMicroseconds: row.grantRevokedAtEpochMicroseconds,
      capability: row.capability,
      policyVersion: row.policyVersion,
      parameterFormat: row.parameterFormat,
      operation: row.operation,
      servicePort: row.servicePort,
      managementPort: row.managementPort,
      parametersHex: row.parametersHex,
      parametersDigest: row.parametersDigest,
      createdAtEpochMicroseconds: row.createdAtEpochMicroseconds,
      expiresAtEpochMicroseconds: row.expiresAtEpochMicroseconds,
      approvalId: row.approvalId,
      approvedByMembershipId: row.approvedByMembershipId,
      approvalCreatedAtEpochMicroseconds: row.approvalCreatedAtEpochMicroseconds,
      approvalExpiresAtEpochMicroseconds: row.approvalExpiresAtEpochMicroseconds,
      approvalWithdrawnAtEpochMicroseconds: row.approvalWithdrawnAtEpochMicroseconds,
      reviewReservedAtEpochMicroseconds: row.approvalCreatedAtEpochMicroseconds == null
          ? row.createdAtEpochMicroseconds + 150
          : row.approvalCreatedAtEpochMicroseconds! + 50,
    );
  }

  @override
  Future<void> withdrawManagedPlanApproval(SentinelManagedPlan plan) async {
    online();
    calls.add('managed-plan-withdraw');
    if (!manages) throw refuse('admin_only');
    final rows = managedPlanRows[plan.assetId] ?? const [];
    final index = rows.indexWhere((row) => row.planId == plan.planId);
    if (index < 0 || rows[index].approvalId == null) throw refuse('managed_state_changed');
    final row = rows[index];
    rows[index] = SentinelManagedPlan(
      planId: row.planId,
      assetId: row.assetId,
      enrollmentId: row.enrollmentId,
      grantId: row.grantId,
      actorMembershipId: row.actorMembershipId,
      enrolledByMembershipId: row.enrolledByMembershipId,
      grantedByMembershipId: row.grantedByMembershipId,
      enrollmentExpiresAtEpochMicroseconds: row.enrollmentExpiresAtEpochMicroseconds,
      enrollmentRevokedAtEpochMicroseconds: row.enrollmentRevokedAtEpochMicroseconds,
      grantExpiresAtEpochMicroseconds: row.grantExpiresAtEpochMicroseconds,
      grantRevokedAtEpochMicroseconds: row.grantRevokedAtEpochMicroseconds,
      capability: row.capability,
      policyVersion: row.policyVersion,
      parameterFormat: row.parameterFormat,
      operation: row.operation,
      servicePort: row.servicePort,
      managementPort: row.managementPort,
      parametersHex: row.parametersHex,
      parametersDigest: row.parametersDigest,
      createdAtEpochMicroseconds: row.createdAtEpochMicroseconds,
      expiresAtEpochMicroseconds: row.expiresAtEpochMicroseconds,
      approvalId: row.approvalId,
      approvedByMembershipId: row.approvedByMembershipId,
      approvalCreatedAtEpochMicroseconds: row.approvalCreatedAtEpochMicroseconds,
      approvalExpiresAtEpochMicroseconds: row.approvalExpiresAtEpochMicroseconds,
      approvalWithdrawnAtEpochMicroseconds: row.approvalCreatedAtEpochMicroseconds == null
          ? row.createdAtEpochMicroseconds + 200
          : row.approvalCreatedAtEpochMicroseconds! + 100,
      reviewReservedAtEpochMicroseconds: row.reviewReservedAtEpochMicroseconds,
    );
  }

  String managedAuditExport = '[]';
  bool failManagedAuditExport = false;

  @override
  Future<String> managedAuditExportJson() async {
    online();
    if (!manages) throw refuse('admin_only');
    calls.add('managed-audit-export');
    if (failManagedAuditExport) throw refuse('bad_managed_audit_export');
    return managedAuditExport;
  }

  @override
  Future<String> exportJson() async => '{}';

  bool accountDeleted = false;

  @override
  Future<void> deleteAccount() async {
    online();
    if (role == 'owner') throw refuse('last_owner');
    accountDeleted = true;
  }

  // Vigil.
  String brain = 'dutiva';
  SentinelOwnModel? ownModel;
  final threads = <String, List<SentinelVigilMessage>>{};
  final sent = <String>[];

  /// The names of the files each message carried.
  final sentFiles = <List<String>>[];

  String _kept(String text, List<String> names) =>
      [for (final n in names) '[Attached document: $n]', if (text.isNotEmpty) text].join('\n');

  bool _crisis(String text) => RegExp('kill myself|suicide', caseSensitive: false).hasMatch(text);

  @override
  Future<String> vigilBrain() async => brain;
  @override
  Future<void> setVigilBrain(String b) async {
    if (b == 'own' && ownModel == null) {
      throw const Failure(kind: FailureKind.rejected, code: 'no_own_model');
    }
    brain = b;
  }

  @override
  Future<SentinelOwnModel?> vigilOwnModel() async => ownModel;
  @override
  Future<void> setVigilOwnModel(String url, String model, String? key) async {
    ownModel = SentinelOwnModel(
      url: url,
      model: model,
      hasKey: key != null,
      cloud: url.startsWith('https'),
    );
  }

  @override
  Future<void> clearVigilOwnModel() async {
    ownModel = null;
    if (brain == 'own') brain = 'dutiva';
  }

  @override
  Future<List<String>> vigilOwnProbe(String url, String? key) async => ['llama3'];
  @override
  Future<List<SentinelVigilThread>> vigilThreads() async => [
    for (final MapEntry(:key, :value) in threads.entries)
      SentinelVigilThread(id: key, title: value.first.content, local: key.startsWith('local-')),
  ];
  @override
  Future<List<SentinelVigilMessage>> vigilMessages(String threadId) async =>
      threads[threadId] ?? [];

  SentinelVigilReply _crisisReply() => const SentinelVigilReply(
    kind: 'crisis',
    reply: 'In Canada, call or text 988 any time.',
    others: false,
    sources: [],
  );

  @override
  Future<SentinelVigilReply> vigilSend(
    String? threadId,
    String text,
    String lang, [
    List<SentinelAttachment> files = const [],
  ]) async {
    if (files.length > 4) throw const Failure(kind: FailureKind.rejected, code: 'attach_too_many');
    if (_crisis(text)) return _crisisReply();
    if (brain == 'device') throw const Failure(kind: FailureKind.rejected, code: 'use_device');
    online();
    sent.add(text);
    sentFiles.add([for (final f in files) f.name]);
    final id = threadId ?? 'thread-1';
    final suggestion = 'sv-${sent.length}';
    suggestionList.add(
      SentinelSuggestion(
        id: suggestion,
        kind: 'vigil_action',
        titleEn: 'Acknowledge a finding',
        titleFr: 'Prendre un constat en compte',
        payloadJson: '{}',
        filedBy: 'vigil',
        pendingSync: false,
      ),
    );
    threads[id] = [
      ...?threads[id],
      SentinelVigilMessage(role: 'user', content: _kept(text, [for (final f in files) f.name])),
      SentinelVigilMessage(
        role: 'assistant',
        content: 'Telnet answers on 23/tcp. Close it or justify it.',
        suggestionId: suggestion,
      ),
    ];
    return SentinelVigilReply(
      kind: 'reply',
      threadId: id,
      reply: 'Telnet answers on 23/tcp.',
      others: false,
      suggestionId: suggestion,
      sources: const ['Port 23 answers'],
    );
  }

  @override
  Future<SentinelVigilTurn> vigilLocalTurn(
    String? threadId,
    String text,
    String lang, [
    List<SentinelAttachment> files = const [],
  ]) async {
    if (!_crisis(text) && files.any((f) => _image(f.name))) {
      throw const Failure(kind: FailureKind.rejected, code: 'image_dutiva_only');
    }
    if (_crisis(text)) {
      return const SentinelVigilTurn(
        kind: 'crisis',
        others: false,
        crisisReply: 'Call or text 988.',
        lines: [],
      );
    }
    return SentinelVigilTurn(
      kind: 'turn',
      others: false,
      lines: [
        const SentinelChatLine(role: 'system', content: 'You are Vigil.'),
        SentinelChatLine(role: 'user', content: text),
      ],
    );
  }

  static bool _image(String name) => RegExp(r'\.(png|jpe?g|webp|gif)$').hasMatch(name);

  @override
  Future<SentinelVigilReply> vigilLocalAnswer(
    String? threadId,
    String text,
    String reply, [
    List<String> fileNames = const [],
  ]) async {
    final id = threadId ?? 'local-1';
    threads[id] = [
      ...?threads[id],
      SentinelVigilMessage(role: 'user', content: _kept(text, fileNames)),
      SentinelVigilMessage(role: 'assistant', content: reply),
    ];
    return SentinelVigilReply(
      kind: 'reply',
      threadId: id,
      reply: reply,
      others: false,
      sources: const [],
    );
  }

  @override
  Future<void> forgetVigilThread(String threadId) async => threads.remove(threadId);
}

/// A finding as the server would have written it.
SentinelFinding finding({
  required String id,
  String status = 'new',
  String severity = 'medium',
  String title = 'DMARC is missing',
  String titleFr = 'DMARC est absent',
  String? assetId,
  String note = '',
  String? riskAcceptId,
  bool pending = false,
}) => SentinelFinding(
  id: id,
  assetId: assetId,
  kind: 'dns_record',
  severity: severity,
  status: status,
  titleEn: title,
  titleFr: titleFr,
  bodyEn: '',
  bodyFr: '',
  observed: '',
  expected: 'v=DMARC1',
  lineEn: 'No DMARC record at _dmarc.',
  lineFr: 'Aucun enregistrement DMARC à _dmarc.',
  firstSeenAt: '2026-11-22T07:30:00Z',
  lastSeenAt: '2026-11-23T07:30:00Z',
  resolvedAt: status == 'resolved' ? '2026-11-23T07:30:00Z' : null,
  triageNote: note,
  riskAcceptId: riskAcceptId,
  pendingSync: pending,
);

/// A control of the catalogue with the organization's state.
SentinelControl control({
  required String id,
  String framework = 'cybersecure_ca',
  String code = 'BC.5',
  String title = 'Strong user authentication',
  String status = 'unassessed',
  String assessedBy = 'sweep',
  String note = '',
}) => SentinelControl(
  id: id,
  framework: framework,
  code: code,
  pillar: 'Protect',
  titleEn: title,
  titleFr: 'Authentification forte des utilisateurs',
  bodyEn: 'Important accounts use multi-factor authentication.',
  bodyFr: 'Les comptes importants utilisent l’authentification multifacteur.',
  evidenceKinds: const ['attestation:mfa'],
  status: status,
  assessedBy: assessedBy,
  note: note,
  evidenceCount: 0,
  pendingSync: false,
);

/// A day's mark.
SentinelPostureMark mark(String day, int score, String band) => SentinelPostureMark(
  markDate: day,
  score: score,
  band: band,
  exposure: 90,
  vulnerabilities: 70,
  hygiene: 100,
  compliance: 60,
  critical: 0,
  high: 1,
  medium: 2,
  low: 0,
  info: 0,
);
