// The widget tests' in-memory core double. It is test-only: production
// builds require the product's live backend and never open it. It keeps the
// organization's records in memory under the core's own codes, so every
// screen can be tried; nothing is saved past the tab or sent anywhere.
// It starts empty (no app ships a demo, ADR-0019 decision 5), and what
// only the server or the core's own turn building can answer (Helm,
// invitations, workflows that fire, the export, leaving for good) says it
// is not in this build rather than invent an answer. A build with a
// server never reaches this file: main.dart's const check leaves it out.
// The widget tests' fake extends it. Amounts are summed as exact cents,
// never as doubles. The rules themselves are tested in Rust (`ops.rs`).

import 'package:dutiva_assistant/stand_in.dart';

import 'package:dutiva_ops/core_port.dart';

const _rank = {'owner': 100, 'admin': 80, 'manager': 50, 'professional': 40, 'member': 30};
const _modules = ['relationships', 'work', 'records', 'finance', 'governance'];

/// Exact cents of a decimal string (`-120.5` is -12050); null when it isn't one.
BigInt? cents(String s) {
  final t = s.trim().replaceAll(',', '.');
  final m = RegExp(r'^(-?)(\d+)(?:\.(\d{1,2}))?$').firstMatch(t);
  if (m == null) return null;
  final v =
      BigInt.parse(m.group(2)!) * BigInt.from(100) +
      BigInt.parse((m.group(3) ?? '').padRight(2, '0'));
  return m.group(1) == '-' ? -v : v;
}

/// Cents back to the core's wire text (`1234.50`).
String wire(BigInt c) {
  final neg = c.isNegative;
  final a = c.abs();
  final whole = a ~/ BigInt.from(100);
  final frac = (a % BigInt.from(100)).toString().padLeft(2, '0');
  return '${neg ? '-' : ''}$whole.$frac';
}

/// The local tester the stand-in is signed in as: no real address.
const localTester = 'tester@local.test';

/// The stand-in's word for a call only the server can answer.
const testingBuildCode = 'testing_build';

/// Thrown for a call only the server (or the core's own turn building)
/// can answer: said plainly, never a made-up result.
const notInThisBuild = Failure(kind: FailureKind.server, code: testingBuildCode);

/// The records kept in memory, under the core's codes.
class LocalCore implements CorePort {
  LocalCore({
    this.signedIn,
    this.organization,
    this.role = 'owner',
    this.granted = const [],
    this.expired = false,
    this.expiresAt,
    this.offline = false,
    this.myEmail = localTester,
    this.joinedAt,
  });

  /// The testing build's stand-in: signed in as [localTester], in no
  /// organization yet, with nothing in it.
  factory LocalCore.standIn() => LocalCore(signedIn: localTester)..stayIn = true;

  /// Signing out opens a fresh, empty stand-in instead of the sign-in
  /// screen (there is no server to send a code).
  bool stayIn = false;

  /// The member's own address and the day they joined, on the team.
  final String myEmail;
  final String? joinedAt;

  String? signedIn;
  String? organization;
  String role;
  List<String> granted;
  bool expired;
  String? expiresAt;
  bool offline;

  /// A second organization the member belongs to, if any.
  String? other;

  /// The organization's profile, as `updateOrganization` left it.
  String legalName = '';
  String country = 'CA';
  String defaultLocale = 'en';

  /// The organization is closing, purged on [purgeAfter].
  bool closing = false;
  String? purgeAfter;

  /// The kinds of record, as the core's `Kind`: the code, the table, the
  /// modules that reach it (the stand-in's copy).
  static const _kinds = [
    ('company', 'crm_companies', ['relationships']),
    ('contact', 'crm_contacts', ['relationships']),
    ('opportunity', 'crm_opportunities', ['relationships']),
    ('activity', 'crm_activities', ['relationships']),
    ('comms_draft', 'comms_drafts', ['relationships']),
    ('comms_log', 'comms_log', ['relationships']),
    ('entity', 'finance_entities', ['finance', 'governance']),
    ('party', 'finance_parties', ['finance', 'governance']),
    ('account', 'finance_accounts', ['finance']),
    ('movement', 'finance_movements', ['finance']),
    ('holding', 'finance_holdings', ['finance']),
    ('deal', 'finance_deals', ['finance']),
    ('commitment', 'finance_commitments', ['finance']),
    ('capital_call', 'finance_capital_calls', ['finance']),
    ('finance_decision', 'finance_decisions', ['finance']),
    ('document', 'documents', ['records']),
    ('document_version', 'document_versions', ['records']),
    ('document_link', 'document_links', ['records']),
    ('knowledge', 'knowledge_entries', ['records']),
    ('gov_record', 'gov_records', ['governance']),
    ('gov_decision', 'gov_decisions', ['governance']),
    ('officer', 'gov_officers', ['governance']),
    ('shareholder', 'gov_shareholders', ['governance']),
    ('filing', 'gov_filings', ['governance']),
    ('task', 'tasks', ['work']),
    ('plan', 'plans', ['work']),
    ('plan_step', 'plan_steps', ['work']),
    ('workflow', 'workflows', ['work']),
    ('workflow_run', 'workflow_runs', ['work']),
    ('approval', 'approvals', ['work']),
  ];
  static const _linkable = {
    'crm_companies', 'crm_contacts', 'crm_opportunities', 'comms_log', 'tasks', 'plans', //
    'workflows', 'approvals', 'knowledge_entries', 'finance_entities', 'finance_parties',
    'finance_accounts', 'finance_deals', 'finance_commitments', 'finance_capital_calls',
    'finance_holdings', 'finance_decisions', 'gov_records', 'gov_decisions', 'gov_officers',
    'gov_shareholders', 'gov_filings',
  };
  static const _approvable = {
    'crm_opportunities', 'comms_drafts', 'tasks', 'plans', 'workflows', 'documents', //
    'knowledge_entries', 'finance_movements', 'finance_deals', 'finance_commitments',
    'finance_capital_calls', 'finance_decisions', 'gov_records', 'gov_decisions', 'gov_filings',
  };

  static const me = 'm-me';
  static const offlineFailure = Failure(kind: FailureKind.offline, code: '');
  static Failure no(String code) => Failure(kind: FailureKind.invalidOps, code: code);

  late final teamList = <OpsTeamMember>[_meMember()];

  OpsTeamMember _meMember() => OpsTeamMember(
    id: me,
    userId: 'u-me',
    email: myEmail,
    displayName: '',
    role: 'owner',
    grantedModules: const [],
    joinedAt: joinedAt ?? nowIso,
  );
  final invitationList = <OpsInvitation>[];
  final companyList = <OpsCompany>[];
  final contactList = <OpsContact>[];
  final opportunityList = <OpsOpportunity>[];
  final activityList = <OpsActivity>[];
  final logList = <OpsCommsLog>[];
  final draftList = <OpsCommsDraft>[];
  final taskList = <OpsTask>[];
  final planList = <OpsPlan>[];
  final stepList = <OpsPlanStep>[];
  final workflowList = <OpsWorkflow>[];
  final runList = <OpsWorkflowRun>[];
  final approvalList = <OpsApproval>[];
  final documentList = <OpsDocument>[];
  final versionList = <OpsDocumentVersion>[];
  final linkList = <OpsDocumentLink>[];
  final knowledgeList = <OpsKnowledgeEntry>[];
  final entityList = <OpsEntity>[];
  final partyList = <OpsParty>[];
  final accountList = <OpsAccount>[];
  final movementList = <OpsMovement>[];
  final holdingList = <OpsHolding>[];
  final dealList = <OpsDeal>[];
  final commitmentList = <OpsCommitment>[];
  final callList = <OpsCapitalCall>[];
  final journalList = <OpsFinanceDecision>[];
  final govRecordList = <OpsGovRecord>[];
  final govDecisionList = <OpsGovDecision>[];
  final officerList = <OpsOfficer>[];
  final shareholderList = <OpsShareholder>[];
  final filingList = <OpsFiling>[];
  final notificationList = <OpsNotification>[];
  final auditList = <OpsAuditEvent>[];
  final deleted = <String>[];
  final mailto = <String>[];
  int syncs = 0;
  int _next = 0;

  /// A fresh id.
  String newId() => 'id-${++_next}';

  /// Now, as the core writes a time.
  String get nowIso => DateTime.now().toUtc().toIso8601String();

  /// Refuses as the core does when the device is offline.
  void online() {
    if (offline) throw offlineFailure;
  }

  // Reach, as the server's helpers decide it (the stand-in's copy).
  int get _r => _rank[role] ?? 0;
  List<String> get readModules => expired || closing
      ? const []
      : role == 'consultant'
      ? granted
      : _modules;
  List<String> get writtenModules => expired || closing || role == 'viewer'
      ? const []
      : role == 'consultant'
      ? granted
      : [
          for (final m in _modules)
            if ((m == 'finance' || m == 'governance') ? _r >= 40 : _r >= 30) m,
        ];
  List<String> get _deletedIn => expired || closing || role == 'consultant' || role == 'viewer'
      ? const []
      : [
          for (final m in _modules)
            if ((m == 'finance' || m == 'governance') ? _r >= 80 : _r >= 50) m,
        ];
  bool get manages => !expired && !closing && (role == 'owner' || role == 'admin');

  void writes(String module) {
    if (!writtenModules.contains(module)) throw no('not_allowed');
  }

  void _writesEither(String a, String b) {
    if (!writtenModules.contains(a) && !writtenModules.contains(b)) throw no('not_allowed');
  }

  /// The membership worked in, as the core gives it.
  OpsMembership? get membershipNow => organization == null
      ? null
      : OpsMembership(
          organizationId: 'org-1',
          memberId: me,
          name: organization!,
          legalName: expired ? '' : legalName,
          country: expired ? '' : country,
          defaultLocale: expired ? '' : defaultLocale,
          role: role,
          grantedModules: granted,
          accessExpiresAt: expiresAt,
          expired: expired,
          closing: closing,
          purgeAfter: purgeAfter,
          manages: manages,
          modulesRead: readModules,
          modulesWritten: writtenModules,
          modulesDeleted: _deletedIn,
        );

  List<OpsMembership> get _all => [
    ?membershipNow,
    if (other case final o?)
      OpsMembership(
        organizationId: 'org-2',
        memberId: 'm-me-2',
        name: o,
        legalName: '',
        country: 'CA',
        defaultLocale: 'en',
        role: 'member',
        grantedModules: const [],
        expired: false,
        closing: false,
        manages: false,
        modulesRead: _modules,
        modulesWritten: const ['relationships', 'work', 'records'],
        modulesDeleted: const [],
      ),
  ];

  /// The door as it stands.
  OpsDoor get doorNow => OpsDoor(needsOrganization: organization == null, memberships: _all);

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
    for (final l in <List<Object>>[
      companyList, contactList, opportunityList, activityList, logList, draftList, taskList, //
      planList, stepList, workflowList, approvalList, documentList, linkList, knowledgeList,
      entityList, partyList, accountList, movementList, holdingList, dealList, commitmentList,
      callList, journalList, govRecordList, govDecisionList, officerList, shareholderList,
      filingList, notificationList,
    ]) {
      l.clear();
    }
    if (stayIn) {
      // A fresh stand-in: nothing of the last tester's session stays.
      for (final l in <List<Object>>[
        versionList, runList, invitationList, auditList, deleted, mailto, //
      ]) {
        l.clear();
      }
      teamList
        ..clear()
        ..add(_meMember());
      other = null;
      legalName = '';
      country = 'CA';
      defaultLocale = 'en';
      closing = false;
      purgeAfter = null;
      role = 'owner';
      granted = const [];
      expired = false;
      expiresAt = null;
    }
  }

  @override
  Future<OpsDoor> door() async {
    if (offline) throw offlineFailure;
    return doorNow;
  }

  @override
  Future<OpsDoor> createOrganization(String name) async {
    if (name.trim().isEmpty) throw no('blank_name');
    organization = name.trim();
    role = 'owner';
    return doorNow;
  }

  @override
  Future<OpsDoor> leaveOrganization() async {
    if (role == 'owner' && teamList.where((m) => m.role == 'owner').length < 2 && !expired) {
      throw no('last_owner');
    }
    organization = other;
    other = null;
    expired = false;
    return doorNow;
  }

  @override
  Future<List<OpsMembership>> memberships() async => _all;
  @override
  Future<OpsMembership?> activeMembership() async => membershipNow;
  @override
  Future<void> setActiveOrganization(String organizationId) async {
    if (organizationId == 'org-2' && other != null) {
      final was = organization;
      organization = other;
      other = was;
      role = 'member';
      expired = false;
      expiresAt = null;
      granted = const [];
    }
  }

  @override
  Future<String?> myMemberId() async => organization == null ? null : me;

  @override
  Future<void> updateOrganization({
    String? name,
    String? legalName,
    String? country,
    String? defaultLocale,
  }) async {
    if (offline) throw offlineFailure;
    if (!manages) throw no('not_allowed');
    if (name != null && name.trim().isEmpty) throw no('blank_name');
    if (country != null && !RegExp(r'^[A-Za-z]{2}$').hasMatch(country.trim())) {
      throw no('bad_country');
    }
    if (name != null) organization = name.trim();
    if (legalName != null) this.legalName = legalName.trim();
    if (country != null) this.country = country.trim().toUpperCase();
    if (defaultLocale != null) this.defaultLocale = defaultLocale;
  }

  @override
  Future<void> setDisplayName(String name) async {
    if (offline) throw offlineFailure;
    if (name.trim().length > 120) throw no('too_long');
    final at = teamList.indexWhere((m) => m.id == me);
    final m = teamList[at];
    teamList[at] = OpsTeamMember(
      id: m.id,
      userId: m.userId,
      email: m.email,
      displayName: name.trim(),
      role: m.role,
      grantedModules: m.grantedModules,
      accessExpiresAt: m.accessExpiresAt,
      joinedAt: m.joinedAt,
    );
  }

  // The team.
  @override
  Future<List<OpsTeamMember>> team() async => organization == null ? const [] : List.of(teamList);
  @override
  Future<void> setRole(String userId, String role, List<String> modules, String? expires) async {
    if (!manages) throw no('not_allowed');
    if (!_rank.containsKey(role) && role != 'consultant' && role != 'viewer') throw no('bad_role');
    if ((role == 'consultant') != modules.isNotEmpty) throw no('bad_modules');
    final at = teamList.indexWhere((m) => m.userId == userId);
    if (at < 0) throw no('not_found');
    final m = teamList[at];
    if (m.role == 'owner' &&
        role != 'owner' &&
        teamList.where((x) => x.role == 'owner').length < 2) {
      throw no('last_owner');
    }
    teamList[at] = OpsTeamMember(
      id: m.id,
      userId: m.userId,
      email: m.email,
      displayName: m.displayName,
      role: role,
      grantedModules: modules,
      accessExpiresAt: expires,
      joinedAt: m.joinedAt,
    );
  }

  @override
  Future<void> removeMember(String userId) async {
    if (!manages) throw no('not_allowed');
    final m = teamList.where((x) => x.userId == userId).firstOrNull;
    if (m == null) throw no('not_found');
    if (m.role == 'owner' && teamList.where((x) => x.role == 'owner').length < 2) {
      throw no('last_owner');
    }
    teamList.remove(m);
  }

  /// Invitations are the server's to record (online): not here.
  @override
  Future<String> invite(String email, String role, List<String> modules, String? expires) async =>
      throw notInThisBuild;

  @override
  Future<String> invitationMailto(String email, String role, String lang) async =>
      throw notInThisBuild;

  @override
  Future<List<OpsRecordKind>> recordKinds() async => [
    for (final (kind, table, modules) in _kinds)
      OpsRecordKind(
        kind: kind,
        table: table,
        modules: modules,
        linkable: _linkable.contains(table),
        approvable: _approvable.contains(table),
        reach: [
          if (modules.any(readModules.contains)) 'read',
          if (kind != 'workflow_run' && modules.any(writtenModules.contains)) 'write',
          if (kind != 'workflow_run' &&
              kind != 'document_version' &&
              modules.any(_deletedIn.contains))
            'delete',
        ],
      ),
  ];

  String? partyNameOf(String? id) => partyList.where((p) => p.id == id).firstOrNull?.name;

  @override
  Future<List<OpsRecordRef>> recordsOf(String table) async {
    final kind = _kinds.where((k) => k.$2 == table).firstOrNull;
    if (kind == null) throw no('bad_entity');
    if (!kind.$3.any(readModules.contains)) return const [];
    final List<(String, String)> rows = switch (table) {
      'crm_companies' => [for (final x in companyList) (x.id, x.name)],
      'crm_contacts' => [
        for (final x in contactList)
          if (x.mergedIntoId == null) (x.id, x.name),
      ],
      'crm_opportunities' => [for (final x in opportunityList) (x.id, x.title)],
      'comms_drafts' => [for (final x in draftList) (x.id, x.subject)],
      'comms_log' => [for (final x in logList) (x.id, x.counterparty)],
      'tasks' => [
        for (final x in taskList)
          if (!x.activationPreview) (x.id, x.title),
      ],
      'plans' => [for (final x in planList) (x.id, x.title)],
      'workflows' => [for (final x in workflowList) (x.id, x.title)],
      'documents' => [for (final x in documentList) (x.id, x.title)],
      'knowledge_entries' => [for (final x in knowledgeList) (x.id, x.title)],
      'finance_entities' => [for (final x in entityList) (x.id, x.legalName)],
      'finance_parties' => [for (final x in partyList) (x.id, x.name)],
      'finance_accounts' => [for (final x in accountList) (x.id, x.name)],
      'finance_movements' => [
        for (final x in movementList) (x.id, x.memo.isEmpty ? '${x.amount} ${x.currency}' : x.memo),
      ],
      'finance_deals' => [for (final x in dealList) (x.id, x.title)],
      'finance_commitments' => [
        for (final x in commitmentList)
          (x.id, partyNameOf(x.partyId) ?? '${x.committed} ${x.currency}'),
      ],
      'finance_capital_calls' => [
        for (final x in callList) (x.id, x.reference.isEmpty ? x.dueDate : x.reference),
      ],
      'finance_holdings' => [for (final x in holdingList) (x.id, partyNameOf(x.partyId) ?? x.kind)],
      'finance_decisions' => [for (final x in journalList) (x.id, x.title)],
      'gov_records' => [for (final x in govRecordList) (x.id, x.title)],
      'gov_decisions' => [for (final x in govDecisionList) (x.id, x.title)],
      'gov_officers' => [for (final x in officerList) (x.id, partyNameOf(x.partyId) ?? x.title)],
      'gov_shareholders' => [
        for (final x in shareholderList) (x.id, partyNameOf(x.partyId) ?? x.shareClass),
      ],
      'gov_filings' => [for (final x in filingList) (x.id, x.kind)],
      _ => const [],
    };
    return [for (final (id, title) in rows) OpsRecordRef(id: id, title: title)]
      ..sort((a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()));
  }

  /// The export is the core's, whole: a partial one here would mislead.
  @override
  Future<String> export(String lang) async => throw notInThisBuild;

  @override
  Future<List<OpsExportFile>> exportCsv() async => throw notInThisBuild;

  @override
  Future<List<OpsInvitation>> invitations() async {
    if (offline) throw offlineFailure;
    return List.of(invitationList);
  }

  @override
  Future<void> withdrawInvitation(String id) async => invitationList.removeWhere((i) => i.id == id);

  /// Replaces the record with [id] in [list], or adds it first.
  String keep<T>(List<T> list, String id, T Function(String id) make, String Function(T) idOf) {
    final key = id.isEmpty ? newId() : id;
    final at = list.indexWhere((x) => idOf(x) == key);
    if (at < 0) {
      list.insert(0, make(key));
    } else {
      list[at] = make(key);
    }
    return key;
  }

  List<T> _reach<T>(String module, List<T> list) =>
      readModules.contains(module) ? List.of(list) : [];
  List<T> _reachEither<T>(List<T> list) =>
      readModules.contains('finance') || readModules.contains('governance') ? List.of(list) : [];

  // Relationships.
  @override
  Future<List<OpsCompany>> companies() async => _reach('relationships', companyList);
  @override
  Future<String> saveCompany(OpsCompany c) async {
    writes('relationships');
    if (c.name.trim().isEmpty) throw no('blank_name');
    return keep(
      companyList,
      c.id,
      (id) => OpsCompany(
        id: id,
        name: c.name.trim(),
        domain: c.domain,
        kind: c.kind,
        notesEn: c.notesEn,
        notesFr: c.notesFr,
        createdAt: c.createdAt ?? nowIso,
        pendingSync: true,
      ),
      (x) => x.id,
    );
  }

  @override
  Future<List<OpsContact>> contacts() async => [
    for (final c in _reach('relationships', contactList))
      if (c.mergedIntoId == null) c,
  ];
  @override
  Future<String> saveContact(OpsContact c) async {
    writes('relationships');
    if (c.name.trim().isEmpty) throw no('blank_name');
    final key = c.email.trim().toLowerCase();
    if (key.isNotEmpty &&
        contactList.any((x) => x.id != c.id && x.mergedIntoId == null && x.dedupeKey == key)) {
      throw no('duplicate');
    }
    return keep(
      contactList,
      c.id,
      (id) => OpsContact(
        id: id,
        companyId: c.companyId,
        name: c.name.trim(),
        email: c.email.trim(),
        phone: c.phone,
        title: c.title,
        dedupeKey: key.isEmpty ? c.name.trim().toLowerCase() : key,
        mergedIntoId: c.mergedIntoId,
        createdAt: c.createdAt ?? nowIso,
        pendingSync: true,
      ),
      (x) => x.id,
    );
  }

  @override
  Future<void> mergeContact(String from, String into) async {
    writes('relationships');
    if (from == into) throw no('bad_merge');
    final at = contactList.indexWhere((x) => x.id == from);
    if (at < 0 || !contactList.any((x) => x.id == into)) throw no('not_found');
    final c = contactList[at];
    contactList[at] = OpsContact(
      id: c.id,
      companyId: c.companyId,
      name: c.name,
      email: c.email,
      phone: c.phone,
      title: c.title,
      dedupeKey: c.dedupeKey,
      mergedIntoId: into,
      createdAt: c.createdAt,
      pendingSync: true,
    );
    for (var i = 0; i < activityList.length; i++) {
      final a = activityList[i];
      if (a.contactId == from) activityList[i] = _activity(a, a.id, contactId: into);
    }
  }

  @override
  Future<List<OpsOpportunity>> opportunities() async => _reach('relationships', opportunityList);
  @override
  Future<String> saveOpportunity(OpsOpportunity o) async {
    writes('relationships');
    if (o.companyId.isEmpty) throw no('no_company');
    if (o.title.trim().isEmpty) throw no('blank_title');
    final before = opportunityList.where((x) => x.id == o.id).firstOrNull;
    if (before != null && {'won', 'lost'}.contains(before.stage) && o.stage != before.stage) {
      throw no('terminal_stage');
    }
    if (o.lostReason != null && o.stage != 'lost') throw no('bad_reason');
    if (o.value != null && cents(o.value!) == null) throw no('bad_amount');
    final closing = {'won', 'lost'}.contains(o.stage);
    return keep(
      opportunityList,
      o.id,
      (id) => OpsOpportunity(
        id: id,
        companyId: o.companyId,
        title: o.title.trim(),
        stage: o.stage,
        value: o.value == null ? null : wire(cents(o.value!)!),
        currency: o.currency.trim().isEmpty ? 'CAD' : o.currency.trim().toUpperCase(),
        expectedClose: o.expectedClose,
        ownerMemberId: o.ownerMemberId,
        closedAt: closing ? (before?.closedAt ?? nowIso) : null,
        lostReason: o.lostReason,
        createdAt: o.createdAt ?? nowIso,
        pendingSync: true,
      ),
      (x) => x.id,
    );
  }

  OpsActivity _activity(OpsActivity a, String id, {String? contactId}) => OpsActivity(
    id: id,
    contactId: contactId ?? a.contactId,
    companyId: a.companyId,
    opportunityId: a.opportunityId,
    kind: a.kind,
    bodyEn: a.bodyEn,
    bodyFr: a.bodyFr,
    occurredAt: a.occurredAt ?? nowIso,
    authorMemberId: a.authorMemberId ?? me,
    createdAt: a.createdAt ?? nowIso,
    pendingSync: true,
  );

  @override
  Future<List<OpsActivity>> activities() async => _reach('relationships', activityList);
  @override
  Future<String> saveActivity(OpsActivity a) async {
    writes('relationships');
    return keep(activityList, a.id, (id) => _activity(a, id), (x) => x.id);
  }

  @override
  Future<List<OpsCommsLog>> commsLog() async => _reach('relationships', logList);
  @override
  Future<String> saveCommsLog(OpsCommsLog l) async {
    writes('relationships');
    return keep(
      logList,
      l.id,
      (id) => OpsCommsLog(
        id: id,
        channel: l.channel,
        direction: l.direction,
        counterparty: l.counterparty,
        occurredAt: l.occurredAt ?? nowIso,
        summaryEn: l.summaryEn,
        summaryFr: l.summaryFr,
        loggedByMemberId: l.loggedByMemberId ?? me,
        createdAt: l.createdAt ?? nowIso,
        pendingSync: true,
      ),
      (x) => x.id,
    );
  }

  OpsCommsDraft draftOf(OpsCommsDraft d, String id, {String? status, String? recordedAt}) =>
      OpsCommsDraft(
        id: id,
        channel: d.channel,
        subject: d.subject,
        bodyEn: d.bodyEn,
        bodyFr: d.bodyFr,
        toAddress: d.toAddress.trim().toLowerCase(),
        status: status ?? d.status,
        recordedAt: recordedAt ?? d.recordedAt,
        authorMemberId: d.authorMemberId ?? me,
        origin: d.origin,
        createdAt: d.createdAt ?? nowIso,
        pendingSync: true,
      );

  @override
  Future<List<OpsCommsDraft>> commsDrafts() async => _reach('relationships', draftList);
  @override
  Future<String> saveCommsDraft(OpsCommsDraft d) async {
    writes('relationships');
    if (d.subject.trim().isEmpty) throw no('blank_title');
    final before = draftList.where((x) => x.id == d.id).firstOrNull;
    if (before != null && {'sent_recorded', 'dismissed'}.contains(before.status)) {
      throw no('terminal_stage');
    }
    if (d.status == 'sent_recorded') throw no('bad_status');
    final to = d.toAddress.trim();
    if (to.isNotEmpty && !RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(to)) {
      throw no('bad_email');
    }
    return keep(draftList, d.id, (id) => draftOf(d, id), (x) => x.id);
  }

  @override
  Future<String> commsMailto(String id, String lang) async {
    final d = draftList.firstWhere((x) => x.id == id);
    final body = lang == 'fr' && d.bodyFr.isNotEmpty ? d.bodyFr : d.bodyEn;
    final link =
        'mailto:${d.toAddress}?subject=${Uri.encodeComponent(d.subject)}'
        '&body=${Uri.encodeComponent(body)}';
    mailto.add(link);
    return link;
  }

  @override
  Future<void> recordCommsSent(String id) async {
    writes('relationships');
    final at = draftList.indexWhere((x) => x.id == id);
    if (at < 0) throw no('not_found');
    final d = draftList[at];
    if ({'sent_recorded', 'dismissed'}.contains(d.status)) throw no('terminal_stage');
    draftList[at] = draftOf(d, id, status: 'sent_recorded', recordedAt: nowIso);
  }

  // Work.
  OpsTask _task(OpsTask t, String id, {String? status}) {
    final s = status ?? t.status;
    final due = t.dueAt == null ? null : _instant(t.dueAt!);
    return OpsTask(
      id: id,
      title: t.title.trim(),
      assigneeMemberId: t.assigneeMemberId,
      dueAt: due?.toIso8601String(),
      status: s,
      priority: t.priority,
      sourceType: t.sourceType,
      sourceId: t.sourceId,
      recurrenceEvery: t.recurrenceEvery,
      recurrenceUnit: t.recurrenceUnit,
      recurrenceUntil: t.recurrenceUntil,
      overdue: false,
      createdAt: t.createdAt ?? nowIso,
      activationPreview: t.activationPreview,
      pendingSync: true,
    );
  }

  /// A moment, or a bare day as its noon in UTC.
  static DateTime _instant(String v) =>
      v.length == 10 ? DateTime.parse('${v}T12:00:00Z') : DateTime.parse(v).toUtc();

  static bool _open(OpsTask t) => !{'done', 'cancelled'}.contains(t.status);

  List<OpsTask> _tasksAt(DateTime now) {
    final out = [
      for (final t in taskList)
        OpsTask(
          id: t.id,
          title: t.title,
          assigneeMemberId: t.assigneeMemberId,
          dueAt: t.dueAt,
          status: t.status,
          priority: t.priority,
          sourceType: t.sourceType,
          sourceId: t.sourceId,
          recurrenceEvery: t.recurrenceEvery,
          recurrenceUnit: t.recurrenceUnit,
          recurrenceUntil: t.recurrenceUntil,
          overdue: _open(t) && t.dueAt != null && _instant(t.dueAt!).isBefore(now),
          createdAt: t.createdAt,
          activationPreview: t.activationPreview,
          pendingSync: t.pendingSync,
          syncError: t.syncError,
        ),
    ];
    out.sort((a, b) {
      if (_open(a) != _open(b)) return _open(a) ? -1 : 1;
      return (a.dueAt ?? '9').compareTo(b.dueAt ?? '9');
    });
    return out;
  }

  @override
  Future<List<OpsTask>> tasks() async =>
      readModules.contains('work') ? _tasksAt(DateTime.now()) : [];
  @override
  Future<String> saveTask(OpsTask t) async {
    writes('work');
    if (t.title.trim().isEmpty) throw no('blank_title');
    final before = taskList.where((x) => x.id == t.id).firstOrNull;
    if (before?.activationPreview == true) throw no('immutable');
    if (before != null && !_open(before)) throw no('bad_status');
    if (before == null && !_open(t)) throw no('bad_status');
    if (t.recurrenceEvery != null && t.recurrenceEvery! < 1) throw no('bad_recurrence');
    return keep(taskList, t.id, (id) => _task(t, id), (x) => x.id);
  }

  @override
  Future<void> setTaskStatus(String id, String status) async {
    writes('work');
    final at = taskList.indexWhere((x) => x.id == id);
    if (at < 0) throw no('not_found');
    if (taskList[at].activationPreview) throw no('immutable');
    if (!_open(taskList[at])) throw no('bad_status');
    taskList[at] = _task(taskList[at], id, status: status);
  }

  OpsPlan _plan(OpsPlan p, String id, {String? status, String? activatedAt}) => OpsPlan(
    id: id,
    title: p.title.trim(),
    status: status ?? p.status,
    origin: p.origin,
    activatedAt: activatedAt ?? p.activatedAt,
    createdAt: p.createdAt ?? nowIso,
    pendingSync: true,
  );

  @override
  Future<List<OpsPlan>> plans() async => _reach('work', planList);
  @override
  Future<String> savePlan(OpsPlan p) async {
    writes('work');
    if (p.title.trim().isEmpty) throw no('blank_title');
    final before = planList.where((x) => x.id == p.id).firstOrNull;
    if (before?.status == 'archived') throw no('bad_status');
    if (p.status == 'active' && before?.status != 'active') throw no('bad_status');
    return keep(planList, p.id, (id) => _plan(p, id), (x) => x.id);
  }

  @override
  Future<List<String>> activatePlan(String id, String start) async {
    writes('work');
    final at = planList.indexWhere((x) => x.id == id);
    if (at < 0) throw no('no_plan');
    final p = planList[at];
    if (!{'draft', 'proposed'}.contains(p.status)) throw no('bad_status');
    final steps = stepList.where((s) => s.planId == id).toList()
      ..sort((a, b) => a.position.compareTo(b.position));
    if (steps.isEmpty) throw no('no_steps');
    final day = DateTime.parse('${start}T12:00:00Z');
    final ids = <String>[];
    for (final s in steps) {
      final due = day.add(Duration(days: s.offsetDays));
      ids.add(
        await saveTask(
          OpsTask(
            id: '',
            title: s.title,
            assigneeMemberId: s.defaultAssigneeMemberId,
            dueAt: due.toIso8601String(),
            status: 'open',
            priority: 'normal',
            sourceType: 'plan_step',
            sourceId: s.id,
            recurrenceUnit: 'week',
            overdue: false,
            activationPreview: true,
            pendingSync: false,
          ),
        ),
      );
    }
    planList[at] = _plan(p, id, status: 'active', activatedAt: nowIso);
    return ids;
  }

  OpsPlanStep _step(OpsPlanStep s, String id, int position) => OpsPlanStep(
    id: id,
    planId: s.planId,
    position: position,
    title: s.title,
    offsetDays: s.offsetDays,
    defaultAssigneeMemberId: s.defaultAssigneeMemberId,
    createdAt: s.createdAt ?? nowIso,
    pendingSync: true,
  );

  @override
  Future<List<OpsPlanStep>> planSteps(String planId) async => [
    for (final s in _reach('work', stepList))
      if (s.planId == planId) s,
  ]..sort((a, b) => a.position.compareTo(b.position));

  @override
  Future<String> savePlanStep(OpsPlanStep s) async {
    writes('work');
    if (s.title.trim().isEmpty) throw no('blank_title');
    if (s.offsetDays < 0 || s.offsetDays > 3650) throw no('bad_offset');
    final count = stepList.where((x) => x.planId == s.planId).length;
    final before = stepList.where((x) => x.id == s.id).firstOrNull;
    final position = before?.position ?? (s.position == 0 ? count + 1 : s.position);
    final id = keep(stepList, s.id, (id) => _step(s, id, position), (x) => x.id);
    stepList.sort((a, b) => a.position.compareTo(b.position));
    return id;
  }

  @override
  Future<void> movePlanStep(String id, int position) async {
    writes('work');
    final s = stepList.where((x) => x.id == id).firstOrNull;
    if (s == null) throw no('not_found');
    if (position < 1) throw no('bad_position');
    final steps = stepList.where((x) => x.planId == s.planId).toList()
      ..sort((a, b) => a.position.compareTo(b.position))
      ..remove(s);
    steps.insert((position - 1).clamp(0, steps.length), s);
    stepList.removeWhere((x) => x.planId == s.planId);
    for (final (i, x) in steps.indexed) {
      stepList.add(_step(x, x.id, i + 1));
    }
  }

  @override
  Future<List<OpsWorkflow>> workflows() async => _reach('work', workflowList);
  @override
  Future<String> saveWorkflow(OpsWorkflow w) async {
    writes('work');
    if (w.title.trim().isEmpty) throw no('blank_title');
    if (w.recurrenceEvery != null && w.recurrenceEvery! < 1) throw no('bad_recurrence');
    return keep(
      workflowList,
      w.id,
      (id) => OpsWorkflow(
        id: id,
        title: w.title.trim(),
        steps: w.steps,
        recurrenceEvery: w.recurrenceEvery,
        recurrenceUnit: w.recurrenceUnit,
        recurrenceUntil: w.recurrenceUntil,
        active: w.active,
        createdAt: w.createdAt ?? nowIso,
        pendingSync: true,
      ),
      (x) => x.id,
    );
  }

  @override
  Future<List<OpsWorkflowRun>> workflowRuns() async => _reach('work', runList);

  /// A workflow fires on the server (online).
  @override
  Future<String> startWorkflow(String workflowId, String? subjectType, String? subjectId) async =>
      throw notInThisBuild;

  @override
  Future<List<OpsApproval>> approvals() async =>
      _reach('work', approvalList)
        ..sort((a, b) => (a.status == 'pending' ? 0 : 1).compareTo(b.status == 'pending' ? 0 : 1));

  @override
  Future<String> requestApproval(String subjectType, String subjectId, String note) async {
    writes('work');
    const subjects = {
      'crm_opportunities', 'comms_drafts', 'tasks', 'plans', 'workflows', 'documents', //
      'knowledge_entries', 'finance_movements', 'finance_deals', 'finance_commitments',
      'finance_capital_calls', 'finance_decisions', 'gov_records', 'gov_decisions', 'gov_filings',
    };
    if (!subjects.contains(subjectType)) throw no('bad_subject');
    final id = newId();
    approvalList.insert(
      0,
      OpsApproval(
        id: id,
        subjectType: subjectType,
        subjectId: subjectId,
        requestedByMemberId: me,
        status: 'pending',
        note: note,
        createdAt: nowIso,
        pendingSync: true,
      ),
    );
    return id;
  }

  @override
  Future<void> decideApproval(String id, bool approve, String note) async {
    final at = approvalList.indexWhere((x) => x.id == id);
    if (at < 0) throw no('not_found');
    final a = approvalList[at];
    if (a.status != 'pending') throw no('approval_decided');
    if (_r < 50) throw no('approval_needs_manager');
    if (a.requestedByMemberId == me) throw no('approval_not_own');
    approvalList[at] = OpsApproval(
      id: a.id,
      subjectType: a.subjectType,
      subjectId: a.subjectId,
      requestedByMemberId: a.requestedByMemberId,
      status: approve ? 'approved' : 'rejected',
      decidedByMemberId: me,
      decidedAt: nowIso,
      note: note.isEmpty ? a.note : note,
      createdAt: a.createdAt,
      pendingSync: true,
    );
  }

  // Records.
  OpsDocument _document(OpsDocument d, String id, {String? version, String? hash}) => OpsDocument(
    id: id,
    title: d.title.trim(),
    folderPath: d.folderPath.isEmpty ? '/' : d.folderPath,
    tags: d.tags,
    kind: d.kind.isEmpty ? 'other' : d.kind,
    status: d.status,
    currentVersionId: version ?? d.currentVersionId,
    contentHash: hash ?? d.contentHash,
    createdAt: d.createdAt ?? nowIso,
    updatedAt: nowIso,
    pendingSync: true,
  );

  @override
  Future<List<OpsDocument>> documents() async => _reach('records', documentList);
  @override
  Future<String> saveDocument(OpsDocument d) async {
    writes('records');
    if (d.title.trim().isEmpty) throw no('blank_title');
    if (!d.folderPath.startsWith('/')) throw no('bad_folder');
    final before = documentList.where((x) => x.id == d.id).firstOrNull;
    if (d.status == 'active' && before?.currentVersionId == null) throw no('no_version');
    if (before != null && before.status != 'draft' && d.status == 'draft') throw no('bad_status');
    return keep(documentList, d.id, (id) => _document(d, id), (x) => x.id);
  }

  @override
  Future<List<OpsDocumentVersion>> documentVersions(String documentId) async => [
    for (final v in _reach('records', versionList))
      if (v.documentId == documentId) v,
  ];

  @override
  Future<String> addDocumentVersion(String documentId, String path, String content) async {
    writes('records');
    final at = documentList.indexWhere((x) => x.id == documentId);
    if (at < 0) throw no('not_found');
    final n = versionList.where((v) => v.documentId == documentId).length + 1;
    final id = newId();
    // A stand-in for the SHA-256: the same text, the same mark.
    final hash = content.hashCode.toUnsigned(32).toRadixString(16).padLeft(16, '0');
    versionList.add(
      OpsDocumentVersion(
        id: id,
        documentId: documentId,
        versionNo: n,
        storagePath: path.isEmpty ? 'org-1/$documentId/v$n' : path,
        content: content,
        contentHash: hash,
        authorMemberId: me,
        createdAt: nowIso,
        pendingSync: true,
      ),
    );
    documentList[at] = _document(documentList[at], documentId, version: id, hash: hash);
    return id;
  }

  @override
  Future<List<String>> documentDuplicates(String id) async {
    final d = documentList.where((x) => x.id == id).firstOrNull;
    if (d?.contentHash == null) return const [];
    return [
      for (final x in documentList)
        if (x.id != id && x.contentHash == d!.contentHash) x.id,
    ];
  }

  @override
  Future<List<OpsDocumentLink>> documentLinks() async => _reach('records', linkList);
  @override
  Future<String> saveDocumentLink(OpsDocumentLink l) async {
    writes('records');
    if (linkList.any(
      (x) =>
          x.documentId == l.documentId && x.entityType == l.entityType && x.entityId == l.entityId,
    )) {
      throw no('duplicate');
    }
    return keep(
      linkList,
      l.id,
      (id) => OpsDocumentLink(
        id: id,
        documentId: l.documentId,
        entityType: l.entityType,
        entityId: l.entityId,
        createdAt: nowIso,
        pendingSync: true,
      ),
      (x) => x.id,
    );
  }

  @override
  Future<List<OpsDocument>> documentsFor(String entityType, String entityId) async => [
    for (final l in _reach('records', linkList))
      if (l.entityType == entityType && l.entityId == entityId)
        ...documentList.where((d) => d.id == l.documentId),
  ];

  OpsKnowledgeEntry _knowledge(OpsKnowledgeEntry k, String id, {String? reviewedAt}) =>
      OpsKnowledgeEntry(
        id: id,
        title: k.title.trim(),
        kind: k.kind,
        bodyEn: k.bodyEn,
        bodyFr: k.bodyFr,
        tags: k.tags,
        reviewedAt: reviewedAt ?? k.reviewedAt,
        status: k.status,
        createdAt: k.createdAt ?? nowIso,
        updatedAt: nowIso,
        pendingSync: true,
      );

  @override
  Future<List<OpsKnowledgeEntry>> knowledge() async => _reach('records', knowledgeList);
  @override
  Future<String> saveKnowledge(OpsKnowledgeEntry k) async {
    writes('records');
    if (k.title.trim().isEmpty) throw no('blank_title');
    return keep(knowledgeList, k.id, (id) => _knowledge(k, id), (x) => x.id);
  }

  @override
  Future<void> markKnowledgeReviewed(String id) async {
    writes('records');
    final at = knowledgeList.indexWhere((x) => x.id == id);
    if (at < 0) throw no('not_found');
    knowledgeList[at] = _knowledge(knowledgeList[at], id, reviewedAt: nowIso);
  }

  // Finance.
  @override
  Future<List<OpsEntity>> entities() async => _reachEither(entityList);
  @override
  Future<String> saveEntity(OpsEntity e) async {
    _writesEither('finance', 'governance');
    if (e.legalName.trim().isEmpty) throw no('blank_name');
    // The holdings tree never cycles.
    var up = e.parentEntityId;
    while (up != null) {
      if (up == e.id) throw no('entity_cycle');
      up = entityList.where((x) => x.id == up).firstOrNull?.parentEntityId;
    }
    return keep(
      entityList,
      e.id,
      (id) => OpsEntity(
        id: id,
        legalName: e.legalName.trim(),
        legalForm: e.legalForm,
        jurisdiction: e.jurisdiction,
        parentEntityId: e.parentEntityId,
        ownershipPct: e.ownershipPct,
        createdAt: e.createdAt ?? nowIso,
        pendingSync: true,
      ),
      (x) => x.id,
    );
  }

  @override
  Future<List<OpsParty>> parties() async => _reachEither(partyList);
  @override
  Future<String> saveParty(OpsParty p) async {
    _writesEither('finance', 'governance');
    if (p.name.trim().isEmpty) throw no('blank_name');
    return keep(
      partyList,
      p.id,
      (id) => OpsParty(
        id: id,
        name: p.name.trim(),
        partyType: p.partyType,
        contactName: p.contactName,
        contactEmail: p.contactEmail,
        contactPhone: p.contactPhone,
        crmCompanyId: p.crmCompanyId,
        createdAt: p.createdAt ?? nowIso,
        pendingSync: true,
      ),
      (x) => x.id,
    );
  }

  @override
  Future<List<OpsAccount>> accounts() async => _reach('finance', accountList);
  @override
  Future<String> saveAccount(OpsAccount a) async {
    writes('finance');
    if (a.name.trim().isEmpty) throw no('blank_name');
    final currency = a.currency.trim().isEmpty ? 'CAD' : a.currency.trim().toUpperCase();
    final before = accountList.where((x) => x.id == a.id).firstOrNull;
    if (before != null &&
        before.currency != currency &&
        movementList.any((m) => m.accountId == a.id)) {
      throw no('currency_fixed');
    }
    return keep(
      accountList,
      a.id,
      (id) => OpsAccount(
        id: id,
        entityId: a.entityId,
        name: a.name.trim(),
        kind: a.kind,
        currency: currency,
        institution: a.institution,
        createdAt: a.createdAt ?? nowIso,
        pendingSync: true,
      ),
      (x) => x.id,
    );
  }

  @override
  Future<List<OpsMovement>> movements() async => _reach('finance', movementList);
  @override
  Future<String> saveMovement(OpsMovement m) async {
    writes('finance');
    final c = cents(m.amount);
    if (c == null || c == BigInt.zero) throw no('bad_amount');
    final account = accountList.where((a) => a.id == m.accountId).firstOrNull;
    if (account == null) throw no('no_account');
    return keep(
      movementList,
      m.id,
      (id) => OpsMovement(
        id: id,
        accountId: m.accountId,
        amount: wire(c),
        currency: account.currency,
        kind: m.kind,
        bookedAt: m.bookedAt ?? DateTime.now().toIso8601String().substring(0, 10),
        memo: m.memo,
        createdAt: m.createdAt ?? nowIso,
        pendingSync: true,
      ),
      (x) => x.id,
    );
  }

  @override
  Future<List<OpsAccountBalance>> accountBalances() async => [
    for (final a in _reach('finance', accountList))
      OpsAccountBalance(
        accountId: a.id,
        balance: wire(
          movementList
              .where((m) => m.accountId == a.id)
              .fold(BigInt.zero, (s, m) => s + cents(m.amount)!),
        ),
        currency: a.currency,
      ),
  ];

  @override
  Future<List<OpsHolding>> holdings() async => _reach('finance', holdingList);
  @override
  Future<String> saveHolding(OpsHolding h) async {
    writes('finance');
    for (final v in [h.cost, h.value]) {
      if (v != null && cents(v) == null) throw no('bad_amount');
    }
    return keep(
      holdingList,
      h.id,
      (id) => OpsHolding(
        id: id,
        entityId: h.entityId,
        partyId: h.partyId,
        kind: h.kind,
        quantity: h.quantity,
        cost: h.cost == null ? null : wire(cents(h.cost!)!),
        value: h.value == null ? null : wire(cents(h.value!)!),
        currency: h.currency.trim().isEmpty ? 'CAD' : h.currency.trim().toUpperCase(),
        asOf: h.asOf,
        sourceDealId: h.sourceDealId,
        createdAt: h.createdAt ?? nowIso,
        pendingSync: true,
      ),
      (x) => x.id,
    );
  }

  @override
  Future<List<OpsDeal>> deals() async => _reach('finance', dealList);
  @override
  Future<String> saveDeal(OpsDeal d) async {
    writes('finance');
    if (d.title.trim().isEmpty) throw no('blank_title');
    final before = dealList.where((x) => x.id == d.id).firstOrNull;
    if (before != null && {'closed', 'passed'}.contains(before.stage) && d.stage != before.stage) {
      throw no('terminal_stage');
    }
    if (d.value != null && cents(d.value!) == null) throw no('bad_amount');
    return keep(
      dealList,
      d.id,
      (id) => OpsDeal(
        id: id,
        entityId: d.entityId,
        title: d.title.trim(),
        kind: d.kind,
        stage: d.stage,
        counterpartyPartyId: d.counterpartyPartyId,
        value: d.value == null ? null : wire(cents(d.value!)!),
        currency: d.currency.trim().isEmpty ? 'CAD' : d.currency.trim().toUpperCase(),
        targetDate: d.targetDate,
        ownerMemberId: d.ownerMemberId,
        notesEn: d.notesEn,
        notesFr: d.notesFr,
        holdingId: d.holdingId,
        createdAt: d.createdAt ?? nowIso,
        pendingSync: true,
      ),
      (x) => x.id,
    );
  }

  BigInt _called(String commitmentId) => callList
      .where((c) => c.commitmentId == commitmentId && c.status == 'received')
      .fold(BigInt.zero, (s, c) => s + cents(c.amount)!);

  @override
  Future<List<OpsCommitment>> commitments() async => [
    for (final c in _reach('finance', commitmentList))
      OpsCommitment(
        id: c.id,
        partyId: c.partyId,
        entityId: c.entityId,
        committed: c.committed,
        called: wire(_called(c.id)),
        currency: c.currency,
        nextCallDate: c.nextCallDate,
        createdAt: c.createdAt,
        pendingSync: c.pendingSync,
        syncError: c.syncError,
      ),
  ];

  @override
  Future<String> saveCommitment(OpsCommitment c) async {
    writes('finance');
    if (c.partyId.isEmpty) throw no('no_party');
    final committed = cents(c.committed);
    if (committed == null || committed.isNegative) throw no('bad_amount');
    if (committed < _called(c.id)) throw no('over_committed');
    return keep(
      commitmentList,
      c.id,
      (id) => OpsCommitment(
        id: id,
        partyId: c.partyId,
        entityId: c.entityId,
        committed: wire(committed),
        called: '0.00',
        currency: c.currency.trim().isEmpty ? 'CAD' : c.currency.trim().toUpperCase(),
        nextCallDate: c.nextCallDate,
        createdAt: c.createdAt ?? nowIso,
        pendingSync: true,
      ),
      (x) => x.id,
    );
  }

  @override
  Future<List<OpsCapitalCall>> capitalCalls() async => _reach('finance', callList);
  @override
  Future<String> saveCapitalCall(OpsCapitalCall c) async {
    writes('finance');
    final commitment = commitmentList.where((x) => x.id == c.commitmentId).firstOrNull;
    if (commitment == null) throw no('no_commitment');
    final amount = cents(c.amount);
    if (amount == null || amount <= BigInt.zero) throw no('bad_amount');
    if (c.dueDate.isEmpty) throw no('bad_date');
    if (c.status == 'received' && c.receivedAt == null) throw no('bad_date');
    final before = callList.where((x) => x.id == c.id).firstOrNull;
    if (before?.status == 'cancelled') throw no('bad_status');
    if (c.status == 'received') {
      final others = callList
          .where((x) => x.commitmentId == c.commitmentId && x.status == 'received' && x.id != c.id)
          .fold(BigInt.zero, (s, x) => s + cents(x.amount)!);
      if (others + amount > cents(commitment.committed)!) throw no('over_committed');
    }
    return keep(
      callList,
      c.id,
      (id) => OpsCapitalCall(
        id: id,
        commitmentId: c.commitmentId,
        status: c.status,
        amount: wire(amount),
        currency: commitment.currency,
        dueDate: c.dueDate,
        reference: c.reference,
        receivedAt: c.receivedAt,
        createdAt: c.createdAt ?? nowIso,
        pendingSync: true,
      ),
      (x) => x.id,
    );
  }

  @override
  Future<List<OpsFinanceDecision>> financeDecisions() async => _reach('finance', journalList);
  @override
  Future<String> saveFinanceDecision(OpsFinanceDecision d) async {
    writes('finance');
    if (d.title.trim().isEmpty) throw no('blank_title');
    return keep(
      journalList,
      d.id,
      (id) => OpsFinanceDecision(
        id: id,
        entityId: d.entityId,
        dealId: d.dealId,
        title: d.title.trim(),
        bodyEn: d.bodyEn,
        bodyFr: d.bodyFr,
        decidedAt: d.decidedAt ?? DateTime.now().toIso8601String().substring(0, 10),
        authorMemberId: d.authorMemberId ?? me,
        createdAt: d.createdAt ?? nowIso,
        pendingSync: true,
      ),
      (x) => x.id,
    );
  }

  // Governance.
  @override
  Future<List<OpsGovRecord>> govRecords() async => _reach('governance', govRecordList);
  @override
  Future<String> saveGovRecord(OpsGovRecord r) async {
    writes('governance');
    if (r.title.trim().isEmpty) throw no('blank_title');
    final before = govRecordList.where((x) => x.id == r.id).firstOrNull;
    if (before != null && before.status != 'draft' && r.status == 'draft') throw no('bad_status');
    return keep(
      govRecordList,
      r.id,
      (id) => OpsGovRecord(
        id: id,
        entityId: r.entityId,
        kind: r.kind,
        title: r.title.trim(),
        recordDate: r.recordDate ?? DateTime.now().toIso8601String().substring(0, 10),
        documentId: r.documentId,
        status: r.status,
        createdAt: r.createdAt ?? nowIso,
        pendingSync: true,
      ),
      (x) => x.id,
    );
  }

  @override
  Future<List<OpsGovDecision>> govDecisions() async => _reach('governance', govDecisionList);
  @override
  Future<String> saveGovDecision(OpsGovDecision d) async {
    writes('governance');
    if (d.title.trim().isEmpty) throw no('blank_title');
    return keep(
      govDecisionList,
      d.id,
      (id) => OpsGovDecision(
        id: id,
        entityId: d.entityId,
        title: d.title.trim(),
        decidedAt: d.decidedAt ?? DateTime.now().toIso8601String().substring(0, 10),
        resolutionEn: d.resolutionEn,
        resolutionFr: d.resolutionFr,
        recordId: d.recordId,
        createdAt: d.createdAt ?? nowIso,
        pendingSync: true,
      ),
      (x) => x.id,
    );
  }

  @override
  Future<List<OpsOfficer>> officers() async => _reach('governance', officerList);
  @override
  Future<String> saveOfficer(OpsOfficer o) async {
    writes('governance');
    if (o.partyId.isEmpty) throw no('no_party');
    if (o.appointedAt != null &&
        o.resignedAt != null &&
        o.resignedAt!.compareTo(o.appointedAt!) < 0) {
      throw no('ends_before_start');
    }
    return keep(
      officerList,
      o.id,
      (id) => OpsOfficer(
        id: id,
        entityId: o.entityId,
        partyId: o.partyId,
        role: o.role,
        title: o.title,
        appointedAt: o.appointedAt,
        resignedAt: o.resignedAt,
        createdAt: o.createdAt ?? nowIso,
        pendingSync: true,
      ),
      (x) => x.id,
    );
  }

  @override
  Future<List<OpsShareholder>> shareholders() async => _reach('governance', shareholderList);
  @override
  Future<String> saveShareholder(OpsShareholder h) async {
    writes('governance');
    if (h.partyId.isEmpty) throw no('no_party');
    if (double.tryParse(h.shareCount) == null) throw no('bad_number');
    return keep(
      shareholderList,
      h.id,
      (id) => OpsShareholder(
        id: id,
        entityId: h.entityId,
        partyId: h.partyId,
        shareClass: h.shareClass.trim().isEmpty ? 'common' : h.shareClass.trim(),
        shareCount: h.shareCount,
        ownershipPct: h.ownershipPct,
        asOf: h.asOf,
        createdAt: h.createdAt ?? nowIso,
        pendingSync: true,
      ),
      (x) => x.id,
    );
  }

  OpsFiling _filing(OpsFiling f, String id, {String? status, String? filedAt}) => OpsFiling(
    id: id,
    entityId: f.entityId,
    kind: f.kind,
    jurisdiction: f.jurisdiction,
    dueAt: f.dueAt,
    filedAt: filedAt ?? f.filedAt,
    status: status ?? f.status,
    displayStatus: '',
    createdAt: f.createdAt ?? nowIso,
    pendingSync: true,
  );

  /// A filing's status to show, as the core derives it from its day.
  OpsFiling _shown(OpsFiling f) {
    final today = DateTime.now().toIso8601String().substring(0, 10);
    final soon = DateTime.now().add(const Duration(days: 30)).toIso8601String().substring(0, 10);
    final shows = f.status == 'filed'
        ? 'filed'
        : f.dueAt.compareTo(today) < 0
        ? 'overdue'
        : f.dueAt.compareTo(soon) <= 0
        ? 'due'
        : 'upcoming';
    return OpsFiling(
      id: f.id,
      entityId: f.entityId,
      kind: f.kind,
      jurisdiction: f.jurisdiction,
      dueAt: f.dueAt,
      filedAt: f.filedAt,
      status: f.status,
      displayStatus: shows,
      createdAt: f.createdAt,
      pendingSync: f.pendingSync,
      syncError: f.syncError,
    );
  }

  @override
  Future<List<OpsFiling>> filings() async =>
      [for (final f in _reach('governance', filingList)) _shown(f)]
        ..sort((a, b) => a.dueAt.compareTo(b.dueAt));
  @override
  Future<String> saveFiling(OpsFiling f) async {
    writes('governance');
    if (f.kind.trim().isEmpty) throw no('blank_title');
    if (f.dueAt.length != 10) throw no('bad_date');
    final before = filingList.where((x) => x.id == f.id).firstOrNull;
    if (before?.status == 'filed') throw no('already_filed');
    // Only the sweep moves a held one by date; a new one is upcoming.
    final status = before?.status ?? (f.status.isEmpty ? 'upcoming' : f.status);
    if (status != (before?.status ?? 'upcoming') || (f.status.isNotEmpty && f.status != status)) {
      throw no('filing_status_by_sweep');
    }
    return keep(filingList, f.id, (id) => _filing(f, id, status: status), (x) => x.id);
  }

  @override
  Future<void> unfileFiling(String id) async {
    writes('governance');
    final at = filingList.indexWhere((x) => x.id == id);
    if (at < 0) throw no('not_found');
    final f = filingList[at];
    if (f.status != 'filed') throw no('bad_status');
    filingList[at] = OpsFiling(
      id: f.id,
      entityId: f.entityId,
      kind: f.kind,
      jurisdiction: f.jurisdiction,
      dueAt: f.dueAt,
      status: 'upcoming',
      displayStatus: '',
      createdAt: f.createdAt,
      pendingSync: true,
    );
  }

  @override
  Future<void> markFilingFiled(String id, String? on) async {
    writes('governance');
    final at = filingList.indexWhere((x) => x.id == id);
    if (at < 0) throw no('not_found');
    if (filingList[at].status == 'filed') throw no('already_filed');
    filingList[at] = _filing(
      filingList[at],
      id,
      status: 'filed',
      filedAt: on ?? DateTime.now().toIso8601String().substring(0, 10),
    );
  }

  // What the server writes.
  @override
  Future<List<OpsNotification>> notifications() async =>
      organization == null || expired ? [] : List.of(notificationList);
  @override
  Future<void> markNotificationRead(String id) async {
    final at = notificationList.indexWhere((x) => x.id == id);
    if (at < 0) throw no('not_found');
    final n = notificationList[at];
    notificationList[at] = OpsNotification(
      id: n.id,
      kind: n.kind,
      titleEn: n.titleEn,
      titleFr: n.titleFr,
      bodyEn: n.bodyEn,
      bodyFr: n.bodyFr,
      routeLink: n.routeLink,
      readAt: nowIso,
      createdAt: n.createdAt,
      pendingSync: true,
    );
  }

  @override
  Future<List<OpsAuditEvent>> auditEvents() async => manages ? List.of(auditList) : [];

  /// The module each kind deletes in, as the core's `Kind`.
  static const _deleteModules = {
    'company': ['relationships'], 'contact': ['relationships'], 'opportunity': ['relationships'], //
    'activity': ['relationships'], 'comms_draft': ['relationships'], 'comms_log': ['relationships'],
    'task': ['work'], 'plan': ['work'], 'plan_step': ['work'], 'workflow': ['work'],
    'approval': ['work'], 'document': ['records'], 'document_link': ['records'],
    'knowledge': ['records'], 'entity': ['finance', 'governance'],
    'party': ['finance', 'governance'], 'account': ['finance'], 'movement': ['finance'],
    'holding': ['finance'], 'deal': ['finance'], 'commitment': ['finance'],
    'capital_call': ['finance'], 'finance_decision': ['finance'], 'gov_record': ['governance'],
    'gov_decision': ['governance'], 'officer': ['governance'], 'shareholder': ['governance'],
    'filing': ['governance'],
  };

  @override
  Future<void> deleteRecord(String kind, String id) async {
    if (kind != 'notification' && !(_deleteModules[kind] ?? const []).any(_deletedIn.contains)) {
      throw no('not_allowed');
    }
    final lists = <String, List<Object>>{
      'company': companyList, 'contact': contactList, 'opportunity': opportunityList, //
      'activity': activityList, 'comms_draft': draftList, 'comms_log': logList, 'task': taskList,
      'plan': planList, 'plan_step': stepList, 'workflow': workflowList, 'approval': approvalList,
      'document': documentList, 'document_link': linkList, 'knowledge': knowledgeList,
      'entity': entityList, 'party': partyList, 'account': accountList, 'movement': movementList,
      'holding': holdingList, 'deal': dealList, 'commitment': commitmentList,
      'capital_call': callList, 'finance_decision': journalList, 'gov_record': govRecordList,
      'gov_decision': govDecisionList, 'officer': officerList, 'shareholder': shareholderList,
      'filing': filingList, 'notification': notificationList,
    };
    final list = lists[kind];
    if (list == null) throw no('bad_kind');
    final before = list.length;
    list.removeWhere((x) => (x as dynamic).id == id);
    if (list.length == before) throw no('not_found');
    if (kind == 'plan') stepList.removeWhere((s) => s.planId == id);
    if (kind == 'document') {
      versionList.removeWhere((v) => v.documentId == id);
      linkList.removeWhere((l) => l.documentId == id);
    }
    deleted.add('$kind:$id');
  }

  /// The server copy held beside a conflicted company in the test fixture.
  final serverCompanyRows = <String, OpsCompany?>{};

  OpsCompany _companyCopy(
    OpsCompany c, {
    String? name,
    bool? pendingSync,
    String? syncError,
    bool clearError = false,
  }) => OpsCompany(
    id: c.id,
    name: name ?? c.name,
    domain: c.domain,
    kind: c.kind,
    notesEn: c.notesEn,
    notesFr: c.notesFr,
    createdAt: c.createdAt,
    pendingSync: pendingSync ?? c.pendingSync,
    syncError: clearError ? null : syncError ?? c.syncError,
  );

  @override
  Future<void> useServerRow(String kind, String id) async {
    if (kind != 'company') throw no('bad_kind');
    if (!serverCompanyRows.containsKey(id)) throw no('not_conflicted');
    final server = serverCompanyRows.remove(id);
    final at = companyList.indexWhere((c) => c.id == id);
    if (server == null) {
      if (at >= 0) companyList.removeAt(at);
      return;
    }
    final copy = _companyCopy(server, pendingSync: false, clearError: true);
    if (at < 0) {
      companyList.insert(0, copy);
    } else {
      companyList[at] = copy;
    }
  }

  @override
  Future<void> keepLocalRow(String kind, String id) async {
    if (kind != 'company') throw no('bad_kind');
    if (!serverCompanyRows.containsKey(id)) throw no('not_conflicted');
    serverCompanyRows.remove(id);
    final at = companyList.indexWhere((c) => c.id == id);
    if (at < 0) throw no('not_conflicted');
    companyList[at] = _companyCopy(companyList[at], pendingSync: true, clearError: true);
  }

  @override
  Future<OpsHome> home(String now) async {
    final at = DateTime.parse(now);
    final m = RegExp(r'([+-])(\d\d):(\d\d)$').firstMatch(now);
    final offset = Duration(
      minutes: m == null
          ? 0
          : (m.group(1) == '-' ? -1 : 1) * (int.parse(m.group(2)!) * 60 + int.parse(m.group(3)!)),
    );
    String localDay(DateTime t) => t.toUtc().add(offset).toIso8601String().substring(0, 10);
    final today = localDay(at);
    final mine = [
      for (final t in readModules.contains('work') ? _tasksAt(at) : <OpsTask>[])
        if (t.assigneeMemberId == me && _open(t)) t,
    ];
    final recent = [
      for (final d in _reach('records', documentList))
        OpsRecentItem(kind: 'document', id: d.id, title: d.title, at: d.updatedAt ?? ''),
      for (final k in _reach('records', knowledgeList))
        OpsRecentItem(kind: 'knowledge', id: k.id, title: k.title, at: k.updatedAt ?? ''),
    ]..sort((a, b) => b.at.compareTo(a.at));
    final soon = localDay(at.add(const Duration(days: 30)));
    return OpsHome(
      tasksDueToday: [
        for (final t in mine)
          if (t.dueAt != null && localDay(DateTime.parse(t.dueAt!)) == today) t,
      ],
      tasksOverdue: [
        for (final t in mine)
          if (t.overdue && localDay(DateTime.parse(t.dueAt!)) != today) t,
      ],
      approvalsWaiting: [
        for (final a in _reach('work', approvalList))
          if (a.status == 'pending' &&
              _r >= 50 &&
              writtenModules.contains('work') &&
              a.requestedByMemberId != me)
            a,
      ],
      openOpportunities: [
        for (final o in _reach('relationships', opportunityList))
          if (!{'won', 'lost'}.contains(o.stage)) o,
      ],
      recentRecords: recent.take(10).toList(),
      upcomingFilings: [
        for (final f in await filings())
          if (f.status != 'filed' && f.dueAt.compareTo(soon) <= 0) f,
      ],
      unreadNotifications: notificationList.where((n) => n.readAt == null).length,
    );
  }

  @override
  Future<SyncResult> sync() async {
    syncs++;
    if (offline) throw offlineFailure;
    return const SyncResult(pushed: 0, rejected: 0, accounts: 0, events: 0);
  }

  // ------------------------------------------------------------ Helm
  // Helm's turns are built by the core and answered by the server or a
  // model, a crisis turn checked first: none of it can be honestly done
  // here, so each call says so. There is nothing to read back either.

  @override
  Future<String> helmBrain() async => 'dutiva';
  @override
  Future<void> setHelmBrain(String brain) async => throw notInThisBuild;
  @override
  Future<OpsOwnModel?> helmOwnModel() async => null;
  @override
  Future<void> setHelmOwnModel(String url, String model, String? key) async => throw notInThisBuild;
  @override
  Future<void> clearHelmOwnModel() async {}
  @override
  Future<List<String>> helmOwnProbe(String url, String? key) async => throw notInThisBuild;
  @override
  Future<OpsHelmTools> helmTools() async => throw notInThisBuild;
  @override
  Future<List<OpsHelmThread>> helmThreads() async => const [];
  @override
  Future<List<OpsHelmThread>> helmRefreshThreads() async => const [];
  @override
  Future<List<OpsHelmMessage>> helmMessages(String threadId) async => const [];
  @override
  Future<List<OpsHelmMessage>> helmHistory(String threadId) async => const [];
  @override
  Future<OpsHelmReply> helmSend(
    String? threadId,
    String text,
    String lang, [
    List<OpsAttachment> files = const [],
  ]) async => throw notInThisBuild;
  @override
  Future<OpsHelmReply> helmRegenerate(String threadId, String lang) async => throw notInThisBuild;
  @override
  Future<int> helmUndo(String threadId, String messageId) async => throw notInThisBuild;
  @override
  Future<void> helmFeedback(String threadId, String messageId, int rating) async =>
      throw notInThisBuild;
  @override
  Future<void> helmRenameThread(String threadId, String title) async => throw notInThisBuild;
  @override
  Future<void> helmClearThread(String threadId) async => throw notInThisBuild;
  @override
  Future<void> helmDeleteThread(String threadId) async => throw notInThisBuild;
  @override
  Future<OpsHelmTurn> helmLocalTurn(
    String? threadId,
    String text,
    String lang, [
    List<OpsAttachment> files = const [],
  ]) async => throw notInThisBuild;
  @override
  Future<OpsHelmReply> helmLocalAnswer(
    String? threadId,
    String text,
    String reply, [
    List<String> fileNames = const [],
  ]) async => throw notInThisBuild;
  @override
  Future<List<OpsHelmProposal>> helmInbox() async => const [];
  @override
  Future<OpsHelmSettled> helmConfirm(String proposalId) async => throw notInThisBuild;
  @override
  Future<OpsHelmSettled> helmDismiss(String proposalId) async => throw notInThisBuild;
  @override
  Future<OpsHelmDraft> helmDraftComms(
    String purpose,
    String? contactId,
    String? to,
    String lang,
  ) async => throw notInThisBuild;
  @override
  Future<OpsHelmDraft> helmDraftDocument(
    String title,
    String brief,
    String? documentKind,
    String lang,
  ) async => throw notInThisBuild;
  @override
  Future<OpsHelmDraft> helmDraftPlan(String goal, String lang) async => throw notInThisBuild;
  @override
  Future<List<OpsHelmMemory>> helmReviewMemories(String threadId, String lang) async =>
      throw notInThisBuild;
  @override
  Future<void> helmKeepMemory(String id) async => throw notInThisBuild;
  @override
  Future<void> helmForgetMemory(String id) async => throw notInThisBuild;
  @override
  Future<OpsHelmSummary> helmSummary(String scope, String lang) async => throw notInThisBuild;

  // Leaving for good is the server's (online): closing an organization,
  // its purge day, deleting the account. Signing out starts afresh here.
  @override
  Future<OpsDoor> closeOrganization(String confirmName) async => throw notInThisBuild;
  @override
  Future<OpsDoor> cancelCloseOrganization() async => throw notInThisBuild;
  @override
  Future<List<String>> deleteAccount() async => throw notInThisBuild;
  @override
  Future<List<OpsMembership>> deleteAccountBlockers() async => const [];

  // ── Helm's suggestions (ADR-0034), as the core makes them
  // (`ops_work.rs`): the member's own tasks past due, moved a week on;
  // approvals a manager hasn't decided in a week, pointed at. Each waits
  // for the member.

  final agent = AgentStandIn();

  Iterable<AgentCandidate> _agentFound() sync* {
    final now = DateTime.now();
    String day(DateTime d) => d.toIso8601String().substring(0, 10);
    final to = day(now.add(const Duration(days: 7)));
    if (readModules.contains('work')) {
      for (final t in _tasksAt(now)) {
        if (!t.overdue || !_open(t)) continue;
        if (t.assigneeMemberId != null && t.assigneeMemberId != me) continue;
        final from = t.dueAt ?? '';
        yield AgentCandidate(
          kind: 'record',
          action: 'ops.move_due',
          dedupe: 'ops.overdue:${t.id}:$from',
          subject: [t.id],
          args: [t.title, from.length >= 10 ? from.substring(0, 10) : from, to],
        );
      }
    }
    if (_r >= _rank['manager']!) {
      final waited = day(now.subtract(const Duration(days: 7)));
      for (final a in approvalList) {
        final created = a.createdAt ?? '';
        if (a.status != 'pending' ||
            a.requestedByMemberId == me ||
            created.isEmpty ||
            created.substring(0, 10).compareTo(waited) > 0) {
          continue;
        }
        yield AgentCandidate(
          kind: 'remind',
          action: 'ops.decide_approval',
          dedupe: 'ops.approval:${a.id}',
          subject: [a.id],
          args: [a.subjectType, created.substring(0, 10)],
        );
      }
    }
  }

  final _agentCeilingOrder = ['off', 'suggest', 'prepare', 'act'];

  @override
  Future<List<AgentCap>> agentCeiling() async => agent.orgCaps;

  @override
  Future<List<AgentCap>> setAgentCeiling(List<AgentCap> caps) async {
    if (!manages) throw no('not_allowed');
    for (final c in caps) {
      final ceiling = agentCeilings[c.kind];
      if (ceiling == null) throw no('unknown_kind');
      if (!_agentCeilingOrder.contains(c.level)) throw no('unknown_level');
    }
    agent.orgCaps = [
      for (final c in caps)
        if (_agentCeilingOrder.indexOf(c.level) <
            _agentCeilingOrder.indexOf(agentCeilings[c.kind]!))
          c,
    ];
    return agent.orgCaps;
  }

  @override
  Future<AgentSettings> agentSettings() async => agent.settings();
  @override
  Future<AgentSettings> agentSetLevel(String level) async => agent.setLevel(level);
  @override
  Future<AgentSettings> agentSetPaused(bool paused) async => agent.setPaused(paused);
  @override
  Future<AgentRun> agentRun() async => agent.look(_agentFound(), asked: false);
  @override
  Future<AgentRun> agentAsk() async => agent.look(_agentFound(), asked: true);
  @override
  Future<List<AgentProposal>> agentProposals() async => agent.pending();
  @override
  Future<List<AgentProposal>> agentLog(int limit) async => agent.log(limit);
  @override
  Future<AgentProposal> agentApprove(String id) => agent.approve(id, (p) async {
    if (p.action != 'ops.move_due') return;
    final t = taskList.where((x) => x.id == p.subject.first).firstOrNull;
    if (t == null) throw no('gone');
    await saveTask(
      OpsTask(
        id: t.id,
        title: t.title,
        assigneeMemberId: t.assigneeMemberId,
        dueAt: '${p.args[2]}T17:00:00Z',
        status: t.status,
        priority: t.priority,
        sourceType: t.sourceType,
        sourceId: t.sourceId,
        recurrenceEvery: t.recurrenceEvery,
        recurrenceUnit: t.recurrenceUnit,
        recurrenceUntil: t.recurrenceUntil,
        overdue: false,
        createdAt: t.createdAt,
        activationPreview: t.activationPreview,
        pendingSync: true,
      ),
    );
  });
  @override
  Future<AgentProposal> agentDecline(String id) => agent.decline(id);
  @override
  Future<AgentProposal> agentUndo(String id) => agent.undo(id);
  @override
  Future<AgentProposal> agentLater(String id) async => agent.later(id);
  @override
  Future<AgentSettings> agentMute(String id) async => agent.mute(id);
  @override
  Future<AgentSettings> agentUnmute(String action) async => agent.unmute(action);
  @override
  Future<AgentSettings> agentSetWeekly(int? day) async => agent.setWeekly(day);
}
