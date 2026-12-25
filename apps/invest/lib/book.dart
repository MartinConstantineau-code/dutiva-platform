// The app's view of the book: one ChangeNotifier over the core. Screens
// read from it and call its methods; it never computes a balance itself.

import 'dart:async';

import 'package:dutiva_assistant/dutiva_assistant.dart' show AssistantHost;
import 'package:dutiva_bridge/invest.dart';
import 'package:dutiva_device_ai/dutiva_device_ai.dart';
import 'package:flutter/foundation.dart';

import 'core_port.dart';

class Book extends ChangeNotifier implements AssistantHost {
  Book(
    this._core, {
    this.preview = false,
    DateTime Function()? clock,
    this.deviceAi = const NoDeviceAi(),
  }) : _clock = clock ?? DateTime.now;

  /// The model on this device (ADR-0018): the platform's own first, then
  /// Gemma once downloaded.
  final DeviceAi deviceAi;

  final CorePort _core;
  final DateTime Function() _clock;

  /// The core's preview book: sample accounts, no sign-in, never syncs.
  final bool preview;

  String? email;
  List<Account> accounts = const [];

  /// Cash per currency across accounts, from the core (exact decimals).
  List<CashTotal> totals = const [];
  String? lastSyncAt;
  bool syncing = false;

  /// The last sync's failure, shown as a banner until the next success.
  Failure? syncFailure;

  /// Member-owned row writes the server definitively refused.
  List<RejectedRowWrite> rejectedRowWrites = const [];

  /// Bumped whenever ledger rows may have changed, so open lists reload.
  int revision = 0;

  /// Every live memory, newest first, drafts included (from the core).
  List<Memory> memories = const [];
  List<Memory> _due = const [];

  /// Tally's proposals waiting for the holder's OK.
  List<Memory> get memoryDrafts => memories.where((m) => !m.confirmed).toList();

  /// Confirmed memories whose review date has passed: "still true?".
  List<Memory> get memoriesDue => _due;

  /// Confirmed memories not waiting for review.
  List<Memory> get memoriesKept {
    final due = {for (final m in _due) m.id};
    return memories.where((m) => m.confirmed && !due.contains(m.id)).toList();
  }

  bool get signedIn => preview || email != null;

  /// How much Tally may do (ADR-0034), and what it prepared.
  @override
  AgentSettings? agent;
  @override
  List<AgentProposal> proposals = const [];

  /// Today as the steadying rules see it (ADR-0013), from the core.
  Steady? steady;

  /// The book marked at the last prices the device read (the core's).
  Portfolio? portfolio;

  /// The server-computed calls and their track record (the core's copy;
  /// empty for the external tier).
  InvestCalls? calls;

  /// The last 30 daily values (Today) and the last 400 (Portfolio).
  ValueTrend? trend;
  ValueTrend? longTrend;

  Checkups? _checkupsEn;
  Checkups? _checkupsFr;

  /// Check-ups, goals, topics, alerts and rules, in the holder's language
  /// (the core's copy of the server's rows, scheduled as of now).
  Checkups? checkupsIn({required bool french}) => french ? _checkupsFr : _checkupsEn;

  /// Every trade from draft to done, the watchlist, recurring
  /// contributions and kept "what ifs" (the core's copy, as of now).
  Trades? trades;

  /// The Charter as the server reads it, the decision log, drop mode.
  Charter? charter;

  /// Headlines for Today, as the core shapes them (hidden on a hard day).
  News? headlines;

  /// The Charter being written: its body, what is left, the figures
  /// under each article (the core's). None when there is no draft.
  CharterDraft? draft;

  /// The draft's last send failed; its edits wait on the device.
  Failure? draftSaveFailure;

  /// The server says a drop line was crossed: Today opens plan-first.
  bool get dropMode => charter?.state == 'stress';

  Tally? _tallyEn;
  Tally? _tallyFr;

  /// Tally's conversations and the review inbox, in the holder's
  /// language (the core's copy).
  Tally? tallyIn({required bool french}) => french ? _tallyFr : _tallyEn;

  /// Proposals waiting in the review inbox.
  int get inboxWaiting => _tallyEn?.suggestions.length ?? 0;

  /// Drafts waiting for the holder's OK.
  int get tradesWaiting => trades?.waiting.length ?? 0;

  List<OvernightItem> _overnightEn = const [];
  List<OvernightItem> _overnightFr = const [];

  /// What changed overnight, in the holder's language.
  List<OvernightItem> overnightIn({required bool french}) => french ? _overnightFr : _overnightEn;

  /// The holder's own calendar day, as the device reads it.
  String get today {
    final d = _clock();
    String two(int n) => n.toString().padLeft(2, '0');
    return '${d.year}-${two(d.month)}-${two(d.day)}';
  }

  /// The core says to show states instead of amounts today.
  bool get amountsHidden => steady?.amountsHidden ?? false;

  /// Memories and Tally's drafts waiting for the holder.
  int get waiting => memoryDrafts.length + memoriesDue.length;

  int get pendingCount => accounts.fold(0, (n, a) => n + a.pendingCount);

  Future<void> load() async {
    email = await _core.signedInEmail();
    await _reload();
    if (signedIn) unawaited(sync());
  }

  /// Emails a sign-in link (the core asks for it to land on the web app).
  Future<void> requestLink(String email) => _core.requestCode(email);

  /// Signs in with the emailed code instead of the link — the code cannot
  /// be burnt by an email app's prefetch, which a single-use link can.
  Future<void> signInWithCode(String email, String code) async {
    await _core.verifyCode(email, code);
    this.email = await _core.signedInEmail();
    await _reload();
    await sync();
  }

  /// Whether Dutiva's cloud AI answers on this build at all.
  Future<bool> cloudAiOn() => _core.cloudAiOn();

  /// Why the emailed link this build opened with did not sign in (used,
  /// expired, refused), shown once on the sign-in screen.
  Failure? linkFailure;

  /// Bumped each time an emailed link was refused, so a sign-in screen
  /// already showing reads [linkFailure] again.
  int linkRefusals = 0;

  /// Signs in from the emailed link: the web build opens carrying its
  /// session in the address, a device build is opened by the link, and
  /// either hands the whole address here.
  Future<void> acceptLink(String url) async {
    await _core.acceptLink(url);
    email = await _core.signedInEmail();
    await _reload();
    await sync();
  }

  /// [acceptLink] for a link that may arrive at any time: a refusal (used,
  /// expired, not a link) is kept in [linkFailure] for the sign-in screen.
  Future<void> acceptIncomingLink(String url) async {
    try {
      await acceptLink(url);
    } on Failure catch (f) {
      linkFailure = f;
      linkRefusals++;
      notifyListeners();
    }
  }

  Future<void> signOut() async {
    await _core.signOut();
    email = null;
    syncFailure = null;
    await _reload();
  }

  Future<List<Entry>> entries(String accountId) => _core.entries(accountId);

  /// Records on the device (instant, works offline), then tries to sync.
  Future<void> record(String accountId, CashMove kind, String amount, String? note) async {
    await _core.recordCash(accountId, kind, amount, note);
    await _reload();
    unawaited(sync());
  }

  /// Takes back an entry that has not left the device. Throws a [Failure]
  /// (`alreadySent`) if a sync got to it first.
  Future<void> cancel(String opId) async {
    try {
      await _core.cancelPending(opId);
    } finally {
      await _reload();
    }
  }

  Future<void> dismiss(String opId) async {
    await _core.dismissRejected(opId);
    await _reload();
  }

  /// Clears one refused row write after the holder has seen why.
  Future<void> dismissRowWrite(PlatformInt64 seq) async {
    await _core.dismissRejectedRowWrite(seq);
    await _reload();
  }

  // ── memories ─────────────────────────────────────────────────────────
  // Each change lands on the device at once and syncs in the background,
  // like a cash entry. Failures (a Failure) reach the caller to explain.

  Future<String> remember(NewMemory memory) => _change(() => _core.remember(memory));
  Future<void> editMemory(String id, String text, String kind) =>
      _change(() => _core.editMemory(id, text, kind));
  Future<void> confirmMemory(String id) => _change(() => _core.confirmMemory(id));
  Future<void> declineMemory(String id) => _change(() => _core.declineMemory(id));
  Future<void> setMemoryConsent(String id, bool allow) =>
      _change(() => _core.setMemoryConsent(id, allow));
  Future<void> retryMemorySync(String id) => _change(() => _core.retryMemorySync(id));
  Future<void> revokeAllMemoryConsent() => _change(_core.revokeAllMemoryConsent);

  /// The words to carry to another app (ADR-0002; the core decides which
  /// memories may go).
  Future<String> carryText(String id) => _core.carryText(id);

  /// Keeps what the holder carried in, after "Keep it".
  Future<String> keepCarried(String text, String kind, {required bool deviceOnly}) =>
      _change(() => _core.keepCarried(text, kind, deviceOnly: deviceOnly));

  /// Shared text as the holder will see it; null when nothing is left.
  String? carriedText(String raw) => _core.carriedText(raw);
  Future<String> setMemoryDeviceOnly(String id, bool deviceOnly) =>
      _change(() => _core.setMemoryDeviceOnly(id, deviceOnly));
  Future<void> forgetMemory(String id) => _change(() => _core.forgetMemory(id));
  Future<void> answerMemoryReview(String id, bool stillTrue) =>
      _change(() => _core.answerMemoryReview(id, stillTrue));

  // ── check-ups (straight to the server; never queued) ────────────────
  // A failure (offline, a refusal) reaches the caller to explain; nothing
  // lands on the device until the server has answered.

  Future<void> answerCheck(String thesisId, String checkId, String answer) =>
      _online(() => _core.answerCheck(thesisId, checkId, answer));
  Future<void> addCheck(String thesisId, String question, String bucket) =>
      _online(() => _core.addCheck(thesisId, question, bucket));
  Future<void> removeCheck(String thesisId, String checkId, {String? reason}) =>
      _online(() => _core.removeCheck(thesisId, checkId, reason));
  Future<void> setAlertStatus(String id, String status) =>
      _online(() => _core.setAlertStatus(id, status));
  Future<String> saveCheckup(CheckupInput checkup) => _online(() => _core.saveCheckup(checkup));
  Future<void> deleteCheckup(String id) => _online(() => _core.deleteCheckup(id));
  Future<void> saveRule(RuleInput rule) => _online(() => _core.saveRule(rule));
  Future<void> setRuleEnabled(String id, bool enabled) =>
      _online(() => _core.setRuleEnabled(id, enabled));
  Future<void> deleteRule(String id) => _online(() => _core.deleteRule(id));

  /// A business check with how it's measured: a new one, or a change (a
  /// reached one loosened needs [reason]).
  Future<void> saveCheck(String thesisId, CheckInput check, {String? reason}) =>
      _online(() => _core.saveCheck(thesisId, check, reason));

  /// A check-up's history in [lang], newest first, grouped by the
  /// holder's own days; read from the device.
  Future<List<CheckupHistoryEntry>> checkupHistory(String thesisId, String lang) =>
      _core.checkupHistory(thesisId, lang, _localNow());

  /// Every kind of bet with its starting points; they never change.
  Future<List<ThesisArchetype>> thesisArchetypes() async =>
      _archetypes ??= await _core.thesisArchetypes();
  List<ThesisArchetype>? _archetypes;

  Future<String> saveGoal(GoalInput goal) => _online(() => _core.saveGoal(goal));
  Future<void> deleteGoal(String id) => _online(() => _core.deleteGoal(id));
  Future<String> saveTopic(TopicInput topic) => _online(() => _core.saveTopic(topic));
  Future<void> reviewTopic(String id) => _online(() => _core.reviewTopic(id));
  Future<void> deleteTopic(String id) => _online(() => _core.deleteTopic(id));
  Future<String> addAccount(String name, String kind, String currency) =>
      _online(() => _core.addAccount(name, kind, currency));
  Future<void> renameAccount(String id, String name) =>
      _online(() => _core.renameAccount(id, name));

  // ── trades ───────────────────────────────────────────────────────────
  // Only the holder makes a trade, at their broker; the server records it
  // and settles the book. A failure reaches the caller to explain.

  Future<String> draftTrade(NewTrade trade) => _online(() => _core.draftTrade(trade));
  Future<void> approveTrade(String id) => _online(() => _core.approveTrade(id));
  Future<void> cancelTrade(String id) => _online(() => _core.cancelTrade(id));
  Future<TradeOutcome> recordTrade(String id, RecordTrade record) =>
      _online(() => _core.recordTrade(id, record));
  Future<void> recordPastTrade(NewPastTrade trade) => _online(() => _core.recordPastTrade(trade));
  Future<void> recordDividend(String accountId, String symbol, String amount) =>
      _online(() => _core.recordDividend(accountId, symbol, amount));
  Future<void> recordSplit(String accountId, String symbol, String ratio) =>
      _online(() => _core.recordSplit(accountId, symbol, ratio));
  Future<void> watch(String symbol, String assetClass) =>
      _change(() => _core.watch(symbol, assetClass));
  Future<void> unwatch(String id) => _change(() => _core.unwatch(id));
  Future<void> saveRecurring(RecurringInput recurring) =>
      _change(() => _core.saveRecurring(recurring));
  Future<void> deleteRecurring(String id) => _change(() => _core.deleteRecurring(id));
  Future<void> saveScenario(String name, List<StressShock> shocks) =>
      _change(() => _core.saveScenario(name, shocks));
  Future<void> deleteScenario(String id) => _change(() => _core.deleteScenario(id));

  // ── Tally (a crisis turn never leaves the device) ───────────────────

  Future<List<TallyMessage>> tallyMessages(String threadId, {required bool french}) =>
      _core.tallyMessages(threadId, french ? 'fr' : 'en');

  /// Sends to where Tally thinks: Dutiva's server, the holder's own model
  /// (the core calls it and streams its words to [onWords] as they come),
  /// or a model on this device (the core builds the turn, the engine
  /// streams its words to [onWords], the core files the whole reply
  /// here).
  Future<TallySent> tallySend(
    String? threadId,
    String text, {
    required bool french,
    void Function(String soFar)? onWords,
  }) {
    final lang = french ? 'fr' : 'en';
    if (interviewOf(threadId) case final article?) {
      return tallyInterview(threadId, text, article, french: french);
    }
    if (tallyBrain == 'device' && (threadId == null || isOnDevice(threadId))) {
      return _online(() => _deviceTurn(threadId, text, lang, onWords));
    }
    if (tallyBrain == 'own' && (threadId == null || isOnDevice(threadId))) {
      return _online(() => _ownTurn(threadId, text, lang, onWords));
    }
    return _online(() => _core.tallySend(threadId, text, lang));
  }

  /// The holder's own model, its words as they come (the core calls it,
  /// with their key, and files the reply).
  Future<TallySent> _ownTurn(
    String? threadId,
    String text,
    String lang,
    void Function(String soFar)? onWords,
  ) async {
    final words = StringBuffer();
    var sent = const TallySent(kind: 'crisis', others: false);
    await for (final e in _core.assistantOwnSend(threadId, text, lang)) {
      switch (e.kind) {
        case 'turn' when e.turn?.kind == 'crisis':
          sent = TallySent(kind: 'crisis', others: e.turn!.others);
        case 'piece':
          words.write(e.text);
          onWords?.call(words.toString());
        case 'done':
          sent = TallySent(kind: 'reply', threadId: e.reply?.threadId, others: false);
      }
    }
    return sent;
  }

  Future<TallySent> _deviceTurn(
    String? threadId,
    String text,
    String lang,
    void Function(String soFar)? onWords,
  ) async {
    final turn = await _core.assistantTurn(threadId, text, lang);
    final (thread, asked) = (turn.threadId, turn.messageId);
    if (turn.kind == 'crisis' || thread == null || asked == null) {
      return TallySent(kind: 'crisis', threadId: null, others: turn.others);
    }
    final words = StringBuffer();
    try {
      await for (final piece in deviceAi.reply(
        [for (final l in turn.lines) (role: l.role, content: l.content)],
        lang: lang,
        temperature: 0.4,
      )) {
        words.write(piece);
        onWords?.call(words.toString());
      }
    } on Object {
      // The words go back to the composer, as a failed server turn's do.
      await _core.assistantTakeBack(thread, asked);
      throw const Failure(kind: FailureKind.rejected, code: 'device_unavailable');
    }
    final reply = await _core.assistantAnswer(thread, asked, words.toString());
    return TallySent(kind: 'reply', threadId: reply.threadId, others: false);
  }

  /// A conversation kept on this device (a device model's or the
  /// holder's own).
  bool isOnDevice(String threadId) =>
      _tallyEn?.threads.any((t) => t.id == threadId && t.onDevice) ?? false;

  /// Where Tally thinks on this device (ADR-0015): `dutiva`, `device` or
  /// `own`.
  String tallyBrain = 'dutiva';

  /// The holder's own model, when one is kept (never its key).
  OwnModel? tallyOwn;

  /// Whether a model on this device can answer now.
  Future<bool> deviceModelReady() => deviceAi.ready();

  Future<void> setTallyBrain(String brain) => _online(() => _core.setAssistantBrain(brain));

  /// Keeps the holder's own model and has Tally use it.
  Future<void> useOwnModel(String url, String model, String? key) => _online(() async {
    await _core.setOwnModel(url, model, key);
    await _core.setAssistantBrain('own');
  });

  Future<void> forgetOwnModel() => _online(_core.clearOwnModel);

  Future<List<String>> findOwnModels(String url, String? key) => _core.ownModelProbe(url, key);

  /// The usual local addresses of a model of the holder's own.
  List<String> ownModelSuggestions() => _core.ownModelSuggestions();

  /// A cloud provider's address: what the holder types goes to it.
  bool ownModelIsCloud(String url) => _core.ownModelIsCloud(url);

  Future<void> forgetTallyThread(String threadId) =>
      _online(() => _core.forgetAssistantThread(threadId));

  /// What a local Tally proposed in one conversation.
  Future<List<LocalProposal>> tallyProposals(String threadId) => _core.assistantProposals(threadId);

  /// The holder's say on one proposal: a kept fact becomes a memory; a
  /// kept symbol goes on the watchlist first (the server checks it), then
  /// is marked.
  Future<void> settleTallyProposal(LocalProposal p, {required bool keep}) =>
      _online(() => _core.settleAssistantProposal(p.messageId, p.index, keep));
  Future<void> tallyReact(String threadId, String messageId, String event) =>
      _online(() => _core.tallyReact(threadId, messageId, event));
  Future<void> tallyUndo(String threadId, String messageId) =>
      _online(() => _core.tallyUndo(threadId, messageId));
  Future<void> acceptSuggestion(String id) => _online(() => _core.acceptSuggestion(id));
  Future<void> dismissSuggestion(String id) => _online(() => _core.dismissSuggestion(id));

  // ── your data ───────────────────────────────────────────────────────

  /// A copy of everything, as JSON (the core syncs first).
  Future<String> exportData() => _core.exportData();

  /// Erases the account on the server, then this device forgets it all.
  Future<void> deleteAccount() async {
    try {
      await _core.deleteAccount();
    } on Failure catch (f) {
      if (f.code == 'delete_incomplete') await _forgetAccount();
      rethrow;
    }
    await _forgetAccount();
  }

  Future<void> _forgetAccount() async {
    email = null;
    syncFailure = null;
    await _reload();
  }

  // ── the Charter (straight to the server) ─────────────────────────────

  Future<void> signCharter(String draftId, String name, String? reason) =>
      _online(() => _core.signCharter(draftId, name, reason));

  /// Signs the draft as the annual review, every test answered.
  Future<void> signCharterReview(
    String draftId,
    String name,
    String? reason,
    List<ReviewAnswer> answers,
  ) => _online(() => _core.signCharterReview(draftId, name, reason, answers));
  Future<void> confirmCharter(String id) => _online(() => _core.confirmCharter(id));
  Future<void> withdrawCharter(String id) => _online(() => _core.withdrawCharter(id));
  Future<void> answerDecision(String id, String outcome, String? note) =>
      _online(() => _core.answerDecision(id, outcome, note));

  // ── headlines (mutes straight to the server; never queued) ─────────

  /// One holding's headlines, as of now in the holder's own day.
  Future<News> holdingNews(String symbol, {bool expanded = false}) =>
      _core.news(symbol, _localNow(), expanded: expanded);

  Future<void> muteNewsSource(String source) => _online(() => _core.muteNewsSource(source));
  Future<void> unmuteNewsSource(String source) => _online(() => _core.unmuteNewsSource(source));

  /// Shows or hides subscription-only sources, on this device only.
  Future<void> setShowPaywalled(bool show) => _online(() => _core.setShowPaywalled(show));

  // ── writing the Charter (edits on the device, sent a moment later) ──

  Timer? _draftSave;

  /// How long after the last edit the draft is sent (the web's 700 ms).
  static const draftSaveDelay = Duration(milliseconds: 700);

  /// Starts a draft on the server (from the Charter in force, or blank).
  Future<void> startCharterDraft() => _online(() => _core.startCharterDraft(_localNow()));

  /// One edit, on the device at once; sent a moment after the last one.
  Future<void> editDraft(String op, String path, [String value = '']) async {
    draft = await _core.editCharterDraft(op, path, value, _localNow());
    notifyListeners();
    _draftSave?.cancel();
    _draftSave = Timer(draftSaveDelay, () => unawaited(saveDraft()));
  }

  /// Sends the draft's unsent edits now (also when leaving the builder).
  Future<void> saveDraft() async {
    _draftSave?.cancel();
    try {
      await _core.saveCharterDraft();
      draftSaveFailure = null;
    } on Failure catch (f) {
      draftSaveFailure = f;
    }
    draft = await _core.charterDraft(_localNow());
    notifyListeners();
  }

  Future<void> discardCharterDraft() async {
    _draftSave?.cancel();
    await _online(_core.discardCharterDraft);
  }

  /// Uses the server's current draft version, dropping only this device's
  /// unsent working copy after the server has been read.
  Future<void> acceptServerCharterDraft() async {
    _draftSave?.cancel();
    await _online(_core.acceptServerCharterDraft);
    draftSaveFailure = null;
    notifyListeners();
  }

  /// Conversations that are interviews on a Charter article: every turn
  /// carries the article (the server decides the mode from it). Kept for
  /// this session.
  final _interviews = <String, String>{};

  /// The article a conversation interviews on, if it is one.
  String? interviewOf(String? threadId) => threadId == null ? null : _interviews[threadId];

  /// Tally's interview on one article of the draft (on Dutiva's server).
  Future<TallySent> tallyInterview(
    String? threadId,
    String text,
    String article, {
    required bool french,
  }) async {
    final sent = await _online(
      () => _core.tallyInterview(threadId, text, french ? 'fr' : 'en', article),
    );
    if (sent.threadId case final id?) _interviews[id] = article;
    return sent;
  }

  @override
  void dispose() {
    _draftSave?.cancel();
    super.dispose();
  }

  /// The book under [shocks], on this device; nothing is sent or kept.
  Future<Stress> stress(List<StressShock> shocks) => _core.stress(shocks);

  /// This year's gains on sales as CSV, in [zone]'s IANA calendar year
  /// (empty for this device's zone — the member's explicit export-time
  /// choice otherwise, never stored).
  Future<String> realizedCsv({String zone = ''}) => _core.realizedCsv(_localNow(), zone);

  /// Words in a reason, as the server counts them.
  int reasonWords(String text) => _core.reasonWords(text);

  /// Now with the device's offset (RFC 3339). The core applies the
  /// device's IANA zone; this numeric offset does not choose the year.
  String _localNow() {
    final d = _clock();
    final o = d.timeZoneOffset;
    String two(int n) => n.abs().toString().padLeft(2, '0');
    final sign = o.isNegative ? '-' : '+';
    final base = d.toIso8601String().split('.').first;
    return '$base$sign${two(o.inHours)}:${two(o.inMinutes % 60)}';
  }

  Future<T> _online<T>(Future<T> Function() call) async {
    final result = await call();
    await _reload();
    return result;
  }

  // ── steadying (on this device only; never synced) ───────────────────

  Future<void> setMoneyFeeling(String feeling) async {
    steady = await _core.setMoneyFeeling(today, feeling);
    notifyListeners();
  }

  Future<void> showAmountsToday() async {
    steady = await _core.showAmountsToday(today);
    notifyListeners();
  }

  Future<void> setSteadySettings({required bool checkinOn, required bool hideAmounts}) async {
    await _core.setSteadySettings(checkinOn: checkinOn, hideAmounts: hideAmounts);
    steady = await _core.steady(today);
    notifyListeners();
  }

  Future<void> forgetMoneyFeelings() async {
    await _core.forgetMoneyFeelings();
    steady = await _core.steady(today);
    notifyListeners();
  }

  Future<T> _change<T>(Future<T> Function() call) async {
    try {
      return await call();
    } finally {
      await _reload();
      unawaited(sync());
    }
  }

  /// A sync asked for while one runs follows it once, so a change or
  /// connectivity return meanwhile is never lost.
  bool _again = false;

  Future<void> sync() async {
    if (!signedIn || preview) return;
    if (syncing) {
      _again = true;
      return;
    }
    syncing = true;
    notifyListeners();
    try {
      do {
        _again = false;
        try {
          await _core.sync();
          syncFailure = null;
        } on Failure catch (f) {
          syncFailure = f;
          // A failed attempt settles the triggers that arrived during it;
          // the next connectivity, foreground, periodic or manual trigger tries.
          _again = false;
          if (f.kind == FailureKind.signedOut) {
            // The book and queue stay; the member signs in again to resume.
            email = await _core.signedInEmail();
          }
        }
      } while (_again && signedIn && !preview);
    } finally {
      syncing = false;
      await _reload();
    }
  }

  Future<void> _reload() async {
    accounts = await _core.accounts();
    totals = await _core.cashTotals();
    lastSyncAt = await _core.lastSyncAt();
    rejectedRowWrites = await _core.rejectedRowWrites();
    memories = await _core.memories();
    _due = await _core.memoriesDueForReview();
    steady = await _core.steady(today);
    portfolio = await _core.portfolio();
    calls = await _core.investCalls();
    trend = await _core.valueTrend(30);
    longTrend = await _core.valueTrend(400);
    final now = _clock().toUtc().toIso8601String();
    _checkupsEn = await _core.checkups('en', now);
    _checkupsFr = await _core.checkups('fr', now);
    trades = await _core.trades(now);
    charter = await _core.charter(now);
    draft = await _core.charterDraft(_localNow());
    headlines = await _core.news('', _localNow(), expanded: false);
    _tallyEn = await _core.tally('en');
    _tallyFr = await _core.tally('fr');
    if (!preview) {
      tallyBrain = await _core.assistantBrain();
      tallyOwn = await _core.ownModel();
    }
    _overnightEn = await _core.overnight('en');
    _overnightFr = await _core.overnight('fr');
    await _readAgent();
    revision++;
    notifyListeners();
  }

  // ── Tally's suggestions (ADR-0034) ────────────────────────────────

  /// A look the holder didn't ask for (the core does nothing below
  /// `prepare` or while paused), then what waits. Never blocks the book.
  Future<void> _readAgent() async {
    if (!signedIn) return;
    try {
      await _core.agentRun();
      agent = await _core.agentSettings();
      proposals = await _core.agentProposals();
    } on Object {
      // Kept for the next read.
    }
  }

  @override
  Future<void> setAgentLevel(String level) async {
    await _core.agentSetLevel(level);
    await _reload();
  }

  @override
  Future<void> setAgentPaused(bool paused) async {
    await _core.agentSetPaused(paused);
    await _reload();
  }

  /// Nothing Tally prepares runs alone, so the switch is never shown.
  @override
  Future<void> setAgentAct(bool on) async {}

  @override
  Future<AgentRun> agentAsk() async {
    final run = await _core.agentAsk();
    await _reload();
    return run;
  }

  @override
  Future<AgentProposal> approve(String id) async {
    try {
      return await _core.agentApprove(id);
    } finally {
      await _reload();
    }
  }

  @override
  Future<void> decline(String id) async {
    await _core.agentDecline(id);
    await _reload();
  }

  @override
  Future<void> later(String id) async {
    try {
      await _core.agentLater(id);
    } finally {
      await _reload();
    }
  }

  @override
  Future<void> mute(String id) async {
    try {
      await _core.agentMute(id);
    } finally {
      await _reload();
    }
  }

  @override
  Future<void> unmute(String action) async {
    try {
      await _core.agentUnmute(action);
    } finally {
      await _reload();
    }
  }

  @override
  Future<void> setWeekly(int? day) async {
    try {
      await _core.agentSetWeekly(day);
    } finally {
      await _reload();
    }
  }

  @override
  Future<AgentProposal> undo(String id) async {
    try {
      return await _core.agentUndo(id);
    } finally {
      await _reload();
    }
  }

  @override
  Future<List<AgentProposal>> agentLog() => _core.agentLog(200);

  /// Asks Tally for ideas now, then reads the server's answer back.
  Future<void> requestInvestIdeas() async {
    await _core.requestInvestIdeas();
    await _reload();
  }

  /// Replaces the themes Tally researches.
  Future<void> saveInvestIdeaThemes(List<String> themes) async {
    await _core.saveInvestIdeaThemes(themes);
    await _reload();
  }
}
