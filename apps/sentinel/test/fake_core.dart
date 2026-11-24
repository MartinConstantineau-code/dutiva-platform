// An in-memory core for widget tests. It keeps the few rules a screen's
// test leans on (a lowercase identifier, a probe policy widened only by an
// admin, triage that never resolves, the last owner) with the core's own
// codes; the rules themselves are tested in Rust (`sentinel_tests.rs`).

import 'dart:typed_data';

import 'package:dutiva_device_ai/dutiva_device_ai.dart' as ai;
import 'package:dutiva_sentinel/core_port.dart';
import 'package:dutiva_sentinel/device_model.dart';

/// A device whose model answers at once, or has none.
class FakeDeviceModels implements DeviceModels {
  FakeDeviceModels({this.hasModel = true});
  bool hasModel;
  final asked = <List<SentinelChatLine>>[];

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
  Future<String> answer(List<SentinelChatLine> lines, {required String lang}) async {
    models.asked.add(lines);
    return 'DMARC tells receivers what to do with mail that fails.';
  }
}

Failure refuse(String code) => Failure(kind: FailureKind.invalidSentinel, code: code);

class FakeCore implements CorePort {
  FakeCore({this.signedIn, this.organization, this.role = 'owner', this.offline = false});

  String? signedIn;
  String? organization;
  String role;
  bool offline;
  int scanMaxTier = 1;
  String? deletionRequestedAt;

  final assetList = <SentinelAsset>[];
  final checkList = <SentinelCheck>[];
  final watchList = <SentinelWatchItem>[];
  final findingList = <SentinelFinding>[];
  final eventList = <SentinelFindingEvent>[];
  final acceptList = <SentinelRiskAccept>[];
  final attestationList = <SentinelAttestation>[];
  final markList = <SentinelPostureMark>[];
  final runList = <SentinelSweepRun>[];
  final suggestionList = <SentinelSuggestion>[];
  final intelList = <SentinelIntelItem>[];
  final controlList = <SentinelControl>[];
  final importList = <SentinelImport>[];
  final probeList = <SentinelProbeRun>[];
  final proofList = <SentinelAddressProof>[];
  final teamList = <SentinelTeamMember>[];
  final inviteList = <SentinelInvite>[];
  final calls = <String>[];
  int _ids = 0;

  String _id() => '00000000-0000-4000-8000-${(++_ids).toString().padLeft(12, '0')}';

  bool get _manages => role == 'owner' || role == 'admin';

  SentinelMembership? get _membership => organization == null
      ? null
      : SentinelMembership(
          organizationId: 'org-1',
          name: organization!,
          role: role,
          scanMaxTier: scanMaxTier,
          deletionRequestedAt: deletionRequestedAt,
          manages: _manages,
        );

  SentinelDoor get _door =>
      SentinelDoor(needsOrganization: organization == null, memberships: [?_membership]);

  void _online() {
    if (offline) throw Failure(kind: FailureKind.offline, code: '');
  }

  @override
  Future<String?> signedInEmail() async => signedIn;
  @override
  Future<void> requestCode(String email) async => _online();
  @override
  Future<void> verifyCode(String email, String code) async {
    _online();
    if (code != '123456') throw Failure(kind: FailureKind.rejected, code: 'otp_expired');
    signedIn = email;
  }

  @override
  Future<void> signOut() async {
    signedIn = null;
    organization = null;
  }

  @override
  Future<SyncResult> sync() async {
    _online();
    // The server accepts what was queued.
    for (var i = 0; i < assetList.length; i++) {
      final a = assetList[i];
      if (!a.pendingSync) continue;
      assetList[i] = SentinelAsset(
        id: a.id,
        kind: a.kind,
        identifier: a.identifier,
        verification: a.verification,
        criticality: a.criticality,
        stack: a.stack,
        probeMaxTier: a.probeMaxTier,
        probePorts: a.probePorts,
        internal: a.internal,
        tags: a.tags,
        note: a.note,
        source: a.source,
        archivedAt: a.archivedAt,
        pendingSync: false,
      );
    }
    return const SyncResult(pushed: 0, rejected: 0, accounts: 0, events: 0);
  }

  @override
  Future<SentinelDoor> door() async => _door;
  @override
  Future<SentinelDoor> createOrganization(String name) async {
    if (name.trim().isEmpty) throw refuse('blank_name');
    organization = name.trim();
    role = 'owner';
    return _door;
  }

  @override
  Future<SentinelDoor> leaveOrganization() async {
    if (role == 'owner') throw refuse('last_owner');
    organization = null;
    return _door;
  }

  @override
  Future<List<SentinelMembership>> memberships() async => [?_membership];
  @override
  Future<SentinelMembership?> activeMembership() async => _membership;
  @override
  Future<void> setActiveOrganization(String organizationId) async {}

  @override
  Future<List<SentinelAsset>> assets({bool includeArchived = false}) async => [
    for (final a in assetList)
      if (includeArchived || a.archivedAt == null) a,
  ];

  @override
  Future<String> saveAsset(SentinelAsset a) async {
    final before = assetList.where((x) => x.id == a.id).firstOrNull;
    final identifier = before?.identifier ?? a.identifier.trim().toLowerCase();
    if (identifier.isEmpty || (a.kind == 'domain' && !identifier.contains('.'))) {
      throw refuse('bad_identifier');
    }
    final widens =
        a.probeMaxTier > (before?.probeMaxTier ?? 0) ||
        a.probePorts.any((p) => !(before?.probePorts ?? Uint32List(0)).contains(p)) ||
        a.internal != (before?.internal ?? false);
    if (widens && !_manages) throw refuse('admin_only');
    final id = before?.id ?? _id();
    final saved = SentinelAsset(
      id: id,
      kind: a.kind,
      identifier: identifier,
      verification: before?.verification ?? 'unverified',
      verificationMethod: before?.verificationMethod,
      verifiedAt: before?.verifiedAt,
      criticality: a.criticality,
      stack: a.stack,
      probeMaxTier: a.probeMaxTier,
      probePorts: a.probePorts,
      internal: a.internal,
      tags: a.tags,
      note: a.note,
      source: 'manual',
      archivedAt: a.archivedAt,
      pendingSync: true,
    );
    assetList
      ..removeWhere((x) => x.id == id)
      ..add(saved);
    return id;
  }

  @override
  Future<void> archiveAsset(String id, bool archived) async {
    final a = assetList.firstWhere((x) => x.id == id);
    assetList[assetList.indexOf(a)] = SentinelAsset(
      id: a.id,
      kind: a.kind,
      identifier: a.identifier,
      verification: a.verification,
      criticality: a.criticality,
      stack: a.stack,
      probeMaxTier: a.probeMaxTier,
      probePorts: a.probePorts,
      internal: a.internal,
      tags: a.tags,
      note: a.note,
      source: a.source,
      archivedAt: archived ? '2026-11-23T12:00:00Z' : null,
      pendingSync: true,
    );
  }

  @override
  Future<void> deleteAsset(String id) async {
    if (!_manages) throw refuse('admin_only');
    assetList.removeWhere((a) => a.id == id);
  }

  @override
  Future<List<SentinelVerification>> verifications(String assetId) async => const [];
  @override
  Future<List<SentinelAddressProof>> addressProofs(String assetId) async => [
    for (final p in proofList)
      if (p.assetId == assetId) p,
  ];

  @override
  Future<SentinelChallenge> startVerification(String assetId, String method) async {
    _online();
    calls.add('start:$method');
    final a = assetList.firstWhere((x) => x.id == assetId);
    return SentinelChallenge(
      verificationId: 'v-1',
      token: 'ab' * 20,
      recordName: method == 'dns_txt' ? '_sentinel-verify.${a.identifier}' : null,
      recordValue: method == 'dns_txt' ? 'sentinel-verification=${'ab' * 20}' : null,
      filePath: method == 'file_challenge' ? '/.well-known/sentinel-verify.txt' : null,
      expiresAt: '2026-11-25T12:00:00Z',
    );
  }

  @override
  Future<SentinelVerifyOutcome> checkVerification(String assetId) async {
    _online();
    calls.add('check');
    return const SentinelVerifyOutcome(verified: false, result: 'not_found', provenAddresses: []);
  }

  @override
  Future<SentinelGate> gate(String assetId, String checkKind) async =>
      const SentinelGate(allowed: true, tier: 0, allowedTier: 1);

  @override
  Future<List<SentinelCheck>> checks() async => [...checkList];
  @override
  Future<String> saveCheck(SentinelCheck c) async {
    if (c.title.trim().isEmpty) throw refuse('blank_title');
    final before = checkList.where((x) => x.id == c.id).firstOrNull;
    final probing = c.kind == 'http_surface' || c.kind == 'port_surface';
    if (c.enabled && !(before?.enabled ?? false) && probing && !_manages) {
      throw refuse('admin_only');
    }
    final id = before?.id ?? _id();
    checkList
      ..removeWhere((x) => x.id == id)
      ..add(
        SentinelCheck(
          id: id,
          kind: c.kind,
          title: c.title.trim(),
          scope: c.scope,
          params: c.params,
          enabled: c.enabled,
          cadence: c.cadence,
          template: c.template,
          pendingSync: true,
        ),
      );
    return id;
  }

  @override
  Future<void> deleteCheck(String id) async => checkList.removeWhere((c) => c.id == id);
  @override
  Future<List<SentinelAsset>> checkTargets(String checkId) async => const [];

  @override
  Future<List<SentinelWatchItem>> watchItems() async => [...watchList];
  @override
  Future<String> saveWatchItem(SentinelWatchItem w) async {
    if (w.value.trim().isEmpty) throw refuse('blank_value');
    final id = _id();
    watchList.add(
      SentinelWatchItem(
        id: id,
        kind: w.kind,
        value: w.value.trim(),
        minSeverity: w.minSeverity,
        pendingSync: true,
      ),
    );
    return id;
  }

  @override
  Future<void> deleteWatchItem(String id) async => watchList.removeWhere((w) => w.id == id);

  @override
  Future<List<SentinelFinding>> findings() async => [...findingList];
  @override
  Future<List<SentinelFindingEvent>> findingEvents(String findingId) async => [
    for (final e in eventList)
      if (e.findingId == findingId) e,
  ];

  @override
  Future<void> triage(String id, String status, String note) async {
    final f = findingList.firstWhere((x) => x.id == id);
    if (f.status == 'resolved') throw refuse('resolved');
    if (status != 'acknowledged' && status != 'dismissed') throw refuse('bad_status');
    findingList[findingList.indexOf(f)] = finding(
      id: f.id,
      status: status,
      severity: f.severity,
      title: f.titleEn,
      note: note,
      pending: true,
    );
    eventList.add(
      SentinelFindingEvent(
        id: _id(),
        findingId: id,
        at: '2026-11-23T12:00:00Z',
        fromStatus: f.status,
        toStatus: status,
        actor: 'user',
        note: note,
      ),
    );
  }

  @override
  Future<String> acceptRisk(String findingId, String reason, String expiresAt) async {
    if (!_manages) throw refuse('admin_only');
    if (reason.trim().isEmpty) throw refuse('blank_reason');
    final id = _id();
    acceptList.add(
      SentinelRiskAccept(
        id: id,
        findingId: findingId,
        reason: reason,
        expiresAt: expiresAt,
        pendingSync: true,
      ),
    );
    final f = findingList.firstWhere((x) => x.id == findingId);
    findingList[findingList.indexOf(f)] = finding(
      id: f.id,
      status: 'dismissed',
      severity: f.severity,
      title: f.titleEn,
      riskAcceptId: id,
    );
    return id;
  }

  @override
  Future<List<SentinelRiskAccept>> riskAccepts() async => [...acceptList];
  @override
  Future<void> revokeRiskAccept(String id) async {
    _online();
    final r = acceptList.firstWhere((x) => x.id == id);
    acceptList[acceptList.indexOf(r)] = SentinelRiskAccept(
      id: r.id,
      findingId: r.findingId,
      reason: r.reason,
      expiresAt: r.expiresAt,
      revokedAt: '2026-11-23T12:00:00Z',
      pendingSync: false,
    );
  }

  @override
  Future<List<SentinelIntelItem>> intel() async => [...intelList];
  @override
  Future<List<SentinelControl>> controls(String framework) async => [
    for (final c in controlList)
      if (c.framework == framework) c,
  ];

  @override
  Future<void> assessControl(String controlId, String status, String note) async {
    if (!_manages) throw refuse('admin_only');
    final c = controlList.firstWhere((x) => x.id == controlId);
    controlList[controlList.indexOf(c)] = control(
      id: c.id,
      framework: c.framework,
      code: c.code,
      title: c.titleEn,
      status: status,
      assessedBy: 'user',
      note: note,
    );
  }

  @override
  Future<List<SentinelAttestation>> attestations() async => [...attestationList];
  @override
  Future<String> saveAttestation(SentinelAttestation a) async {
    if (a.assetId == null && a.subject.trim().isEmpty) throw refuse('no_subject');
    final id = _id();
    attestationList.add(
      SentinelAttestation(
        id: id,
        assetId: a.assetId,
        subject: a.subject.trim(),
        claim: a.claim,
        attestedUntil: '2027-02-21T12:00:00Z',
        note: a.note,
        pendingSync: true,
      ),
    );
    return id;
  }

  @override
  Future<void> deleteAttestation(String id) async => attestationList.removeWhere((a) => a.id == id);
  @override
  Future<List<SentinelPostureMark>> postureMarks() async => [...markList];
  @override
  Future<List<SentinelSweepRun>> sweepRuns() async => [...runList];
  @override
  Future<List<SentinelProbeRun>> probeRuns({String? assetId}) async => [
    for (final p in probeList)
      if (assetId == null || p.assetId == assetId) p,
  ];
  @override
  Future<List<SentinelImport>> imports() async => [...importList];

  @override
  Future<SentinelWatchSummary> watchSummary(String now) async {
    final open = findingList.where(
      (f) => const {'new', 'acknowledged', 'reopened'}.contains(f.status),
    );
    int sev(String s) => open.where((f) => f.severity == s).length;
    return SentinelWatchSummary(
      mark: markList.firstOrNull,
      previousScore: markList.length > 1 ? markList[1].score : null,
      openBySeverity: Uint32List.fromList([
        sev('critical'),
        sev('high'),
        sev('medium'),
        sev('low'),
        sev('info'),
      ]),
      newToday: findingList.where((f) => f.status == 'new').length,
      reopened: findingList.where((f) => f.status == 'reopened').length,
      resolvedToday: findingList.where((f) => f.status == 'resolved').length,
      attestationsExpiring: 0,
      riskAcceptsExpiring: 0,
      pendingSuggestions: suggestionList.length,
      unverifiedAssets: assetList.where((a) => a.verification != 'verified' && !a.internal).length,
      lastRunAt: runList.firstOrNull?.startedAt,
      heartbeatLate: runList.isEmpty,
    );
  }

  @override
  Future<List<SentinelSuggestion>> suggestions() async => [...suggestionList];
  @override
  Future<void> dismissSuggestion(String id) async => suggestionList.removeWhere((s) => s.id == id);
  @override
  Future<String?> acceptSuggestion(String id) async {
    _online();
    calls.add('accept:$id');
    suggestionList.removeWhere((s) => s.id == id);
    return 'c-1';
  }

  @override
  Future<String?> runChecks() async {
    _online();
    calls.add('run');
    return 'r-1';
  }

  @override
  Future<SentinelImport> importReport(String fileName, String content) async =>
      throw refuse('bad_format');

  @override
  Future<void> setScanCeiling(int tier) async {
    _online();
    if (!_manages) throw refuse('admin_only');
    scanMaxTier = tier;
  }

  @override
  Future<List<SentinelTeamMember>> team() async {
    _online();
    return [...teamList];
  }

  @override
  Future<List<SentinelInvite>> invites() async {
    _online();
    return [...inviteList];
  }

  @override
  Future<void> invite(String email, String role) async {
    _online();
    if (!email.contains('@')) throw refuse('bad_email');
    inviteList.add(SentinelInvite(id: _id(), email: email.trim().toLowerCase(), role: role));
  }

  @override
  Future<void> withdrawInvite(String id) async => inviteList.removeWhere((i) => i.id == id);
  @override
  Future<void> setRole(String userId, String role) async {}
  @override
  Future<void> removeMember(String userId) async => teamList.removeWhere((t) => t.userId == userId);
  @override
  Future<void> requestDeletion(String typedName) async {
    if (role != 'owner') throw refuse('not_allowed');
    if (typedName.trim() != organization) throw refuse('name_mismatch');
    deletionRequestedAt = '2026-11-23T12:00:00Z';
  }

  @override
  Future<void> cancelDeletion() async => deletionRequestedAt = null;
  @override
  Future<String> exportJson() async => '{}';

  final memoryList = <SentinelMemory>[];
  bool accountDeleted = false;

  @override
  Future<List<SentinelMemory>> memories() async => [...memoryList];
  @override
  Future<String> saveMemory(SentinelMemory m) async {
    if (m.text.trim().isEmpty) throw refuse('blank_value');
    final id = _id();
    memoryList.insert(
      0,
      SentinelMemory(
        id: id,
        kind: m.kind,
        assetId: m.assetId,
        text: m.text.trim(),
        source: 'manual',
        pendingSync: true,
      ),
    );
    return id;
  }

  @override
  Future<void> deleteMemory(String id) async => memoryList.removeWhere((m) => m.id == id);
  @override
  Future<void> deleteAccount() async {
    _online();
    if (role == 'owner') throw refuse('last_owner');
    accountDeleted = true;
  }

  // Vigil.
  String brain = 'dutiva';
  SentinelOwnModel? ownModel;
  final threads = <String, List<SentinelVigilMessage>>{};
  final sent = <String>[];

  /// The names of the files each message carried.
  final sentFiles = <List<String>>[];

  String _kept(String text, List<String> names) =>
      [for (final n in names) '[Attached document: $n]', if (text.isNotEmpty) text].join('\n');

  bool _crisis(String text) => RegExp('kill myself|suicide', caseSensitive: false).hasMatch(text);

  @override
  Future<String> vigilBrain() async => brain;
  @override
  Future<void> setVigilBrain(String b) async {
    if (b == 'own' && ownModel == null) {
      throw const Failure(kind: FailureKind.rejected, code: 'no_own_model');
    }
    brain = b;
  }

  @override
  Future<SentinelOwnModel?> vigilOwnModel() async => ownModel;
  @override
  Future<void> setVigilOwnModel(String url, String model, String? key) async {
    ownModel = SentinelOwnModel(
      url: url,
      model: model,
      hasKey: key != null,
      cloud: url.startsWith('https'),
    );
  }

  @override
  Future<void> clearVigilOwnModel() async {
    ownModel = null;
    if (brain == 'own') brain = 'dutiva';
  }

  @override
  Future<List<String>> vigilOwnProbe(String url, String? key) async => ['llama3'];
  @override
  Future<List<SentinelVigilThread>> vigilThreads() async => [
    for (final MapEntry(:key, :value) in threads.entries)
      SentinelVigilThread(id: key, title: value.first.content, local: key.startsWith('local-')),
  ];
  @override
  Future<List<SentinelVigilMessage>> vigilMessages(String threadId) async =>
      threads[threadId] ?? [];

  SentinelVigilReply _crisisReply() => const SentinelVigilReply(
    kind: 'crisis',
    reply: 'In Canada, call or text 988 any time.',
    others: false,
    sources: [],
  );

  @override
  Future<SentinelVigilReply> vigilSend(
    String? threadId,
    String text,
    String lang, [
    List<SentinelAttachment> files = const [],
  ]) async {
    if (files.length > 4) throw const Failure(kind: FailureKind.rejected, code: 'attach_too_many');
    if (_crisis(text)) return _crisisReply();
    if (brain == 'device') throw const Failure(kind: FailureKind.rejected, code: 'use_device');
    _online();
    sent.add(text);
    sentFiles.add([for (final f in files) f.name]);
    final id = threadId ?? 'thread-1';
    final suggestion = 'sv-${sent.length}';
    suggestionList.add(
      SentinelSuggestion(
        id: suggestion,
        kind: 'vigil_action',
        titleEn: 'Acknowledge a finding',
        titleFr: 'Prendre un constat en compte',
        payloadJson: '{}',
        filedBy: 'vigil',
        pendingSync: false,
      ),
    );
    threads[id] = [
      ...?threads[id],
      SentinelVigilMessage(role: 'user', content: _kept(text, [for (final f in files) f.name])),
      SentinelVigilMessage(
        role: 'assistant',
        content: 'Telnet answers on 23/tcp. Close it or justify it.',
        suggestionId: suggestion,
      ),
    ];
    return SentinelVigilReply(
      kind: 'reply',
      threadId: id,
      reply: 'Telnet answers on 23/tcp.',
      others: false,
      suggestionId: suggestion,
      sources: const ['Port 23 answers'],
    );
  }

  @override
  Future<SentinelVigilTurn> vigilLocalTurn(
    String? threadId,
    String text,
    String lang, [
    List<SentinelAttachment> files = const [],
  ]) async {
    if (!_crisis(text) && files.any((f) => _image(f.name))) {
      throw const Failure(kind: FailureKind.rejected, code: 'image_dutiva_only');
    }
    if (_crisis(text)) {
      return const SentinelVigilTurn(
        kind: 'crisis',
        others: false,
        crisisReply: 'Call or text 988.',
        lines: [],
      );
    }
    return SentinelVigilTurn(
      kind: 'turn',
      others: false,
      lines: [
        const SentinelChatLine(role: 'system', content: 'You are Vigil.'),
        SentinelChatLine(role: 'user', content: text),
      ],
    );
  }

  static bool _image(String name) => RegExp(r'\.(png|jpe?g|webp|gif)$').hasMatch(name);

  @override
  Future<SentinelVigilReply> vigilLocalAnswer(
    String? threadId,
    String text,
    String reply, [
    List<String> fileNames = const [],
  ]) async {
    final id = threadId ?? 'local-1';
    threads[id] = [
      ...?threads[id],
      SentinelVigilMessage(role: 'user', content: _kept(text, fileNames)),
      SentinelVigilMessage(role: 'assistant', content: reply),
    ];
    return SentinelVigilReply(
      kind: 'reply',
      threadId: id,
      reply: reply,
      others: false,
      sources: const [],
    );
  }

  @override
  Future<void> forgetVigilThread(String threadId) async => threads.remove(threadId);
}

/// A finding as the server would have written it.
SentinelFinding finding({
  required String id,
  String status = 'new',
  String severity = 'medium',
  String title = 'DMARC is missing',
  String titleFr = 'DMARC est absent',
  String? assetId,
  String note = '',
  String? riskAcceptId,
  bool pending = false,
}) => SentinelFinding(
  id: id,
  assetId: assetId,
  kind: 'dns_record',
  severity: severity,
  status: status,
  titleEn: title,
  titleFr: titleFr,
  bodyEn: '',
  bodyFr: '',
  observed: '',
  expected: 'v=DMARC1',
  lineEn: 'No DMARC record at _dmarc.',
  lineFr: 'Aucun enregistrement DMARC à _dmarc.',
  firstSeenAt: '2026-11-22T07:30:00Z',
  lastSeenAt: '2026-11-23T07:30:00Z',
  resolvedAt: status == 'resolved' ? '2026-11-23T07:30:00Z' : null,
  triageNote: note,
  riskAcceptId: riskAcceptId,
  pendingSync: pending,
);

/// A control of the catalogue with the organization's state.
SentinelControl control({
  required String id,
  String framework = 'cybersecure_ca',
  String code = 'BC.5',
  String title = 'Strong user authentication',
  String status = 'unassessed',
  String assessedBy = 'sweep',
  String note = '',
}) => SentinelControl(
  id: id,
  framework: framework,
  code: code,
  pillar: 'Protect',
  titleEn: title,
  titleFr: 'Authentification forte des utilisateurs',
  bodyEn: 'Important accounts use multi-factor authentication.',
  bodyFr: 'Les comptes importants utilisent l’authentification multifacteur.',
  evidenceKinds: const ['attestation:mfa'],
  status: status,
  assessedBy: assessedBy,
  note: note,
  evidenceCount: 0,
  pendingSync: false,
);

/// A day's mark.
SentinelPostureMark mark(String day, int score, String band) => SentinelPostureMark(
  markDate: day,
  score: score,
  band: band,
  exposure: 90,
  vulnerabilities: 70,
  hygiene: 100,
  compliance: 60,
  critical: 0,
  high: 1,
  medium: 2,
  low: 0,
  info: 0,
);
