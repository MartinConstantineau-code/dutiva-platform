// The app's state over the core: who is signed in, which organization they
// work in, and its records as the core holds them (ADR-0023). Reads come
// from the device's copy, so the app opens offline; a change is saved by
// the core at once and sent on the next sync. No rule lives here: the core
// decides (reach included, through the membership's `modules_*`), and its
// refusals come back as codes.

import 'dart:async';

import 'package:dutiva_assistant/dutiva_assistant.dart' show AssistantHost;
import 'package:dutiva_l10n/ops.dart';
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

  /// The organization worked in is past the member's access window.
  expired,

  /// The organization worked in is closing: closed to every member until
  /// an owner keeps it, purged on its day.
  closing,

  /// At work in an organization.
  ready,
}

/// Today as `YYYY-MM-DD`, from [now] or the device's clock.
String dayOf([DateTime? now]) {
  final d = now ?? DateTime.now();
  String two(int n) => n.toString().padLeft(2, '0');
  return '${d.year.toString().padLeft(4, '0')}-${two(d.month)}-${two(d.day)}';
}

/// [t] as RFC 3339 with its own offset (`2026-11-23T09:30:00-05:00`): what
/// the core's Home reads as the member's own day.
String rfc3339(DateTime t) {
  String two(int n) => n.abs().toString().padLeft(2, '0');
  final o = t.timeZoneOffset;
  final sign = o.isNegative ? '-' : '+';
  final offset = t.isUtc ? 'Z' : '$sign${two(o.inHours)}:${two(o.inMinutes.remainder(60))}';
  return '${dayOf(t)}T${two(t.hour)}:${two(t.minute)}:${two(t.second)}$offset';
}

/// The day an RFC 3339 time or a bare day names, as `YYYY-MM-DD`.
String? dayPart(String? at) => at == null || at.length < 10 ? null : at.substring(0, 10);

/// One person's view of the organization's records.
class Workspace extends ChangeNotifier implements AssistantHost {
  Workspace(this.core, {this.models = const PlatformDeviceModels()});

  final CorePort core;

  /// The models this device can run for Helm.
  final DeviceModels models;

  Stage stage = Stage.opening;
  String? email;
  OpsMembership? active;
  String? myId;
  List<OpsMembership> memberships = const [];
  List<OpsTeamMember> team = const [];

  List<OpsCompany> companies = const [];
  List<OpsContact> contacts = const [];
  List<OpsOpportunity> opportunities = const [];
  List<OpsActivity> activities = const [];
  List<OpsCommsDraft> commsDrafts = const [];
  List<OpsCommsLog> commsLog = const [];
  List<OpsTask> tasks = const [];
  List<OpsPlan> plans = const [];
  List<OpsWorkflow> workflows = const [];
  List<OpsWorkflowRun> workflowRuns = const [];
  List<OpsApproval> approvals = const [];
  List<OpsDocument> documents = const [];
  List<OpsDocumentLink> documentLinks = const [];
  List<OpsKnowledgeEntry> knowledge = const [];
  List<OpsEntity> entities = const [];
  List<OpsParty> parties = const [];
  List<OpsAccount> accounts = const [];
  List<OpsMovement> movements = const [];
  List<OpsHolding> holdings = const [];
  List<OpsDeal> deals = const [];
  List<OpsCommitment> commitments = const [];
  List<OpsCapitalCall> capitalCalls = const [];
  List<OpsFinanceDecision> financeDecisions = const [];
  List<OpsGovRecord> govRecords = const [];
  List<OpsGovDecision> govDecisions = const [];
  List<OpsOfficer> officers = const [];
  List<OpsShareholder> shareholders = const [];
  List<OpsFiling> filings = const [];
  List<OpsNotification> notifications = const [];

  /// Helm's proposals waiting for a person, as the last sync read them.
  List<OpsHelmProposal> inbox = const [];

  /// How much Helm may do on the device (ADR-0034), and what it prepared.
  @override
  AgentSettings? agent;
  @override
  List<AgentProposal> proposals = const [];

  /// The core's record kinds, with this member's reach on each.
  List<OpsRecordKind> kinds = const [];

  /// Each linkable or approvable table's records by title, as the core
  /// names them.
  Map<String, List<OpsRecordRef>> refs = const {};

  /// Each account's exact balance (text), as the core summed it.
  Map<String, String> balances = const {};

  /// Why an emailed sign-in link was refused, shown by sign-in once.
  Failure? linkFailure;

  /// The last sync's problem, shown quietly; null when it went through.
  Msg? notice;
  bool syncing = false;

  // Reach, as the core gave it on the membership: never worked out here.

  /// The member reads [module].
  bool reads(String module) => active?.modulesRead.contains(module) ?? false;

  /// The member writes [module].
  bool writes(String module) => active?.modulesWritten.contains(module) ?? false;

  OpsRecordKind? _kind(String kind) => kinds.where((k) => k.kind == kind).firstOrNull;

  /// The member reads a record of [kind] (the core's kind codes).
  bool readsKind(String kind) => _kind(kind)?.reach.contains('read') ?? false;

  /// The member adds and edits records of [kind].
  bool writesKind(String kind) => _kind(kind)?.reach.contains('write') ?? false;

  /// The member deletes records of [kind].
  bool deletesKind(String kind) => _kind(kind)?.reach.contains('delete') ?? false;

  /// The tables a document may be linked to that the member reads.
  List<OpsRecordKind> get linkable => [
    for (final k in kinds)
      if (k.linkable && k.reach.contains('read')) k,
  ];

  /// Entities, where finance and governance meet.
  bool get readsEntities => reads('finance') || reads('governance');

  /// Opens from the device's copy, then syncs in the background.
  Future<void> load() async {
    email = await core.signedInEmail();
    if (email == null) {
      stage = Stage.signedOut;
      notifyListeners();
      return;
    }
    await _readLocal();
    _settleStage();
    notifyListeners();
    unawaited(sync());
  }

  void _settleStage() {
    stage = switch (active) {
      null => Stage.needsOrganization,
      final m when m.closing => Stage.closing,
      final m when m.expired => Stage.expired,
      _ => Stage.ready,
    };
  }

  Future<void> _readLocal() async {
    memberships = await core.memberships();
    active = await core.activeMembership();
    myId = await core.myMemberId();
    team = await core.team();
    companies = await core.companies();
    contacts = await core.contacts();
    opportunities = await core.opportunities();
    activities = await core.activities();
    commsDrafts = await core.commsDrafts();
    commsLog = await core.commsLog();
    tasks = await core.tasks();
    plans = await core.plans();
    workflows = await core.workflows();
    workflowRuns = await core.workflowRuns();
    approvals = await core.approvals();
    documents = await core.documents();
    documentLinks = await core.documentLinks();
    knowledge = await core.knowledge();
    entities = await core.entities();
    parties = await core.parties();
    accounts = await core.accounts();
    movements = await core.movements();
    holdings = await core.holdings();
    deals = await core.deals();
    commitments = await core.commitments();
    capitalCalls = await core.capitalCalls();
    financeDecisions = await core.financeDecisions();
    govRecords = await core.govRecords();
    govDecisions = await core.govDecisions();
    officers = await core.officers();
    shareholders = await core.shareholders();
    filings = await core.filings();
    notifications = await core.notifications();
    inbox = await core.helmInbox();
    kinds = await core.recordKinds();
    refs = {
      for (final k in kinds)
        if (k.reach.contains('read') && (k.linkable || k.approvable))
          k.table: await core.recordsOf(k.table),
    };
    balances = {for (final b in await core.accountBalances()) b.accountId: b.balance};
    await _readAgent();
  }

  // ── Helm's suggestions (ADR-0034) ─────────────────────────────────

  /// A look the member didn't ask for (the core does nothing below
  /// `prepare` or while paused), then what waits. A failure here never
  /// stops the records.
  Future<void> _readAgent() async {
    if (active == null) return;
    try {
      await core.agentRun();
      agent = await core.agentSettings();
      proposals = await core.agentProposals();
    } on Object {
      // Kept for the next read.
    }
  }

  @override
  Future<void> setAgentLevel(String level) async {
    await core.agentSetLevel(level);
    await changed();
  }

  @override
  Future<void> setAgentPaused(bool paused) async {
    await core.agentSetPaused(paused);
    await changed();
  }

  /// Nothing Helm prepares may run alone, so the switch is never shown.
  @override
  Future<void> setAgentAct(bool on) async {}

  @override
  Future<AgentRun> agentAsk() async {
    final run = await core.agentAsk();
    await changed();
    return run;
  }

  @override
  Future<AgentProposal> approve(String id) async {
    final p = await core.agentApprove(id);
    await changed();
    return p;
  }

  @override
  Future<void> decline(String id) async {
    await core.agentDecline(id);
    await changed();
  }

  @override
  Future<void> later(String id) async {
    await core.agentLater(id);
    await changed();
  }

  @override
  Future<void> mute(String id) async {
    await core.agentMute(id);
    await changed();
  }

  @override
  Future<void> unmute(String action) async {
    await core.agentUnmute(action);
    await changed();
  }

  @override
  Future<void> setWeekly(int? day) async {
    await core.agentSetWeekly(day);
    await changed();
  }

  @override
  Future<AgentProposal> undo(String id) async {
    final p = await core.agentUndo(id);
    await changed();
    return p;
  }

  @override
  Future<List<AgentProposal>> agentLog() => core.agentLog(200);

  /// Nothing of the organization stays in memory once signed out.
  void _clear() {
    active = null;
    myId = null;
    memberships = const [];
    team = const [];
    companies = const [];
    contacts = const [];
    opportunities = const [];
    activities = const [];
    commsDrafts = const [];
    commsLog = const [];
    tasks = const [];
    plans = const [];
    workflows = const [];
    workflowRuns = const [];
    approvals = const [];
    documents = const [];
    documentLinks = const [];
    knowledge = const [];
    entities = const [];
    parties = const [];
    accounts = const [];
    movements = const [];
    holdings = const [];
    deals = const [];
    commitments = const [];
    capitalCalls = const [];
    financeDecisions = const [];
    govRecords = const [];
    govDecisions = const [];
    officers = const [];
    shareholders = const [];
    filings = const [];
    notifications = const [];
    inbox = const [];
    agent = null;
    proposals = const [];
    kinds = const [];
    refs = const {};
    balances = const {};
  }

  /// True before the organization has any record at all.
  bool get isEmpty =>
      companies.isEmpty &&
      contacts.isEmpty &&
      opportunities.isEmpty &&
      tasks.isEmpty &&
      plans.isEmpty &&
      documents.isEmpty &&
      knowledge.isEmpty &&
      entities.isEmpty;

  /// The team member's words: "You" for the member, else their role.
  bool isMe(String? memberId) => memberId != null && memberId == myId;

  /// A team member by membership id.
  OpsTeamMember? member(String? id) => team.where((m) => m.id == id).firstOrNull;

  /// The (id, title) of every stored record of a table, for approvals and
  /// links: what a person would call it, as the core names it.
  List<(String, String)> recordsOf(String table) => [
    for (final r in refs[table] ?? const <OpsRecordRef>[]) (r.id, r.title),
  ];

  /// What a person would call a stored record, if it is here.
  String? titleOf(String table, String id) =>
      recordsOf(table).where((r) => r.$1 == id).map((r) => r.$2).firstOrNull;

  String? companyName(String? id) => companies.where((c) => c.id == id).firstOrNull?.name;
  String? partyName(String? id) => parties.where((p) => p.id == id).firstOrNull?.name;
  String? entityName(String? id) => entities.where((e) => e.id == id).firstOrNull?.legalName;

  /// Signs in from the emailed link, then reads and syncs as a code does.
  Future<void> acceptLink(String url) async {
    await core.acceptLink(url);
    final signedInEmail = await core.signedInEmail();
    if (signedInEmail == null) throw const Failure(kind: FailureKind.signedOut, code: '');
    await signedIn(signedInEmail);
  }

  /// After the code is accepted: the door, then the records.
  Future<void> signedIn(String signedInEmail) async {
    email = signedInEmail;
    await core.door();
    await _readLocal();
    _settleStage();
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

  /// Reads the door again: an extended window opens the records.
  Future<void> checkDoor() async {
    await core.door();
    await _afterDoor();
  }

  Future<void> switchTo(String organizationId) async {
    await core.setActiveOrganization(organizationId);
    await _afterDoor();
  }

  Future<void> _afterDoor() async {
    await _readLocal();
    _settleStage();
    notifyListeners();
    if (stage == Stage.ready) unawaited(sync());
  }

  /// Closes the organization worked in (its owner, typing its name).
  /// Throws the core's [Failure].
  Future<void> closeOrganization(String confirmName) async {
    await core.closeOrganization(confirmName);
    await _afterDoor();
  }

  /// Keeps a closing organization (an owner). Throws the core's [Failure].
  Future<void> cancelClose() async {
    await core.cancelCloseOrganization();
    await _afterDoor();
  }

  /// Deletes the member's account; the device forgets everything, as
  /// signing out does. Throws the core's [Failure]; a pre-commit refusal
  /// leaves everything here unchanged, while post-commit `delete_incomplete`
  /// has already closed the account and therefore also forgets the device.
  Future<void> deleteAccount() async {
    try {
      await core.deleteAccount();
    } on Failure catch (f) {
      if (f.code == 'delete_incomplete') _forgotAccount();
      rethrow;
    }
    _forgotAccount();
  }

  void _forgotAccount() {
    email = null;
    _clear();
    notice = null;
    stage = Stage.signedOut;
    notifyListeners();
  }

  /// The names of the organizations that keep the account (offline); none
  /// when they cannot be read.
  Future<List<String>> deleteAccountBlockers() async {
    try {
      return [for (final m in await core.deleteAccountBlockers()) m.name];
    } on Failure {
      return const [];
    }
  }

  Future<void> signOut() async {
    await core.signOut();
    email = null;
    _clear();
    notice = null;
    stage = Stage.signedOut;
    notifyListeners();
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

  /// Sends what is queued and reads the records again. Offline keeps the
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
          notice = OpsCommon.syncFailed;
          // A failed attempt settles the triggers that arrived during it;
          // the next connectivity, foreground, periodic or manual trigger tries.
          _again = false;
        }
      } while (_again && stage != Stage.signedOut);
    } finally {
      syncing = false;
      try {
        await _readLocal();
        if (stage != Stage.signedOut && stage != Stage.opening) _settleStage();
      } on Failure {
        // The device's copy stays as it was shown.
      }
      notifyListeners();
    }
  }
}
