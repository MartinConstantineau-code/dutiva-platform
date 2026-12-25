import 'dart:async';
import 'dart:convert';

import 'package:dutiva_assistant/stand_in.dart';
import 'package:dutiva_bridge/invest.dart';
import 'package:dutiva_invest/core_port.dart';

/// Two CAD accounts; TFSA has one pending deposit of 50 not yet sent.
class FakeCore implements CorePort {
  String? email = 'm@example.ca';
  Failure? cancelFailure;
  final cancelled = <String>[];
  int syncs = 0;

  bool get _pending => !cancelled.contains('op-1');

  /// Accounts added through the app (name, kind, currency), and renames.
  final addedAccounts = <(String, String, String)>[];
  final renamedAccounts = <String, String>{};

  @override
  Future<String> addAccount(String name, String kind, String currency) async {
    await _online();
    addedAccounts.add((name.trim(), kind, currency));
    return 'new-a${addedAccounts.length}';
  }

  @override
  Future<void> renameAccount(String id, String name) async {
    await _online();
    renamedAccounts[id] = name.trim();
  }

  @override
  Future<List<Account>> accounts() async => [
    for (final a in await _accounts())
      Account(
        id: a.id,
        name: renamedAccounts[a.id] ?? a.name,
        kind: a.kind,
        currency: a.currency,
        syncedBalance: a.syncedBalance,
        projectedBalance: a.projectedBalance,
        pendingCount: a.pendingCount,
      ),
    for (final (i, (name, kind, currency)) in addedAccounts.indexed)
      Account(
        id: 'new-a${i + 1}',
        name: renamedAccounts['new-a${i + 1}'] ?? name,
        kind: kind,
        currency: currency,
        syncedBalance: '0.00',
        projectedBalance: '0.00',
        pendingCount: 0,
      ),
  ];

  Future<List<Account>> _accounts() async => [
    Account(
      id: 'a1',
      name: 'RRSP',
      kind: 'external',
      currency: 'CAD',
      syncedBalance: '250.00',
      projectedBalance: '250.00',
      pendingCount: 0,
    ),
    Account(
      id: 'a2',
      name: 'TFSA',
      kind: 'external',
      currency: 'CAD',
      syncedBalance: '1000.00',
      projectedBalance: _pending ? '1050.00' : '1000.00',
      pendingCount: _pending ? 1 : 0,
    ),
  ];

  @override
  Future<List<CashTotal>> cashTotals() async => [
    CashTotal(
      currency: 'CAD',
      synced: '1250.00',
      projected: _pending ? '1300.00' : '1250.00',
      pendingCount: _pending ? 1 : 0,
      accounts: 2,
    ),
  ];

  @override
  Future<List<Entry>> entries(String accountId) async => [
    if (accountId == 'a2' && _pending)
      const Entry(
        id: 'op-1',
        kind: 'deposit',
        amount: '50.00',
        currency: 'CAD',
        createdAt: '2026-11-15T15:00:00Z',
        state: 'pending',
        cancellable: true,
      ),
    if (accountId == 'a2')
      const Entry(
        id: 'e1',
        kind: 'deposit',
        amount: '1000.00',
        currency: 'CAD',
        balanceAfter: '1000.00',
        createdAt: '2026-10-15T15:00:00Z',
        state: 'synced',
        cancellable: false,
      ),
  ];

  @override
  Future<void> cancelPending(String opId) async {
    if (cancelFailure != null) throw cancelFailure!;
    cancelled.add(opId);
  }

  @override
  Future<String?> signedInEmail() async => email;

  /// Dutiva's cloud AI answers (on unless a test turns it off).
  bool cloud = true;
  @override
  Future<bool> cloudAiOn() async => cloud;
  @override
  Future<void> requestCode(String email) async {
    if (requestFailure != null) throw requestFailure!;
    linksSent.add(email);
  }

  // ── where Tally thinks (ADR-0015, ADR-0018) ───────────────────────
  String brain = 'dutiva';
  OwnModel? own;
  List<String> ownModels = const ['gemma4', 'llama3.2'];
  Failure? ownFailure;

  /// Conversations kept on this device: id → (role, text) lines.
  final localThreads = <String, List<(String, String)>>{};

  /// Words taken back after a device model could not answer.
  final takenBack = <String>[];

  @override
  Future<String> assistantBrain() async => brain;
  @override
  Future<void> setAssistantBrain(String b) async {
    if (b == 'own' && own == null) {
      throw const Failure(kind: FailureKind.rejected, code: 'no_own_model');
    }
    brain = b;
  }

  @override
  Future<OwnModel?> ownModel() async => own;
  @override
  Future<void> setOwnModel(String url, String model, String? key) async {
    if (url.startsWith('http://') && !url.contains('localhost')) {
      throw const Failure(kind: FailureKind.rejected, code: 'not_private');
    }
    own = OwnModel(
      url: url,
      model: model,
      hasKey: (key ?? '').isNotEmpty || (own?.url == url && own!.hasKey),
      cloud: ownModelIsCloud(url),
    );
  }

  @override
  Future<void> clearOwnModel() async {
    own = null;
    if (brain == 'own') brain = 'dutiva';
  }

  @override
  Future<List<String>> ownModelProbe(String url, String? key) async {
    if (ownFailure != null) throw ownFailure!;
    return url.contains('11434') || url.contains('openrouter') ? ownModels : const [];
  }

  @override
  List<String> ownModelSuggestions() => const ['http://localhost:11434', 'http://localhost:1234'];

  @override
  bool ownModelIsCloud(String url) {
    final u = url.trim().toLowerCase();
    return u.startsWith('https://') && !u.contains('localhost') && !u.contains('192.168.');
  }

  @override
  Future<AssistantTurn> assistantTurn(String? threadId, String text, String lang) async {
    if (text.contains('mourir') || text.contains('kill myself')) {
      return const AssistantTurn(kind: 'crisis', others: false, lines: []);
    }
    final id = threadId ?? 'local-${localThreads.length + 1}';
    final lines = localThreads[id] ??= [];
    lines.add(('user', text));
    return AssistantTurn(
      kind: 'turn',
      others: false,
      threadId: id,
      messageId: '$id-${lines.length}',
      lines: [
        const ChatLine(role: 'system', content: 'rules'),
        ChatLine(role: 'user', content: text),
      ],
    );
  }

  @override
  Future<AssistantReply> assistantAnswer(String threadId, String messageId, String reply) async {
    localThreads[threadId]!.add(('assistant', reply));
    return AssistantReply(
      threadId: threadId,
      messageId: '$threadId-r',
      text: reply,
      proposals: const [],
    );
  }

  /// When set, the holder's own model waits here after its first piece.
  Completer<void>? ownHold;

  @override
  Stream<AssistantEvent> assistantOwnSend(String? threadId, String text, String lang) async* {
    if (ownFailure != null) throw ownFailure!;
    tallyCalls.add(('own', text));
    final turn = await assistantTurn(threadId, text, lang);
    yield AssistantEvent(kind: 'turn', text: '', turn: turn);
    if (turn.kind == 'crisis') return;
    for (final (i, p) in ['From ', 'your ', 'model.'].indexed) {
      yield AssistantEvent(kind: 'piece', text: p);
      if (i == 0 && ownHold != null) await ownHold!.future;
    }
    final reply = await assistantAnswer(turn.threadId!, turn.messageId!, 'From your model.');
    yield AssistantEvent(kind: 'done', text: '', reply: reply);
  }

  @override
  Future<String> assistantTakeBack(String threadId, String messageId) async {
    final lines = localThreads[threadId]!;
    final words = lines.removeLast().$2;
    if (lines.isEmpty) localThreads.remove(threadId);
    takenBack.add(words);
    return words;
  }

  @override
  Future<void> forgetAssistantThread(String threadId) async => localThreads.remove(threadId);

  /// A local Tally's proposals, by thread.
  final localProposals = <String, List<LocalProposal>>{};
  final settled = <(String, int, bool)>[];

  @override
  Future<List<LocalProposal>> assistantProposals(String threadId) async =>
      List.of(localProposals[threadId] ?? const []);

  @override
  Future<void> settleAssistantProposal(String messageId, int index, bool keep) async {
    settled.add((messageId, index, keep));
    for (final list in localProposals.values) {
      for (final (i, p) in list.indexed) {
        if (p.messageId == messageId && p.index == index) {
          list[i] = LocalProposal(
            messageId: p.messageId,
            index: p.index,
            kind: p.kind,
            value: p.value,
            state: keep ? 'kept' : 'dismissed',
          );
        }
      }
    }
  }

  /// Emails a sign-in link was asked for, and a failure to throw instead.
  final linksSent = <String>[];
  Failure? requestFailure;
  @override
  Future<void> verifyCode(String email, String code) async {
    codesTried.add((email, code));
    if (codeFailure != null) throw codeFailure!;
    this.email = 'm@example.ca';
  }

  /// Codes tried, and a refusal to throw instead of signing in.
  final codesTried = <(String, String)>[];
  Failure? codeFailure;
  @override
  Future<void> acceptLink(String url) async {
    linksAccepted.add(url);
    if (acceptFailure != null) throw acceptFailure!;
    email = 'm@example.ca';
  }

  /// Links handed to the core, and a refusal to throw instead of signing in.
  final linksAccepted = <String>[];
  Failure? acceptFailure;
  @override
  Future<void> signOut() async => email = null;
  @override
  Future<String> recordCash(String accountId, CashMove kind, String amount, String? note) async =>
      'op-new';

  /// Row-write refusals tests can plant.
  final rowWrites = <RejectedRowWrite>[];
  final dismissedRowWrites = <PlatformInt64>[];

  @override
  Future<void> dismissRejected(String opId) async {}
  @override
  Future<List<RejectedRowWrite>> rejectedRowWrites() async => rowWrites;
  @override
  Future<void> dismissRejectedRowWrite(PlatformInt64 seq) async {
    dismissedRowWrites.add(seq);
    rowWrites.removeWhere((r) => r.seq == seq);
  }

  @override
  Future<String?> lastSyncAt() async => null;
  @override
  Future<void> sync() async {
    syncs++;
    if (syncFailure != null) throw syncFailure!;
  }

  /// Thrown by [sync] while set.
  Failure? syncFailure;

  // Memories: one from Tally, one typed by the holder, one draft Tally
  // proposed, and one due for "still true?".
  final List<Memory> memoryList = [
    _memory('m1', 'Keeps three months of expenses in cash', source: 'model_proposed'),
    _memory('m2', 'Prefers dividend payers', kind: 'preference', subject: 'VDY'),
    _memory('d1', 'Wants to retire at 60', source: 'model_proposed', confirmed: false),
    _memory('r1', 'Rebalances every January', kind: 'plan', review: '2020-01-01T00:00:00Z'),
  ];
  Failure? memoryFailure;
  bool consentRevoked = false;

  static Memory _memory(
    String id,
    String text, {
    String kind = 'fact',
    String source = 'member_entered',
    bool confirmed = true,
    String? subject,
    String? review,
    bool deviceOnly = false,
  }) => Memory(
    id: id,
    kind: kind,
    subjectKind: subject == null ? null : 'symbol',
    subjectRef: subject,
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

  Memory _with(Memory m, {String? text, String? kind, bool? read, bool? device, bool? ok}) =>
      Memory(
        id: m.id,
        kind: kind ?? m.kind,
        subjectKind: m.subjectKind,
        subjectRef: m.subjectRef,
        text: text ?? m.text,
        source: m.source,
        deviceOnly: device ?? m.deviceOnly,
        assistantMayRead: read ?? m.assistantMayRead,
        confirmed: ok ?? m.confirmed,
        reviewAt: m.reviewAt,
        createdAt: m.createdAt,
        pendingSync: true,
        syncState: 'pending',
      );

  void _check() {
    if (memoryFailure != null) throw memoryFailure!;
  }

  @override
  Future<List<Memory>> memories() async => List.of(memoryList);
  @override
  Future<List<Memory>> memoriesDueForReview() async =>
      memoryList.where((m) => m.confirmed && m.reviewAt != null).toList();
  @override
  Future<String> remember(NewMemory memory) async {
    _check();
    final m = Memory(
      id: 'new${memoryList.length}',
      kind: memory.kind,
      text: memory.text.trim(),
      source: memory.imported ? 'imported' : 'member_entered',
      deviceOnly: memory.deviceOnly,
      assistantMayRead: memory.assistantMayRead && !memory.deviceOnly && !memory.imported,
      confirmed: true,
      createdAt: '2026-11-10T12:00:00Z',
      pendingSync: !memory.deviceOnly,
      syncState: memory.deviceOnly ? 'synced' : 'pending',
    );
    memoryList.insert(0, m);
    return m.id;
  }

  @override
  Future<void> editMemory(String id, String text, String kind) async {
    _check();
    final i = _find(id);
    memoryList[i] = _with(memoryList[i], text: text.trim(), kind: kind);
  }

  @override
  Future<void> confirmMemory(String id) async {
    final i = _find(id);
    memoryList[i] = _with(memoryList[i], ok: true, read: true);
  }

  @override
  Future<void> declineMemory(String id) async => memoryList.removeAt(_find(id));
  @override
  Future<void> setMemoryConsent(String id, bool allow) async {
    final i = _find(id);
    memoryList[i] = _with(memoryList[i], read: allow);
  }

  @override
  Future<void> retryMemorySync(String id) async {
    final i = _find(id);
    memoryList[i] = _with(memoryList[i], read: memoryList[i].assistantMayRead);
  }

  @override
  Future<String> carryText(String id) async {
    final m = memoryList[_find(id)];
    if (!m.confirmed || m.deviceOnly) {
      throw const Failure(kind: FailureKind.invalidMemory, code: 'invalid_memory');
    }
    return m.text;
  }

  @override
  Future<String> keepCarried(String text, String kind, {required bool deviceOnly}) {
    final t = carriedText(text);
    if (t == null) {
      throw const Failure(kind: FailureKind.invalidMemory, code: 'invalid_memory');
    }
    return remember(
      NewMemory(
        text: t,
        kind: kind,
        deviceOnly: deviceOnly,
        assistantMayRead: false,
        imported: true,
      ),
    );
  }

  @override
  String? carriedText(String raw) {
    final t = raw.replaceAll('\r\n', '\n').trim();
    return t.isEmpty ? null : t;
  }

  @override
  Future<void> revokeAllMemoryConsent() async {
    consentRevoked = true;
    for (var i = 0; i < memoryList.length; i++) {
      memoryList[i] = _with(memoryList[i], read: false);
    }
  }

  @override
  Future<String> setMemoryDeviceOnly(String id, bool deviceOnly) async {
    final i = _find(id);
    memoryList[i] = _with(memoryList[i], device: deviceOnly, read: false);
    return id;
  }

  @override
  Future<void> forgetMemory(String id) async => memoryList.removeAt(_find(id));
  @override
  Future<void> answerMemoryReview(String id, bool stillTrue) async {
    final i = _find(id);
    if (!stillTrue) {
      memoryList.removeAt(i);
      return;
    }
    final m = memoryList[i];
    memoryList[i] = Memory(
      id: m.id,
      kind: m.kind,
      text: m.text,
      source: m.source,
      deviceOnly: m.deviceOnly,
      assistantMayRead: m.assistantMayRead,
      confirmed: true,
      reviewAt: null,
      createdAt: m.createdAt,
      pendingSync: true,
      syncState: 'pending',
    );
  }

  // Steadying: the core's rules (steady.rs), mirrored so screens can be
  // driven; the rules themselves are tested in Rust.
  final feelings = <String, String>{};
  final shownDays = <String>{};
  bool checkinOn = true;
  bool hideAmounts = false;

  Steady _steady(String day) {
    final f = feelings[day];
    final shown = shownDays.contains(day);
    return Steady(
      day: day,
      feeling: f,
      ask: checkinOn && f == null,
      amountsHidden: (hideAmounts || f == 'anxious') && !shown,
      amountsShownToday: shown,
      checkinOn: checkinOn,
      hideAmounts: hideAmounts,
    );
  }

  @override
  Future<Steady> steady(String day) async => _steady(day);
  @override
  Future<Steady> setMoneyFeeling(String day, String feeling) async {
    feelings[day] = feeling;
    return _steady(day);
  }

  @override
  Future<Steady> showAmountsToday(String day) async {
    shownDays.add(day);
    return _steady(day);
  }

  @override
  Future<void> setSteadySettings({required bool checkinOn, required bool hideAmounts}) async {
    this.checkinOn = checkinOn;
    this.hideAmounts = hideAmounts;
  }

  @override
  Future<void> forgetMoneyFeelings() async {
    feelings.clear();
    shownDays.clear();
  }

  // The portfolio: what the core returns after a sync (portfolio.rs). The
  // numbers are the core's preview book's, computed there.

  /// Nothing read from the server yet (before the first sync).
  bool portfolioRead = true;

  /// The server has no daily value yet.
  bool noDailyValues = false;

  /// An exchange rate is missing, so there is no total.
  bool noRate = false;

  List<OvernightItem> overnightItems = const [
    OvernightItem(id: 'i1', text: 'XEQT.TO did most of the lifting this week.'),
  ];

  /// Extra holdings a scan-structure test adds; the usual fake stays small.
  List<Holding> extraHoldings = const [];

  static const _up = ValueChange(direction: 'up', pct: '0.2');

  @override
  Future<Portfolio> portfolio() async => Portfolio(
    baseCurrency: 'CAD',
    total: noRate ? null : '11628.00',
    holdingsValue: noRate ? null : '10378.00',
    cash: '1250.00',
    paid: noRate ? null : '9800.00',
    vsPaid: noRate ? null : const ValueChange(direction: 'up', pct: '5.9'),
    holdings: [
      Holding(
        id: 'h2',
        accountId: 'a2',
        accountName: 'TFSA',
        symbol: 'VTI',
        name: 'VTI',
        assetClass: 'etf',
        quantity: '10',
        value: noRate ? null : '3710.00',
        cost: noRate ? null : '3360.00',
        gain: noRate ? null : '350.00',
        gainChange: noRate ? null : const ValueChange(direction: 'up', pct: '10.4'),
        sharePct: noRate ? null : '31.9',
        priceSource: 'avg_cost',
      ),
      const Holding(
        id: 'h1',
        accountId: 'a2',
        accountName: 'TFSA',
        symbol: 'XEQT.TO',
        name: 'iShares Core Equity ETF Portfolio',
        assetClass: 'etf',
        quantity: '120',
        value: '3744.00',
        cost: '3420.00',
        gain: '324.00',
        gainChange: ValueChange(direction: 'up', pct: '9.5'),
        sharePct: '32.2',
        targetPct: '40',
        priceSource: 'snapshot',
      ),
      ...extraHoldings,
    ],
    unpriced: const ['VTI'],
    unconverted: noRate ? const ['USD'] : const [],
    pricesAt: '2026-11-20T07:45:00Z',
    readAt: portfolioRead ? '2026-11-20T08:00:00Z' : null,
  );

  /// Tests can empty this to stand in for the external tier.
  bool withCalls = true;
  bool withCalibrationReport = true;
  String? calibrationReportJsonOverride;
  List<String> callMissing = const [];

  String get _calibrationReportJson => jsonEncode({
    'asOf': '2026-12-16',
    'reportVersion': 'expectation_calibration_report_v1',
    'generatedAt': '2026-12-16T12:00:00Z',
    'report': {
      'reportVersion': 'expectation_calibration_report_v1',
      'generatedAt': '2026-12-16T12:00:00Z',
      'activation': 'research_only',
      'snapshotCount': 12,
      'outcomeCount': 8,
      'matchedOutcomeCount': 7,
      'unmatchedOutcomeCount': 1,
      'coverage': [
        {
          'model': 'shallow',
          'modelVersion': 'shallow_expectation_v1',
          'snapshotCount': 12,
          'assessedCount': 8,
          'coveragePct': 66.67,
          'unassessedCount': 4,
        },
        {
          'model': 'deep_gap',
          'modelVersion': 'deep_gap_shadow_v2',
          'snapshotCount': 12,
          'assessedCount': 5,
          'coveragePct': 41.67,
          'unassessedCount': 7,
        },
        {
          'model': 'reit_distribution',
          'modelVersion': 'reit_distribution_shadow_v1',
          'snapshotCount': 12,
          'assessedCount': 2,
          'coveragePct': 16.67,
          'unassessedCount': 10,
        },
      ],
      'buckets': [
        {
          'model': 'deep_gap',
          'modelVersion': 'deep_gap_shadow_v2',
          'horizonMonths': 3,
          'expectationGap': 'fragile',
          'confidence': 'low',
          'count': 2,
          'uniqueSymbolCount': 2,
          'benchmarkedCount': 2,
          'meanSymbolReturnPct': -1.5,
          'meanBenchmarkReturnPct': 1.7,
          'meanExcessVsBenchmarkPct': -3.2,
          'fxAdjustedCount': 2,
          'meanFxAdjustedSymbolReturnPct': -1.8,
          'meanFxAdjustedExcessVsBenchmarkPct': -3.5,
        },
        {
          'model': 'shallow',
          'modelVersion': 'shallow_expectation_v1',
          'horizonMonths': 1,
          'expectationGap': 'favorable',
          'confidence': 'unscored',
          'count': 3,
          'uniqueSymbolCount': 3,
          'benchmarkedCount': 3,
          'meanSymbolReturnPct': 4.2,
          'meanBenchmarkReturnPct': 1.1,
          'meanExcessVsBenchmarkPct': 3.1,
          'fxAdjustedCount': 3,
          'meanFxAdjustedSymbolReturnPct': 4,
          'meanFxAdjustedExcessVsBenchmarkPct': 2.9,
        },
      ],
      'limitations': [
        'research_only_not_activation',
        'low_counts_are_not_statistically_significant',
        'survivorship_corporate_actions_and_costs_unmodeled',
        'fx_adjusted_returns_missing_when_dated_fx_missing',
        'deep_gap_uses_uncalibrated_cash_flow_conversion',
        'shallow_gap_confidence_is_unscored',
        'shape_models_have_no_gap_bucket',
      ],
    },
  });

  @override
  Future<InvestCalls> investCalls() async => InvestCalls(
    current: withCalls
        ? [
            InvestCall(
              id: 'call-1',
              symbol: 'XEQT.TO',
              assetClass: 'etf',
              stance: 'hold',
              reasons: [CallReason(code: 'over_market_cap', value: '33.2', limit: '30')],
              entry: [],
              exit: CallExit(
                trailingLine: '29.00',
                reviewDate: '2026-12-15',
                letRun: false,
                tax: CallTaxEstimate(
                  quantity: '10',
                  estimatedGainBase: '-140.00',
                  baseCurrency: 'CAD',
                  estimatedGainListing: '-100.00',
                  superficialLossStart: '2026-11-01',
                  superficialLossEnd: '2026-12-31',
                  listingCurrency: 'CAD',
                ),
              ),
              size: CallSize(bound: 'cost_cap', tier: 't1'),
              placement: CallPlacement(
                listingCurrency: 'CAD',
                conversion: false,
                orderable: false,
                accountType: 'nonreg',
                rule: 'held',
              ),
              defaultsUsed: true,
              missing: callMissing,
              mark: '31.20',
              markAsOf: '2026-12-01',
              sleeve: 'core',
              benchmarkSymbol: 'XEQT.TO',
              benchmarkMark: '31.20',
              issuedAt: '2026-12-01T08:00:00Z',
            ),
          ]
        : const [],
    ideaThemes: const ['AI compute', 'semiconductors', 'infrastructure', 'crypto', 'emerging tech'],
    ideaThemesCustomized: false,
    scores: withCalls
        ? const [
            InvestCallScore(
              callId: 'call-0',
              horizonMonths: 1,
              symbol: 'XEQT.TO',
              assetClass: 'etf',
              stance: 'buy',
              reasons: ['entry_open'],
              sleeve: 'core',
              benchmarkSymbol: 'XEQT.TO',
              symbolReturnPct: '2.4',
              benchmarkReturnPct: '1.1',
              excessVsBenchmarkPct: '1.3',
              excessVsDoingNothingPct: '2.4',
              measuredAt: '2026-12-01T08:00:00Z',
            ),
          ]
        : const [],
    calibrationReportJson: !withCalls
        ? null
        : calibrationReportJsonOverride ?? (withCalibrationReport ? _calibrationReportJson : null),
    readAt: '2026-12-01T08:00:00Z',
  );

  @override
  Future<void> requestInvestIdeas() async {}

  @override
  Future<void> saveInvestIdeaThemes(List<String> themes) async {}

  @override
  Future<ValueTrend> valueTrend(int days) async {
    if (noDailyValues || !portfolioRead) {
      return const ValueTrend(points: [], indexSymbol: 'XEQT.TO');
    }
    return const ValueTrend(
      currency: 'CAD',
      latest: '11628.00',
      latestDay: '2026-11-20',
      sinceLast: _up,
      points: [
        TrendPoint(day: '2026-10-22', value: '11500.00'),
        TrendPoint(day: '2026-11-19', value: '11600.00'),
        TrendPoint(day: '2026-11-20', value: '11628.00'),
      ],
      over: ValueChange(direction: 'up', pct: '1.1'),
      index: ValueChange(direction: 'down', pct: '0.8'),
      indexSymbol: 'XEQT.TO',
    );
  }

  @override
  Future<List<OvernightItem>> overnight(String lang) async =>
      portfolioRead ? overnightItems : const [];

  // Check-ups: what the core returns after a sync (checkups.rs), and what
  // each write sent. SHOP.TO's deal-breaker waits for its first answer;
  // XEQT.TO is on track; VTI has no check-up.

  /// The answers sent (thesis, check, answer), in order.
  final answers = <(String, String, String)>[];

  /// Questions added (thesis, question, bucket).
  final added = <(String, String, String)>[];

  /// Questions removed (thesis, check, reason).
  final removed = <(String, String, String?)>[];

  /// Alert triage (id, status).
  final triaged = <(String, String)>[];

  /// Check-ups written (new or changed), and deleted.
  final savedCheckups = <CheckupInput>[];
  final deletedCheckups = <String>{};

  /// Business checks written with how they're measured (thesis, check,
  /// reason), in order.
  final savedChecks = <(String, CheckInput, String?)>[];

  /// Goals and topics as the "server" keeps them, and each write.
  final goals = <InvestGoal>[
    const InvestGoal(
      id: 'g1',
      title: 'Keep cash at 10%',
      metric: 'cash_pct',
      op: 'gte',
      target: '10',
      shown: 'on_track',
      observed: '11.8',
    ),
  ];
  final savedGoals = <GoalInput>[];
  final topics = <ScanTopic>[
    const ScanTopic(
      id: 's1',
      theme: 'currency',
      direction: 'headwind',
      symbols: ['VTI'],
      note: 'The Canadian dollar',
      lastReviewedAt: '2026-08-01T12:00:00Z',
    ),
  ];
  final savedTopics = <TopicInput>[];
  final reviewedTopics = <String>[];

  /// The holder's alert rules as the "server" keeps them: one the app can
  /// change, and one that drafts orders (the web's to change).
  final rules = <AlertRule>[
    const AlertRule(
      id: 'r1',
      name: 'Weight limit',
      enabled: true,
      cadence: 'daily',
      lastRunAt: '2026-11-20T07:45:00Z',
      lastRunStatus: 'ok',
      conditions: [
        RuleCondition(
          id: 'r1c1',
          metric: 'weight_pct',
          op: 'gt',
          value: '40',
          title: 'Over 40% of the portfolio',
        ),
      ],
      watchlist: true,
      symbols: [],
      editable: true,
    ),
    const AlertRule(
      id: 'r2',
      name: 'Trim winners',
      enabled: false,
      cadence: 'weekly',
      conditions: [],
      watchlist: true,
      symbols: [],
      editable: false,
    ),
  ];

  /// Every rule write, in order.
  final savedRules = <RuleInput>[];

  /// The next online write fails with this.
  Failure? onlineFailure;

  /// Removing a reached question needs a reason.
  bool reached = false;

  String _shopStatus = 'unscanned';

  Future<void> _online() async {
    final f = onlineFailure;
    if (f != null) {
      onlineFailure = null;
      throw f;
    }
  }

  @override
  Future<Checkups> checkups(String lang, String now) async {
    final fr = lang == 'fr';
    final answered = answers.any((a) => a.$2 == 'c1');
    final c1 = BusinessCheck(
      id: 'c1',
      bucket: 'break',
      question: fr
          ? 'Ses dirigeants prévoient-ils encore de la croissance?'
          : 'Do its managers still expect growth?',
      answer: answered ? answers.last.$3 : null,
      answeredAt: answered ? DateTime.now().toUtc().toIso8601String() : null,
      dueAt: answered ? '2027-02-19T12:00:00Z' : '2026-11-01T00:00:00Z',
      due: !answered,
      driverId: 'd1',
      metric: 'Revenue growth',
      operator_: '<',
      threshold: '15',
      unit: '%',
      persistence: '2_consecutive_quarters',
      source: 'earnings_release',
    );
    BusinessCheck measured(BusinessCheck k, CheckInput i) => BusinessCheck(
      id: k.id,
      bucket: i.bucket,
      question: i.question.trim(),
      label: i.label,
      answer: k.answer,
      answeredAt: k.answeredAt,
      firedAs: k.firedAs,
      dueAt: k.dueAt,
      due: k.due,
      driverId: i.driverId,
      metric: i.metric,
      operator_: i.operator_,
      threshold: i.threshold,
      unit: i.unit,
      persistence: i.persistence,
      source: i.source,
      ownLabel: i.label,
    );
    BusinessCheck withAnswer(BusinessCheck k) {
      String? answer;
      for (final a in answers) {
        if (a.$2 == k.id) answer = a.$3;
      }
      if (answer == null) return k;
      return BusinessCheck(
        id: k.id,
        bucket: k.bucket,
        question: k.question,
        label: k.label,
        answer: answer,
        answeredAt: DateTime.now().toUtc().toIso8601String(),
        firedAs: k.firedAs,
        dueAt: '2027-02-19T12:00:00Z',
        due: false,
        driverId: k.driverId,
        metric: k.metric,
        operator_: k.operator_,
        threshold: k.threshold,
        unit: k.unit,
        persistence: k.persistence,
        source: k.source,
        ownLabel: k.ownLabel,
      );
    }

    List<BusinessCheck> checksOf(String thesisId, List<BusinessCheck> base) {
      final out = List.of(base);
      var n = 0;
      for (final (t, i, _) in savedChecks) {
        if (t != thesisId) continue;
        final at = out.indexWhere((k) => k.id == i.id);
        if (at >= 0) {
          out[at] = measured(out[at], i);
        } else {
          out.add(
            measured(
              BusinessCheck(
                id: 'new-k${n++}',
                bucket: i.bucket,
                question: i.question,
                dueAt: '2026-11-20T00:00:00Z',
                due: true,
              ),
              i,
            ),
          );
        }
      }
      return out.where((k) => !removed.any((r) => r.$2 == k.id)).map(withAnswer).toList();
    }

    final shop = Checkup(
      id: 't1',
      assetClass: 'equity',
      symbol: 'SHOP.TO',
      thesis: fr ? 'Les marchands continuent de passer en ligne.' : 'Merchants keep moving online.',
      ownThesis: 'Merchants keep moving online.',
      intent: 'growth',
      shown: answered ? _shopStatus : 'awaiting',
      reason: CheckupReason(
        kind: answered ? 'none' : 'waiting',
        waiting: answered ? 0 : 1,
        healLeft: 0,
      ),
      checks: checksOf('t1', [
        c1,
        for (final (i, a) in added.indexed)
          BusinessCheck(
            id: 'n$i',
            bucket: a.$3,
            question: a.$2,
            dueAt: '2026-11-20T00:00:00Z',
            due: true,
          ),
      ]),
      held: true,
      archetype: 'priced_for_perfection',
      drivers: [
        CheckupDriver(
          id: 'd1',
          text: fr ? 'Les ventes croissent de plus de 20 % par an' : 'Sales grow over 20% a year',
          ownText: 'Sales grow over 20% a year',
          category: 'growth',
        ),
        CheckupDriver(
          id: 'd2',
          text: fr ? 'Les marges continuent de monter' : 'Margins keep rising',
          ownText: 'Margins keep rising',
          category: 'quality',
          checkpointDate: '2027-06-30',
        ),
      ],
      drawdownMin: 40,
      drawdownMax: 60,
      reviewKind: 'earnings',
      reviewDate: '2027-02-12',
      reviewFrom: 'market',
      reviewEstimate: true,
      notBettingOn: 'A takeover',
      findings: const [ThesisFinding(id: 'L2', error: false, count: 4)],
    );
    Checkup edited(Checkup c, [CheckupInput? written]) {
      final e = written ?? savedCheckups.where((x) => x.id == c.id).lastOrNull;
      if (e == null) return c;
      final f = findingsOf(e, c.checks);
      return Checkup(
        id: c.id,
        assetClass: c.assetClass,
        symbol: c.symbol,
        thesis: e.thesis.trim(),
        ownThesis: e.thesis.trim(),
        intent: e.intent,
        shown: f.any((x) => x.error) && c.reason.kind == 'none' ? 'not_ready' : c.shown,
        reason: c.reason,
        decideBy: c.decideBy,
        checks: c.checks,
        held: c.held,
        lastEvaluatedAt: c.lastEvaluatedAt,
        archetype: e.archetype,
        drivers: [
          for (final (i, d) in e.drivers.indexed)
            CheckupDriver(
              id: d.id ?? '${c.id}-d$i',
              text: d.text.trim(),
              ownText: d.text.trim(),
              category: d.category,
              checkpointDate: d.checkpointDate,
            ),
        ],
        drawdownMin: int.tryParse(e.drawdownMin ?? ''),
        drawdownMax: int.tryParse(e.drawdownMax ?? ''),
        reviewKind: e.reviewKind,
        reviewDate: e.reviewDate,
        reviewFrom: e.reviewDate == null ? null : 'holder',
        reviewEstimate: false,
        notBettingOn: e.notBettingOn,
        findings: f,
      );
    }

    final fresh = [
      for (final (i, c) in savedCheckups.where((c) => c.id == null).indexed)
        edited(
          Checkup(
            id: 'new-t$i',
            assetClass: c.assetClass,
            symbol: c.symbol.trim().toUpperCase(),
            thesis: '',
            ownThesis: '',
            intent: c.intent,
            shown: 'unscanned',
            reason: const CheckupReason(kind: 'none', waiting: 0, healLeft: 0),
            checks: checksOf('new-t$i', const []),
            held: c.symbol.trim().toUpperCase() == 'VTI',
            drivers: const [],
            reviewEstimate: false,
            findings: const [],
          ),
          c,
        ),
    ];
    final xeqt = Checkup(
      id: 't2',
      assetClass: 'etf',
      symbol: 'XEQT.TO',
      thesis: 'The whole world in one fund.',
      ownThesis: 'The whole world in one fund.',
      intent: 'core',
      shown: 'healthy',
      reason: const CheckupReason(kind: 'none', waiting: 0, healLeft: 0),
      checks: checksOf('t2', const []),
      held: true,
      lastEvaluatedAt: '2026-11-20T07:45:00Z',
      archetype: 'index',
      drivers: const [
        CheckupDriver(
          id: 'x1',
          text: 'Companies around the world keep growing',
          ownText: 'Companies around the world keep growing',
          category: 'external',
        ),
        CheckupDriver(
          id: 'x2',
          text: 'Fees stay low',
          ownText: 'Fees stay low',
          category: 'durability',
        ),
      ],
      drawdownMin: 20,
      drawdownMax: 35,
      reviewKind: 'date',
      reviewDate: '2027-01-15',
      reviewFrom: 'holder',
      reviewEstimate: false,
      notBettingOn: 'Any one country',
      findings: const [],
    );
    final all = [
      shop,
      xeqt,
      ...fresh,
    ].map((c) => edited(c)).where((c) => !deletedCheckups.contains(c.id)).toList();
    String stateOf(String symbol, String fallback) =>
        all.where((c) => c.symbol == symbol).firstOrNull?.shown ?? fallback;
    return Checkups(
      checkups: all,
      goals: List.of(goals),
      topics: List.of(topics),
      alerts: [
        if (twinAlerts) ...[
          InvestAlert(
            id: 'al2',
            symbol: 'ETH',
            text: "ETH — My gain or loss since I bought is below -20.0%. Today it's -26.8%.",
            status: 'new',
            createdAt: '2026-11-21T07:45:00Z',
          ),
          InvestAlert(
            id: 'al3',
            symbol: 'SOL',
            text: "SOL — My gain or loss since I bought is below -20.0%. Today it's -30.2%.",
            status: 'new',
            createdAt: '2026-11-21T07:45:00Z',
          ),
        ],
        if (!triaged.any((t) => t.$1 == 'al1' && t.$2 == 'dismissed'))
          InvestAlert(
            id: 'al1',
            symbol: 'VTI',
            text: fr ? 'VTI dépasse votre limite de poids' : 'VTI is above your weight limit',
            status: triaged.any((t) => t.$1 == 'al1') ? 'acknowledged' : 'new',
            createdAt: '2026-11-20T07:45:00Z',
          ),
      ],
      rules: List.of(rules),
      held: [
        if (!answered || _shopStatus != 'healthy')
          HeldState(
            symbol: 'SHOP.TO',
            assetClass: 'equity',
            state: answered ? _shopStatus : 'awaiting',
            checkupId: 't1',
          ),
        HeldState(
          symbol: 'VTI',
          assetClass: 'etf',
          state: stateOf('VTI', 'unscanned'),
          checkupId: fresh.where((c) => c.symbol == 'VTI').firstOrNull?.id,
        ),
        const HeldState(symbol: 'XEQT.TO', assetClass: 'etf', state: 'healthy', checkupId: 't2'),
        if (answered && _shopStatus == 'healthy')
          const HeldState(
            symbol: 'SHOP.TO',
            assetClass: 'equity',
            state: 'healthy',
            checkupId: 't1',
          ),
      ],
      waiting: answered ? 0 : 1,
      readAt: '2026-11-20T08:00:00Z',
    );
  }

  /// What a written check-up still needs, as the core's lint would say
  /// (a few of its rules).
  static List<ThesisFinding> findingsOf(CheckupInput c, List<BusinessCheck> checks) {
    final words = c.thesis.trim().split(RegExp(r'\s+')).where((w) => w.isNotEmpty).length;
    return [
      if (c.archetype == null) const ThesisFinding(id: 'L1', error: true),
      if (words < 60 || words > 120) ThesisFinding(id: 'L2', error: false, count: words),
      if (c.drivers.length < 2) ThesisFinding(id: 'L3', error: true, count: c.drivers.length),
      if (c.drawdownMin == null) const ThesisFinding(id: 'L8', error: true),
      if ((c.notBettingOn ?? '').trim().isEmpty) const ThesisFinding(id: 'L13', error: true),
      if (c.reviewDate == null && c.reviewKind != 'earnings')
        const ThesisFinding(id: 'L18', error: false),
    ];
  }

  @override
  Future<String> answerCheck(String thesisId, String checkId, String answer) async {
    await _online();
    answers.add((thesisId, checkId, answer));
    _shopStatus = answer == 'no' ? 'broken' : 'healthy';
    return _shopStatus;
  }

  @override
  Future<void> addCheck(String thesisId, String question, String bucket) async {
    await _online();
    added.add((thesisId, question, bucket));
  }

  @override
  Future<void> removeCheck(String thesisId, String checkId, String? reason) async {
    await _online();
    if (reached && reason == null) {
      throw const Failure(kind: FailureKind.rejected, code: 'rewrite_reason_required');
    }
    removed.add((thesisId, checkId, reason));
  }

  @override
  Future<void> setAlertStatus(String id, String status) async {
    await _online();
    triaged.add((id, status));
  }

  @override
  Future<String> saveCheckup(CheckupInput checkup) async {
    await _online();
    // SHOP.TO off track: changing it is a rewrite, and needs a reason.
    if (checkup.id == 't1' && _shopStatus == 'broken' && checkup.reason == null) {
      throw const Failure(kind: FailureKind.rejected, code: 'rewrite_reason_required');
    }
    final symbol = checkup.symbol.trim().toUpperCase();
    if (checkup.id == null && const ['SHOP.TO', 'XEQT.TO'].contains(symbol)) {
      throw const Failure(kind: FailureKind.rejected, code: 'checkup_exists');
    }
    savedCheckups.add(checkup);
    return checkup.id ?? 'new-t${savedCheckups.where((c) => c.id == null).length - 1}';
  }

  @override
  Future<void> deleteCheckup(String id) async {
    await _online();
    deletedCheckups.add(id);
  }

  @override
  Future<void> saveRule(RuleInput rule) async {
    await _online();
    savedRules.add(rule);
    final i = rules.indexWhere((r) => r.id == rule.id);
    final saved = AlertRule(
      id: rule.id ?? 'new-r${savedRules.length}',
      name: rule.name.trim(),
      enabled: rule.enabled,
      cadence: rule.cadence,
      conditions: [
        for (final (n, c) in rule.conditions.indexed)
          RuleCondition(
            id: c.id ?? 'new-c$n',
            metric: c.metric,
            op: c.op,
            value: c.value,
            value2: c.value2,
            title: c.title,
          ),
      ],
      watchlist: rule.watchlist,
      symbols: [for (final s in rule.symbols) s.trim().toUpperCase()],
      editable: true,
    );
    if (i < 0) {
      rules.add(saved);
    } else {
      rules[i] = saved;
    }
  }

  @override
  Future<void> setRuleEnabled(String id, bool enabled) async {
    await _online();
    final i = rules.indexWhere((r) => r.id == id);
    final r = rules[i];
    rules[i] = AlertRule(
      id: r.id,
      name: r.name,
      enabled: enabled,
      cadence: r.cadence,
      lastRunAt: r.lastRunAt,
      lastRunStatus: r.lastRunStatus,
      conditions: r.conditions,
      watchlist: r.watchlist,
      symbols: r.symbols,
      editable: r.editable,
    );
  }

  @override
  Future<void> deleteRule(String id) async {
    await _online();
    rules.removeWhere((r) => r.id == id);
  }

  @override
  Future<void> saveCheck(String thesisId, CheckInput check, String? reason) async {
    await _online();
    // A reached one loosened is a rewrite, and needs a reason.
    if (reached && check.id == 'c1' && reason == null) {
      throw const Failure(kind: FailureKind.rejected, code: 'rewrite_reason_required');
    }
    if ((check.metric ?? '').length > 120) {
      throw const Failure(kind: FailureKind.rejected, code: 'check_metric');
    }
    savedChecks.add((thesisId, check, reason));
  }

  @override
  Future<List<CheckupHistoryEntry>> checkupHistory(String thesisId, String lang, String now) async {
    historyAsked.add((thesisId, lang));
    if (thesisId != 't1') return const [];
    final fr = lang == 'fr';
    return [
      CheckupHistoryEntry(
        id: 'e4',
        kind: 'answered',
        createdAt: '2026-11-20T12:00:00Z',
        saves: 1,
        fields: const [],
        answer: 'yes',
        question: fr
            ? 'Ses dirigeants prévoient-ils encore de la croissance?'
            : 'Do its managers still expect growth?',
        diffs: const [],
        marked: true,
      ),
      CheckupHistoryEntry(
        id: 'e3',
        kind: 'edited',
        createdAt: '2026-11-20T09:30:00Z',
        saves: 2,
        fields: const ['checks'],
        diffs: [
          CheckupHistoryDiff(
            field: 'checks',
            added: [fr ? 'Croissance des ventes sous 15 %' : 'Revenue growth below 15%'],
            removed: const [],
            changed: const [],
          ),
        ],
        marked: false,
      ),
      const CheckupHistoryEntry(
        id: 'e2',
        kind: 'evaluated',
        createdAt: '2026-11-02T07:45:00Z',
        saves: 1,
        fields: [],
        statusFrom: 'unscanned',
        statusTo: 'healthy',
        diffs: [],
        marked: true,
      ),
      const CheckupHistoryEntry(
        id: 'e1',
        kind: 'filed',
        createdAt: '2026-11-01T15:00:00Z',
        saves: 1,
        fields: [],
        intent: 'growth',
        diffs: [],
        marked: false,
      ),
    ];
  }

  /// Each history asked for (thesis, language).
  final historyAsked = <(String, String)>[];

  @override
  Future<List<ThesisArchetype>> thesisArchetypes() async => const [
    ThesisArchetype(archetype: 'compounder', minPct: 20, maxPct: 35, role: 'core'),
    ThesisArchetype(archetype: 'cyclical', minPct: 30, maxPct: 50, role: 'growth'),
    ThesisArchetype(archetype: 'priced_for_perfection', minPct: 40, maxPct: 60, role: 'growth'),
    ThesisArchetype(archetype: 'milestone', minPct: 50, maxPct: 80, role: 'speculative'),
    ThesisArchetype(archetype: 'cash_option', minPct: 50, maxPct: 80, role: 'speculative'),
    ThesisArchetype(archetype: 'crypto_network', minPct: 60, maxPct: 85, role: 'speculative'),
    ThesisArchetype(archetype: 'index', minPct: 20, maxPct: 35, role: 'core'),
  ];

  @override
  Future<String> saveGoal(GoalInput goal) async {
    await _online();
    if (double.tryParse(goal.target.trim()) == null) {
      throw const Failure(kind: FailureKind.rejected, code: 'goal_target');
    }
    savedGoals.add(goal);
    final id = goal.id ?? 'new-g${savedGoals.length}';
    final saved = InvestGoal(
      id: id,
      title: goal.title.trim(),
      metric: goal.metric,
      op: goal.op,
      target: goal.target.trim(),
      deadline: goal.deadline,
      shown: 'unscanned',
    );
    final i = goals.indexWhere((g) => g.id == id);
    if (i < 0) {
      goals.add(saved);
    } else {
      goals[i] = saved;
    }
    return id;
  }

  @override
  Future<void> deleteGoal(String id) async {
    await _online();
    goals.removeWhere((g) => g.id == id);
  }

  @override
  Future<String> saveTopic(TopicInput topic) async {
    await _online();
    savedTopics.add(topic);
    final id = topic.id ?? 'new-s${savedTopics.length}';
    final saved = ScanTopic(
      id: id,
      theme: topic.theme,
      direction: topic.direction,
      symbols: [for (final s in topic.symbols) s.trim().toUpperCase()],
      note: topic.note?.trim(),
      lastReviewedAt: '2026-11-20T12:00:00Z',
    );
    final i = topics.indexWhere((t) => t.id == id);
    if (i < 0) {
      topics.add(saved);
    } else {
      topics[i] = saved;
    }
    return id;
  }

  @override
  Future<void> reviewTopic(String id) async {
    await _online();
    reviewedTopics.add(id);
    final i = topics.indexWhere((t) => t.id == id);
    final t = topics[i];
    topics[i] = ScanTopic(
      id: t.id,
      theme: t.theme,
      direction: t.direction,
      symbols: t.symbols,
      note: t.note,
      lastReviewedAt: '2026-11-20T12:00:00Z',
    );
  }

  @override
  Future<void> deleteTopic(String id) async {
    await _online();
    topics.removeWhere((t) => t.id == id);
  }

  // ── trades ───────────────────────────────────────────────────────────

  /// The trades the "server" holds, newest first.
  final orders = <Trade>[
    _trade('o1', 'XEQT.TO', 'iShares Core Equity ETF Portfolio', 'draft', origin: 'alert'),
    _trade('o2', 'VTI', 'VTI', 'queued', side: 'sell', quantity: '2'),
    _trade(
      'o3',
      'XEQT.TO',
      'iShares Core Equity ETF Portfolio',
      'executed',
      fills: const [TradeFill(quantity: '5', price: '30.10', filledAt: '2026-11-02T15:30:00Z')],
    ),
  ];

  /// What "I made this trade" answers next, in order (then `done`).
  final outcomes = <TradeOutcome>[];

  /// Every trades call (what, and its argument).
  final tradeCalls = <(String, Object?)>[];

  final watched = <WatchItem>[
    const WatchItem(
      id: 'w1',
      symbol: 'VFV.TO',
      name: 'Vanguard S&P 500 Index ETF',
      assetClass: 'etf',
      price: '140.20',
      currency: 'CAD',
      held: false,
    ),
  ];

  final contributions = <Recurring>[
    const Recurring(
      id: 'rc1',
      accountId: 'a2',
      accountName: 'TFSA',
      amount: '250.00',
      currency: 'CAD',
      cadence: 'monthly',
      nextRunOn: '2026-12-15',
      enabled: true,
    ),
  ];

  final kept = <Scenario>[];

  static Trade _trade(
    String id,
    String symbol,
    String name,
    String status, {
    String side = 'buy',
    String quantity = '10',
    String origin = 'you',
    List<TradeFill> fills = const [],
    String? coolingUntil,
    bool cooling = false,
    String? reason,
  }) => Trade(
    id: id,
    accountId: 'a2',
    accountName: 'TFSA',
    symbol: symbol,
    name: name,
    assetClass: 'etf',
    side: side,
    quantity: quantity,
    mode: 'live',
    orderType: 'market',
    requestedPrice: '31.20',
    status: status,
    stage: switch (status) {
      'draft' => 'waiting',
      'queued' => 'approved',
      'executed' => 'done',
      _ => 'closed',
    },
    createdAt: '2026-11-19T14:00:00Z',
    endsSoon: false,
    currency: 'CAD',
    origin: origin,
    strategyName: origin == 'alert' ? 'Big daily drop' : null,
    coolingUntil: coolingUntil,
    cooling: cooling,
    reason: reason,
    fills: fills,
    averagePrice: fills.isEmpty ? null : fills.first.price,
  );

  Trade _moved(Trade t, String status, {String? coolingUntil, String? reason}) => _trade(
    t.id,
    t.symbol,
    t.name,
    status,
    side: t.side,
    quantity: t.quantity,
    origin: t.origin,
    fills: t.fills,
    coolingUntil: coolingUntil ?? t.coolingUntil,
    cooling: coolingUntil != null || t.cooling,
    reason: reason ?? t.reason,
  );

  void _set(String id, Trade Function(Trade) change) {
    final i = orders.indexWhere((o) => o.id == id);
    orders[i] = change(orders[i]);
  }

  @override
  Future<Trades> trades(String now) async {
    List<Trade> stage(String s) => orders.where((o) => o.stage == s).toList();
    return Trades(
      waiting: stage('waiting'),
      approved: stage('approved'),
      done: stage('done'),
      closed: stage('closed'),
      endingSoon: 0,
      watchlist: List.of(watched),
      recurring: List.of(contributions),
      scenarios: List.of(kept),
      readAt: '2026-11-20T08:00:00Z',
    );
  }

  @override
  Future<String> draftTrade(NewTrade trade) async {
    await _online();
    tradeCalls.add(('draft', trade));
    final id = 'new${orders.length}';
    final symbol = trade.symbol.toUpperCase();
    orders.insert(
      0,
      _trade(id, symbol, symbol, 'draft', side: trade.side, quantity: trade.quantity),
    );
    return id;
  }

  @override
  Future<void> approveTrade(String id) async {
    await _online();
    tradeCalls.add(('approve', id));
    _set(id, (t) => _moved(t, 'queued'));
  }

  @override
  Future<void> cancelTrade(String id) async {
    await _online();
    tradeCalls.add(('cancel', id));
    _set(id, (t) => _moved(t, 'cancelled'));
  }

  @override
  Future<TradeOutcome> recordTrade(String id, RecordTrade record) async {
    await _online();
    tradeCalls.add(('record', record));
    final next = outcomes.isEmpty
        ? const TradeOutcome(
            kind: 'done',
            minWords: 20,
            words: [],
            breaks: [],
            glass: [],
            needs: [],
          )
        : outcomes.removeAt(0);
    if (next.kind == 'done') _set(id, (t) => _moved(t, 'executed'));
    if (next.kind == 'cooling') {
      _set(id, (t) => _moved(t, t.status, coolingUntil: next.coolingUntil, reason: record.reason));
    }
    return next;
  }

  @override
  Future<void> recordPastTrade(NewPastTrade trade) async {
    await _online();
    tradeCalls.add(('past', trade));
  }

  @override
  Future<void> recordDividend(String accountId, String symbol, String amount) async {
    await _online();
    tradeCalls.add(('dividend', (accountId, symbol, amount)));
  }

  @override
  Future<void> recordSplit(String accountId, String symbol, String ratio) async {
    await _online();
    tradeCalls.add(('split', (accountId, symbol, ratio)));
  }

  @override
  Future<void> watch(String symbol, String assetClass) async {
    await _online();
    tradeCalls.add(('watch', symbol));
    watched.add(
      WatchItem(
        id: 'w${watched.length + 1}',
        symbol: symbol.toUpperCase(),
        name: symbol.toUpperCase(),
        assetClass: assetClass,
        held: false,
      ),
    );
  }

  @override
  Future<void> unwatch(String id) async {
    await _online();
    tradeCalls.add(('unwatch', id));
    watched.removeWhere((w) => w.id == id);
  }

  @override
  Future<void> saveRecurring(RecurringInput recurring) async {
    await _online();
    tradeCalls.add(('recurring', recurring));
    final i = contributions.indexWhere((c) => c.id == recurring.id);
    final r = Recurring(
      id: recurring.id ?? 'rc${contributions.length + 1}',
      accountId: recurring.accountId,
      accountName: 'TFSA',
      amount: recurring.amount,
      currency: 'CAD',
      cadence: recurring.cadence,
      nextRunOn: recurring.nextRunOn ?? '2026-12-15',
      enabled: recurring.enabled,
    );
    if (i < 0) {
      contributions.add(r);
    } else {
      contributions[i] = r;
    }
  }

  @override
  Future<void> deleteRecurring(String id) async {
    await _online();
    tradeCalls.add(('stop', id));
    contributions.removeWhere((c) => c.id == id);
  }

  @override
  Future<Stress> stress(List<StressShock> shocks) async {
    tradeCalls.add(('stress', shocks.first.pct));
    return const Stress(
      baseCurrency: 'CAD',
      before: '11628.00',
      after: '9552.40',
      change: '-2075.60',
      changePct: '-17.8',
      legs: [
        StressLeg(
          symbol: 'XEQT.TO',
          name: 'iShares Core Equity ETF Portfolio',
          before: '3744.00',
          after: '2995.20',
          change: '-748.80',
        ),
      ],
    );
  }

  @override
  Future<void> saveScenario(String name, List<StressShock> shocks) async {
    await _online();
    tradeCalls.add(('scenario', name));
    kept.add(Scenario(id: 's${kept.length + 1}', name: name, shocks: shocks));
  }

  @override
  Future<void> deleteScenario(String id) async {
    await _online();
    tradeCalls.add(('forget', id));
    kept.removeWhere((s) => s.id == id);
  }

  String realizedZone = '';
  bool realizedFailsInvalid = false;

  @override
  Future<String> realizedCsv(String now, String zone) async {
    realizedZone = zone;
    if (realizedFailsInvalid) throw const Failure(kind: FailureKind.invalidMessage, code: '');
    return 'order_id,quantity,price,avg_cost_at_fill,realized_pnl,filled_at,currency\r\n';
  }

  @override
  int reasonWords(String text) => text.split(RegExp(r'\s+')).where((w) => w.isNotEmpty).length;

  // ── Tally ────────────────────────────────────────────────────────────

  final threads = <TallyThread>[
    const TallyThread(
      id: 'c1',
      title: 'How much of my portfolio is XEQT?',
      updatedAt: '2026-11-20T15:01:00Z',
      closed: false,
      onDevice: false,
    ),
  ];

  final chat = <String, List<TallyMessage>>{
    'c1': [
      _msg('m1', 'user', 'How much of my portfolio is XEQT?'),
      _msg('m2', 'assistant', 'XEQT is about 32% of your portfolio.', proposed: 1),
    ],
  };

  final inbox = <TallySuggestion>[
    const TallySuggestion(
      id: 's1',
      kind: 'goal',
      title: 'Keep XEQT near 40% of the portfolio',
      payload: '{}',
      createdAt: '2026-11-20T15:01:00Z',
    ),
  ];

  /// Every Tally call (what, and its argument).
  final tallyCalls = <(String, Object?)>[];

  static TallyMessage _msg(String id, String role, String text, {int proposed = 0}) => TallyMessage(
    id: id,
    role: role,
    text: text,
    proposed: proposed,
    warnings: const [],
    undone: false,
    canUndo: proposed > 0,
    crisis: false,
    createdAt: '2026-11-20T15:00:00Z',
  );

  @override
  Future<Tally> tally(String lang) async => Tally(
    threads: [
      for (final MapEntry(:key, :value) in localThreads.entries)
        TallyThread(
          id: key,
          title: value.first.$2,
          updatedAt: '2026-11-21T11:00:00Z',
          closed: false,
          onDevice: true,
        ),
      ...threads,
    ],
    suggestions: List.of(inbox),
    readAt: null,
  );

  @override
  Future<List<TallyMessage>> tallyMessages(String threadId, String lang) async {
    final local = localThreads[threadId];
    if (local != null) {
      return [for (final (i, (role, text)) in local.indexed) _msg('l$i', role, text)];
    }
    return List.of(chat[threadId] ?? const []);
  }

  @override
  Future<TallySent> tallySend(String? threadId, String text, String lang) async {
    // The core's crisis check, as the fake knows it: never sent.
    final lower = text.toLowerCase();
    if (lower.contains('kill myself') || lower.contains('mourir')) {
      return const TallySent(kind: 'crisis', others: false);
    }
    final local = threadId != null && localThreads.containsKey(threadId);
    if (brain == 'own' && (threadId == null || local)) {
      if (ownFailure != null) throw ownFailure!;
      tallyCalls.add(('own', text));
      final turn = await assistantTurn(threadId, text, lang);
      final reply = await assistantAnswer(turn.threadId!, turn.messageId!, 'From your model.');
      return TallySent(kind: 'reply', threadId: reply.threadId, others: false);
    }
    if (local) throw const Failure(kind: FailureKind.rejected, code: 'thread_on_device');
    await _online();
    tallyCalls.add(('send', text));
    final id = threadId ?? 'c${threads.length + 1}';
    if (!threads.any((t) => t.id == id)) {
      threads.insert(
        0,
        TallyThread(
          id: id,
          title: text,
          updatedAt: '2026-11-21T10:00:00Z',
          closed: false,
          onDevice: false,
        ),
      );
    }
    final list = chat.putIfAbsent(id, () => []);
    list
      ..add(_msg('u${list.length}', 'user', text))
      ..add(_msg('a${list.length}', 'assistant', 'Here is what I see.'));
    return TallySent(kind: 'reply', threadId: id, others: false);
  }

  @override
  Future<void> tallyReact(String threadId, String messageId, String event) async {
    await _online();
    tallyCalls.add(('react', event));
  }

  @override
  Future<void> tallyUndo(String threadId, String messageId) async {
    await _online();
    tallyCalls.add(('undo', messageId));
  }

  @override
  Future<void> acceptSuggestion(String id) async {
    await _online();
    tallyCalls.add(('accept', id));
    inbox.removeWhere((s) => s.id == id);
  }

  @override
  Future<void> dismissSuggestion(String id) async {
    await _online();
    tallyCalls.add(('dismiss', id));
    inbox.removeWhere((s) => s.id == id);
  }

  // ── the Charter ──────────────────────────────────────────────────────

  String charterState = 'in_policy';
  final charterCalls = <(String, Object?)>[];
  bool decisionAnswered = false;

  /// False: no Charter has ever been signed or drafted.
  bool hasCharter = true;

  /// The annual review is due (from thirty days before its day).
  bool reviewDue = false;

  @override
  Future<Charter> charter(String now) async => !hasCharter
      ? Charter(
          state: draftBody == null ? 'none' : 'draft',
          dropLines: const [],
          rules: const [],
          reviewDue: false,
          draftId: draftBody == null ? null : 'draft-1',
          needsReason: false,
          decisions: const [],
          due: 0,
          goals: const [],
        )
      : Charter(
          state: charterState,
          version: 1,
          signedAt: '2026-01-10T15:00:00Z',
          signedName: 'Sam',
          drawdownPct: charterState == 'stress' ? '17.3' : null,
          fired: charterState == 'stress'
              ? const DropLine(
                  drawdownPct: '15',
                  words: 'I read my check-ups before I sell anything.',
                )
              : null,
          dropLines: const [
            DropLine(drawdownPct: '15', words: 'I read my check-ups before I sell anything.'),
            DropLine(drawdownPct: '30', words: 'I keep my monthly contribution going.'),
          ],
          rules: const [
            CharterRule(
              key: 'position',
              subject: 'SHOP.TO',
              status: 'broken',
              now: '14.1',
              limit: '10',
              op: 'above',
            ),
          ],
          coolingOffHours: 48,
          annualReview: '2027-01-10',
          reviewDue: reviewDue,
          goals: const [
            CharterGoalRead(
              id: 'g1',
              name: 'House',
              status: 'drifting',
              fundedPct: '82',
              requiredPct: '5.4',
              basePct: '4.6',
            ),
          ],
          draftId: 'draft-2',
          needsReason: true,
          decisions: [
            CharterDecision(
              id: 'dec1',
              kind: 'override',
              what: 'buy 5 VTI',
              why: 'Adding ahead of plan.',
              expected: 'It holds its share.',
              checkAt: '2026-11-01',
              due: !decisionAnswered,
              outcome: decisionAnswered ? 'partly' : null,
              createdAt: '2026-08-03T15:00:00Z',
            ),
          ],
          due: decisionAnswered ? 0 : 1,
        );

  @override
  Future<void> signCharter(String draftId, String name, String? reason) async {
    await _online();
    charterCalls.add(('sign', (draftId, name, reason)));
  }

  @override
  Future<void> signCharterReview(
    String draftId,
    String name,
    String? reason,
    List<ReviewAnswer> answers,
  ) async {
    await _online();
    charterCalls.add(('review', (draftId, name, [for (final a in answers) (a.id, a.result)])));
    draftBody = null;
    reviewDue = false;
  }

  @override
  Future<void> confirmCharter(String id) async {
    await _online();
    charterCalls.add(('confirm', id));
  }

  @override
  Future<void> withdrawCharter(String id) async {
    await _online();
    charterCalls.add(('withdraw', id));
  }

  @override
  Future<void> answerDecision(String id, String outcome, String? note) async {
    await _online();
    charterCalls.add(('answer', (id, outcome, note)));
    decisionAnswered = true;
  }

  // ── headlines ────────────────────────────────────────────────────────
  // The core shapes every list (news.rs, tested in Rust); the fake hands
  // back fixed rows, honouring mutes, the paywall choice and a hard day.

  /// Today's rows, with the instrument each was filed under.
  List<(String, Headline)> headlineRows = [
    (
      'SHOP.TO',
      const Headline(
        id: 'n1',
        title: 'Shopify launches a new checkout for small merchants',
        url: 'https://news.example/n1',
        source: 'CBC',
        publishedAt: '2026-11-22T13:00:00Z',
        kind: 'event',
        symbol: 'SHOP.TO',
      ),
    ),
    (
      'XEQT.TO',
      const Headline(
        id: 'n2',
        title: 'Analyst notes on all-equity funds',
        url: 'https://news.example/n2',
        source: 'Globe',
        publishedAt: '2026-11-21T13:00:00Z',
        kind: 'view',
        symbol: 'XEQT.TO',
      ),
    ),
    (
      'SHOP.TO',
      const Headline(
        id: 'n3',
        title: 'Shopify shares jump 6% to a record high',
        url: 'https://news.example/n3',
        source: 'Bloomberg',
        publishedAt: '2026-11-22T12:00:00Z',
        kind: 'move',
        symbol: 'SHOP.TO',
      ),
    ),
  ];
  final mutedSources = <String>[];
  bool showPaywalled = false;
  String? newsReadAt = '2026-11-22T12:00:00Z';
  final newsCalls = <(String, Object?)>[];

  bool _walled(Headline h) => !showPaywalled && h.source == 'Bloomberg';

  @override
  Future<News> news(String symbol, String now, {required bool expanded}) async {
    newsCalls.add(('news', (symbol, expanded)));
    final day = now.length >= 10 ? now.substring(0, 10) : now;
    String? hidden;
    if (symbol.isEmpty && feelings[day] == 'anxious') hidden = 'anxious';
    if (symbol.isEmpty && hidden == null && charterState == 'stress') hidden = 'drop';
    final rows = [
      for (final (sym, h) in headlineRows)
        if ((symbol.isEmpty || sym == symbol) && !mutedSources.contains(h.source)) h,
    ];
    final shown = rows.where((h) => !_walled(h)).toList();
    final walled = rows.where(_walled).toList();
    final price = symbol.isEmpty ? <Headline>[] : shown.where((h) => h.kind == 'move').toList();
    final business = shown.where((h) => !price.contains(h)).toList();
    Headline bare(Headline h) => symbol.isEmpty
        ? h
        : Headline(
            id: h.id,
            title: h.title,
            url: h.url,
            source: h.source,
            publishedAt: h.publishedAt,
            kind: h.kind,
          );
    final days = <NewsDay>[];
    for (final h in business) {
      final d = h.publishedAt!.substring(0, 10);
      final when = d == day ? 'today' : 'yesterday';
      final i = days.indexWhere((x) => x.day == d);
      if (i < 0) {
        days.add(NewsDay(when: when, day: d, rows: [bare(h)]));
      } else {
        days[i] = NewsDay(when: when, day: d, rows: [...days[i].rows, bare(h)]);
      }
    }
    return News(
      scope: symbol.isEmpty ? 'owned' : 'holding',
      hidden: hidden,
      empty: hidden == null && rows.isEmpty,
      days: hidden == null ? days : const [],
      more: 0,
      canShowFewer: false,
      price: hidden == null ? price.map(bare).toList() : const [],
      noBusiness: hidden == null && business.isEmpty && price.isNotEmpty,
      paywalledHidden: hidden == null ? walled.length : 0,
      paywalledSources: hidden == null && walled.isNotEmpty ? const ['Bloomberg'] : const [],
      showPaywalled: showPaywalled,
      muted: hidden == null ? List.of(mutedSources) : const [],
      readAt: newsReadAt,
    );
  }

  @override
  Future<void> muteNewsSource(String source) async {
    await _online();
    newsCalls.add(('mute', source));
    if (!mutedSources.contains(source)) mutedSources.add(source);
  }

  @override
  Future<void> unmuteNewsSource(String source) async {
    await _online();
    newsCalls.add(('unmute', source));
    mutedSources.remove(source);
  }

  @override
  Future<void> setShowPaywalled(bool show) async {
    newsCalls.add(('paywalled', show));
    showPaywalled = show;
  }

  // ── writing the Charter ─────────────────────────────────────────────
  // The core's rules (charter_draft.rs, tested in Rust) are mirrored only
  // as far as the screens need: edits land by path, a few findings show.

  Map<String, dynamic>? draftBody;

  /// Shapes a new draft as the Charter in force would (a test's tests).
  void Function(Map<String, dynamic> body)? startDraftWith;

  /// The articles the draft changed from the Charter in force.
  List<String> draftChanged = const [];
  bool draftUnsent = false;
  bool draftConflicted = false;
  Failure? saveDraftFailure;
  final draftCalls = <(String, Object?)>[];

  static Map<String, dynamic> blankBody() => {
    'position': {
      'takeHomeMonthly': null,
      'essentialSpendMonthly': null,
      'otherIncomeMonthly': null,
      'emergencyCash': null,
      'emergencyFloorMonths': null,
      'netWorth': null,
      'employment': null,
      'debts': <Object>[],
      'debtRateThresholdPct': 8.0,
      'insurance': {'life': false, 'disability': false, 'criticalIllness': false},
      'dependants': 0.0,
    },
    'goals': <Object>[],
    'assumptions': {
      'rows': {
        'cash': {'low': 1.4, 'base': 2.4, 'high': 3.4},
        'fixedIncome': {'low': 2.4, 'base': 3.4, 'high': 4.4},
        'equity': {'low': 4.6, 'base': 6.6, 'high': 8.6},
      },
      'source': 'FP Canada',
      'date': '2026-11-22',
    },
    'rehearsal': {
      'date': null,
      'portfolioValue': null,
      'answers': <String, Object>{},
      'reason': '',
    },
    'accounts': [
      for (final t in ['tfsa', 'rrsp', 'fhsa', 'lira', 'nonreg'])
        {
          'type': t,
          'held': false,
          'job': '',
          'goalIds': <Object>[],
          'roomAvailable': null,
          'contributedThisYear': null,
          'foreignCost': null,
          't1135Reminder': false,
        },
    ],
    'placementOverrides': <Object>[],
    'allocation': {
      'sleeves': {
        'core': {
          'targetPct': 65.0,
          'band': {'type': 'abs', 'width': 5.0},
          'reason': '',
        },
        'conviction': {
          'targetPct': 25.0,
          'band': {'type': 'abs', 'width': 5.0},
          'reason': '',
        },
        'speculation': {
          'targetPct': 10.0,
          'band': {'type': 'rel', 'width': 25.0},
          'reason': '',
        },
      },
      'speculationAccounts': ['tfsa', 'nonreg'],
      'assetClasses': {
        'cash': 5.0,
        'fixed_income': 10.0,
        'canadian_equity': 20.0,
        'us_equity': 45.0,
        'intl_equity': 10.0,
        'crypto': 5.0,
        'other': 5.0,
      },
      'themes': <Object>[],
      'otherThemeCapPct': 15.0,
    },
    'positions': {
      'tiers': {
        for (final t in ['t1', 't2', 't3', 't4']) t: {'costCapPct': 10.0, 'marketCapPct': 15.0},
      },
      'letRun': <Object>[],
      'trimLadders': <Object>[],
      'ownRules': <Object>[],
    },
    'cashFlow': {
      'amount': null,
      'frequency': 'biweekly',
      'source': '',
      'waterfall': ['emergency', 'debt', 'fhsa', 'rrsp', 'tfsa', 'nonreg'],
      'deployment': 'recurring',
      'windfallMonths': 6.0,
      'broker': '',
      'orderTypeRule': '',
    },
    'behaviour': {
      'precommitments': <Object>[],
      'coolingOffHours': 48.0,
      'guardrails': {
        'maxOutOfPlanPerMonth': 2.0,
        'margin': false,
        'momentum': {'on': true, 'days': 5.0, 'risePct': 20.0},
        'headlineHours': 24.0,
        'quietHours': {'on': false, 'from': '23:00', 'to': '07:00'},
      },
      'overrides': <Object>[],
    },
    'costsRisks': {
      'feeBudgetPct': null,
      'weightedMerPct': null,
      'fxCostPct': null,
      'risks': [
        for (final id in ['market', 'inflation', 'cash_needed', 'job_loss'])
          {'id': id, 'covered': false, 'note': ''},
      ],
      'playbooks': {'income_drop': '', 'windfall': '', 'goal_miss': '', 'life_event': ''},
    },
    'governance': {
      'annualReview': '2027-01-15',
      'quarterly': true,
      'lastReviewAt': null,
      'falsification': <Object>[],
      'advisorName': '',
    },
  };

  CharterDraft _draft() {
    final b = draftBody!;
    final p = b['position'] as Map;
    final answers = (b['rehearsal'] as Map)['answers'] as Map;
    final findings = <CharterFinding>[
      if (p['takeHomeMonthly'] == null)
        const CharterFinding(id: 'CH2', severity: 'error', article: 'a1'),
      if ((b['goals'] as List).isEmpty)
        const CharterFinding(id: 'CH2', severity: 'error', article: 'a2', count: 0),
      if (answers.length < 4)
        const CharterFinding(id: 'REHEARSAL', severity: 'error', article: 'a3'),
      const CharterFinding(id: 'CH22', severity: 'warn', article: 'a10'),
    ];
    int count(String a, String sev) =>
        findings.where((f) => f.article == a && f.severity == sev).length;
    return CharterDraft(
      id: 'draft-1',
      body: jsonEncode(b),
      unsent: draftUnsent,
      conflicted: draftConflicted,
      currency: 'CAD',
      findings: findings,
      ready: !findings.any((f) => f.severity == 'error'),
      articles: [
        for (var i = 1; i <= 10; i++)
          CharterArticle(
            id: 'a$i',
            errors: count('a$i', 'error'),
            warns: count('a$i', 'warn'),
            compiled: [
              if (i == 1) const CompiledLine(kind: 'rule', key: 'refresh', args: []),
              if (i == 5) const CompiledLine(kind: 'number', key: 'sleeve', args: ['core', '65']),
              if (i == 5)
                const CompiledLine(kind: 'rule', key: 'sleeve_band', args: ['core', '60', '70']),
            ],
          ),
      ],
      changed: draftChanged,
      math: CharterMath(
        runwayMonths: p['emergencyCash'] == null ? null : '6',
        goals: [
          for (final g in (b['goals'] as List).cast<Map>())
            GoalMath(id: '${g['id']}', required_: 'rate', requiredPct: '4.2', basePct: '5.1'),
        ],
        rehearsalValue: '54000',
        rehearsalHasValue: true,
        rehearsal: [
          for (final l in [15, 25, 35, 50])
            RehearsalDrop(
              level: l,
              loss: '${540 * l}',
              after: '${54000 - 540 * l}',
              months: p['takeHomeMonthly'] == null ? null : '1.6',
              answer: answers['$l'] as String?,
            ),
        ],
        speculationValue: '5000',
        speculationLoss: '3500',
        risk: RiskRead(
          tolerancePct: answers.length == 4 ? '25' : null,
          capacityPct: '35',
          capacityScore: 60,
          factors: const [CapacityFactor(id: 'horizon', points: 20, max: 25)],
          bindingPct: answers.length == 4 ? '25' : null,
          profile: answers.length == 4 ? 'balanced' : null,
          mismatches: const [],
        ),
        equityPct: '85',
        sleeveSumPct: '100',
        sleeveSumOff: false,
        goalsMonthly: '0',
        feeOver: false,
        ownRules: const [],
        pack: const RulesPack(
          version: '2026.1',
          retrieved: '2026-11-07',
          tfsaLimit: '7000',
          rrspPct: '18',
          rrspLimit: '33810',
          rrspDeadline: '2027-03-01',
          fhsaAnnual: '8000',
          fhsaLifetime: '40000',
          foreignThreshold: '100000',
        ),
      ),
    );
  }

  @override
  Future<CharterDraft?> charterDraft(String now) async => draftBody == null ? null : _draft();

  @override
  Future<CharterDraft> startCharterDraft(String now) async {
    await _online();
    draftCalls.add(('start', now));
    if (draftBody == null) {
      draftBody = blankBody();
      startDraftWith?.call(draftBody!);
    }
    return _draft();
  }

  @override
  Future<CharterDraft> editCharterDraft(String op, String path, String value, String now) async {
    final body = draftBody;
    if (body == null) throw const Failure(kind: FailureKind.rejected, code: 'no_draft');
    draftCalls.add((op, (path, value)));
    final segs = path.split('.');
    dynamic at(dynamic v, String s) => v is List ? v[int.parse(s)] : (v as Map)[s];
    final parent = segs.sublist(0, segs.length - 1).fold<dynamic>(body, at);
    final last = segs.last;
    switch (op) {
      case 'set':
        final current = parent is List ? parent[int.parse(last)] : (parent as Map)[last];
        final Object? next = switch (value) {
          'true' => true,
          'false' => false,
          _ when current is List => value.split(',').where((x) => x.isNotEmpty).toList(),
          '' when current == null || current is num => null,
          _ => num.tryParse(value.replaceAll(' ', '').replaceAll(',', '.'))?.toDouble() ?? value,
        };
        if (parent is List) {
          parent[int.parse(last)] = next;
        } else {
          (parent as Map)[last] = next;
        }
      case 'add':
        (at(parent, last) as List).add(<String, Object?>{
          'id': 'new${draftCalls.length}',
          'name': '',
          'text': '',
          'symbol': '',
          'reason': '',
          'myWords': '',
          'drawdownPct': 25.0,
          'targetReal': null,
          'targetDate': null,
          'priority': null,
          'flexibility': 'date_flexible',
          'accounts': <Object>[],
          'assignedBalance': 0.0,
          'monthlyContribution': 0.0,
          'notes': '',
        });
      case 'remove':
        (parent as List).removeAt(int.parse(last));
      case 'up' || 'down':
        final list = parent as List;
        final i = int.parse(last);
        final j = op == 'up' ? i - 1 : i + 1;
        if (j >= 0 && j < list.length) {
          final x = list[i];
          list[i] = list[j];
          list[j] = x;
        }
    }
    draftUnsent = true;
    return _draft();
  }

  @override
  Future<void> saveCharterDraft() async {
    if (!draftUnsent) return;
    await _online();
    draftCalls.add(('save', null));
    if (saveDraftFailure case final failure?) {
      if (failure.code == 'sync_conflict') draftConflicted = true;
      throw failure;
    }
    draftUnsent = false;
    draftConflicted = false;
  }

  @override
  Future<void> discardCharterDraft() async {
    await _online();
    draftCalls.add(('discard', null));
    draftBody = null;
    draftUnsent = false;
    draftConflicted = false;
  }

  @override
  Future<void> acceptServerCharterDraft() async {
    await _online();
    draftCalls.add(('acceptServer', null));
    draftUnsent = false;
    draftConflicted = false;
  }

  @override
  Future<TallySent> tallyInterview(
    String? threadId,
    String text,
    String lang,
    String article,
  ) async {
    await _online();
    tallyCalls.add(('interview', (article, text)));
    return TallySent(kind: 'reply', threadId: threadId ?? 'chat-interview', others: false);
  }

  // ── your data ────────────────────────────────────────────────────────

  bool erased = false;
  bool deleteIncomplete = false;

  @override
  Future<String> exportData() async => '{"sync":"complete","invest_orders":[]}';

  @override
  Future<void> deleteAccount() async {
    await _online();
    erased = true;
    email = null;
    if (deleteIncomplete) {
      throw const Failure(kind: FailureKind.rejected, code: 'delete_incomplete');
    }
  }

  // ── Tally's suggestions (ADR-0034): the queue is the shared stand-in;
  // what the tests seed is what the core would have found. Approving a draft
  // sale drafts it, as the core does, and a reminder is simply done.

  final _agent = AgentStandIn(now: () => '2026-11-20T12:00:00Z')..chosen = true;

  String get agentLevel => _agent.level;
  set agentLevel(String value) => _agent.level = value;

  /// Two more alerts sharing one condition sentence (the roll-up's).
  bool twinAlerts = false;

  bool get agentChosen => _agent.chosen;
  set agentChosen(bool value) => _agent.chosen = value;
  bool get agentPaused => _agent.paused;
  set agentPaused(bool value) => _agent.paused = value;

  /// What the core would find: (action, kind, args).
  final agentSeed = <(String, String, List<String>)>[];

  Iterable<AgentCandidate> _found() sync* {
    for (final (i, (action, kind, args)) in agentSeed.indexed) {
      yield AgentCandidate(
        id: 'p-${i + 1}',
        kind: kind,
        action: action,
        dedupe: 'seed-$i',
        subject: const ['x'],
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
  Future<AgentProposal> agentApprove(String id) => _agent.approve(
    id,
    (p) async {
      if (p.action == 'invest.rebalance_draft') {
        await draftTrade(
          NewTrade(
            accountId: 'a2',
            symbol: p.args[0],
            assetClass: 'equity',
            side: 'sell',
            quantity: p.args[1],
            mode: p.args[5],
            orderType: 'market',
          ),
        );
      }
    },
    undo: (_) async {},
    canUndo: (p) => p.action == 'invest.rebalance_draft',
  );

  @override
  Future<AgentProposal> agentDecline(String id) => _agent.decline(id);
  @override
  Future<AgentProposal> agentUndo(String id) => _agent.undo(id);
}
