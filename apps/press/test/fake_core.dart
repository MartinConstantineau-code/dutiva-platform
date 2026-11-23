// An in-memory core for widget tests. It keeps the few rules a screen's
// test leans on (blank names, the newsroom's two languages, a pitch sent
// once) with the core's own codes; the rules themselves are tested in Rust
// (`press.rs`).

import 'package:dutiva_press/core_port.dart';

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
