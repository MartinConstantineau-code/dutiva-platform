// An in-memory stand-in for the core, so every screen runs without the
// native library. The rules themselves are tested in Rust (`hr.rs`,
// `hr_access.rs`, `hr_work.rs`); this answers what the widget tests type,
// keeps records like the core's copy (pending until a sync), refuses what
// the core refuses by the same codes, and records what it was asked.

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
  Future<String> answer(List<HrChatLine> lines, {required String lang}) async {
    models.asked.add(lines);
    return 'Write it down, dated, and keep a copy.';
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

  @override
  Future<List<HrPerson>> people() async =>
      _people.values.toList()..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));

  @override
  Future<String> savePerson(HrPerson person) async {
    _writer();
    if (person.name.trim().isEmpty) {
      throw const Failure(kind: FailureKind.invalidHr, code: 'blank_name');
    }
    final id = person.id.isEmpty ? _id() : person.id;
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
  final sentToServer = <String>[];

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
      HrAdvisorThread(id: e.key, title: e.value.first.content, local: e.key.startsWith('local-')),
  ];

  @override
  Future<List<HrAdvisorMessage>> advisorMessages(String threadId) async =>
      threads[threadId] ?? const [];

  HrAdvisorReply _file(String? thread, String text, String reply, {required bool local}) {
    final id = thread ?? (local ? 'local-${_id()}' : 'conv-${_id()}');
    threads.putIfAbsent(id, () => []).addAll([
      HrAdvisorMessage(role: 'user', content: text),
      HrAdvisorMessage(role: 'assistant', content: reply),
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
    );
  }

  @override
  Future<HrAdvisorReply> advisorSend(String? threadId, String text, String lang) async {
    if (_crisis(text)) {
      return HrAdvisorReply(
        kind: 'crisis',
        reply: lang == 'fr'
            ? 'Au Canada, appelez ou textez le 988.'
            : 'In Canada, call or text 988.',
        others: false,
        legalBasis: const [],
        notes: const [],
        professionalReview: false,
      );
    }
    if (brain == 'device') throw const Failure(kind: FailureKind.rejected, code: 'use_device');
    if (offline) throw const Failure(kind: FailureKind.offline, code: '');
    sentToServer.add(text);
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
  Future<void> forgetAdvisorThread(String threadId) async => threads.remove(threadId);

  @override
  Future<SyncResult> sync() async {
    asked.add('sync');
    if (offline) throw const Failure(kind: FailureKind.offline, code: '');
    var pushed = 0;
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
}
