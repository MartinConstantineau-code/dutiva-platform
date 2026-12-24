import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

// An in-memory stand-in for the Rust core, with the memory rules the
// screens rely on. The core's own tests hold the real rules.

import 'package:dutiva_assistant/stand_in.dart';
import 'package:dutiva_bridge/wellness.dart';
import 'package:dutiva_wellness/core_port.dart';

import 'fake_speech.dart';

class FakeCore implements CorePort {
  /// Mira's voice: what the product's speech service can do, what it
  /// heard, and the calls made.
  VoiceCaps voice = const VoiceCaps(stt: false, tts: false);
  final List<int> transcribed = [];
  final List<FakeCall> calls = [];

  @override
  Future<VoiceCaps> voiceCaps() async => voice;
  @override
  Future<String> transcribe(Uint8List pcm, int sampleRate, String lang) async {
    transcribed.add(pcm.length);
    return 'I slept well';
  }

  // The core's routes (ADR-0003), as its tests hold them.
  @override
  String? voiceListenRoute({
    required bool onDevice,
    required bool server,
    required bool platform,
    required bool consent,
  }) => onDevice
      ? 'device'
      : server
      ? 'server'
      : platform && consent
      ? 'platform'
      : null;
  // The core's speaking plan and line rule (ADR-0004), as its tests hold
  // them.
  @override
  SpeakPlan voiceSpeakPlan(SpeakFacts f) {
    final pack = isVoiceId(f.packVoice);
    final server = isVoiceId(f.serverVoice);
    // The core's local rule: the approved voice, English, and a device
    // that passes — the local engine then replaces the server's, they
    // never share a call.
    final dev = f.localFacts;
    final local =
        f.localVoice == 'june-pocket@1' &&
        f.lang.startsWith('en') &&
        dev != null &&
        dev.freeMemMb >= 1500 &&
        dev.abi64 &&
        !dev.powerSaver &&
        dev.thermal <= 1 &&
        dev.warmupSpeed >= 1.2 &&
        dev.cpuDotprodFp16;
    final voice = local ? f.localVoice : (server ? f.serverVoice : '');
    final sources = <SpeakSource>[
      if (local && pack && f.packVoice == f.localVoice) SpeakSource.recorded,
      if (!local && server && pack && f.packVoice == f.serverVoice) SpeakSource.recorded,
      if (local) SpeakSource.local,
      if (!local && server) SpeakSource.server,
      if (!local && !server && f.platformVoice) SpeakSource.platform,
      SpeakSource.captions,
    ];
    return SpeakPlan(
      voice: voice,
      packVoice: pack ? f.packVoice : '',
      sources: sources,
      safety: [
        if (pack) SpeakSource.recorded,
        if (f.platformVoice) SpeakSource.platform,
        SpeakSource.captions,
      ],
    );
  }

  @override
  SpeakSource voiceLineSource(
    SpeakPlan plan,
    String caption,
    List<String> packKeys, {
    required bool isSafety,
  }) {
    final key = lineKey(caption);
    final inPack = key.isNotEmpty && packKeys.any((k) => lineKey(k) == key);
    for (final s in isSafety ? plan.safety : plan.sources) {
      final can = switch (s) {
        SpeakSource.recorded => inPack && plan.packVoice.isNotEmpty,
        SpeakSource.local => !isSafety,
        SpeakSource.server => !isSafety,
        SpeakSource.platform || SpeakSource.captions => true,
      };
      if (can) return s;
    }
    return SpeakSource.captions;
  }

  /// The voice `portal-voice` speaks, per language: none, as today, unless
  /// a test says.
  final Map<String, String> serverVoices = {};
  @override
  Future<String> voiceServerVoice(String lang) async => serverVoices[lang] ?? '';

  /// The core's recipe check, as its tests hold it: the pack's voice only
  /// with an approved recipe for it (here, a recipe naming it with an
  /// `approval`).
  @override
  String voicePackVoice(String voice, String? recipe) {
    if (recipe == null || !isVoiceId(voice)) return '';
    try {
      final r = jsonDecode(recipe) as Map<String, Object?>;
      final ok = r['id'] == voice && (r['approval'] as String? ?? '').trim().isNotEmpty;
      return ok ? voice : '';
    } on Object {
      return '';
    }
  }

  @override
  String lipsyncLineKey(String text) => lineKey(text);

  // Crisis detection (ADR-0005): the core's own rule, read from its data
  // — the patterns are ECMA regexes, which Dart's RegExp reads alike.
  // NFKC has no Dart spelling; the cases the screens send don't need it.
  Map<String, Object?>? _crisisData;
  Map<String, Object?> get _crisis => _crisisData ??= jsonDecode(
    File('../../core/dutiva-core/src/data/crisis.json').readAsStringSync(),
  ) as Map<String, Object?>;

  List<RegExp> _crisisPats(String kind) => [
    for (final p in _crisis[kind]! as List) RegExp(p as String, caseSensitive: false),
  ];

  static const _leet = {
    '0': 'o',
    '1': 'i',
    '3': 'e',
    '4': 'a',
    '5': 's',
    '7': 't',
    '@': 'a',
    r'$': 's',
  };

  String _crisisNormalize(String text) {
    var t = text
        .replaceAll(RegExp('[\u200b-\u200d\u2060\ufeff\u00ad]'), '')
        .replaceAll(RegExp('[‘’ʼ′]'), "'");
    t = t.replaceAllMapped(RegExp(r'\S+'), (m) {
      final tok = m[0]!;
      if (!RegExp('[a-zà-ÿ]', caseSensitive: false).hasMatch(tok) ||
          !RegExp('[013457@\$]').hasMatch(tok)) {
        return tok;
      }
      return tok.replaceAllMapped(RegExp('[013457@\$]'), (c) => _leet[c[0]] ?? c[0]!);
    });
    return t.replaceAllMapped(
      RegExp(r'\b(?:[a-zà-ÿ] ){3,}[a-zà-ÿ]\b', caseSensitive: false),
      (m) => m[0]!.replaceAll(' ', ''),
    );
  }

  @override
  CrisisSignal crisisSignal(String text) {
    final norm = _crisisNormalize(text);
    bool hit(String kind) => _crisisPats(kind).any((re) => re.hasMatch(text) || re.hasMatch(norm));
    return CrisisSignal(selfHarm: hit('self'), others: hit('others'));
  }

  @override
  int crisisWindow() => _crisis['window']! as int;

  @override
  bool threadCrisis(List<String> recent) => recent.reversed
      .take(crisisWindow())
      .any((t) => crisisSignal(t).selfHarm || crisisSignal(t).others);

  @override
  ThinkSource thinkSource({
    required CrisisSignal signal,
    required bool deviceOk,
    required bool online,
  }) => (signal.selfHarm || signal.others)
      ? ThinkSource.crisis
      : deviceOk
      ? ThinkSource.device
      : online
      ? ThinkSource.server
      : ThinkSource.offline;

  /// What June was asked to say on the server, and the recorded lines
  /// turned into parts (their tracks' text), in order.
  final List<String> serverSaid = [];
  final List<String?> serverTrusted = [];
  final List<String> recordedSaid = [];

  /// The server's answer to each text: by default one part of a second.
  /// A test can hold the parts back or fail the stream ([FakeParts]), or
  /// make the request itself fail ([serverFails]).
  FakeParts Function(String text, String voice)? serverAnswer;
  Failure? serverFails;

  @override
  Future<SpeechParts> recordedSpeech({
    required String voice,
    required String track,
    required Uint8List wav,
  }) async {
    final text = (jsonDecode(track) as Map<String, Object?>)['text']! as String;
    recordedSaid.add(text);
    return FakeParts.of([fakePart(text, voice: voice, track: track)]);
  }

  @override
  Future<SpeechParts> serverSpeech({
    required String text,
    required String lang,
    required String voice,
    String? trustedTextId,
  }) async {
    serverTrusted.add(trustedTextId);
    if (voice != ownVoiceId && trustedTextId == null) {
      throw const Failure(kind: FailureKind.rejected, code: 'voice_permit_refused');
    }
    serverSaid.add(text);
    if (serverFails case final f?) throw f;
    return serverAnswer?.call(text, voice) ?? FakeParts.of([fakePart(text, voice: voice)]);
  }

  @override
  String voiceSpokenText(String markdown) => markdown.replaceAll('*', '');
  @override
  CallMachine newVoiceCall({bool bufferReplies = false}) {
    final call = FakeCall(bufferReplies: bufferReplies);
    calls.add(call);
    return call;
  }

  /// The lines made for her lips, in order.
  final List<FakeLipsync> lines = [];
  @override
  LipsyncMachine newLipsyncLine({
    required String caption,
    required String lang,
    required double pace,
    bool silent = false,
    bool exact = false,
  }) {
    final line = FakeLipsync(caption, lang: lang, pace: pace, silent: silent, exact: exact);
    lines.add(line);
    return line;
  }

  String? email = 'm@example.ca';
  int syncs = 0;

  /// Check-ins by day, as the core keeps them.
  final Map<String, Checkin> checkins = {};

  /// Thrown by [saveCheckin] while set.
  Failure? saveFailure;

  /// Mira's side: the conversation, what the next reply streams, and how
  /// the next send fails (the core takes the member's message back).
  final List<MiraMessage> miraLog = [];
  final List<MiraMessage> earlierMiraLog = [];
  Future<MiraPage>? nextMiraPage;
  final List<String> miraBefores = [];
  bool miraHasMore = false;

  /// The vault's held crisis turns (ADR-0005, decision 3), as the core
  /// keeps them: one per thread, a new one replacing the old. Tests seed
  /// it directly (with the `heldAt` they need) or through
  /// [miraHoldUnsent] — it is the "same vault" a restarted app reads.
  final Map<String, MiraUnsent> heldUnsent = {};

  /// The clock `heldAt` is stamped with (`null` is "now"): set it back
  /// to age a hold past the core's day.
  DateTime? heldClock;

  /// Everything network-bound answers Offline while set — the fake's
  /// airplane mode.
  bool offline = false;

  /// How many sends ran (each `miraSend`/`miraSendWithPhotos`): the
  /// "sent once" check counts them.
  int miraSendCalls = 0;

  /// How many `miraRetryUnsent` streams ran.
  int miraRetries = 0;

  /// The sources the next reply carries (`meta.sources` on the wire);
  /// [memberSources] simulates a member row whose meta held them — the
  /// screen must still never show the line on a member's message.
  List<MiraSource> miraSources = const [];
  List<MiraSource> memberSources = const [];
  List<MiraEvent> miraReply = [
    _event(MiraEventKind.delta, text: 'Noted. '),
    _event(MiraEventKind.delta, text: 'Walks help you.'),
  ];
  List<MiraProposal> miraProposals = const [
    MiraProposal(index: 0, kind: 'memory', content: 'Walks help in the morning', status: 'pending'),
  ];
  Failure? miraFailure;

  /// The send's stream ends with no reply and no error, as a browser's
  /// stream can when the core's failure never arrives.
  bool miraEndsQuietly = false;
  final Map<String, bool> keptMira = {};

  /// While set, her reply waits for it before it streams (she is writing).
  Completer<void>? miraGate;

  /// The field guide, with the core's rules the screens rely on.
  final List<GuideLine> guideLines = [];
  final Set<String> guideShared = {};
  int _guideIds = 0;

  static const _kinds = {
    's1': ['note', 'reason'],
    's2': ['reason'],
    's3': ['sign', 'move'],
    's4': ['move', 'note'],
    's5': ['sign', 'move'],
    's6': ['move', 'note', 'letter'],
    's7': ['note'],
    's8': ['note'],
    's9': ['note'],
  };

  static GuideLine line(
    String id,
    String section,
    String kind,
    String body, {
    String? mode,
    String source = 'member',
    bool due = false,
  }) => GuideLine(
    id: id,
    section: section,
    kind: kind,
    body: body,
    mode: mode,
    source: source,
    stillTrueDue: due,
    pendingSync: false,
    providerInclude: false,
  );

  static MiraEvent _event(MiraEventKind kind, {String text = '', bool safety = false}) =>
      MiraEvent(kind: kind, text: text, tools: const [], proposals: const [], safety: safety);

  /// Thrown by [sync] while set.
  Failure? syncFailure;

  /// Thrown by [verifyCode] for any code but 123456.
  static const goodCode = '123456';

  // Memories: one the member typed, one Mira proposed and the member kept,
  // one only on this device, a draft Mira proposed, and one due for
  // "Still true?".
  final List<Memory> memoryList = [
    _memory('m1', 'Mornings go better after a short walk.'),
    _memory('m2', 'Sunday calls help me reset.', source: 'model_proposed'),
    _memory('m3', 'I sleep better with the window open.', deviceOnly: true),
    _memory(
      'd1',
      'Evenings with friends leave you rested.',
      source: 'model_proposed',
      confirmed: false,
    ),
    _memory(
      'r1',
      'Off screens by 22:00 on weeknights.',
      kind: 'plan',
      review: '2020-01-01T00:00:00Z',
    ),
  ];

  static Memory _memory(
    String id,
    String text, {
    String kind = 'fact',
    String source = 'member_entered',
    bool confirmed = true,
    String? review,
    bool deviceOnly = false,
  }) => Memory(
    id: id,
    kind: kind,
    text: text,
    source: source,
    deviceOnly: deviceOnly,
    assistantMayRead: confirmed && !deviceOnly,
    confirmed: confirmed,
    reviewAt: review,
    createdAt: '2026-11-01T12:00:00Z',
    pendingSync: false,
    syncState: 'synced',
  );

  int _find(String id) {
    final i = memoryList.indexWhere((m) => m.id == id);
    if (i < 0) throw const Failure(kind: FailureKind.memoryNotFound, code: '');
    return i;
  }

  Memory _kept(Memory m, {required bool read}) => Memory(
    id: m.id,
    kind: m.kind,
    text: m.text,
    source: m.source,
    deviceOnly: m.deviceOnly,
    assistantMayRead: read,
    confirmed: true,
    createdAt: m.createdAt,
    pendingSync: true,
    syncState: 'pending',
  );

  @override
  Future<String?> signedInEmail() async => email;
  @override
  Future<void> requestCode(String email) async {
    if (email.startsWith('stranger')) {
      throw const Failure(kind: FailureKind.rejected, code: 'otp_disabled');
    }
  }

  @override
  Future<void> verifyCode(String email, String code) async {
    if (code != goodCode) throw const Failure(kind: FailureKind.rejected, code: 'otp_expired');
    this.email = email;
  }

  @override
  Future<void> signOut() async => email = null;
  @override
  Future<String?> lastSyncAt() async => null;
  @override
  Future<void> sync() async {
    syncs++;
    if (offline) throw const Failure(kind: FailureKind.offline, code: '');
    if (syncFailure != null) throw syncFailure!;
  }

  @override
  Future<List<Memory>> memories() async => List.of(memoryList);
  @override
  Future<List<Memory>> memoriesDueForReview() async =>
      memoryList.where((m) => m.confirmed && m.reviewAt != null).toList();

  @override
  Future<void> setMemoryConsent(String id, bool allow) async {
    final i = memoryList.indexWhere((m) => m.id == id);
    final m = memoryList[i];
    // As the core: letting Mira read a pattern while the patterns
    // journey switch is closed is refused.
    if (allow &&
        m.kind == 'pattern' &&
        m.confirmed &&
        !m.deviceOnly &&
        !journeyPrivacyState.patterns) {
      throw const Failure(kind: FailureKind.invalidMemory, code: 'invalid_memory');
    }
    memoryList[i] = Memory(
      id: m.id,
      kind: m.kind,
      text: m.text,
      source: m.source,
      deviceOnly: m.deviceOnly,
      assistantMayRead: allow,
      confirmed: m.confirmed,
      createdAt: m.createdAt,
      pendingSync: true,
      syncState: 'pending',
    );
  }

  @override
  Future<void> retryMemorySync(String id) async {
    final i = memoryList.indexWhere((m) => m.id == id);
    final m = memoryList[i];
    memoryList[i] = Memory(
      id: m.id,
      kind: m.kind,
      text: m.text,
      source: m.source,
      deviceOnly: m.deviceOnly,
      assistantMayRead: m.assistantMayRead,
      confirmed: m.confirmed,
      createdAt: m.createdAt,
      pendingSync: true,
      syncState: 'pending',
    );
  }

  @override
  Future<String> carryText(String id) async {
    final m = memoryList.firstWhere((m) => m.id == id);
    if (!m.confirmed || m.deviceOnly) {
      throw const Failure(kind: FailureKind.invalidMemory, code: 'invalid_memory');
    }
    return m.text;
  }

  @override
  Future<String> keepCarried(String text, String kind, {required bool deviceOnly}) async {
    final t = carriedText(text);
    if (t == null || t.length > 4000) {
      throw const Failure(kind: FailureKind.invalidMemory, code: 'invalid_memory');
    }
    final id = 'carried${memoryList.length}';
    memoryList.insert(
      0,
      Memory(
        id: id,
        kind: kind,
        text: t,
        source: 'imported',
        deviceOnly: deviceOnly,
        assistantMayRead: false,
        confirmed: true,
        createdAt: '2026-11-10T12:00:00Z',
        pendingSync: !deviceOnly,
        syncState: deviceOnly ? 'synced' : 'pending',
      ),
    );
    return id;
  }

  @override
  String? carriedText(String raw) {
    final t = raw.replaceAll('\r\n', '\n').trim();
    return t.isEmpty ? null : t;
  }

  @override
  Future<String> remember(NewMemory memory) async {
    final m = Memory(
      id: 'new${memoryList.length}',
      kind: memory.kind,
      text: memory.text.trim(),
      source: 'member_entered',
      deviceOnly: memory.deviceOnly,
      assistantMayRead: memory.assistantMayRead && !memory.deviceOnly,
      confirmed: true,
      createdAt: '2026-11-10T12:00:00Z',
      pendingSync: !memory.deviceOnly,
      syncState: memory.deviceOnly ? 'synced' : 'pending',
    );
    memoryList.insert(0, m);
    return m.id;
  }

  @override
  Future<void> confirmMemory(String id) async {
    final i = _find(id);
    memoryList[i] = _kept(memoryList[i], read: true);
  }

  @override
  Future<void> declineMemory(String id) async => memoryList.removeAt(_find(id));
  @override
  Future<void> forgetMemory(String id) async => memoryList.removeAt(_find(id));
  @override
  Future<void> answerMemoryReview(String id, bool stillTrue) async {
    final i = _find(id);
    if (!stillTrue) {
      memoryList.removeAt(i);
      return;
    }
    memoryList[i] = _kept(memoryList[i], read: memoryList[i].assistantMayRead);
  }

  @override
  Future<Checkin?> checkin(String day) async => checkins[day];

  /// What Story's mood chart reads; empty by default. Tests set the
  /// twelve weeks they want to see.
  List<Checkin> historyCheckins = const [];
  @override
  Future<List<Checkin>> recentCheckins() async => List.of(historyCheckins);

  /// The core's rules: the scales, something said, the note trimmed.
  @override
  Future<Checkin> saveCheckin(
    String day, {
    int? mood,
    int? energy,
    String? note,
    int? sensoryLoad,
    bool miraReads = true,
  }) async {
    if (saveFailure != null) throw saveFailure!;
    final n = note?.trim();
    final text = n == null || n.isEmpty ? null : n;
    bool bad(int? v) => v != null && (v < 1 || v > 5);
    if (bad(mood) ||
        bad(energy) ||
        bad(sensoryLoad) ||
        (mood == null && energy == null && sensoryLoad == null && text == null)) {
      throw const Failure(kind: FailureKind.invalidCheckin, code: '');
    }
    final existing = checkins[day];
    return checkins[day] = Checkin(
      day: day,
      mood: mood,
      energy: energy,
      sensoryLoad: sensoryLoad,
      miraReads: miraReads,
      note: text,
      dayMode: existing?.dayMode,
      pendingSync: true,
      modeRefused: existing?.modeRefused,
    );
  }

  @override
  Future<String> miraThread() async {
    if (_local) return 'local-1';
    if (offline) throw const Failure(kind: FailureKind.offline, code: '');
    // As the core: a turn held before any thread existed ('') moves onto
    // the thread, its time kept; the newer hold wins if both exist.
    final orphan = heldUnsent.remove('');
    if (orphan != null) {
      final mine = heldUnsent['t1'];
      if (mine == null || orphan.heldAt.compareTo(mine.heldAt) > 0) {
        heldUnsent['t1'] = MiraUnsent(
          threadId: 't1',
          text: orphan.text,
          lang: orphan.lang,
          photos: orphan.photos,
          selfHarm: orphan.selfHarm,
          others: orphan.others,
          heldAt: orphan.heldAt,
          stale: false,
        );
      }
    }
    return 't1';
  }

  /// Other conversations, besides the open one ('t1').
  final List<MiraThreadSummary> miraThreadList = [];
  final Map<String, String> miraVotes = {};
  final List<String> deletedThreads = [];
  int newThreads = 0;

  @override
  Future<List<MiraThreadSummary>> miraThreads() async => _local ? [] : List.of(miraThreadList);
  @override
  Future<String> miraNewThread() async {
    newThreads++;
    miraLog.clear();
    return 't${newThreads + 1}';
  }

  @override
  Future<void> deleteMiraThread(String threadId) async {
    deletedThreads.add(threadId);
    miraThreadList.removeWhere((t) => t.id == threadId);
  }

  @override
  Future<String> miraTakeBack(String threadId, String messageId) async {
    final i = miraLog.indexWhere((m) => m.id == messageId);
    final words = miraLog[i].content;
    miraLog.removeRange(i, miraLog.length);
    return words;
  }

  @override
  Future<void> miraFeedback(String messageId, String signal) async => miraVotes[messageId] = signal;
  @override
  Future<List<MiraFeedback>> miraFeedbackFor(List<String> messageIds) async => [
    for (final id in messageIds)
      if (miraVotes[id] case final s?) MiraFeedback(messageId: id, signal: s),
  ];

  @override
  Future<MiraPage> miraMessages(String threadId, {String? before}) async {
    if (_local) return MiraPage(messages: List.of(localLog), hasMore: false);
    if (offline) throw const Failure(kind: FailureKind.offline, code: '');
    miraBefores.add(before ?? '');
    final pending = nextMiraPage;
    if (pending != null) {
      nextMiraPage = null;
      return await pending;
    }
    return MiraPage(
      messages: List.of(before == null ? miraLog : earlierMiraLog),
      hasMore: before == null && miraHasMore,
    );
  }

  // The held crisis turn (ADR-0005, decision 3), as the core holds it.

  /// A `heldAt` older than a day makes the hold `stale` — the core's
  /// named 24-hour limit.
  static const staleAfter = Duration(hours: 24);

  bool _stale(String heldAt) =>
      DateTime.now().toUtc().difference(DateTime.parse(heldAt).toUtc()) > staleAfter;

  @override
  Future<void> miraHoldUnsent({
    required String threadId,
    required String message,
    required String lang,
    required List<Uint8List> photos,
    required CrisisSignal signal,
  }) async {
    // Only a crisis turn is held; an ordinary failed send is refused.
    if (!(signal.selfHarm || signal.others)) {
      throw const Failure(kind: FailureKind.invalidMessage, code: '');
    }
    final text = message.trim();
    if ((text.isEmpty && photos.isEmpty) || text.length > 4000 || (lang != 'en' && lang != 'fr')) {
      throw const Failure(kind: FailureKind.invalidMessage, code: '');
    }
    if (photos.length > 3) throw const Failure(kind: FailureKind.invalidPhoto, code: 'count');
    heldUnsent[threadId] = MiraUnsent(
      threadId: threadId,
      text: text,
      lang: lang,
      photos: List.of(photos),
      selfHarm: signal.selfHarm,
      others: signal.others,
      heldAt: (heldClock ?? DateTime.now().toUtc()).toIso8601String(),
      stale: false,
    );
  }

  @override
  Future<MiraUnsent?> miraUnsent({String? threadId}) async {
    final held = threadId == null
        ? heldUnsent.values.fold<MiraUnsent?>(
            null,
            (a, b) => a == null || b.heldAt.compareTo(a.heldAt) > 0 ? b : a,
          )
        : heldUnsent[threadId];
    if (held == null) return null;
    return MiraUnsent(
      threadId: held.threadId,
      text: held.text,
      lang: held.lang,
      photos: held.photos,
      selfHarm: held.selfHarm,
      others: held.others,
      heldAt: held.heldAt,
      stale: _stale(held.heldAt),
    );
  }

  @override
  Future<void> miraClearUnsent(String threadId) async => heldUnsent.remove(threadId);

  @override
  Stream<MiraEvent> miraRetryUnsent(String threadId, {bool force = false}) async* {
    miraRetries++;
    var held = heldUnsent[threadId];
    if (held == null) return;
    if (_stale(held.heldAt) && !force) return;
    if (offline) throw const Failure(kind: FailureKind.offline, code: '');
    if (threadId == '') {
      // As the core: no thread yet — the server names one first.
      threadId = await miraThread();
      held = heldUnsent[threadId];
      if (held == null) return;
    }
    // No double send (the core's newest-page check): the last member
    // message being the held text, written after the hold, means a
    // response was lost — clear instead of sending again.
    final member = miraLog.where((m) => m.role == 'member').lastOrNull;
    if (member != null &&
        member.content.trim() == held.text &&
        DateTime.parse(member.createdAt).isAfter(DateTime.parse(held.heldAt))) {
      heldUnsent.remove(threadId);
      return;
    }
    try {
      yield* held.photos.isEmpty
          ? miraSend(threadId, held.text, held.lang)
          : miraSendWithPhotos(threadId, held.text, held.lang, held.photos);
      heldUnsent.remove(threadId);
    } on Object {
      rethrow; // the hold stays
    }
  }

  /// How many photos each turn with photos carried.
  final List<int> miraPhotoCounts = [];
  final Map<String, String> renamed = {};
  int _nextImages = 0;
  int _takeImages() {
    final n = _nextImages;
    _nextImages = 0;
    return n;
  }

  @override
  Stream<MiraEvent> miraSendWithPhotos(
    String threadId,
    String message,
    String lang,
    List<Uint8List> photos,
  ) {
    if (_local) {
      return Stream.error(const Failure(kind: FailureKind.rejected, code: 'local_no_photos'));
    }
    miraPhotoCounts.add(photos.length);
    _nextImages = photos.length;
    return miraSend(threadId, message, lang);
  }

  @override
  Future<void> renameMiraThread(String threadId, String title) async =>
      renamed[threadId] = title.trim();

  @override
  Stream<MiraEvent> miraSend(String threadId, String message, String lang) async* {
    miraSendCalls++;
    if (_local) {
      yield* _localSend(message);
      return;
    }
    if (offline) throw const Failure(kind: FailureKind.offline, code: '');
    if (miraFailure != null) throw miraFailure!;
    if (miraEndsQuietly) return;
    final n = miraLog.length;
    miraLog.add(
      MiraMessage(
        imageCount: _takeImages(),
        id: 'm$n',
        role: 'member',
        content: message,
        createdAt: '2026-11-10T09:0$n:00Z',
        proposals: const [],
        sources: memberSources,
      ),
    );
    yield MiraEvent(
      kind: MiraEventKind.member,
      text: '',
      messageId: 'm$n',
      tools: const [],
      proposals: const [],
      safety: false,
    );
    if (miraGate case final gate?) await gate.future;
    final text = StringBuffer();
    for (final e in miraReply) {
      if (e.kind == MiraEventKind.delta) text.write(e.text);
      if (e.kind == MiraEventKind.restart) text.clear();
      if (e.kind == MiraEventKind.replace) {
        text
          ..clear()
          ..write(e.text);
      }
      yield e;
    }
    miraLog.add(
      MiraMessage(
        imageCount: 0,
        id: 'r$n',
        role: 'mira',
        content: text.toString(),
        createdAt: '2026-11-10T09:0$n:30Z',
        proposals: miraProposals,
        sources: miraSources,
      ),
    );
    yield MiraEvent(
      kind: MiraEventKind.done,
      text: '',
      messageId: 'r$n',
      tools: const [],
      proposals: miraProposals,
      safety: false,
    );
  }

  void _answer(String id, int index, String status, String? scope) {
    final i = miraLog.indexWhere((m) => m.id == id);
    final m = miraLog[i];
    if (m.proposals[index].status != 'pending') {
      throw const Failure(kind: FailureKind.invalidMessage, code: '');
    }
    miraLog[i] = MiraMessage(
      imageCount: 0,
      id: m.id,
      role: m.role,
      content: m.content,
      createdAt: m.createdAt,
      sources: m.sources,
      proposals: [
        for (final q in m.proposals)
          q.index == index
              ? MiraProposal(
                  index: q.index,
                  kind: q.kind,
                  content: q.content,
                  status: status,
                  scope: scope,
                )
              : q,
      ],
    );
  }

  @override
  Future<String> keepMiraProposal(String messageId, int index, {required bool deviceOnly}) async {
    _answer(messageId, index, 'accepted', deviceOnly ? 'device' : 'account');
    keptMira[messageId] = deviceOnly;
    return 'kept-$messageId';
  }

  @override
  Future<void> declineMiraProposal(String messageId, int index) async =>
      _answer(messageId, index, 'declined', null);

  @override
  Future<Checkin> setDayMode(String day, String? mode) async {
    final c = checkins[day];
    return checkins[day] = Checkin(
      day: day,
      mood: c?.mood,
      energy: c?.energy,
      sensoryLoad: c?.sensoryLoad,
      miraReads: c?.miraReads ?? true,
      note: c?.note,
      dayMode: mode,
      pendingSync: true,
      refused: c?.refused,
    );
  }

  @override
  Future<Guide> guide() async => Guide(lines: List.of(guideLines), shared: guideShared.toList());

  /// What the glance and Your days show; empty by default.
  Glance glanceView = const Glance(
    week: [],
    checkins: 0,
    habitKeeps: [],
    keeps: 0,
    empty: true,
    lowDays: 0,
    lowKept: 0,
  );
  List<DayCard> dayCards = const [];
  @override
  Future<Glance> glance(String today) async => glanceView;
  @override
  Future<List<DayCard>> yourDays(String today, int count, int offsetMinutes) async {
    final byDay = {for (final d in dayCards) d.day: d};
    for (final (day, e) in journal.reversed) {
      final c = byDay[day];
      byDay[day] = DayCard(
        day: day,
        mood: c?.mood,
        energy: c?.energy,
        note: c?.note,
        dayMode: c?.dayMode,
        kept: c?.kept ?? const [],
        entries: [e, ...?c?.entries],
      );
    }
    final days = byDay.keys.where((d) => d.compareTo(today) <= 0).toList()
      ..sort((a, b) => b.compareTo(a));
    return [for (final d in days.take(count)) byDay[d]!];
  }

  /// The journal (day, entry), oldest first; new entries land on [entryDay].
  final List<(String, JournalEntry)> journal = [];
  String entryDay = '2026-11-10';

  JournalEntry _entry(
    String id,
    String body,
    bool shared, {
    bool pending = false,
    String? syncError,
  }) => JournalEntry(
    id: id,
    body: body,
    sharedWithMira: shared,
    createdAt: '${entryDay}T12:00:00Z',
    pendingSync: pending,
    syncError: syncError,
  );

  /// Marks an entry as the server-conflicted state the real core exposes.
  void markJournalConflict(String id) => _replace(
    id,
    (e) => _entry(id, e.body, e.sharedWithMira, pending: true, syncError: 'sync_conflict'),
  );

  /// Marks an entry as refused for a reason other than a newer server version.
  void markJournalRefused(String id) => _replace(
    id,
    (e) => _entry(id, e.body, e.sharedWithMira, pending: true, syncError: 'key_conflict'),
  );

  /// Marks an entry as locally written and not yet server-admitted.
  void markJournalPending(String id) =>
      _replace(id, (e) => _entry(id, e.body, e.sharedWithMira, pending: true));

  void _replace(String id, JournalEntry Function(JournalEntry) f) {
    final i = journal.indexWhere((p) => p.$2.id == id);
    journal[i] = (journal[i].$1, f(journal[i].$2));
  }

  @override
  Future<String> addJournalEntry(String body) async {
    final id = 'j${journal.length}';
    journal.add((entryDay, _entry(id, body.trim(), false)));
    return id;
  }

  @override
  Future<void> editJournalEntry(String id, String body) async =>
      _replace(id, (e) => _entry(id, body.trim(), e.sharedWithMira));
  @override
  Future<void> shareJournalEntry(String id, bool shared) async =>
      _replace(id, (e) => _entry(id, e.body, shared));
  @override
  Future<void> deleteJournalEntry(String id) async => journal.removeWhere((p) => p.$2.id == id);

  /// This week's letter, and what the app asked for (day, lang, write).
  Letter? letter;
  final List<(String, String, bool)> letterAsks = [];
  @override
  Future<Letter?> sundayLetter(String today, String lang, {required bool write}) async {
    letterAsks.add((today, lang, write));
    return letter;
  }

  /// Your record, newest first; the account's name.
  final List<RecordItem> record = [];
  String? name;

  @override
  Future<List<RecordItem>> recordItems() async => List.of(record);
  @override
  Future<String> addRecordItem(
    String kind,
    String title, {
    String? note,
    String? occurredOn,
  }) async {
    final id = 'r${record.length}';
    record.insert(
      0,
      RecordItem(
        id: id,
        kind: kind,
        title: title.trim(),
        note: note,
        occurredOn: occurredOn,
        miraShared: false,
        createdAt: '2026-11-10T12:00:00Z',
        pendingSync: false,
        syncError: null,
      ),
    );
    return id;
  }

  @override
  Future<void> shareRecordItem(String id, bool shared) async {
    final i = record.indexWhere((r) => r.id == id);
    final r = record[i];
    record[i] = RecordItem(
      id: r.id,
      kind: r.kind,
      title: r.title,
      note: r.note,
      occurredOn: r.occurredOn,
      miraShared: shared,
      createdAt: r.createdAt,
      pendingSync: true,
      syncError: r.syncError,
    );
  }

  /// Marks a record item as refused because the server admitted a newer version.
  void markRecordConflict(String id) {
    final i = record.indexWhere((r) => r.id == id);
    final r = record[i];
    record[i] = RecordItem(
      id: r.id,
      kind: r.kind,
      title: r.title,
      note: r.note,
      occurredOn: r.occurredOn,
      miraShared: r.miraShared,
      createdAt: r.createdAt,
      pendingSync: true,
      syncError: 'sync_conflict',
    );
  }

  @override
  Future<void> removeRecordItem(String id) async => record.removeWhere((r) => r.id == id);
  @override
  Future<String?> memberName() async => name;

  /// Your data: consent (null: the read fails), the copy, erasure; the
  /// review desk's index (what is left after each try).
  bool? cloud = false;
  String exportJson = '{"exported_at": "2026-11-10T12:00:00Z"}';
  bool deleted = false;
  final List<int> indexLeft = [];
  int indexCalls = 0;

  @override
  Future<int> sharedWithMiraCount() async =>
      journal.where((p) => p.$2.sharedWithMira && journeyPrivacyState.journal).length +
      record
          .where((r) => r.miraShared && (r.kind != 'event' || journeyPrivacyState.milestones))
          .length +
      checkins.values.where((c) => c.miraReads && journeyPrivacyState.moodChart).length;

  /// Who can see the journey (S7): one switch per part, all open until
  /// the member closes one. Closing patterns withdraws the pattern
  /// memories Mira may read, remembered so opening it again restores
  /// those, and only those — as the core does.
  JourneyPrivacy journeyPrivacyState = const JourneyPrivacy(
    moodChart: true,
    milestones: true,
    journal: true,
    patterns: true,
  );
  final List<String> _patternsWithdrawn = [];

  /// Test-controlled transport state for journey-consent conflicts.
  final Map<String, String> journeySyncErrors = {};

  @override
  Future<JourneyPrivacy> journeyPrivacy() async => journeyPrivacyState;

  @override
  Future<String?> journeySyncError(String part) async => journeySyncErrors[part];

  @override
  Future<void> setJourneyPrivacy(String part, bool allowed) async {
    final p = journeyPrivacyState;
    switch (part) {
      case 'mood_chart':
        journeyPrivacyState = JourneyPrivacy(
          moodChart: allowed,
          milestones: p.milestones,
          journal: p.journal,
          patterns: p.patterns,
        );
      case 'milestones':
        journeyPrivacyState = JourneyPrivacy(
          moodChart: p.moodChart,
          milestones: allowed,
          journal: p.journal,
          patterns: p.patterns,
        );
      case 'journal':
        journeyPrivacyState = JourneyPrivacy(
          moodChart: p.moodChart,
          milestones: p.milestones,
          journal: allowed,
          patterns: p.patterns,
        );
      case 'patterns':
        journeyPrivacyState = JourneyPrivacy(
          moodChart: p.moodChart,
          milestones: p.milestones,
          journal: p.journal,
          patterns: allowed,
        );
      default:
        throw const Failure(kind: FailureKind.invalidCheckin, code: '');
    }
    if (part != 'patterns') return;
    if (allowed) {
      for (final id in List.of(_patternsWithdrawn)) {
        final i = memoryList.indexWhere((m) => m.id == id);
        if (i >= 0 && memoryList[i].kind == 'pattern' && memoryList[i].confirmed) {
          await setMemoryConsent(id, true);
        }
        _patternsWithdrawn.remove(id);
      }
    } else {
      for (final m in List.of(memoryList)) {
        if (m.kind == 'pattern' && m.confirmed && m.assistantMayRead && !m.deviceOnly) {
          _patternsWithdrawn.add(m.id);
          await setMemoryConsent(m.id, false);
        }
      }
    }
  }

  @override
  Future<int> stopSharingEverything() async {
    final n = await sharedWithMiraCount();
    for (final (_, e) in List.of(journal)) {
      if (e.sharedWithMira) await shareJournalEntry(e.id, false);
    }
    for (final r in List.of(record)) {
      if (r.miraShared) await shareRecordItem(r.id, false);
    }
    for (final c in List.of(checkins.values)) {
      if (c.miraReads) {
        await saveCheckin(
          c.day,
          mood: c.mood,
          energy: c.energy,
          note: c.note,
          sensoryLoad: c.sensoryLoad,
          miraReads: false,
        );
      }
    }
    return n;
  }

  // Where Mira thinks and where the words are kept (ADR-0012), as the
  // core holds them.

  /// `dutiva`, `device` or `own`.
  String brain = 'dutiva';

  /// The member's own model, as kept, and its key (never shown).
  OwnModel? keptModel;
  String? keptToken;

  /// The model servers on this computer and home network, by address as
  /// the core keeps it, with the models each offers: Ollama with two
  /// models, unless a test says otherwise. Any other private address
  /// answers nothing (`Offline`).
  Map<String, List<String>> modelServers = {
    'http://localhost:11434/v1': ['llama3.2:3b', 'mistral:7b'],
  };

  /// Servers that refuse a probe without an access token.
  Set<String> tokenServers = {};

  /// Nothing answers any probe, wherever it asks (the model app closed).
  bool probeOffline = false;

  /// Every address a probe asked, normalized.
  final List<String> probed = [];

  /// Whether the server lets this member use its cloud AI; null fails as
  /// offline does.
  bool? cloudAccess = true;

  /// `synced` or `device`, and every mode set, in order.
  String storage = 'synced';
  final List<String> storageSets = [];

  /// The member's own model's conversation (the vault's, migration 13):
  /// one thread, and the canned line every local turn answers with.
  final List<MiraMessage> localLog = [];
  String localReply = 'I hear you. Take the time you need.';
  int clearedLocal = 0;
  bool forgotLocalTalks = false;

  bool get _local => brain != 'dutiva';

  @override
  Future<String> assistantBrain() async => brain;

  @override
  Future<void> setAssistantBrain(String brain) async {
    if (!const ['dutiva', 'device', 'own'].contains(brain)) {
      throw const Failure(kind: FailureKind.rejected, code: 'unknown_brain');
    }
    if (brain == 'own' && keptModel == null) {
      throw const Failure(kind: FailureKind.rejected, code: 'no_own_model');
    }
    this.brain = brain;
  }

  @override
  Future<OwnModel?> ownModel() async => keptModel;

  // The member's own voice (ADR-0014): the core's rules, mirrored so the
  // screen can be driven; the rules themselves are tested in Rust.
  OwnVoice? keptVoice;
  String? keptVoiceKey;

  @override
  Future<OwnVoice?> ownVoice() async => keptVoice;

  @override
  Future<void> setOwnVoice(
    String url, {
    String? key,
    required String ttsModel,
    required String voice,
    required String sttModel,
  }) async {
    var base = url.trim();
    while (base.endsWith('/')) {
      base = base.substring(0, base.length - 1);
    }
    final uri = Uri.tryParse(base);
    if (uri == null || uri.host.isEmpty || !(uri.isScheme('https') || uri.isScheme('http'))) {
      throw const Failure(kind: FailureKind.rejected, code: 'bad_address');
    }
    if (uri.isScheme('http')) ownModelAddress(base);
    if (ttsModel.trim().isEmpty && sttModel.trim().isEmpty) {
      throw const Failure(kind: FailureKind.invalidMessage, code: '');
    }
    final same = keptVoice?.url == base;
    if (!same) keptVoiceKey = null;
    if (key != null) keptVoiceKey = key.trim().isEmpty ? null : key.trim();
    keptVoice = OwnVoice(
      url: base,
      host: uri.host,
      hasKey: keptVoiceKey != null,
      ttsModel: ttsModel.trim(),
      voice: voice.trim(),
      sttModel: sttModel.trim(),
      speak: same && keptVoice!.speak,
      listen: same && keptVoice!.listen,
    );
  }

  @override
  Future<void> setOwnVoiceUse({required bool speak, required bool listen}) async {
    final v = keptVoice;
    if (v == null) throw const Failure(kind: FailureKind.rejected, code: 'no_own_voice');
    if ((speak && v.ttsModel.isEmpty) || (listen && v.sttModel.isEmpty)) {
      throw const Failure(kind: FailureKind.rejected, code: 'no_model');
    }
    keptVoice = OwnVoice(
      url: v.url,
      host: v.host,
      hasKey: v.hasKey,
      ttsModel: v.ttsModel,
      voice: v.voice,
      sttModel: v.sttModel,
      speak: speak,
      listen: listen,
    );
  }

  @override
  Future<void> clearOwnVoice() async {
    keptVoice = null;
    keptVoiceKey = null;
  }

  @override
  Future<void> setOwnModel(String url, String model, {String? key}) async {
    final base = ownModelAddress(url);
    final name = model.trim();
    if (name.isEmpty || name.length > 200) {
      throw const Failure(kind: FailureKind.invalidMessage, code: '');
    }
    if (keptModel?.url != base) keptToken = null;
    if (key != null) keptToken = key.trim().isEmpty ? null : key.trim();
    keptModel = OwnModel(
      url: base,
      model: name,
      hasKey: keptToken != null,
      cloud: ownModelIsCloud(base),
    );
  }

  @override
  Future<void> clearOwnModel({required bool forgetTalks}) async {
    clearedLocal++;
    forgotLocalTalks = forgetTalks;
    if (brain == 'own') brain = 'dutiva';
    keptModel = null;
    keptToken = null;
    if (forgetTalks) localLog.clear();
  }

  @override
  Future<List<String>> ownModelProbe(String url, {String? key}) async {
    final base = ownModelAddress(url);
    probed.add(base);
    final models = modelServers[base];
    if (probeOffline || models == null) throw const Failure(kind: FailureKind.offline, code: '');
    final tok = key ?? (keptModel?.url == base ? keptToken : null);
    if (tokenServers.contains(base) && (tok == null || tok.isEmpty)) {
      throw const Failure(kind: FailureKind.rejected, code: 'needs_key');
    }
    return List.of(models);
  }

  @override
  List<String> ownModelSuggestions() => const [
    'http://localhost:11434',
    'http://localhost:1234',
    'http://localhost:8080',
    'http://localhost:1337',
  ];

  @override
  bool ownModelIsCloud(String url) {
    final uri = Uri.tryParse(url.trim());
    return uri != null && uri.isScheme('https') && !_privateHost(uri.host.toLowerCase());
  }

  /// The core's `chat_base`, as its tests hold it: `http` only at a
  /// private address, `https` anywhere; `/v1` added to a bare address.
  String ownModelAddress(String url) {
    const bad = Failure(kind: FailureKind.rejected, code: 'bad_address');
    final raw = url.trim();
    final at = raw.indexOf('://');
    if (at < 0) throw bad;
    final scheme = raw.substring(0, at).toLowerCase();
    if (scheme != 'http' && scheme != 'https') throw bad;
    final rest = raw.substring(at + 3);
    final authority = rest.split(RegExp('[/?#]')).first;
    if (authority.isEmpty || authority.contains('@')) throw bad;
    String host;
    if (authority.startsWith('[')) {
      host = authority.substring(1).split(']').first.toLowerCase();
    } else {
      final colon = authority.lastIndexOf(':');
      host = colon >= 0 && RegExp(r'^\d*$').hasMatch(authority.substring(colon + 1))
          ? authority.substring(0, colon)
          : authority;
      host = host.toLowerCase();
    }
    if (scheme == 'http' && !_privateHost(host)) {
      throw const Failure(kind: FailureKind.rejected, code: 'not_private');
    }
    final path = rest.substring(authority.length).replaceAll(RegExp(r'/+$'), '');
    return '$scheme://${authority.toLowerCase()}${path.isEmpty ? '/v1' : path}';
  }

  // A model on this device (ADR-0018): the core's hand-off, over the one
  // local thread. A crisis turn files the fixed reply and has no lines.
  final deviceAsks = <(String, String)>[];
  final deviceAsked = <(String, String)>[];
  String fixedReply = 'I’m really glad you told me. 9-8-8 answers any time.';

  @override
  Future<AssistantTurn> assistantTurn(String threadId, String text, String lang) async {
    final n = localLog.length;
    final crisis = crisisSignal(text);
    localLog.add(
      MiraMessage(
        imageCount: 0,
        id: 'lm$n',
        role: 'member',
        content: text,
        createdAt: '2026-11-10T09:0$n:00Z',
        proposals: const [],
        sources: const [],
      ),
    );
    if (crisis.selfHarm || crisis.others) {
      localLog.add(
        MiraMessage(
          imageCount: 0,
          id: 'lr$n',
          role: 'mira',
          content: fixedReply,
          createdAt: '2026-11-10T09:0$n:30Z',
          proposals: const [],
          sources: const [],
        ),
      );
      return AssistantTurn(
        kind: 'crisis',
        others: crisis.others,
        threadId: threadId,
        messageId: 'lm$n',
        replyId: 'lr$n',
        lines: const [],
        safetyReply: fixedReply,
      );
    }
    return AssistantTurn(
      kind: 'turn',
      others: false,
      threadId: threadId,
      messageId: 'lm$n',
      lines: [
        const ChatLine(role: 'system', content: 'You are Mira'),
        ChatLine(role: 'user', content: text),
      ],
    );
  }

  @override
  Future<AssistantReply> assistantAnswer(String threadId, String messageId, String reply) async {
    final n = localLog.length;
    final text = reply.trim();
    localLog.add(
      MiraMessage(
        imageCount: 0,
        id: 'lr$n',
        role: 'mira',
        content: text,
        createdAt: '2026-11-10T09:0$n:30Z',
        proposals: const [],
        sources: const [],
      ),
    );
    return AssistantReply(threadId: threadId, messageId: 'lr$n', text: text, proposals: const []);
  }

  @override
  Future<String> assistantTakeBack(String threadId, String messageId) async {
    final i = localLog.indexWhere((m) => m.id == messageId);
    final words = localLog[i].content;
    localLog.removeRange(i, localLog.length);
    return words;
  }

  @override
  Future<List<ChatLine>> assistantAsk(String kind, String lang, String today) async {
    deviceAsks.add((kind, today));
    if (kind == 'letter' && letter != null) return const [];
    return [
      const ChatLine(role: 'system', content: 'You are Mira'),
      ChatLine(role: 'user', content: 'ask:$kind'),
    ];
  }

  @override
  Future<String?> assistantAsked(String kind, String lang, String today, String reply) async {
    deviceAsked.add((kind, reply));
    if (kind == 'letter') {
      letter = Letter(weekKey: '2026-W46', body: reply, lang: lang);
    }
    return reply;
  }

  static bool _privateHost(String host) {
    if (host == 'localhost' || host.endsWith('.localhost') || host.endsWith('.local')) return true;
    final v4 = RegExp(r'^(\d+)\.(\d+)\.(\d+)\.(\d+)$').firstMatch(host);
    if (v4 != null) {
      final a = int.parse(v4.group(1)!);
      final b = int.parse(v4.group(2)!);
      return a == 127 ||
          a == 10 ||
          (a == 172 && b >= 16 && b <= 31) ||
          (a == 192 && b == 168) ||
          (a == 169 && b == 254);
    }
    if (host.contains(':')) {
      return host == '::1' ||
          host.startsWith('fc') ||
          host.startsWith('fd') ||
          host.startsWith('fe8');
    }
    return false;
  }

  @override
  Future<String> storageMode() async => storage;

  @override
  Future<void> setStorageMode(String mode) async {
    if (mode != 'synced' && mode != 'device') {
      throw const Failure(kind: FailureKind.rejected, code: 'unknown_storage');
    }
    storageSets.add(mode);
    storage = mode;
  }

  @override
  Future<bool> cloudAiAccess() async {
    if (offline) throw const Failure(kind: FailureKind.offline, code: '');
    return cloudAccess ?? (throw const Failure(kind: FailureKind.offline, code: ''));
  }

  /// The build's cloud AI (the core's switch): on unless a test turns it off.
  bool cloudOn = true;
  @override
  Future<bool> cloudAiOn() async => cloudOn;

  /// A turn with the member's own model: the vault keeps both sides, and
  /// the model answers with [localReply].
  Stream<MiraEvent> _localSend(String message) async* {
    final n = localLog.length;
    localLog.add(
      MiraMessage(
        imageCount: 0,
        id: 'lm$n',
        role: 'member',
        content: message,
        createdAt: '2026-11-10T09:0$n:00Z',
        proposals: const [],
        sources: const [],
      ),
    );
    yield MiraEvent(
      kind: MiraEventKind.member,
      text: '',
      messageId: 'lm$n',
      tools: const [],
      proposals: const [],
      safety: false,
    );
    yield _event(MiraEventKind.delta, text: localReply);
    localLog.add(
      MiraMessage(
        imageCount: 0,
        id: 'lr$n',
        role: 'mira',
        content: localReply,
        createdAt: '2026-11-10T09:0$n:30Z',
        proposals: const [],
        sources: const [],
      ),
    );
    yield MiraEvent(
      kind: MiraEventKind.done,
      text: '',
      messageId: 'lr$n',
      tools: const [],
      proposals: const [],
      safety: false,
    );
  }

  @override
  Future<bool> cloudAiConsent() async =>
      cloud ?? (throw const Failure(kind: FailureKind.offline, code: 'offline'));
  @override
  Future<void> setCloudAiConsent(bool on) async => cloud = on;
  @override
  Future<String> exportData() async => exportJson;
  bool deleteIncomplete = false;

  @override
  Future<void> deleteAccount() async {
    deleted = true;
    email = null;
    if (deleteIncomplete) {
      throw const Failure(kind: FailureKind.rejected, code: 'delete_incomplete');
    }
  }

  @override
  Future<int> indexReviewedKnowledge() async {
    indexCalls++;
    return indexLeft.isEmpty ? 0 : indexLeft.removeAt(0);
  }

  /// Habits by id (name, small version), and the days each was ticked.
  final Map<String, (String, String?)> habitRows = {};
  final Set<(String, String)> habitTicks = {};
  final Set<String> habitPendingRows = {};
  final Map<String, String> habitSyncErrors = {};
  final Set<(String, String)> tickPendingRows = {};
  final Map<(String, String), String> tickSyncErrors = {};

  @override
  Future<List<Habit>> habits(String day) async => [
    for (final MapEntry(key: id, value: (name, small)) in habitRows.entries)
      Habit(
        id: id,
        name: name,
        smallVersion: small,
        done: habitTicks.contains((id, day)),
        pendingSync:
            habitPendingRows.contains(id) ||
            habitSyncErrors.containsKey(id) ||
            tickPendingRows.contains((id, day)) ||
            tickSyncErrors.containsKey((id, day)),
        habitPendingSync: habitPendingRows.contains(id),
        habitSyncError: habitSyncErrors[id],
        tickPendingSync: tickPendingRows.contains((id, day)),
        tickSyncError: tickSyncErrors[(id, day)],
      ),
  ];
  @override
  Future<String> addHabit(String name) async {
    final id = 'h${habitRows.length}';
    habitRows[id] = (name.trim(), null);
    return id;
  }

  @override
  Future<void> setHabitDone(String id, String day, bool done) async =>
      done ? habitTicks.add((id, day)) : habitTicks.remove((id, day));
  @override
  Future<void> setHabitSmallVersion(String id, String text) async =>
      habitRows[id] = (habitRows[id]!.$1, text.trim().isEmpty ? null : text.trim());
  @override
  Future<void> removeHabit(String id) async => habitRows.remove(id);

  int versionsSaved = 0;
  final List<String> restored = [];
  List<GuideVersion> versionList = const [];
  ProviderNote note = const ProviderNote(
    days: 30,
    checkins: 0,
    guideLines: [],
    notes: [],
    habits: [],
    record: [],
  );

  @override
  Future<void> setGuideLineProvider(String id, bool include) async {
    final i = guideLines.indexWhere((l) => l.id == id);
    final l = guideLines[i];
    guideLines[i] = GuideLine(
      id: l.id,
      section: l.section,
      kind: l.kind,
      body: l.body,
      mode: l.mode,
      source: l.source,
      stillTrueDue: l.stillTrueDue,
      pendingSync: true,
      syncError: l.syncError,
      linkType: l.linkType,
      linkRef: l.linkRef,
      pairId: l.pairId,
      providerInclude: include,
    );
  }

  @override
  Future<void> saveGuideVersion() async => versionsSaved++;
  @override
  Future<List<GuideVersion>> guideVersions() async => versionList;
  @override
  Future<void> restoreGuideVersion(String versionId) async => restored.add(versionId);
  @override
  Future<ProviderNote> providerNote(String today, int days) async => note;

  /// A stand-in for the core's link suggestion: a habit named, an
  /// exercise's title, or a pause.
  @override
  LinkCandidate? guideSuggestLink(
    String body,
    List<(String, String)> habits,
    List<String> slugs,
    List<String> titles,
  ) {
    final b = body.toLowerCase();
    for (final (id, name) in habits) {
      if (name.length >= 3 && b.contains(name.toLowerCase())) {
        return LinkCandidate(linkType: 'habit', linkRef: id, label: name);
      }
    }
    for (var i = 0; i < slugs.length; i++) {
      if (b.contains(titles[i].toLowerCase())) {
        return LinkCandidate(linkType: 'exercise', linkRef: slugs[i], label: titles[i]);
      }
    }
    if (b.contains('breath')) {
      return const LinkCandidate(linkType: 'practice', linkRef: 'breathe', label: 'breathe');
    }
    return null;
  }

  @override
  Future<void> setGuideLineLink(String id, String? linkType, String? linkRef) async {
    final i = guideLines.indexWhere((l) => l.id == id);
    final l = guideLines[i];
    guideLines[i] = GuideLine(
      id: l.id,
      section: l.section,
      kind: l.kind,
      body: l.body,
      mode: l.mode,
      source: l.source,
      stillTrueDue: l.stillTrueDue,
      pendingSync: true,
      syncError: l.syncError,
      linkType: linkType,
      linkRef: linkRef,
      pairId: l.pairId,
      providerInclude: l.providerInclude,
    );
  }

  /// Marks a guide line as refused because the server admitted a newer version.
  void markGuideConflict(String id) {
    final i = guideLines.indexWhere((l) => l.id == id);
    final l = guideLines[i];
    guideLines[i] = GuideLine(
      id: l.id,
      section: l.section,
      kind: l.kind,
      body: l.body,
      mode: l.mode,
      source: l.source,
      stillTrueDue: l.stillTrueDue,
      pendingSync: true,
      syncError: 'sync_conflict',
      linkType: l.linkType,
      linkRef: l.linkRef,
      pairId: l.pairId,
      providerInclude: l.providerInclude,
    );
  }

  @override
  Future<void> pairGuideLine(String id, String? signId) async {
    final i = guideLines.indexWhere((l) => l.id == id);
    final l = guideLines[i];
    guideLines[i] = GuideLine(
      id: l.id,
      section: l.section,
      kind: l.kind,
      body: l.body,
      mode: l.mode,
      source: l.source,
      stillTrueDue: l.stillTrueDue,
      pendingSync: true,
      syncError: l.syncError,
      linkType: l.linkType,
      linkRef: l.linkRef,
      pairId: signId,
      providerInclude: l.providerInclude,
    );
  }

  /// A stand-in for the core's gentle checks: the shape, not every word.
  @override
  GentleChecks guideGentleChecks(String body, String kind) {
    if (body.trim().length < 3) {
      return const GentleChecks(tooLong: false, namesLabel: false, needsFullDay: false);
    }
    final kinder = body.contains('should') ? body.replaceAll('should', 'could') : null;
    return GentleChecks(
      tooLong: kind != 'note' && kind != 'letter' && body.trim().split(RegExp(r'\s+')).length > 20,
      kinder: kinder,
      namesLabel: RegExp(r'\bmeds\b|medication', caseSensitive: false).hasMatch(body),
      needsFullDay: kind == 'move' && RegExp(r'\b(an hour|gym)\b').hasMatch(body.toLowerCase()),
    );
  }

  @override
  List<String> guideSectionKinds(String section) => _kinds[section] ?? const [];

  @override
  Future<String> addGuideLine(String section, String body, {String? kind, String? mode}) async {
    final k = kind ?? _kinds[section]!.first;
    if (!_kinds[section]!.contains(k) || body.trim().isEmpty) {
      throw const Failure(kind: FailureKind.invalidGuide, code: '');
    }
    final id = 'g${_guideIds++}';
    guideLines.add(
      line(id, section, k, body.trim(), mode: section == 's4' ? (mode ?? 'steady') : null),
    );
    return id;
  }

  int _line(String id) {
    final i = guideLines.indexWhere((l) => l.id == id);
    if (i < 0) throw const Failure(kind: FailureKind.invalidGuide, code: '');
    return i;
  }

  @override
  Future<void> editGuideLine(String id, String body, String kind) async {
    final l = guideLines[_line(id)];
    guideLines[_line(id)] = line(id, l.section, kind, body.trim(), mode: l.mode, source: l.source);
  }

  @override
  Future<void> affirmGuideLine(String id) async {
    final l = guideLines[_line(id)];
    guideLines[_line(id)] = line(id, l.section, l.kind, l.body, mode: l.mode, source: l.source);
  }

  @override
  Future<void> removeGuideLine(String id) async => guideLines.removeAt(_line(id));

  @override
  Future<void> setGuideSectionShared(String section, bool shared) async {
    if (section == 's6') throw const Failure(kind: FailureKind.invalidGuide, code: '');
    shared ? guideShared.add(section) : guideShared.remove(section);
  }

  @override
  Future<String> keepMiraGuideLine(String messageId, int index, String body) async {
    final m = miraLog.firstWhere((m) => m.id == messageId);
    final p = m.proposals[index];
    final id = 'g${_guideIds++}';
    guideLines.add(
      line(id, p.guideSection!, p.guideKind ?? 'note', body.trim(), source: 'mira_proposed'),
    );
    _answer(messageId, index, 'accepted', null);
    return id;
  }

  // ── greeting, exercises, paths, community ──────────────────────────
  String? greetingText;
  final List<ExerciseRun> runs = [];
  final Map<String, (List<ExerciseAnswer>, String?)> finished = {};
  final List<PathEnrollment> enrollments = [];
  CommunityMe me = const CommunityMe(tier: 'new', suspended: false, joined: []);
  final List<CommunityPost> posts = [];
  final List<String> submitted = [];
  final List<String> postAudiences = [];
  PostOutcome nextOutcome = const PostOutcome(status: 'published', crisis: false);
  final List<(String, String)> reports = [];
  final List<(String, String)> handleNoteRequests = [];

  static const exercise = Exercise(
    id: 'ex1',
    slug: 'wind-down',
    titleEn: 'Wind-down',
    titleFr: 'Descente',
    summaryEn: 'Lights low, one slow thing.',
    summaryFr: 'Lumières basses, une chose lente.',
    stepsEn: ['Dim the lights.', 'What is one slow thing?'],
    stepsFr: ['Baissez les lumières.', 'Quelle chose lente ?'],
    category: 'sleep',
    writingEn: [false, true],
    writingFr: [false, true],
  );

  static PathStep _step(int n) => PathStep(
    position: n,
    titleEn: 'Step $n',
    titleFr: 'Pas $n',
    bodyEn: 'Do step $n.',
    bodyFr: 'Faites le pas $n.',
  );

  static final path = GrowthPath(
    id: 'p1',
    slug: 'gentle-evenings',
    titleEn: 'Gentle evenings',
    titleFr: 'Des soirées douces',
    summaryEn: 'Two small steps.',
    summaryFr: 'Deux petits pas.',
    theme: 'sleep',
    steps: [_step(1), _step(2)],
  );

  static const square = CommunitySpace(
    id: 's1',
    slug: 'open-floor',
    kind: 'open',
    nameEn: 'The public square',
    nameFr: 'La place publique',
    descEn: 'Open to all.',
    descFr: 'Ouverte à tous.',
    isPublic: true,
  );

  static CommunityPost postOf(
    String id,
    String body, {
    String? parent,
    bool mine = false,
    String kind = 'post',
    String? milestoneOn,
    String status = 'published',
    String createdAt = '2026-11-10T09:00:00Z',
    String? publishedAt,
    bool pinned = false,
  }) => CommunityPost(
    editable: mine && const {'published', 'rejected', 'expired'}.contains(status),
    id: id,
    spaceId: 's1',
    parentId: parent,
    handleText: mine ? 'quiet river' : 'sam',
    body: body,
    status: status,
    isBot: false,
    isPrompt: false,
    pinned: pinned,
    mine: mine,
    createdAt: createdAt,
    publishedAt: publishedAt,
    topics: const [],
    hardTopic: false,
    kind: kind,
    milestoneOn: milestoneOn,
    held: false,
    saved: false,
  );

  @override
  Future<String?> miraGreeting(String lang) async => greetingText;

  /// Mira's reflection on a saved check-in: what the card shows next.
  String? reflectionText;

  /// Thrown by [miraCheckinReflection] while set.
  Failure? reflectionFailure;

  /// Every reflection request, in order (mood, energy, sensory load,
  /// note, lang).
  final reflectionCalls = <(int?, int?, int?, String?, String)>[];

  @override
  Future<String?> miraCheckinReflection({
    int? mood,
    int? energy,
    int? sensoryLoad,
    String? note,
    required String lang,
  }) async {
    reflectionCalls.add((mood, energy, sensoryLoad, note, lang));
    if (reflectionFailure != null) throw reflectionFailure!;
    return reflectionText;
  }

  @override
  Future<List<Exercise>> exercises() async => const [exercise];
  @override
  Future<String> startExercise(String exerciseId, {required bool byMira}) async {
    final id = 'run${runs.length}';
    runs.add(ExerciseRun(runId: id, exercise: exercise));
    return id;
  }

  @override
  Future<void> finishExercise(String runId, List<ExerciseAnswer> answers, String? closing) async =>
      finished[runId] = (answers, closing);

  /// The paths on offer; a test adds a second one to see "Other paths".
  List<GrowthPath> pathsList = [path];

  @override
  Future<Paths> paths() async =>
      Paths(paths: List.of(pathsList), enrollments: List.of(enrollments));
  @override
  Future<String> startPath(String pathId) async {
    enrollments.add(
      PathEnrollment(
        id: 'e1',
        pathId: pathId,
        status: 'active',
        donePositions: Uint32List(0),
        startedAt: 'x',
        finishedAt: null,
      ),
    );
    return 'e1';
  }

  @override
  Future<void> setPathStep(String enrollmentId, int position, bool done) async {
    final e = enrollments.single;
    final next = <int>{...e.donePositions.where((p) => p != position), if (done) position}.toList()
      ..sort();
    // The fake's clock is the tests' morning (10 November 2026): a
    // finished path is dated then, a reopened one carries no date.
    final finished = next.length == 2;
    enrollments[0] = PathEnrollment(
      id: e.id,
      pathId: e.pathId,
      status: finished ? 'finished' : 'active',
      donePositions: Uint32List.fromList(next),
      startedAt: e.startedAt,
      finishedAt: finished ? '2026-11-10T09:00:00Z' : null,
    );
  }

  @override
  Future<void> leavePath(String enrollmentId) async => enrollments.clear();
  @override
  Future<ExerciseRun> keepMiraExercise(String messageId, int index) async {
    _answer(messageId, index, 'accepted', null);
    final run = ExerciseRun(runId: 'run-mira', exercise: exercise);
    runs.add(run);
    return run;
  }

  @override
  Future<String> keepMiraPath(String messageId, int index) async {
    _answer(messageId, index, 'accepted', null);
    return startPath('p1');
  }

  @override
  Future<CommunityMe> communityMe() async {
    if (offline) throw const Failure(kind: FailureKind.offline, code: '');
    if (communityFailure case final f?) throw f;
    return me;
  }

  /// Thrown by [communityMe] while set: the community out of reach while
  /// the rest of the app works.
  Failure? communityFailure;

  bool botsHidden = false;
  @override
  Future<bool> hideBots() async => botsHidden;
  @override
  Future<void> setHideBots(bool hide) async => botsHidden = hide;

  /// What Today's pulse shows; none (no square) by default.
  CommunityPulse? pulse;
  @override
  Future<CommunityPulse> communityPulse() async =>
      pulse ?? const CommunityPulse(posts: [], weekCount: 0, rooms: []);
  @override
  Future<List<CommunitySpace>> spaces() async => const [square];
  @override
  Future<void> setSpaceJoined(String spaceId, bool joined) async {}

  /// Every room-page cursor, in request order.
  final threadBefores = <String>[];

  @override
  Future<List<CommunityPost>> threads(String spaceId, {String? before}) async {
    threadBefores.add(before ?? '');
    final page = posts.where((p) => p.parentId == null && p.spaceId == spaceId).toList();
    var rows = page;
    if (before != null) {
      final split = before.split('|');
      if (split.length == 3) {
        final stamp = split[0];
        final id = split[1];
        final pinned = split[2] == 'true';
        rows = rows.where((p) {
          if (p.pinned != pinned) return pinned && !p.pinned;
          final published = p.publishedAt;
          if (stamp.isEmpty) {
            return (published == null || published.isEmpty) && p.id.compareTo(id) < 0;
          }
          if (published == null || published.isEmpty) return true;
          return published.compareTo(stamp) < 0 || (published == stamp && p.id.compareTo(id) < 0);
        }).toList();
      } else if (split.length == 2) {
        final stamp = split[0];
        final id = split[1];
        rows = rows.where((p) {
          final published = p.publishedAt;
          if (p.pinned || published == null || published.isEmpty) return false;
          return published.compareTo(stamp) < 0 || (published == stamp && p.id.compareTo(id) < 0);
        }).toList();
      } else {
        rows = rows.where((p) {
          final published = p.publishedAt;
          return !p.pinned &&
              published != null &&
              published.isNotEmpty &&
              published.compareTo(before) < 0;
        }).toList();
      }
    }
    return rows.take(30).toList();
  }

  // The feed (ADR-0009): the fake weaves the same moments the core
  /// would — today's check-in first until done, then the unticked small
  /// kindnesses — so screens can be checked as the member sees them.
  /// Posts come back in posting order in both tabs here; the ranking is
  /// the core's, tested in Rust.
  Future<List<FeedItemView>> _feed(String today) async {
    final out = <FeedItemView>[];
    final done = checkins[today]?.mood != null;
    out.add(
      FeedItemView(
        kind: 'moment',
        moment: PrivateMomentView(
          kind: 'checkin_today',
          checkinDone: done,
          daysAgo: PlatformInt64Util.from(0),
          habits: const [],
        ),
      ),
    );
    for (final milestone in markedMilestones.where((m) => m.sharedPostId == null)) {
      out.add(
        FeedItemView(
          kind: 'moment',
          moment: PrivateMomentView(
            kind: 'milestone_share',
            checkinDone: false,
            daysAgo: PlatformInt64Util.from(0),
            habits: const [],
            text: milestone.text,
            milestoneId: milestone.id,
          ),
        ),
      );
    }
    final dayHabits = await habits(today);
    final open = dayHabits.where((h) => !h.done).toList();
    if (open.isNotEmpty || dayHabits.isEmpty || dayHabits.any((h) => h.pendingSync)) {
      out.add(
        FeedItemView(
          kind: 'moment',
          moment: PrivateMomentView(
            kind: 'habits',
            checkinDone: false,
            daysAgo: PlatformInt64Util.from(0),
            habits: [
              for (final h in open) HabitItem(id: h.id, name: h.name, smallVersion: h.smallVersion),
            ],
          ),
        ),
      );
    }
    out.addAll([
      for (final p in posts.where((p) => p.parentId == null)) FeedItemView(kind: 'post', post: p),
    ]);
    return out;
  }

  @override
  Future<List<FeedItemView>> forYouFeed(String today) async {
    if (offline) throw const Failure(kind: FailureKind.offline, code: '');
    return _feed(today);
  }

  /// Every Following older-page cursor, in request order.
  final followingBefores = <String>[];

  List<CommunityPost> _followingRows(String? before) {
    final rows = posts.where((p) => p.parentId == null).toList()
      ..sort((a, b) {
        final aKey = (a.publishedAt ?? a.createdAt, a.id);
        final bKey = (b.publishedAt ?? b.createdAt, b.id);
        final byTime = bKey.$1.compareTo(aKey.$1);
        return byTime != 0 ? byTime : bKey.$2.compareTo(aKey.$2);
      });
    if (before == null) return rows;
    final split = before.split('|');
    if (split.length == 2) {
      final stamp = split[0];
      final id = split[1];
      return rows.where((p) {
        final published = p.publishedAt ?? p.createdAt;
        return published.compareTo(stamp) < 0 || (published == stamp && p.id.compareTo(id) < 0);
      }).toList();
    }
    return rows.where((p) {
      final published = p.publishedAt ?? p.createdAt;
      return published.compareTo(before) < 0;
    }).toList();
  }

  @override
  Future<List<FeedItemView>> followingFeed(String today) async {
    if (offline) throw const Failure(kind: FailureKind.offline, code: '');
    // Moments are For you's; Following is the member's chosen order,
    // posts only. The fake keeps the page small enough for a pagination
    // test to exercise "Show older posts".
    return [for (final p in _followingRows(null).take(2)) FeedItemView(kind: 'post', post: p)];
  }

  @override
  Future<List<FeedItemView>> followingFeedPage(String today, String? before) async {
    if (offline) throw const Failure(kind: FailureKind.offline, code: '');
    followingBefores.add(before ?? '');
    return [for (final p in _followingRows(before).take(2)) FeedItemView(kind: 'post', post: p)];
  }

  /// What the member held or saved, for the card's filled state.
  final heldPosts = <String>{};
  final savedPostIds = <String>{};
  final mutedHandlesList = <String>[];
  final blockedTopicsList = <String>[];

  CommunityPost _postWith(CommunityPost p, {bool? held, bool? saved}) => CommunityPost(
    id: p.id,
    spaceId: p.spaceId,
    parentId: p.parentId,
    handleText: p.handleText,
    body: p.body,
    status: p.status,
    statusReason: p.statusReason,
    isBot: p.isBot,
    isPrompt: p.isPrompt,
    pinned: p.pinned,
    mine: p.mine,
    editable: p.editable,
    createdAt: p.createdAt,
    publishedAt: p.publishedAt,
    editedAt: p.editedAt,
    mediaPath: p.mediaPath,
    topics: p.topics,
    hardTopic: p.hardTopic,
    kind: p.kind,
    milestoneOn: p.milestoneOn,
    held: held ?? p.held,
    saved: saved ?? p.saved,
    holdCount: p.holdCount,
  );

  @override
  Future<void> setPostHeld(String postId, bool held) async {
    if (offline) throw const Failure(kind: FailureKind.offline, code: '');
    held ? heldPosts.add(postId) : heldPosts.remove(postId);
    final i = posts.indexWhere((p) => p.id == postId);
    if (i >= 0) posts[i] = _postWith(posts[i], held: held);
  }

  @override
  Future<void> setPostSaved(String postId, bool saved) async {
    if (offline) throw const Failure(kind: FailureKind.offline, code: '');
    saved ? savedPostIds.add(postId) : savedPostIds.remove(postId);
    final i = posts.indexWhere((p) => p.id == postId);
    if (i >= 0) posts[i] = _postWith(posts[i], saved: saved);
  }

  @override
  Future<void> setHandleMuted(String handle, bool muted) async {
    muted ? mutedHandlesList.add(handle) : mutedHandlesList.remove(handle);
  }

  @override
  Future<List<String>> mutedHandles() async => mutedHandlesList;

  @override
  Future<void> blockTopic(String key) async {
    blockedTopicsList.add(key);
  }

  @override
  Future<void> unblockTopic(String key) async {
    blockedTopicsList.remove(key);
  }

  @override
  Future<List<String>> topicBlocks() async => blockedTopicsList;

  /// Today's circles and the quiet following choices the tests make.
  final rowCheckins = <SharedCheckin>[];
  final openedCheckins = <String>{};
  final heldCheckins = <String>{};
  final followingHandles = <String>{};
  final blockedHandles = <String>{};
  final sharedMilestoneCalls = <(String, String, String)>[];

  static SharedCheckin checkinOf(
    String id,
    String handle,
    String mood, {
    String? line,
    bool mine = false,
  }) => SharedCheckin(
    id: id,
    handleText: handle,
    mood: mood,
    line: line,
    status: 'published',
    createdAt: '2026-11-10T09:00:00Z',
    publishedAt: '2026-11-10T09:00:00Z',
    mine: mine,
    opened: false,
    held: false,
  );

  SharedCheckin _checkinWith(SharedCheckin c, {bool? opened, bool? held}) => SharedCheckin(
    id: c.id,
    handleText: c.handleText,
    mood: c.mood,
    line: c.line,
    status: c.status,
    createdAt: c.createdAt,
    publishedAt: c.publishedAt,
    mine: c.mine,
    opened: opened ?? c.opened,
    held: held ?? c.held,
  );

  @override
  Future<List<SharedCheckin>> sharedCheckins() async {
    if (offline) throw const Failure(kind: FailureKind.offline, code: '');
    return [
      for (final c in rowCheckins)
        _checkinWith(c, opened: openedCheckins.contains(c.id), held: heldCheckins.contains(c.id)),
    ];
  }

  @override
  Future<void> markCheckinOpened(String id) async {
    openedCheckins.add(id);
  }

  @override
  Future<PostOutcome> shareCheckin(String mood, String? line, String lang) async {
    rowCheckins.removeWhere((c) => c.mine);
    rowCheckins.insert(
      0,
      checkinOf(
        'mine-${rowCheckins.length}',
        me.handle ?? 'quiet river',
        mood,
        line: line,
        mine: true,
      ),
    );
    return nextOutcome;
  }

  @override
  Future<void> setCheckinHeld(String checkinId, bool held) async {
    held ? heldCheckins.add(checkinId) : heldCheckins.remove(checkinId);
  }

  @override
  Future<void> takeDownCheckin(String checkinId) async {
    rowCheckins.removeWhere((c) => c.id == checkinId);
  }

  @override
  Future<CommunityProfile> profile(String handle) async {
    final clean = handle.replaceFirst('@', '');
    final profilePosts = posts
        .where(
          (p) =>
              p.handleText.replaceFirst('@', '').toLowerCase() == clean.toLowerCase() &&
              p.parentId == null,
        )
        .toList();
    return CommunityProfile(
      handle: clean,
      about: about.isEmpty ? 'A little about $clean.' : about,
      following: followingHandles.contains(clean),
      mine: me.handle != null && me.handle!.toLowerCase() == clean.toLowerCase(),
      milestones: profilePosts.where((p) => p.kind == 'milestone').toList(),
      posts: profilePosts.where((p) => p.kind != 'milestone').toList(),
    );
  }

  @override
  Future<void> setHandleFollowing(String handle, bool following) async {
    following ? followingHandles.add(handle) : followingHandles.remove(handle);
  }

  @override
  Future<void> setHandleBlocked(String handle, bool blocked) async {
    blocked ? blockedHandles.add(handle) : blockedHandles.remove(handle);
    if (blocked) followingHandles.remove(handle);
  }

  @override
  Future<PostOutcome> shareMilestone(String spaceId, String milestoneId, String audience) async {
    sharedMilestoneCalls.add((spaceId, milestoneId, audience));
    final m = markedMilestones.firstWhere((m) => m.id == milestoneId);
    final id = 'mp${posts.length + 1}';
    posts.insert(0, postOf(id, m.text, kind: 'milestone', milestoneOn: m.day, mine: true));
    await milestoneShared(milestoneId, id);
    return PostOutcome(status: 'published', postId: id, crisis: false);
  }

  String about = '';

  @override
  Future<PostOutcome> setAbout(String value) async {
    about = value;
    return nextOutcome;
  }

  final memberTopics = <TopicView>[];
  final markedMilestones = <MilestoneView>[];
  bool privateMoments = true;

  @override
  Future<List<CommunityTopic>> topicList() async => const [
    CommunityTopic(key: 'sleep', nameEn: 'Sleep', nameFr: 'Sommeil', position: 1),
    CommunityTopic(key: 'anxiety', nameEn: 'Anxiety', nameFr: 'Anxiété', position: 2),
  ];

  @override
  Future<List<TopicView>> topics() async => memberTopics;

  @override
  Future<void> addTopic(String key, String source) async {
    if (!memberTopics.any((t) => t.key == key)) {
      memberTopics.add(TopicView(key: key, source: source, createdAt: '2026-11-10T09:00:00Z'));
    }
  }

  @override
  Future<void> removeTopic(String key) async {
    memberTopics.removeWhere((t) => t.key == key);
  }

  @override
  Future<List<CommunityPost>> savedPosts() async =>
      posts.where((p) => p.saved || savedPostIds.contains(p.id)).toList();

  @override
  Future<String> markMilestone(String text, String day) async {
    final id = 'm${markedMilestones.length + 1}';
    markedMilestones.insert(
      0,
      MilestoneView(id: id, text: text, day: day, createdAt: '2026-11-10T09:00:00Z'),
    );
    return id;
  }

  @override
  Future<void> unmarkMilestone(String id) async {
    markedMilestones.removeWhere((m) => m.id == id);
  }

  @override
  Future<void> milestoneShared(String id, String postId) async {
    final i = markedMilestones.indexWhere((m) => m.id == id);
    if (i >= 0) {
      final m = markedMilestones[i];
      markedMilestones[i] = MilestoneView(
        id: m.id,
        text: m.text,
        day: m.day,
        createdAt: m.createdAt,
        sharedPostId: postId,
      );
    }
  }

  @override
  Future<List<MilestoneView>> milestones() async => markedMilestones;

  @override
  Future<bool> privateMomentsOn() async => privateMoments;

  @override
  Future<void> setPrivateMomentsOn(bool on) async {
    privateMoments = on;
  }

  @override
  Future<CommunityThread> thread(String postId) async => CommunityThread(
    first: posts.firstWhere((p) => p.id == postId),
    replies: posts.where((p) => p.parentId == postId).toList(),
  );
  @override
  Future<void> createHandle(String handle) async {
    if (handle.trim() == 'taken') {
      throw const Failure(kind: FailureKind.rejected, code: 'handle_taken');
    }
    me = CommunityMe(
      handle: handle.trim(),
      handleStatus: 'active',
      tier: 'new',
      suspended: false,
      joined: const [],
    );
  }

  @override
  Future<PostOutcome> post(
    String spaceId,
    String body, {
    String? parentId,
    String? mediaPath,
    String audience = 'square',
  }) async {
    if (offline) throw const Failure(kind: FailureKind.offline, code: '');
    submitted.add(body.trim());
    postAudiences.add(audience);
    final o = nextOutcome;
    if (o.status == 'published' && !o.crisis) {
      posts.add(postOf('c${posts.length}', body.trim(), parent: parentId, mine: true));
    }
    return o;
  }

  @override
  Future<void> deletePost(String postId) async => posts.removeWhere((p) => p.id == postId);
  @override
  Future<void> reportPost(String postId, String reason, String? note) async =>
      reports.add((postId, reason));

  final List<(String, String)> appeals = [];
  final List<(String, String)> noteReports = [];
  final List<(String, String)> edits = [];
  Failure? editFailure;

  @override
  Future<PostOutcome> editPost(String postId, String body) async {
    if (offline) throw const Failure(kind: FailureKind.offline, code: '');
    if (editFailure case final f?) throw f;
    edits.add((postId, body.trim()));
    final i = posts.indexWhere((p) => p.id == postId);
    if (i >= 0) {
      final p = posts[i];
      posts[i] = postOf(p.id, body.trim(), parent: p.parentId, mine: p.mine);
    }
    return const PostOutcome(status: 'published', crisis: false);
  }

  @override
  Future<void> appeal(String kind, String id, {String? note}) async => appeals.add((kind, id));
  @override
  Future<void> reportNote(String messageId, String reason, String? note) async =>
      noteReports.add((messageId, reason));

  final List<String> shared = [];
  PostOutcome shareOutcome = const PostOutcome(status: 'published', crisis: false);

  /// Thrown by [shareToSquare] while set: the share's network failing while
  /// the check-in itself saves (the vault is local-first).
  Failure? shareFailure;

  @override
  Future<List<CommunityPost>> searchRoom(String spaceId, String query) async =>
      query.trim().length < 2
      ? const []
      : posts.where((p) => p.body.toLowerCase().contains(query.trim().toLowerCase())).toList();

  @override
  Future<PostOutcome> shareToSquare(String note) async {
    if (offline) throw const Failure(kind: FailureKind.offline, code: '');
    if (shareFailure case final f?) throw f;
    shared.add(note.trim());
    return shareOutcome;
  }

  // ── notes, photos, library ─────────────────────────────────────────
  NotesInbox inbox = NotesInbox(
    incoming: const [],
    sent: const [],
    threads: const [],
    blocked: const [],
  );
  final List<NoteMessage> noteLog = [];
  final List<NoteMessage> earlierNoteLog = [];
  Future<NoteThreadView>? nextNoteThread;
  final List<String> noteBefores = [];
  bool noteHasMore = false;
  final List<String> requested = [];
  final List<String> uploads = [];
  final List<(String, bool)> responses = [];
  bool blocked = false;
  List<LibraryRead> reads = const [];

  @override
  Future<NotesInbox> notes() async => inbox;
  @override
  Future<NoteThreadView> noteThread(String threadId, {String? before}) async {
    noteBefores.add(before ?? '');
    final pending = nextNoteThread;
    if (pending != null) {
      nextNoteThread = null;
      return await pending;
    }
    return NoteThreadView(
      otherHandle: 'sam',
      blocked: blocked,
      messages: List.of(before == null ? noteLog : earlierNoteLog),
      hasMore: before == null && noteHasMore,
    );
  }

  @override
  Future<NoteRequestOutcome> requestNote(String postId, String body, {String? mediaPath}) async {
    if (offline) throw const Failure(kind: FailureKind.offline, code: '');
    if (me.tier != 'established') {
      throw const Failure(kind: FailureKind.rejected, code: 'tier_gate');
    }
    requested.add(body.trim());
    return const NoteRequestOutcome(status: 'pending', crisis: false);
  }

  @override
  Future<NoteRequestOutcome> requestNoteToHandle(
    String handle,
    String body, {
    String? mediaPath,
  }) async {
    if (offline) throw const Failure(kind: FailureKind.offline, code: '');
    if (me.tier != 'established') {
      throw const Failure(kind: FailureKind.rejected, code: 'tier_gate');
    }
    handleNoteRequests.add((handle, body.trim()));
    return const NoteRequestOutcome(status: 'pending', crisis: false);
  }

  @override
  Future<String?> respondNote(String requestId, bool accept) async {
    responses.add((requestId, accept));
    return accept ? 't1' : null;
  }

  @override
  Future<PostOutcome> sendNote(String threadId, String body, {String? mediaPath}) async {
    if (offline) throw const Failure(kind: FailureKind.offline, code: '');
    noteLog.add(
      NoteMessage(
        id: 'n${noteLog.length}',
        handleText: 'quiet river',
        body: body.trim(),
        status: 'published',
        mine: true,
        createdAt: '2026-11-10T09:00:00Z',
        mediaPath: mediaPath,
      ),
    );
    return const PostOutcome(status: 'published', crisis: false);
  }

  @override
  Future<void> blockInThread(String threadId) async => blocked = true;
  @override
  Future<void> unblock(String key) async => blocked = false;

  /// Reminders as the server keeps them, and the push addresses kept.
  ReminderPrefs reminders = const ReminderPrefs(
    checkin: false,
    habits: false,
    timeLocal: '19:30',
    days: 127,
  );
  final pushEndpoints = <String>[];
  final deviceTokens = <String, String>{};

  @override
  Future<ReminderPrefs> reminderPrefs() async {
    if (offline) throw const Failure(kind: FailureKind.offline, code: '');
    return reminders;
  }

  @override
  Future<void> saveReminderPrefs(ReminderPrefs prefs) async {
    if (offline) throw const Failure(kind: FailureKind.offline, code: '');
    reminders = prefs;
  }

  @override
  Future<void> savePushEndpoint(String endpoint, String p256dh, String auth) async {
    if (offline) throw const Failure(kind: FailureKind.offline, code: '');
    if (!pushEndpoints.contains(endpoint)) pushEndpoints.add(endpoint);
  }

  @override
  Future<void> dropPushEndpoint(String endpoint) async {
    if (offline) throw const Failure(kind: FailureKind.offline, code: '');
    pushEndpoints.remove(endpoint);
  }

  @override
  Future<void> saveDeviceToken(String platform, String token) async {
    if (offline) throw const Failure(kind: FailureKind.offline, code: '');
    deviceTokens[token] = platform;
  }

  @override
  Future<void> dropDeviceToken(String token) async {
    if (offline) throw const Failure(kind: FailureKind.offline, code: '');
    deviceTokens.remove(token);
  }

  @override
  Future<String> uploadPhoto(Uint8List bytes) async {
    final path = 'member/u1/p${uploads.length}.jpg';
    uploads.add(path);
    return path;
  }

  @override
  Future<String> photoUrl(String path) async => 'https://example.invalid/$path';
  @override
  Future<List<LibraryRead>> libraryReads(String lang) async =>
      // The server's French reads are the `-fr` rows: a shelf in French
      // holds them alone, and an English shelf holds none.
      reads.where((r) => (lang == 'fr') == r.slug.endsWith('-fr')).toList();

  List<KnowledgeTopic> knowledgeTopicItems = const [];

  /// Counted, held open, or failed for the once-per-screen fetch tests.
  int knowledgeTopicsCalls = 0;
  Completer<List<KnowledgeTopic>>? knowledgeTopicsHold;
  int knowledgeTopicsFailures = 0;
  @override
  Future<List<KnowledgeTopic>> knowledgeTopics() {
    knowledgeTopicsCalls++;
    if (knowledgeTopicsFailures > 0) {
      knowledgeTopicsFailures--;
      return Future.error(StateError('offline'));
    }
    final hold = knowledgeTopicsHold;
    return hold != null ? hold.future : Future.value(knowledgeTopicItems);
  }

  bool staff = false;
  ReviewDesk desk = const ReviewDesk(appraisals: [], topics: []);
  final List<(String, String, String, String?)> reviews = [];
  @override
  Future<bool> knowledgeStaff() async => staff;
  @override
  Future<ReviewDesk> knowledgeReview() async {
    if (!staff) throw const Failure(kind: FailureKind.rejected, code: 'not_staff');
    return desk;
  }

  @override
  Future<void> reviewKnowledgeItem(String kind, String key, String action, {String? note}) async =>
      reviews.add((kind, key, action, note));

  /// Live channels the screens opened, by `topic:id`; tests push events.
  final Map<String, StreamController<LiveEvent>> live = {};
  @override
  Stream<LiveEvent> liveWatch(String topic, {String? id}) {
    final c = live.putIfAbsent('$topic:${id ?? ''}', () => StreamController<LiveEvent>.broadcast());
    return c.stream;
  }

  // ── Mira's suggestions (ADR-0034): the queue is the shared stand-in;
  // what the tests seed is what the core would have found. Approving only
  // opens it, as the core does.

  final _agent = AgentStandIn(now: () => '2026-11-22T12:00:00Z')..chosen = true;

  String get agentLevel => _agent.level;
  set agentLevel(String value) => _agent.level = value;
  bool get agentChosen => _agent.chosen;
  set agentChosen(bool value) => _agent.chosen = value;
  bool get agentPaused => _agent.paused;
  set agentPaused(bool value) => _agent.paused = value;

  /// What the core would find: (action, kind, subject, args).
  final agentSeed = <(String, String, List<String>, List<String>)>[];

  Iterable<AgentCandidate> _found() sync* {
    for (final (i, (action, kind, subject, args)) in agentSeed.indexed) {
      yield AgentCandidate(
        id: 'p-${i + 1}',
        kind: kind,
        action: action,
        dedupe: 'seed-$i',
        subject: subject,
        args: args,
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
  @override
  Future<AgentProposal> agentApprove(String id) => _agent.approve(id, (_) async {});
  @override
  Future<AgentProposal> agentDecline(String id) => _agent.decline(id);
  @override
  Future<AgentProposal> agentUndo(String id) => _agent.undo(id);
}
