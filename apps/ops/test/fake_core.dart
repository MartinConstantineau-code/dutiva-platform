// The widget tests' core: the test-only core double (`test/local_core.dart`), with what
// a screen's test leans on that only the server or a model would answer
// (Helm's scripted turns, invitations, workflow runs, the export, leaving
// for good). The rules themselves are tested in Rust (`ops.rs` and its
// modules).

import 'dart:convert';

import 'package:dutiva_device_ai/dutiva_device_ai.dart' as ai;
import 'package:dutiva_ops/core_port.dart';
import 'package:dutiva_ops/device_model.dart';

import 'local_core.dart';

export 'local_core.dart';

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

class FakeCore extends LocalCore {
  FakeCore({
    super.signedIn,
    super.organization,
    super.role,
    super.granted,
    super.expired,
    super.expiresAt,
    super.offline,
  }) : super(myEmail: 'ada@maple.ca', joinedAt: '2026-11-01T12:00:00Z');

  static const me = LocalCore.me;
  static Failure no(String code) => LocalCore.no(code);

  /// Exports taken (each one a row in the trail on a real sync).
  int exports = 0;

  /// Deleting the account is refused: the only owner of an organization
  /// with other members.
  bool lastOwnerOnDelete = false;
  bool deleteIncomplete = false;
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

  @override
  Future<void> requestCode(String email) async {
    if (offline) throw LocalCore.offlineFailure;
  }

  @override
  Future<void> verifyCode(String email, String code) async {
    if (code != '123456') throw const Failure(kind: FailureKind.rejected, code: 'otp_expired');
    signedIn = email;
  }

  @override
  Future<void> signOut() async {
    await super.signOut();
    proposalList.clear();
    threads.clear();
  }

  @override
  Future<String> invite(String email, String role, List<String> modules, String? expires) async {
    if (offline) throw LocalCore.offlineFailure;
    if (!manages) throw no('not_allowed');
    if (!RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(email)) throw no('bad_email');
    if (role == 'owner') throw no('bad_role');
    if ((role == 'consultant') != modules.isNotEmpty) throw no('bad_modules');
    if (teamList.any((m) => m.email == email.toLowerCase())) throw no('already_member');
    if (invitationList.any((i) => i.email == email.toLowerCase())) throw no('already_invited');
    final id = newId();
    invitationList.add(
      OpsInvitation(
        id: id,
        email: email.toLowerCase(),
        role: role,
        grantedModules: modules,
        accessExpiresAt: expires,
        createdAt: nowIso,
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
        if (readModules.contains('relationships'))
          'relationships': {
            'crm_companies': [
              for (final c in companyList) {'id': c.id, 'name': c.name},
            ],
          },
        if (readModules.contains('finance'))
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
      if (readModules.contains('relationships') && companyList.isNotEmpty)
        OpsExportFile(
          name: 'crm_companies.csv',
          mime: 'text/csv',
          text: 'id,name\r\n${[for (final c in companyList) '${c.id},${c.name}\r\n'].join()}',
        ),
    ];
  }

  /// The server's `ops_start_workflow`, as the fake writes it.
  @override
  Future<String> startWorkflow(String workflowId, String? subjectType, String? subjectId) async {
    writes('work');
    if (offline) throw LocalCore.offlineFailure;
    final w = workflowList.where((x) => x.id == workflowId).firstOrNull;
    if (w == null) throw no('not_found');
    if (!w.active) throw no('workflow_paused');
    if (w.steps.isEmpty) throw no('no_steps');
    if ((subjectType == null) != (subjectId == null)) throw no('bad_subject');
    final run = newId();
    runList.insert(
      0,
      OpsWorkflowRun(
        id: run,
        workflowId: workflowId,
        firedAt: nowIso,
        status: 'done',
        subjectType: subjectType,
        subjectId: subjectId,
        createdBy: 'u-me',
      ),
    );
    for (final step in w.steps) {
      taskList.add(
        OpsTask(
          id: newId(),
          title: step,
          status: 'open',
          priority: 'normal',
          sourceType: 'workflow_run',
          sourceId: run,
          recurrenceUnit: '',
          overdue: false,
          createdAt: nowIso,
          activationPreview: false,
          pendingSync: false,
        ),
      );
    }
    return run;
  }

  // ------------------------------------------------------------ Helm

  static Failure rejected(String code) => Failure(kind: FailureKind.rejected, code: code);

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
        at: nowIso,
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
    online();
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
    online();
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
    online();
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
    online();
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
                createdAt: nowIso,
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
            final id = keep(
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
                createdAt: nowIso,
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
    online();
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
    online();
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
            if (at >= 0) draftList[at] = draftOf(draftList[at], o.refId!, status: 'dismissed');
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
    online();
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
    if (!threadId.startsWith('local-')) online();
    threads[threadId]!.title = title.trim();
  }

  @override
  Future<void> helmClearThread(String threadId) async {
    if (!threadId.startsWith('local-')) online();
    threads[threadId]!.messages.clear();
  }

  @override
  Future<void> helmDeleteThread(String threadId) async {
    if (!threadId.startsWith('local-')) online();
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
    decidedAt: nowIso,
    error: error,
    mayConfirm: p.mayConfirm,
    mayDismiss: p.mayDismiss,
  );

  @override
  Future<OpsHelmSettled> helmConfirm(String proposalId) async {
    if ({'viewer', 'consultant'}.contains(role)) throw rejected('not_in_tier');
    online();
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
        id: newId(),
        title: p.summaryEn,
        status: 'open',
        priority: 'normal',
        recurrenceUnit: '',
        overdue: false,
        createdAt: nowIso,
        activationPreview: false,
        pendingSync: false,
      ),
    );
    return OpsHelmSettled(proposalId: p.id, status: 'executed');
  }

  @override
  Future<OpsHelmSettled> helmDismiss(String proposalId) async {
    online();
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
    writes('relationships');
    online();
    helmAsked.add('draft-comms');
    final id = keep(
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
        createdAt: nowIso,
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
    writes('records');
    online();
    helmAsked.add('draft-document');
    final id = keep(
      documentList,
      '',
      (id) => OpsDocument(
        id: id,
        title: title.trim(),
        folderPath: '/',
        tags: const [],
        kind: documentKind ?? 'other',
        status: 'draft',
        createdAt: nowIso,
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
    writes('work');
    online();
    helmAsked.add('draft-plan');
    final id = keep(
      planList,
      '',
      (id) => OpsPlan(
        id: id,
        title: 'Open the office',
        status: 'proposed',
        origin: 'helm',
        createdAt: nowIso,
        pendingSync: false,
      ),
      (x) => x.id,
    );
    for (final (i, (t, d)) in [('Sign the lease', 0), ('Hire a lead', 14)].indexed) {
      stepList.add(
        OpsPlanStep(
          id: newId(),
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
    online();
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
    online();
    keptMemories.add(id);
  }

  @override
  Future<void> helmForgetMemory(String id) async {
    online();
    forgottenMemories.add(id);
  }

  @override
  Future<OpsHelmSummary> helmSummary(String scope, String lang) async {
    online();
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
    online();
    closing = true;
    purgeAfter = '2026-12-23T12:00:00Z';
    return doorNow;
  }

  @override
  Future<OpsDoor> cancelCloseOrganization() async {
    if (role != 'owner') throw no('not_allowed');
    if (!closing) throw no('not_closing');
    online();
    closing = false;
    purgeAfter = null;
    return doorNow;
  }

  @override
  Future<List<String>> deleteAccount() async {
    online();
    if (lastOwnerOnDelete) throw no('last_owner');
    accountDeleted = true;
    await signOut();
    if (deleteIncomplete) {
      throw const Failure(kind: FailureKind.rejected, code: 'delete_incomplete');
    }
    return const [];
  }

  @override
  Future<List<OpsMembership>> deleteAccountBlockers() async =>
      lastOwnerOnDelete ? [?membershipNow] : const [];
}
