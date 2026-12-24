// What the Sentinel app needs from the core. The real one is the Rust core
// over flutter_rust_bridge (`BridgeCore`); tests use an in-memory fake, so
// every screen is checked in both languages and themes without the native
// library.
//
// Every rule is the core's (`sentinel.rs`, `sentinel_book.rs`, ADR-0024):
// an identifier's canonical form, who widens a probe policy, what triage may
// do, the probe gate. The server writes every verdict. The app only asks,
// and shows the core's refusal codes in words.

import 'package:dutiva_bridge/sentinel.dart';

export 'package:dutiva_bridge/sentinel.dart'
    show
        AgentCap,
        AgentProposal,
        AgentRun,
        AgentSettings,
        AgentStep,
        Failure,
        FailureKind,
        SentinelAddressProof,
        SentinelAsset,
        SentinelAttachment,
        SentinelAttestation,
        SentinelChallenge,
        SentinelCheck,
        SentinelCheckParams,
        SentinelControl,
        SentinelDoor,
        SentinelFinding,
        SentinelFindingEvent,
        SentinelGate,
        SentinelChatLine,
        SentinelImport,
        SentinelIntelItem,
        SentinelInvite,
        SentinelManagedEnrollmentStatus,
        SentinelManagedExecutionStatus,
        SentinelManagedInvitation,
        SentinelManagedPlan,
        SentinelManagedPlanPage,
        SentinelMembership,
        SentinelMemory,
        SentinelOwnModel,
        SentinelPostureMark,
        SentinelProbeRun,
        SentinelRiskAccept,
        SentinelScope,
        SentinelStackItem,
        SentinelSuggestion,
        SentinelSweepRun,
        SentinelTeamMember,
        SentinelVerification,
        SentinelVigilMessage,
        SentinelVigilReply,
        SentinelVigilThread,
        SentinelVigilTurn,
        SentinelVerifyOutcome,
        SentinelWatchItem,
        SentinelWatchSummary,
        SyncResult;

abstract interface class CorePort {
  /// The signed-in email, if anyone is signed in on this device.
  Future<String?> signedInEmail();
  Future<void> requestCode(String email);
  Future<void> verifyCode(String email, String code);
  Future<void> acceptLink(String url);

  /// Erases this device's copy of the estate.
  Future<void> signOut();
  Future<SyncResult> sync();

  /// Claims waiting invitations and reads the member's organizations.
  Future<SentinelDoor> door();
  Future<SentinelDoor> createOrganization(String name);
  Future<SentinelDoor> leaveOrganization();
  Future<List<SentinelMembership>> memberships();
  Future<SentinelMembership?> activeMembership();
  Future<void> setActiveOrganization(String organizationId);

  /// The organization's ceiling (ADR-0034): only the kinds it lowers.
  Future<List<AgentCap>> agentCeiling();

  /// Sets it (an admin's; synced with the organization's settings).
  Future<List<AgentCap>> setAgentCeiling(List<AgentCap> caps);

  // The estate (offline, queued).
  Future<List<SentinelAsset>> assets({bool includeArchived = false});
  Future<String> saveAsset(SentinelAsset a);
  Future<void> archiveAsset(String id, bool archived);
  Future<void> deleteAsset(String id);
  Future<List<SentinelVerification>> verifications(String assetId);
  Future<List<SentinelAddressProof>> addressProofs(String assetId);
  Future<SentinelChallenge> startVerification(String assetId, String method);
  Future<SentinelVerifyOutcome> checkVerification(String assetId);

  /// Emergency managed-execution pause state (online). Database authority
  /// state only, never device stop, rollback, network or execution proof.
  Future<SentinelManagedExecutionStatus> managedExecutionStatus();

  /// Sets the emergency managed-execution pause state (online). Repeating
  /// the same state is exact. Database authority only, never device stop,
  /// rollback, network or execution proof.
  Future<void> setManagedExecutionPaused(bool paused);

  /// Managed enrollment authority (online). Database state only, never
  /// device, network or execution proof.
  Future<SentinelManagedEnrollmentStatus> managedEnrollmentStatus(String assetId);
  Future<SentinelManagedInvitation> managedInvite(String assetId);
  Future<void> withdrawManagedInvitation(String assetId, String invitationId);
  Future<void> revokeManagedEnrollment(String assetId, String enrollmentId);

  /// Terminally reduces managed authority and archives the server-admitted
  /// asset. Never uninstall, rollback, network or execution evidence.
  Future<void> offboardManagedAsset(String assetId);

  /// One bounded newest-first page of exact managed-plan review evidence
  /// (online). Database evidence only, never command admission, dispatch,
  /// network, device, rollback or execution proof.
  Future<SentinelManagedPlanPage> managedPlanPage(
    String assetId, {
    int? beforeEpoch,
    String? beforeId,
    int limit = 20,
  });

  /// Approves one exactly reviewed managed plan (online). The expiry is the
  /// plan's immutable expiry, making a lost response exactly retryable.
  /// Database authority evidence only, never dispatch or execution proof.
  Future<String> approveManagedPlan(SentinelManagedPlan plan);

  /// Reserves one exactly approved managed plan for review (online). Exact
  /// retry is reconciliation only. Review evidence only, never command
  /// admission, dispatch, network, device execution or rollback proof.
  Future<void> reserveManagedPlanReview(SentinelManagedPlan plan);

  /// Withdraws one managed-plan approval (online). Exact retry is safe.
  /// Database-authority reduction only, never command recall or rollback proof.
  Future<void> withdrawManagedPlanApproval(SentinelManagedPlan plan);

  /// Verified managed-audit evidence pages as JSON (online). Database evidence
  /// only, never network, device, rollback or execution proof.
  Future<String> managedAuditExportJson();
  Future<SentinelGate> gate(String assetId, String checkKind);

  Future<List<SentinelCheck>> checks();
  Future<String> saveCheck(SentinelCheck c);
  Future<void> deleteCheck(String id);
  Future<List<SentinelAsset>> checkTargets(String checkId);

  Future<List<SentinelWatchItem>> watchItems();
  Future<String> saveWatchItem(SentinelWatchItem w);
  Future<void> deleteWatchItem(String id);

  // Findings.
  Future<List<SentinelFinding>> findings();
  Future<List<SentinelFindingEvent>> findingEvents(String findingId);
  Future<void> triage(String id, String status, String note);
  Future<String> acceptRisk(String findingId, String reason, String expiresAt);
  Future<List<SentinelRiskAccept>> riskAccepts();
  Future<void> revokeRiskAccept(String id);

  // Intel and Standing.
  Future<List<SentinelIntelItem>> intel();
  Future<List<SentinelControl>> controls(String framework);
  Future<void> assessControl(String controlId, String status, String note);
  Future<List<SentinelAttestation>> attestations();
  Future<String> saveAttestation(SentinelAttestation a);
  Future<void> deleteAttestation(String id);
  Future<List<SentinelPostureMark>> postureMarks();

  // What the sweep wrote, and Watch.
  Future<List<SentinelSweepRun>> sweepRuns();
  Future<List<SentinelProbeRun>> probeRuns({String? assetId});
  Future<List<SentinelImport>> imports();
  Future<SentinelWatchSummary> watchSummary(String now);
  // How much Vigil may do (ADR-0034; the core's `agent.rs`).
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

  Future<List<SentinelSuggestion>> suggestions();
  Future<void> dismissSuggestion(String id);
  Future<String?> acceptSuggestion(String id);

  // Online acts.
  Future<String?> runChecks();
  Future<SentinelImport> importReport(String fileName, String content);
  Future<void> setScanCeiling(int tier);
  Future<List<SentinelTeamMember>> team();
  Future<List<SentinelInvite>> invites();
  Future<void> invite(String email, String role);
  Future<void> withdrawInvite(String id);
  Future<void> setRole(String userId, String role);
  Future<void> removeMember(String userId);
  Future<void> requestDeletion(String typedName);
  Future<void> cancelDeletion();
  Future<String> exportJson();

  /// What the member asked Vigil to remember (their own, offline, queued).
  Future<List<SentinelMemory>> memories();
  Future<String> saveMemory(SentinelMemory m);
  Future<void> deleteMemory(String id);

  /// Accepts the authoritative server copy for one conflicted record.
  Future<void> useServerRow(String kind, String id);

  /// Reapplies this device's conflicting change over the server's revision.
  Future<void> keepLocalRow(String kind, String id);

  /// Deletes the member's own account (online), then this device's copy.
  Future<void> deleteAccount();

  // Vigil (ADR-0018, ADR-0024 decision 5): the core builds every turn.
  Future<String> vigilBrain();
  Future<void> setVigilBrain(String brain);
  Future<SentinelOwnModel?> vigilOwnModel();
  Future<void> setVigilOwnModel(String url, String model, String? key);
  Future<void> clearVigilOwnModel();
  Future<List<String>> vigilOwnProbe(String url, String? key);
  Future<List<SentinelVigilThread>> vigilThreads();
  Future<List<SentinelVigilMessage>> vigilMessages(String threadId);
  Future<SentinelVigilReply> vigilSend(
    String? threadId,
    String text,
    String lang, [
    List<SentinelAttachment> files,
  ]);
  Future<SentinelVigilTurn> vigilLocalTurn(
    String? threadId,
    String text,
    String lang, [
    List<SentinelAttachment> files,
  ]);
  Future<SentinelVigilReply> vigilLocalAnswer(
    String? threadId,
    String text,
    String reply, [
    List<String> fileNames,
  ]);
  Future<void> forgetVigilThread(String threadId);
}

class BridgeCore implements CorePort {
  BridgeCore(this._core);

  final SentinelCore _core;

  @override
  Future<String?> signedInEmail() => _core.signedInEmail();
  @override
  Future<void> requestCode(String email) => _core.requestCode(email: email);
  @override
  Future<void> verifyCode(String email, String code) => _core.verifyCode(email: email, code: code);
  @override
  Future<void> acceptLink(String url) => _core.acceptLink(url: url);
  @override
  Future<void> signOut() => _core.signOut();
  @override
  Future<SyncResult> sync() => _core.sync_();

  @override
  Future<SentinelDoor> door() => _core.sentinelDoor();
  @override
  Future<SentinelDoor> createOrganization(String name) =>
      _core.sentinelCreateOrganization(name: name);
  @override
  Future<SentinelDoor> leaveOrganization() => _core.sentinelLeaveOrganization();
  @override
  Future<List<SentinelMembership>> memberships() => _core.sentinelMemberships();
  @override
  Future<SentinelMembership?> activeMembership() => _core.sentinelActiveMembership();
  @override
  Future<void> setActiveOrganization(String organizationId) =>
      _core.setSentinelActiveOrganization(organizationId: organizationId);
  @override
  Future<List<AgentCap>> agentCeiling() => _core.sentinelAgentCeiling();
  @override
  Future<List<AgentCap>> setAgentCeiling(List<AgentCap> caps) =>
      _core.sentinelSetAgentCeiling(caps: caps);

  @override
  Future<List<SentinelAsset>> assets({bool includeArchived = false}) =>
      _core.sentinelAssets(includeArchived: includeArchived);
  @override
  Future<String> saveAsset(SentinelAsset a) => _core.sentinelSaveAsset(a: a);
  @override
  Future<void> archiveAsset(String id, bool archived) =>
      _core.sentinelArchiveAsset(id: id, archived: archived);
  @override
  Future<void> deleteAsset(String id) => _core.sentinelDeleteAsset(id: id);
  @override
  Future<List<SentinelVerification>> verifications(String assetId) =>
      _core.sentinelVerifications(assetId: assetId);
  @override
  Future<List<SentinelAddressProof>> addressProofs(String assetId) =>
      _core.sentinelAddressProofs(assetId: assetId);
  @override
  Future<SentinelChallenge> startVerification(String assetId, String method) =>
      _core.sentinelStartVerification(assetId: assetId, method: method);
  @override
  Future<SentinelVerifyOutcome> checkVerification(String assetId) =>
      _core.sentinelCheckVerification(assetId: assetId);

  @override
  Future<SentinelManagedExecutionStatus> managedExecutionStatus() =>
      _core.sentinelManagedExecutionStatus();
  @override
  Future<void> setManagedExecutionPaused(bool paused) =>
      _core.sentinelManagedSetExecutionPaused(paused: paused);
  @override
  Future<SentinelManagedEnrollmentStatus> managedEnrollmentStatus(String assetId) =>
      _core.sentinelManagedEnrollmentStatus(assetId: assetId);
  @override
  Future<SentinelManagedInvitation> managedInvite(String assetId) =>
      _core.sentinelManagedInvite(assetId: assetId);
  @override
  Future<void> withdrawManagedInvitation(String assetId, String invitationId) =>
      _core.sentinelManagedWithdrawInvitation(assetId: assetId, invitationId: invitationId);
  @override
  Future<void> revokeManagedEnrollment(String assetId, String enrollmentId) =>
      _core.sentinelManagedRevokeEnrollment(assetId: assetId, enrollmentId: enrollmentId);
  @override
  Future<void> offboardManagedAsset(String assetId) =>
      _core.sentinelManagedOffboardAsset(assetId: assetId);
  @override
  Future<SentinelManagedPlanPage> managedPlanPage(
    String assetId, {
    int? beforeEpoch,
    String? beforeId,
    int limit = 20,
  }) => _core.sentinelManagedPlanPage(
    assetId: assetId,
    beforeEpoch: beforeEpoch,
    beforeId: beforeId,
    limit: limit,
  );
  @override
  Future<String> approveManagedPlan(SentinelManagedPlan plan) => _core.sentinelManagedApprovePlan(
    planId: plan.planId,
    parametersDigest: plan.parametersDigest,
    expiresAtEpochMicroseconds: plan.expiresAtEpochMicroseconds,
  );
  @override
  Future<void> reserveManagedPlanReview(SentinelManagedPlan plan) => _core
      .sentinelManagedReserveReview(planId: plan.planId, parametersDigest: plan.parametersDigest);
  @override
  Future<void> withdrawManagedPlanApproval(SentinelManagedPlan plan) =>
      _core.sentinelManagedWithdrawApproval(planId: plan.planId);
  @override
  Future<String> managedAuditExportJson() => _core.sentinelManagedAuditExportJson();
  @override
  Future<SentinelGate> gate(String assetId, String checkKind) =>
      _core.sentinelGate(assetId: assetId, checkKind: checkKind);

  @override
  Future<List<SentinelCheck>> checks() => _core.sentinelChecks();
  @override
  Future<String> saveCheck(SentinelCheck c) => _core.sentinelSaveCheck(c: c);
  @override
  Future<void> deleteCheck(String id) => _core.sentinelDeleteCheck(id: id);
  @override
  Future<List<SentinelAsset>> checkTargets(String checkId) =>
      _core.sentinelCheckTargets(checkId: checkId);

  @override
  Future<List<SentinelWatchItem>> watchItems() => _core.sentinelWatchItems();
  @override
  Future<String> saveWatchItem(SentinelWatchItem w) => _core.sentinelSaveWatchItem(w: w);
  @override
  Future<void> deleteWatchItem(String id) => _core.sentinelDeleteWatchItem(id: id);

  @override
  Future<List<SentinelFinding>> findings() => _core.sentinelFindings();
  @override
  Future<List<SentinelFindingEvent>> findingEvents(String findingId) =>
      _core.sentinelFindingEvents(findingId: findingId);
  @override
  Future<void> triage(String id, String status, String note) =>
      _core.sentinelTriage(id: id, status: status, note: note);
  @override
  Future<String> acceptRisk(String findingId, String reason, String expiresAt) =>
      _core.sentinelAcceptRisk(findingId: findingId, reason: reason, expiresAt: expiresAt);
  @override
  Future<List<SentinelRiskAccept>> riskAccepts() => _core.sentinelRiskAccepts();
  @override
  Future<void> revokeRiskAccept(String id) => _core.sentinelRevokeRiskAccept(id: id);

  @override
  Future<List<SentinelIntelItem>> intel() => _core.sentinelIntel();
  @override
  Future<List<SentinelControl>> controls(String framework) =>
      _core.sentinelControls(framework: framework);
  @override
  Future<void> assessControl(String controlId, String status, String note) =>
      _core.sentinelAssessControl(controlId: controlId, status: status, note: note);
  @override
  Future<List<SentinelAttestation>> attestations() => _core.sentinelAttestations();
  @override
  Future<String> saveAttestation(SentinelAttestation a) => _core.sentinelSaveAttestation(a: a);
  @override
  Future<void> deleteAttestation(String id) => _core.sentinelDeleteAttestation(id: id);
  @override
  Future<List<SentinelPostureMark>> postureMarks() => _core.sentinelPostureMarks();

  @override
  Future<List<SentinelSweepRun>> sweepRuns() => _core.sentinelSweepRuns();
  @override
  Future<List<SentinelProbeRun>> probeRuns({String? assetId}) =>
      _core.sentinelProbeRuns(assetId: assetId);
  @override
  Future<List<SentinelImport>> imports() => _core.sentinelImports();
  @override
  Future<SentinelWatchSummary> watchSummary(String now) => _core.sentinelWatchSummary(now: now);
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
  Future<List<SentinelSuggestion>> suggestions() => _core.sentinelSuggestions();
  @override
  Future<void> dismissSuggestion(String id) => _core.sentinelDismissSuggestion(id: id);
  @override
  Future<String?> acceptSuggestion(String id) => _core.sentinelAcceptSuggestion(id: id);

  @override
  Future<String?> runChecks() => _core.sentinelRunChecks();
  @override
  Future<SentinelImport> importReport(String fileName, String content) =>
      _core.sentinelImportReport(fileName: fileName, content: content);
  @override
  Future<void> setScanCeiling(int tier) => _core.sentinelSetScanCeiling(tier: tier);
  @override
  Future<List<SentinelTeamMember>> team() => _core.sentinelTeam();
  @override
  Future<List<SentinelInvite>> invites() => _core.sentinelInvites();
  @override
  Future<void> invite(String email, String role) => _core.sentinelInvite(email: email, role: role);
  @override
  Future<void> withdrawInvite(String id) => _core.sentinelWithdrawInvite(id: id);
  @override
  Future<void> setRole(String userId, String role) =>
      _core.sentinelSetRole(userId: userId, role: role);
  @override
  Future<void> removeMember(String userId) => _core.sentinelRemoveMember(userId: userId);
  @override
  Future<void> requestDeletion(String typedName) =>
      _core.sentinelRequestDeletion(typedName: typedName);
  @override
  Future<void> cancelDeletion() => _core.sentinelCancelDeletion();
  @override
  Future<String> exportJson() => _core.sentinelExportJson();

  @override
  Future<List<SentinelMemory>> memories() => _core.sentinelMemories();
  @override
  Future<String> saveMemory(SentinelMemory m) => _core.sentinelSaveMemory(m: m);
  @override
  Future<void> deleteMemory(String id) => _core.sentinelDeleteMemory(id: id);
  @override
  Future<void> useServerRow(String kind, String id) =>
      _core.sentinelUseServerRow(kind: kind, id: id);
  @override
  Future<void> keepLocalRow(String kind, String id) =>
      _core.sentinelKeepLocalRow(kind: kind, id: id);
  @override
  Future<void> deleteAccount() => _core.sentinelDeleteAccount();

  @override
  Future<String> vigilBrain() => _core.sentinelVigilBrain();
  @override
  Future<void> setVigilBrain(String brain) => _core.setSentinelVigilBrain(brain: brain);
  @override
  Future<SentinelOwnModel?> vigilOwnModel() => _core.sentinelVigilOwnModel();
  @override
  Future<void> setVigilOwnModel(String url, String model, String? key) =>
      _core.setSentinelVigilOwnModel(url: url, model: model, key: key);
  @override
  Future<void> clearVigilOwnModel() => _core.clearSentinelVigilOwnModel();
  @override
  Future<List<String>> vigilOwnProbe(String url, String? key) =>
      _core.sentinelVigilOwnProbe(url: url, key: key);
  @override
  Future<List<SentinelVigilThread>> vigilThreads() => _core.sentinelVigilThreads();
  @override
  Future<List<SentinelVigilMessage>> vigilMessages(String threadId) =>
      _core.sentinelVigilMessages(threadId: threadId);
  @override
  Future<SentinelVigilReply> vigilSend(
    String? threadId,
    String text,
    String lang, [
    List<SentinelAttachment> files = const [],
  ]) => _core.sentinelVigilSend(threadId: threadId, text: text, lang: lang, files: files);
  @override
  Future<SentinelVigilTurn> vigilLocalTurn(
    String? threadId,
    String text,
    String lang, [
    List<SentinelAttachment> files = const [],
  ]) => _core.sentinelVigilLocalTurn(threadId: threadId, text: text, lang: lang, files: files);
  @override
  Future<SentinelVigilReply> vigilLocalAnswer(
    String? threadId,
    String text,
    String reply, [
    List<String> fileNames = const [],
  ]) => _core.sentinelVigilLocalAnswer(
    threadId: threadId,
    text: text,
    reply: reply,
    fileNames: fileNames,
  );
  @override
  Future<void> forgetVigilThread(String threadId) =>
      _core.forgetSentinelVigilThread(threadId: threadId);
}
