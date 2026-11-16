// Mira's conversation, as the app holds it: the newest thread's messages,
// the draft, and the reply streaming in. The server keeps the conversation,
// guards Mira's words and routes a crisis; the core sends one message at a
// time and takes the member's message back if the reply fails. This
// follows the web's MiraChat: Stop keeps reading on the server, so the
// reply is loaded again shortly after.

import 'dart:async';
import 'dart:typed_data';

import 'package:dutiva_bridge/dutiva_bridge.dart';
import 'package:dutiva_l10n/wellness.dart';
import 'package:flutter/widgets.dart';

import 'core_port.dart';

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
  MiraConversation(this._core, {required this.preview, this.addGuideLine});

  final CorePort _core;

  /// Adds a guide line Mira proposed (the vault's, so the guide shows it
  /// at once); the core's own call when not given.
  final Future<Object?> Function(String messageId, int index, String body)? addGuideLine;

  /// The preview vault never reaches a server, so Mira is not here.
  final bool preview;

  final draft = TextEditingController();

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

  /// The member's answers on Mira's replies, by message id.
  Map<String, String> feedback = const {};
  bool hasMore = false;
  bool loadingEarlier = false;
  MiraStatus status = MiraStatus.idle;

  /// What failed last, as the member reads it; cleared by the next try.
  Msg? error;

  /// The local crisis mark for the turn (ADR-0005): set before the
  /// network is asked, kept until the member dismisses the card. The
  /// server's own mark still wins online — this one never waits on it.
  CrisisSignal? crisis;

  /// A message kept on the device when its send never left: it stays in
  /// the thread, unsent, and goes with the next load that reaches the
  /// server — never the generic failure, on a crisis turn.
  String? unsentText;
  List<Uint8List> unsentPhotos = const [];
  String? unsentLang;

  // The turn in flight.
  String? pendingText;
  String streamed = '';
  List<String> busyTools = const [];
  bool slow = false;
  StreamSubscription<MiraEvent>? _turn;
  Timer? _slowTimer;
  Timer? _afterStop;

  /// Hears the next turns (the voice call); null when nobody does.
  MiraTurnListener? turnListener;

  /// Told of each new reply of hers once it is in the conversation (voice
  /// replies read it aloud).
  void Function(MiraMessage reply)? onReply;

  /// Asks the shell to show Mira (with [prefill] for a starting line).
  final openRequests = ValueNotifier<int>(0);

  @override
  void dispose() {
    unawaited(_turn?.cancel());
    _slowTimer?.cancel();
    _afterStop?.cancel();
    draft.dispose();
    openRequests.dispose();
    super.dispose();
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

  /// Loads the conversation's newest page.
  Future<void> load() async {
    if (preview || status == MiraStatus.sending) return;
    status = MiraStatus.loading;
    error = null;
    notifyListeners();
    try {
      final thread = threadId ?? await _core.miraThread();
      threadId = thread;
      final page = await _core.miraMessages(thread);
      messages = page.messages;
      hasMore = page.hasMore;
      await _loadFeedback();
    } on Failure catch (f) {
      error = miraFailure(f);
    } finally {
      status = MiraStatus.idle;
      notifyListeners();
    }
    // The network answered: words kept on the device go by themselves.
    final kept = unsentText;
    if (error == null && kept != null) unawaited(_resend(kept));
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

  /// The member's conversations, most recently active first.
  Future<List<MiraThreadSummary>> threads() => _core.miraThreads();

  /// Opens another conversation.
  Future<void> switchTo(String id) async {
    if (status == MiraStatus.sending || id == threadId) return;
    threadId = id;
    messages = const [];
    hasMore = false;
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

  /// Deletes a conversation; deleting the open one opens the newest.
  Future<void> deleteThread(String id) async {
    await _core.deleteMiraThread(id);
    if (id == threadId) {
      threadId = null;
      messages = const [];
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
      final page = await _core.miraMessages(thread, before: messages.first.createdAt);
      messages = [...page.messages, ...messages];
      hasMore = page.hasMore;
    } on Failure catch (f) {
      error = miraFailure(f);
    } finally {
      loadingEarlier = false;
      notifyListeners();
    }
  }

  bool get canSend =>
      !preview &&
      status == MiraStatus.idle &&
      (draft.text.trim().isNotEmpty || photos.isNotEmpty) &&
      threadId != null;

  /// The member lets the card go; the turn's words stay.
  void dismissCrisis() {
    crisis = null;
    notifyListeners();
  }

  /// Sends [text] again, through the same send — the crisis check runs
  /// again too, since the turn's words are the same words.
  Future<void> _resend(String text) async {
    if (status != MiraStatus.idle || threadId == null || draft.text.trim().isNotEmpty) return;
    unsentText = null;
    final kept = unsentPhotos;
    unsentPhotos = const [];
    final lang = unsentLang;
    unsentLang = null;
    draft.text = text;
    photos = kept;
    await send(lang ?? 'en');
  }

  /// Sends the draft. The member's words show at once; Mira's stream in.
  Future<void> send(String lang) async {
    final thread = threadId;
    final text = draft.text.trim();
    if (!canSend || thread == null) return;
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
    if (source == ThinkSource.crisis) crisis = signal;
    _afterStop?.cancel();
    final sending = photos;
    photos = const [];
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
    final done = Completer<void>();
    _turn =
        (sending.isEmpty
                ? _core.miraSend(thread, text, lang)
                : _core.miraSendWithPhotos(thread, text, lang, sending))
            .listen(
              (e) {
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
                turnListener?.event(e);
                notifyListeners();
              },
              onError: (Object e) {
                if (source == ThinkSource.crisis) {
                  // A crisis turn is never a failure: the message stays
                  // in the thread, unsent, with the line and the card,
                  // and goes when the network returns.
                  unsentText = text;
                  unsentPhotos = sending;
                  unsentLang = lang;
                } else {
                  // The core took the member's message back: it returns
                  // to the composer so nothing is lost.
                  draft.text = text;
                  photos = sending;
                  error = e is Failure ? miraFailure(e) : WellnessMira.error;
                }
                if (!done.isCompleted) done.complete();
              },
              onDone: () {
                if (!done.isCompleted) done.complete();
              },
              cancelOnError: true,
            );
    await done.future;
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
    await _turn?.cancel();
    await _finish();
    _afterStop = Timer(const Duration(seconds: 12), () => unawaited(load()));
  }

  Future<void> _finish() async {
    _turn = null;
    _slowTimer?.cancel();
    status = MiraStatus.idle;
    final failed = error != null;
    final page = threadId == null || failed ? null : await _tryPage(threadId!);
    if (page != null) {
      messages = page.messages;
      hasMore = page.hasMore;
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
      messages = page.messages;
      hasMore = page.hasMore;
    }
    notifyListeners();
  }
}

/// A failure as the web's drawer words it.
Msg miraFailure(Failure f) => switch ((f.kind, f.code)) {
  (FailureKind.rejected, 'rate_limited') => WellnessMira.errorRateLimited,
  (FailureKind.server, 'mira_not_configured') => WellnessMira.errorNotConfigured,
  _ => WellnessMira.error,
};
