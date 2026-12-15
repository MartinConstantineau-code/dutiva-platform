// What the Press app needs from the core. The real one is the Rust core over
// flutter_rust_bridge (`BridgeCore`); tests use an in-memory fake, so every
// screen is checked in both languages and themes without the native library.
//
// Every rule is the core's (`press.rs`, ADR-0022): who may move a campaign,
// when a release reaches the newsroom, when a pitch is sent. The app only
// asks, and shows the core's refusal codes in words.

import 'package:dutiva_bridge/press.dart';

export 'package:dutiva_bridge/press.dart'
    show
        AgentCap,
        AgentProposal,
        AgentRun,
        AgentSettings,
        AgentStep,
        Failure,
        FailureKind,
        PressCalendarItem,
        PressCampaign,
        PressContact,
        PressContent,
        PressDeskCounts,
        PressDoor,
        PressMembership,
        PressTeamMember,
        PressInvitation,
        PressMention,
        PressOutlet,
        PressPitch,
        PressRelease,
        PressList,
        PressListMember,
        PressKeyword,
        PressGeoPrompt,
        PressFeed,
        PressBrief,
        PressAsset,
        PressSuggestion,
        PressDeskRun,
        PressReport,
        PressReportOutlet,
        PressOwnModel,
        PressPaigeThread,
        PressPaigeAction,
        PressPaigeMessage,
        PressPaigeReply,
        PressChatLine,
        PressPaigeTurn,
        PressDraft,
        PressLinkMeta,
        PressAttachment,
        SyncResult;

abstract interface class CorePort {
  /// The signed-in email, if anyone is signed in on this device.
  Future<String?> signedInEmail();
  Future<void> requestCode(String email);
  Future<void> verifyCode(String email, String code);

  /// Erases this device's copy of the desk.
  Future<void> signOut();

  /// Claims waiting invitations and reads the member's organizations.
  Future<PressDoor> door();
  Future<PressDoor> createOrganization(String name);
  Future<PressDoor> leaveOrganization();

  /// Closes the active organization (the owner types its exact name) or
  /// takes a closing back before its purge day.
  Future<String> closeOrganization(String confirmName);
  Future<PressDoor> cancelOrganizationClose(String organizationId);

  /// The active organization's team and its waiting invitations (online).
  Future<List<PressTeamMember>> team();
  Future<List<PressInvitation>> invitations();
  Future<void> invite(String email, String role);
  Future<void> withdrawInvitation(String id);
  Future<void> setRole(String userId, String role);
  Future<void> removeMember(String userId);

  /// The organization's own website, used to tell citations from mentions.
  Future<String> organizationWebsite();
  Future<void> setOrganizationWebsite(String website);

  /// Everything the member may read in the active organization, as JSON (offline).
  Future<String> exportJson();

  /// Deletes the member's Press account online, then wipes this device.
  Future<void> deleteAccount();

  Future<List<PressMembership>> memberships();
  Future<PressMembership?> activeMembership();
  Future<void> setActiveOrganization(String organizationId);

  /// The organization's ceiling (ADR-0034): only the kinds it lowers.
  Future<List<AgentCap>> agentCeiling();

  /// Sets it (an admin's; synced with the organization's settings).
  Future<List<AgentCap>> setAgentCeiling(List<AgentCap> caps);

  Future<List<PressCampaign>> campaigns();
  Future<String> saveCampaign(PressCampaign c);
  Future<List<PressContent>> content();
  Future<String> saveContent(PressContent c);
  Future<List<PressRelease>> releases();
  Future<String> saveRelease(PressRelease r);
  Future<void> publishRelease(String id);
  Future<void> unpublishRelease(String id);
  Future<List<PressOutlet>> outlets();
  Future<String> saveOutlet(PressOutlet o);
  Future<List<PressContact>> contacts();
  Future<String> saveContact(PressContact c);
  Future<List<PressPitch>> pitches();
  Future<String> savePitch(PressPitch p);
  Future<String> pitchMailto(String id, String lang);
  Future<void> markPitchSent(String id);
  Future<void> pitchOutcome(String id, String outcome, String note);
  Future<List<PressMention>> mentions();
  Future<String> saveMention(PressMention m);

  Future<List<PressList>> lists();
  Future<String> saveList(PressList l);
  Future<List<PressListMember>> listMembers(String listId);
  Future<String> addToList(String listId, String contactId);
  Future<List<PressKeyword>> keywords();
  Future<String> saveKeyword(PressKeyword k);
  Future<void> checkKeyword(String id, int? position);
  Future<List<PressGeoPrompt>> geoPrompts();
  Future<String> saveGeoPrompt(PressGeoPrompt p);
  Future<void> checkGeoPrompt(String id, String result, String note);
  Future<List<PressFeed>> feeds();
  Future<String> saveFeed(PressFeed f);
  Future<List<PressBrief>> briefs();
  Future<String> saveBrief(PressBrief b);
  Future<List<PressAsset>> assets();
  Future<String> saveAsset(PressAsset a);
  Future<String> uploadAssetFile(String id, List<int> bytes);
  Future<void> setAssetVisible(String id, bool visible);

  /// Deletes a record of [kind] (the core's kind codes); what went out stays.
  Future<void> deleteRecord(String kind, String id);

  /// Accepts the authoritative server copy for one conflicted record.
  Future<void> useServerRow(String kind, String id);

  /// Reapplies this device's conflicting change over the server's revision.
  Future<void> keepLocalRow(String kind, String id);

  /// The review queue and the sweep's runs, as last synced (offline).
  Future<List<PressSuggestion>> suggestions();
  Future<List<PressDeskRun>> deskRuns();

  /// The month's report (`YYYY-MM`) as of the reader's [today] (offline).
  Future<PressReport> report(String month, String today);

  // Paige (ADR-0018, ADR-0022 decision 5): the core builds every turn.
  Future<String> paigeBrain();
  Future<void> setPaigeBrain(String brain);
  Future<PressOwnModel?> paigeOwnModel();
  Future<void> setPaigeOwnModel(String url, String model, String? key);
  Future<void> clearPaigeOwnModel();
  Future<List<String>> paigeOwnProbe(String url, String? key);
  Future<List<PressPaigeThread>> paigeThreads();
  Future<List<PressPaigeMessage>> paigeMessages(String threadId);
  Future<PressPaigeReply> paigeSend(
    String? threadId,
    String text,
    String lang, [
    List<PressAttachment> files = const [],
  ]);
  Future<PressPaigeTurn> paigeLocalTurn(
    String? threadId,
    String text,
    String lang, [
    List<PressAttachment> files = const [],
  ]);
  Future<PressPaigeReply> paigeLocalAnswer(
    String? threadId,
    String text,
    String reply, [
    List<String> fileNames = const [],
  ]);

  // Paige's help in the forms (online): prefills write nothing; proposals
  // wait in the review queue.
  Future<PressLinkMeta> fetchMeta(String url);
  Future<PressDraft> draftContent(String kind, String channel, String title, String notes);
  Future<PressDraft> writeRelease(String angle, String facts);
  Future<String> suggestTone(String title, String source, String? mentionId);
  Future<String> monthSummary(String month, String today, String lang);
  Future<void> proposePitch(String contactId, String angle, String lang);
  Future<void> proposeMediaList(String story, String? listId, String listName, String lang);
  Future<void> proposeBrief(String kind, String subject, String? contactId);
  Future<void> proposePrompts(String lang);
  Future<void> forgetPaigeThread(String threadId);
  Future<void> paigeUndo(String threadId, String messageId);

  /// Accepts or dismisses a review-queue proposal (online); a release for
  /// the newsroom comes back by id, for the person's own publish.
  Future<String?> resolveSuggestion(String id, bool accept);

  // How much Paige may do on the device (ADR-0034; the core's `agent.rs`,
  // `press_desk.rs`).
  Future<AgentSettings> agentSettings();
  Future<AgentSettings> agentSetLevel(String level);
  Future<AgentSettings> agentSetPaused(bool paused);
  Future<AgentSettings> agentSetAct(String kind, bool on);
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

  /// Asks the sweep to run now: `sync-feeds` or `check-prompts` (online).
  Future<void> runSweep(String what);

  /// The public newsroom's address in [lang], or a release's there.
  Future<String?> newsroomUrl(String lang, String? releaseId);
  Future<String> newsroomEmail();
  Future<void> setNewsroomEmail(String email);

  /// The editorial calendar between two days, in [lang]'s words (offline).
  Future<List<PressCalendarItem>> calendar(String from, String to, String lang);

  /// The Desk's counts as of [today] (offline).
  Future<PressDeskCounts> deskCounts(String today);

  /// Sends what is queued and reads the desk again.
  Future<SyncResult> sync();
}

/// The real core.
class BridgeCore implements CorePort {
  BridgeCore(this._core);

  final PressCore _core;

  @override
  Future<String?> signedInEmail() => _core.signedInEmail();
  @override
  Future<void> requestCode(String email) => _core.requestCode(email: email);
  @override
  Future<void> verifyCode(String email, String code) => _core.verifyCode(email: email, code: code);
  @override
  Future<void> signOut() => _core.signOut();

  @override
  Future<PressDoor> door() => _core.pressDoor();
  @override
  Future<PressDoor> createOrganization(String name) => _core.pressCreateOrganization(name: name);
  @override
  Future<PressDoor> leaveOrganization() => _core.pressLeaveOrganization();
  @override
  Future<String> closeOrganization(String confirmName) =>
      _core.pressCloseOrganization(confirmName: confirmName);
  @override
  Future<PressDoor> cancelOrganizationClose(String organizationId) =>
      _core.pressCancelOrganizationClose(organizationId: organizationId);
  @override
  Future<List<PressTeamMember>> team() => _core.pressTeam();
  @override
  Future<List<PressInvitation>> invitations() => _core.pressInvitations();
  @override
  Future<void> invite(String email, String role) => _core.pressInvite(email: email, role: role);
  @override
  Future<void> withdrawInvitation(String id) => _core.pressWithdrawInvitation(id: id);
  @override
  Future<void> setRole(String userId, String role) =>
      _core.pressSetRole(userId: userId, role: role);
  @override
  Future<void> removeMember(String userId) => _core.pressRemoveMember(userId: userId);
  @override
  Future<String> organizationWebsite() => _core.pressOrganizationWebsite();
  @override
  Future<void> setOrganizationWebsite(String website) =>
      _core.pressSetOrganizationWebsite(website: website);
  @override
  Future<String> exportJson() => _core.pressExport();
  @override
  Future<void> deleteAccount() => _core.pressDeleteAccount();
  @override
  Future<List<PressMembership>> memberships() => _core.pressMemberships();
  @override
  Future<PressMembership?> activeMembership() => _core.pressActiveMembership();
  @override
  Future<void> setActiveOrganization(String organizationId) =>
      _core.setPressActiveOrganization(organizationId: organizationId);
  @override
  Future<List<AgentCap>> agentCeiling() => _core.pressAgentCeiling();
  @override
  Future<List<AgentCap>> setAgentCeiling(List<AgentCap> caps) =>
      _core.pressSetAgentCeiling(caps: caps);

  @override
  Future<List<PressCampaign>> campaigns() => _core.pressCampaigns();
  @override
  Future<String> saveCampaign(PressCampaign c) => _core.pressSaveCampaign(campaign: c);
  @override
  Future<List<PressContent>> content() => _core.pressContent();
  @override
  Future<String> saveContent(PressContent c) => _core.pressSaveContent(content: c);
  @override
  Future<List<PressRelease>> releases() => _core.pressReleases();
  @override
  Future<String> saveRelease(PressRelease r) => _core.pressSaveRelease(release: r);
  @override
  Future<void> publishRelease(String id) => _core.pressPublishRelease(id: id);
  @override
  Future<void> unpublishRelease(String id) => _core.pressUnpublishRelease(id: id);
  @override
  Future<List<PressOutlet>> outlets() => _core.pressOutlets();
  @override
  Future<String> saveOutlet(PressOutlet o) => _core.pressSaveOutlet(outlet: o);
  @override
  Future<List<PressContact>> contacts() => _core.pressContacts();
  @override
  Future<String> saveContact(PressContact c) => _core.pressSaveContact(contact: c);
  @override
  Future<List<PressPitch>> pitches() => _core.pressPitches();
  @override
  Future<String> savePitch(PressPitch p) => _core.pressSavePitch(pitch: p);
  @override
  Future<String> pitchMailto(String id, String lang) => _core.pressPitchMailto(id: id, lang: lang);
  @override
  Future<void> markPitchSent(String id) => _core.pressMarkPitchSent(id: id, at: null);
  @override
  Future<void> pitchOutcome(String id, String outcome, String note) =>
      _core.pressPitchOutcome(id: id, outcome: outcome, note: note);
  @override
  Future<List<PressMention>> mentions() => _core.pressMentions();
  @override
  Future<String> saveMention(PressMention m) => _core.pressSaveMention(mention: m);

  @override
  Future<List<PressList>> lists() => _core.pressLists();
  @override
  Future<String> saveList(PressList l) => _core.pressSaveList(list: l);
  @override
  Future<List<PressListMember>> listMembers(String listId) =>
      _core.pressListMembers(listId: listId);
  @override
  Future<String> addToList(String listId, String contactId) =>
      _core.pressAddToList(listId: listId, contactId: contactId);
  @override
  Future<List<PressKeyword>> keywords() => _core.pressKeywords();
  @override
  Future<String> saveKeyword(PressKeyword k) => _core.pressSaveKeyword(keyword: k);
  @override
  Future<void> checkKeyword(String id, int? position) =>
      _core.pressCheckKeyword(id: id, position: position);
  @override
  Future<List<PressGeoPrompt>> geoPrompts() => _core.pressGeoPrompts();
  @override
  Future<String> saveGeoPrompt(PressGeoPrompt p) => _core.pressSaveGeoPrompt(geoPrompt: p);
  @override
  Future<void> checkGeoPrompt(String id, String result, String note) =>
      _core.pressCheckGeoPrompt(id: id, result: result, note: note);
  @override
  Future<List<PressFeed>> feeds() => _core.pressFeeds();
  @override
  Future<String> saveFeed(PressFeed f) => _core.pressSaveFeed(feed: f);
  @override
  Future<List<PressBrief>> briefs() => _core.pressBriefs();
  @override
  Future<String> saveBrief(PressBrief b) => _core.pressSaveBrief(brief: b);
  @override
  Future<List<PressAsset>> assets() => _core.pressAssets();
  @override
  Future<String> saveAsset(PressAsset a) => _core.pressSaveAsset(asset: a);
  @override
  Future<String> uploadAssetFile(String id, List<int> bytes) =>
      _core.pressUploadAssetFile(id: id, bytes: bytes);
  @override
  Future<void> setAssetVisible(String id, bool visible) =>
      _core.pressSetAssetVisible(id: id, visible: visible);
  @override
  Future<void> deleteRecord(String kind, String id) => _core.pressDeleteRecord(kind: kind, id: id);
  @override
  Future<void> useServerRow(String kind, String id) => _core.pressUseServerRow(kind: kind, id: id);
  @override
  Future<void> keepLocalRow(String kind, String id) => _core.pressKeepLocalRow(kind: kind, id: id);
  @override
  Future<List<PressSuggestion>> suggestions() => _core.pressSuggestions();
  @override
  Future<List<PressDeskRun>> deskRuns() => _core.pressDeskRuns();
  @override
  Future<PressReport> report(String month, String today) =>
      _core.pressReport(month: month, today: today);

  @override
  Future<String> paigeBrain() => _core.pressPaigeBrain();
  @override
  Future<void> setPaigeBrain(String brain) => _core.setPressPaigeBrain(brain: brain);
  @override
  Future<PressOwnModel?> paigeOwnModel() => _core.pressPaigeOwnModel();
  @override
  Future<void> setPaigeOwnModel(String url, String model, String? key) =>
      _core.setPressPaigeOwnModel(url: url, model: model, key: key);
  @override
  Future<void> clearPaigeOwnModel() => _core.clearPressPaigeOwnModel();
  @override
  Future<List<String>> paigeOwnProbe(String url, String? key) =>
      _core.pressPaigeOwnProbe(url: url, key: key);
  @override
  Future<List<PressPaigeThread>> paigeThreads() => _core.pressPaigeThreads();
  @override
  Future<List<PressPaigeMessage>> paigeMessages(String threadId) =>
      _core.pressPaigeMessages(threadId: threadId);
  @override
  Future<PressPaigeReply> paigeSend(
    String? threadId,
    String text,
    String lang, [
    List<PressAttachment> files = const [],
  ]) => _core.pressPaigeSend(threadId: threadId, text: text, lang: lang, files: files);
  @override
  Future<PressPaigeTurn> paigeLocalTurn(
    String? threadId,
    String text,
    String lang, [
    List<PressAttachment> files = const [],
  ]) => _core.pressPaigeLocalTurn(threadId: threadId, text: text, lang: lang, files: files);
  @override
  Future<PressPaigeReply> paigeLocalAnswer(
    String? threadId,
    String text,
    String reply, [
    List<String> fileNames = const [],
  ]) => _core.pressPaigeLocalAnswer(
    threadId: threadId,
    text: text,
    reply: reply,
    fileNames: fileNames,
  );
  @override
  Future<PressLinkMeta> fetchMeta(String url) => _core.pressFetchMeta(url: url);
  @override
  Future<PressDraft> draftContent(String kind, String channel, String title, String notes) =>
      _core.pressDraftContent(kind: kind, channel: channel, title: title, notes: notes);
  @override
  Future<PressDraft> writeRelease(String angle, String facts) =>
      _core.pressWriteRelease(angle: angle, facts: facts);
  @override
  Future<String> suggestTone(String title, String source, String? mentionId) =>
      _core.pressSuggestTone(title: title, source: source, mentionId: mentionId);
  @override
  Future<String> monthSummary(String month, String today, String lang) =>
      _core.pressMonthSummary(month: month, today: today, lang: lang);
  @override
  Future<void> proposePitch(String contactId, String angle, String lang) =>
      _core.pressProposePitch(contactId: contactId, angle: angle, lang: lang);
  @override
  Future<void> proposeMediaList(String story, String? listId, String listName, String lang) =>
      _core.pressProposeMediaList(story: story, listId: listId, listName: listName, lang: lang);
  @override
  Future<void> proposeBrief(String kind, String subject, String? contactId) =>
      _core.pressProposeBrief(kind: kind, subject: subject, contactId: contactId);
  @override
  Future<void> proposePrompts(String lang) => _core.pressProposePrompts(lang: lang);
  @override
  Future<void> forgetPaigeThread(String threadId) =>
      _core.forgetPressPaigeThread(threadId: threadId);
  @override
  Future<void> paigeUndo(String threadId, String messageId) =>
      _core.pressPaigeUndo(threadId: threadId, messageId: messageId);
  @override
  Future<String?> resolveSuggestion(String id, bool accept) =>
      _core.pressResolveSuggestion(id: id, accept: accept);
  @override
  Future<AgentSettings> agentSettings() => _core.agentSettings();
  @override
  Future<AgentSettings> agentSetLevel(String level) => _core.agentSetLevel(level: level);
  @override
  Future<AgentSettings> agentSetPaused(bool paused) => _core.agentSetPaused(paused: paused);
  @override
  Future<AgentSettings> agentSetAct(String kind, bool on) => _core.agentSetAct(kind: kind, on_: on);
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
  Future<void> runSweep(String what) => _core.pressRunSweep(what: what);

  @override
  Future<String?> newsroomUrl(String lang, String? releaseId) =>
      _core.pressNewsroomUrl(lang: lang, releaseId: releaseId);
  @override
  Future<String> newsroomEmail() => _core.pressNewsroomEmail();
  @override
  Future<void> setNewsroomEmail(String email) => _core.pressSetNewsroomEmail(email: email);

  @override
  Future<List<PressCalendarItem>> calendar(String from, String to, String lang) =>
      _core.pressCalendar(from: from, to: to, lang: lang);
  @override
  Future<PressDeskCounts> deskCounts(String today) => _core.pressDeskCounts(today: today);

  @override
  Future<SyncResult> sync() => _core.sync_();
}
