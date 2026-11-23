// What the HR app needs from the core. The real one is the Rust core over
// flutter_rust_bridge (`BridgeCore`); tests use an in-memory fake, so every
// screen is checked in both languages and themes without the native library.
//
// The statutory estimates are pure rules (the core's `hr` module, ADR-0019);
// the workspace (sign-in, the organization door, people and cases) is the
// core's `hr_work` (ADR-0020): an organization's records cached on the
// device and synced. Every rule is the core's; the app only asks.

import 'package:dutiva_bridge/dutiva_bridge.dart';

export 'package:dutiva_bridge/dutiva_bridge.dart'
    show
        Failure,
        HrAdvisorMessage,
        HrAdvisorReply,
        HrAdvisorThread,
        HrAdvisorTurn,
        HrChatLine,
        HrOwnModel,
        FailureKind,
        HrCase,
        HrCaseNote,
        HrDoor,
        HrFinding,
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

  /// Claims waiting invitations and reads the member's organizations.
  Future<HrDoor> door();
  Future<HrDoor> createOrganization(String name, String? legalName);
  Future<List<HrMembership>> memberships();
  Future<HrMembership?> activeMembership();
  Future<void> setActiveOrganization(String organizationId);

  Future<List<HrPerson>> people();
  Future<String> savePerson(HrPerson person);
  Future<List<HrCase>> cases();
  Future<String> saveCase(HrCase c);
  Future<List<HrCaseNote>> caseNotes(String caseId);
  Future<String> addCaseNote(String caseId, String body);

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
  Future<List<HrAdvisorThread>> advisorThreads();
  Future<List<HrAdvisorMessage>> advisorMessages(String threadId);
  Future<HrAdvisorReply> advisorSend(String? threadId, String text, String lang);
  Future<HrAdvisorTurn> advisorLocalTurn(String? threadId, String text, String lang);
  Future<HrAdvisorReply> advisorLocalAnswer(String? threadId, String text, String reply);
  Future<void> forgetAdvisorThread(String threadId);

  /// Sends what is queued and reads the organization again.
  Future<SyncResult> sync();
}

/// The real core.
class BridgeCore implements CorePort {
  BridgeCore(this._core);

  final DutivaCore _core;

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
  Future<List<HrPerson>> people() => _core.hrPeople();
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
  Future<List<HrAdvisorThread>> advisorThreads() => _core.hrAdvisorThreads();
  @override
  Future<List<HrAdvisorMessage>> advisorMessages(String threadId) =>
      _core.hrAdvisorMessages(threadId: threadId);
  @override
  Future<HrAdvisorReply> advisorSend(String? threadId, String text, String lang) =>
      _core.hrAdvisorSend(threadId: threadId, text: text, lang: lang);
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
  Future<SyncResult> sync() => _core.sync_();
}
