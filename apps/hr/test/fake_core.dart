// An in-memory stand-in for the core, so every screen runs without the
// native library. The rules themselves are tested in Rust (`hr.rs`,
// `hr_access.rs`, `hr_work.rs`); this answers what the widget tests type,
// keeps records like the core's copy (pending until a sync), refuses what
// the core refuses by the same codes, and records what it was asked.

import 'dart:convert';
import 'dart:typed_data';

import 'package:dutiva_assistant/stand_in.dart';
import 'package:dutiva_device_ai/dutiva_device_ai.dart' as ai;
import 'package:dutiva_hr/core_port.dart';
import 'package:dutiva_hr/device_model.dart';

/// A device whose model answers at once, or has none.
class FakeDeviceModels implements DeviceModels {
  FakeDeviceModels({this.hasModel = true});
  bool hasModel;
  final asked = <List<HrChatLine>>[];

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
  Future<String> answer(List<HrChatLine> lines, {required String lang}) =>
      stream(lines, lang: lang).join();

  @override
  Stream<String> stream(List<HrChatLine> lines, {required String lang}) async* {
    models.asked.add(lines);
    yield 'Write it down, ';
    yield 'dated, and keep a copy.';
  }
}

class FakeCore implements CorePort {
  FakeCore({this.signedIn, this.organization, this.role = 'owner', this.offline = false});

  final asked = <String>[];

  /// The signed-in email, if any.
  String? signedIn;

  /// The member's organization's name, once they have one.
  String? organization;
  String role;
  bool offline;

  /// What `create_organization` answers: null to create, else the
  /// rejection code (`waitlist`, `capacity_reached`).
  String? createRefusal;

  final _tasks = <String, HrTask>{};
  final _policies = <String, HrPolicy>{};
  final _findings = <String, HrFinding>{};
  final _obligations = <String, HrObligation>{};

  /// The member's notifications; tests seed them.
  final notes = <HrNotification>[];

  /// What the core's score says; tests set it (the formula is the
  /// core's, tested in Rust).
  HrScore score = const HrScore(capped: false, openCritical: 0, components: []);
  final _people = <String, HrPerson>{};
  final _cases = <String, HrCase>{};
  final _notes = <HrCaseNote>[];
  var _ids = 0;

  String _id() => 'id-${++_ids}';

  HrMembership? get _membership => organization == null
      ? null
      : HrMembership(
          organizationId: 'org-1',
          organizationName: organization!,
          role: role,
          grantedModules: const [],
          accessExpiresAt: null,
          writes: role == 'owner' || role == 'admin',
          modules: const ['advisor', 'employees', 'cases'],
        );

  void _writer() {
    if (!(_membership?.writes ?? false)) {
      throw const Failure(kind: FailureKind.invalidHr, code: 'not_allowed');
    }
  }

  @override
  HrTerminationPay? terminationPay(Jurisdiction j, int completedMonths, String annualSalary) {
    asked.add('notice ${j.code} $completedMonths $annualSalary');
    if (annualSalary.trim().isEmpty || annualSalary.contains('-')) {
      throw const Failure(kind: FailureKind.invalidAmount, code: '');
    }
    if (j != Jurisdiction.ontario) return null;
    return switch (completedMonths) {
      72 => const HrTerminationPay(weeks: 6, weeklyWage: '1200.00', pay: '7200.00'),
      6 => const HrTerminationPay(weeks: 1, weeklyWage: '1200.00', pay: '1200.00'),
      _ => const HrTerminationPay(weeks: 0, weeklyWage: '1200.00', pay: '0.00'),
    };
  }

  @override
  HrOvertimePay? overtimePay(Jurisdiction j, String hoursWorked, String hourlyRate) {
    asked.add('overtime ${j.code} $hoursWorked $hourlyRate');
    if (hourlyRate.trim().isEmpty || hoursWorked.trim().isEmpty) {
      throw const Failure(kind: FailureKind.invalidAmount, code: '');
    }
    if (j != Jurisdiction.ontario) return null;
    return const HrOvertimePay(hours: '6', threshold: '44', rate: '33.00', pay: '198.00');
  }

  @override
  Future<String?> signedInEmail() async => signedIn;

  @override
  Future<void> requestCode(String email) async {
    asked.add('code $email');
    if (offline) throw const Failure(kind: FailureKind.offline, code: '');
  }

  @override
  Future<void> verifyCode(String email, String code) async {
    asked.add('verify $email $code');
    if (code != '123456') throw const Failure(kind: FailureKind.rejected, code: 'otp_expired');
    signedIn = email;
  }

  @override
  Future<void> signOut() async {
    asked.add('sign out');
    signedIn = null;
    organization = null;
    _people.clear();
    _cases.clear();
    _notes.clear();
  }

  @override
  Future<HrDoor> door() async {
    asked.add('door');
    final m = _membership;
    return HrDoor(needsOrganization: m == null, memberships: [?m]);
  }

  @override
  Future<HrDoor> createOrganization(String name, String? legalName) async {
    asked.add('create $name');
    if (name.trim().isEmpty) throw const Failure(kind: FailureKind.invalidHr, code: 'blank_name');
    if (createRefusal case final code?) throw Failure(kind: FailureKind.rejected, code: code);
    organization = name.trim();
    role = 'owner';
    return door();
  }

  @override
  Future<List<HrMembership>> memberships() async => [?_membership];

  @override
  Future<HrMembership?> activeMembership() async => _membership;

  @override
  Future<void> setActiveOrganization(String organizationId) async {}

  // An organization's own deletion: the server's rules, as far as the
  // screens reach them.
  final closed = <HrClosingOrganization>[];

  /// The server's next refusal of a deletion (`billing_active`…).
  String? closeRefusal;

  @override
  Future<HrDoor> closeOrganization(String confirmName) async {
    asked.add('close $confirmName');
    if (offline) throw const Failure(kind: FailureKind.offline, code: '');
    final m = _membership;
    if (m == null || role != 'owner') {
      throw const Failure(kind: FailureKind.invalidHr, code: 'not_allowed');
    }
    if (confirmName.trim().toLowerCase() != m.organizationName.toLowerCase()) {
      throw const Failure(kind: FailureKind.invalidHr, code: 'wrong_name');
    }
    if (closeRefusal case final code?) {
      closeRefusal = null;
      throw Failure(kind: FailureKind.invalidHr, code: code);
    }
    closed.add(
      HrClosingOrganization(
        organizationId: m.organizationId,
        name: m.organizationName,
        requestedAt: '2026-11-23T12:00:00+00:00',
        purgeAfter: '2026-12-23T12:00:00+00:00',
      ),
    );
    organization = null;
    _people.clear();
    _cases.clear();
    return door();
  }

  @override
  Future<List<HrClosingOrganization>> closingOrganizations() async {
    if (offline) throw const Failure(kind: FailureKind.offline, code: '');
    return List.of(closed);
  }

  @override
  Future<HrDoor> keepOrganization(String organizationId) async {
    asked.add('keep $organizationId');
    final at = closed.indexWhere((o) => o.organizationId == organizationId);
    if (at < 0) throw const Failure(kind: FailureKind.invalidHr, code: 'not_requested');
    organization = closed.removeAt(at).name;
    role = 'owner';
    return door();
  }

  @override
  Future<List<HrPerson>> people() async =>
      _people.values.toList()..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));

  // As the core's: anyone else still employed, never someone who reports
  // to them, the current manager kept.
  @override
  Future<List<HrPerson>> managerChoices(String personId) async {
    bool reports(String who) {
      String? at = who;
      for (var i = 0; i <= _people.length; i++) {
        at = _people[at]?.managerId;
        if (at == null) return false;
        if (at == personId) return true;
      }
      return false;
    }

    final current = _people[personId]?.managerId;
    return [
      for (final p in await people())
        if (p.id != personId && (p.status != 'terminated' || p.id == current) && !reports(p.id)) p,
    ];
  }

  @override
  Future<String> savePerson(HrPerson person) async {
    _writer();
    if (person.name.trim().isEmpty) {
      throw const Failure(kind: FailureKind.invalidHr, code: 'blank_name');
    }
    final id = person.id.isEmpty ? _id() : person.id;
    if (person.managerId case final boss?) {
      if (!(await managerChoices(id)).any((m) => m.id == boss)) {
        throw const Failure(kind: FailureKind.invalidHr, code: 'bad_manager');
      }
    }
    asked.add('save person ${person.name.trim()}');
    _people[id] = HrPerson(
      id: id,
      name: person.name.trim(),
      title: person.title,
      email: person.email,
      phone: person.phone,
      department: person.department,
      employmentType: person.employmentType,
      jurisdiction: person.jurisdiction,
      startDate: person.startDate,
      probationEndDate: person.probationEndDate,
      terminationDate: person.terminationDate,
      status: person.status,
      managerId: person.managerId,
      createdAt: person.createdAt ?? '2026-11-22T12:00:00Z',
      pendingSync: true,
    );
    return id;
  }

  @override
  Future<List<HrCase>> cases() async => _cases.values.toList();

  @override
  Future<String> saveCase(HrCase c) async {
    _writer();
    if (c.title.trim().isEmpty) {
      throw const Failure(kind: FailureKind.invalidHr, code: 'blank_title');
    }
    final id = c.id.isEmpty ? _id() : c.id;
    asked.add('save case ${c.title.trim()}');
    _cases[id] = HrCase(
      id: id,
      title: c.title.trim(),
      caseType: c.caseType,
      employeeId: c.employeeId,
      jurisdiction: c.jurisdiction,
      status: c.status,
      dueDate: c.dueDate,
      createdAt: c.createdAt ?? '2026-11-22T12:00:00Z',
      pendingSync: true,
    );
    return id;
  }

  @override
  Future<List<HrCaseNote>> caseNotes(String caseId) async =>
      _notes.where((n) => n.caseId == caseId).toList();

  @override
  Future<String> addCaseNote(String caseId, String body) async {
    _writer();
    if (body.trim().isEmpty) throw const Failure(kind: FailureKind.invalidHr, code: 'blank_note');
    final id = _id();
    _notes.add(
      HrCaseNote(
        id: id,
        caseId: caseId,
        body: body.trim(),
        createdAt: '2026-11-22T12:00:00Z',
        pendingSync: true,
      ),
    );
    return id;
  }

  void _member() {
    if (_membership == null) {
      throw const Failure(kind: FailureKind.invalidHr, code: 'not_allowed');
    }
  }

  @override
  Future<List<HrTask>> tasks() async => _tasks.values.toList();

  @override
  Future<String> saveTask(HrTask t) async {
    // Any member writes tasks (is_org_member).
    _member();
    if (t.title.trim().isEmpty) {
      throw const Failure(kind: FailureKind.invalidHr, code: 'blank_title');
    }
    final id = t.id.isEmpty ? _id() : t.id;
    asked.add('save task ${t.title.trim()} ${t.status}');
    _tasks[id] = HrTask(
      id: id,
      title: t.title.trim(),
      description: t.description,
      category: t.category,
      priority: t.priority,
      status: t.status,
      dueDate: t.dueDate,
      completedAt: t.status == 'completed' ? '2026-11-22T12:00:00Z' : null,
      linkedKind: t.linkedKind,
      createdAt: t.createdAt ?? '2026-11-22T12:00:00Z',
      pendingSync: true,
    );
    return id;
  }

  @override
  Future<List<HrPolicy>> policies() async => _policies.values.toList();

  @override
  Future<String> savePolicy(HrPolicy p) async {
    _writer();
    if (p.name.trim().isEmpty) throw const Failure(kind: FailureKind.invalidHr, code: 'blank_name');
    final id = p.id.isEmpty ? _id() : p.id;
    asked.add('save policy ${p.name.trim()} ${p.status}');
    _policies[id] = HrPolicy(
      id: id,
      name: p.name.trim(),
      status: p.status,
      lastReviewed: p.lastReviewed,
      createdAt: p.createdAt,
      pendingSync: true,
    );
    return id;
  }

  @override
  Future<List<HrFinding>> findings() async => _findings.values.toList();

  @override
  Future<String> saveFinding(HrFinding f) async {
    _member();
    if (f.title.trim().isEmpty) {
      throw const Failure(kind: FailureKind.invalidHr, code: 'blank_title');
    }
    final id = f.id.isEmpty ? _id() : f.id;
    asked.add('save finding ${f.title.trim()} ${f.severity}');
    _findings[id] = HrFinding(
      id: id,
      title: f.title.trim(),
      severity: f.severity,
      category: f.category,
      status: f.status,
      pendingSync: true,
    );
    return id;
  }

  @override
  Future<List<HrObligation>> obligations() async => _obligations.values.toList();

  @override
  Future<String> saveObligation(HrObligation o) async {
    _writer();
    if (o.title.trim().isEmpty) {
      throw const Failure(kind: FailureKind.invalidHr, code: 'blank_title');
    }
    final id = o.id.isEmpty ? _id() : o.id;
    asked.add('save obligation ${o.title.trim()}');
    _obligations[id] = HrObligation(
      id: id,
      title: o.title.trim(),
      status: o.status,
      dueOn: o.dueOn,
      pendingSync: true,
    );
    return id;
  }

  @override
  Future<HrScore> complianceScore() async => score;

  @override
  Future<List<HrScoreSnapshot>> scoreHistory() async => const [];

  @override
  Future<List<HrNotification>> notifications() async => List.of(notes);

  @override
  Future<void> markNotificationsRead(String? id) async {
    if (offline) throw const Failure(kind: FailureKind.offline, code: '');
    asked.add('read ${id ?? 'all'}');
    for (var i = 0; i < notes.length; i++) {
      final n = notes[i];
      if (id == null || n.id == id) {
        notes[i] = HrNotification(
          id: n.id,
          kind: n.kind,
          titleEn: n.titleEn,
          titleFr: n.titleFr,
          bodyEn: n.bodyEn,
          bodyFr: n.bodyFr,
          readAt: '2026-11-22T12:00:00Z',
          createdAt: n.createdAt,
        );
      }
    }
  }

  // The Advisor: the core's crisis rule is tested in Rust; here two
  // phrases stand for it.
  String brain = 'dutiva';
  HrOwnModel? own;
  final threads = <String, List<HrAdvisorMessage>>{};
  final titles = <String, String>{};
  bool cloud = true;

  /// The next reply stops before it is finished (the core decides that).
  bool cutNext = false;
  final sentToServer = <String>[];
  final sentFiles = <List<String>>[];
  String? sendRefusal;

  bool _crisis(String text) => text.contains('want to die') || text.contains('veux mourir');

  @override
  Future<String> advisorBrain() async => brain;
  @override
  Future<void> setAdvisorBrain(String b) async {
    if (b == 'own' && own == null) {
      throw const Failure(kind: FailureKind.rejected, code: 'no_own_model');
    }
    brain = b;
  }

  @override
  Future<HrOwnModel?> advisorOwnModel() async => own;
  @override
  Future<void> setAdvisorOwnModel(String url, String model, String? key) async {
    if (url.startsWith('http://') && !url.contains('localhost')) {
      throw const Failure(kind: FailureKind.rejected, code: 'not_private');
    }
    own = HrOwnModel(url: url, model: model, hasKey: key != null, cloud: url.startsWith('https'));
  }

  @override
  Future<void> clearAdvisorOwnModel() async => own = null;
  @override
  Future<List<String>> advisorOwnProbe(String url, String? key) async => ['llama3.2', 'qwen3'];

  @override
  Future<List<HrAdvisorThread>> advisorThreads() async => [
    for (final e in threads.entries)
      HrAdvisorThread(
        id: e.key,
        title: titles[e.key] ?? e.value.first.content,
        local: e.key.startsWith('local-'),
        updatedAt: '2026-11-20T15:00:00Z',
      ),
  ];

  @override
  Future<List<HrAdvisorMessage>> advisorMessages(String threadId, String lang) async =>
      threads[threadId] ?? const [];

  @override
  Future<void> renameAdvisorThread(String threadId, String title) async {
    if (!threads.containsKey(threadId)) {
      throw const Failure(kind: FailureKind.rejected, code: 'thread_not_found');
    }
    final t = title.trim();
    if (t.length > 80) throw const Failure(kind: FailureKind.rejected, code: 'title_too_long');
    if (t.isEmpty) {
      titles.remove(threadId);
    } else {
      titles[threadId] = t;
    }
  }

  @override
  Future<bool> cloudAiOn() async => cloud;

  HrAdvisorReply _file(String? thread, String text, String reply, {required bool local}) {
    final id = thread ?? (local ? 'local-${_id()}' : 'conv-${_id()}');
    final cut = cutNext;
    cutNext = false;
    threads.putIfAbsent(id, () => []).addAll([
      HrAdvisorMessage(
        role: 'user',
        content: text,
        legalBasis: const [],
        notes: const [],
        professionalReview: false,
        cutShort: false,
      ),
      HrAdvisorMessage(
        role: 'assistant',
        content: reply,
        jurisdiction: local ? null : 'Ontario',
        legalBasis: local ? const [] : const ['ESA s. 57'],
        notes: const [],
        professionalReview: false,
        cutShort: cut,
      ),
    ]);
    return HrAdvisorReply(
      kind: 'reply',
      threadId: id,
      reply: reply,
      others: false,
      jurisdiction: local ? null : 'Ontario',
      legalBasis: local ? const [] : const ['ESA s. 57'],
      notes: const [],
      professionalReview: false,
      actions: local ? const [] : proposals,
      cutShort: cut,
    );
  }

  // Where Dutiva's Advisor runs: staff only, as the core asks the server.
  bool staff = false;
  final providers = <HrModelProvider>[];
  final routes = <HrModelRoute>[
    const HrModelRoute(
      id: 'route-1',
      routeKey: 'advisor_chat',
      operation: 'chat',
      modelName: 'gpt-4.1-mini',
      active: true,
      modalities: ['text'],
    ),
  ];

  void _staffOnly() {
    if (!staff) throw const Failure(kind: FailureKind.invalidHr, code: 'not_allowed');
  }

  @override
  Future<bool> isStaff() async => staff;

  @override
  Future<List<HrModelProvider>> modelProviders() async {
    _staffOnly();
    return List.of(providers);
  }

  @override
  Future<List<HrModelRoute>> modelRoutes() async {
    _staffOnly();
    return List.of(routes);
  }

  @override
  Future<String> registerModelProvider(
    String name,
    String baseUrl,
    String? secret,
    List<String> accepts,
  ) async {
    _staffOnly();
    if (name.trim().isEmpty) throw const Failure(kind: FailureKind.invalidHr, code: 'blank_name');
    if (!baseUrl.startsWith('https://')) {
      throw const Failure(kind: FailureKind.invalidHr, code: 'bad_address');
    }
    final id = 'provider-${providers.length + 1}';
    providers.add(
      HrModelProvider(
        id: id,
        name: name.trim(),
        kind: 'local',
        baseUrl: baseUrl,
        secretName: secret,
        active: true,
        modalities: ['text', ...accepts],
      ),
    );
    asked.add('register $name $baseUrl ${secret ?? '-'} ${accepts.join(',')}');
    return id;
  }

  @override
  Future<void> assignModelRoute(
    String routeId,
    String providerId,
    String model,
    List<String> accepts,
  ) async {
    _staffOnly();
    if (model.trim().isEmpty) {
      throw const Failure(kind: FailureKind.invalidHr, code: 'blank_model');
    }
    final i = routes.indexWhere((r) => r.id == routeId);
    final r = routes[i];
    routes[i] = HrModelRoute(
      id: r.id,
      routeKey: r.routeKey,
      operation: r.operation,
      providerId: providerId,
      modelName: model.trim(),
      active: true,
      modalities: ['text', ...accepts.where((a) => a != 'text')],
    );
    asked.add('route $routeId $providerId ${model.trim()}');
  }

  @override
  Future<void> setModelProviderActive(String providerId, bool active) async {
    _staffOnly();
    asked.add('provider $providerId $active');
  }

  // Files attached to the next message, and the core's refusal for the
  // next one attached.
  final files = <HrAttachment>[];
  String? attachRefusal;

  @override
  Future<HrAttachment> advisorAttach(String name, Uint8List bytes) async {
    if (attachRefusal case final code?) throw Failure(kind: FailureKind.invalidHr, code: code);
    final f = HrAttachment(
      id: 'file-${_id()}',
      kind: name.endsWith('.png') ? 'image' : 'document',
      name: name,
      size: BigInt.from(bytes.length),
      truncated: name.startsWith('long'),
    );
    files.add(f);
    return f;
  }

  @override
  Future<List<HrAttachment>> advisorAttachments() async => List.of(files);

  @override
  Future<void> advisorDetach(String id) async => files.removeWhere((f) => f.id == id);

  @override
  Future<void> advisorClearAttachments() async => files.clear();

  // The Advisor's proposed actions: what the server proposes with its next
  // reply, and what running one gives (or the core's refusal).
  List<HrProposedAction> proposals = const [];
  String? actionRefusal;

  @override
  Future<HrActionOutcome> runAction(String tool, String params, String lang, String today) async {
    if (actionRefusal case final code?) throw Failure(kind: FailureKind.invalidHr, code: code);
    asked.add('action $tool $params $today');
    if (tool == 'tasks.list') {
      return const HrActionOutcome(
        status: 'done',
        count: 7,
        items: [
          HrActionItem(title: 'Renew the first-aid kit', detail: '2026-12-01'),
          HrActionItem(title: 'Post the ESA poster'),
        ],
      );
    }
    final title = (jsonDecode(params) as Map<String, dynamic>)['title'] as String? ?? '';
    return HrActionOutcome(
      status: 'done',
      entityId: 'id-1',
      count: 0,
      items: [HrActionItem(title: title)],
    );
  }

  @override
  Future<HrAdvisorReply> advisorSend(String? threadId, String text, String lang) async {
    if (_crisis(text)) {
      files.clear();
      return HrAdvisorReply(
        kind: 'crisis',
        reply: lang == 'fr'
            ? 'Au Canada, appelez ou textez le 988.'
            : 'In Canada, call or text 988.',
        others: false,
        legalBasis: const [],
        notes: const [],
        professionalReview: false,
        actions: const [],
        cutShort: false,
      );
    }
    if (brain == 'device') throw const Failure(kind: FailureKind.rejected, code: 'use_device');
    if (offline) throw const Failure(kind: FailureKind.offline, code: '');
    if (sendRefusal case final code?) throw Failure(kind: FailureKind.rejected, code: code);
    sentToServer.add(text);
    sentFiles.add([for (final f in files) f.name]);
    files.clear();
    return _file(threadId, text, 'Eight weeks for eight years.', local: false);
  }

  @override
  Future<HrAdvisorTurn> advisorLocalTurn(String? threadId, String text, String lang) async {
    if (_crisis(text)) {
      return const HrAdvisorTurn(
        kind: 'crisis',
        others: false,
        crisisReply: 'In Canada, call or text 988.',
        lines: [],
      );
    }
    return HrAdvisorTurn(
      kind: 'turn',
      others: false,
      lines: [
        const HrChatLine(role: 'system', content: 'You are the Advisor.'),
        HrChatLine(role: 'user', content: text),
      ],
    );
  }

  @override
  Future<HrAdvisorReply> advisorLocalAnswer(String? threadId, String text, String reply) async =>
      _file(threadId, text, reply, local: true);

  @override
  Future<void> forgetAdvisorThread(String threadId) async {
    if (offline && !threadId.startsWith('local-')) {
      throw const Failure(kind: FailureKind.offline, code: 'offline');
    }
    threads.remove(threadId);
    titles.remove(threadId);
  }

  // Documents: a two-template library standing for the core's 46; the
  // engine itself is tested in Rust.
  final _docs = <String, (HrDocument, List<HrDocBlock>)>{};
  final sentForSignature = <List<HrSigner>>[];

  @override
  List<HrTemplateSummary> templates(String lang, int headcount, bool unionized) => [
    HrTemplateSummary(
      tid: 'T06',
      key: 'written_warning',
      category: 'discipline',
      name: lang == 'fr' ? 'Avertissement écrit' : 'Written warning',
      description: lang == 'fr' ? 'Un avertissement clair.' : 'A clear warning.',
      jurisdictions: const ['ON', 'QC', 'FED'],
      risk: 'medium',
      requiresLawyerReview: false,
      bilingual: false,
      applicability: 'applies',
      applicabilityReason: '',
    ),
  ];

  @override
  List<HrTemplateCategory> templateCategories(String lang) => [
    HrTemplateCategory(
      id: 'discipline',
      name: lang == 'fr' ? 'Discipline' : 'Discipline',
      description: '',
    ),
  ];

  @override
  List<HrTemplateQuestion> templateQuestions(String tid, String lang) => [
    HrTemplateQuestion(
      id: 'employee_name',
      section: lang == 'fr' ? 'La personne' : 'The person',
      label: lang == 'fr' ? 'Nom de la personne' : 'Employee name',
      kind: 'text',
      required_: true,
      options: const [],
    ),
  ];

  @override
  HrRendered renderDocument(String tid, List<HrAnswer> answers, HrDocContext ctx) {
    final name = answers.where((a) => a.id == 'employee_name').firstOrNull?.value;
    return HrRendered(
      blocks: [
        HrDocBlock(
          kind: 'title',
          lang: ctx.lang,
          segments: [
            HrSegment(
              kind: 'text',
              text: ctx.lang == 'fr' ? 'Avertissement écrit' : 'Written warning',
            ),
          ],
          roles: const [],
        ),
        HrDocBlock(
          kind: 'para',
          lang: ctx.lang,
          segments: [
            HrSegment(kind: 'text', text: ctx.lang == 'fr' ? 'Bonjour ' : 'Dear '),
            name == null
                ? const HrSegment(kind: 'unfilled', text: 'employee name')
                : HrSegment(kind: 'filled', text: name),
            HrSegment(kind: 'text', text: ', ${ctx.orgName}'),
          ],
          roles: const [],
        ),
      ],
      filled: name == null ? 0 : 1,
      total: 1,
    );
  }

  @override
  Future<List<HrDocument>> documents(String lang) async => [for (final d in _docs.values) d.$1];

  @override
  Future<HrDocumentDetail> document(String id, String lang) async {
    final d = _docs[id]!;
    return HrDocumentDetail(document: d.$1, blocks: d.$2, events: const [], signers: const []);
  }

  HrDocument _with(HrDocument d, {String? status, String? signature, bool? pending}) => HrDocument(
    id: d.id,
    reference: d.reference,
    title: d.title,
    templateTid: d.templateTid,
    employeeId: d.employeeId,
    jurisdiction: d.jurisdiction,
    language: d.language,
    status: status ?? d.status,
    signatureStatus: signature ?? d.signatureStatus,
    risk: d.risk,
    reviewStatus: d.reviewStatus,
    currentVersion: d.currentVersion,
    pendingSync: pending ?? d.pendingSync,
  );

  @override
  Future<String> createDocument(HrNewDocument doc) async {
    _writer();
    if (doc.answers.every((a) => a.id != 'employee_name')) {
      throw const Failure(kind: FailureKind.invalidHr, code: 'missing_answers');
    }
    final id = _id();
    final r = renderDocument(
      doc.tid,
      doc.answers,
      HrDocContext(
        jurisdiction: doc.jurisdiction,
        lang: doc.language,
        today: '2026-11-22',
        orgName: organization ?? '',
        headcount: 1,
        unionized: false,
      ),
    );
    asked.add('create document ${doc.tid} ${doc.language}');
    _docs[id] = (
      HrDocument(
        id: id,
        reference: 'DOC-2026-1122-120000',
        title: 'Written warning',
        templateTid: doc.tid,
        employeeId: doc.employeeId,
        jurisdiction: doc.jurisdiction,
        language: doc.language,
        status: 'draft',
        signatureStatus: 'not_sent',
        risk: 'medium',
        reviewStatus: 'not_reviewed',
        currentVersion: 1,
        pendingSync: true,
      ),
      r.blocks,
    );
    return id;
  }

  @override
  Future<void> approveDocument(String id) async {
    _writer();
    _docs[id] = (_with(_docs[id]!.$1, status: 'approved'), _docs[id]!.$2);
  }

  @override
  Future<void> archiveDocument(String id) async {
    _writer();
    _docs[id] = (_with(_docs[id]!.$1, status: 'archived'), _docs[id]!.$2);
  }

  @override
  Future<void> sendForSignature(String id, List<HrSigner> signers, String lang) async {
    if (offline) throw const Failure(kind: FailureKind.offline, code: '');
    if (_docs[id]!.$1.pendingSync) {
      throw const Failure(kind: FailureKind.invalidHr, code: 'pending_sync');
    }
    sentForSignature.add(signers);
    _docs[id] = (
      _with(_docs[id]!.$1, status: 'sent_for_signature', signature: 'sent'),
      _docs[id]!.$2,
    );
  }

  // Exports: the PDF, the guard and the stored copy are the core's,
  // tested in Rust; the fake hands back a file and keeps a copy.
  final stored = <String, List<HrStoredExport>>{};
  bool exportLimited = false;

  /// A document everyone has signed, as a sync would bring it.
  String addSigned() {
    final id = _id();
    _docs[id] = (
      HrDocument(
        id: id,
        reference: 'DOC-2026-1120-090000',
        title: 'Offer letter',
        templateTid: 'T02',
        jurisdiction: 'ON',
        language: 'en',
        status: 'signed',
        signatureStatus: 'signed',
        risk: 'low',
        reviewStatus: 'not_required',
        currentVersion: 1,
        pendingSync: false,
      ),
      const <HrDocBlock>[],
    );
    return id;
  }

  void _exportGuard() {
    if (exportLimited) throw const Failure(kind: FailureKind.invalidHr, code: 'export_limit');
  }

  @override
  Future<HrExportFile> exportDocumentPdf(String id, String lang) async {
    _writer();
    if (offline) throw const Failure(kind: FailureKind.offline, code: '');
    _exportGuard();
    asked.add('export pdf $id $lang');
    (stored[id] ??= []).insert(
      0,
      HrStoredExport(
        id: 'x${stored[id]?.length ?? 0}',
        version: 1,
        createdAt: '2026-11-22T12:00:00Z',
      ),
    );
    _docs[id] = (_with(_docs[id]!.$1, status: 'exported'), _docs[id]!.$2);
    return HrExportFile(
      name: 'dutiva-offer-letter-20261122.pdf',
      mime: 'application/pdf',
      bytes: Uint8List.fromList('%PDF-1.7'.codeUnits),
      exportId: 'e1',
    );
  }

  @override
  Future<HrExportFile> exportDocument(String id, String lang, String format) async {
    if (offline) throw const Failure(kind: FailureKind.offline, code: '');
    _exportGuard();
    asked.add('export $format $id $lang');
    return HrExportFile(
      name: 'dutiva-offer-letter-20261122.$format',
      mime: format == 'docx'
          ? 'application/vnd.openxmlformats-officedocument.wordprocessingml.document'
          : 'application/pdf',
      bytes: Uint8List.fromList('PK'.codeUnits),
      exportId: 'e2',
    );
  }

  bool deleteIncomplete = false;

  @override
  Future<void> deleteAccount() async {
    asked.add('delete account');
    signedIn = null;
    organization = null;
    _people.clear();
    _cases.clear();
    _notes.clear();
    if (deleteIncomplete) {
      throw const Failure(kind: FailureKind.rejected, code: 'delete_incomplete');
    }
  }

  @override
  Future<HrDoor> leaveOrganization() async {
    asked.add('leave');
    if (offline) throw const Failure(kind: FailureKind.offline, code: '');
    if (role == 'owner') throw const Failure(kind: FailureKind.invalidHr, code: 'last_owner');
    organization = null;
    _people.clear();
    _cases.clear();
    return door();
  }

  /// The core's rule, as far as a test reaches it: open cases and tasks
  /// with a due day, soonest first.
  @override
  Future<List<HrDeadline>> deadlines() async {
    final out = [
      for (final c in _cases.values)
        if (c.status != 'resolved' && c.dueDate != null)
          HrDeadline(kind: 'case', id: c.id, title: c.title, date: c.dueDate!.substring(0, 10)),
      for (final t in _tasks.values)
        if (t.status != 'completed' && t.status != 'cancelled' && t.dueDate != null)
          HrDeadline(kind: 'task', id: t.id, title: t.title, date: t.dueDate!.substring(0, 10)),
    ]..sort((a, b) => a.date.compareTo(b.date));
    return out;
  }

  @override
  Future<List<HrStoredExport>> documentExports(String id) async => stored[id] ?? const [];

  @override
  Future<String> storedExportLink(String exportId, String lang) async {
    _exportGuard();
    asked.add('link $exportId');
    return 'https://files.example/$exportId.pdf';
  }

  @override
  Future<HrExportFile> completionRecord(String id, String lang) async {
    _exportGuard();
    asked.add('record $id $lang');
    return HrExportFile(
      name: 'DOC-2026-1120-090000-completion.txt',
      mime: 'text/plain',
      bytes: Uint8List.fromList('Signers:'.codeUnits),
      exportId: 'e2',
    );
  }

  // The public signing page: the server decides, the fake answers as it
  // would. `signing` is what the link opens; null is a bad link.
  HrSigningPackage? signing;
  bool signsFully = true;
  String? signRefusal;

  static HrSigningPackage signingPackage_({
    bool canSign = true,
    String status = 'pending',
    String? waiting,
    String? waitingEmail = 'ada@maple.ca',
    bool french = false,
  }) => HrSigningPackage(
    reference: 'DOC-2026-1122-090000',
    title: french ? 'Lettre d’offre' : 'Offer letter',
    language: french ? 'fr' : 'en',
    blocks: [
      HrDocBlock(
        kind: 'para',
        lang: french ? 'fr' : 'en',
        segments: [
          HrSegment(kind: 'text', text: french ? 'Bienvenue chez Maple.' : 'Welcome to Maple.'),
        ],
        roles: const [],
      ),
    ],
    signerName: 'Grace Hopper',
    signerEmail: 'grace@example.ca',
    status: status,
    canSign: canSign,
    waitingName: waiting,
    waitingEmail: waiting == null ? null : waitingEmail,
    documentSigned: false,
  );

  @override
  Future<HrSigningPackage> signingPackage(String token) async {
    asked.add('package $token');
    if (offline) throw const Failure(kind: FailureKind.offline, code: '');
    return signing ?? (throw const Failure(kind: FailureKind.invalidHr, code: 'bad_link'));
  }

  @override
  Future<void> signingViewed(String token) async => asked.add('viewed $token');

  @override
  Future<bool> signByToken(String token, String signedName, Uint8List png) async {
    if (signRefusal case final code?) throw Failure(kind: FailureKind.invalidHr, code: code);
    asked.add('sign $token $signedName ${png.length}');
    return signsFully;
  }

  @override
  Future<void> declineByToken(String token) async {
    asked.add('decline $token');
    signing = signingPackage_(canSign: false, status: 'declined');
  }

  @override
  Future<void> voidSignature(String id) async {
    _docs[id] = (_with(_docs[id]!.$1, status: 'approved', signature: 'voided'), _docs[id]!.$2);
  }

  // Workflows and knowledge: one calculator and its ending, standing for
  // the core's 12 flows; the engine is tested in Rust.
  final _runs = <String, List<String>>{};
  final laws = <HrLawUpdate>[];

  @override
  List<HrFlowSummary> flows(String lang) => [
    HrFlowSummary(
      slug: 'severance-amount-ontario',
      title: lang == 'fr' ? 'Indemnité de cessation (LNE)' : 'Ontario ESA severance amount',
      summary: '',
      jurisdictions: const ['ON'],
      estMinutes: 5,
      calculator: true,
    ),
  ];

  @override
  List<HrGuideSummary> guides(String lang) => [
    const HrGuideSummary(
      slug: 'eap-referral',
      title: 'Referring someone to the EAP',
      summary: 'How to offer the EAP without prying.',
      tag: 'Wellbeing',
      jurisdictions: [],
      readingMinutes: 4,
      guide: true,
    ),
    const HrGuideSummary(
      slug: 'k1',
      title: 'Notice and severance are separate',
      summary: 'Check both before calculating.',
      tag: 'Termination',
      jurisdictions: [],
      guide: false,
    ),
  ];

  @override
  HrGuide guide(String slug, String lang) => HrGuide(
    summary: guides(lang).first,
    sections: const [
      HrGuideSection(
        heading: 'What to say',
        blocks: [
          HrGuideBlock(kind: 'p', text: 'Offer it plainly.', items: []),
          HrGuideBlock(
            kind: 'contrast',
            items: [],
            instead: 'Support is there if you want it.',
            notThis: 'You need help.',
          ),
        ],
      ),
    ],
    notes: const [],
    relatedTemplates: const [],
    relatedFlows: const [],
  );

  HrFlowRun _view(String id) {
    final path = _runs[id]!;
    final at = path.length;
    final step = switch (at) {
      1 => const HrFlowStep(
        id: 'years',
        kind: 'input',
        title: 'Completed years',
        body: 'Whole years.',
        options: [],
        points: [],
        label: 'Completed years',
        unit: 'years',
        decimal: false,
        documents: [],
        lines: [],
        domains: [],
      ),
      _ => const HrFlowStep(
        id: 'amount',
        kind: 'formula',
        title: 'ESA severance estimate',
        body: 'An estimate.',
        options: [],
        points: [],
        decimal: false,
        tone: 'caution',
        documents: ['T06'],
        lines: [
          HrFormulaLine(label: 'Weeks', value: '8 weeks'),
          HrFormulaLine(label: 'Amount', value: '', amount: '8000.00'),
        ],
        domains: [],
      ),
    };
    return HrFlowRun(
      id: id,
      slug: 'severance-amount-ontario',
      title: 'Ontario ESA severance amount',
      step: step,
      progress: at == 1 ? 0 : 100,
      canBack: at > 1,
      complete: at > 1,
      answered: [for (final p in path) HrFlowAnswered(step: p)],
    );
  }

  @override
  Future<HrFlowRun> flowStart(String slug, String lang) async {
    final id = 'run-${_id()}';
    _runs[id] = ['years'];
    return _view(id);
  }

  @override
  Future<HrFlowRun> flowRun(String id, String lang) async => _view(id);
  @override
  Future<List<HrFlowRun>> flowRuns(String lang) async => [for (final id in _runs.keys) _view(id)];

  @override
  Future<HrFlowRun> flowAnswer(String id, String? answer, String lang) async {
    if (int.tryParse(answer ?? '') == null) {
      throw const Failure(kind: FailureKind.invalidHr, code: 'bad_answer');
    }
    asked.add('flow answer $answer');
    _runs[id]!.add('amount');
    return _view(id);
  }

  @override
  Future<HrFlowRun> flowBack(String id, String lang) async {
    _runs[id]!.removeLast();
    return _view(id);
  }

  @override
  Future<void> forgetFlowRun(String id) async => _runs.remove(id);
  @override
  Future<List<HrLawUpdate>> lawUpdates(String lang) async => List.of(laws);

  // Schema-driven records: four kinds standing for the core's ten; the
  // schema rules are tested in Rust.
  final _more = <String, HrGenericRecord>{};
  final _moreKind = <String, String>{};

  static HrFieldSpec _f(
    String key,
    String kind, {
    bool required = false,
    List<String> options = const [],
  }) => HrFieldSpec(key: key, kind: kind, required_: required, options: options);

  @override
  List<HrRecordSpec> recordSpecs() => [
    HrRecordSpec(
      kind: 'employee_note',
      module: 'employees',
      ofPerson: true,
      title: 'body',
      insertOnly: true,
      fields: [_f('body', 'para', required: true)],
    ),
    HrRecordSpec(
      kind: 'leave',
      module: 'employees',
      ofPerson: true,
      title: 'leave_type',
      insertOnly: false,
      fields: [
        _f('leave_type', 'text', required: true),
        _f('is_protected', 'flag'),
        _f('start_date', 'date'),
      ],
    ),
    HrRecordSpec(
      kind: 'compensation',
      module: 'compensation',
      ofPerson: true,
      title: 'base_salary',
      insertOnly: false,
      fields: [_f('base_salary', 'money', required: true), _f('effective_date', 'date')],
    ),
    HrRecordSpec(
      kind: 'candidate',
      module: 'hiring',
      ofPerson: false,
      title: 'name',
      insertOnly: false,
      fields: [_f('name', 'text', required: true), _f('email', 'text', required: true)],
    ),
    HrRecordSpec(
      kind: 'wellbeing',
      module: 'wellbeing',
      ofPerson: false,
      title: 'name',
      insertOnly: false,
      fields: [
        _f('name', 'text', required: true),
        _f('status', 'choice', options: const ['planned', 'active']),
      ],
    ),
  ];

  /// A candidate as a sync would bring them.
  void addCandidate(String id, String name) {
    _moreKind[id] = 'candidate';
    _more[id] = HrGenericRecord(
      id: id,
      values: [
        HrFieldValue(key: 'name', value: name),
        HrFieldValue(key: 'email', value: '${name.toLowerCase()}@example.ca'),
      ],
      pendingSync: false,
    );
  }

  /// A candidate's assessments, the server's; the device only reads them.
  final assessments = <String, HrAssessment>{};

  /// Applications sent through the careers portal, newest first; tests
  /// seed them. Only the status moves, as the core and server allow.
  final applicationsSeen = <HrApplication>[];

  static const _employerStatuses = [
    'submitted',
    'under_review',
    'shortlisted',
    'interview',
    'offered',
    'hired',
    'rejected',
  ];

  @override
  Future<List<HrApplication>> applications() async => List.of(applicationsSeen);

  @override
  List<String> applicationStatusChoices(String status) =>
      status == 'withdrawn' ? const [] : _employerStatuses;

  @override
  Future<void> setApplicationStatus(String id, String status) async {
    _writer();
    final i = applicationsSeen.indexWhere((a) => a.id == id);
    if (i < 0) throw const Failure(kind: FailureKind.invalidHr, code: 'not_found');
    final a = applicationsSeen[i];
    if (a.status == 'withdrawn') {
      throw const Failure(kind: FailureKind.invalidHr, code: 'application_withdrawn');
    }
    if (!_employerStatuses.contains(status)) {
      throw const Failure(kind: FailureKind.invalidHr, code: 'bad_status');
    }
    asked.add('application $id $status');
    applicationsSeen[i] = HrApplication(
      id: a.id,
      status: status,
      appliedAt: a.appliedAt,
      postingId: a.postingId,
      postingTitle: a.postingTitle,
      candidateName: a.candidateName,
      candidateEmail: a.candidateEmail,
      candidateHeadline: a.candidateHeadline,
      candidateLocation: a.candidateLocation,
      coverLetter: a.coverLetter,
      resume: a.resume,
      matchScore: a.matchScore,
      suggestions: a.suggestions,
      pendingSync: true,
      syncError: null,
    );
  }

  @override
  Future<HrAssessment> candidateAssessment(String candidateId) async =>
      (_membership?.writes ?? false)
      ? assessments[candidateId] ?? const HrAssessment()
      : const HrAssessment();

  @override
  Future<List<HrGenericRecord>> records(String kind, String? personId) async => [
    for (final e in _more.entries)
      if (_moreKind[e.key] == kind && (personId == null || e.value.personId == personId)) e.value,
  ];

  @override
  Future<String> saveRecord(
    String kind,
    String id,
    String? personId,
    List<HrFieldValue> values,
  ) async {
    _writer();
    final spec = recordSpecs().firstWhere((s) => s.kind == kind);
    for (final f in spec.fields) {
      if (f.required_ && values.every((v) => v.key != f.key || v.value.trim().isEmpty)) {
        throw const Failure(kind: FailureKind.invalidHr, code: 'missing_answers');
      }
    }
    final key = id.isEmpty ? _id() : id;
    asked.add('save $kind ${values.map((v) => '${v.key}=${v.value}').join(' ')}');
    _moreKind[key] = kind;
    _more[key] = HrGenericRecord(id: key, personId: personId, values: values, pendingSync: true);
    return key;
  }

  // Settings, team and billing; the rules are tested in Rust.
  HrOrganization? _org;
  final invites = <HrInvitation>[];
  final _team = <HrTeamMember>[
    const HrTeamMember(
      memberId: 'm-me',
      userId: 'u1',
      email: 'owner@maple.ca',
      displayName: '',
      role: 'owner',
      status: 'active',
      grantedModules: [],
      me: true,
    ),
    const HrTeamMember(
      memberId: 'm-ada',
      userId: 'u2',
      email: 'ada@maple.ca',
      displayName: 'Ada Lovelace',
      role: 'member',
      status: 'active',
      grantedModules: [],
      me: false,
    ),
  ];

  @override
  Future<HrOrganization> organizationSettings() async =>
      _org ??
      HrOrganization(
        id: 'org-1',
        name: organization ?? '',
        defaultJurisdiction: 'Ontario',
        defaultLanguage: 'EN',
        jurisdictions: const ['Ontario'],
        modulesOff: const [],
        policyReviewDays: 90,
        signingReminderDays: 3,
        plan: 'free',
        subscriptionStatus: 'inactive',
        billingPeriod: 'monthly',
        pendingSync: false,
      );

  @override
  Future<void> saveOrganization(HrOrganization o) async {
    _writer();
    if (o.policyReviewDays < 30) {
      throw const Failure(kind: FailureKind.invalidHr, code: 'bad_number');
    }
    asked.add('save organization ${o.name} off=${o.modulesOff.join(',')}');
    _org = o;
  }

  void _online() {
    if (offline) throw const Failure(kind: FailureKind.offline, code: '');
  }

  @override
  Future<List<HrTeamMember>> team() async {
    _online();
    return List.of(_team);
  }

  @override
  Future<List<HrInvitation>> invitations() async {
    _online();
    return List.of(invites);
  }

  @override
  Future<bool> invite(String email, String role, List<String> modules, String? until) async {
    _online();
    asked.add('invite $email $role');
    invites.add(HrInvitation(id: _id(), email: email.trim().toLowerCase(), role: role));
    return true;
  }

  @override
  Future<void> revokeInvitation(String id) async {
    _online();
    asked.add('revoke $id');
    invites.removeWhere((i) => i.id == id);
  }

  @override
  Future<void> setMemberRole(String memberId, String role) async {
    _online();
    asked.add('role $memberId $role');
  }

  @override
  Future<void> setMemberScope(String memberId, List<String> modules, String? until) async {
    _online();
    asked.add('scope $memberId ${modules.join(',')}');
  }

  @override
  Future<void> removeMember(String memberId) async {
    _online();
    asked.add('remove $memberId');
    _team.removeWhere((m) => m.memberId == memberId);
  }

  @override
  Future<String> billingCheckout(String plan, String period) async {
    _online();
    return 'https://checkout.stripe.com/c/pay';
  }

  @override
  Future<String> billingPortal() async {
    _online();
    return 'https://billing.stripe.com/p/session';
  }

  // Export, help and memory; the rules are tested in Rust.
  final facts = <HrMemoryFact>[];

  // Analytics: the figures are the core's, tested in Rust; the fake hands
  // back what a test sets.
  HrAnalytics figures = noFigures();
  bool analyticsRefused = false;

  @override
  Future<HrAnalytics> analytics(String day) async {
    if (analyticsRefused) throw const Failure(kind: FailureKind.invalidHr, code: 'not_allowed');
    asked.add('analytics $day');
    return figures;
  }

  @override
  Future<String> export() async => '{"format":"dutiva-hr-export@1","organization":"$organization"}';

  @override
  Future<HrTicket> supportRequest(
    String category,
    String subject,
    String details,
    String lang,
  ) async {
    if (offline) throw const Failure(kind: FailureKind.offline, code: '');
    if (subject.trim().isEmpty) {
      throw const Failure(kind: FailureKind.invalidHr, code: 'blank_title');
    }
    asked.add('help $category $subject');
    return const HrTicket(reference: 'DUT-1234', status: 'new');
  }

  @override
  Future<List<HrMemoryFact>> memoryFacts(String? scope, String? entityId, String lang) async => [
    for (final f in facts)
      if ((scope == null || f.scope == scope) && (entityId == null || f.entityId == entityId)) f,
  ];

  HrMemoryFact _fact(HrMemoryFact f, {bool? confirmed, String? statement}) => HrMemoryFact(
    id: f.id,
    scope: f.scope,
    entityId: f.entityId,
    category: f.category,
    statement: statement ?? f.statement,
    confirmed: confirmed ?? f.confirmed,
    source: f.source,
    sensitive: f.sensitive,
    legalHoldSince: f.legalHoldSince,
    pendingSync: true,
  );

  @override
  Future<void> confirmMemory(String id) async {
    _writer();
    asked.add('confirm $id');
    final i = facts.indexWhere((f) => f.id == id);
    facts[i] = _fact(facts[i], confirmed: true);
  }

  @override
  Future<void> correctMemory(String id, String words) async {
    _writer();
    asked.add('correct $id $words');
    final i = facts.indexWhere((f) => f.id == id);
    facts[i] = _fact(facts[i], statement: words);
  }

  @override
  Future<void> forgetMemory(String id) async {
    _writer();
    asked.add('forget $id');
    facts.removeWhere((f) => f.id == id);
  }

  /// The server rows beside seeded conflicts, as the core keeps them on the
  /// device for explicit resolution.
  final serverRows = <String, HrTask>{};

  /// Every explicit conflict resolution requested.
  final resolutions = <String>[];

  HrTask _task(HrTask t, {bool? pending, String? error}) => HrTask(
    id: t.id,
    title: t.title,
    description: t.description,
    jurisdiction: t.jurisdiction,
    category: t.category,
    priority: t.priority,
    status: t.status,
    dueDate: t.dueDate,
    completedAt: t.completedAt,
    linkedKind: t.linkedKind,
    createdAt: t.createdAt,
    pendingSync: pending ?? t.pendingSync,
    syncError: error,
  );

  /// Puts a task into the same state the core shows after a compare-write
  /// conflict: the local row visible, refused, with the server's row beside it.
  void conflictTask(String id, HrTask server) {
    final local = _tasks[id]!;
    _tasks[id] = _task(local, pending: false, error: 'sync_conflict');
    serverRows['task|$id'] = _task(server, pending: false);
  }

  @override
  Future<void> useServerRow(String kind, String id) async {
    resolutions.add('use server $kind $id');
    if (kind != 'task') return;
    final server = serverRows.remove('task|$id');
    if (server == null) {
      throw const Failure(kind: FailureKind.invalidHr, code: 'not_conflicted');
    }
    _tasks[id] = _task(server, pending: false);
  }

  @override
  Future<void> keepLocalRow(String kind, String id) async {
    resolutions.add('keep local $kind $id');
    if (kind != 'task') return;
    final local = _tasks[id];
    if (local == null || serverRows.remove('task|$id') == null) {
      throw const Failure(kind: FailureKind.invalidHr, code: 'not_conflicted');
    }
    _tasks[id] = _task(local, pending: true);
  }

  @override
  Future<SyncResult> sync() async {
    asked.add('sync');
    if (offline) throw const Failure(kind: FailureKind.offline, code: '');
    var pushed = 0;
    for (final e in _docs.entries.toList()) {
      _docs[e.key] = (_with(e.value.$1, pending: false), e.value.$2);
    }
    for (final e in _people.entries.toList()) {
      if (e.value.pendingSync) pushed++;
      _people[e.key] = _settled(e.value);
    }
    for (final e in _cases.entries.toList()) {
      if (e.value.pendingSync) pushed++;
      _cases[e.key] = HrCase(
        id: e.value.id,
        title: e.value.title,
        caseType: e.value.caseType,
        employeeId: e.value.employeeId,
        jurisdiction: e.value.jurisdiction,
        status: e.value.status,
        dueDate: e.value.dueDate,
        createdAt: e.value.createdAt,
        pendingSync: false,
      );
    }
    return SyncResult(pushed: pushed, rejected: 0, accounts: 0, events: 0);
  }

  HrPerson _settled(HrPerson p) => HrPerson(
    id: p.id,
    name: p.name,
    title: p.title,
    email: p.email,
    phone: p.phone,
    department: p.department,
    employmentType: p.employmentType,
    jurisdiction: p.jurisdiction,
    startDate: p.startDate,
    probationEndDate: p.probationEndDate,
    terminationDate: p.terminationDate,
    status: p.status,
    managerId: p.managerId,
    createdAt: p.createdAt,
    pendingSync: false,
  );

  // ── The Advisor's suggestions (ADR-0034): the queue is the shared
  // stand-in; overdue tasks are what the core would have found (today is
  // 2026-11-22), each moved a week on.

  final _agent = AgentStandIn(now: () => '2026-11-22T12:00:00Z');

  String get agentLevel => _agent.level;
  set agentLevel(String value) => _agent.level = value;
  bool get agentChosen => _agent.chosen;
  set agentChosen(bool value) => _agent.chosen = value;
  bool get agentPaused => _agent.paused;
  set agentPaused(bool value) => _agent.paused = value;
  List<AgentCap> get orgCaps => _agent.orgCaps;
  set orgCaps(List<AgentCap> value) => _agent.orgCaps = value;

  /// The writes of each grouped Advisor answer, run in order on approval.
  final _planWrites = <String, List<HrProposedAction>>{};

  /// Files one grouped Advisor answer, as the core does when it holds two
  /// or more writes this member may run.
  void addAdvisorPlan(List<HrProposedAction> writes) {
    final p = _agent.fileFromChat(
      AgentCandidate(
        kind: 'record',
        action: 'hr.advisor_plan',
        dedupe: 'hr.advisor_plan:${writes.map((a) => '${a.tool} ${a.params}').join('|')}',
        subject: [for (final a in writes) a.tool],
        args: ['${writes.length}'],
        steps: [
          for (final a in writes) AgentStep(action: 'hr.advisor_action', args: [a.summary]),
        ],
      ),
    );
    if (p != null) _planWrites[p.id] = writes;
  }

  Iterable<AgentCandidate> _found() sync* {
    for (final t in _tasks.values) {
      final due = t.dueDate;
      if (due == null || due.compareTo('2026-11-22') >= 0) continue;
      if (t.status == 'completed' || t.status == 'cancelled') continue;
      yield AgentCandidate(
        kind: 'record',
        action: 'hr.move_due',
        dedupe: '${t.id}:$due',
        subject: [t.id],
        args: [t.title, due, '2026-11-29'],
      );
    }
  }

  @override
  Future<AgentSettings> agentSettings() async => _agent.settings();
  @override
  Future<AgentSettings> agentSetLevel(String level) async => _agent.setLevel(level);
  @override
  Future<AgentSettings> agentSetPaused(bool paused) async => _agent.setPaused(paused);
  @override
  Future<AgentProposal> agentLater(String id) async => _agent.later(id);
  @override
  Future<AgentSettings> agentMute(String id) => _agent.mute(id);
  @override
  Future<AgentSettings> agentUnmute(String action) async => _agent.unmute(action);
  @override
  Future<AgentSettings> agentSetWeekly(int? day) async => _agent.setWeekly(day);
  @override
  Future<AgentRun> agentRun() async => _agent.look(_found(), asked: false);
  @override
  Future<AgentRun> agentAsk() async => _agent.look(_found(), asked: true);
  @override
  Future<List<AgentProposal>> agentProposals() async => _agent.pending();
  @override
  Future<List<AgentProposal>> agentLog(int limit) async => _agent.log(limit);

  Future<void> _moveDue(String taskId, String to) async {
    final t = _tasks[taskId]!;
    await saveTask(
      HrTask(
        id: t.id,
        title: t.title,
        category: t.category,
        priority: t.priority,
        status: t.status,
        dueDate: to,
        pendingSync: true,
      ),
    );
  }

  @override
  Future<AgentProposal> agentApprove(String id) => _agent.approve(
    id,
    (p) async {
      if (p.action == 'hr.advisor_plan') {
        for (final a in _planWrites[p.id] ?? const <HrProposedAction>[]) {
          await runAction(a.tool, a.params, 'en', '2026-11-22');
        }
      } else {
        await _moveDue(p.subject.first, p.args[2]);
      }
    },
    undo: (p) async {
      if (p.action != 'hr.advisor_plan') await _moveDue(p.subject.first, p.args[1]);
    },
    canUndo: (p) => p.action != 'hr.advisor_plan',
  );

  @override
  Future<AgentProposal> agentDecline(String id) => _agent.decline(id);
  @override
  Future<AgentProposal> agentUndo(String id) => _agent.undo(id);
  @override
  Future<List<AgentCap>> agentCeiling() async => _agent.orgCaps;
  @override
  Future<List<AgentCap>> setAgentCeiling(List<AgentCap> caps) async => _agent.orgCaps = caps;
}

const _noExpiries = HrExpiries(
  hasRecords: false,
  expired: 0,
  within30: 0,
  within60: 0,
  within90: 0,
  rows: [],
);

/// A workspace with nothing in it yet.
HrAnalytics noFigures({
  int? score,
  int? scoreDelta,
  List<HrMonthPoint> scoreHistory = const [],
  List<HrAttention> attention = const [],
  int attentionTotal = 0,
  int active = 0,
  List<HrCount> headcount = const [],
  List<HrMonthPoint> headcountHistory = const [],
  List<HrAgedCase> openCases = const [],
  int caseAverageDays = 0,
  HrExpiries certifications = _noExpiries,
  HrExpiries documents = _noExpiries,
  bool hasProbationDates = false,
  List<HrMilestone> milestones = const [],
  List<HrLeaveNow> onLeave = const [],
  int? turnoverTenths,
  int? turnoverDeltaTenths,
}) => HrAnalytics(
  score: score,
  capped: false,
  scoreHistory: scoreHistory,
  scoreDelta: scoreDelta,
  attention: attention,
  attentionTotal: attentionTotal,
  active: active,
  headcount: headcount,
  headcountHistory: headcountHistory,
  openCases: openCases,
  caseAverageDays: caseAverageDays,
  certifications: certifications,
  documents: documents,
  hasProbationDates: hasProbationDates,
  milestones: milestones,
  onLeave: onLeave,
  turnoverTenths: turnoverTenths,
  turnoverDeltaTenths: turnoverDeltaTenths,
);
