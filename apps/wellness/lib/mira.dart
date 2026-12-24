// Mira's conversation, as the app holds it: the newest thread's messages,
// the draft, and the reply streaming in. The server keeps the conversation,
// guards Mira's words and routes a crisis; the core sends one message at a
// time and takes the member's message back if the reply fails. This
// follows the web's MiraChat: Stop keeps reading on the server, so the
// reply is loaded again shortly after.

import 'dart:async';
import 'dart:typed_data';

import 'package:dutiva_device_ai/dutiva_device_ai.dart' show DeviceAi, NoDeviceAi;
import 'package:dutiva_bridge/wellness.dart';
import 'package:dutiva_l10n/wellness.dart';
import 'package:flutter/widgets.dart';

import 'conversation_merge.dart';
import 'core_port.dart';
import 'mira_device.dart';

enum MiraStatus { idle, loading, sending }

/// Hears one turn as it streams: the voice call speaks her sentences as
/// they arrive.
class MiraTurnListener {
  const MiraTurnListener({required this.event, required this.done});
  final void Function(MiraEvent e) event;

  /// The turn is over: her reply came ([ok]) or did not.
  final void Function(bool ok) done;
}

class MiraConversation extends ChangeNotifier {
  MiraConversation(
    this._core, {
    required this.preview,
    this.addGuideLine,
    this.device = const NoDeviceAi(),
  }) {
    _watchDraft();
  }

  final CorePort _core;

  /// The model on this device (ADR-0018), when Mira thinks there.
  final DeviceAi device;

  /// Adds a guide line Mira proposed (the vault's, so the guide shows it
  /// at once); the core's own call when not given.
  final Future<Object?> Function(String messageId, int index, String body)? addGuideLine;

  /// The preview vault never reaches a server, so Mira is not here.
  final bool preview;

  final draft = TextEditingController();
  bool _sendableDraft = false;

  void _draftChanged() {
    final sendable = draft.text.trim().isNotEmpty;
    if (sendable == _sendableDraft) return;
    _sendableDraft = sendable;
    notifyListeners();
  }

  void _watchDraft() => draft.addListener(_draftChanged);

  /// Photos picked for the next message (at most three), as picked: the
  /// core re-encodes them when they go.
  List<Uint8List> photos = const [];

  /// Photos the turn in flight carries.
  int pendingPhotos = 0;

  void addPhoto(Uint8List bytes) {
    if (photos.length >= 3) return;
    photos = [...photos, bytes];
    notifyListeners();
  }

  void removePhoto(int i) {
    photos = [...photos]..removeAt(i);
    notifyListeners();
  }

  String? threadId;
  List<MiraMessage> messages = const [];

  /// Which mind answers (ADR-0012, ADR-0018): `dutiva` (the product's
  /// server), `device` (a model on this device: its turns are handed to
  /// it here) or `own` (the member's own model, through the core). The
  /// core keeps those conversations; the screen says so and leaves photos
  /// out.
  String brain = 'dutiva';

  /// The member's own model's name, while it answers.
  String? localModelName;

  /// A mind other than Dutiva's answers now: the talk is kept here.
  bool get local => brain != 'dutiva';

  /// Reads which mind answers (local: the vault, no network).
  Future<void> refreshBrain() async {
    if (preview) return;
    try {
      final now = await _core.assistantBrain();
      final name = now == 'own' ? (await _core.ownModel())?.model : null;
      if (now == brain && name == localModelName) return;
      brain = now;
      localModelName = name;
    } on Failure {
      // The vault answers this; if it can't, the cloud is the default.
      return;
    }
    notifyListeners();
  }

  /// After the member chose another mind: the conversations shown are
  /// that mind's (the cloud's threads, or the ones kept on the device),
  /// so the open thread is dropped and the newest loads again. Photos
  /// picked for the cloud go too: a model of the member's own reads none.
  Future<void> brainChanged() async {
    if (preview) return;
    if (status == MiraStatus.sending) await stop();
    threadId = null;
    messages = const [];
    hasMore = false;
    _historyComplete = false;
    feedback = const {};
    photos = const [];
    error = null;
    await refreshBrain();
    await load();
  }

  /// The member's answers on Mira's replies, by message id.
  Map<String, String> feedback = const {};

  /// A newest page is authoritative from its first row forward; rows older
  /// than that stay open rather than falling out of the fixed-size page.
  List<MiraMessage> _withEarlier(List<MiraMessage> latest) => mergeConversationLatest(
    current: messages,
    latest: latest,
    id: (m) => m.id,
    createdAt: (m) => m.createdAt,
  );

  void _showNewestPage(MiraPage page) {
    final visible = <String>{for (final m in messages) m.id};
    final continuous = messages.isEmpty || page.messages.any((m) => visible.contains(m.id));
    messages = _withEarlier(page.messages);
    // Without one shared row, rows between the open history and this page
    // may never have been seen; backward paging must stay available.
    if (!continuous) _historyComplete = false;
    if (!page.hasMore) _historyComplete = true;
    hasMore = !_historyComplete && page.hasMore;
  }

  bool hasMore = false;

  /// Once backward paging reaches the oldest row, newer refreshes cannot
  /// reopen history: conversation rows only grow at the newest end.
  bool _historyComplete = false;
  bool loadingEarlier = false;
  MiraStatus status = MiraStatus.idle;

  /// What failed last, as the member reads it; cleared by the next try.
  Msg? error;

  /// The local crisis mark for the turn (ADR-0005): set before the
  /// network is asked, kept until the member dismisses the card. The
  /// server's own mark still wins online — this one never waits on it.
  CrisisSignal? crisis;

  /// A crisis turn the vault holds unsent (ADR-0005, decision 3): the
  /// render copy of the core's `mira_unsent` — words, photos, flags and
  /// age all come from the encrypted store, so a restart loses none of
  /// it. It goes when the network returns; past the core's age limit
  /// (`stale`) it waits for the member's "Send now" or "Remove".
  MiraUnsent? unsent;

  /// The held turn whose card the member set aside (by `heldAt`): a
  /// re-read of the same hold doesn't bring it back; a restart or a new
  /// hold does.
  String? _dismissedHeld;

  /// A retry is already running: the several triggers share it.
  bool _retrying = false;

  /// The backoff while her screen is open.
  Timer? _unsentTimer;
  Duration _unsentWait = const Duration(seconds: 30);
  bool _watching = false;

  // The turn in flight.
  String? pendingText;
  String streamed = '';
  List<String> busyTools = const [];
  bool slow = false;
  StreamSubscription<MiraEvent>? _turn;

  /// Completes when the turn in flight ends — its stream's end, or the
  /// member's Stop (a cancelled stream never says it is done).
  Completer<void>? _turnDone;

  /// A send is under way, from its first line: a second tap during the
  /// crisis hold's vault write doesn't send the words twice.
  bool _sending = false;

  /// Each load's number: a load that answers after a newer one began (the
  /// member switched threads meanwhile) is dropped.
  int _loadGen = 0;
  Timer? _slowTimer;
  Timer? _afterStop;

  /// Hears the next turns (the voice call); null when nobody does.
  MiraTurnListener? turnListener;

  /// Told of each new reply of hers once it is in the conversation (voice
  /// replies read it aloud).
  void Function(MiraMessage reply)? onReply;

  /// Asks the shell to show Mira (with [prefill] for a starting line).
  final openRequests = ValueNotifier<int>(0);

  /// A voice call asked for from Talk's row (S4): her screen starts it
  /// once she can take one — a thread loaded, her voice known — and
  /// consumes it there. Asking again while one runs waits: ending a call
  /// clears it, so a call never restarts itself.
  bool callRequested = false;

  @override
  void dispose() {
    unawaited(_turn?.cancel());
    _slowTimer?.cancel();
    _afterStop?.cancel();
    _unsentTimer?.cancel();
    draft.dispose();
    openRequests.dispose();
    super.dispose();
  }

  /// Opens Mira and asks for a voice call once she can take one. The
  /// request never sends anything by itself. Notifying here matters on
  /// a wide window, where her screen is already open beside the inbox:
  /// without it nothing rebuilds her to notice the ask.
  void requestCall() {
    callRequested = true;
    open();
    notifyListeners();
  }

  /// Opens Mira with [seed] in the composer: it replaces an empty draft or
  /// one that is the same seed, and is added after anything else (the
  /// web's openMira). It never sends.
  void open([String? seed]) {
    if (seed != null) {
      final now = draft.text;
      draft.text = now.trim().isEmpty || now == seed ? seed : '${now.trimRight()} $seed';
      draft.selection = TextSelection.collapsed(offset: draft.text.length);
    }
    openRequests.value++;
  }

  /// Loads the conversation's newest page. `retry: false` is the held
  /// turn's own call ([retryUnsent]), which goes on by itself after.
  Future<void> load({bool retry = true}) async {
    if (preview || status == MiraStatus.sending) return;
    final gen = ++_loadGen;
    status = MiraStatus.loading;
    error = null;
    // Local before any network call: a held crisis turn's words and card
    // come back offline, so a restart loses neither.
    await refreshUnsent();
    await refreshBrain();
    notifyListeners();
    try {
      // The core's `miraThread` names the thread and moves a turn held
      // before any thread existed onto it — asked whenever one waits,
      // even with a thread already open.
      final orphan = threadId != null && await _heldWithoutThread();
      final thread = threadId == null || orphan ? await _core.miraThread() : threadId!;
      if (gen != _loadGen) return;
      threadId ??= thread;
      final page = await _core.miraMessages(thread);
      if (gen != _loadGen || threadId != thread) return;
      _showNewestPage(page);
      // The conversation shows now; the thumbs follow when they come.
      status = MiraStatus.idle;
      notifyListeners();
      unawaited(
        _loadFeedback().then((_) {
          if (gen == _loadGen) notifyListeners();
        }),
      );
    } on Failure catch (f) {
      if (gen == _loadGen) error = miraFailure(f);
    } finally {
      // A newer load owns the status now.
      if (gen == _loadGen && status == MiraStatus.loading) {
        status = MiraStatus.idle;
        notifyListeners();
      }
    }
    if (gen != _loadGen) return;
    // The network answered: words kept on the device go by themselves.
    if (error == null && retry) unawaited(retryUnsent());
  }

  /// The core's key for a turn held before any thread could be had
  /// (`UNSENT_NO_THREAD`): Mira opened offline.
  static const noThread = '';

  Future<bool> _heldWithoutThread() async {
    try {
      return await _core.miraUnsent(threadId: noThread) != null;
    } on Failure {
      return false;
    }
  }

  /// Refreshes the render copy of the vault's held crisis turn — local
  /// only, so the bubble and the card are back before any network call.
  Future<void> refreshUnsent() async {
    if (preview) return;
    try {
      final held = await _core.miraUnsent(threadId: threadId);
      if (held == null) {
        unsent = null;
        _dismissedHeld = null;
      } else {
        // A turn held before any thread existed names none to open.
        if (held.threadId != noThread) threadId ??= held.threadId;
        unsent = held;
        // The card comes back with the words — once, unless the member
        // set it aside for this same hold.
        if (held.heldAt != _dismissedHeld) {
          crisis ??= CrisisSignal(selfHarm: held.selfHarm, others: held.others);
        }
        _armUnsentTimer();
      }
    } on Failure {
      unsent = null;
    }
    notifyListeners();
  }

  Future<void> _loadFeedback() async {
    final ids = [
      for (final m in messages)
        if (m.role != 'member') m.id,
    ];
    try {
      final got = await _core.miraFeedbackFor(ids);
      feedback = {for (final f in got) f.messageId: f.signal};
    } on Object {
      // The thumbs start blank; the next load tries again.
    }
  }

  /// The catalogue's titles by kind and slug: what a suggestion card
  /// names (never the bare slug). Asked once, when a card first needs it.
  Map<String, (String, String)>? _titles;
  bool _titlesAsked = false;

  /// The title of the exercise or path [p] suggests, in the member's
  /// language; null until the catalogue has answered (listeners hear it).
  String? proposalTitle(MiraProposal p, {required bool fr}) {
    final slug = p.kind == 'exercise' ? p.exerciseSlug : p.pathSlug;
    if (slug == null) return null;
    if (_titles == null && !_titlesAsked) unawaited(_loadTitles());
    final t = _titles?['${p.kind}:$slug'];
    return t == null ? null : (fr ? t.$2 : t.$1);
  }

  Future<void> _loadTitles() async {
    _titlesAsked = true;
    try {
      final out = <String, (String, String)>{};
      for (final e in await _core.exercises()) {
        out['exercise:${e.slug}'] = (e.titleEn, e.titleFr);
      }
      for (final g in (await _core.paths()).paths) {
        out['path:${g.slug}'] = (g.titleEn, g.titleFr);
      }
      _titles = out;
      notifyListeners();
    } on Failure {
      _titlesAsked = false; // asked again by the next card that needs it
    }
  }

  /// The member's conversations, most recently active first.
  Future<List<MiraThreadSummary>> threads() async {
    final list = await _core.miraThreads();
    threadList = list;
    return list;
  }

  /// The member's conversations as last read: the list opens with these at
  /// once and refreshes underneath.
  List<MiraThreadSummary>? threadList;

  /// Readies Mira before she is opened (the app has settled): her newest
  /// conversation and the list, so opening her never waits on the network.
  /// Quiet: a failure here is the next open's to show.
  Future<void> prefetch() async {
    if (preview) return;
    if (threadId == null && status == MiraStatus.idle) await load();
    try {
      await threads();
    } on Object {
      // The list is asked again when it opens.
    }
  }

  /// Opens another conversation.
  Future<void> switchTo(String id) async {
    if (status == MiraStatus.sending || id == threadId) return;
    threadId = id;
    messages = const [];
    hasMore = false;
    _historyComplete = false;
    feedback = const {};
    await load();
  }

  /// Starts a new conversation (the old ones stay).
  Future<void> newThread() async {
    if (preview || status == MiraStatus.sending) return;
    try {
      await switchTo(await _core.miraNewThread());
    } on Failure catch (f) {
      error = miraFailure(f);
      notifyListeners();
    }
  }

  /// Deletes a conversation; deleting the open one opens the newest. A
  /// hold on it goes too — the member removed the thread.
  Future<void> deleteThread(String id) async {
    // Not under a reply in flight: Stop first, then delete.
    if (status == MiraStatus.sending) await stop();
    await _core.deleteMiraThread(id);
    unawaited(_core.miraClearUnsent(id));
    if (id == threadId) {
      threadId = null;
      messages = const [];
      unsent = null;
      await load();
    }
  }

  /// The member's newest message, the one they can take back.
  MiraMessage? get lastMine => messages.where((m) => m.role == 'member').lastOrNull;

  /// Takes back the member's message and what followed, and puts its words
  /// in the composer to change and send again.
  Future<void> takeBack(MiraMessage m) async {
    final thread = threadId;
    if (thread == null || status != MiraStatus.idle) return;
    try {
      final words = await _core.miraTakeBack(thread, m.id);
      draft.text = words;
      draft.selection = TextSelection.collapsed(offset: words.length);
      await load();
    } on Failure catch (f) {
      error = miraFailure(f);
      notifyListeners();
    }
  }

  /// Gives a conversation the member's own title (empty resets it).
  Future<void> renameThread(String id, String title) => _core.renameMiraThread(id, title);

  /// Says whether one of her replies helped.
  Future<void> rate(MiraMessage m, String signal) async {
    final before = feedback;
    feedback = {...feedback, m.id: signal};
    notifyListeners();
    try {
      await _core.miraFeedback(m.id, signal);
    } on Failure {
      feedback = before;
      notifyListeners();
    }
  }

  Future<void> loadEarlier() async {
    final thread = threadId;
    if (thread == null || !hasMore || loadingEarlier || messages.isEmpty) return;
    loadingEarlier = true;
    notifyListeners();
    try {
      final first = messages.first;
      final page = await _core.miraMessages(thread, before: '${first.createdAt}|${first.id}');
      if (threadId != thread) return;
      final seen = <String>{for (final m in messages) m.id};
      final fresh = <MiraMessage>[];
      for (final m in page.messages) {
        if (seen.add(m.id)) fresh.add(m);
      }
      messages = [...fresh, ...messages];
      if (!page.hasMore || page.messages.isEmpty) _historyComplete = true;
      hasMore = !_historyComplete && page.hasMore;
    } on Failure catch (f) {
      error = miraFailure(f);
    } finally {
      loadingEarlier = false;
      notifyListeners();
    }
  }

  /// Whether a turn could go now, words aside (the voice call's check).
  bool get canSendNow => !preview && !_sending && status == MiraStatus.idle;

  bool get canSend =>
      !preview &&
      !_sending &&
      status == MiraStatus.idle &&
      (draft.text.trim().isNotEmpty || photos.isNotEmpty);

  /// The member lets the card go; the turn's words stay.
  void dismissCrisis() {
    crisis = null;
    _dismissedHeld = unsent?.heldAt;
    notifyListeners();
  }

  /// Sends the held turn again — the core's retry (ADR-0005, decision
  /// 3): it reads the thread's newest page first, so a send whose
  /// response was lost clears the hold instead of going twice, and it
  /// clears the hold once the turn lands. `force` is the member's "Send
  /// now" on a stale hold — the only way one goes.
  Future<void> retryUnsent({bool force = false}) async {
    if (preview || _retrying || status != MiraStatus.idle) return;
    final held = await _core.miraUnsent(threadId: threadId);
    if (held == null) {
      if (unsent != null) {
        unsent = null;
        _dismissedHeld = null;
        notifyListeners();
      }
      return;
    }
    unsent = held;
    if (held.stale && !force) {
      notifyListeners();
      return;
    }
    if (held.threadId == noThread) {
      // Held before any thread existed: the load asks the core for one,
      // which moves the hold onto it — then the retry goes on there.
      notifyListeners();
      await load(retry: false);
      if (threadId == null || error != null) return;
      return retryUnsent(force: force);
    }
    threadId ??= held.threadId;
    // The crisis check runs again on the resend, as a fresh send's does;
    // the hold's stored flags keep it a crisis either way.
    final again = _core.crisisSignal(held.text);
    crisis = CrisisSignal(
      selfHarm: held.selfHarm || again.selfHarm,
      others: held.others || again.others,
    );
    _retrying = true;
    _afterStop?.cancel();
    pendingText = held.text;
    pendingPhotos = held.photos.length;
    streamed = '';
    busyTools = const [];
    slow = false;
    error = null;
    status = MiraStatus.sending;
    notifyListeners();
    _slowTimer = Timer(const Duration(seconds: 45), () {
      slow = true;
      notifyListeners();
    });
    final done = _turnDone = Completer<void>();
    _turn = _core
        .miraRetryUnsent(held.threadId, force: force)
        .listen(
          (e) => _onTurnEvent(e, call: false),
          // A held crisis turn is never the generic failure: the hold
          // stays, the bubble keeps the words.
          onError: (_) {
            if (!done.isCompleted) done.complete();
          },
          onDone: () {
            if (!done.isCompleted) done.complete();
          },
          cancelOnError: true,
        );
    await done.future;
    _retrying = false;
    // Sent, deduplicated or still held: the vault's copy is the truth.
    await refreshUnsent();
    await _finish();
  }

  /// The member's "Send now" on a stale hold: it goes despite the age.
  Future<void> sendNow() => retryUnsent(force: true);

  /// The member's "Remove": the vault forgets the held turn. The route
  /// line and the card stay.
  Future<void> removeUnsent() async {
    final held = unsent;
    if (held == null) return;
    try {
      await _core.miraClearUnsent(held.threadId);
    } on Failure {
      return;
    }
    if (unsent?.heldAt == held.heldAt) {
      unsent = null;
      _dismissedHeld = null;
      notifyListeners();
    }
  }

  /// Her screen is open: a held turn retries on a backoff — half a
  /// minute, doubling to five minutes — until it goes or waits on the
  /// member (a stale hold stops it).
  void watchUnsent() {
    _watching = true;
    _unsentWait = const Duration(seconds: 30);
    _armUnsentTimer();
  }

  /// The screen is gone: the backoff rests until it opens again.
  void unwatchUnsent() {
    _watching = false;
    _unsentTimer?.cancel();
    _unsentTimer = null;
  }

  void _armUnsentTimer() {
    if (!_watching || _unsentTimer != null || _retrying) return;
    final held = unsent;
    if (held == null || held.stale) return;
    _unsentTimer = Timer(_unsentWait, () {
      _unsentTimer = null;
      _unsentWait = _unsentWait * 2 > const Duration(minutes: 5)
          ? const Duration(minutes: 5)
          : _unsentWait * 2;
      unawaited(retryUnsent().whenComplete(_armUnsentTimer));
    });
  }

  /// [call]: the event belongs to a turn the voice call sent (a held
  /// turn's retry is not one, and isn't read out as the call's reply).
  void _onTurnEvent(MiraEvent e, {bool call = true}) {
    // The server's crisis lane marked this a safety reply: the card shows
    // even where the device's own rule missed the words.
    if (e.safety && crisis == null) crisis = const CrisisSignal(selfHarm: true, others: false);
    switch (e.kind) {
      case MiraEventKind.delta:
        streamed += e.text;
      case MiraEventKind.restart:
        streamed = '';
      case MiraEventKind.replace:
        streamed = e.text;
      case MiraEventKind.busy:
        busyTools = e.tools;
      case MiraEventKind.member || MiraEventKind.done:
        break;
    }
    if (call) turnListener?.event(e);
    notifyListeners();
  }

  /// Sends the draft. The member's words show at once; Mira's stream in.
  Future<void> send(String lang) async {
    if (!canSend) return;
    _sending = true;
    notifyListeners();
    try {
      await _send(lang);
    } finally {
      _sending = false;
      notifyListeners();
    }
  }

  Future<void> _send(String lang) async {
    final thread = threadId;
    final text = draft.text.trim();
    // Safety never waits on the network (ADR-0005, decision 3): the
    // core's rule on the words — or on the thread's last messages, whose
    // merged flags give the card its variant — marks the turn before
    // the send is asked. `thinkSource` is the seam a device model
    // enters through later: a crisis turn is never its.
    var signal = _core.crisisSignal(text);
    if (!(signal.selfHarm || signal.others)) {
      var selfHarm = false, others = false;
      final recent = [for (final m in messages) m.content];
      for (final t in recent.reversed.take(_core.crisisWindow())) {
        final s = _core.crisisSignal(t);
        selfHarm = selfHarm || s.selfHarm;
        others = others || s.others;
      }
      signal = CrisisSignal(selfHarm: selfHarm, others: others);
    }
    final source = _core.thinkSource(signal: signal, deviceOk: false, online: true);
    _afterStop?.cancel();
    final sending = photos;
    photos = const [];
    if (thread == null) {
      // Mira opened with no network, so no thread exists yet.
      if (source == ThinkSource.crisis) {
        // The card never waits on the network: the route line and the
        // card show now, the words hold in the vault under no thread,
        // and the core moves them onto the thread the network names.
        crisis = signal;
        try {
          await _core.miraHoldUnsent(
            threadId: noThread,
            message: text,
            lang: lang,
            photos: sending,
            signal: signal,
          );
          draft.clear();
        } on Failure {
          // The words stay in the composer: nothing is lost.
          photos = sending;
        }
        await refreshUnsent();
        notifyListeners();
        unawaited(load());
        return;
      }
      // An ordinary turn keeps its words and asks for the thread again;
      // with one, it goes as any send does.
      photos = sending;
      await load();
      if (threadId != null && error == null) return _send(lang);
      return;
    }
    if (source == ThinkSource.crisis) {
      crisis = signal;
      // Held before the send is tried (ADR-0005, decision 3): the words
      // survive a restart — even one mid-send, where the retry's
      // newest-page check keeps a landed turn from going twice. A hold
      // that fails to write never holds the send up.
      try {
        await _core.miraHoldUnsent(
          threadId: thread,
          message: text,
          lang: lang,
          photos: sending,
          signal: signal,
        );
      } on Failure {
        // The send still goes; the vault write failing is the rarer loss.
      }
    }
    pendingPhotos = sending.length;
    pendingText = text;
    streamed = '';
    busyTools = const [];
    slow = false;
    error = null;
    status = MiraStatus.sending;
    draft.clear();
    notifyListeners();
    _slowTimer = Timer(const Duration(seconds: 45), () {
      slow = true;
      notifyListeners();
    });
    final done = _turnDone = Completer<void>();
    var failed = false;
    var landed = false;
    var replied = false;
    void fail(Object e) {
      failed = true;
      if (source == ThinkSource.crisis) {
        // A crisis turn is never a failure: the message stays
        // in the thread, unsent, with the line and the card,
        // and goes when the network returns.
        unawaited(refreshUnsent());
      } else {
        // The core took the member's message back: it returns
        // to the composer so nothing is lost.
        // Anything typed since stays, after the returned words.
        final since = draft.text.trim();
        draft.text = since.isEmpty ? text : '$text\n$since';
        photos = [...sending, ...photos];
        error = e is Failure ? miraFailure(e) : WellnessMira.error;
      }
    }

    _turn =
        (sending.isEmpty
                ? (brain == 'device'
                      ? deviceMiraSend(_core, device, thread, text, lang)
                      : _core.miraSend(thread, text, lang))
                : _core.miraSendWithPhotos(thread, text, lang, sending))
            .listen(
              (e) {
                // The member's words reached the server: the hold has
                // served its purpose whatever happens to the reply now.
                if (e.kind == MiraEventKind.member) landed = true;
                if (e.kind == MiraEventKind.done) replied = true;
                _onTurnEvent(e);
              },
              onError: (Object e) {
                fail(e);
                if (!done.isCompleted) done.complete();
              },
              onDone: () {
                // A reply always ends with `done`. A turn that ends
                // without one failed, even when its error never arrived
                // (in the browser a stream's error can end it quietly):
                // the core took the message back, so the words return
                // here rather than vanish (2026-11-20). A stop cancels
                // the stream and never comes through here.
                if (!replied && !failed) fail(WellnessMira.error);
                if (!done.isCompleted) done.complete();
              },
              cancelOnError: true,
            );
    await done.future;
    if (source == ThinkSource.crisis) {
      if (!failed && landed) {
        // On the server: the vault's hold clears.
        unawaited(_core.miraClearUnsent(thread).then((_) => refreshUnsent()));
      } else if (!failed) {
        // Stopped before the words were stored: the hold stands. (A
        // failed turn already refreshed it — the core took the stored
        // copy back, so the device still holds the only one.)
        unawaited(refreshUnsent());
      }
    }
    turnListener?.done(error == null);
    final before = messages.lastOrNull?.id;
    await _finish();
    final reply = messages.lastOrNull;
    if (reply != null && reply.role != 'member' && reply.id != before) onReply?.call(reply);
  }

  /// Stops reading Mira's reply. The server keeps going and saves it, so
  /// the conversation loads again now and once more shortly after.
  Future<void> stop() async {
    if (status != MiraStatus.sending) return;
    // Not awaited: a stream's cancel can wait for the call it is inside
    // of (her reply still on its way), and Stop is now.
    unawaited(_turn?.cancel());
    // A cancelled stream never calls its onDone: the send or retry
    // waiting on it is told here, and finishes the turn itself (a retry
    // left waiting would block every later one).
    final done = _turnDone;
    if (done != null && !done.isCompleted) {
      done.complete();
      // Idle now, not once the waiting turn has tidied up: a delete or a
      // load right after Stop isn't refused as mid-reply.
      _slowTimer?.cancel();
      status = MiraStatus.idle;
      notifyListeners();
    } else {
      await _finish();
    }
    _afterStop = Timer(const Duration(seconds: 12), () => unawaited(load()));
  }

  Future<void> _finish() async {
    _turn = null;
    _turnDone = null;
    _slowTimer?.cancel();
    status = MiraStatus.idle;
    final failed = error != null;
    final thread = threadId;
    final page = thread == null || failed ? null : await _tryPage(thread);
    // The member opened another thread meanwhile: this page isn't its.
    if (page != null && threadId == thread) {
      _showNewestPage(page);
    }
    pendingText = null;
    streamed = '';
    busyTools = const [];
    slow = false;
    notifyListeners();
  }

  Future<MiraPage?> _tryPage(String thread) async {
    try {
      return await _core.miraMessages(thread);
    } on Failure {
      return null;
    }
  }

  /// Keeps a memory Mira proposed (on this device only, or with Mira).
  Future<void> keep(MiraMessage m, MiraProposal p, {required bool deviceOnly}) =>
      _answer(() => _core.keepMiraProposal(m.id, p.index, deviceOnly: deviceOnly));

  /// Starts an exercise Mira suggested; the run and the exercise.
  Future<ExerciseRun?> keepExercise(MiraMessage m, MiraProposal p) async {
    ExerciseRun? run;
    await _answer(() async => run = await _core.keepMiraExercise(m.id, p.index));
    return run;
  }

  /// Starts a path Mira suggested.
  Future<void> keepPath(MiraMessage m, MiraProposal p) =>
      _answer(() => _core.keepMiraPath(m.id, p.index));

  /// Adds a line Mira proposed to the guide, in the member's final words.
  Future<void> keepGuideLine(MiraMessage m, MiraProposal p, String body) =>
      _answer(() => (addGuideLine ?? _core.keepMiraGuideLine)(m.id, p.index, body));

  Future<void> decline(MiraMessage m, MiraProposal p) =>
      _answer(() => _core.declineMiraProposal(m.id, p.index));

  Future<void> _answer(Future<Object?> Function() call) async {
    try {
      await call();
    } on Failure catch (f) {
      error = miraFailure(f);
    }
    final thread = threadId;
    final page = thread == null ? null : await _tryPage(thread);
    if (page != null) {
      _showNewestPage(page);
    }
    notifyListeners();
  }
}

/// Shortens the member's own words to a quote for a Mira seed: the
/// first line, capped at a word, so the composer holds a quote, not the
/// whole page. The seed never sends by itself; the member reads it and
/// chooses. Capped well under the vault's 4000-character hold limit, so
/// a long note still quotes cleanly.
String seedQuote(String words, [int max = 140]) {
  final first = words
      .split('\n')
      .map((l) => l.trim())
      .firstWhere((l) => l.isNotEmpty, orElse: () => '');
  if (first.length <= max) return first;
  final cut = first.substring(0, max).replaceFirst(RegExp(r'\s+\S*$'), '').trimRight();
  return '${cut.isEmpty ? first.substring(0, max).trimRight() : cut}…';
}

/// A record item's own words for a Mira seed: its title, with its note
/// when it has one — quoted, never paraphrased.
String recordSeedQuote(RecordItem item) {
  final note = item.note?.trim();
  return seedQuote(note == null || note.isEmpty ? item.title : '${item.title} — $note');
}

/// A failure as the web's drawer words it.
Msg miraFailure(Failure f) => switch ((f.kind, f.code)) {
  (FailureKind.rejected, 'rate_limited') => WellnessMira.errorRateLimited,
  (FailureKind.server, 'mira_not_configured') => WellnessMira.errorNotConfigured,
  // The member's own model (ADR-0012).
  (FailureKind.rejected, 'own_model_unreachable') => WellnessMind.errUnreachable,
  (FailureKind.rejected, 'own_model_missing') => WellnessMind.errModelMissing,
  (FailureKind.rejected, 'device_unavailable' || 'device_brain') => WellnessThinks.errDevice,
  (FailureKind.rejected, 'local_no_photos') => WellnessMind.errNoPhotos,
  (FailureKind.rejected, 'needs_key') => WellnessThinks.errNeedsKey,
  (FailureKind.rejected, 'no_own_model') => WellnessMind.errModelMissing,
  _ => WellnessMira.error,
};
