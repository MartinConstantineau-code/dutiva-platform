// The widget tests' core: the stand-in (`lib/local_core.dart`), with what
// a screen's test leans on that only the server or a model would answer
// (Paige's scripted turns and help, the review queue, the sweeps, the
// newsroom). The rules themselves are tested in Rust (`press.rs`).

import 'package:dutiva_device_ai/dutiva_device_ai.dart' as ai;
import 'package:dutiva_press/core_port.dart';
import 'package:dutiva_press/device_model.dart';
import 'package:dutiva_press/local_core.dart';

export 'package:dutiva_press/local_core.dart';

/// A device whose model answers at once, or has none.
class FakeDeviceModels implements DeviceModels {
  FakeDeviceModels({this.hasModel = true});
  bool hasModel;
  final asked = <List<PressChatLine>>[];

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
  Future<String> answer(List<PressChatLine> lines, {required String lang}) async {
    models.asked.add(lines);
    return 'Lead with the jobs it brings.';
  }
}

class FakeCore extends LocalCore {
  FakeCore({super.signedIn, super.organization, super.offline, super.onlyOwner});

  static const offlineFailure = LocalCore.offlineFailure;
  static Failure no(String code) => LocalCore.no(code);

  /// The tests' clock.
  @override
  String nowIso() => '2026-11-23T12:00:00Z';

  // Paige.
  String brain = 'dutiva';
  PressOwnModel? ownModel;
  final threads = <String, List<PressPaigeMessage>>{};
  final sent = <String>[];
  final sweeps = <String>[];
  bool sweepTooSoon = false;
  @override
  Future<void> requestCode(String email) async {
    if (offline) throw offlineFailure;
  }

  @override
  Future<void> verifyCode(String email, String code) async {
    if (code != '123456') throw const Failure(kind: FailureKind.rejected, code: 'otp_expired');
    signedIn = email;
  }

  @override
  Future<void> publishRelease(String id) async {
    final at = releaseList.indexWhere((x) => x.id == id);
    if (at < 0) throw no('not_found');
    final r = releaseList[at];
    if (r.newsroomState == 'published') throw no('published');
    if ([r.titleEn, r.titleFr, r.bodyEn, r.bodyFr].any((s) => s.trim().isEmpty)) {
      throw no('not_bilingual');
    }
    releaseList[at] = releaseOf(r, state: 'newsroom', newsroom: 'published', at: '2026-11-23');
  }

  @override
  Future<void> unpublishRelease(String id) async {
    final at = releaseList.indexWhere((x) => x.id == id);
    if (at < 0) throw no('not_found');
    releaseList[at] = releaseOf(releaseList[at], state: 'draft', newsroom: 'internal');
  }

  @override
  Future<String> paigeBrain() async => brain;
  @override
  Future<void> setPaigeBrain(String b) async {
    if (b == 'own' && ownModel == null) {
      throw const Failure(kind: FailureKind.rejected, code: 'no_own_model');
    }
    brain = b;
  }

  @override
  Future<PressOwnModel?> paigeOwnModel() async => ownModel;
  @override
  Future<void> setPaigeOwnModel(String url, String model, String? key) async {
    ownModel = PressOwnModel(
      url: url,
      model: model,
      hasKey: key != null,
      cloud: url.startsWith('https://'),
    );
  }

  @override
  Future<void> clearPaigeOwnModel() async => ownModel = null;
  @override
  Future<List<String>> paigeOwnProbe(String url, String? key) async => ['llama3.2'];

  @override
  Future<List<PressPaigeThread>> paigeThreads() async => [
    for (final e in threads.entries)
      PressPaigeThread(
        id: e.key,
        title: e.value.firstWhere((m) => m.role == 'user').content,
        updatedAt: '2026-11-23T12:00:00Z',
        local: e.key.startsWith('local-'),
      ),
  ];
  @override
  Future<List<PressPaigeMessage>> paigeMessages(String threadId) async =>
      List.of(threads[threadId] ?? const []);

  static bool _crisis(String text) => text.toLowerCase().contains('kill myself');

  PressPaigeReply _crisisReply(String lang) => PressPaigeReply(
    kind: 'crisis',
    reply: lang == 'fr' ? 'Au Canada, appelez ou textez le 988.' : 'In Canada, call or text 988.',
    others: false,
    sources: const [],
    suggests: const [],
  );

  void _file(String thread, String text, String reply, {PressPaigeAction? action, String? id}) {
    (threads[thread] ??= []).addAll([
      PressPaigeMessage(role: 'user', content: text),
      PressPaigeMessage(role: 'assistant', content: reply, messageId: id, action: action),
    ]);
  }

  /// The files the last message carried, and Paige's help asked for.
  List<PressAttachment> lastFiles = const [];
  final asked = <String>[];

  @override
  Future<PressPaigeReply> paigeSend(
    String? threadId,
    String text,
    String lang, [
    List<PressAttachment> files = const [],
  ]) async {
    if (_crisis(text)) return _crisisReply(lang);
    lastFiles = files;
    if (text.length > 2000) {
      throw const Failure(kind: FailureKind.rejected, code: 'message_too_long');
    }
    if (offline) throw offlineFailure;
    if (brain == 'own') return paigeLocalAnswer(threadId, text, 'From your own model.');
    if (text.isEmpty && files.isNotEmpty) {
      final thread = threadId ?? 'default';
      _file(thread, files.map((f) => '[${f.name}]').join('\n'), 'I read the file.');
      return PressPaigeReply(
        kind: 'reply',
        threadId: thread,
        reply: 'I read the file.',
        others: false,
        sources: const [],
        suggests: const [],
      );
    }
    sent.add(text);
    final thread = threadId ?? 'default';
    final id = newId();
    final contact = await saveContact(
      const PressContact(
        id: '',
        name: 'Sam Reporter',
        beat: '',
        email: '',
        note: '',
        pendingSync: false,
      ),
    );
    final action = PressPaigeAction(
      kind: 'add_contact',
      detail: 'Sam Reporter',
      ok: true,
      refId: contact,
      undone: false,
    );
    _file(thread, text, 'Pitch the business desk first.', action: action, id: id);
    return PressPaigeReply(
      kind: 'reply',
      threadId: thread,
      reply: 'Pitch the business desk first.',
      others: false,
      action: action,
      sources: const ['Toronto Star'],
      suggests: const ['Draft the pitch'],
    );
  }

  @override
  Future<PressPaigeTurn> paigeLocalTurn(
    String? threadId,
    String text,
    String lang, [
    List<PressAttachment> files = const [],
  ]) async {
    if (files.any((f) => !f.name.endsWith('.txt'))) {
      throw const Failure(kind: FailureKind.rejected, code: 'image_dutiva_only');
    }
    if (_crisis(text)) {
      return PressPaigeTurn(
        kind: 'crisis',
        others: false,
        crisisReply: _crisisReply(lang).reply,
        lines: const [],
      );
    }
    return PressPaigeTurn(
      kind: 'turn',
      others: false,
      lines: [
        const PressChatLine(role: 'system', content: 'You are Paige.'),
        PressChatLine(role: 'user', content: text),
      ],
    );
  }

  @override
  Future<PressPaigeReply> paigeLocalAnswer(
    String? threadId,
    String text,
    String reply, [
    List<String> fileNames = const [],
  ]) async {
    final thread = threadId ?? 'local-${newId()}';
    _file(thread, text, reply);
    return PressPaigeReply(
      kind: 'reply',
      threadId: thread,
      reply: reply,
      others: false,
      sources: const [],
      suggests: const [],
    );
  }

  @override
  Future<void> forgetPaigeThread(String threadId) async => threads.remove(threadId);

  @override
  Future<PressLinkMeta> fetchMeta(String url) async {
    asked.add('fetch-meta');
    if (offline) throw offlineFailure;
    return PressLinkMeta(
      title: 'Maple opens on Queen',
      source: 'Toronto Star',
      publishedAt: '2026-11-20T15:00:00Z',
      url: url.replaceFirst('?utm_source=x', ''),
    );
  }

  @override
  Future<PressDraft> draftContent(String kind, String channel, String title, String notes) async {
    asked.add('draft');
    return const PressDraft(
      titleEn: 'New rye bread',
      titleFr: 'Nouveau pain de seigle',
      bodyEn: 'Baked daily.',
      bodyFr: 'Cuit chaque jour.',
    );
  }

  @override
  Future<PressDraft> writeRelease(String angle, String facts) async {
    asked.add('write-release');
    return const PressDraft(
      titleEn: 'Maple opens a second bakery',
      titleFr: 'Maple ouvre une deuxième boulangerie',
      bodyEn: 'TORONTO, Nov. 23\n\nMaple opens.',
      bodyFr: 'TORONTO, 23 nov.\n\nMaple ouvre.',
    );
  }

  @override
  Future<String> suggestTone(String title, String source, String? mentionId) async {
    asked.add('tone');
    return 'positive';
  }

  @override
  Future<String> monthSummary(String month, String today, String lang) async {
    asked.add('summary');
    return lang == 'fr' ? 'Un mois tranquille.' : 'A quiet month.';
  }

  @override
  Future<void> proposePitch(String contactId, String angle, String lang) async =>
      asked.add('pitch');
  @override
  Future<void> proposeMediaList(String story, String? listId, String listName, String lang) async =>
      asked.add('media-list');
  @override
  Future<void> proposeBrief(String kind, String subject, String? contactId) async =>
      asked.add(kind == 'crisis' ? 'crisis-draft' : 'prep-brief');
  @override
  Future<void> proposePrompts(String lang) async => asked.add('prompts');

  @override
  Future<void> paigeUndo(String threadId, String messageId) async {
    final list = threads[threadId]!;
    final at = list.indexWhere((m) => m.messageId == messageId);
    final m = list[at];
    final a = m.action!;
    contactList.removeWhere((c) => c.id == a.refId);
    list[at] = PressPaigeMessage(
      role: m.role,
      content: m.content,
      at: m.at,
      messageId: m.messageId,
      action: PressPaigeAction(
        kind: a.kind,
        detail: a.detail,
        ok: a.ok,
        refId: a.refId,
        undone: true,
      ),
    );
  }

  @override
  Future<String?> resolveSuggestion(String id, bool accept) async {
    if (offline) throw offlineFailure;
    final s = suggestionList.firstWhere((x) => x.id == id);
    suggestionList.remove(s);
    if (!accept) return null;
    if (s.kind == 'newsroom_publish') {
      return RegExp(r'"release_id":"([^"]+)"').firstMatch(s.payload)?.group(1);
    }
    if (s.kind == 'brief') {
      await saveBrief(
        PressBrief(
          id: '',
          kind: 'interview_prep',
          titleEn: s.titleEn,
          titleFr: s.titleFr,
          bodyEn: '',
          bodyFr: '',
          pendingSync: false,
        ),
      );
    }
    return null;
  }

  @override
  Future<void> runSweep(String what) async {
    if (sweepTooSoon) throw const Failure(kind: FailureKind.rejected, code: 'too_soon');
    sweeps.add(what);
  }

  @override
  Future<String?> newsroomUrl(String lang, String? releaseId) async {
    final base = lang == 'fr'
        ? 'https://press.dutiva.ca/fr/salle-de-presse/org'
        : 'https://press.dutiva.ca/newsroom/org';
    if (releaseId == null) return base;
    final r = releaseList.where((x) => x.id == releaseId).firstOrNull;
    return r != null && r.newsroomState == 'published' ? '$base/${r.id}' : null;
  }
}
