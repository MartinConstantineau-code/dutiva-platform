// What the Careers app needs from the core. The real one is the Rust core
// over flutter_rust_bridge (`BridgeCore`); tests use an in-memory fake, so
// every screen is checked in both languages and themes without the native
// library. Every rule is the core's (`careers.rs`, `careers_more.rs`,
// `careers_claire.rs`, `careers_resume.rs`; ADR-0026); the app only asks.

import 'dart:typed_data';

import 'package:dutiva_bridge/careers.dart';

export 'package:dutiva_bridge/careers.dart'
    show
        AgentProposal,
        AgentRun,
        AgentSettings,
        AgentStep,
        CareersAgentApplication,
        CareersAgentScan,
        CareersAgentSettings,
        CareersApplication,
        CareersBoardFilter,
        CareersChatLine,
        CareersClaireMessage,
        CareersClaireReply,
        CareersClaireSource,
        CareersClaireThread,
        CareersClaireTurn,
        CareersFacets,
        CareersOwnModel,
        CareersPosting,
        CareersProfile,
        CareersResumeFields,
        CareersToolResult,
        Failure,
        FailureKind,
        RustLibCareers,
        SyncResult;

abstract interface class CorePort {
  // Signing in.
  Future<String?> signedInEmail();
  Future<void> requestCode(String email);
  Future<void> verifyCode(String email, String code);
  Future<void> acceptLink(String url);
  Future<void> signOut();

  /// Sends what is queued and reads the candidate's records again.
  Future<SyncResult> sync();

  // The profile and its résumé.
  Future<CareersProfile?> profile();
  Future<String> saveProfile(CareersProfile profile);
  CareersResumeFields readResume(String name, Uint8List bytes);
  CareersProfile prefill(CareersProfile profile, CareersResumeFields read);

  // The board and applying.
  Future<List<CareersPosting>> board(CareersBoardFilter filter, String today);
  Future<CareersFacets> facets(String today);
  Future<CareersPosting?> posting(String id);
  Future<List<CareersApplication>> applications();
  Future<String> apply(String postingId, String? coverLetter, String resume, String today);
  Future<void> withdraw(String id);

  /// Uses the authoritative server copy for one conflicted row.
  Future<void> useServerRow(String kind, String id);

  /// Reapplies this device's conflicted row over the server's revision.
  Future<void> keepLocalRow(String kind, String id);

  // Leaving with the data.
  Future<String> exportJson();
  Future<void> deleteProfile();

  /// Deletes the candidate's own HR/Careers account online, then wipes this device.
  Future<void> deleteAccount();

  // The job-search agent (it runs on the server).
  Future<CareersAgentSettings> agentSettings();
  Future<void> saveAgentSettings(CareersAgentSettings settings);
  Future<List<CareersAgentApplication>> agentApplications();
  Future<void> agentSkip(String id);
  Future<CareersAgentScan> agentScan();
  Future<String> agentSubmit(String id);
  Future<void> consentAutoSubmit(String version, int dailyCap);
  Future<void> withdrawAutoSubmit();

  // How much Claire may do (ADR-0034; the core's `agent.rs`). Named
  // `assistant…` here: `agent…` above is the job-search agent's.
  Future<AgentSettings> assistantSettings();
  Future<AgentSettings> assistantSetLevel(String level);
  Future<AgentSettings> assistantSetPaused(bool paused);
  Future<AgentRun> assistantRun();
  Future<AgentRun> assistantAsk();
  Future<List<AgentProposal>> assistantProposals();
  Future<List<AgentProposal>> assistantLog(int limit);
  Future<AgentProposal> assistantApprove(String id);
  Future<AgentProposal> assistantDecline(String id);
  Future<AgentProposal> assistantUndo(String id);
  Future<AgentProposal> assistantLater(String id);
  Future<AgentSettings> assistantMute(String id);
  Future<AgentSettings> assistantUnmute(String action);
  Future<AgentSettings> assistantSetWeekly(int? day);

  // The four tools.
  Future<CareersToolResult> tool(
    String tool,
    String title,
    String description,
    List<String> requirements,
    String resume,
    String lang,
  );

  // Claire.
  Future<String> claireBrain();
  Future<void> setClaireBrain(String brain);
  Future<bool> claireSharesProfile();
  Future<void> setClaireSharesProfile(bool on);
  Future<CareersOwnModel?> claireOwnModel();
  Future<void> setClaireOwnModel(String url, String model, String? key);
  Future<void> clearClaireOwnModel();
  Future<List<String>> claireOwnProbe(String url, String? key);
  Future<List<CareersClaireThread>> claireThreads();
  Future<List<CareersClaireMessage>> claireMessages(String threadId);
  Future<void> claireRefresh();
  Future<CareersClaireReply> claireSend(String? threadId, String text, String lang);
  Future<CareersClaireTurn> claireLocalTurn(String? threadId, String text, String lang);
  Future<CareersClaireReply> claireLocalAnswer(String? threadId, String text, String reply);
  Future<void> forgetClaireThread(String threadId);
}

/// The real core.
class BridgeCore implements CorePort {
  BridgeCore(this._core);
  final CareersCore _core;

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
  Future<CareersProfile?> profile() => _core.careersProfile();
  @override
  Future<String> saveProfile(CareersProfile profile) => _core.careersSaveProfile(profile: profile);
  @override
  CareersResumeFields readResume(String name, Uint8List bytes) =>
      careersReadResume(name: name, bytes: bytes);
  @override
  CareersProfile prefill(CareersProfile profile, CareersResumeFields read) =>
      careersPrefillProfile(profile: profile, read: read);

  @override
  Future<List<CareersPosting>> board(CareersBoardFilter filter, String today) =>
      _core.careersBoard(filter: filter, today: today);
  @override
  Future<CareersFacets> facets(String today) => _core.careersBoardFacets(today: today);
  @override
  Future<CareersPosting?> posting(String id) => _core.careersPosting(id: id);
  @override
  Future<List<CareersApplication>> applications() => _core.careersApplications();
  @override
  Future<String> apply(String postingId, String? coverLetter, String resume, String today) => _core
      .careersApply(postingId: postingId, coverLetter: coverLetter, resume: resume, today: today);
  @override
  Future<void> withdraw(String id) => _core.careersWithdraw(id: id);
  @override
  Future<void> useServerRow(String kind, String id) =>
      _core.careersUseServerRow(kind: kind, id: id);
  @override
  Future<void> keepLocalRow(String kind, String id) =>
      _core.careersKeepLocalRow(kind: kind, id: id);

  @override
  Future<String> exportJson() => _core.careersExport();
  @override
  Future<void> deleteProfile() => _core.careersDeleteProfile();
  @override
  Future<void> deleteAccount() => _core.careersDeleteAccount();

  @override
  Future<CareersAgentSettings> agentSettings() => _core.careersAgentSettings();
  @override
  Future<void> consentAutoSubmit(String version, int dailyCap) =>
      _core.careersConsentAutoSubmit(version: version, dailyCap: dailyCap);
  @override
  Future<void> withdrawAutoSubmit() => _core.careersWithdrawAutoSubmit();
  @override
  Future<AgentSettings> assistantSettings() => _core.agentSettings();
  @override
  Future<AgentSettings> assistantSetLevel(String level) => _core.agentSetLevel(level: level);
  @override
  Future<AgentSettings> assistantSetPaused(bool paused) => _core.agentSetPaused(paused: paused);
  @override
  Future<AgentRun> assistantRun() => _core.agentRun();
  @override
  Future<AgentRun> assistantAsk() => _core.agentAsk();
  @override
  Future<List<AgentProposal>> assistantProposals() => _core.agentProposals();
  @override
  Future<List<AgentProposal>> assistantLog(int limit) => _core.agentLog(limit: limit);
  @override
  Future<AgentProposal> assistantApprove(String id) => _core.agentApprove(id: id);
  @override
  Future<AgentProposal> assistantDecline(String id) => _core.agentDecline(id: id);
  @override
  Future<AgentProposal> assistantUndo(String id) => _core.agentUndo(id: id);
  @override
  Future<AgentProposal> assistantLater(String id) => _core.agentLater(id: id, days: 0);
  @override
  Future<AgentSettings> assistantMute(String id) => _core.agentMute(id: id);
  @override
  Future<AgentSettings> assistantUnmute(String action) => _core.agentUnmute(action: action);
  @override
  Future<AgentSettings> assistantSetWeekly(int? day) => _core.agentSetWeekly(day: day);
  @override
  Future<void> saveAgentSettings(CareersAgentSettings settings) =>
      _core.careersSaveAgentSettings(settings: settings);
  @override
  Future<List<CareersAgentApplication>> agentApplications() => _core.careersAgentApplications();
  @override
  Future<void> agentSkip(String id) => _core.careersAgentSkip(id: id);
  @override
  Future<CareersAgentScan> agentScan() => _core.careersAgentScan();
  @override
  Future<String> agentSubmit(String id) => _core.careersAgentSubmit(id: id);

  @override
  Future<CareersToolResult> tool(
    String tool,
    String title,
    String description,
    List<String> requirements,
    String resume,
    String lang,
  ) => _core.careersTool(
    tool: tool,
    jobTitle: title,
    jobDescription: description,
    requirements: requirements,
    resume: resume,
    lang: lang,
  );

  @override
  Future<String> claireBrain() => _core.careersClaireBrain();
  @override
  Future<void> setClaireBrain(String brain) => _core.setCareersClaireBrain(brain: brain);
  @override
  Future<bool> claireSharesProfile() => _core.careersClaireSharesProfile();
  @override
  Future<void> setClaireSharesProfile(bool on) => _core.setCareersClaireSharesProfile(on_: on);
  @override
  Future<CareersOwnModel?> claireOwnModel() => _core.careersClaireOwnModel();
  @override
  Future<void> setClaireOwnModel(String url, String model, String? key) =>
      _core.setCareersClaireOwnModel(url: url, model: model, key: key);
  @override
  Future<void> clearClaireOwnModel() => _core.clearCareersClaireOwnModel();
  @override
  Future<List<String>> claireOwnProbe(String url, String? key) =>
      _core.careersClaireOwnProbe(url: url, key: key);
  @override
  Future<List<CareersClaireThread>> claireThreads() => _core.careersClaireThreads();
  @override
  Future<List<CareersClaireMessage>> claireMessages(String threadId) =>
      _core.careersClaireMessages(threadId: threadId);
  @override
  Future<void> claireRefresh() => _core.careersClaireRefresh();
  @override
  Future<CareersClaireReply> claireSend(String? threadId, String text, String lang) =>
      _core.careersClaireSend(threadId: threadId, text: text, lang: lang);
  @override
  Future<CareersClaireTurn> claireLocalTurn(String? threadId, String text, String lang) =>
      _core.careersClaireLocalTurn(threadId: threadId, text: text, lang: lang);
  @override
  Future<CareersClaireReply> claireLocalAnswer(String? threadId, String text, String reply) =>
      _core.careersClaireLocalAnswer(threadId: threadId, text: text, reply: reply);
  @override
  Future<void> forgetClaireThread(String threadId) =>
      _core.forgetCareersClaireThread(threadId: threadId);
}
