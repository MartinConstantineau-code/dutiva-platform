// What the HR app needs from the core. The real one is the Rust core over
// flutter_rust_bridge (`BridgeCore`); tests use an in-memory fake, so every
// screen is checked in both languages and themes without the native library.
//
// The statutory estimates are pure rules (the core's `hr` module, ADR-0019);
// the workspace (sign-in, the organization door, people and cases) is the
// core's `hr_work` (ADR-0020): an organization's records cached on the
// device and synced. Every rule is the core's; the app only asks.

import 'dart:typed_data';

import 'package:dutiva_bridge/hr.dart';

export 'package:dutiva_bridge/hr.dart'
    show
        AgentCap,
        AgentProposal,
        AgentRun,
        AgentSettings,
        AgentStep,
        Failure,
        HrAdvisorMessage,
        HrAgedCase,
        HrAnalytics,
        HrApplication,
        HrAssessment,
        HrAuthenticity,
        HrClaim,
        HrDataLine,
        HrInterview,
        HrScreening,
        HrSkill,
        HrWorkSample,
        HrAttention,
        HrCount,
        HrExpiries,
        HrExpiry,
        HrLeaveNow,
        HrMilestone,
        HrMonthPoint,
        HrAdvisorReply,
        HrAdvisorThread,
        HrAdvisorTurn,
        HrAnswer,
        HrDocBlock,
        HrDocContext,
        HrDocEvent,
        HrDocument,
        HrExportFile,
        HrActionItem,
        HrActionOutcome,
        HrAttachment,
        HrModelProvider,
        HrModelRoute,
        HrProposedAction,
        HrSigningPackage,
        HrStoredExport,
        HrDocumentDetail,
        HrNewDocument,
        HrQuestionOption,
        HrRendered,
        HrSegment,
        HrSigner,
        HrTemplateCategory,
        HrTemplateQuestion,
        HrTemplateSummary,
        HrChatLine,
        HrOwnModel,
        FailureKind,
        HrCase,
        HrCaseNote,
        HrDoor,
        HrClosingOrganization,
        HrDeadline,
        HrFieldSpec,
        HrFieldValue,
        HrFinding,
        HrGenericRecord,
        HrInvitation,
        HrMemoryFact,
        HrTicket,
        HrOrganization,
        HrTeamMember,
        HrRecordSpec,
        HrFlowAnswered,
        HrFlowDomain,
        HrFlowOption,
        HrFlowRun,
        HrFlowStep,
        HrFlowSummary,
        HrFormulaLine,
        HrGuide,
        HrGuideBlock,
        HrGuideNote,
        HrGuideSection,
        HrGuideSummary,
        HrLawUpdate,
        HrMembership,
        HrNotification,
        HrObligation,
        HrOvertimePay,
        HrPerson,
        HrPolicy,
        HrScore,
        HrScoreComponent,
        HrScoreSnapshot,
        HrTask,
        HrTerminationPay,
        SyncResult;

/// HR's jurisdictions for the estimates, as the core's codes.
enum Jurisdiction {
  ontario('ON'),
  quebec('QC'),
  federal('FED');

  const Jurisdiction(this.code);
  final String code;
}

abstract interface class CorePort {
  /// Statutory termination pay in lieu of notice; null where the
  /// jurisdiction is not encoded (the app hedges, never shows zero).
  /// Throws a [Failure] (`invalidAmount`) for a salary that is not a
  /// positive amount.
  HrTerminationPay? terminationPay(Jurisdiction j, int completedMonths, String annualSalary);

  /// One week's statutory overtime pay; null where not encoded.
  HrOvertimePay? overtimePay(Jurisdiction j, String hoursWorked, String hourlyRate);

  /// The signed-in email, if anyone is signed in on this device.
  Future<String?> signedInEmail();
  Future<void> requestCode(String email);
  Future<void> verifyCode(String email, String code);

  /// Erases this device's copy of the workspace.
  Future<void> signOut();

  /// Deletes the member's own HR/Careers account online, then wipes this device.
  Future<void> deleteAccount();

  /// Claims waiting invitations and reads the member's organizations.
  Future<HrDoor> door();
  Future<HrDoor> createOrganization(String name, String? legalName);
  Future<List<HrMembership>> memberships();
  Future<HrMembership?> activeMembership();
  Future<void> setActiveOrganization(String organizationId);

  /// An organization's own deletion (online; its owner only): asked by
  /// typing its name, closed at once, purged in 30 days unless kept.
  Future<HrDoor> closeOrganization(String confirmName);
  Future<List<HrClosingOrganization>> closingOrganizations();
  Future<HrDoor> keepOrganization(String organizationId);

  /// Leaves the active organization (online); `last_owner` for its only
  /// owner.
  Future<HrDoor> leaveOrganization();

  /// The open cases' and tasks' due dates, soonest first (offline).
  Future<List<HrDeadline>> deadlines();

  /// Any document's current version as a watermarked `pdf` or `docx`.
  Future<HrExportFile> exportDocument(String id, String lang, String format);

  Future<List<HrPerson>> people();

  /// Who may manage a person (empty id for someone new), by name.
  Future<List<HrPerson>> managerChoices(String personId);
  Future<String> savePerson(HrPerson person);
  Future<List<HrCase>> cases();
  Future<String> saveCase(HrCase c);
  Future<List<HrCaseNote>> caseNotes(String caseId);
  Future<String> addCaseNote(String caseId, String body);

  // How much the Advisor may do (ADR-0034; the core's `agent.rs`).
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

  /// The organization's ceiling (ADR-0034): only the kinds it lowers.
  Future<List<AgentCap>> agentCeiling();

  /// Sets it (an admin's; queued with the organization's settings).
  Future<List<AgentCap>> setAgentCeiling(List<AgentCap> caps);

  Future<List<HrTask>> tasks();
  Future<String> saveTask(HrTask task);
  Future<List<HrPolicy>> policies();
  Future<String> savePolicy(HrPolicy policy);
  Future<List<HrFinding>> findings();
  Future<String> saveFinding(HrFinding finding);
  Future<List<HrObligation>> obligations();
  Future<String> saveObligation(HrObligation obligation);

  /// HR's compliance score, computed by the core from the device's copy.
  Future<HrScore> complianceScore();
  Future<List<HrScoreSnapshot>> scoreHistory();
  Future<List<HrNotification>> notifications();

  /// Marks one notification read (online), or all with null.
  Future<void> markNotificationsRead(String? id);

  // The Advisor (ADR-0021): every rule is the core's, the app runs a
  // device model between the turn and the answer.
  Future<String> advisorBrain();
  Future<void> setAdvisorBrain(String brain);
  Future<HrOwnModel?> advisorOwnModel();
  Future<void> setAdvisorOwnModel(String url, String model, String? key);
  Future<void> clearAdvisorOwnModel();
  Future<List<String>> advisorOwnProbe(String url, String? key);

  /// Dutiva staff, who manage where the Advisor runs (online).
  Future<bool> isStaff();
  Future<List<HrModelProvider>> modelProviders();
  Future<List<HrModelRoute>> modelRoutes();
  Future<String> registerModelProvider(
    String name,
    String baseUrl,
    String? secret,
    List<String> accepts,
  );
  Future<void> assignModelRoute(
    String routeId,
    String providerId,
    String model,
    List<String> accepts,
  );
  Future<void> setModelProviderActive(String providerId, bool active);
  Future<List<HrAdvisorThread>> advisorThreads();

  /// One conversation's messages; each reply keeps what it showed when it
  /// came (the last one, synced elsewhere, is read in [lang]).
  Future<List<HrAdvisorMessage>> advisorMessages(String threadId, String lang);

  /// Names a conversation on this device; an empty title gives back the
  /// one from its first question. Refused past 80 characters.
  Future<void> renameAdvisorThread(String threadId, String title);
  Future<HrAdvisorReply> advisorSend(String? threadId, String text, String lang);

  /// Attaches a file to the next Advisor message; the core reads it.
  Future<HrAttachment> advisorAttach(String name, Uint8List bytes);

  /// What is attached to the next message.
  Future<List<HrAttachment>> advisorAttachments();
  Future<void> advisorDetach(String id);

  /// Leaving the conversation: nothing waits for another one.
  Future<void> advisorClearAttachments();

  /// Runs an action the Advisor proposed, once the member confirmed it;
  /// the core checks it again whole. `today` is the member's day.
  Future<HrActionOutcome> runAction(String tool, String params, String lang, String today);
  Future<HrAdvisorTurn> advisorLocalTurn(String? threadId, String text, String lang);
  Future<HrAdvisorReply> advisorLocalAnswer(String? threadId, String text, String reply);

  /// Deletes a conversation: on Dutiva first (online) for a server one,
  /// then here.
  Future<void> forgetAdvisorThread(String threadId);

  /// Whether Dutiva's cloud AI answers on this build at all (the core's
  /// switch, off for now; no network).
  Future<bool> cloudAiOn();

  // Documents (ADR-0020, decision 8): the library and its engine are the
  // core's pure rules; the documents are the organization's records.
  List<HrTemplateSummary> templates(String lang, int headcount, bool unionized);
  List<HrTemplateCategory> templateCategories(String lang);
  List<HrTemplateQuestion> templateQuestions(String tid, String lang);
  HrRendered renderDocument(String tid, List<HrAnswer> answers, HrDocContext ctx);
  Future<List<HrDocument>> documents(String lang);
  Future<HrDocumentDetail> document(String id, String lang);

  /// A signed document as a watermarked PDF (online; owners and admins).
  Future<HrExportFile> exportDocumentPdf(String id, String lang);

  /// A document's stored copies, newest first.
  Future<List<HrStoredExport>> documentExports(String id);

  /// A signed link to a stored copy, good for an hour (online).
  Future<String> storedExportLink(String exportId, String lang);

  /// A signed document's completion record as text.
  Future<HrExportFile> completionRecord(String id, String lang);

  /// What a signing link opens; no session is used (online).
  Future<HrSigningPackage> signingPackage(String token);

  /// Notes that the signer opened the document (best effort).
  Future<void> signingViewed(String token);

  /// Signs with the typed name and the signature's PNG; whether the
  /// document is now signed by everyone.
  Future<bool> signByToken(String token, String signedName, Uint8List png);

  /// Declines to sign.
  Future<void> declineByToken(String token);
  Future<String> createDocument(HrNewDocument doc);
  Future<void> approveDocument(String id);
  Future<void> archiveDocument(String id);
  Future<void> sendForSignature(String id, List<HrSigner> signers, String lang);
  Future<void> voidSignature(String id);

  // Workflows and knowledge: the library is the core's pure data; a run
  // stays on this device.
  List<HrFlowSummary> flows(String lang);
  List<HrGuideSummary> guides(String lang);
  HrGuide guide(String slug, String lang);
  Future<HrFlowRun> flowStart(String slug, String lang);
  Future<HrFlowRun> flowRun(String id, String lang);
  Future<List<HrFlowRun>> flowRuns(String lang);
  Future<HrFlowRun> flowAnswer(String id, String? answer, String lang);
  Future<HrFlowRun> flowBack(String id, String lang);
  Future<void> forgetFlowRun(String id);
  Future<List<HrLawUpdate>> lawUpdates(String lang);

  // The rest of HR's records, one schema per kind (`hr_more`).
  List<HrRecordSpec> recordSpecs();
  Future<List<HrGenericRecord>> records(String kind, String? personId);
  Future<String> saveRecord(String kind, String id, String? personId, List<HrFieldValue> values);

  // Settings, team and billing (`hr_settings`).
  Future<HrOrganization> organizationSettings();
  Future<void> saveOrganization(HrOrganization o);
  Future<List<HrTeamMember>> team();
  Future<List<HrInvitation>> invitations();
  Future<bool> invite(String email, String role, List<String> modules, String? until);
  Future<void> revokeInvitation(String id);
  Future<void> setMemberRole(String memberId, String role);
  Future<void> setMemberScope(String memberId, List<String> modules, String? until);
  Future<void> removeMember(String memberId);
  Future<String> billingCheckout(String plan, String period);
  Future<String> billingPortal();

  // Export, help and the Advisor's memory (`hr_care`).
  Future<String> export();
  Future<HrTicket> supportRequest(String category, String subject, String details, String lang);
  Future<List<HrMemoryFact>> memoryFacts(String? scope, String? entityId, String lang);

  /// Every analytics figure as of [day] (`YYYY-MM-DD`), offline.
  Future<HrAnalytics> analytics(String day);

  /// A candidate's assessments, the server's (offline; owners and admins).
  Future<HrAssessment> candidateAssessment(String candidateId);

  /// The applications sent through the careers portal to the
  /// organization's postings, newest first (offline; ADR-0026).
  Future<List<HrApplication>> applications();

  /// Moves an application to [status]; the core refuses what the employer
  /// may not set, and the server's guard decides at the next sync.
  Future<void> setApplicationStatus(String id, String status);

  /// The statuses an employer may choose for an application now in
  /// [status] (none for one the candidate withdrew).
  List<String> applicationStatusChoices(String status);
  Future<void> confirmMemory(String id);
  Future<void> correctMemory(String id, String words);
  Future<void> forgetMemory(String id);

  /// Sends what is queued and reads the organization again.
  Future<SyncResult> sync();

  /// Accepts the authoritative server copy for one conflicted mutable record.
  Future<void> useServerRow(String kind, String id);

  /// Reapplies this device's conflicting change over the server's revision.
  Future<void> keepLocalRow(String kind, String id);
}

/// The real core.
class BridgeCore implements CorePort {
  BridgeCore(this._core);

  final HrCore _core;

  @override
  HrTerminationPay? terminationPay(Jurisdiction j, int completedMonths, String annualSalary) =>
      hrTerminationPay(
        jurisdiction: j.code,
        completedMonths: completedMonths,
        annualSalary: annualSalary,
      );

  @override
  HrOvertimePay? overtimePay(Jurisdiction j, String hoursWorked, String hourlyRate) =>
      hrOvertimePay(jurisdiction: j.code, hoursWorked: hoursWorked, hourlyRate: hourlyRate);

  @override
  Future<String?> signedInEmail() => _core.signedInEmail();
  @override
  Future<void> requestCode(String email) => _core.requestCode(email: email);
  @override
  Future<void> verifyCode(String email, String code) => _core.verifyCode(email: email, code: code);
  @override
  Future<void> signOut() => _core.signOut();

  @override
  Future<HrDoor> door() => _core.hrDoor();
  @override
  Future<HrDoor> createOrganization(String name, String? legalName) =>
      _core.hrCreateOrganization(name: name, legalName: legalName);
  @override
  Future<List<HrMembership>> memberships() => _core.hrMemberships();
  @override
  Future<HrMembership?> activeMembership() => _core.hrActiveMembership();
  @override
  Future<void> setActiveOrganization(String organizationId) =>
      _core.setHrActiveOrganization(organizationId: organizationId);
  @override
  Future<HrDoor> closeOrganization(String confirmName) =>
      _core.hrCloseOrganization(confirmName: confirmName);
  @override
  Future<List<HrClosingOrganization>> closingOrganizations() => _core.hrClosingOrganizations();
  @override
  Future<HrDoor> keepOrganization(String organizationId) =>
      _core.hrKeepOrganization(organizationId: organizationId);
  @override
  Future<HrDoor> leaveOrganization() => _core.hrLeaveOrganization();
  @override
  Future<void> deleteAccount() => _core.hrDeleteAccount();
  @override
  Future<List<HrDeadline>> deadlines() => _core.hrDeadlines();
  @override
  Future<HrExportFile> exportDocument(String id, String lang, String format) =>
      _core.hrExportDocument(id: id, lang: lang, format: format);

  @override
  Future<List<HrPerson>> people() => _core.hrPeople();
  @override
  Future<List<HrPerson>> managerChoices(String personId) =>
      _core.hrManagerChoices(personId: personId);
  @override
  Future<String> savePerson(HrPerson person) => _core.hrSavePerson(person: person);
  @override
  Future<List<HrCase>> cases() => _core.hrCases();
  @override
  Future<String> saveCase(HrCase c) => _core.hrSaveCase(case_: c);
  @override
  Future<List<HrCaseNote>> caseNotes(String caseId) => _core.hrCaseNotes(caseId: caseId);
  @override
  Future<String> addCaseNote(String caseId, String body) =>
      _core.hrAddCaseNote(caseId: caseId, body: body);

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
  Future<List<AgentCap>> agentCeiling() => _core.hrAgentCeiling();
  @override
  Future<List<AgentCap>> setAgentCeiling(List<AgentCap> caps) =>
      _core.hrSetAgentCeiling(caps: caps);

  @override
  Future<List<HrTask>> tasks() => _core.hrTasks();
  @override
  Future<String> saveTask(HrTask task) => _core.hrSaveTask(task: task);
  @override
  Future<List<HrPolicy>> policies() => _core.hrPolicies();
  @override
  Future<String> savePolicy(HrPolicy policy) => _core.hrSavePolicy(policy: policy);
  @override
  Future<List<HrFinding>> findings() => _core.hrFindings();
  @override
  Future<String> saveFinding(HrFinding finding) => _core.hrSaveFinding(finding: finding);
  @override
  Future<List<HrObligation>> obligations() => _core.hrObligations();
  @override
  Future<String> saveObligation(HrObligation obligation) =>
      _core.hrSaveObligation(obligation: obligation);
  @override
  Future<HrScore> complianceScore() => _core.hrComplianceScore();
  @override
  Future<List<HrScoreSnapshot>> scoreHistory() => _core.hrScoreHistory();
  @override
  Future<List<HrNotification>> notifications() => _core.hrNotifications();
  @override
  Future<void> markNotificationsRead(String? id) => _core.hrMarkNotificationsRead(id: id);

  @override
  Future<String> advisorBrain() => _core.hrAdvisorBrain();
  @override
  Future<void> setAdvisorBrain(String brain) => _core.setHrAdvisorBrain(brain: brain);
  @override
  Future<HrOwnModel?> advisorOwnModel() => _core.hrAdvisorOwnModel();
  @override
  Future<void> setAdvisorOwnModel(String url, String model, String? key) =>
      _core.setHrAdvisorOwnModel(url: url, model: model, key: key);
  @override
  Future<void> clearAdvisorOwnModel() => _core.clearHrAdvisorOwnModel();
  @override
  Future<List<String>> advisorOwnProbe(String url, String? key) =>
      _core.hrAdvisorOwnProbe(url: url, key: key);
  @override
  Future<bool> isStaff() => _core.hrIsStaff();
  @override
  Future<List<HrModelProvider>> modelProviders() => _core.hrModelProviders();
  @override
  Future<List<HrModelRoute>> modelRoutes() => _core.hrModelRoutes();
  @override
  Future<String> registerModelProvider(
    String name,
    String baseUrl,
    String? secret,
    List<String> accepts,
  ) =>
      _core.hrRegisterModelProvider(name: name, baseUrl: baseUrl, secret: secret, accepts: accepts);
  @override
  Future<void> assignModelRoute(
    String routeId,
    String providerId,
    String model,
    List<String> accepts,
  ) => _core.hrAssignModelRoute(
    routeId: routeId,
    providerId: providerId,
    model: model,
    accepts: accepts,
  );
  @override
  Future<void> setModelProviderActive(String providerId, bool active) =>
      _core.hrSetModelProviderActive(providerId: providerId, active: active);
  @override
  Future<List<HrAdvisorThread>> advisorThreads() => _core.hrAdvisorThreads();
  @override
  Future<List<HrAdvisorMessage>> advisorMessages(String threadId, String lang) =>
      _core.hrAdvisorMessages(threadId: threadId, lang: lang);
  @override
  Future<void> renameAdvisorThread(String threadId, String title) =>
      _core.renameHrAdvisorThread(threadId: threadId, title: title);
  @override
  Future<HrAdvisorReply> advisorSend(String? threadId, String text, String lang) =>
      _core.hrAdvisorSend(threadId: threadId, text: text, lang: lang);
  @override
  Future<HrAttachment> advisorAttach(String name, Uint8List bytes) =>
      _core.hrAdvisorAttach(name: name, bytes: bytes);
  @override
  Future<List<HrAttachment>> advisorAttachments() => _core.hrAdvisorAttachments();
  @override
  Future<void> advisorDetach(String id) => _core.hrAdvisorDetach(id: id);
  @override
  Future<void> advisorClearAttachments() => _core.hrAdvisorClearAttachments();
  @override
  Future<HrActionOutcome> runAction(String tool, String params, String lang, String today) =>
      _core.hrRunAction(tool: tool, params: params, lang: lang, today: today);
  @override
  Future<HrAdvisorTurn> advisorLocalTurn(String? threadId, String text, String lang) =>
      _core.hrAdvisorLocalTurn(threadId: threadId, text: text, lang: lang);
  @override
  Future<HrAdvisorReply> advisorLocalAnswer(String? threadId, String text, String reply) =>
      _core.hrAdvisorLocalAnswer(threadId: threadId, text: text, reply: reply);
  @override
  Future<void> forgetAdvisorThread(String threadId) =>
      _core.forgetHrAdvisorThread(threadId: threadId);
  @override
  Future<bool> cloudAiOn() => _core.cloudAiOn();

  @override
  List<HrTemplateSummary> templates(String lang, int headcount, bool unionized) =>
      hrDocumentTemplates(lang: lang, headcount: headcount, unionized: unionized);
  @override
  List<HrTemplateCategory> templateCategories(String lang) => hrDocumentCategories(lang: lang);
  @override
  List<HrTemplateQuestion> templateQuestions(String tid, String lang) =>
      hrDocumentQuestions(tid: tid, lang: lang);
  @override
  HrRendered renderDocument(String tid, List<HrAnswer> answers, HrDocContext ctx) =>
      hrRenderDocument(tid: tid, answers: answers, ctx: ctx);
  @override
  Future<List<HrDocument>> documents(String lang) => _core.hrDocuments(lang: lang);
  @override
  Future<HrDocumentDetail> document(String id, String lang) => _core.hrDocument(id: id, lang: lang);

  @override
  Future<HrExportFile> exportDocumentPdf(String id, String lang) =>
      _core.hrExportDocumentPdf(id: id, lang: lang);

  @override
  Future<List<HrStoredExport>> documentExports(String id) => _core.hrDocumentExports(id: id);

  @override
  Future<String> storedExportLink(String exportId, String lang) =>
      _core.hrStoredExportLink(exportId: exportId, lang: lang);

  @override
  Future<HrExportFile> completionRecord(String id, String lang) =>
      _core.hrCompletionRecord(id: id, lang: lang);

  @override
  Future<HrSigningPackage> signingPackage(String token) => _core.hrSigningPackage(token: token);

  @override
  Future<void> signingViewed(String token) => _core.hrSigningViewed(token: token);

  @override
  Future<bool> signByToken(String token, String signedName, Uint8List png) =>
      _core.hrSignByToken(token: token, signedName: signedName, png: png);

  @override
  Future<void> declineByToken(String token) => _core.hrDeclineByToken(token: token);
  @override
  Future<String> createDocument(HrNewDocument doc) => _core.hrCreateDocument(new_: doc);
  @override
  Future<void> approveDocument(String id) => _core.hrApproveDocument(id: id);
  @override
  Future<void> archiveDocument(String id) => _core.hrArchiveDocument(id: id);
  @override
  Future<void> sendForSignature(String id, List<HrSigner> signers, String lang) =>
      _core.hrSendForSignature(id: id, signers: signers, lang: lang);
  @override
  Future<void> voidSignature(String id) => _core.hrVoidSignature(id: id);

  @override
  List<HrFlowSummary> flows(String lang) => hrFlows(lang: lang);
  @override
  List<HrGuideSummary> guides(String lang) => hrGuides(lang: lang);
  @override
  HrGuide guide(String slug, String lang) => hrGuide(slug: slug, lang: lang);
  @override
  Future<HrFlowRun> flowStart(String slug, String lang) =>
      _core.hrFlowStart(slug: slug, lang: lang);
  @override
  Future<HrFlowRun> flowRun(String id, String lang) => _core.hrFlowRun(id: id, lang: lang);
  @override
  Future<List<HrFlowRun>> flowRuns(String lang) => _core.hrFlowRuns(lang: lang);
  @override
  Future<HrFlowRun> flowAnswer(String id, String? answer, String lang) =>
      _core.hrFlowAnswer(id: id, answer: answer, lang: lang);
  @override
  Future<HrFlowRun> flowBack(String id, String lang) => _core.hrFlowBack(id: id, lang: lang);
  @override
  Future<void> forgetFlowRun(String id) => _core.forgetHrFlowRun(id: id);
  @override
  Future<List<HrLawUpdate>> lawUpdates(String lang) => _core.hrLawUpdates(lang: lang);

  @override
  List<HrRecordSpec> recordSpecs() => hrRecordSpecs();
  @override
  Future<List<HrGenericRecord>> records(String kind, String? personId) =>
      _core.hrRecords(kind: kind, personId: personId);
  @override
  Future<String> saveRecord(String kind, String id, String? personId, List<HrFieldValue> values) =>
      _core.hrSaveRecord(kind: kind, id: id, personId: personId, values: values);

  @override
  Future<HrOrganization> organizationSettings() => _core.hrOrganization();
  @override
  Future<void> saveOrganization(HrOrganization o) => _core.hrSaveOrganization(organization: o);
  @override
  Future<List<HrTeamMember>> team() => _core.hrTeam();
  @override
  Future<List<HrInvitation>> invitations() => _core.hrInvitations();
  @override
  Future<bool> invite(String email, String role, List<String> modules, String? until) =>
      _core.hrInvite(email: email, role: role, grantedModules: modules, accessExpiresAt: until);
  @override
  Future<void> revokeInvitation(String id) => _core.hrRevokeInvitation(id: id);
  @override
  Future<void> setMemberRole(String memberId, String role) =>
      _core.hrSetMemberRole(memberId: memberId, role: role);
  @override
  Future<void> setMemberScope(String memberId, List<String> modules, String? until) =>
      _core.hrSetMemberScope(memberId: memberId, grantedModules: modules, accessExpiresAt: until);
  @override
  Future<void> removeMember(String memberId) => _core.hrRemoveMember(memberId: memberId);
  @override
  Future<String> billingCheckout(String plan, String period) =>
      _core.hrBillingCheckout(plan: plan, period: period);
  @override
  Future<String> billingPortal() => _core.hrBillingPortal();

  @override
  Future<String> export() => _core.hrExport();
  @override
  Future<HrTicket> supportRequest(String category, String subject, String details, String lang) =>
      _core.hrSupportRequest(
        category: category,
        subject: subject,
        description: details,
        lang: lang,
      );
  @override
  Future<HrAnalytics> analytics(String day) => _core.hrAnalytics(today: day);

  @override
  Future<HrAssessment> candidateAssessment(String candidateId) =>
      _core.hrCandidateAssessment(candidateId: candidateId);

  @override
  Future<List<HrApplication>> applications() => _core.hrApplications();
  @override
  Future<void> setApplicationStatus(String id, String status) =>
      _core.hrSetApplicationStatus(id: id, status: status);
  @override
  List<String> applicationStatusChoices(String status) =>
      hrApplicationStatusChoices(status: status);

  @override
  Future<List<HrMemoryFact>> memoryFacts(String? scope, String? entityId, String lang) =>
      _core.hrMemoryFacts(scope: scope, entityId: entityId, lang: lang);
  @override
  Future<void> confirmMemory(String id) => _core.hrConfirmMemory(id: id);
  @override
  Future<void> correctMemory(String id, String words) =>
      _core.hrCorrectMemory(id: id, statement: words);
  @override
  Future<void> forgetMemory(String id) => _core.hrForgetMemory(id: id);

  @override
  Future<SyncResult> sync() => _core.sync_();

  @override
  Future<void> useServerRow(String kind, String id) => _core.hrUseServerRow(kind: kind, id: id);

  @override
  Future<void> keepLocalRow(String kind, String id) => _core.hrKeepLocalRow(kind: kind, id: id);
}
