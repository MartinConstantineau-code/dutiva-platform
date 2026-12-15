// The widget tests' in-memory core double. It is test-only: production
// builds require the product's live backend and never open it. It keeps the
// desk in memory under the core's own codes, so every screen can be
// tried; nothing is saved past the tab or sent anywhere. It starts empty
// (no app ships a demo, ADR-0019 decision 5), and what only the server or
// the core's own turn building can answer (Paige and her help in the
// forms, the review queue, the sweeps, the newsroom) says it is not in
// this build rather than invent an answer. A build with a server never
// reaches this file: main.dart's const check leaves it out. The widget
// tests' fake extends it. The rules themselves are tested in Rust
// (`press.rs`).

import 'dart:convert';

import 'package:dutiva_assistant/stand_in.dart';

import 'package:dutiva_press/core_port.dart';

/// The local tester the stand-in is signed in as: no real address.
const localTester = 'tester@local.test';

/// The stand-in's word for a call only the server can answer.
const testingBuildCode = 'testing_build';

/// Thrown for a call only the server (or the core's own turn building)
/// can answer: said plainly, never a made-up result.
const notInThisBuild = Failure(kind: FailureKind.server, code: testingBuildCode);

/// The desk kept in memory, under the core's codes.
class LocalCore implements CorePort {
  LocalCore({this.signedIn, this.organization, this.offline = false, this.onlyOwner = false});

  /// The testing build's stand-in: signed in as [localTester], in no
  /// organization yet, with nothing in it.
  factory LocalCore.standIn() => LocalCore(signedIn: localTester)..stayIn = true;

  /// Signing out opens a fresh, empty stand-in instead of the sign-in
  /// screen (there is no server to send a code).
  bool stayIn = false;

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
  final teamList = <PressTeamMember>[];
  final invitationList = <PressInvitation>[];
  final deleted = <String>[];
  String orgWebsite = '';
  bool orgClosing = false;
  String? orgPurgeAfter;

  final mailto = <String>[];
  int syncs = 0;
  int _next = 0;

  /// Now, as the core writes a time.
  String nowIso() => DateTime.now().toUtc().toIso8601String();

  /// A fresh id.
  String newId() => 'id-${++_next}';

  static const offlineFailure = Failure(kind: FailureKind.offline, code: '');
  static Failure no(String code) => Failure(kind: FailureKind.invalidPress, code: code);

  /// The membership worked in, as the core gives it.
  PressMembership? get membershipNow => organization == null
      ? null
      : PressMembership(
          organizationId: 'org-1',
          name: organization!,
          slug: 'org',
          role: 'owner',
          manages: true,
          closing: orgClosing,
          purgeAfter: orgPurgeAfter,
        );

  /// The door as it stands.
  PressDoor get doorNow =>
      PressDoor(needsOrganization: organization == null, memberships: [?membershipNow]);

  @override
  Future<String?> signedInEmail() async => signedIn;

  /// No code is sent or checked here: the stand-in is signed in already.
  @override
  Future<void> requestCode(String email) async => throw notInThisBuild;
  @override
  Future<void> verifyCode(String email, String code) async => throw notInThisBuild;

  @override
  Future<void> signOut() async {
    signedIn = stayIn ? localTester : null;
    organization = null;
    if (stayIn) {
      // A fresh stand-in: nothing of the last tester's session stays.
      deleted.clear();
      mailto.clear();
      newsroomContact = '';
    }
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
      invitationList,
    ]) {
      l.clear();
    }
    teamList.clear();
    orgWebsite = '';
    orgClosing = false;
    orgPurgeAfter = null;
  }

  @override
  Future<PressDoor> door() async => doorNow;
  @override
  Future<PressDoor> createOrganization(String name) async {
    if (name.trim().isEmpty) throw no('blank_name');
    organization = name.trim();
    return doorNow;
  }

  @override
  Future<PressDoor> leaveOrganization() async {
    if (onlyOwner) throw no('last_owner');
    organization = null;
    return doorNow;
  }

  @override
  Future<String> closeOrganization(String confirmName) async {
    if (organization == null) throw no('no_organization');
    if (confirmName.trim().toLowerCase() != organization!.trim().toLowerCase()) {
      throw no('wrong_name');
    }
    orgClosing = true;
    orgPurgeAfter = '2027-01-22T00:00:00Z';
    return orgPurgeAfter!;
  }

  @override
  Future<PressDoor> cancelOrganizationClose(String organizationId) async {
    if (!orgClosing) throw no('not_closing');
    orgClosing = false;
    orgPurgeAfter = null;
    return doorNow;
  }

  @override
  Future<List<PressTeamMember>> team() async {
    if (organization == null) throw no('no_organization');
    return [
      PressTeamMember(
        userId: 'local-user',
        email: signedIn ?? localTester,
        role: 'owner',
        joinedAt: '2026-01-01T00:00:00Z',
      ),
      ...teamList,
    ];
  }

  @override
  Future<List<PressInvitation>> invitations() async {
    if (organization == null) throw no('no_organization');
    return List.of(invitationList);
  }

  @override
  Future<void> invite(String email, String role) async {
    final clean = email.trim().toLowerCase();
    if (!clean.contains('@')) throw no('bad_email');
    if (role != 'admin' && role != 'member') throw no('bad_role');
    if ((await team()).any((m) => m.email == clean)) throw no('already_member');
    if (invitationList.any((i) => i.email == clean)) return;
    invitationList.add(PressInvitation(id: newId(), email: clean, role: role, createdAt: nowIso()));
  }

  @override
  Future<void> withdrawInvitation(String id) async {
    invitationList.removeWhere((i) => i.id == id);
  }

  @override
  Future<void> setRole(String userId, String role) async {
    if (role != 'owner' && role != 'admin' && role != 'member') throw no('bad_role');
    final at = teamList.indexWhere((m) => m.userId == userId);
    if (at < 0) throw no('not_found');
    final m = teamList[at];
    teamList[at] = PressTeamMember(
      userId: m.userId,
      email: m.email,
      role: role,
      joinedAt: m.joinedAt,
    );
  }

  @override
  Future<void> removeMember(String userId) async {
    if (userId == 'local-user') throw no('last_owner');
    teamList.removeWhere((m) => m.userId == userId);
  }

  @override
  Future<String> organizationWebsite() async => orgWebsite;
  @override
  Future<void> setOrganizationWebsite(String website) async {
    final clean = website.trim();
    if (clean.isNotEmpty && !clean.startsWith('https://')) throw no('bad_url');
    orgWebsite = clean;
  }

  @override
  Future<String> exportJson() async {
    if (organization == null) throw no('no_organization');
    return jsonEncode({
      'format': 'dutiva-press-export@1',
      'exported_by': signedIn,
      'organization': {'name': organization, 'website': orgWebsite},
      'records': {
        'campaign': [
          for (final c in campaignList) {'id': c.id, 'name': c.name},
        ],
      },
    });
  }

  bool deleteIncomplete = false;

  @override
  Future<void> deleteAccount() async {
    if (onlyOwner) throw no('last_owner');
    await signOut();
    if (deleteIncomplete) {
      throw const Failure(kind: FailureKind.rejected, code: 'delete_incomplete');
    }
  }

  @override
  Future<List<PressMembership>> memberships() async => [?membershipNow];
  @override
  Future<PressMembership?> activeMembership() async => membershipNow;
  @override
  Future<void> setActiveOrganization(String organizationId) async {}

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

  @override
  Future<List<PressCampaign>> campaigns() async => List.of(campaignList);
  @override
  Future<String> saveCampaign(PressCampaign c) async {
    if (c.name.trim().isEmpty) throw no('blank_name');
    return keep(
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
    if (c.titleEn.trim().isEmpty && c.titleFr.trim().isEmpty) throw no('blank_title');
    if (c.status == 'scheduled' && c.scheduledFor == null) throw no('no_time');
    if (c.status == 'published' && c.publishedUrl.trim().isEmpty) throw no('no_address');
    return keep(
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

  /// [r] as kept, with what changed.
  PressRelease releaseOf(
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
    if (before?.newsroomState == 'published') throw no('published');
    if (r.titleEn.trim().isEmpty && r.titleFr.trim().isEmpty) throw no('blank_title');
    return keep(releaseList, r.id, (id) => releaseOf(r, id: id, newsroom: 'internal'), (x) => x.id);
  }

  /// The newsroom is the server's public page: nothing is published here.
  @override
  Future<void> publishRelease(String id) async => throw notInThisBuild;
  @override
  Future<void> unpublishRelease(String id) async => throw notInThisBuild;

  @override
  Future<List<PressOutlet>> outlets() async => List.of(outletList);
  @override
  Future<String> saveOutlet(PressOutlet o) async {
    if (o.name.trim().isEmpty) throw no('blank_name');
    return keep(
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
    if (c.name.trim().isEmpty) throw no('blank_name');
    return keep(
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
    if (p.subjectEn.trim().isEmpty && p.subjectFr.trim().isEmpty) throw no('blank_subject');
    return keep(pitchList, p.id, (id) => _pitch(p, id: id), (x) => x.id);
  }

  @override
  Future<String> pitchMailto(String id, String lang) async {
    final p = pitchList.firstWhere((x) => x.id == id);
    final c = contactList.where((x) => x.id == p.contactId).firstOrNull;
    if (c == null) throw no('no_contact');
    if (c.email.isEmpty) throw no('no_email');
    final link =
        'mailto:${c.email}?subject=${Uri.encodeComponent(lang == 'fr' ? p.subjectFr : p.subjectEn)}';
    mailto.add(link);
    return link;
  }

  @override
  Future<void> markPitchSent(String id) async {
    final at = pitchList.indexWhere((x) => x.id == id);
    if (pitchList[at].status != 'drafted') throw no('already_sent');
    pitchList[at] = _pitch(pitchList[at], status: 'sent', sentAt: nowIso().substring(0, 10));
  }

  @override
  Future<void> pitchOutcome(String id, String outcome, String note) async {
    final at = pitchList.indexWhere((x) => x.id == id);
    if (pitchList[at].status == 'drafted') throw no('not_sent');
    pitchList[at] = _pitch(pitchList[at], status: outcome, note: note);
  }

  @override
  Future<List<PressMention>> mentions() async => List.of(mentionList);
  @override
  Future<String> saveMention(PressMention m) async {
    if (m.title.trim().isEmpty) throw no('blank_title');
    return keep(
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
    if (l.name.trim().isEmpty) throw no('blank_name');
    return keep(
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

  /// The conflict resolutions the tests saw, as `use server kind id` or
  /// `keep local kind id`.
  final resolutions = <String>[];

  void resolve(String kind, String id, bool keepLocal) {
    if (kind == 'campaign') {
      final at = campaignList.indexWhere((x) => x.id == id);
      if (at >= 0) {
        final x = campaignList[at];
        campaignList[at] = PressCampaign(
          id: x.id,
          name: x.name,
          channel: x.channel,
          status: x.status,
          objective: x.objective,
          budgetCad: x.budgetCad,
          startsOn: x.startsOn,
          endsOn: x.endsOn,
          createdAt: x.createdAt,
          pendingSync: keepLocal,
        );
      }
    }
    if (kind == 'contact') {
      final at = contactList.indexWhere((x) => x.id == id);
      if (at >= 0) {
        final x = contactList[at];
        contactList[at] = PressContact(
          id: x.id,
          outletId: x.outletId,
          name: x.name,
          beat: x.beat,
          email: x.email,
          note: x.note,
          pendingSync: keepLocal,
        );
      }
    }
    if (kind == 'list_member') {
      final at = memberList.indexWhere((x) => x.id == id);
      if (at >= 0) {
        final x = memberList[at];
        memberList[at] = PressListMember(
          id: x.id,
          listId: x.listId,
          contactId: x.contactId,
          pendingSync: keepLocal,
        );
      }
    }
  }

  @override
  Future<void> useServerRow(String kind, String id) async {
    resolutions.add('use server $kind $id');
    resolve(kind, id, false);
  }

  @override
  Future<void> keepLocalRow(String kind, String id) async {
    resolutions.add('keep local $kind $id');
    resolve(kind, id, true);
  }

  @override
  Future<List<PressListMember>> listMembers(String listId) async => [
    for (final m in memberList)
      if (m.listId == listId) m,
  ];
  @override
  Future<String> addToList(String listId, String contactId) async {
    if (memberList.any((m) => m.listId == listId && m.contactId == contactId)) {
      throw no('duplicate');
    }
    final id = newId();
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
    if (k.keyword.trim().isEmpty) throw no('blank_keyword');
    if (keywordList.any(
      (o) => o.keyword.toLowerCase() == k.keyword.trim().toLowerCase() && o.id != k.id,
    )) {
      throw no('duplicate');
    }
    final before = keywordList.where((x) => x.id == k.id).firstOrNull;
    return keep(
      keywordList,
      k.id,
      (id) => _keyword(k, id: id, position: before?.position, previous: before?.previousPosition),
      (x) => x.id,
    );
  }

  @override
  Future<void> checkKeyword(String id, int? position) async {
    if (position != null && (position < 1 || position > 100)) throw no('bad_position');
    final at = keywordList.indexWhere((x) => x.id == id);
    final k = keywordList[at];
    keywordList[at] = _keyword(k, position: position, previous: k.position, at: nowIso());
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
    if (p.prompt.trim().isEmpty) throw no('blank_prompt');
    return keep(promptList, p.id, (id) => _prompt(p, id: id), (x) => x.id);
  }

  @override
  Future<void> checkGeoPrompt(String id, String result, String note) async {
    final at = promptList.indexWhere((x) => x.id == id);
    promptList[at] = _prompt(
      promptList[at],
      result: result,
      note: note,
      via: 'manual',
      at: nowIso(),
    );
  }

  @override
  Future<List<PressFeed>> feeds() async => List.of(feedList);
  @override
  Future<String> saveFeed(PressFeed f) async {
    final u = f.url.trim();
    if (!u.startsWith('https://') && !u.startsWith('http://') || u.contains('localhost')) {
      throw no('bad_url');
    }
    return keep(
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
    if (b.titleEn.trim().isEmpty && b.titleFr.trim().isEmpty) throw no('blank_title');
    return keep(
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
    if (assetList.any((x) => x.id == a.id && x.newsroomVisible)) throw no('published');
    if (a.title.trim().isEmpty) throw no('blank_title');
    return keep(assetList, a.id, (id) => _asset(a, id: id, visible: false), (x) => x.id);
  }

  @override
  Future<String> uploadAssetFile(String id, List<int> bytes) async {
    final at = assetList.indexWhere((x) => x.id == id);
    if (at < 0) throw no('not_found');
    final x = assetList[at];
    if (x.newsroomVisible) throw no('published');
    if (bytes.isEmpty) throw no('empty_file');
    if (bytes.length > 5 * 1024 * 1024) throw no('file_too_large');
    final png = bytes.length > 4 && bytes[0] == 0x89 && bytes[1] == 0x50;
    final jpeg = bytes.length > 3 && bytes[0] == 0xff && bytes[1] == 0xd8;
    final webp = bytes.length > 12 && bytes[0] == 0x52 && bytes[8] == 0x57;
    final pdf = bytes.length > 5 && bytes[0] == 0x25 && bytes[1] == 0x50;
    final ok = switch (x.kind) {
      'logo' || 'photo' => png || jpeg || webp,
      'fact_sheet' => pdf,
      _ => false,
    };
    if (!ok) throw no('unsupported_file');
    final key = 'test/${x.id}/file';
    assetList[at] = PressAsset(
      id: x.id,
      kind: x.kind,
      title: x.title,
      bodyEn: x.bodyEn,
      bodyFr: x.bodyFr,
      storageKey: key,
      newsroomVisible: x.newsroomVisible,
      pendingSync: true,
    );
    return key;
  }

  @override
  Future<void> setAssetVisible(String id, bool visible) async {
    final at = assetList.indexWhere((x) => x.id == id);
    final a = assetList[at];
    if (visible) {
      final en = a.bodyEn.trim().isNotEmpty;
      final fr = a.bodyFr.trim().isNotEmpty;
      if (en != fr || !en && !const {'logo', 'photo'}.contains(a.kind)) {
        throw no('not_bilingual');
      }
      if (const {'logo', 'photo'}.contains(a.kind) && a.storageKey == null) throw no('no_file');
    }
    assetList[at] = _asset(a, visible: visible);
  }

  @override
  Future<void> deleteRecord(String kind, String id) async {
    if (kind == 'release' && releaseList.any((r) => r.id == id && r.newsroomState == 'published')) {
      throw no('published');
    }
    if (kind == 'asset' && assetList.any((a) => a.id == id && a.newsroomVisible)) {
      throw no('published');
    }
    if (kind == 'pitch' && pitchList.any((p) => p.id == id && p.status != 'drafted')) {
      throw no('sent_kept');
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
    if (list == null) throw no('not_found');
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

  // Paige's turns are built by the core and answered by the server or a
  // model, a crisis turn checked first; her help in the forms, the review
  // queue and the sweeps are the server's. None of it can be honestly done
  // here, so each call says so. There is nothing to read back either.
  @override
  Future<String> paigeBrain() async => 'dutiva';
  @override
  Future<void> setPaigeBrain(String brain) async => throw notInThisBuild;
  @override
  Future<PressOwnModel?> paigeOwnModel() async => null;
  @override
  Future<void> setPaigeOwnModel(String url, String model, String? key) async =>
      throw notInThisBuild;
  @override
  Future<void> clearPaigeOwnModel() async {}
  @override
  Future<List<String>> paigeOwnProbe(String url, String? key) async => throw notInThisBuild;
  @override
  Future<List<PressPaigeThread>> paigeThreads() async => const [];
  @override
  Future<List<PressPaigeMessage>> paigeMessages(String threadId) async => const [];
  @override
  Future<PressPaigeReply> paigeSend(
    String? threadId,
    String text,
    String lang, [
    List<PressAttachment> files = const [],
  ]) async => throw notInThisBuild;
  @override
  Future<PressPaigeTurn> paigeLocalTurn(
    String? threadId,
    String text,
    String lang, [
    List<PressAttachment> files = const [],
  ]) async => throw notInThisBuild;
  @override
  Future<PressPaigeReply> paigeLocalAnswer(
    String? threadId,
    String text,
    String reply, [
    List<String> fileNames = const [],
  ]) async => throw notInThisBuild;
  @override
  Future<void> forgetPaigeThread(String threadId) async {}
  @override
  Future<PressLinkMeta> fetchMeta(String url) async => throw notInThisBuild;
  @override
  Future<PressDraft> draftContent(String kind, String channel, String title, String notes) async =>
      throw notInThisBuild;
  @override
  Future<PressDraft> writeRelease(String angle, String facts) async => throw notInThisBuild;
  @override
  Future<String> suggestTone(String title, String source, String? mentionId) async =>
      throw notInThisBuild;
  @override
  Future<String> monthSummary(String month, String today, String lang) async =>
      throw notInThisBuild;
  @override
  Future<void> proposePitch(String contactId, String angle, String lang) async =>
      throw notInThisBuild;
  @override
  Future<void> proposeMediaList(String story, String? listId, String listName, String lang) async =>
      throw notInThisBuild;
  @override
  Future<void> proposeBrief(String kind, String subject, String? contactId) async =>
      throw notInThisBuild;
  @override
  Future<void> proposePrompts(String lang) async => throw notInThisBuild;
  @override
  Future<void> paigeUndo(String threadId, String messageId) async => throw notInThisBuild;
  @override
  Future<String?> resolveSuggestion(String id, bool accept) async => throw notInThisBuild;
  @override
  Future<void> runSweep(String what) async => throw notInThisBuild;

  String newsroomContact = '';

  /// There is no newsroom page without the server.
  @override
  Future<String?> newsroomUrl(String lang, String? releaseId) async => null;

  @override
  Future<String> newsroomEmail() async => newsroomContact;
  @override
  Future<void> setNewsroomEmail(String email) async {
    if (email.isNotEmpty && !email.contains('@')) throw no('bad_email');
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
    if (offline) throw offlineFailure;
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
      syncError: x.syncError,
    );
    for (var i = 0; i < campaignList.length; i++) {
      campaignList[i] = c(campaignList[i]);
    }
    return const SyncResult(pushed: 0, rejected: 0, accounts: 0, events: 0);
  }

  // ── Paige's suggestions (ADR-0034), as the core makes them
  // (`press_desk.rs`): follow-ups planned for today or before, and
  // campaigns past their end still open, and the review queue's rows the
  // test has. Each waits for the member.

  final agent = AgentStandIn()
    ..canUndo = ((p) =>
        p.action == 'press.server_suggestion' && p.args.length > 2 && p.args[2] == 'memory')
    ..takeBack = (_) async {};

  Iterable<AgentCandidate> _agentFound() sync* {
    if (organization == null) return;
    final today = DateTime.now().toIso8601String().substring(0, 10);
    String day(String s) => s.length >= 10 ? s.substring(0, 10) : s;
    // Follow-ups due, by campaign: two or more of one campaign are one
    // grouped reminder, as the core makes them.
    final due = <String?, List<PressPitch>>{};
    for (final p in pitchList) {
      final on = p.followUpOn;
      if (on == null || p.status != 'sent' || day(on).compareTo(today) > 0) continue;
      (due[p.campaignId] ??= []).add(p);
    }
    for (final MapEntry(key: campaign, value: pitches) in due.entries) {
      final c = campaignList.where((c) => c.id == campaign).firstOrNull;
      if (c != null && pitches.length > 1) {
        yield AgentCandidate(
          kind: 'remind',
          action: 'press.follow_ups',
          dedupe:
              'press.follow_ups:${c.id}:${[for (final p in pitches) '${p.id}:${p.followUpOn}'].join(',')}',
          subject: [c.id],
          args: [c.name, '${pitches.length}'],
          steps: [
            for (final p in pitches)
              AgentStep(action: 'press.follow_up', args: [p.subjectEn, p.subjectFr, p.followUpOn!]),
          ],
        );
        continue;
      }
      for (final p in pitches) {
        yield AgentCandidate(
          kind: 'remind',
          action: 'press.follow_up',
          dedupe: 'press.follow_up:${p.id}:${p.followUpOn}',
          subject: [p.id],
          args: [p.subjectEn, p.subjectFr, p.followUpOn!],
        );
      }
    }
    for (final s in suggestionList) {
      yield AgentCandidate(
        kind: 'record',
        action: 'press.server_suggestion',
        dedupe: 'press.suggestion:${s.id}',
        subject: [s.id],
        args: [s.titleEn, s.titleFr, s.kind],
      );
    }
    for (final c in campaignList) {
      final ends = c.endsOn;
      if (ends == null ||
          !{'active', 'paused'}.contains(c.status) ||
          day(ends).compareTo(today) >= 0) {
        continue;
      }
      yield AgentCandidate(
        kind: 'record',
        action: 'press.close_campaign',
        dedupe: 'press.close:${c.id}:$ends',
        subject: [c.id],
        args: [c.name, ends],
      );
    }
  }

  final _agentCeilingOrder = ['off', 'suggest', 'prepare', 'act'];

  @override
  Future<List<AgentCap>> agentCeiling() async => agent.orgCaps;

  @override
  Future<List<AgentCap>> setAgentCeiling(List<AgentCap> caps) async {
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
  Future<AgentSettings> agentSetAct(String kind, bool on) async => agent.setAct(kind, on);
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
    if (p.action == 'press.server_suggestion') {
      suggestionList.removeWhere((s) => s.id == p.subject.first);
      return;
    }
    if (p.action != 'press.close_campaign') return;
    final c = campaignList.where((x) => x.id == p.subject.first).firstOrNull;
    if (c == null) throw no('gone');
    await saveCampaign(
      PressCampaign(
        id: c.id,
        name: c.name,
        channel: c.channel,
        status: 'done',
        objective: c.objective,
        budgetCad: c.budgetCad,
        startsOn: c.startsOn,
        endsOn: c.endsOn,
        createdAt: c.createdAt,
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
