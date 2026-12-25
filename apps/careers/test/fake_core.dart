// An in-memory core for widget tests. It keeps the few rules a screen's test
// leans on (a profile before applying, once per posting, a withdrawn one
// closed, the crisis rule before any model) with the core's own codes; the
// rules themselves are tested in Rust (`careers.rs`, `careers_claire.rs`).

import 'dart:typed_data';

import 'package:dutiva_assistant/stand_in.dart';
import 'package:dutiva_careers/core_port.dart';
import 'package:dutiva_careers/device_model.dart';
import 'package:dutiva_device_ai/dutiva_device_ai.dart' as ai;

/// A device whose model answers at once, or has none.
class FakeDeviceModels implements DeviceModels {
  FakeDeviceModels({this.hasModel = true});
  bool hasModel;
  final asked = <List<CareersChatLine>>[];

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
  Future<String> answer(List<CareersChatLine> lines, {required String lang}) async {
    models.asked.add(lines);
    return 'Lead with the ovens you ran.';
  }
}

Failure refuse(String code) => Failure(kind: FailureKind.invalidCareers, code: code);

CareersPosting posting(
  String id,
  String title, {
  String employer = 'Maple Bakery',
  String location = 'Ottawa, ON',
  String? salary,
}) => CareersPosting(
  id: id,
  slug: id,
  organizationName: employer,
  title: title,
  department: 'Kitchen',
  location: location,
  employment: 'Full-time',
  description: 'Bake bread before dawn.',
  requirements: const ['Sourdough'],
  responsibilities: const ['Run the ovens'],
  benefits: const ['Dental'],
  salaryMin: salary,
  salaryPeriod: 'year',
  posted: '2026-11-20T00:00:00Z',
  workplace: location.contains('Remote') ? 'remote' : 'onsite',
);

class FakeCore implements CorePort {
  FakeCore({this.signedIn, List<CareersPosting>? postings, this.offline = false})
    : postings = postings ?? [];

  String? signedIn;
  bool offline;
  final List<CareersPosting> postings;
  CareersProfile? me;
  final apps = <CareersApplication>[];
  final asked = <String>[];
  String brain = 'dutiva';
  bool shares = false;
  final threads = <String, List<CareersClaireMessage>>{};
  CareersAgentSettings agent = const CareersAgentSettings(
    enabled: false,
    autonomy: 'review',
    keywords: [],
    locations: [],
    remoteOk: true,
    minMatchScore: 70,
    boards: [],
    dailyApplyCap: 5,
    pendingSync: false,
  );
  final packages = <CareersAgentApplication>[];
  final toolLangs = <String>[];
  var _ids = 0;
  String _id() => 'id-${++_ids}';

  void _online() {
    if (offline) throw const Failure(kind: FailureKind.offline, code: '');
  }

  @override
  Future<String?> signedInEmail() async => signedIn;
  @override
  Future<void> requestCode(String email) async => _online();
  @override
  Future<void> verifyCode(String email, String code) async {
    _online();
    if (code != '123456') throw const Failure(kind: FailureKind.rejected, code: 'invalid_code');
    signedIn = email;
  }

  @override
  Future<void> acceptLink(String url) async {
    _online();
    if (!url.contains('access_token=')) {
      throw const Failure(kind: FailureKind.rejected, code: 'bad_link');
    }
    signedIn ??= 'linked@example.com';
  }

  @override
  Future<void> signOut() async {
    signedIn = null;
    me = null;
    apps.clear();
  }

  @override
  Future<SyncResult> sync() async {
    _online();
    asked.add('sync');
    return const SyncResult(pushed: 0, rejected: 0, accounts: 0, events: 0);
  }

  @override
  Future<CareersProfile?> profile() async => me;
  @override
  Future<String> saveProfile(CareersProfile p) async {
    if (p.name.trim().isEmpty) throw refuse('blank_name');
    if (!p.email.contains('@')) throw refuse('bad_email');
    final id = p.id.isEmpty ? _id() : p.id;
    me = CareersProfile(
      id: id,
      name: p.name.trim(),
      email: p.email.trim(),
      phone: p.phone,
      location: p.location,
      headline: p.headline,
      summary: p.summary,
      resumeText: p.resumeText,
      coverLetter: p.coverLetter,
      linkedin: p.linkedin,
      website: p.website,
      currentRole: p.currentRole,
      yearsExperience: p.yearsExperience,
      workAuthorization: p.workAuthorization,
      pendingSync: true,
    );
    asked.add('profile ${p.name.trim()}');
    return id;
  }

  @override
  CareersResumeFields readResume(String name, Uint8List bytes) {
    if (!name.endsWith('.txt') && !name.endsWith('.pdf')) throw refuse('unsupported_file');
    return CareersResumeFields(
      text: String.fromCharCodes(bytes),
      name: 'Jane Tremblay',
      email: 'jane@example.com',
      headline: 'Pastry chef',
    );
  }

  @override
  CareersProfile prefill(CareersProfile p, CareersResumeFields r) => CareersProfile(
    id: p.id,
    name: p.name.isEmpty ? r.name ?? '' : p.name,
    email: p.email.isEmpty ? r.email ?? '' : p.email,
    phone: p.phone,
    location: p.location,
    headline: p.headline.isEmpty ? r.headline ?? '' : p.headline,
    summary: p.summary,
    resumeText: r.text,
    coverLetter: p.coverLetter,
    linkedin: p.linkedin,
    website: p.website,
    currentRole: p.currentRole,
    yearsExperience: p.yearsExperience,
    workAuthorization: p.workAuthorization,
    pendingSync: false,
  );

  @override
  Future<List<CareersPosting>> board(CareersBoardFilter f, String today) async => [
    for (final p in postings)
      if (f.query.isEmpty || p.title.toLowerCase().contains(f.query.toLowerCase()))
        if (f.workplace.isEmpty || p.workplace == f.workplace) p,
  ];

  @override
  Future<CareersFacets> facets(String today) async => CareersFacets(
    locations: {for (final p in postings) p.location}.toList(),
    employers: {for (final p in postings) p.organizationName}.toList(),
    departments: {for (final p in postings) p.department}.toList(),
    workplaces: {for (final p in postings) p.workplace}.toList(),
    salaryBands: Uint32List.fromList(postings.any((p) => p.salaryMin != null) ? [50000] : []),
  );

  @override
  Future<CareersPosting?> posting(String id) async => postings.where((p) => p.id == id).firstOrNull;

  @override
  Future<List<CareersApplication>> applications() async => List.of(apps);

  @override
  Future<String> apply(String postingId, String? coverLetter, String resume, String today) async {
    if (me == null) throw refuse('no_profile');
    if (apps.any((a) => a.postingId == postingId)) throw refuse('already_applied');
    final p = postings.firstWhere((x) => x.id == postingId);
    final id = _id();
    apps.insert(
      0,
      CareersApplication(
        id: id,
        postingId: postingId,
        postingTitle: p.title,
        organizationName: p.organizationName,
        status: 'submitted',
        appliedAt: '',
        coverLetter: coverLetter,
        resume: resume.isEmpty ? me!.resumeText : resume,
        mayWithdraw: true,
        pendingSync: true,
      ),
    );
    asked.add('apply $postingId');
    return id;
  }

  @override
  Future<void> withdraw(String id) async {
    final i = apps.indexWhere((a) => a.id == id);
    final a = apps[i];
    if (!a.mayWithdraw) throw refuse('application_closed');
    apps[i] = CareersApplication(
      id: a.id,
      postingId: a.postingId,
      postingTitle: a.postingTitle,
      organizationName: a.organizationName,
      status: 'withdrawn',
      appliedAt: a.appliedAt,
      coverLetter: a.coverLetter,
      resume: a.resume,
      mayWithdraw: false,
      pendingSync: true,
    );
    asked.add('withdraw $id');
  }

  @override
  Future<void> useServerRow(String kind, String id) async {
    asked.add('use server $kind $id');
    if (kind == 'profile' && me?.id == id) {
      final p = me!;
      me = CareersProfile(
        id: p.id,
        name: p.name,
        email: p.email,
        phone: p.phone,
        location: p.location,
        headline: 'Dutiva’s version',
        summary: p.summary,
        resumeText: p.resumeText,
        coverLetter: p.coverLetter,
        linkedin: p.linkedin,
        website: p.website,
        currentRole: p.currentRole,
        yearsExperience: p.yearsExperience,
        workAuthorization: p.workAuthorization,
        pendingSync: false,
      );
    }
  }

  @override
  Future<void> keepLocalRow(String kind, String id) async {
    asked.add('keep local $kind $id');
    if (kind == 'profile' && me?.id == id) {
      final p = me!;
      me = CareersProfile(
        id: p.id,
        name: p.name,
        email: p.email,
        phone: p.phone,
        location: p.location,
        headline: p.headline,
        summary: p.summary,
        resumeText: p.resumeText,
        coverLetter: p.coverLetter,
        linkedin: p.linkedin,
        website: p.website,
        currentRole: p.currentRole,
        yearsExperience: p.yearsExperience,
        workAuthorization: p.workAuthorization,
        pendingSync: true,
      );
    }
  }

  @override
  Future<String> exportJson() async => '{"product": "Dutiva Careers"}';
  bool deleteIncomplete = false;

  @override
  Future<void> deleteAccount() async {
    asked.add('delete account');
    signedIn = null;
    me = null;
    apps.clear();
    if (deleteIncomplete) {
      throw const Failure(kind: FailureKind.rejected, code: 'delete_incomplete');
    }
  }

  @override
  Future<void> deleteProfile() async {
    _online();
    if (me == null) throw refuse('no_profile');
    me = null;
    apps.clear();
    asked.add('delete profile');
  }

  @override
  Future<CareersAgentSettings> agentSettings() async => agent;
  @override
  Future<void> saveAgentSettings(CareersAgentSettings s) async {
    for (final b in s.boards) {
      if (!b.startsWith('greenhouse:') && !b.startsWith('lever:')) throw refuse('bad_board');
    }
    if (s.dailyApplyCap < 1 || s.dailyApplyCap > 25) throw refuse('bad_number');
    final cap = agent.autoSubmitConsentedCap;
    if (s.autonomy == 'auto_submit' && (cap == null || s.dailyApplyCap > cap)) {
      throw refuse('consent_needed');
    }
    agent = CareersAgentSettings(
      enabled: s.enabled,
      autonomy: s.autonomy,
      keywords: s.keywords,
      locations: s.locations,
      remoteOk: s.remoteOk,
      minMatchScore: s.minMatchScore,
      boards: s.boards,
      dailyApplyCap: s.dailyApplyCap,
      autoSubmitConsentedAt: agent.autoSubmitConsentedAt,
      autoSubmitConsentedCap: cap,
      pendingSync: true,
    );
    asked.add('agent ${s.enabled} ${s.autonomy} ${s.boards.join(',')}');
  }

  @override
  Future<List<CareersAgentApplication>> agentApplications() async => List.of(packages);
  @override
  Future<void> agentSkip(String id) async => asked.add('skip $id');
  @override
  Future<CareersAgentScan> agentScan() async {
    _online();
    return const CareersAgentScan(discovered: 3, scored: 3, prepared: 1, submitted: 0, errors: 0);
  }

  @override
  Future<void> consentAutoSubmit(String version, int dailyCap) async {
    if (version != '2026-11-27') throw refuse('bad_consent');
    asked.add('consent $version $dailyCap');
    agent = CareersAgentSettings(
      enabled: agent.enabled,
      autonomy: 'auto_submit',
      keywords: agent.keywords,
      locations: agent.locations,
      remoteOk: agent.remoteOk,
      minMatchScore: agent.minMatchScore,
      boards: agent.boards,
      dailyApplyCap: dailyCap,
      autoSubmitConsentedAt: '2026-11-27T12:00:00Z',
      autoSubmitConsentedCap: dailyCap,
      pendingSync: true,
    );
  }

  @override
  Future<void> withdrawAutoSubmit() async {
    asked.add('withdraw consent');
    agent = CareersAgentSettings(
      enabled: agent.enabled,
      autonomy: 'review',
      keywords: agent.keywords,
      locations: agent.locations,
      remoteOk: agent.remoteOk,
      minMatchScore: agent.minMatchScore,
      boards: agent.boards,
      dailyApplyCap: agent.dailyApplyCap,
      pendingSync: true,
    );
  }

  @override
  Future<String> agentSubmit(String id) async {
    _online();
    asked.add('submit $id');
    return 'manual_required';
  }

  @override
  Future<CareersToolResult> tool(
    String tool,
    String title,
    String description,
    List<String> requirements,
    String resume,
    String lang,
  ) async {
    _online();
    if (title.trim().isEmpty || description.trim().isEmpty) throw refuse('blank_job');
    toolLangs.add(lang);
    asked.add('tool $tool $title');
    return switch (tool) {
      'match-score' => const CareersToolResult(
        tool: 'match-score',
        score: 82,
        suggestions: ['Name the ovens you ran'],
        questions: [],
        talkingPoints: [],
      ),
      'cover-letter' => const CareersToolResult(
        tool: 'cover-letter',
        text: 'Dear Maple Bakery,',
        suggestions: [],
        questions: [],
        talkingPoints: [],
      ),
      _ => const CareersToolResult(
        tool: 'interview-prep',
        suggestions: [],
        questions: ['Why sourdough?'],
        talkingPoints: ['Ten years'],
      ),
    };
  }

  @override
  Future<String> claireBrain() async => brain;
  @override
  Future<void> setClaireBrain(String b) async => brain = b;
  @override
  Future<bool> claireSharesProfile() async => shares;
  @override
  Future<void> setClaireSharesProfile(bool on) async => shares = on;
  @override
  Future<CareersOwnModel?> claireOwnModel() async => null;
  @override
  Future<void> setClaireOwnModel(String url, String model, String? key) async {}
  @override
  Future<void> clearClaireOwnModel() async {}
  @override
  Future<List<String>> claireOwnProbe(String url, String? key) async => const [];
  @override
  Future<List<CareersClaireThread>> claireThreads() async => [
    for (final e in threads.entries)
      CareersClaireThread(
        id: e.key,
        title: e.value.first.content,
        local: e.key.startsWith('local-'),
      ),
  ];
  @override
  Future<List<CareersClaireMessage>> claireMessages(String threadId) async =>
      threads[threadId] ?? const [];
  @override
  Future<void> claireRefresh() async => _online();

  bool _crisis(String text) => RegExp('suicide|kill myself', caseSensitive: false).hasMatch(text);

  CareersClaireReply _keep(String id, String text, String reply) {
    (threads[id] ??= []).addAll([
      CareersClaireMessage(role: 'user', content: text),
      CareersClaireMessage(role: 'assistant', content: reply),
    ]);
    return CareersClaireReply(
      kind: 'reply',
      threadId: id,
      reply: reply,
      others: false,
      suggests: const ['Practise the answer'],
      sources: const [
        CareersClaireSource(label: '"Head baker" at Maple Bakery', url: 'https://example.com/job'),
      ],
    );
  }

  @override
  Future<CareersClaireReply> claireSend(String? threadId, String text, String lang) async {
    if (_crisis(text)) {
      return const CareersClaireReply(
        kind: 'crisis',
        reply: 'It sounds like this is a very hard moment. Call or text 988.',
        others: false,
        suggests: [],
        sources: [],
      );
    }
    if (brain == 'device') throw const Failure(kind: FailureKind.rejected, code: 'use_device');
    _online();
    asked.add('claire $text');
    return _keep(threadId ?? 'default', text, 'Lead with the ovens you ran.');
  }

  @override
  Future<CareersClaireTurn> claireLocalTurn(String? threadId, String text, String lang) async {
    if (_crisis(text)) {
      return const CareersClaireTurn(
        kind: 'crisis',
        others: false,
        crisisReply: 'Call or text 988.',
        lines: [],
      );
    }
    return CareersClaireTurn(
      kind: 'turn',
      others: false,
      lines: [
        const CareersChatLine(role: 'system', content: 'You are Claire'),
        CareersChatLine(role: 'user', content: text),
      ],
    );
  }

  @override
  Future<CareersClaireReply> claireLocalAnswer(String? threadId, String text, String reply) async =>
      _keep(threadId ?? 'local-1', text, reply);

  @override
  Future<void> forgetClaireThread(String threadId) async => threads.remove(threadId);

  // ── Claire's suggestions (ADR-0034): the queue is the shared stand-in;
  // each package awaiting the candidate is what the core would have found.
  // Approving sends it, declining skips it.

  final _assistant = AgentStandIn(now: () => '2026-11-23T12:00:00Z')..chosen = true;

  String get assistantLevel => _assistant.level;
  set assistantLevel(String value) => _assistant.level = value;
  bool get assistantChosen => _assistant.chosen;
  set assistantChosen(bool value) => _assistant.chosen = value;
  bool get assistantPaused => _assistant.paused;
  set assistantPaused(bool value) => _assistant.paused = value;

  Iterable<AgentCandidate> _assistantFound() sync* {
    for (final a in packages.where((a) => a.awaiting)) {
      yield AgentCandidate(
        id: 'p-${a.id}',
        kind: 'send',
        action: 'careers.send_package',
        dedupe: a.id,
        subject: [a.id],
        args: [a.title, a.company, a.matchScore?.toString() ?? ''],
      );
    }
  }

  @override
  Future<AgentSettings> assistantSettings() async => _assistant.settings();
  @override
  Future<AgentSettings> assistantSetLevel(String level) async => _assistant.setLevel(level);
  @override
  Future<AgentSettings> assistantSetPaused(bool paused) async => _assistant.setPaused(paused);
  @override
  Future<AgentProposal> assistantLater(String id) async => _assistant.later(id);
  @override
  Future<AgentSettings> assistantMute(String id) => _assistant.mute(id);
  @override
  Future<AgentSettings> assistantUnmute(String action) async => _assistant.unmute(action);
  @override
  Future<AgentSettings> assistantSetWeekly(int? day) async => _assistant.setWeekly(day);
  @override
  Future<AgentRun> assistantRun() async => _assistant.look(_assistantFound(), asked: false);
  @override
  Future<AgentRun> assistantAsk() async => _assistant.look(_assistantFound(), asked: true);
  @override
  Future<List<AgentProposal>> assistantProposals() async => _assistant.pending();
  @override
  Future<List<AgentProposal>> assistantLog(int limit) async => _assistant.log(limit);
  @override
  Future<AgentProposal> assistantApprove(String id) =>
      _assistant.approve(id, (p) => agentSubmit(p.subject.first));
  @override
  Future<AgentProposal> assistantDecline(String id) =>
      _assistant.decline(id, (p) => agentSkip(p.subject.first));
  @override
  Future<AgentProposal> assistantUndo(String id) => _assistant.undo(id);
}
