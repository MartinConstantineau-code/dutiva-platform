// What the Ops app needs from the core. The real one is the Rust core over
// flutter_rust_bridge (`BridgeCore`); tests use an in-memory fake, so every
// screen is checked in both languages and themes without the native library.
//
// Every rule is the core's (`ops.rs` and its modules, ADR-0023): who may
// move a task or decide an approval, what a consultant reaches, every
// amount in exact decimal with its currency. The app only asks, and shows
// the core's refusal codes in words.

import 'package:dutiva_bridge/ops.dart';

export 'package:dutiva_bridge/ops.dart'
    show
        AgentCap,
        AgentProposal,
        AgentRun,
        AgentSettings,
        AgentStep,
        Failure,
        FailureKind,
        OpsAccount,
        OpsAccountBalance,
        OpsActivity,
        OpsApproval,
        OpsAttachment,
        OpsChatLine,
        OpsAuditEvent,
        OpsCapitalCall,
        OpsCommitment,
        OpsCommsDraft,
        OpsCommsLog,
        OpsCompany,
        OpsContact,
        OpsDeal,
        OpsDocument,
        OpsDocumentLink,
        OpsDocumentVersion,
        OpsDoor,
        OpsEntity,
        OpsExportFile,
        OpsFiling,
        OpsFinanceDecision,
        OpsGovDecision,
        OpsGovRecord,
        OpsHelmDraft,
        OpsHelmMemory,
        OpsHelmMessage,
        OpsHelmOutcome,
        OpsHelmPlanStep,
        OpsHelmProposal,
        OpsHelmReply,
        OpsHelmSettled,
        OpsHelmSource,
        OpsHelmSummary,
        OpsHelmThread,
        OpsHelmTool,
        OpsHelmTools,
        OpsHelmTurn,
        OpsHolding,
        OpsHome,
        OpsInvitation,
        OpsKnowledgeEntry,
        OpsMembership,
        OpsMovement,
        OpsNotification,
        OpsOfficer,
        OpsOpportunity,
        OpsOwnModel,
        OpsParty,
        OpsPlan,
        OpsPlanStep,
        OpsRecentItem,
        OpsRecordKind,
        OpsRecordRef,
        OpsShareholder,
        OpsTask,
        OpsTeamMember,
        OpsWorkflow,
        OpsWorkflowRun,
        SyncResult;

abstract interface class CorePort {
  /// The signed-in email, if anyone is signed in on this device.
  Future<String?> signedInEmail();
  Future<void> requestCode(String email);
  Future<void> verifyCode(String email, String code);

  /// Accepts the emailed sign-in link's landing URL.
  Future<void> acceptLink(String url);

  /// Erases this device's copy of the records.
  Future<void> signOut();

  // The door and the organizations.
  Future<OpsDoor> door();
  Future<OpsDoor> createOrganization(String name);
  Future<OpsDoor> leaveOrganization();
  Future<List<OpsMembership>> memberships();
  Future<OpsMembership?> activeMembership();
  Future<void> setActiveOrganization(String organizationId);

  /// The organization's ceiling (ADR-0034): only the kinds it lowers.
  Future<List<AgentCap>> agentCeiling();

  /// Sets it (an admin's; synced with the organization's settings).
  Future<List<AgentCap>> setAgentCeiling(List<AgentCap> caps);
  Future<String?> myMemberId();

  /// The organization's profile (owners and admins; online); a null keeps
  /// the field.
  Future<void> updateOrganization({
    String? name,
    String? legalName,
    String? country,
    String? defaultLocale,
  });

  /// The name the member goes by, which their teams see (online).
  Future<void> setDisplayName(String name);

  // The team (owners and admins write; online).
  Future<List<OpsTeamMember>> team();
  Future<void> setRole(String userId, String role, List<String> modules, String? expires);
  Future<void> removeMember(String userId);

  /// Records an invitation; its id. Nothing is sent.
  Future<String> invite(String email, String role, List<String> modules, String? expires);

  /// The core's note for the inviter's own mail, as a `mailto:`.
  Future<String> invitationMailto(String email, String role, String lang);
  Future<List<OpsInvitation>> invitations();
  Future<void> withdrawInvitation(String id);

  // The rules' lists, the core's: each kind's table, modules, links and
  // approvals, and this member's reach; a table's records by title.
  Future<List<OpsRecordKind>> recordKinds();
  Future<List<OpsRecordRef>> recordsOf(String table);

  /// Everything the member reaches, as the core's JSON (offline).
  Future<String> export(String lang);

  /// Each table the member reaches that holds a record, as the core's CSV
  /// (offline).
  Future<List<OpsExportFile>> exportCsv();

  // Relationships.
  Future<List<OpsCompany>> companies();
  Future<String> saveCompany(OpsCompany c);
  Future<List<OpsContact>> contacts();
  Future<String> saveContact(OpsContact c);
  Future<void> mergeContact(String from, String into);
  Future<List<OpsOpportunity>> opportunities();
  Future<String> saveOpportunity(OpsOpportunity o);
  Future<List<OpsActivity>> activities();
  Future<String> saveActivity(OpsActivity a);
  Future<List<OpsCommsLog>> commsLog();
  Future<String> saveCommsLog(OpsCommsLog l);
  Future<List<OpsCommsDraft>> commsDrafts();
  Future<String> saveCommsDraft(OpsCommsDraft d);

  /// The `mailto:` that hands a draft to the member's own mail, to its
  /// recipient.
  Future<String> commsMailto(String id, String lang);

  /// The member's own mark that a draft went out; final.
  Future<void> recordCommsSent(String id);

  // Work.
  Future<List<OpsTask>> tasks();
  Future<String> saveTask(OpsTask t);
  Future<void> setTaskStatus(String id, String status);
  Future<List<OpsPlan>> plans();
  Future<String> savePlan(OpsPlan p);

  /// Each step becomes a task from [start] (`YYYY-MM-DD`); the tasks' ids.
  Future<List<String>> activatePlan(String id, String start);
  Future<List<OpsPlanStep>> planSteps(String planId);
  Future<String> savePlanStep(OpsPlanStep s);
  Future<void> movePlanStep(String id, int position);
  Future<List<OpsWorkflow>> workflows();
  Future<String> saveWorkflow(OpsWorkflow w);
  Future<List<OpsWorkflowRun>> workflowRuns();

  /// Fires an active workflow by hand (online); the run's id.
  Future<String> startWorkflow(String workflowId, String? subjectType, String? subjectId);
  Future<List<OpsApproval>> approvals();
  Future<String> requestApproval(String subjectType, String subjectId, String note);
  Future<void> decideApproval(String id, bool approve, String note);

  // Records.
  Future<List<OpsDocument>> documents();
  Future<String> saveDocument(OpsDocument d);
  Future<List<OpsDocumentVersion>> documentVersions(String documentId);
  Future<String> addDocumentVersion(String documentId, String path, String content);
  Future<List<String>> documentDuplicates(String id);
  Future<List<OpsDocumentLink>> documentLinks();
  Future<String> saveDocumentLink(OpsDocumentLink l);
  Future<List<OpsDocument>> documentsFor(String entityType, String entityId);
  Future<List<OpsKnowledgeEntry>> knowledge();
  Future<String> saveKnowledge(OpsKnowledgeEntry k);
  Future<void> markKnowledgeReviewed(String id);

  // Finance.
  Future<List<OpsEntity>> entities();
  Future<String> saveEntity(OpsEntity e);
  Future<List<OpsParty>> parties();
  Future<String> saveParty(OpsParty p);
  Future<List<OpsAccount>> accounts();
  Future<String> saveAccount(OpsAccount a);
  Future<List<OpsMovement>> movements();
  Future<String> saveMovement(OpsMovement m);

  /// Every account's exact balance, in one call.
  Future<List<OpsAccountBalance>> accountBalances();
  Future<List<OpsHolding>> holdings();
  Future<String> saveHolding(OpsHolding h);
  Future<List<OpsDeal>> deals();
  Future<String> saveDeal(OpsDeal d);
  Future<List<OpsCommitment>> commitments();
  Future<String> saveCommitment(OpsCommitment c);
  Future<List<OpsCapitalCall>> capitalCalls();
  Future<String> saveCapitalCall(OpsCapitalCall c);
  Future<List<OpsFinanceDecision>> financeDecisions();
  Future<String> saveFinanceDecision(OpsFinanceDecision d);

  // Governance.
  Future<List<OpsGovRecord>> govRecords();
  Future<String> saveGovRecord(OpsGovRecord r);
  Future<List<OpsGovDecision>> govDecisions();
  Future<String> saveGovDecision(OpsGovDecision d);
  Future<List<OpsOfficer>> officers();
  Future<String> saveOfficer(OpsOfficer o);
  Future<List<OpsShareholder>> shareholders();
  Future<String> saveShareholder(OpsShareholder h);
  Future<List<OpsFiling>> filings();
  Future<String> saveFiling(OpsFiling f);

  /// The member's record that a filing was filed on [on] (`YYYY-MM-DD`).
  Future<void> markFilingFiled(String id, String? on);

  /// Takes a filed mark back: upcoming again, for the sweep to re-date.
  Future<void> unfileFiling(String id);

  // What the server writes.
  Future<List<OpsNotification>> notifications();
  Future<void> markNotificationRead(String id);
  Future<List<OpsAuditEvent>> auditEvents();

  /// Deletes a record of [kind] (the core's kind codes).
  Future<void> deleteRecord(String kind, String id);

  /// Accepts the authoritative server copy for one conflicted record, or
  /// the server's deletion of it.
  Future<void> useServerRow(String kind, String id);

  /// Reapplies this device's conflicting change over the server's revision.
  Future<void> keepLocalRow(String kind, String id);

  /// Home as of [now] (RFC 3339 with the member's offset).
  Future<OpsHome> home(String now);

  /// Sends what is queued and reads the records again.
  Future<SyncResult> sync();

  // Helm (ADR-0018, ADR-0023 decision 5): the core builds every turn and
  // files every reply; a crisis turn reaches no model.
  Future<String> helmBrain();
  Future<void> setHelmBrain(String brain);
  Future<OpsOwnModel?> helmOwnModel();
  Future<void> setHelmOwnModel(String url, String model, String? key);
  Future<void> clearHelmOwnModel();
  Future<List<String>> helmOwnProbe(String url, String? key);

  /// What this member's Helm is told of, by tier (online).
  Future<OpsHelmTools> helmTools();
  Future<List<OpsHelmThread>> helmThreads();

  /// The server's conversations read again (online).
  Future<List<OpsHelmThread>> helmRefreshThreads();
  Future<List<OpsHelmMessage>> helmMessages(String threadId);

  /// A server conversation's history read again (online).
  Future<List<OpsHelmMessage>> helmHistory(String threadId);
  Future<OpsHelmReply> helmSend(
    String? threadId,
    String text,
    String lang, [
    List<OpsAttachment> files = const [],
  ]);
  Future<OpsHelmReply> helmRegenerate(String threadId, String lang);
  Future<int> helmUndo(String threadId, String messageId);
  Future<void> helmFeedback(String threadId, String messageId, int rating);
  Future<void> helmRenameThread(String threadId, String title);
  Future<void> helmClearThread(String threadId);
  Future<void> helmDeleteThread(String threadId);
  Future<OpsHelmTurn> helmLocalTurn(
    String? threadId,
    String text,
    String lang, [
    List<OpsAttachment> files = const [],
  ]);
  Future<OpsHelmReply> helmLocalAnswer(
    String? threadId,
    String text,
    String reply, [
    List<String> fileNames = const [],
  ]);

  /// Helm's proposals waiting for a person (offline).
  Future<List<OpsHelmProposal>> helmInbox();

  // How much Helm may do on the device (ADR-0034; the core's `agent.rs`,
  // `ops_work.rs`): its own suggestions, apart from the server's inbox.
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
  Future<OpsHelmSettled> helmConfirm(String proposalId);
  Future<OpsHelmSettled> helmDismiss(String proposalId);

  // Helm's help in the forms (online): each lands as a draft, read back.
  Future<OpsHelmDraft> helmDraftComms(String purpose, String? contactId, String? to, String lang);
  Future<OpsHelmDraft> helmDraftDocument(
    String title,
    String brief,
    String? documentKind,
    String lang,
  );
  Future<OpsHelmDraft> helmDraftPlan(String goal, String lang);
  Future<List<OpsHelmMemory>> helmReviewMemories(String threadId, String lang);
  Future<void> helmKeepMemory(String id);
  Future<void> helmForgetMemory(String id);

  /// The server's counts for [scope] (`overview` or a module), worded.
  Future<OpsHelmSummary> helmSummary(String scope, String lang);

  // Leaving for good (online).
  Future<OpsDoor> closeOrganization(String confirmName);
  Future<OpsDoor> cancelCloseOrganization();

  /// Deletes the member's account, then forgets this device's copy; the
  /// organizations it left closing.
  Future<List<String>> deleteAccount();

  /// The organizations that keep the account (offline): those the member
  /// alone owns while others still belong. After a `last_owner` refusal,
  /// the ones the server named.
  Future<List<OpsMembership>> deleteAccountBlockers();
}

/// The real core.
class BridgeCore implements CorePort {
  BridgeCore(this._core);

  final OpsCore _core;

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
  Future<OpsDoor> door() => _core.opsDoor();
  @override
  Future<OpsDoor> createOrganization(String name) => _core.opsCreateOrganization(name: name);
  @override
  Future<OpsDoor> leaveOrganization() => _core.opsLeaveOrganization();
  @override
  Future<List<OpsMembership>> memberships() => _core.opsMemberships();
  @override
  Future<OpsMembership?> activeMembership() => _core.opsActiveMembership();
  @override
  Future<void> setActiveOrganization(String organizationId) =>
      _core.setOpsActiveOrganization(organizationId: organizationId);
  @override
  Future<List<AgentCap>> agentCeiling() => _core.opsAgentCeiling();
  @override
  Future<List<AgentCap>> setAgentCeiling(List<AgentCap> caps) =>
      _core.opsSetAgentCeiling(caps: caps);
  @override
  Future<String?> myMemberId() => _core.opsMyMemberId();
  @override
  Future<void> updateOrganization({
    String? name,
    String? legalName,
    String? country,
    String? defaultLocale,
  }) => _core.opsUpdateOrganization(
    name: name,
    legalName: legalName,
    country: country,
    defaultLocale: defaultLocale,
  );
  @override
  Future<void> setDisplayName(String name) => _core.opsSetDisplayName(name: name);

  @override
  Future<List<OpsTeamMember>> team() => _core.opsTeam();
  @override
  Future<void> setRole(String userId, String role, List<String> modules, String? expires) =>
      _core.opsSetRole(userId: userId, role: role, modules: modules, accessExpiresAt: expires);
  @override
  Future<void> removeMember(String userId) => _core.opsRemoveMember(userId: userId);
  @override
  Future<String> invite(String email, String role, List<String> modules, String? expires) =>
      _core.opsInvite(email: email, role: role, modules: modules, accessExpiresAt: expires);
  @override
  Future<String> invitationMailto(String email, String role, String lang) =>
      _core.opsInvitationMailto(email: email, role: role, lang: lang);
  @override
  Future<List<OpsInvitation>> invitations() => _core.opsInvitations();
  @override
  Future<void> withdrawInvitation(String id) => _core.opsWithdrawInvitation(id: id);
  @override
  Future<List<OpsRecordKind>> recordKinds() => _core.opsRecordKinds();
  @override
  Future<List<OpsRecordRef>> recordsOf(String table) => _core.opsRecordsOf(table: table);
  @override
  Future<String> export(String lang) => _core.opsExport(lang: lang);
  @override
  Future<List<OpsExportFile>> exportCsv() => _core.opsExportCsv();

  @override
  Future<List<OpsCompany>> companies() => _core.opsCompanies();
  @override
  Future<String> saveCompany(OpsCompany c) => _core.opsSaveCompany(c: c);
  @override
  Future<List<OpsContact>> contacts() => _core.opsContacts();
  @override
  Future<String> saveContact(OpsContact c) => _core.opsSaveContact(c: c);
  @override
  Future<void> mergeContact(String from, String into) =>
      _core.opsMergeContact(from: from, into: into);
  @override
  Future<List<OpsOpportunity>> opportunities() => _core.opsOpportunities();
  @override
  Future<String> saveOpportunity(OpsOpportunity o) => _core.opsSaveOpportunity(o: o);
  @override
  Future<List<OpsActivity>> activities() => _core.opsActivities();
  @override
  Future<String> saveActivity(OpsActivity a) => _core.opsSaveActivity(a: a);
  @override
  Future<List<OpsCommsLog>> commsLog() => _core.opsCommsLog();
  @override
  Future<String> saveCommsLog(OpsCommsLog l) => _core.opsSaveCommsLog(l: l);
  @override
  Future<List<OpsCommsDraft>> commsDrafts() => _core.opsCommsDrafts();
  @override
  Future<String> saveCommsDraft(OpsCommsDraft d) => _core.opsSaveCommsDraft(d: d);
  @override
  Future<String> commsMailto(String id, String lang) => _core.opsCommsMailto(id: id, lang: lang);
  @override
  Future<void> recordCommsSent(String id) => _core.opsRecordCommsSent(id: id, at: null);

  @override
  Future<List<OpsTask>> tasks() => _core.opsTasks();
  @override
  Future<String> saveTask(OpsTask t) => _core.opsSaveTask(t: t);
  @override
  Future<void> setTaskStatus(String id, String status) =>
      _core.opsSetTaskStatus(id: id, status: status);
  @override
  Future<List<OpsPlan>> plans() => _core.opsPlans();
  @override
  Future<String> savePlan(OpsPlan p) => _core.opsSavePlan(p: p);
  @override
  Future<List<String>> activatePlan(String id, String start) =>
      _core.opsActivatePlan(id: id, start: start);
  @override
  Future<List<OpsPlanStep>> planSteps(String planId) => _core.opsPlanSteps(planId: planId);
  @override
  Future<String> savePlanStep(OpsPlanStep s) => _core.opsSavePlanStep(s: s);
  @override
  Future<void> movePlanStep(String id, int position) =>
      _core.opsMovePlanStep(id: id, position: position);
  @override
  Future<List<OpsWorkflow>> workflows() => _core.opsWorkflows();
  @override
  Future<String> saveWorkflow(OpsWorkflow w) => _core.opsSaveWorkflow(w: w);
  @override
  Future<List<OpsWorkflowRun>> workflowRuns() => _core.opsWorkflowRuns();
  @override
  Future<String> startWorkflow(String workflowId, String? subjectType, String? subjectId) => _core
      .opsStartWorkflow(workflowId: workflowId, subjectType: subjectType, subjectId: subjectId);
  @override
  Future<List<OpsApproval>> approvals() => _core.opsApprovals();
  @override
  Future<String> requestApproval(String subjectType, String subjectId, String note) =>
      _core.opsRequestApproval(subjectType: subjectType, subjectId: subjectId, note: note);
  @override
  Future<void> decideApproval(String id, bool approve, String note) =>
      _core.opsDecideApproval(id: id, approve: approve, note: note);

  @override
  Future<List<OpsDocument>> documents() => _core.opsDocuments();
  @override
  Future<String> saveDocument(OpsDocument d) => _core.opsSaveDocument(d: d);
  @override
  Future<List<OpsDocumentVersion>> documentVersions(String documentId) =>
      _core.opsDocumentVersions(documentId: documentId);
  @override
  Future<String> addDocumentVersion(String documentId, String path, String content) =>
      _core.opsAddDocumentVersion(documentId: documentId, storagePath: path, content: content);
  @override
  Future<List<String>> documentDuplicates(String id) => _core.opsDocumentDuplicates(id: id);
  @override
  Future<List<OpsDocumentLink>> documentLinks() => _core.opsDocumentLinks();
  @override
  Future<String> saveDocumentLink(OpsDocumentLink l) => _core.opsSaveDocumentLink(l: l);
  @override
  Future<List<OpsDocument>> documentsFor(String entityType, String entityId) =>
      _core.opsDocumentsFor(entityType: entityType, entityId: entityId);
  @override
  Future<List<OpsKnowledgeEntry>> knowledge() => _core.opsKnowledge();
  @override
  Future<String> saveKnowledge(OpsKnowledgeEntry k) => _core.opsSaveKnowledge(k: k);
  @override
  Future<void> markKnowledgeReviewed(String id) => _core.opsMarkKnowledgeReviewed(id: id);

  @override
  Future<List<OpsEntity>> entities() => _core.opsEntities();
  @override
  Future<String> saveEntity(OpsEntity e) => _core.opsSaveEntity(e: e);
  @override
  Future<List<OpsParty>> parties() => _core.opsParties();
  @override
  Future<String> saveParty(OpsParty p) => _core.opsSaveParty(p: p);
  @override
  Future<List<OpsAccount>> accounts() => _core.opsAccounts();
  @override
  Future<String> saveAccount(OpsAccount a) => _core.opsSaveAccount(a: a);
  @override
  Future<List<OpsMovement>> movements() => _core.opsMovements();
  @override
  Future<String> saveMovement(OpsMovement m) => _core.opsSaveMovement(m: m);
  @override
  Future<List<OpsAccountBalance>> accountBalances() => _core.opsAccountBalances();
  @override
  Future<List<OpsHolding>> holdings() => _core.opsHoldings();
  @override
  Future<String> saveHolding(OpsHolding h) => _core.opsSaveHolding(h: h);
  @override
  Future<List<OpsDeal>> deals() => _core.opsDeals();
  @override
  Future<String> saveDeal(OpsDeal d) => _core.opsSaveDeal(d: d);
  @override
  Future<List<OpsCommitment>> commitments() => _core.opsCommitments();
  @override
  Future<String> saveCommitment(OpsCommitment c) => _core.opsSaveCommitment(c: c);
  @override
  Future<List<OpsCapitalCall>> capitalCalls() => _core.opsCapitalCalls();
  @override
  Future<String> saveCapitalCall(OpsCapitalCall c) => _core.opsSaveCapitalCall(c: c);
  @override
  Future<List<OpsFinanceDecision>> financeDecisions() => _core.opsFinanceDecisions();
  @override
  Future<String> saveFinanceDecision(OpsFinanceDecision d) => _core.opsSaveFinanceDecision(d: d);

  @override
  Future<List<OpsGovRecord>> govRecords() => _core.opsGovRecords();
  @override
  Future<String> saveGovRecord(OpsGovRecord r) => _core.opsSaveGovRecord(r: r);
  @override
  Future<List<OpsGovDecision>> govDecisions() => _core.opsGovDecisions();
  @override
  Future<String> saveGovDecision(OpsGovDecision d) => _core.opsSaveGovDecision(d: d);
  @override
  Future<List<OpsOfficer>> officers() => _core.opsOfficers();
  @override
  Future<String> saveOfficer(OpsOfficer o) => _core.opsSaveOfficer(o: o);
  @override
  Future<List<OpsShareholder>> shareholders() => _core.opsShareholders();
  @override
  Future<String> saveShareholder(OpsShareholder h) => _core.opsSaveShareholder(h: h);
  @override
  Future<List<OpsFiling>> filings() => _core.opsFilings();
  @override
  Future<String> saveFiling(OpsFiling f) => _core.opsSaveFiling(f: f);
  @override
  Future<void> markFilingFiled(String id, String? on) => _core.opsMarkFilingFiled(id: id, on_: on);
  @override
  Future<void> unfileFiling(String id) => _core.opsUnfileFiling(id: id);

  @override
  Future<List<OpsNotification>> notifications() => _core.opsNotifications();
  @override
  Future<void> markNotificationRead(String id) => _core.opsMarkNotificationRead(id: id);
  @override
  Future<List<OpsAuditEvent>> auditEvents() => _core.opsAuditEvents();
  @override
  Future<void> deleteRecord(String kind, String id) => _core.opsDeleteRecord(kind: kind, id: id);

  @override
  Future<void> useServerRow(String kind, String id) => _core.opsUseServerRow(kind: kind, id: id);

  @override
  Future<void> keepLocalRow(String kind, String id) => _core.opsKeepLocalRow(kind: kind, id: id);
  @override
  Future<OpsHome> home(String now) => _core.opsHome(now: now);

  @override
  Future<SyncResult> sync() => _core.sync_();

  @override
  Future<String> helmBrain() => _core.opsHelmBrain();
  @override
  Future<void> setHelmBrain(String brain) => _core.setOpsHelmBrain(brain: brain);
  @override
  Future<OpsOwnModel?> helmOwnModel() => _core.opsHelmOwnModel();
  @override
  Future<void> setHelmOwnModel(String url, String model, String? key) =>
      _core.setOpsHelmOwnModel(url: url, model: model, key: key);
  @override
  Future<void> clearHelmOwnModel() => _core.clearOpsHelmOwnModel();
  @override
  Future<List<String>> helmOwnProbe(String url, String? key) =>
      _core.opsHelmOwnProbe(url: url, key: key);
  @override
  Future<OpsHelmTools> helmTools() => _core.opsHelmTools();
  @override
  Future<List<OpsHelmThread>> helmThreads() => _core.opsHelmThreads();
  @override
  Future<List<OpsHelmThread>> helmRefreshThreads() => _core.opsHelmRefreshThreads();
  @override
  Future<List<OpsHelmMessage>> helmMessages(String threadId) =>
      _core.opsHelmMessages(threadId: threadId);
  @override
  Future<List<OpsHelmMessage>> helmHistory(String threadId) =>
      _core.opsHelmHistory(threadId: threadId);
  @override
  Future<OpsHelmReply> helmSend(
    String? threadId,
    String text,
    String lang, [
    List<OpsAttachment> files = const [],
  ]) => _core.opsHelmSend(threadId: threadId, text: text, lang: lang, files: files);
  @override
  Future<OpsHelmReply> helmRegenerate(String threadId, String lang) =>
      _core.opsHelmRegenerate(threadId: threadId, lang: lang);
  @override
  Future<int> helmUndo(String threadId, String messageId) =>
      _core.opsHelmUndo(threadId: threadId, messageId: messageId);
  @override
  Future<void> helmFeedback(String threadId, String messageId, int rating) =>
      _core.opsHelmFeedback(threadId: threadId, messageId: messageId, rating: rating);
  @override
  Future<void> helmRenameThread(String threadId, String title) =>
      _core.opsHelmRenameThread(threadId: threadId, title: title);
  @override
  Future<void> helmClearThread(String threadId) => _core.opsHelmClearThread(threadId: threadId);
  @override
  Future<void> helmDeleteThread(String threadId) => _core.opsHelmDeleteThread(threadId: threadId);
  @override
  Future<OpsHelmTurn> helmLocalTurn(
    String? threadId,
    String text,
    String lang, [
    List<OpsAttachment> files = const [],
  ]) => _core.opsHelmLocalTurn(threadId: threadId, text: text, lang: lang, files: files);
  @override
  Future<OpsHelmReply> helmLocalAnswer(
    String? threadId,
    String text,
    String reply, [
    List<String> fileNames = const [],
  ]) =>
      _core.opsHelmLocalAnswer(threadId: threadId, text: text, reply: reply, fileNames: fileNames);
  @override
  Future<List<OpsHelmProposal>> helmInbox() => _core.opsHelmInbox();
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
  Future<OpsHelmSettled> helmConfirm(String proposalId) =>
      _core.opsHelmConfirm(proposalId: proposalId);
  @override
  Future<OpsHelmSettled> helmDismiss(String proposalId) =>
      _core.opsHelmDismiss(proposalId: proposalId);
  @override
  Future<OpsHelmDraft> helmDraftComms(String purpose, String? contactId, String? to, String lang) =>
      _core.opsHelmDraftComms(purpose: purpose, contactId: contactId, toAddress: to, lang: lang);
  @override
  Future<OpsHelmDraft> helmDraftDocument(
    String title,
    String brief,
    String? documentKind,
    String lang,
  ) => _core.opsHelmDraftDocument(
    title: title,
    brief: brief,
    documentKind: documentKind,
    lang: lang,
  );
  @override
  Future<OpsHelmDraft> helmDraftPlan(String goal, String lang) =>
      _core.opsHelmDraftPlan(goal: goal, lang: lang);
  @override
  Future<List<OpsHelmMemory>> helmReviewMemories(String threadId, String lang) =>
      _core.opsHelmReviewMemories(threadId: threadId, lang: lang);
  @override
  Future<void> helmKeepMemory(String id) => _core.opsHelmKeepMemory(id: id);
  @override
  Future<void> helmForgetMemory(String id) => _core.opsHelmForgetMemory(id: id);
  @override
  Future<OpsHelmSummary> helmSummary(String scope, String lang) =>
      _core.opsHelmSummary(scope: scope, lang: lang);
  @override
  Future<OpsDoor> closeOrganization(String confirmName) =>
      _core.opsCloseOrganization(confirmName: confirmName);
  @override
  Future<OpsDoor> cancelCloseOrganization() => _core.opsCancelCloseOrganization();
  @override
  Future<List<String>> deleteAccount() => _core.opsDeleteAccount();
  @override
  Future<List<OpsMembership>> deleteAccountBlockers() => _core.opsDeleteAccountBlockers();
}
