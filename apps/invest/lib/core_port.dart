// What the app needs from the core. The real one is the Rust core over
// flutter_rust_bridge; tests use an in-memory fake, so every screen can be
// checked in both languages and themes without the native library.

import 'package:dutiva_bridge/invest.dart';

abstract interface class CorePort {
  Future<String?> signedInEmail();

  /// Whether Dutiva's cloud AI answers on this build at all (the core's
  /// switch, off for now; no network).
  Future<bool> cloudAiOn();
  Future<void> requestCode(String email);
  Future<void> verifyCode(String email, String code);
  Future<void> acceptLink(String url);
  Future<void> signOut();
  Future<List<Account>> accounts();
  Future<List<CashTotal>> cashTotals();
  Future<List<Entry>> entries(String accountId);
  Future<String> recordCash(String accountId, CashMove kind, String amount, String? note);
  Future<void> cancelPending(String opId);
  Future<void> dismissRejected(String opId);
  Future<List<RejectedRowWrite>> rejectedRowWrites();
  Future<void> dismissRejectedRowWrite(PlatformInt64 seq);
  Future<String?> lastSyncAt();
  Future<void> sync();

  // Memories (docs/specs/memory-record.md).
  Future<List<Memory>> memories();
  Future<List<Memory>> memoriesDueForReview();
  Future<String> remember(NewMemory memory);
  Future<void> editMemory(String id, String text, String kind);
  Future<void> confirmMemory(String id);
  Future<void> declineMemory(String id);
  Future<void> setMemoryConsent(String id, bool allow);
  Future<void> retryMemorySync(String id);

  // Carrying one memory between Dutiva apps (ADR-0002).
  Future<String> carryText(String id);
  Future<String> keepCarried(String text, String kind, {required bool deviceOnly});
  String? carriedText(String raw);
  Future<void> revokeAllMemoryConsent();
  Future<String> setMemoryDeviceOnly(String id, bool deviceOnly);
  Future<void> forgetMemory(String id);
  Future<void> answerMemoryReview(String id, bool stillTrue);

  // Steadying (ADR-0013): how the holder feels about money today, on this
  // device only.
  Future<Steady> steady(String day);
  Future<Steady> setMoneyFeeling(String day, String feeling);
  Future<Steady> showAmountsToday(String day);
  Future<void> setSteadySettings({required bool checkinOn, required bool hideAmounts});
  Future<void> forgetMoneyFeelings();

  // The portfolio (phase 1): the core's copy of the server's rows, marked.
  Future<Portfolio> portfolio();

  /// Invest's server-computed calls and their track record (ADR-0036).
  Future<InvestCalls> investCalls();

  /// Asks Tally to research ideas now (internal tier only).
  Future<void> requestInvestIdeas();

  /// Replaces the themes Tally researches (internal tier only).
  Future<void> saveInvestIdeaThemes(List<String> themes);
  Future<ValueTrend> valueTrend(int days);
  Future<List<OvernightItem>> overnight(String lang);

  // Check-ups (phase 2): the server's verdicts, scheduled by the core.
  // Writes go straight to the server; none is queued offline.
  Future<Checkups> checkups(String lang, String now);
  Future<String> answerCheck(String thesisId, String checkId, String answer);
  Future<void> addCheck(String thesisId, String question, String bucket);
  Future<void> removeCheck(String thesisId, String checkId, String? reason);
  Future<void> setAlertStatus(String id, String status);
  Future<String> saveCheckup(CheckupInput checkup);
  Future<void> deleteCheckup(String id);
  Future<void> saveRule(RuleInput rule);
  Future<void> setRuleEnabled(String id, bool enabled);
  Future<void> deleteRule(String id);
  Future<void> saveCheck(String thesisId, CheckInput check, String? reason);
  Future<List<CheckupHistoryEntry>> checkupHistory(String thesisId, String lang, String now);
  Future<List<ThesisArchetype>> thesisArchetypes();
  Future<String> saveGoal(GoalInput goal);
  Future<void> deleteGoal(String id);
  Future<String> saveTopic(TopicInput topic);
  Future<void> reviewTopic(String id);
  Future<void> deleteTopic(String id);

  // Accounts (written straight to the server; the server keeps balances).
  Future<String> addAccount(String name, String kind, String currency);
  Future<void> renameAccount(String id, String name);

  // Trades (Invest; every settlement is the server's, never queued).
  Future<Trades> trades(String now);
  Future<String> draftTrade(NewTrade trade);
  Future<void> approveTrade(String id);
  Future<void> cancelTrade(String id);
  Future<TradeOutcome> recordTrade(String id, RecordTrade record);
  Future<void> recordPastTrade(NewPastTrade trade);
  Future<void> recordDividend(String accountId, String symbol, String amount);
  Future<void> recordSplit(String accountId, String symbol, String ratio);
  Future<void> watch(String symbol, String assetClass);
  Future<void> unwatch(String id);
  Future<void> saveRecurring(RecurringInput recurring);
  Future<void> deleteRecurring(String id);
  Future<Stress> stress(List<StressShock> shocks);
  Future<void> saveScenario(String name, List<StressShock> shocks);
  Future<void> deleteScenario(String id);
  Future<String> realizedCsv(String now, String zone);
  int reasonWords(String text);

  // Tally (Invest; a crisis turn never leaves the device).
  Future<Tally> tally(String lang);
  Future<List<TallyMessage>> tallyMessages(String threadId, String lang);
  Future<TallySent> tallySend(String? threadId, String text, String lang);
  Future<void> tallyReact(String threadId, String messageId, String event);
  Future<void> tallyUndo(String threadId, String messageId);
  Future<void> acceptSuggestion(String id);
  Future<void> dismissSuggestion(String id);

  // Where Tally thinks (ADR-0015, ADR-0018): Dutiva's server, this
  // device, or the holder's own model; those conversations stay on this
  // device. A device turn: the core builds it (after the crisis check),
  // the app's engine streams the reply, the core files it whole.
  Future<String> assistantBrain();
  Future<void> setAssistantBrain(String brain);
  Future<OwnModel?> ownModel();
  Future<void> setOwnModel(String url, String model, String? key);
  Future<void> clearOwnModel();
  Future<List<String>> ownModelProbe(String url, String? key);
  List<String> ownModelSuggestions();
  bool ownModelIsCloud(String url);
  Future<AssistantTurn> assistantTurn(String? threadId, String text, String lang);
  Future<AssistantReply> assistantAnswer(String threadId, String messageId, String reply);

  /// A turn with the holder's own model, streamed: `turn`, the reply's
  /// pieces, then `done` with the reply as filed.
  Stream<AssistantEvent> assistantOwnSend(String? threadId, String text, String lang);
  Future<String> assistantTakeBack(String threadId, String messageId);
  Future<void> forgetAssistantThread(String threadId);
  Future<List<LocalProposal>> assistantProposals(String threadId);
  Future<void> settleAssistantProposal(String messageId, int index, bool keep);

  // The Charter (Invest; the server reads it and keeps every change).
  Future<Charter> charter(String now);
  Future<void> signCharter(String draftId, String name, String? reason);
  Future<void> signCharterReview(
    String draftId,
    String name,
    String? reason,
    List<ReviewAnswer> answers,
  );
  Future<void> confirmCharter(String id);
  Future<void> withdrawCharter(String id);
  Future<void> answerDecision(String id, String outcome, String? note);

  // Headlines (Invest): the core's copy of the shared feed, shaped as the
  // web shapes it; Today's are hidden on a hard day. Mutes go straight to
  // the server; the paywall choice stays on this device.
  Future<News> news(String symbol, String now, {required bool expanded});
  Future<void> muteNewsSource(String source);
  Future<void> unmuteNewsSource(String source);
  Future<void> setShowPaywalled(bool show);

  // Writing the Charter (Invest): the draft and its ten articles. Edits
  // land on the device at once; `saveCharterDraft` sends them.
  Future<CharterDraft?> charterDraft(String now);
  Future<CharterDraft> startCharterDraft(String now);
  Future<CharterDraft> editCharterDraft(String op, String path, String value, String now);
  Future<void> saveCharterDraft();
  Future<void> discardCharterDraft();
  Future<void> acceptServerCharterDraft();
  Future<TallySent> tallyInterview(String? threadId, String text, String lang, String article);

  // Your data: a copy of everything, and erasing the account.
  Future<String> exportData();
  Future<void> deleteAccount();

  // How much Tally may do (ADR-0034; the core's `agent.rs`).
  Future<AgentSettings> agentSettings();
  Future<AgentSettings> agentSetLevel(String level);
  Future<AgentSettings> agentSetPaused(bool paused);
  Future<AgentRun> agentRun();
  Future<AgentRun> agentAsk();
  Future<List<AgentProposal>> agentProposals();
  Future<List<AgentProposal>> agentLog(int limit);
  Future<AgentProposal> agentApprove(String id);
  Future<AgentProposal> agentDecline(String id);
  Future<AgentProposal> agentUndo(String id);
  Future<AgentProposal> agentLater(String id);
  Future<AgentSettings> agentMute(String id);
  Future<AgentSettings> agentUnmute(String action);
  Future<AgentSettings> agentSetWeekly(int? day);
}

/// The Rust core.
class RustCore implements CorePort {
  RustCore(this._core);
  final InvestCore _core;

  @override
  Future<AgentSettings> agentSettings() => _core.agentSettings();
  @override
  Future<AgentSettings> agentSetLevel(String level) => _core.agentSetLevel(level: level);
  @override
  Future<AgentSettings> agentSetPaused(bool paused) => _core.agentSetPaused(paused: paused);
  @override
  Future<AgentRun> agentRun() => _core.agentRun();
  @override
  Future<AgentRun> agentAsk() => _core.agentAsk();
  @override
  Future<List<AgentProposal>> agentProposals() => _core.agentProposals();
  @override
  Future<List<AgentProposal>> agentLog(int limit) => _core.agentLog(limit: limit);
  @override
  Future<AgentProposal> agentApprove(String id) => _core.agentApprove(id: id);
  @override
  Future<AgentProposal> agentDecline(String id) => _core.agentDecline(id: id);
  @override
  Future<AgentProposal> agentUndo(String id) => _core.agentUndo(id: id);
  @override
  Future<AgentProposal> agentLater(String id) => _core.agentLater(id: id, days: 0);
  @override
  Future<AgentSettings> agentMute(String id) => _core.agentMute(id: id);
  @override
  Future<AgentSettings> agentUnmute(String action) => _core.agentUnmute(action: action);
  @override
  Future<AgentSettings> agentSetWeekly(int? day) => _core.agentSetWeekly(day: day);

  @override
  Future<String?> signedInEmail() => _core.signedInEmail();
  @override
  Future<bool> cloudAiOn() => _core.cloudAiOn();
  @override
  Future<void> requestCode(String email) => _core.requestCode(email: email);
  @override
  Future<void> verifyCode(String email, String code) => _core.verifyCode(email: email, code: code);
  @override
  Future<void> acceptLink(String url) => _core.acceptLink(url: url);
  @override
  Future<void> signOut() => _core.signOut();
  @override
  Future<List<Account>> accounts() => _core.accounts();
  @override
  Future<List<CashTotal>> cashTotals() => _core.cashTotals();
  @override
  Future<List<Entry>> entries(String accountId) => _core.entries(accountId: accountId);
  @override
  Future<String> recordCash(String accountId, CashMove kind, String amount, String? note) =>
      _core.recordCash(accountId: accountId, kind: kind, amount: amount, note: note);
  @override
  Future<void> cancelPending(String opId) => _core.cancelPending(opId: opId);
  @override
  Future<void> dismissRejected(String opId) => _core.dismissRejected(opId: opId);
  @override
  Future<List<RejectedRowWrite>> rejectedRowWrites() => _core.rejectedRowWrites();
  @override
  Future<void> dismissRejectedRowWrite(PlatformInt64 seq) =>
      _core.dismissRejectedRowWrite(seq: seq);
  @override
  Future<String?> lastSyncAt() => _core.lastSyncAt();
  // `sync` is reserved in Dart; the generated binding is `sync_`.
  @override
  Future<void> sync() => _core.sync_();

  @override
  Future<List<Memory>> memories() => _core.memories();
  @override
  Future<List<Memory>> memoriesDueForReview() => _core.memoriesDueForReview();
  @override
  Future<String> remember(NewMemory memory) => _core.remember(new_: memory);
  @override
  Future<void> editMemory(String id, String text, String kind) =>
      _core.editMemory(id: id, text: text, kind: kind);
  @override
  Future<void> confirmMemory(String id) => _core.confirmMemory(id: id);
  @override
  Future<void> declineMemory(String id) => _core.declineMemory(id: id);
  @override
  Future<void> setMemoryConsent(String id, bool allow) =>
      _core.setMemoryConsent(id: id, allow: allow);
  @override
  Future<void> retryMemorySync(String id) => _core.retryMemorySync(id: id);
  @override
  Future<void> revokeAllMemoryConsent() => _core.revokeAllMemoryConsent();
  @override
  Future<String> setMemoryDeviceOnly(String id, bool deviceOnly) =>
      _core.setMemoryDeviceOnly(id: id, deviceOnly: deviceOnly);
  @override
  Future<void> forgetMemory(String id) => _core.forgetMemory(id: id);
  @override
  Future<void> answerMemoryReview(String id, bool stillTrue) =>
      _core.answerMemoryReview(id: id, stillTrue: stillTrue);
  @override
  Future<String> carryText(String id) => _core.carryText(id: id);
  @override
  Future<String> keepCarried(String text, String kind, {required bool deviceOnly}) =>
      _core.keepCarried(text: text, kind: kind, deviceOnly: deviceOnly);
  @override
  String? carriedText(String raw) => _carried(raw);

  @override
  Future<Steady> steady(String day) => _core.steady(day: day);
  @override
  Future<Steady> setMoneyFeeling(String day, String feeling) =>
      _core.setMoneyFeeling(day: day, feeling: feeling);
  @override
  Future<Steady> showAmountsToday(String day) => _core.showAmountsToday(day: day);
  @override
  Future<void> setSteadySettings({required bool checkinOn, required bool hideAmounts}) =>
      _core.setSteadySettings(checkinOn: checkinOn, hideAmounts: hideAmounts);
  @override
  Future<void> forgetMoneyFeelings() => _core.forgetMoneyFeelings();

  @override
  Future<Portfolio> portfolio() => _core.portfolio();
  @override
  Future<InvestCalls> investCalls() => _core.investCalls();

  @override
  Future<void> requestInvestIdeas() => _core.requestInvestIdeas();

  @override
  Future<void> saveInvestIdeaThemes(List<String> themes) =>
      _core.saveInvestIdeaThemes(themes: themes);
  @override
  Future<ValueTrend> valueTrend(int days) => _core.valueTrend(days: days);
  @override
  Future<List<OvernightItem>> overnight(String lang) => _core.overnight(lang: lang);

  @override
  Future<Checkups> checkups(String lang, String now) => _core.checkups(lang: lang, now: now);
  @override
  Future<String> answerCheck(String thesisId, String checkId, String answer) =>
      _core.answerCheck(thesisId: thesisId, checkId: checkId, answer: answer);
  @override
  Future<void> addCheck(String thesisId, String question, String bucket) =>
      _core.addCheck(thesisId: thesisId, question: question, bucket: bucket);
  @override
  Future<void> removeCheck(String thesisId, String checkId, String? reason) =>
      _core.removeCheck(thesisId: thesisId, checkId: checkId, reason: reason);
  @override
  Future<void> setAlertStatus(String id, String status) =>
      _core.setAlertStatus(id: id, status: status);
  @override
  Future<String> saveCheckup(CheckupInput checkup) => _core.saveCheckup(checkup: checkup);
  @override
  Future<void> deleteCheckup(String id) => _core.deleteCheckup(id: id);
  @override
  Future<void> saveRule(RuleInput rule) => _core.saveRule(rule: rule);
  @override
  Future<void> setRuleEnabled(String id, bool enabled) =>
      _core.setRuleEnabled(id: id, enabled: enabled);
  @override
  Future<void> deleteRule(String id) => _core.deleteRule(id: id);
  @override
  Future<void> saveCheck(String thesisId, CheckInput check, String? reason) =>
      _core.saveCheck(thesisId: thesisId, check: check, reason: reason);
  @override
  Future<List<CheckupHistoryEntry>> checkupHistory(String thesisId, String lang, String now) =>
      _core.checkupHistory(thesisId: thesisId, lang: lang, now: now);
  @override
  Future<List<ThesisArchetype>> thesisArchetypes() => _core.thesisArchetypes();
  @override
  Future<String> saveGoal(GoalInput goal) => _core.saveGoal(goal: goal);
  @override
  Future<void> deleteGoal(String id) => _core.deleteGoal(id: id);
  @override
  Future<String> saveTopic(TopicInput topic) => _core.saveTopic(topic: topic);
  @override
  Future<void> reviewTopic(String id) => _core.reviewTopic(id: id);
  @override
  Future<void> deleteTopic(String id) => _core.deleteTopic(id: id);
  @override
  Future<String> addAccount(String name, String kind, String currency) =>
      _core.addAccount(name: name, kind: kind, currency: currency);
  @override
  Future<void> renameAccount(String id, String name) => _core.renameAccount(id: id, name: name);

  @override
  Future<Trades> trades(String now) => _core.trades(now: now);
  @override
  Future<String> draftTrade(NewTrade trade) => _core.draftTrade(trade: trade);
  @override
  Future<void> approveTrade(String id) => _core.approveTrade(id: id);
  @override
  Future<void> cancelTrade(String id) => _core.cancelTrade(id: id);
  @override
  Future<TradeOutcome> recordTrade(String id, RecordTrade record) =>
      _core.recordTrade(id: id, record: record);
  @override
  Future<void> recordPastTrade(NewPastTrade trade) => _core.recordPastTrade(trade: trade);
  @override
  Future<void> recordDividend(String accountId, String symbol, String amount) =>
      _core.recordDividend(accountId: accountId, symbol: symbol, amount: amount);
  @override
  Future<void> recordSplit(String accountId, String symbol, String ratio) =>
      _core.recordSplit(accountId: accountId, symbol: symbol, ratio: ratio);
  @override
  Future<void> watch(String symbol, String assetClass) =>
      _core.watch(symbol: symbol, assetClass: assetClass);
  @override
  Future<void> unwatch(String id) => _core.unwatch(id: id);
  @override
  Future<void> saveRecurring(RecurringInput recurring) => _core.saveRecurring(recurring: recurring);
  @override
  Future<void> deleteRecurring(String id) => _core.deleteRecurring(id: id);
  @override
  Future<Stress> stress(List<StressShock> shocks) => _core.stress(shocks: shocks);
  @override
  Future<void> saveScenario(String name, List<StressShock> shocks) =>
      _core.saveScenario(name: name, shocks: shocks);
  @override
  Future<void> deleteScenario(String id) => _core.deleteScenario(id: id);
  @override
  Future<String> realizedCsv(String now, String zone) => _core.realizedCsv(now: now, zone: zone);
  @override
  int reasonWords(String text) => _core.reasonWords(text: text);

  @override
  Future<Tally> tally(String lang) => _core.tally(lang: lang);
  @override
  Future<List<TallyMessage>> tallyMessages(String threadId, String lang) =>
      _core.tallyMessages(threadId: threadId, lang: lang);
  @override
  Future<TallySent> tallySend(String? threadId, String text, String lang) =>
      _core.tallySend(threadId: threadId, text: text, lang: lang);
  @override
  Future<String> assistantBrain() => _core.assistantBrain();
  @override
  Future<void> setAssistantBrain(String brain) => _core.setAssistantBrain(brain: brain);
  @override
  Future<OwnModel?> ownModel() => _core.ownModel();
  @override
  Future<void> setOwnModel(String url, String model, String? key) =>
      _core.setOwnModel(url: url, model: model, key: key);
  @override
  Future<void> clearOwnModel() => _core.clearOwnModel(forgetTalks: false);
  @override
  Future<List<String>> ownModelProbe(String url, String? key) =>
      _core.ownModelProbe(url: url, key: key);
  @override
  List<String> ownModelSuggestions() => _ownModelSuggestions();
  @override
  bool ownModelIsCloud(String url) => _ownModelIsCloud(url: url);
  @override
  Future<AssistantTurn> assistantTurn(String? threadId, String text, String lang) =>
      _core.assistantTurn(threadId: threadId, text: text, lang: lang);
  @override
  Future<AssistantReply> assistantAnswer(String threadId, String messageId, String reply) =>
      _core.assistantAnswer(threadId: threadId, messageId: messageId, reply: reply);
  @override
  Stream<AssistantEvent> assistantOwnSend(String? threadId, String text, String lang) =>
      _core.assistantOwnSend(threadId: threadId, text: text, lang: lang);
  @override
  Future<String> assistantTakeBack(String threadId, String messageId) =>
      _core.assistantTakeBack(threadId: threadId, messageId: messageId);
  @override
  Future<void> forgetAssistantThread(String threadId) =>
      _core.forgetAssistantThread(threadId: threadId);
  @override
  Future<List<LocalProposal>> assistantProposals(String threadId) =>
      _core.assistantProposals(threadId: threadId);
  @override
  Future<void> settleAssistantProposal(String messageId, int index, bool keep) =>
      _core.settleAssistantProposal(messageId: messageId, index: index, keep: keep);
  @override
  Future<void> tallyReact(String threadId, String messageId, String event) =>
      _core.tallyReact(threadId: threadId, messageId: messageId, event: event);
  @override
  Future<void> tallyUndo(String threadId, String messageId) =>
      _core.tallyUndo(threadId: threadId, messageId: messageId);
  @override
  Future<void> acceptSuggestion(String id) => _core.acceptSuggestion(id: id);
  @override
  Future<void> dismissSuggestion(String id) => _core.dismissSuggestion(id: id);

  @override
  Future<Charter> charter(String now) => _core.charter(now: now);
  @override
  Future<void> signCharter(String draftId, String name, String? reason) =>
      _core.signCharter(draftId: draftId, name: name, reason: reason);
  @override
  Future<void> signCharterReview(
    String draftId,
    String name,
    String? reason,
    List<ReviewAnswer> answers,
  ) => _core.signCharterReview(draftId: draftId, name: name, reason: reason, answers: answers);
  @override
  Future<void> confirmCharter(String id) => _core.confirmCharter(id: id);
  @override
  Future<void> withdrawCharter(String id) => _core.withdrawCharter(id: id);
  @override
  Future<void> answerDecision(String id, String outcome, String? note) =>
      _core.answerDecision(id: id, outcome: outcome, note: note);

  @override
  Future<News> news(String symbol, String now, {required bool expanded}) =>
      _core.news(symbol: symbol, now: now, expanded: expanded);
  @override
  Future<void> muteNewsSource(String source) => _core.muteNewsSource(source: source);
  @override
  Future<void> unmuteNewsSource(String source) => _core.unmuteNewsSource(source: source);
  @override
  Future<void> setShowPaywalled(bool show) => _core.setShowPaywalled(show_: show);

  @override
  Future<CharterDraft?> charterDraft(String now) => _core.charterDraft(now: now);
  @override
  Future<CharterDraft> startCharterDraft(String now) => _core.startCharterDraft(now: now);
  @override
  Future<CharterDraft> editCharterDraft(String op, String path, String value, String now) =>
      _core.editCharterDraft(op: op, path: path, value: value, now: now);
  @override
  Future<void> saveCharterDraft() => _core.saveCharterDraft();
  @override
  Future<void> discardCharterDraft() => _core.discardCharterDraft();
  @override
  Future<void> acceptServerCharterDraft() => _core.acceptServerCharterDraft();
  @override
  Future<TallySent> tallyInterview(String? threadId, String text, String lang, String article) =>
      _core.tallyInterview(threadId: threadId, text: text, lang: lang, article: article);

  @override
  Future<String> exportData() => _core.exportData();
  @override
  Future<void> deleteAccount() => _core.deleteAccount();
}

/// The core's own cleaning (a synchronous call), outside the class so the
/// name reaches the binding's function, not the method.
String? _carried(String raw) => carriedText(raw: raw);

// The core's free functions, under names the port's own don't shadow.
List<String> _ownModelSuggestions() => ownModelSuggestions();
bool _ownModelIsCloud({required String url}) => ownModelIsCloud(url: url);
