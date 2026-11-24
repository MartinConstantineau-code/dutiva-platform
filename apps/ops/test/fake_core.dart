// An in-memory core for widget tests. It keeps the rules a screen's test
// leans on (blank names, a company for an opportunity, closed stages that
// stay, a draft recorded sent once, a filing filed once, an approval
// decided once by a manager who didn't ask, a commitment never received
// past what was committed, reach by role and grant) with the core's own
// codes; the rules themselves are tested in Rust (`ops.rs` and its
// modules). Amounts are summed as exact cents, never as doubles.

import 'dart:convert';

import 'package:dutiva_device_ai/dutiva_device_ai.dart' as ai;
import 'package:dutiva_ops/core_port.dart';
import 'package:dutiva_ops/device_model.dart';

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

/// A device with Gemma ready (or none); records what the model was asked.
class FakeDeviceModels implements DeviceModels {
  FakeDeviceModels({this.hasModel = true});
  bool hasModel;
  final asked = <List<OpsChatLine>>[];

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
  Future<String> answer(List<OpsChatLine> lines, {required String lang}) async {
    models.asked.add(lines);
    return 'Start with the lease, then hire.';
  }
}

/// The fake's crisis rule: the core's is tested in Rust.
({bool self, bool others}) _crisis(String text) {
  final t = text.toLowerCase();
  return (
    self: t.contains('kill myself') || t.contains('end my life'),
    others: t.contains('hurt someone') || t.contains('kill him'),
  );
}

/// A conversation with Helm, as the fake keeps it.
class FakeThread {
  FakeThread(this.id, this.title, {this.local = false});
  final String id;
  String title;
  final bool local;
  String updatedAt = '2026-11-23T12:00:00Z';
  final messages = <OpsHelmMessage>[];
}

class FakeCore implements CorePort {
  FakeCore({
    this.signedIn,
    this.organization,
    this.role = 'owner',
    this.granted = const [],
    this.expired = false,
    this.expiresAt,
    this.offline = false,
  });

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

  /// Exports taken (each one a row in the trail on a real sync).
  int exports = 0;

  /// The organization is closing, purged on [purgeAfter].
  bool closing = false;
  String? purgeAfter;

  /// Deleting the account is refused: the only owner of an organization
  /// with other members.
  bool lastOwnerOnDelete = false;
  bool accountDeleted = false;

  // Helm.
  String brain = 'dutiva';
  OpsOwnModel? ownModel;
  final threads = <String, FakeThread>{};

  /// What every Helm request asked the server (`chat`, `confirm`, …).
  final helmAsked = <String>[];

  /// The outcomes the next server turn comes back with.
  List<OpsHelmOutcome> nextOutcomes = const [];
  final proposalList = <OpsHelmProposal>[];

  /// A confirm that fails with this code.
  String? failNext;
  final keptMemories = <String>[];
  final forgottenMemories = <String>[];
  final attached = <List<String>>[];

  /// The kinds of record, as the core's `Kind`: the code, the table, the
  /// modules that reach it (the fake's copy for tests).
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
  static const _offlineFailure = Failure(kind: FailureKind.offline, code: '');
  static Failure no(String code) => Failure(kind: FailureKind.invalidOps, code: code);

  final teamList = <OpsTeamMember>[
    const OpsTeamMember(
      id: me,
      userId: 'u-me',
      email: 'ada@maple.ca',
      displayName: '',
      role: 'owner',
      grantedModules: [],
      joinedAt: '2026-11-01T12:00:00Z',
    ),
  ];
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

  String _id() => 'id-${++_next}';
  String get _now => DateTime.now().toUtc().toIso8601String();

  // Reach, as the server's helpers decide it (the fake's copy for tests).
  int get _r => _rank[role] ?? 0;
  List<String> get _read => expired || closing
      ? const []
      : role == 'consultant'
      ? granted
      : _modules;
  List<String> get _written => expired || closing || role == 'viewer'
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
  bool get _manages => !expired && !closing && (role == 'owner' || role == 'admin');

  void _writes(String module) {
    if (!_written.contains(module)) throw no('not_allowed');
  }

  void _writesEither(String a, String b) {
    if (!_written.contains(a) && !_written.contains(b)) throw no('not_allowed');
  }

  OpsMembership? get _membership => organization == null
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
          manages: _manages,
          modulesRead: _read,
          modulesWritten: _written,
          modulesDeleted: _deletedIn,
        );

  List<OpsMembership> get _all => [
    ?_membership,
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

  OpsDoor get _door => OpsDoor(needsOrganization: organization == null, memberships: _all);

  @override
  Future<String?> signedInEmail() async => signedIn;
  @override
  Future<void> requestCode(String email) async {
    if (offline) throw _offlineFailure;
  }

  @override
  Future<void> verifyCode(String email, String code) async {
    if (code != '123456') throw const Failure(kind: FailureKind.rejected, code: 'otp_expired');
    signedIn = email;
  }

  @override
  Future<void> signOut() async {
    signedIn = null;
    organization = null;
    for (final l in <List<Object>>[
      companyList, contactList, opportunityList, activityList, logList, draftList, taskList, //
      planList, stepList, workflowList, approvalList, documentList, linkList, knowledgeList,
      entityList, partyList, accountList, movementList, holdingList, dealList, commitmentList,
      callList, journalList, govRecordList, govDecisionList, officerList, shareholderList,
      filingList, notificationList, proposalList,
    ]) {
      l.clear();
    }
    threads.clear();
  }

  @override
  Future<OpsDoor> door() async {
    if (offline) throw _offlineFailure;
    return _door;
  }

  @override
  Future<OpsDoor> createOrganization(String name) async {
    if (name.trim().isEmpty) throw no('blank_name');
    organization = name.trim();
    role = 'owner';
    return _door;
  }

  @override
  Future<OpsDoor> leaveOrganization() async {
    if (role == 'owner' && teamList.where((m) => m.role == 'owner').length < 2 && !expired) {
      throw no('last_owner');
    }
    organization = other;
    other = null;
    expired = false;
    return _door;
  }

  @override
  Future<List<OpsMembership>> memberships() async => _all;
  @override
  Future<OpsMembership?> activeMembership() async => _membership;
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
    if (offline) throw _offlineFailure;
    if (!_manages) throw no('not_allowed');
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
    if (offline) throw _offlineFailure;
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
    if (!_manages) throw no('not_allowed');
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
    if (!_manages) throw no('not_allowed');
    final m = teamList.where((x) => x.userId == userId).firstOrNull;
    if (m == null) throw no('not_found');
    if (m.role == 'owner' && teamList.where((x) => x.role == 'owner').length < 2) {
      throw no('last_owner');
    }
    teamList.remove(m);
  }

  @override
  Future<String> invite(String email, String role, List<String> modules, String? expires) async {
    if (offline) throw _offlineFailure;
    if (!_manages) throw no('not_allowed');
    if (!RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(email)) throw no('bad_email');
    if (role == 'owner') throw no('bad_role');
    if ((role == 'consultant') != modules.isNotEmpty) throw no('bad_modules');
    if (teamList.any((m) => m.email == email.toLowerCase())) throw no('already_member');
    if (invitationList.any((i) => i.email == email.toLowerCase())) throw no('already_invited');
    final id = _id();
    invitationList.add(
      OpsInvitation(
        id: id,
        email: email.toLowerCase(),
        role: role,
        grantedModules: modules,
        accessExpiresAt: expires,
        createdAt: _now,
      ),
    );
    return id;
  }

  /// The core's note (`ops_invitation_mailto`), as the fake writes it.
  @override
  Future<String> invitationMailto(String email, String role, String lang) async {
    if (!RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(email)) throw no('bad_email');
    final org = organization ?? '';
    final subject = lang == 'fr' ? 'Joignez-vous à $org sur Dutiva Ops' : 'Join $org on Dutiva Ops';
    final body = lang == 'fr'
        ? 'Vous êtes invité à $org sur Dutiva Ops comme $role. Connectez-vous à '
              'https://ops.dutiva.ca/app avec cette adresse (${email.toLowerCase()}).'
        : 'You are invited to $org on Dutiva Ops as a $role. Sign in at '
              'https://ops.dutiva.ca/app with this email address (${email.toLowerCase()}).';
    final link =
        'mailto:${email.toLowerCase()}?subject=${Uri.encodeComponent(subject)}'
        '&body=${Uri.encodeComponent(body)}';
    mailto.add(link);
    return link;
  }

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
          if (modules.any(_read.contains)) 'read',
          if (kind != 'workflow_run' && modules.any(_written.contains)) 'write',
          if (kind != 'workflow_run' &&
              kind != 'document_version' &&
              modules.any(_deletedIn.contains))
            'delete',
        ],
      ),
  ];

  String? _partyName(String? id) => partyList.where((p) => p.id == id).firstOrNull?.name;

  @override
  Future<List<OpsRecordRef>> recordsOf(String table) async {
    final kind = _kinds.where((k) => k.$2 == table).firstOrNull;
    if (kind == null) throw no('bad_entity');
    if (!kind.$3.any(_read.contains)) return const [];
    final List<(String, String)> rows = switch (table) {
      'crm_companies' => [for (final x in companyList) (x.id, x.name)],
      'crm_contacts' => [
        for (final x in contactList)
          if (x.mergedIntoId == null) (x.id, x.name),
      ],
      'crm_opportunities' => [for (final x in opportunityList) (x.id, x.title)],
      'comms_drafts' => [for (final x in draftList) (x.id, x.subject)],
      'comms_log' => [for (final x in logList) (x.id, x.counterparty)],
      'tasks' => [for (final x in taskList) (x.id, x.title)],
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
          (x.id, _partyName(x.partyId) ?? '${x.committed} ${x.currency}'),
      ],
      'finance_capital_calls' => [
        for (final x in callList) (x.id, x.reference.isEmpty ? x.dueDate : x.reference),
      ],
      'finance_holdings' => [for (final x in holdingList) (x.id, _partyName(x.partyId) ?? x.kind)],
      'finance_decisions' => [for (final x in journalList) (x.id, x.title)],
      'gov_records' => [for (final x in govRecordList) (x.id, x.title)],
      'gov_decisions' => [for (final x in govDecisionList) (x.id, x.title)],
      'gov_officers' => [for (final x in officerList) (x.id, _partyName(x.partyId) ?? x.title)],
      'gov_shareholders' => [
        for (final x in shareholderList) (x.id, _partyName(x.partyId) ?? x.shareClass),
      ],
      'gov_filings' => [for (final x in filingList) (x.id, x.kind)],
      _ => const [],
    };
    return [for (final (id, title) in rows) OpsRecordRef(id: id, title: title)]
      ..sort((a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()));
  }

  /// The core's export, as the fake writes it: the organization and what
  /// the member reaches of a few kinds.
  @override
  Future<String> export(String lang) async {
    if (organization == null) throw no('no_organization');
    if (expired) throw no('not_allowed');
    exports++;
    return const JsonEncoder.withIndent('  ').convert({
      'format': 'dutiva-ops-export',
      'language': lang,
      'organization': {'name': organization, 'legal_name': legalName, 'country': country},
      'modules': {
        if (_read.contains('relationships'))
          'relationships': {
            'crm_companies': [
              for (final c in companyList) {'id': c.id, 'name': c.name},
            ],
          },
        if (_read.contains('finance'))
          'finance': {
            'finance_movements': [
              for (final m in movementList)
                {'id': m.id, 'amount': m.amount, 'currency': m.currency},
            ],
          },
      },
    });
  }

  @override
  Future<List<OpsExportFile>> exportCsv() async {
    if (organization == null) throw no('no_organization');
    exports++;
    return [
      if (_read.contains('relationships') && companyList.isNotEmpty)
        OpsExportFile(
          name: 'crm_companies.csv',
          mime: 'text/csv',
          text: 'id,name\r\n${[for (final c in companyList) '${c.id},${c.name}\r\n'].join()}',
        ),
    ];
  }

  @override
  Future<List<OpsInvitation>> invitations() async {
    if (offline) throw _offlineFailure;
    return List.of(invitationList);
  }

  @override
  Future<void> withdrawInvitation(String id) async => invitationList.removeWhere((i) => i.id == id);

  /// Replaces the record with [id] in [list], or adds it first.
  String _keep<T>(List<T> list, String id, T Function(String id) make, String Function(T) idOf) {
    final key = id.isEmpty ? _id() : id;
    final at = list.indexWhere((x) => idOf(x) == key);
    if (at < 0) {
      list.insert(0, make(key));
    } else {
      list[at] = make(key);
    }
    return key;
  }

  List<T> _reach<T>(String module, List<T> list) => _read.contains(module) ? List.of(list) : [];
  List<T> _reachEither<T>(List<T> list) =>
      _read.contains('finance') || _read.contains('governance') ? List.of(list) : [];

  // Relationships.
  @override
  Future<List<OpsCompany>> companies() async => _reach('relationships', companyList);
  @override
  Future<String> saveCompany(OpsCompany c) async {
    _writes('relationships');
    if (c.name.trim().isEmpty) throw no('blank_name');
    return _keep(
      companyList,
      c.id,
      (id) => OpsCompany(
        id: id,
        name: c.name.trim(),
        domain: c.domain,
        kind: c.kind,
        notesEn: c.notesEn,
        notesFr: c.notesFr,
        createdAt: c.createdAt ?? _now,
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
    _writes('relationships');
    if (c.name.trim().isEmpty) throw no('blank_name');
    final key = c.email.trim().toLowerCase();
    if (key.isNotEmpty &&
        contactList.any((x) => x.id != c.id && x.mergedIntoId == null && x.dedupeKey == key)) {
      throw no('duplicate');
    }
    return _keep(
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
        createdAt: c.createdAt ?? _now,
        pendingSync: true,
      ),
      (x) => x.id,
    );
  }

  @override
  Future<void> mergeContact(String from, String into) async {
    _writes('relationships');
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
    _writes('relationships');
    if (o.companyId.isEmpty) throw no('no_company');
    if (o.title.trim().isEmpty) throw no('blank_title');
    final before = opportunityList.where((x) => x.id == o.id).firstOrNull;
    if (before != null && {'won', 'lost'}.contains(before.stage) && o.stage != before.stage) {
      throw no('terminal_stage');
    }
    if (o.lostReason != null && o.stage != 'lost') throw no('bad_reason');
    if (o.value != null && cents(o.value!) == null) throw no('bad_amount');
    final closing = {'won', 'lost'}.contains(o.stage);
    return _keep(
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
        closedAt: closing ? (before?.closedAt ?? _now) : null,
        lostReason: o.lostReason,
        createdAt: o.createdAt ?? _now,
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
    occurredAt: a.occurredAt ?? _now,
    authorMemberId: a.authorMemberId ?? me,
    createdAt: a.createdAt ?? _now,
    pendingSync: true,
  );

  @override
  Future<List<OpsActivity>> activities() async => _reach('relationships', activityList);
  @override
  Future<String> saveActivity(OpsActivity a) async {
    _writes('relationships');
    return _keep(activityList, a.id, (id) => _activity(a, id), (x) => x.id);
  }

  @override
  Future<List<OpsCommsLog>> commsLog() async => _reach('relationships', logList);
  @override
  Future<String> saveCommsLog(OpsCommsLog l) async {
    _writes('relationships');
    return _keep(
      logList,
      l.id,
      (id) => OpsCommsLog(
        id: id,
        channel: l.channel,
        direction: l.direction,
        counterparty: l.counterparty,
        occurredAt: l.occurredAt ?? _now,
        summaryEn: l.summaryEn,
        summaryFr: l.summaryFr,
        loggedByMemberId: l.loggedByMemberId ?? me,
        createdAt: l.createdAt ?? _now,
        pendingSync: true,
      ),
      (x) => x.id,
    );
  }

  OpsCommsDraft _draft(OpsCommsDraft d, String id, {String? status, String? recordedAt}) =>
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
        createdAt: d.createdAt ?? _now,
        pendingSync: true,
      );

  @override
  Future<List<OpsCommsDraft>> commsDrafts() async => _reach('relationships', draftList);
  @override
  Future<String> saveCommsDraft(OpsCommsDraft d) async {
    _writes('relationships');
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
    return _keep(draftList, d.id, (id) => _draft(d, id), (x) => x.id);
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
    _writes('relationships');
    final at = draftList.indexWhere((x) => x.id == id);
    if (at < 0) throw no('not_found');
    final d = draftList[at];
    if ({'sent_recorded', 'dismissed'}.contains(d.status)) throw no('terminal_stage');
    draftList[at] = _draft(d, id, status: 'sent_recorded', recordedAt: _now);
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
      createdAt: t.createdAt ?? _now,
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
  Future<List<OpsTask>> tasks() async => _read.contains('work') ? _tasksAt(DateTime.now()) : [];
  @override
  Future<String> saveTask(OpsTask t) async {
    _writes('work');
    if (t.title.trim().isEmpty) throw no('blank_title');
    final before = taskList.where((x) => x.id == t.id).firstOrNull;
    if (before != null && !_open(before)) throw no('bad_status');
    if (before == null && !_open(t)) throw no('bad_status');
    if (t.recurrenceEvery != null && t.recurrenceEvery! < 1) throw no('bad_recurrence');
    return _keep(taskList, t.id, (id) => _task(t, id), (x) => x.id);
  }

  @override
  Future<void> setTaskStatus(String id, String status) async {
    _writes('work');
    final at = taskList.indexWhere((x) => x.id == id);
    if (at < 0) throw no('not_found');
    if (!_open(taskList[at])) throw no('bad_status');
    taskList[at] = _task(taskList[at], id, status: status);
  }

  OpsPlan _plan(OpsPlan p, String id, {String? status, String? activatedAt}) => OpsPlan(
    id: id,
    title: p.title.trim(),
    status: status ?? p.status,
    origin: p.origin,
    activatedAt: activatedAt ?? p.activatedAt,
    createdAt: p.createdAt ?? _now,
    pendingSync: true,
  );

  @override
  Future<List<OpsPlan>> plans() async => _reach('work', planList);
  @override
  Future<String> savePlan(OpsPlan p) async {
    _writes('work');
    if (p.title.trim().isEmpty) throw no('blank_title');
    final before = planList.where((x) => x.id == p.id).firstOrNull;
    if (before?.status == 'archived') throw no('bad_status');
    if (p.status == 'active' && before?.status != 'active') throw no('bad_status');
    return _keep(planList, p.id, (id) => _plan(p, id), (x) => x.id);
  }

  @override
  Future<List<String>> activatePlan(String id, String start) async {
    _writes('work');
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
            pendingSync: false,
          ),
        ),
      );
    }
    planList[at] = _plan(p, id, status: 'active', activatedAt: _now);
    return ids;
  }

  OpsPlanStep _step(OpsPlanStep s, String id, int position) => OpsPlanStep(
    id: id,
    planId: s.planId,
    position: position,
    title: s.title,
    offsetDays: s.offsetDays,
    defaultAssigneeMemberId: s.defaultAssigneeMemberId,
    createdAt: s.createdAt ?? _now,
    pendingSync: true,
  );

  @override
  Future<List<OpsPlanStep>> planSteps(String planId) async => [
    for (final s in _reach('work', stepList))
      if (s.planId == planId) s,
  ]..sort((a, b) => a.position.compareTo(b.position));

  @override
  Future<String> savePlanStep(OpsPlanStep s) async {
    _writes('work');
    if (s.title.trim().isEmpty) throw no('blank_title');
    if (s.offsetDays < 0 || s.offsetDays > 3650) throw no('bad_offset');
    final count = stepList.where((x) => x.planId == s.planId).length;
    final before = stepList.where((x) => x.id == s.id).firstOrNull;
    final position = before?.position ?? (s.position == 0 ? count + 1 : s.position);
    final id = _keep(stepList, s.id, (id) => _step(s, id, position), (x) => x.id);
    stepList.sort((a, b) => a.position.compareTo(b.position));
    return id;
  }

  @override
  Future<void> movePlanStep(String id, int position) async {
    _writes('work');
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
    _writes('work');
    if (w.title.trim().isEmpty) throw no('blank_title');
    if (w.recurrenceEvery != null && w.recurrenceEvery! < 1) throw no('bad_recurrence');
    return _keep(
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
        createdAt: w.createdAt ?? _now,
        pendingSync: true,
      ),
      (x) => x.id,
    );
  }

  @override
  Future<List<OpsWorkflowRun>> workflowRuns() async => _reach('work', runList);

  /// The server's `ops_start_workflow`, as the fake writes it.
  @override
  Future<String> startWorkflow(String workflowId, String? subjectType, String? subjectId) async {
    _writes('work');
    if (offline) throw _offlineFailure;
    final w = workflowList.where((x) => x.id == workflowId).firstOrNull;
    if (w == null) throw no('not_found');
    if (!w.active) throw no('workflow_paused');
    if (w.steps.isEmpty) throw no('no_steps');
    if ((subjectType == null) != (subjectId == null)) throw no('bad_subject');
    final run = _id();
    runList.insert(
      0,
      OpsWorkflowRun(
        id: run,
        workflowId: workflowId,
        firedAt: _now,
        status: 'done',
        subjectType: subjectType,
        subjectId: subjectId,
        createdBy: 'u-me',
      ),
    );
    for (final step in w.steps) {
      taskList.add(
        OpsTask(
          id: _id(),
          title: step,
          status: 'open',
          priority: 'normal',
          sourceType: 'workflow_run',
          sourceId: run,
          recurrenceUnit: '',
          overdue: false,
          createdAt: _now,
          pendingSync: false,
        ),
      );
    }
    return run;
  }

  @override
  Future<List<OpsApproval>> approvals() async =>
      _reach('work', approvalList)
        ..sort((a, b) => (a.status == 'pending' ? 0 : 1).compareTo(b.status == 'pending' ? 0 : 1));

  @override
  Future<String> requestApproval(String subjectType, String subjectId, String note) async {
    _writes('work');
    const subjects = {
      'crm_opportunities', 'comms_drafts', 'tasks', 'plans', 'workflows', 'documents', //
      'knowledge_entries', 'finance_movements', 'finance_deals', 'finance_commitments',
      'finance_capital_calls', 'finance_decisions', 'gov_records', 'gov_decisions', 'gov_filings',
    };
    if (!subjects.contains(subjectType)) throw no('bad_subject');
    final id = _id();
    approvalList.insert(
      0,
      OpsApproval(
        id: id,
        subjectType: subjectType,
        subjectId: subjectId,
        requestedByMemberId: me,
        status: 'pending',
        note: note,
        createdAt: _now,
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
      decidedAt: _now,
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
    createdAt: d.createdAt ?? _now,
    updatedAt: _now,
    pendingSync: true,
  );

  @override
  Future<List<OpsDocument>> documents() async => _reach('records', documentList);
  @override
  Future<String> saveDocument(OpsDocument d) async {
    _writes('records');
    if (d.title.trim().isEmpty) throw no('blank_title');
    if (!d.folderPath.startsWith('/')) throw no('bad_folder');
    final before = documentList.where((x) => x.id == d.id).firstOrNull;
    if (d.status == 'active' && before?.currentVersionId == null) throw no('no_version');
    if (before != null && before.status != 'draft' && d.status == 'draft') throw no('bad_status');
    return _keep(documentList, d.id, (id) => _document(d, id), (x) => x.id);
  }

  @override
  Future<List<OpsDocumentVersion>> documentVersions(String documentId) async => [
    for (final v in _reach('records', versionList))
      if (v.documentId == documentId) v,
  ];

  @override
  Future<String> addDocumentVersion(String documentId, String path, String content) async {
    _writes('records');
    final at = documentList.indexWhere((x) => x.id == documentId);
    if (at < 0) throw no('not_found');
    final n = versionList.where((v) => v.documentId == documentId).length + 1;
    final id = _id();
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
        createdAt: _now,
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
    _writes('records');
    if (linkList.any(
      (x) =>
          x.documentId == l.documentId && x.entityType == l.entityType && x.entityId == l.entityId,
    )) {
      throw no('duplicate');
    }
    return _keep(
      linkList,
      l.id,
      (id) => OpsDocumentLink(
        id: id,
        documentId: l.documentId,
        entityType: l.entityType,
        entityId: l.entityId,
        createdAt: _now,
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
        createdAt: k.createdAt ?? _now,
        updatedAt: _now,
        pendingSync: true,
      );

  @override
  Future<List<OpsKnowledgeEntry>> knowledge() async => _reach('records', knowledgeList);
  @override
  Future<String> saveKnowledge(OpsKnowledgeEntry k) async {
    _writes('records');
    if (k.title.trim().isEmpty) throw no('blank_title');
    return _keep(knowledgeList, k.id, (id) => _knowledge(k, id), (x) => x.id);
  }

  @override
  Future<void> markKnowledgeReviewed(String id) async {
    _writes('records');
    final at = knowledgeList.indexWhere((x) => x.id == id);
    if (at < 0) throw no('not_found');
    knowledgeList[at] = _knowledge(knowledgeList[at], id, reviewedAt: _now);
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
    return _keep(
      entityList,
      e.id,
      (id) => OpsEntity(
        id: id,
        legalName: e.legalName.trim(),
        legalForm: e.legalForm,
        jurisdiction: e.jurisdiction,
        parentEntityId: e.parentEntityId,
        ownershipPct: e.ownershipPct,
        createdAt: e.createdAt ?? _now,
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
    return _keep(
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
        createdAt: p.createdAt ?? _now,
        pendingSync: true,
      ),
      (x) => x.id,
    );
  }

  @override
  Future<List<OpsAccount>> accounts() async => _reach('finance', accountList);
  @override
  Future<String> saveAccount(OpsAccount a) async {
    _writes('finance');
    if (a.name.trim().isEmpty) throw no('blank_name');
    final currency = a.currency.trim().isEmpty ? 'CAD' : a.currency.trim().toUpperCase();
    final before = accountList.where((x) => x.id == a.id).firstOrNull;
    if (before != null &&
        before.currency != currency &&
        movementList.any((m) => m.accountId == a.id)) {
      throw no('currency_fixed');
    }
    return _keep(
      accountList,
      a.id,
      (id) => OpsAccount(
        id: id,
        entityId: a.entityId,
        name: a.name.trim(),
        kind: a.kind,
        currency: currency,
        institution: a.institution,
        createdAt: a.createdAt ?? _now,
        pendingSync: true,
      ),
      (x) => x.id,
    );
  }

  @override
  Future<List<OpsMovement>> movements() async => _reach('finance', movementList);
  @override
  Future<String> saveMovement(OpsMovement m) async {
    _writes('finance');
    final c = cents(m.amount);
    if (c == null || c == BigInt.zero) throw no('bad_amount');
    final account = accountList.where((a) => a.id == m.accountId).firstOrNull;
    if (account == null) throw no('no_account');
    return _keep(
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
        createdAt: m.createdAt ?? _now,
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
    _writes('finance');
    for (final v in [h.cost, h.value]) {
      if (v != null && cents(v) == null) throw no('bad_amount');
    }
    return _keep(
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
        createdAt: h.createdAt ?? _now,
        pendingSync: true,
      ),
      (x) => x.id,
    );
  }

  @override
  Future<List<OpsDeal>> deals() async => _reach('finance', dealList);
  @override
  Future<String> saveDeal(OpsDeal d) async {
    _writes('finance');
    if (d.title.trim().isEmpty) throw no('blank_title');
    final before = dealList.where((x) => x.id == d.id).firstOrNull;
    if (before != null && {'closed', 'passed'}.contains(before.stage) && d.stage != before.stage) {
      throw no('terminal_stage');
    }
    if (d.value != null && cents(d.value!) == null) throw no('bad_amount');
    return _keep(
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
        createdAt: d.createdAt ?? _now,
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
    _writes('finance');
    if (c.partyId.isEmpty) throw no('no_party');
    final committed = cents(c.committed);
    if (committed == null || committed.isNegative) throw no('bad_amount');
    if (committed < _called(c.id)) throw no('over_committed');
    return _keep(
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
        createdAt: c.createdAt ?? _now,
        pendingSync: true,
      ),
      (x) => x.id,
    );
  }

  @override
  Future<List<OpsCapitalCall>> capitalCalls() async => _reach('finance', callList);
  @override
  Future<String> saveCapitalCall(OpsCapitalCall c) async {
    _writes('finance');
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
    return _keep(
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
        createdAt: c.createdAt ?? _now,
        pendingSync: true,
      ),
      (x) => x.id,
    );
  }

  @override
  Future<List<OpsFinanceDecision>> financeDecisions() async => _reach('finance', journalList);
  @override
  Future<String> saveFinanceDecision(OpsFinanceDecision d) async {
    _writes('finance');
    if (d.title.trim().isEmpty) throw no('blank_title');
    return _keep(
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
        createdAt: d.createdAt ?? _now,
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
    _writes('governance');
    if (r.title.trim().isEmpty) throw no('blank_title');
    final before = govRecordList.where((x) => x.id == r.id).firstOrNull;
    if (before != null && before.status != 'draft' && r.status == 'draft') throw no('bad_status');
    return _keep(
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
        createdAt: r.createdAt ?? _now,
        pendingSync: true,
      ),
      (x) => x.id,
    );
  }

  @override
  Future<List<OpsGovDecision>> govDecisions() async => _reach('governance', govDecisionList);
  @override
  Future<String> saveGovDecision(OpsGovDecision d) async {
    _writes('governance');
    if (d.title.trim().isEmpty) throw no('blank_title');
    return _keep(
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
        createdAt: d.createdAt ?? _now,
        pendingSync: true,
      ),
      (x) => x.id,
    );
  }

  @override
  Future<List<OpsOfficer>> officers() async => _reach('governance', officerList);
  @override
  Future<String> saveOfficer(OpsOfficer o) async {
    _writes('governance');
    if (o.partyId.isEmpty) throw no('no_party');
    if (o.appointedAt != null &&
        o.resignedAt != null &&
        o.resignedAt!.compareTo(o.appointedAt!) < 0) {
      throw no('ends_before_start');
    }
    return _keep(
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
        createdAt: o.createdAt ?? _now,
        pendingSync: true,
      ),
      (x) => x.id,
    );
  }

  @override
  Future<List<OpsShareholder>> shareholders() async => _reach('governance', shareholderList);
  @override
  Future<String> saveShareholder(OpsShareholder h) async {
    _writes('governance');
    if (h.partyId.isEmpty) throw no('no_party');
    if (double.tryParse(h.shareCount) == null) throw no('bad_number');
    return _keep(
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
        createdAt: h.createdAt ?? _now,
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
    createdAt: f.createdAt ?? _now,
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
    _writes('governance');
    if (f.kind.trim().isEmpty) throw no('blank_title');
    if (f.dueAt.length != 10) throw no('bad_date');
    final before = filingList.where((x) => x.id == f.id).firstOrNull;
    if (before?.status == 'filed') throw no('already_filed');
    // Only the sweep moves a held one by date; a new one is upcoming.
    final status = before?.status ?? (f.status.isEmpty ? 'upcoming' : f.status);
    if (status != (before?.status ?? 'upcoming') || (f.status.isNotEmpty && f.status != status)) {
      throw no('filing_status_by_sweep');
    }
    return _keep(filingList, f.id, (id) => _filing(f, id, status: status), (x) => x.id);
  }

  @override
  Future<void> unfileFiling(String id) async {
    _writes('governance');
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
    _writes('governance');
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
      readAt: _now,
      createdAt: n.createdAt,
      pendingSync: true,
    );
  }

  @override
  Future<List<OpsAuditEvent>> auditEvents() async => _manages ? List.of(auditList) : [];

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
      for (final t in _read.contains('work') ? _tasksAt(at) : <OpsTask>[])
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
              _written.contains('work') &&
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
    if (offline) throw _offlineFailure;
    return const SyncResult(pushed: 0, rejected: 0, accounts: 0, events: 0);
  }

  // ------------------------------------------------------------ Helm

  static Failure rejected(String code) => Failure(kind: FailureKind.rejected, code: code);

  void _online() {
    if (offline) throw _offlineFailure;
  }

  OpsHelmReply? _crisisReply(String text, String? threadId) {
    final history = [
      for (final m in threads[threadId]?.messages ?? const <OpsHelmMessage>[])
        if (m.role == 'user') m.content,
    ];
    for (final t in [text, ...history.reversed.take(3)]) {
      final c = _crisis(t);
      if (c.self || c.others) {
        return OpsHelmReply(
          kind: 'crisis',
          reply: c.others && !c.self ? 'FIXED: call 911. 9-8-8 answers.' : 'FIXED: 9-8-8 answers.',
          others: c.others && !c.self,
          outcomes: const [],
          sources: const [],
          suggests: const [],
        );
      }
    }
    return null;
  }

  OpsHelmMessage _msg(String role, String content, {String? id, List<OpsHelmOutcome>? outcomes}) =>
      OpsHelmMessage(
        role: role,
        content: content,
        at: _now,
        messageId: id,
        outcomes: outcomes ?? const [],
        sources: role == 'assistant'
            ? const [
                OpsHelmSource(
                  kind: 'record',
                  toolId: '',
                  count: 0,
                  table: 'crm_companies',
                  id: 'co-1',
                  label: 'Birch Supply',
                ),
                OpsHelmSource(
                  kind: 'read',
                  toolId: 'work.tasks',
                  count: 3,
                  table: '',
                  id: '',
                  label: '',
                ),
              ]
            : const [],
      );

  @override
  Future<String> helmBrain() async => brain;
  @override
  Future<void> setHelmBrain(String b) async {
    if (b == 'own' && ownModel == null) throw rejected('no_own_model');
    brain = b;
  }

  @override
  Future<OpsOwnModel?> helmOwnModel() async => ownModel;
  @override
  Future<void> setHelmOwnModel(String url, String model, String? key) async {
    if (!url.startsWith('https://') && !url.startsWith('http://192.168.')) {
      throw rejected('not_private');
    }
    ownModel = OpsOwnModel(
      url: url,
      model: model,
      hasKey: key != null,
      cloud: url.startsWith('https://'),
    );
  }

  @override
  Future<void> clearHelmOwnModel() async {
    ownModel = null;
    if (brain == 'own') brain = 'dutiva';
  }

  @override
  Future<List<String>> helmOwnProbe(String url, String? key) async => ['llama3.2'];

  @override
  Future<OpsHelmTools> helmTools() async {
    _online();
    final tier = switch (role) {
      'viewer' => 'viewer',
      'consultant' => 'consultant',
      'owner' || 'admin' => 'governing',
      _ => 'member',
    };
    return OpsHelmTools(
      role: role,
      tier: tier,
      tools: [
        const OpsHelmTool(id: 'work.tasks', risk: 'read', module: 'work'),
        if (tier != 'viewer') const OpsHelmTool(id: 'plans.draft', risk: 'draft', module: 'work'),
        if (tier == 'member' || tier == 'governing')
          const OpsHelmTool(id: 'tasks.create', risk: 'commit', module: 'work'),
      ],
    );
  }

  List<OpsHelmThread> get _threadList => [
    for (final t in threads.values)
      OpsHelmThread(id: t.id, title: t.title, updatedAt: t.updatedAt, local: t.local),
  ];

  @override
  Future<List<OpsHelmThread>> helmThreads() async => _threadList;
  @override
  Future<List<OpsHelmThread>> helmRefreshThreads() async {
    _online();
    helmAsked.add('chat_threads');
    return _threadList;
  }

  List<OpsHelmMessage> _withStatus(FakeThread t) => [
    for (final m in t.messages)
      OpsHelmMessage(
        role: m.role,
        content: m.content,
        at: m.at,
        messageId: m.messageId,
        sources: m.sources,
        feedback: m.feedback,
        outcomes: [
          for (final o in m.outcomes)
            if (proposalList.where((p) => p.id == o.proposalId).firstOrNull case final p?)
              OpsHelmOutcome(
                kind: o.kind,
                toolId: o.toolId,
                ok: o.ok,
                summaryEn: o.summaryEn,
                summaryFr: o.summaryFr,
                proposalId: o.proposalId,
                status: p.status,
                error: p.error,
                undone: o.undone,
              )
            else
              o,
        ],
      ),
  ];

  @override
  Future<List<OpsHelmMessage>> helmMessages(String threadId) async {
    final t = threads[threadId];
    if (t == null) throw rejected('thread_not_found');
    return _withStatus(t);
  }

  @override
  Future<List<OpsHelmMessage>> helmHistory(String threadId) async {
    _online();
    helmAsked.add('chat_history');
    return helmMessages(threadId);
  }

  @override
  Future<OpsHelmReply> helmSend(
    String? threadId,
    String text,
    String lang, [
    List<OpsAttachment> files = const [],
  ]) async {
    if (text.trim().isEmpty && files.isEmpty) throw rejected('empty_message');
    if (_crisisReply(text, threadId) case final c?) return c;
    if (brain == 'device') throw rejected('use_device');
    if (brain == 'own') {
      if (files.any((f) => !f.name.endsWith('.txt'))) throw rejected('image_dutiva_only');
      return helmLocalAnswer(threadId, text, 'My own model says: start with the lease.', [
        for (final f in files) f.name,
      ]);
    }
    _online();
    helmAsked.add('chat');
    attached.add([for (final f in files) f.name]);
    final t = threadId == null
        ? (threads['t-${threads.length + 1}'] = FakeThread(
            't-${threads.length + 1}',
            text.length > 80 ? text.substring(0, 80) : text,
          ))
        : threads[threadId]!;
    final outcomes = [
      for (final o in nextOutcomes)
        if (o.kind == 'proposal')
          () {
            final id = 'p-${proposalList.length + 1}';
            proposalList.add(
              OpsHelmProposal(
                id: id,
                memberId: me,
                toolId: o.toolId,
                summaryEn: o.summaryEn,
                summaryFr: o.summaryFr,
                status: 'proposed',
                origin: 'chat',
                createdAt: _now,
                mayConfirm: !{'viewer', 'consultant'}.contains(role),
                mayDismiss: true,
              ),
            );
            return OpsHelmOutcome(
              kind: 'proposal',
              toolId: o.toolId,
              ok: true,
              summaryEn: o.summaryEn,
              summaryFr: o.summaryFr,
              proposalId: id,
              status: 'proposed',
              undone: false,
            );
          }()
        else if (o.kind == 'draft')
          () {
            final id = _keep(
              draftList,
              '',
              (id) => OpsCommsDraft(
                id: id,
                channel: 'email',
                subject: o.summaryEn,
                bodyEn: 'Thank you.',
                bodyFr: 'Merci.',
                toAddress: '',
                status: 'draft',
                authorMemberId: me,
                origin: 'helm',
                createdAt: _now,
                pendingSync: false,
              ),
              (x) => x.id,
            );
            return OpsHelmOutcome(
              kind: 'draft',
              toolId: o.toolId,
              ok: true,
              summaryEn: o.summaryEn,
              summaryFr: o.summaryFr,
              refTable: 'comms_drafts',
              refId: id,
              status: '',
              undone: false,
            );
          }()
        else
          o,
    ];
    nextOutcomes = const [];
    final n = t.messages.length;
    final words = [for (final f in files) '[${f.name}]', if (text.isNotEmpty) text].join('\n');
    t.messages
      ..add(_msg('user', words, id: 'u-$n'))
      ..add(_msg('assistant', 'Here is what I found.', id: 'a-$n', outcomes: outcomes));
    return OpsHelmReply(
      kind: 'reply',
      threadId: t.id,
      reply: 'Here is what I found.',
      others: false,
      messageId: 'a-$n',
      outcomes: outcomes,
      sources: const [],
      suggests: const ['Show the pipeline'],
    );
  }

  @override
  Future<OpsHelmReply> helmRegenerate(String threadId, String lang) async {
    _online();
    helmAsked.add('chat_regenerate');
    final t = threads[threadId]!;
    final i = t.messages.lastIndexWhere((m) => m.role == 'assistant');
    t.messages[i] = _msg('assistant', 'A fresh answer.', id: 'a-r$i');
    return OpsHelmReply(
      kind: 'reply',
      threadId: threadId,
      reply: 'A fresh answer.',
      others: false,
      messageId: 'a-r$i',
      outcomes: const [],
      sources: const [],
      suggests: const [],
    );
  }

  @override
  Future<int> helmUndo(String threadId, String messageId) async {
    _online();
    helmAsked.add('chat_undo');
    final t = threads[threadId]!;
    final i = t.messages.indexWhere((m) => m.messageId == messageId);
    final m = t.messages[i];
    var n = 0;
    final outcomes = [
      for (final o in m.outcomes)
        if (o.kind == 'draft' && !o.undone)
          () {
            n++;
            final at = draftList.indexWhere((d) => d.id == o.refId);
            if (at >= 0) draftList[at] = _draft(draftList[at], o.refId!, status: 'dismissed');
            return OpsHelmOutcome(
              kind: o.kind,
              toolId: o.toolId,
              ok: o.ok,
              summaryEn: o.summaryEn,
              summaryFr: o.summaryFr,
              refTable: o.refTable,
              refId: o.refId,
              status: o.status,
              undone: true,
            );
          }()
        else
          o,
    ];
    if (n == 0) throw rejected('not_undoable');
    t.messages[i] = OpsHelmMessage(
      role: m.role,
      content: m.content,
      at: m.at,
      messageId: m.messageId,
      outcomes: outcomes,
      sources: m.sources,
      feedback: m.feedback,
    );
    return n;
  }

  @override
  Future<void> helmFeedback(String threadId, String messageId, int rating) async {
    _online();
    helmAsked.add('chat_feedback');
    final t = threads[threadId]!;
    final i = t.messages.indexWhere((m) => m.messageId == messageId);
    final m = t.messages[i];
    t.messages[i] = OpsHelmMessage(
      role: m.role,
      content: m.content,
      at: m.at,
      messageId: m.messageId,
      outcomes: m.outcomes,
      sources: m.sources,
      feedback: rating == 0 ? null : rating,
    );
  }

  @override
  Future<void> helmRenameThread(String threadId, String title) async {
    if (!threadId.startsWith('local-')) _online();
    threads[threadId]!.title = title.trim();
  }

  @override
  Future<void> helmClearThread(String threadId) async {
    if (!threadId.startsWith('local-')) _online();
    threads[threadId]!.messages.clear();
  }

  @override
  Future<void> helmDeleteThread(String threadId) async {
    if (!threadId.startsWith('local-')) _online();
    threads.remove(threadId);
  }

  @override
  Future<OpsHelmTurn> helmLocalTurn(
    String? threadId,
    String text,
    String lang, [
    List<OpsAttachment> files = const [],
  ]) async {
    if (_crisisReply(text, threadId) case final c?) {
      return OpsHelmTurn(kind: 'crisis', others: c.others, crisisReply: c.reply, lines: const []);
    }
    if (files.any((f) => !f.name.endsWith('.txt'))) throw rejected('image_dutiva_only');
    return OpsHelmTurn(
      kind: 'turn',
      others: false,
      lines: [
        OpsChatLine(role: 'system', content: lang == 'fr' ? 'Vous êtes Helm.' : 'You are Helm.'),
        for (final m in threads[threadId]?.messages ?? const <OpsHelmMessage>[])
          OpsChatLine(role: m.role, content: m.content),
        OpsChatLine(role: 'user', content: text),
      ],
    );
  }

  @override
  Future<OpsHelmReply> helmLocalAnswer(
    String? threadId,
    String text,
    String reply, [
    List<String> fileNames = const [],
  ]) async {
    final t = threadId == null
        ? (threads['local-${threads.length + 1}'] = FakeThread(
            'local-${threads.length + 1}',
            text,
            local: true,
          ))
        : threads[threadId]!;
    final words = [for (final f in fileNames) '[$f]', if (text.isNotEmpty) text].join('\n');
    t.messages
      ..add(OpsHelmMessage(role: 'user', content: words, outcomes: const [], sources: const []))
      ..add(
        OpsHelmMessage(role: 'assistant', content: reply, outcomes: const [], sources: const []),
      );
    return OpsHelmReply(
      kind: 'reply',
      threadId: t.id,
      reply: reply,
      others: false,
      outcomes: const [],
      sources: const [],
      suggests: const [],
    );
  }

  @override
  Future<List<OpsHelmProposal>> helmInbox() async => [
    for (final p in proposalList)
      if (p.status == 'proposed' && !expired && !closing) p,
  ];

  OpsHelmProposal _settled(OpsHelmProposal p, String status, String? error) => OpsHelmProposal(
    id: p.id,
    memberId: p.memberId,
    toolId: p.toolId,
    summaryEn: p.summaryEn,
    summaryFr: p.summaryFr,
    status: status,
    origin: p.origin,
    createdAt: p.createdAt,
    decidedAt: _now,
    error: error,
    mayConfirm: p.mayConfirm,
    mayDismiss: p.mayDismiss,
  );

  @override
  Future<OpsHelmSettled> helmConfirm(String proposalId) async {
    if ({'viewer', 'consultant'}.contains(role)) throw rejected('not_in_tier');
    _online();
    helmAsked.add('confirm-proposal');
    final at = proposalList.indexWhere((p) => p.id == proposalId);
    if (at < 0) throw rejected('not_found');
    final p = proposalList[at];
    if (p.status != 'proposed') throw rejected('not_pending');
    final fail = failNext;
    failNext = null;
    if (fail != null) {
      proposalList[at] = _settled(p, 'failed', fail);
      return OpsHelmSettled(proposalId: p.id, status: 'failed', error: fail);
    }
    proposalList[at] = _settled(p, 'executed', null);
    // The tool ran on the server, under the confirmer's session.
    taskList.add(
      OpsTask(
        id: _id(),
        title: p.summaryEn,
        status: 'open',
        priority: 'normal',
        recurrenceUnit: '',
        overdue: false,
        createdAt: _now,
        pendingSync: false,
      ),
    );
    return OpsHelmSettled(proposalId: p.id, status: 'executed');
  }

  @override
  Future<OpsHelmSettled> helmDismiss(String proposalId) async {
    _online();
    helmAsked.add('dismiss-proposal');
    final at = proposalList.indexWhere((p) => p.id == proposalId);
    if (at < 0) throw rejected('not_found');
    final p = proposalList[at];
    if (!p.mayDismiss) throw rejected('not_allowed');
    if (p.status != 'proposed') throw rejected('not_pending');
    proposalList[at] = _settled(p, 'dismissed', null);
    return OpsHelmSettled(proposalId: p.id, status: 'dismissed');
  }

  OpsHelmDraft? _crisisDraft(String text) {
    final c = _crisis(text);
    if (!c.self && !c.others) return null;
    return OpsHelmDraft(
      kind: 'crisis',
      title: '',
      bodyEn: '',
      bodyFr: '',
      toAddress: '',
      channel: '',
      steps: const [],
      crisisReply: 'FIXED: 9-8-8 answers.',
      others: c.others && !c.self,
    );
  }

  @override
  Future<OpsHelmDraft> helmDraftComms(
    String purpose,
    String? contactId,
    String? to,
    String lang,
  ) async {
    if (purpose.trim().isEmpty) throw rejected('purpose_required');
    if (_crisisDraft(purpose) case final c?) return c;
    _writes('relationships');
    _online();
    helmAsked.add('draft-comms');
    final id = _keep(
      draftList,
      '',
      (id) => OpsCommsDraft(
        id: id,
        channel: 'email',
        subject: lang == 'fr' ? 'Merci' : 'Thank you',
        bodyEn: 'Thank you for the meeting.',
        bodyFr: 'Merci pour la rencontre.',
        toAddress: to ?? '',
        status: 'draft',
        authorMemberId: me,
        origin: 'helm',
        createdAt: _now,
        pendingSync: false,
      ),
      (x) => x.id,
    );
    return OpsHelmDraft(
      kind: 'comms',
      id: id,
      title: 'Thank you',
      bodyEn: 'Thank you for the meeting.',
      bodyFr: 'Merci pour la rencontre.',
      toAddress: to ?? '',
      channel: 'email',
      mailto: 'mailto:${to ?? ''}?subject=Thank%20you',
      steps: const [],
      others: false,
    );
  }

  @override
  Future<OpsHelmDraft> helmDraftDocument(
    String title,
    String brief,
    String? documentKind,
    String lang,
  ) async {
    if (title.trim().isEmpty || brief.trim().isEmpty) throw rejected('title_and_brief_required');
    if (_crisisDraft('$title\n$brief') case final c?) return c;
    _writes('records');
    _online();
    helmAsked.add('draft-document');
    final id = _keep(
      documentList,
      '',
      (id) => OpsDocument(
        id: id,
        title: title.trim(),
        folderPath: '/',
        tags: const [],
        kind: documentKind ?? 'other',
        status: 'draft',
        createdAt: _now,
        pendingSync: false,
      ),
      (x) => x.id,
    );
    return OpsHelmDraft(
      kind: 'document',
      id: id,
      title: title.trim(),
      bodyEn: 'Welcome.',
      bodyFr: '',
      toAddress: '',
      channel: '',
      steps: const [],
      others: false,
    );
  }

  @override
  Future<OpsHelmDraft> helmDraftPlan(String goal, String lang) async {
    if (goal.trim().isEmpty) throw rejected('goal_required');
    if (_crisisDraft(goal) case final c?) return c;
    _writes('work');
    _online();
    helmAsked.add('draft-plan');
    final id = _keep(
      planList,
      '',
      (id) => OpsPlan(
        id: id,
        title: 'Open the office',
        status: 'proposed',
        origin: 'helm',
        createdAt: _now,
        pendingSync: false,
      ),
      (x) => x.id,
    );
    for (final (i, (t, d)) in [('Sign the lease', 0), ('Hire a lead', 14)].indexed) {
      stepList.add(
        OpsPlanStep(
          id: _id(),
          planId: id,
          position: i + 1,
          title: t,
          offsetDays: d,
          pendingSync: false,
        ),
      );
    }
    return OpsHelmDraft(
      kind: 'plan',
      id: id,
      title: 'Open the office',
      bodyEn: '',
      bodyFr: '',
      toAddress: '',
      channel: '',
      steps: const [
        OpsHelmPlanStep(title: 'Sign the lease', offsetDays: 0),
        OpsHelmPlanStep(title: 'Hire a lead', offsetDays: 14),
      ],
      others: false,
    );
  }

  @override
  Future<List<OpsHelmMemory>> helmReviewMemories(String threadId, String lang) async {
    if (role == 'viewer') throw rejected('not_in_tier');
    _online();
    helmAsked.add('review-memories');
    return const [
      OpsHelmMemory(
        id: 'mem-1',
        kind: 'preference',
        key: 'Meetings',
        value: 'Mornings',
        scope: 'mine',
      ),
    ];
  }

  @override
  Future<void> helmKeepMemory(String id) async {
    _online();
    keptMemories.add(id);
  }

  @override
  Future<void> helmForgetMemory(String id) async {
    _online();
    forgottenMemories.add(id);
  }

  @override
  Future<OpsHelmSummary> helmSummary(String scope, String lang) async {
    _online();
    helmAsked.add('summary');
    return OpsHelmSummary(
      scope: scope,
      stats: '{"open_tasks": 2}',
      intro: lang == 'fr' ? 'Deux tâches sont ouvertes.' : 'Two tasks are open.',
      source: 'lines',
    );
  }

  @override
  Future<OpsDoor> closeOrganization(String confirmName) async {
    if (role != 'owner') throw no('not_allowed');
    if (closing) throw no('already_closing');
    if (confirmName.trim().toLowerCase() != (organization ?? '').toLowerCase()) {
      throw no('wrong_name');
    }
    _online();
    closing = true;
    purgeAfter = '2026-12-23T12:00:00Z';
    return _door;
  }

  @override
  Future<OpsDoor> cancelCloseOrganization() async {
    if (role != 'owner') throw no('not_allowed');
    if (!closing) throw no('not_closing');
    _online();
    closing = false;
    purgeAfter = null;
    return _door;
  }

  @override
  Future<List<String>> deleteAccount() async {
    _online();
    if (lastOwnerOnDelete) throw no('last_owner');
    accountDeleted = true;
    await signOut();
    return const [];
  }

  @override
  Future<List<OpsMembership>> deleteAccountBlockers() async =>
      lastOwnerOnDelete ? [?_membership] : const [];
}
