// An in-memory core for widget tests. It keeps the few rules a screen's
// test leans on (blank names, the newsroom's two languages, a pitch sent
// once) with the core's own codes; the rules themselves are tested in Rust
// (`press.rs`).

import 'package:dutiva_device_ai/dutiva_device_ai.dart' as ai;
import 'package:dutiva_press/core_port.dart';
import 'package:dutiva_press/device_model.dart';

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

class FakeCore implements CorePort {
  FakeCore({this.signedIn, this.organization, this.offline = false, this.onlyOwner = false});

  String? signedIn;
  String? organization;
  bool offline;

  /// Leaving is refused: the member is its only owner.
  bool onlyOwner;

  final campaignList = <PressCampaign>[];
  final contentList = <PressContent>[];
  final releaseList = <PressRelease>[];
  final outletList = <PressOutlet>[];
  final contactList = <PressContact>[];
  final pitchList = <PressPitch>[];
  final mentionList = <PressMention>[];
  final listList = <PressList>[];
  final memberList = <PressListMember>[];
  final keywordList = <PressKeyword>[];
  final promptList = <PressGeoPrompt>[];
  final feedList = <PressFeed>[];
  final briefList = <PressBrief>[];
  final assetList = <PressAsset>[];
  final suggestionList = <PressSuggestion>[];
  final runList = <PressDeskRun>[];
  final deleted = <String>[];

  // Paige.
  String brain = 'dutiva';
  PressOwnModel? ownModel;
  final threads = <String, List<PressPaigeMessage>>{};
  final sent = <String>[];
  final sweeps = <String>[];
  bool sweepTooSoon = false;
  final mailto = <String>[];
  int syncs = 0;
  int _next = 0;

  String _id() => 'id-${++_next}';

  static const _offline = Failure(kind: FailureKind.offline, code: '');
  static Failure _no(String code) => Failure(kind: FailureKind.invalidPress, code: code);

  PressMembership? get _membership => organization == null
      ? null
      : PressMembership(
          organizationId: 'org-1',
          name: organization!,
          slug: 'org',
          role: 'owner',
          manages: true,
        );

  PressDoor get _door =>
      PressDoor(needsOrganization: organization == null, memberships: [?_membership]);

  @override
  Future<String?> signedInEmail() async => signedIn;
  @override
  Future<void> requestCode(String email) async {
    if (offline) throw _offline;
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
      campaignList,
      contentList,
      releaseList,
      outletList,
      contactList,
      pitchList,
      mentionList,
      listList,
      memberList,
      keywordList,
      promptList,
      feedList,
      briefList,
      assetList,
      suggestionList,
      runList,
    ]) {
      l.clear();
    }
  }

  @override
  Future<PressDoor> door() async => _door;
  @override
  Future<PressDoor> createOrganization(String name) async {
    if (name.trim().isEmpty) throw _no('blank_name');
    organization = name.trim();
    return _door;
  }

  @override
  Future<PressDoor> leaveOrganization() async {
    if (onlyOwner) throw _no('last_owner');
    organization = null;
    return _door;
  }

  @override
  Future<List<PressMembership>> memberships() async => [?_membership];
  @override
  Future<PressMembership?> activeMembership() async => _membership;
  @override
  Future<void> setActiveOrganization(String organizationId) async {}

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

  @override
  Future<List<PressCampaign>> campaigns() async => List.of(campaignList);
  @override
  Future<String> saveCampaign(PressCampaign c) async {
    if (c.name.trim().isEmpty) throw _no('blank_name');
    return _keep(
      campaignList,
      c.id,
      (id) => PressCampaign(
        id: id,
        name: c.name.trim(),
        channel: c.channel,
        status: c.status,
        objective: c.objective,
        budgetCad: c.budgetCad,
        startsOn: c.startsOn,
        endsOn: c.endsOn,
        createdAt: c.createdAt,
        pendingSync: true,
      ),
      (x) => x.id,
    );
  }

  @override
  Future<List<PressContent>> content() async => List.of(contentList);
  @override
  Future<String> saveContent(PressContent c) async {
    if (c.titleEn.trim().isEmpty && c.titleFr.trim().isEmpty) throw _no('blank_title');
    if (c.status == 'scheduled' && c.scheduledFor == null) throw _no('no_time');
    if (c.status == 'published' && c.publishedUrl.trim().isEmpty) throw _no('no_address');
    return _keep(
      contentList,
      c.id,
      (id) => PressContent(
        id: id,
        campaignId: c.campaignId,
        kind: c.kind,
        titleEn: c.titleEn,
        titleFr: c.titleFr,
        bodyEn: c.bodyEn,
        bodyFr: c.bodyFr,
        channel: c.channel,
        status: c.status,
        scheduledFor: c.scheduledFor,
        publishedUrl: c.publishedUrl,
        publishedAt: c.publishedAt,
        createdAt: c.createdAt,
        pendingSync: true,
      ),
      (x) => x.id,
    );
  }

  @override
  Future<List<PressRelease>> releases() async => List.of(releaseList);

  PressRelease _release(
    PressRelease r, {
    String? id,
    String? state,
    String? newsroom,
    String? at,
  }) => PressRelease(
    id: id ?? r.id,
    campaignId: r.campaignId,
    slug: r.slug,
    titleEn: r.titleEn,
    titleFr: r.titleFr,
    bodyEn: r.bodyEn,
    bodyFr: r.bodyFr,
    state: state ?? r.state,
    scheduledFor: r.scheduledFor,
    publishedAt: at ?? r.publishedAt,
    newsroomState: newsroom ?? r.newsroomState,
    createdAt: r.createdAt,
    pendingSync: true,
  );

  @override
  Future<String> saveRelease(PressRelease r) async {
    final before = releaseList.where((x) => x.id == r.id).firstOrNull;
    if (before?.newsroomState == 'published') throw _no('published');
    if (r.titleEn.trim().isEmpty && r.titleFr.trim().isEmpty) throw _no('blank_title');
    return _keep(releaseList, r.id, (id) => _release(r, id: id, newsroom: 'internal'), (x) => x.id);
  }

  @override
  Future<void> publishRelease(String id) async {
    final at = releaseList.indexWhere((x) => x.id == id);
    if (at < 0) throw _no('not_found');
    final r = releaseList[at];
    if (r.newsroomState == 'published') throw _no('published');
    if ([r.titleEn, r.titleFr, r.bodyEn, r.bodyFr].any((s) => s.trim().isEmpty)) {
      throw _no('not_bilingual');
    }
    releaseList[at] = _release(r, state: 'newsroom', newsroom: 'published', at: '2026-11-23');
  }

  @override
  Future<void> unpublishRelease(String id) async {
    final at = releaseList.indexWhere((x) => x.id == id);
    if (at < 0) throw _no('not_found');
    releaseList[at] = _release(releaseList[at], state: 'draft', newsroom: 'internal');
  }

  @override
  Future<List<PressOutlet>> outlets() async => List.of(outletList);
  @override
  Future<String> saveOutlet(PressOutlet o) async {
    if (o.name.trim().isEmpty) throw _no('blank_name');
    return _keep(
      outletList,
      o.id,
      (id) => PressOutlet(
        id: id,
        name: o.name.trim(),
        kind: o.kind,
        market: o.market,
        language: o.language,
        website: o.website,
        note: o.note,
        pendingSync: true,
      ),
      (x) => x.id,
    );
  }

  @override
  Future<List<PressContact>> contacts() async => List.of(contactList);
  @override
  Future<String> saveContact(PressContact c) async {
    if (c.name.trim().isEmpty) throw _no('blank_name');
    return _keep(
      contactList,
      c.id,
      (id) => PressContact(
        id: id,
        outletId: c.outletId,
        name: c.name.trim(),
        beat: c.beat,
        email: c.email,
        note: c.note,
        pendingSync: true,
      ),
      (x) => x.id,
    );
  }

  @override
  Future<List<PressPitch>> pitches() async => List.of(pitchList);

  PressPitch _pitch(PressPitch p, {String? id, String? status, String? sentAt, String? note}) =>
      PressPitch(
        id: id ?? p.id,
        contactId: p.contactId,
        outletId: p.outletId,
        campaignId: p.campaignId,
        subjectEn: p.subjectEn,
        subjectFr: p.subjectFr,
        bodyEn: p.bodyEn,
        bodyFr: p.bodyFr,
        status: status ?? p.status,
        sentAt: sentAt ?? p.sentAt,
        outcomeNote: note ?? p.outcomeNote,
        followUpOn: p.followUpOn,
        pendingSync: true,
      );

  @override
  Future<String> savePitch(PressPitch p) async {
    if (p.subjectEn.trim().isEmpty && p.subjectFr.trim().isEmpty) throw _no('blank_subject');
    return _keep(pitchList, p.id, (id) => _pitch(p, id: id), (x) => x.id);
  }

  @override
  Future<String> pitchMailto(String id, String lang) async {
    final p = pitchList.firstWhere((x) => x.id == id);
    final c = contactList.where((x) => x.id == p.contactId).firstOrNull;
    if (c == null) throw _no('no_contact');
    if (c.email.isEmpty) throw _no('no_email');
    final link =
        'mailto:${c.email}?subject=${Uri.encodeComponent(lang == 'fr' ? p.subjectFr : p.subjectEn)}';
    mailto.add(link);
    return link;
  }

  @override
  Future<void> markPitchSent(String id) async {
    final at = pitchList.indexWhere((x) => x.id == id);
    if (pitchList[at].status != 'drafted') throw _no('already_sent');
    pitchList[at] = _pitch(pitchList[at], status: 'sent', sentAt: '2026-11-23');
  }

  @override
  Future<void> pitchOutcome(String id, String outcome, String note) async {
    final at = pitchList.indexWhere((x) => x.id == id);
    if (pitchList[at].status == 'drafted') throw _no('not_sent');
    pitchList[at] = _pitch(pitchList[at], status: outcome, note: note);
  }

  @override
  Future<List<PressMention>> mentions() async => List.of(mentionList);
  @override
  Future<String> saveMention(PressMention m) async {
    if (m.title.trim().isEmpty) throw _no('blank_title');
    return _keep(
      mentionList,
      m.id,
      (id) => PressMention(
        id: id,
        outletId: m.outletId,
        campaignId: m.campaignId,
        source: m.source,
        title: m.title.trim(),
        url: m.url,
        sentiment: m.sentiment,
        sentimentAuto: m.sentimentAuto,
        publishedAt: m.publishedAt,
        pendingSync: true,
      ),
      (x) => x.id,
    );
  }

  @override
  Future<List<PressList>> lists() async => List.of(listList);
  @override
  Future<String> saveList(PressList l) async {
    if (l.name.trim().isEmpty) throw _no('blank_name');
    return _keep(
      listList,
      l.id,
      (id) => PressList(
        id: id,
        name: l.name.trim(),
        note: l.note,
        createdAt: l.createdAt,
        pendingSync: true,
      ),
      (x) => x.id,
    );
  }

  @override
  Future<List<PressListMember>> listMembers(String listId) async => [
    for (final m in memberList)
      if (m.listId == listId) m,
  ];
  @override
  Future<String> addToList(String listId, String contactId) async {
    if (memberList.any((m) => m.listId == listId && m.contactId == contactId)) {
      throw _no('duplicate');
    }
    final id = _id();
    memberList.add(
      PressListMember(id: id, listId: listId, contactId: contactId, pendingSync: true),
    );
    return id;
  }

  @override
  Future<List<PressKeyword>> keywords() async => List.of(keywordList);
  PressKeyword _keyword(PressKeyword k, {String? id, int? position, int? previous, String? at}) =>
      PressKeyword(
        id: id ?? k.id,
        keyword: k.keyword,
        targetUrl: k.targetUrl,
        position: position,
        previousPosition: previous,
        checkedAt: at ?? k.checkedAt,
        pendingSync: true,
      );
  @override
  Future<String> saveKeyword(PressKeyword k) async {
    if (k.keyword.trim().isEmpty) throw _no('blank_keyword');
    if (keywordList.any(
      (o) => o.keyword.toLowerCase() == k.keyword.trim().toLowerCase() && o.id != k.id,
    )) {
      throw _no('duplicate');
    }
    final before = keywordList.where((x) => x.id == k.id).firstOrNull;
    return _keep(
      keywordList,
      k.id,
      (id) => _keyword(k, id: id, position: before?.position, previous: before?.previousPosition),
      (x) => x.id,
    );
  }

  @override
  Future<void> checkKeyword(String id, int? position) async {
    if (position != null && (position < 1 || position > 100)) throw _no('bad_position');
    final at = keywordList.indexWhere((x) => x.id == id);
    final k = keywordList[at];
    keywordList[at] = _keyword(
      k,
      position: position,
      previous: k.position,
      at: '2026-11-23T12:00:00Z',
    );
  }

  @override
  Future<List<PressGeoPrompt>> geoPrompts() async => List.of(promptList);
  PressGeoPrompt _prompt(
    PressGeoPrompt p, {
    String? id,
    String? result,
    String? note,
    String? via,
    String? at,
  }) => PressGeoPrompt(
    id: id ?? p.id,
    prompt: p.prompt,
    engine: p.engine.isEmpty ? 'chatgpt' : p.engine,
    result: result ?? (p.result.isEmpty ? 'unchecked' : p.result),
    note: note ?? p.note,
    noteSource: via ?? (p.noteSource.isEmpty ? 'manual' : p.noteSource),
    checkedAt: at ?? p.checkedAt,
    checkedVia: via ?? (p.checkedVia.isEmpty ? 'manual' : p.checkedVia),
    pendingSync: true,
  );
  @override
  Future<String> saveGeoPrompt(PressGeoPrompt p) async {
    if (p.prompt.trim().isEmpty) throw _no('blank_prompt');
    return _keep(promptList, p.id, (id) => _prompt(p, id: id), (x) => x.id);
  }

  @override
  Future<void> checkGeoPrompt(String id, String result, String note) async {
    final at = promptList.indexWhere((x) => x.id == id);
    promptList[at] = _prompt(
      promptList[at],
      result: result,
      note: note,
      via: 'manual',
      at: '2026-11-23T12:00:00Z',
    );
  }

  @override
  Future<List<PressFeed>> feeds() async => List.of(feedList);
  @override
  Future<String> saveFeed(PressFeed f) async {
    final u = f.url.trim();
    if (!u.startsWith('https://') && !u.startsWith('http://') || u.contains('localhost')) {
      throw _no('bad_url');
    }
    return _keep(
      feedList,
      f.id,
      (id) => PressFeed(id: id, url: u, label: f.label, pendingSync: true),
      (x) => x.id,
    );
  }

  @override
  Future<List<PressBrief>> briefs() async => List.of(briefList);
  @override
  Future<String> saveBrief(PressBrief b) async {
    if (b.titleEn.trim().isEmpty && b.titleFr.trim().isEmpty) throw _no('blank_title');
    return _keep(
      briefList,
      b.id,
      (id) => PressBrief(
        id: id,
        kind: b.kind.isEmpty ? 'interview_prep' : b.kind,
        titleEn: b.titleEn,
        titleFr: b.titleFr,
        bodyEn: b.bodyEn,
        bodyFr: b.bodyFr,
        createdAt: b.createdAt,
        pendingSync: true,
      ),
      (x) => x.id,
    );
  }

  @override
  Future<List<PressAsset>> assets() async => List.of(assetList);
  PressAsset _asset(PressAsset a, {String? id, bool? visible}) => PressAsset(
    id: id ?? a.id,
    kind: a.kind.isEmpty ? 'boilerplate' : a.kind,
    title: a.title,
    bodyEn: a.bodyEn,
    bodyFr: a.bodyFr,
    storageKey: a.storageKey,
    newsroomVisible: visible ?? a.newsroomVisible,
    pendingSync: true,
  );
  @override
  Future<String> saveAsset(PressAsset a) async {
    if (assetList.any((x) => x.id == a.id && x.newsroomVisible)) throw _no('published');
    if (a.title.trim().isEmpty) throw _no('blank_title');
    return _keep(assetList, a.id, (id) => _asset(a, id: id, visible: false), (x) => x.id);
  }

  @override
  Future<void> setAssetVisible(String id, bool visible) async {
    final at = assetList.indexWhere((x) => x.id == id);
    final a = assetList[at];
    if (visible) {
      final en = a.bodyEn.trim().isNotEmpty;
      final fr = a.bodyFr.trim().isNotEmpty;
      if (en != fr || !en && !const {'logo', 'photo'}.contains(a.kind)) {
        throw _no('not_bilingual');
      }
      if (const {'logo', 'photo'}.contains(a.kind) && a.storageKey == null) throw _no('no_file');
    }
    assetList[at] = _asset(a, visible: visible);
  }

  @override
  Future<void> deleteRecord(String kind, String id) async {
    if (kind == 'release' && releaseList.any((r) => r.id == id && r.newsroomState == 'published')) {
      throw _no('published');
    }
    if (kind == 'asset' && assetList.any((a) => a.id == id && a.newsroomVisible)) {
      throw _no('published');
    }
    if (kind == 'pitch' && pitchList.any((p) => p.id == id && p.status != 'drafted')) {
      throw _no('sent_kept');
    }
    final list = <String, List<Object>>{
      'campaign': campaignList,
      'content': contentList,
      'release': releaseList,
      'outlet': outletList,
      'contact': contactList,
      'pitch': pitchList,
      'mention': mentionList,
      'list': listList,
      'list_member': memberList,
      'keyword': keywordList,
      'geo_prompt': promptList,
      'feed': feedList,
      'brief': briefList,
      'asset': assetList,
    }[kind];
    if (list == null) throw _no('not_found');
    list.removeWhere((x) => (x as dynamic).id == id);
    if (kind == 'list') memberList.removeWhere((m) => m.listId == id);
    deleted.add('$kind:$id');
  }

  @override
  Future<List<PressSuggestion>> suggestions() async => List.of(suggestionList);
  @override
  Future<List<PressDeskRun>> deskRuns() async => List.of(runList);

  @override
  Future<PressReport> report(String month, String today) async {
    final inMonth = mentionList.where((m) => (m.publishedAt ?? '').startsWith(month)).toList();
    final byOutlet = <String, int>{};
    for (final m in inMonth) {
      final name = outletList.where((o) => o.id == m.outletId).firstOrNull?.name ?? m.source;
      if (name.isNotEmpty) byOutlet[name] = (byOutlet[name] ?? 0) + 1;
    }
    final top = byOutlet.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
    int tone(String t) => inMonth.where((m) => m.sentiment == t).length;
    int status(String t) => campaignList.where((c) => c.status == t).length;
    final checked = promptList.where((p) => (p.checkedAt ?? '').startsWith(month)).toList();
    final months = {
      today.substring(0, 7),
      for (final m in mentionList)
        if (m.publishedAt != null) m.publishedAt!.substring(0, 7),
    }.toList()..sort((a, b) => b.compareTo(a));
    return PressReport(
      month: month,
      months: months,
      coverage: inMonth.length,
      positive: tone('positive'),
      neutral: tone('neutral'),
      negative: tone('negative'),
      topOutlets: [for (final e in top.take(3)) PressReportOutlet(name: e.key, count: e.value)],
      contentPublished: contentList.where((c) => c.status == 'published').length,
      campaignsDraft: status('draft'),
      campaignsActive: status('active'),
      campaignsPaused: status('paused'),
      campaignsDone: status('done'),
      keywordsChecked: keywordList.where((k) => (k.checkedAt ?? '').startsWith(month)).length,
      keywordsUp: 0,
      keywordsDown: 0,
      keywordsFlat: 0,
      promptsChecked: checked.length,
      promptsCited: checked.where((p) => p.result == 'cited').length,
      promptsMentioned: checked.where((p) => p.result == 'mentioned').length,
      promptsAbsent: checked.where((p) => p.result == 'absent').length,
      promptsAuto: checked.where((p) => p.checkedVia == 'auto').length,
      promptsManual: checked.where((p) => p.checkedVia != 'auto').length,
    );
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
    if (offline) throw _offline;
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
    final id = _id();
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
    final thread = threadId ?? 'local-${_id()}';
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
    if (offline) throw _offline;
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
    if (offline) throw _offline;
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

  String newsroomContact = '';
  @override
  Future<String?> newsroomUrl(String lang, String? releaseId) async {
    final base = lang == 'fr'
        ? 'https://press.dutiva.ca/fr/salle-de-presse/org'
        : 'https://press.dutiva.ca/newsroom/org';
    if (releaseId == null) return base;
    final r = releaseList.where((x) => x.id == releaseId).firstOrNull;
    return r != null && r.newsroomState == 'published' ? '$base/${r.id}' : null;
  }

  @override
  Future<String> newsroomEmail() async => newsroomContact;
  @override
  Future<void> setNewsroomEmail(String email) async {
    if (email.isNotEmpty && !email.contains('@')) throw _no('bad_email');
    newsroomContact = email.trim();
  }

  @override
  Future<List<PressCalendarItem>> calendar(String from, String to, String lang) async {
    bool inside(String? d) => d != null && d.compareTo(from) >= 0 && d.compareTo('${to}z') <= 0;
    return [
      for (final c in campaignList)
        if (inside(c.startsOn))
          PressCalendarItem(
            kind: 'campaign',
            id: c.id,
            title: c.name,
            start: c.startsOn!,
            end: c.endsOn,
          ),
      for (final c in contentList)
        if (inside(c.scheduledFor))
          PressCalendarItem(
            kind: 'content',
            id: c.id,
            title: lang == 'fr' && c.titleFr.isNotEmpty ? c.titleFr : c.titleEn,
            start: c.scheduledFor!,
          ),
    ]..sort((a, b) => a.start.compareTo(b.start));
  }

  @override
  Future<PressDeskCounts> deskCounts(String today) async => PressDeskCounts(
    activeCampaigns: campaignList.where((c) => c.status == 'active').length,
    scheduledThisWeek: contentList.where((c) => c.status == 'scheduled').length,
    coverageLast30Days: mentionList.length,
    pitchesWaiting: pitchList.where((p) => p.status == 'sent').length,
    promptsCited: promptList.where((p) => p.result == 'cited').length,
  );

  @override
  Future<SyncResult> sync() async {
    if (offline) throw _offline;
    syncs++;
    PressCampaign c(PressCampaign x) => PressCampaign(
      id: x.id,
      name: x.name,
      channel: x.channel,
      status: x.status,
      objective: x.objective,
      budgetCad: x.budgetCad,
      startsOn: x.startsOn,
      endsOn: x.endsOn,
      createdAt: x.createdAt,
      pendingSync: false,
    );
    for (var i = 0; i < campaignList.length; i++) {
      campaignList[i] = c(campaignList[i]);
    }
    return const SyncResult(pushed: 0, rejected: 0, accounts: 0, events: 0);
  }
}
