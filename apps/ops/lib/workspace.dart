// The app's state over the core: who is signed in, which organization they
// work in, and its records as the core holds them (ADR-0023). Reads come
// from the device's copy, so the app opens offline; a change is saved by
// the core at once and sent on the next sync. No rule lives here: the core
// decides (reach included, through the membership's `modules_*`), and its
// refusals come back as codes.

import 'dart:async';

import 'package:dutiva_l10n/ops.dart';
import 'package:flutter/foundation.dart';

import 'core_port.dart';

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

/// The record kinds and the module each is reached through (an entity and a
/// party through either finance or governance), as the core's `Kind`.
const kindModules = <String, List<String>>{
  'company': ['relationships'],
  'contact': ['relationships'],
  'opportunity': ['relationships'],
  'activity': ['relationships'],
  'comms_draft': ['relationships'],
  'comms_log': ['relationships'],
  'task': ['work'],
  'plan': ['work'],
  'plan_step': ['work'],
  'workflow': ['work'],
  'approval': ['work'],
  'document': ['records'],
  'document_link': ['records'],
  'knowledge': ['records'],
  'entity': ['finance', 'governance'],
  'party': ['finance', 'governance'],
  'account': ['finance'],
  'movement': ['finance'],
  'holding': ['finance'],
  'deal': ['finance'],
  'commitment': ['finance'],
  'capital_call': ['finance'],
  'finance_decision': ['finance'],
  'gov_record': ['governance'],
  'gov_decision': ['governance'],
  'officer': ['governance'],
  'shareholder': ['governance'],
  'filing': ['governance'],
};

/// One person's view of the organization's records.
class Workspace extends ChangeNotifier {
  Workspace(this.core);

  final CorePort core;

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

  /// The last sync's problem, shown quietly; null when it went through.
  Msg? notice;
  bool syncing = false;

  // Reach, as the core gave it on the membership: never worked out here.

  /// The member reads [module].
  bool reads(String module) => active?.modulesRead.contains(module) ?? false;

  /// The member writes [module].
  bool writes(String module) => active?.modulesWritten.contains(module) ?? false;

  /// The member reads a record of [kind].
  bool readsKind(String kind) => (kindModules[kind] ?? const []).any(reads);

  /// The member adds and edits records of [kind].
  bool writesKind(String kind) => (kindModules[kind] ?? const []).any(writes);

  /// The member deletes records of [kind].
  bool deletesKind(String kind) =>
      (kindModules[kind] ?? const []).any((m) => active?.modulesDeleted.contains(m) ?? false);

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
  }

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
  /// links: what a person would call it.
  List<(String, String)> recordsOf(String table) => switch (table) {
    'crm_companies' => [for (final x in companies) (x.id, x.name)],
    'crm_contacts' => [for (final x in contacts) (x.id, x.name)],
    'crm_opportunities' => [for (final x in opportunities) (x.id, x.title)],
    'comms_drafts' => [for (final x in commsDrafts) (x.id, x.subject)],
    'comms_log' => [for (final x in commsLog) (x.id, x.counterparty)],
    'tasks' => [for (final x in tasks) (x.id, x.title)],
    'plans' => [for (final x in plans) (x.id, x.title)],
    'workflows' => [for (final x in workflows) (x.id, x.title)],
    'documents' => [for (final x in documents) (x.id, x.title)],
    'knowledge_entries' => [for (final x in knowledge) (x.id, x.title)],
    'finance_entities' => [for (final x in entities) (x.id, x.legalName)],
    'finance_parties' => [for (final x in parties) (x.id, x.name)],
    'finance_accounts' => [for (final x in accounts) (x.id, x.name)],
    'finance_movements' => [for (final x in movements) (x.id, x.memo.isEmpty ? x.amount : x.memo)],
    'finance_deals' => [for (final x in deals) (x.id, x.title)],
    'finance_commitments' => [
      for (final x in commitments) (x.id, partyName(x.partyId) ?? x.committed),
    ],
    'finance_capital_calls' => [
      for (final x in capitalCalls) (x.id, x.reference.isEmpty ? x.dueDate : x.reference),
    ],
    'finance_holdings' => [for (final x in holdings) (x.id, partyName(x.partyId) ?? x.kind)],
    'finance_decisions' => [for (final x in financeDecisions) (x.id, x.title)],
    'gov_records' => [for (final x in govRecords) (x.id, x.title)],
    'gov_decisions' => [for (final x in govDecisions) (x.id, x.title)],
    'gov_officers' => [for (final x in officers) (x.id, partyName(x.partyId) ?? x.title)],
    'gov_shareholders' => [for (final x in shareholders) (x.id, partyName(x.partyId) ?? '')],
    'gov_filings' => [for (final x in filings) (x.id, x.kind)],
    _ => const [],
  };

  /// What a person would call a stored record, if it is here.
  String? titleOf(String table, String id) =>
      recordsOf(table).where((r) => r.$1 == id).map((r) => r.$2).firstOrNull;

  String? companyName(String? id) => companies.where((c) => c.id == id).firstOrNull?.name;
  String? partyName(String? id) => parties.where((p) => p.id == id).firstOrNull?.name;
  String? entityName(String? id) => entities.where((e) => e.id == id).firstOrNull?.legalName;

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

  /// Sends what is queued and reads the records again. Offline keeps the
  /// device's copy as it is, with a quiet word.
  Future<void> sync() async {
    if (syncing || stage == Stage.signedOut) return;
    syncing = true;
    notifyListeners();
    try {
      await core.sync();
      notice = null;
    } on Failure {
      notice = OpsCommon.syncFailed;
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
