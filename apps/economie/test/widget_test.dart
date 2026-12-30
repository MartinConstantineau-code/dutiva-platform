import 'dart:convert';
import 'dart:typed_data';

import 'package:dutiva_access/dutiva_access.dart';
import 'package:dutiva_bridge/economie.dart';
import 'package:dutiva_design/economie.dart';
import 'package:dutiva_economie/app.dart';
import 'package:dutiva_economie/core_port.dart';
import 'package:dutiva_economie/data_controls.dart';
import 'package:dutiva_economie/operation.dart';
import 'package:dutiva_economie/workspace.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

int exactTestMinor(String text) {
  final negative = text.trim().startsWith('-');
  final normalized = text.trim().replaceFirst('-', '').replaceAll(',', '.');
  final parts = normalized.split('.');
  if (parts.length > 2 || parts.first.isEmpty) throw ArgumentError('bad test amount');
  final fraction = parts.length == 1 ? 0 : int.parse(parts[1].padRight(2, '0'));
  if (parts.length == 2 && parts[1].length > 2) throw ArgumentError('bad test amount');
  final value = int.parse(parts.first) * 100 + fraction;
  return negative ? -value : value;
}

class FakeCore implements EconomieCorePort {
  FakeCore({
    List<Account> accounts = const [],
    List<Category> categories = const [],
    List<TransactionRow> transactions = const [],
    List<BudgetMonthRow> budgets = const [],
    List<RecurringRuleRow> recurringRules = const [],
    List<RecurringReviewItem> reviewItems = const [],
    List<ReconciliationRow> reconciliations = const [],
    AccountSummary? summary,
    BackupPreviewReport? backupPreview,
    ActivityPaceReport? paceReport,
  }) : heldAccounts = [...accounts],
       heldCategories = [...categories],
       heldTransactions = [...transactions],
       heldBudgets = [...budgets],
       heldRecurringRules = [...recurringRules],
       heldReviewItems = [...reviewItems],
       heldReconciliations = [...reconciliations],
       summary = summary ?? _emptySummary,
       backupPreview = backupPreview ?? _freshBackupPreview,
       paceReport = paceReport ?? _emptyPaceReport;

  final List<Account> heldAccounts;
  final List<Category> heldCategories;
  final List<TransactionRow> heldTransactions;
  final List<BudgetMonthRow> heldBudgets;
  final List<RecurringRuleRow> heldRecurringRules;
  final List<RecurringReviewItem> heldReviewItems;
  final List<ReconciliationRow> heldReconciliations;
  final AccountSummary summary;
  final BackupPreviewReport backupPreview;
  final ActivityPaceReport paceReport;
  final createdAccounts = <NewAccount>[];
  final createdCategories = <NewCategory>[];
  final createdTransactions = <NewTransaction>[];
  final editedTransactions = <EditTransaction>[];
  final deletedTransactions = <DeleteTransaction>[];
  final createdRules = <NewRecurringRule>[];
  final createdAllocations = <SetBudgetAllocation>[];
  final markedArtifacts = <MarkArtifactInput>[];
  final restoredBackups = <RestoreBackupInput>[];
  final heldArtifactReceipts = <ArtifactReceipt>[];
  var deviceConsent = AiConsentState.notGiven;
  var ownEndpointConsent = AiConsentState.notGiven;
  AiEndpointReport? endpoint;
  AiInsightReport? generatedInsight;
  var failInsightGeneration = false;
  var eraseCalls = 0;

  static const _freshBackupPreview = BackupPreviewReport(
    sizeBytes: 12,
    sha256: 'test-sha',
    relation: BackupVaultRelation.freshTarget,
    insertableRows: 2,
    identicalRows: 0,
    conflictingRows: 0,
    tombstonedRows: 0,
    requiresMergeConfirmation: false,
  );

  static const _emptySummary = AccountSummary(
    liquidCashMinor: 0,
    savingsMinor: 0,
    creditCardOwedMinor: 0,
    payoffReserveMinor: 0,
    shortfallMinor: 0,
    netSpendableCashMinor: 0,
    archivedNonzeroBalances: [],
  );

  static const _zeroPaceMeasure = ActivityPaceMeasure(
    currentExpenseMinor: 0,
    currentRefundMinor: 0,
    currentNetExpenseMinor: 0,
    currentTransactionCount: 0,
    previousExpenseMinor: 0,
    previousRefundMinor: 0,
    previousNetExpenseMinor: 0,
    previousTransactionCount: 0,
    netChangeMinor: 0,
    projectedMonthNetExpenseMinor: 0,
  );

  static const _emptyPaceReport = ActivityPaceReport(
    month: '2026-12',
    currentStartOn: '2026-12-01',
    currentEndOn: '2026-12-30',
    previousStartOn: '2026-11-01',
    previousEndOn: '2026-11-30',
    elapsedDays: 30,
    daysInMonth: 31,
    currency: 'CAD',
    total: _zeroPaceMeasure,
    buckets: [],
    moods: [],
  );

  @override
  Future<List<Account>> accounts() async => heldAccounts;

  @override
  Future<List<Account>> accountsVisible(ArchiveVisibility visibility) async => [
    for (final row in heldAccounts)
      if (visibility == ArchiveVisibility.all ||
          (visibility == ArchiveVisibility.active) == (row.archivedAtMs == null))
        row,
  ];

  @override
  Future<AccountSummary> accountSummary() async => summary;

  @override
  Future<List<Category>> categories() async => heldCategories;

  @override
  Future<List<Category>> categoriesVisible(ArchiveVisibility visibility) async => [
    for (final row in heldCategories)
      if (visibility == ArchiveVisibility.all ||
          (visibility == ArchiveVisibility.active) == (row.archivedAtMs == null))
        row,
  ];

  @override
  Future<List<TransactionRow>> recentTransactions(int limit) async =>
      heldTransactions.take(limit).toList();

  @override
  Future<TransactionPage> transactionPage(TransactionPageInput input) async {
    final rows = [
      for (final row in heldTransactions)
        if ((input.accountId == null ||
                row.accountId == input.accountId ||
                row.transferToAccountId == input.accountId) &&
            (input.categoryId == null || row.categoryId == input.categoryId) &&
            (input.entryType == null || row.entryType == input.entryType) &&
            (input.startOn == null || row.occurredOn.compareTo(input.startOn!) >= 0) &&
            (input.endOn == null || row.occurredOn.compareTo(input.endOn!) <= 0) &&
            (input.moodTag == null || row.moodTag == input.moodTag) &&
            (input.taxReview == null ||
                (input.taxReview == TaxReviewFilter.flagged) == row.isTaxDeductible) &&
            (input.searchText == null ||
                row.title.toLowerCase().contains(input.searchText!.toLowerCase()) ||
                (row.note ?? '').toLowerCase().contains(input.searchText!.toLowerCase())))
          row,
    ];
    final start = input.cursor == null ? 0 : int.parse(input.cursor!);
    final end = (start + input.pageSize).clamp(0, rows.length);
    final pageRows = start >= rows.length ? <TransactionRow>[] : rows.sublist(start, end);
    return TransactionPage(rows: pageRows, nextCursor: end < rows.length ? '$end' : null);
  }

  @override
  Future<ActivitySummaryReport> activitySummary(ActivitySummaryInput input) async {
    final rows = [
      for (final row in heldTransactions)
        if ((input.startOn == null || row.occurredOn.compareTo(input.startOn!) >= 0) &&
            (input.endOn == null || row.occurredOn.compareTo(input.endOn!) <= 0))
          row,
    ];
    int expenseOf(TransactionRow row) => row.entryType == EntryType.expense ? row.amountMinor : 0;
    int refundOf(TransactionRow row) => row.entryType == EntryType.refund ? row.amountMinor : 0;
    int incomeOf(TransactionRow row) => row.entryType == EntryType.income ? row.amountMinor : 0;
    int sum(Iterable<TransactionRow> rows, int Function(TransactionRow) amount) =>
        rows.fold(0, (total, row) => total + amount(row));
    ActivityTotalSummary totalFor(List<TransactionRow> rows) {
      final expense = sum(rows, expenseOf);
      final refund = sum(rows, refundOf);
      return ActivityTotalSummary(
        expenseMinor: expense,
        refundMinor: refund,
        netExpenseMinor: expense - refund,
        incomeMinor: sum(rows, incomeOf),
        transactionCount: rows.length,
      );
    }

    final bucketIds = <String?>{for (final row in rows) row.categoryId};
    final buckets = [
      for (final id in bucketIds)
        if (id != null)
          () {
            final group = rows
                .where(
                  (row) =>
                      row.categoryId == id &&
                      (row.entryType == EntryType.expense || row.entryType == EntryType.refund),
                )
                .toList();
            final expense = sum(group, expenseOf);
            final refund = sum(group, refundOf);
            return ActivityBucketSummary(
              categoryId: id,
              expenseMinor: expense,
              refundMinor: refund,
              netExpenseMinor: expense - refund,
              transactionCount: group.length,
            );
          }(),
    ]..sort((a, b) => b.netExpenseMinor.compareTo(a.netExpenseMinor));

    final moodNames = <String?>{
      for (final row in rows)
        if (row.entryType == EntryType.expense) row.moodTag,
    };
    final moods = [
      for (final mood in moodNames)
        () {
          final group = rows
              .where((row) => row.entryType == EntryType.expense && row.moodTag == mood)
              .toList();
          return ActivityMoodSummary(
            moodTag: mood,
            expenseMinor: sum(group, expenseOf),
            transactionCount: group.length,
          );
        }(),
    ]..sort((a, b) => b.expenseMinor.compareTo(a.expenseMinor));

    final monthNames = <String>{for (final row in rows) row.occurredOn.substring(0, 7)};
    final months = [
      for (final month in monthNames)
        () {
          final group = rows.where((row) => row.occurredOn.startsWith(month)).toList();
          final total = totalFor(group);
          return ActivityMonthSummary(
            month: month,
            expenseMinor: total.expenseMinor,
            refundMinor: total.refundMinor,
            netExpenseMinor: total.netExpenseMinor,
            incomeMinor: total.incomeMinor,
            transactionCount: total.transactionCount,
          );
        }(),
    ]..sort((a, b) => b.month.compareTo(a.month));

    return ActivitySummaryReport(
      startOn: input.startOn,
      endOn: input.endOn,
      currency: input.currency,
      total: totalFor(rows),
      buckets: buckets.whereType<ActivityBucketSummary>().toList(),
      moods: moods,
      months: months,
    );
  }

  @override
  Future<ActivityPaceReport> activityPace(ActivityPaceInput input) async => paceReport;

  @override
  Future<AiSettingsReport> aiSettings() async => AiSettingsReport(
    deviceConsent: deviceConsent,
    ownEndpointConsent: ownEndpointConsent,
    endpoint: endpoint,
    validatedGenerationCount: generatedInsight == null ? 0 : 1,
    lastValidatedAtMs: generatedInsight?.generatedAtMs,
  );

  @override
  Future<void> aiSetConsent(AiConsentInput input) async {
    if (input.mode == AiExecutionMode.device) {
      deviceConsent = input.consented ? AiConsentState.given : AiConsentState.notGiven;
    } else {
      ownEndpointConsent = input.consented ? AiConsentState.given : AiConsentState.notGiven;
    }
  }

  @override
  Future<void> aiSetEndpoint(AiEndpointInput input) async {
    endpoint = AiEndpointReport(
      url: input.url,
      host: Uri.parse(input.url).host,
      model: input.model,
      credentialState: (input.key ?? '').isEmpty
          ? AiCredentialState.absent
          : AiCredentialState.present,
      network: input.url.contains('localhost') || input.url.contains('127.0.0.1')
          ? AiEndpointNetwork.private
          : AiEndpointNetwork.cloud,
    );
  }

  @override
  Future<void> aiClearEndpoint(int nowMs) async {
    endpoint = null;
  }

  @override
  Future<AiInsightReport> aiGenerateInsight(AiInsightInput input) async {
    if (failInsightGeneration) throw StateError('offline');
    return generatedInsight ??= AiInsightReport(
      headline: 'Spending needs a careful look',
      observations: const [
        AiInsightObservation(
          text: 'Recent activity is concentrated in a few places.',
          evidenceKeys: ['transaction.1'],
        ),
      ],
      affordabilityStance: AiAffordabilityStance.cautious,
      executionMode: AiExecutionMode.ownEndpoint,
      model: endpoint?.model ?? 'test-model',
      endpointHost: endpoint?.host ?? 'localhost',
      contextHash: 'f' * 64,
      generatedAtMs: input.nowMs,
    );
  }

  @override
  Future<String?> deviceTimezone() async => 'America/Toronto';

  @override
  Future<int> parseAmountMinor(String text, int minorUnitExponent) async => exactTestMinor(text);
  @override
  Future<String> civilDate(int nowMs, String timezone) async => '2026-12-30';

  @override
  Future<String> nextMonthlyDueOn(int nowMs, String timezone, int anchorDay) async =>
      '2026-12-${anchorDay.toString().padLeft(2, '0')}';

  @override
  Future<int> parseNonnegativeAmountMinor(String text, int minorUnitExponent) async =>
      exactTestMinor(text);

  @override
  Future<int> parseSignedAmountMinor(String text, int minorUnitExponent) async =>
      exactTestMinor(text);

  @override
  Future<AmountEvaluation> evaluateAmountExpression(
    String expression,
    int minorUnitExponent,
  ) async {
    final exact = exactTestMinor(expression);
    return AmountEvaluation(
      exact: true,
      exactMinor: exact,
      roundedMinor: exact,
      exactText: expression,
    );
  }

  @override
  Future<AmountEvaluation> evaluateAmountHelper(
    String expression,
    String helper,
    int minorUnitExponent,
  ) async {
    final base = exactTestMinor(expression);
    final (numerator, denominator) = switch (helper) {
      'split2' => (1, 2),
      'plus10' => (11, 10),
      'tip15' => (23, 20),
      'plus20' => (6, 5),
      _ => throw ArgumentError('bad helper'),
    };
    final product = base * numerator;
    final exact = product % denominator == 0;
    final exactValue = exact ? product ~/ denominator : null;
    final sign = product < 0 ? -1 : 1;
    final rounded = sign * ((product.abs() + denominator ~/ 2) ~/ denominator);
    return AmountEvaluation(
      exact: exact,
      exactMinor: exactValue,
      roundedMinor: rounded,
      exactText: '$product/$denominator',
    );
  }

  @override
  Future<String> createAccount(NewAccount input) async {
    createdAccounts.add(input);
    final id = 'created-account-${createdAccounts.length}';
    heldAccounts.add(
      Account(
        id: id,
        name: input.name,
        accountType: input.accountType,
        currency: input.currency,
        balanceMinor: input.openingBalanceMinor,
        creditLimitMinor: input.creditLimitMinor,
        createdAtMs: input.nowMs,
        updatedAtMs: input.nowMs,
      ),
    );
    return id;
  }

  Account _replaceAccount(String id, Account Function(Account row) replace) {
    final index = heldAccounts.indexWhere((row) => row.id == id);
    final next = replace(heldAccounts[index]);
    heldAccounts[index] = next;
    return next;
  }

  @override
  Future<void> editAccount(EditAccount input) async {
    _replaceAccount(
      input.accountId,
      (row) => Account(
        id: row.id,
        name: input.name,
        accountType: row.accountType,
        currency: row.currency,
        balanceMinor: row.balanceMinor,
        creditLimitMinor: input.creditLimitMinor,
        archivedAtMs: row.archivedAtMs,
        createdAtMs: row.createdAtMs,
        updatedAtMs: input.nowMs,
      ),
    );
  }

  @override
  Future<void> archiveAccount(ArchiveAccount input) async {
    _replaceAccount(
      input.accountId,
      (row) => Account(
        id: row.id,
        name: row.name,
        accountType: row.accountType,
        currency: row.currency,
        balanceMinor: row.balanceMinor,
        creditLimitMinor: row.creditLimitMinor,
        archivedAtMs: input.nowMs,
        createdAtMs: row.createdAtMs,
        updatedAtMs: input.nowMs,
      ),
    );
  }

  @override
  Future<void> restoreAccount(RestoreAccount input) async {
    _replaceAccount(
      input.accountId,
      (row) => Account(
        id: row.id,
        name: row.name,
        accountType: row.accountType,
        currency: row.currency,
        balanceMinor: row.balanceMinor,
        creditLimitMinor: row.creditLimitMinor,
        createdAtMs: row.createdAtMs,
        updatedAtMs: input.nowMs,
      ),
    );
  }

  @override
  Future<String> createCategory(NewCategory input) async {
    createdCategories.add(input);
    final id = 'created-category-${createdCategories.length}';
    heldCategories.add(
      Category(
        id: id,
        name: input.name,
        iconKey: input.iconKey,
        colorKey: input.colorKey,
        currency: input.currency,
      ),
    );
    return id;
  }

  Category _replaceCategory(String id, Category Function(Category row) replace) {
    final index = heldCategories.indexWhere((row) => row.id == id);
    final next = replace(heldCategories[index]);
    heldCategories[index] = next;
    return next;
  }

  @override
  Future<void> editCategory(EditCategory input) async {
    _replaceCategory(
      input.categoryId,
      (row) => Category(
        id: row.id,
        name: input.name,
        semanticKey: row.semanticKey,
        iconKey: input.iconKey,
        colorKey: input.colorKey,
        currency: row.currency,
        archivedAtMs: row.archivedAtMs,
      ),
    );
  }

  @override
  Future<void> archiveCategory(ArchiveCategory input) async {
    _replaceCategory(
      input.categoryId,
      (row) => Category(
        id: row.id,
        name: row.name,
        semanticKey: row.semanticKey,
        iconKey: row.iconKey,
        colorKey: row.colorKey,
        currency: row.currency,
        archivedAtMs: input.nowMs,
      ),
    );
  }

  @override
  Future<void> restoreCategory(RestoreCategory input) async {
    _replaceCategory(
      input.categoryId,
      (row) => Category(
        id: row.id,
        name: row.name,
        semanticKey: row.semanticKey,
        iconKey: row.iconKey,
        colorKey: row.colorKey,
        currency: row.currency,
      ),
    );
  }

  @override
  Future<String> createTransaction(NewTransaction input) async {
    createdTransactions.add(input);
    final id = 'created-transaction-${createdTransactions.length}';
    heldTransactions.insert(
      0,
      TransactionRow(
        id: id,
        title: input.title,
        amountMinor: input.amountMinor,
        currency: input.currency,
        categoryId: input.categoryId,
        moodTag: input.moodTag?.name,
        note: input.note,
        occurredOn: input.occurredOn,
        occurredAtMs: input.occurredAtMs,
        entryType: input.entryType,
        accountId: input.accountId,
        accountDeltaMinor: null,
        transferToAccountId: input.transferToAccountId,
        transferToAccountDeltaMinor: null,
        reconciliationAdjustment: false,
        reconciliationAccountId: input.reconciliationAccountId,
        isPreTaxIncome: input.isPreTaxIncome,
        isTaxDeductible: input.isTaxDeductible,
        taxCategory: input.taxCategory,
        createdAtMs: input.nowMs,
      ),
    );
    return id;
  }

  @override
  Future<void> editTransaction(EditTransaction input) async {
    editedTransactions.add(input);
    final index = heldTransactions.indexWhere((row) => row.id == input.transactionId);
    final row = heldTransactions[index];
    heldTransactions[index] = TransactionRow(
      id: row.id,
      title: input.title,
      amountMinor: input.amountMinor,
      currency: row.currency,
      categoryId: input.categoryId,
      moodTag: input.moodTag?.name,
      note: input.note,
      occurredOn: input.occurredOn,
      occurredAtMs: input.occurredAtMs,
      entryType: row.entryType,
      accountId: row.accountId,
      accountDeltaMinor: row.accountDeltaMinor,
      transferToAccountId: row.transferToAccountId,
      transferToAccountDeltaMinor: row.transferToAccountDeltaMinor,
      reconciliationAdjustment: row.reconciliationAdjustment,
      reconciliationAccountId: row.reconciliationAccountId,
      recurringRuleId: row.recurringRuleId,
      recurringPeriodKey: row.recurringPeriodKey,
      isPreTaxIncome: input.isPreTaxIncome,
      isTaxDeductible: input.isTaxDeductible,
      taxCategory: input.taxCategory,
      createdAtMs: row.createdAtMs,
    );
  }

  @override
  Future<void> deleteTransaction(DeleteTransaction input) async {
    deletedTransactions.add(input);
    heldTransactions.removeWhere((row) => row.id == input.transactionId);
  }

  @override
  Future<List<BudgetMonthRow>> budgetMonth(String month, String currency) async => [
    for (final row in heldBudgets)
      if (row.categoryId.isNotEmpty) row,
  ];

  @override
  Future<String> setBudgetAllocation(SetBudgetAllocation input) async {
    createdAllocations.add(input);
    final index = heldBudgets.indexWhere((row) => row.categoryId == input.categoryId);
    final categoryRow = heldCategories.firstWhere(
      (row) => row.id == input.categoryId,
      orElse: () => category(id: input.categoryId, name: 'Bucket'),
    );
    final next = BudgetMonthRow(
      categoryId: input.categoryId,
      categoryName: categoryRow.name,
      allocationPresent: true,
      allocationMinor: input.limitMinor,
      netUseMinor: index == -1 ? 0 : heldBudgets[index].netUseMinor,
    );
    if (index == -1) {
      heldBudgets.add(next);
    } else {
      heldBudgets[index] = next;
    }
    return 'created-allocation-${createdAllocations.length}';
  }

  @override
  Future<BudgetTransferReport> transferBudgetLimit(TransferBudgetLimit input) async {
    final sourceIndex = heldBudgets.indexWhere((row) => row.categoryId == input.sourceCategoryId);
    final targetIndex = heldBudgets.indexWhere((row) => row.categoryId == input.targetCategoryId);
    if (sourceIndex == -1 || targetIndex == -1) throw ArgumentError('budget_limit_required');
    final source = heldBudgets[sourceIndex];
    final target = heldBudgets[targetIndex];
    final sourceLimit = source.allocationMinor;
    final targetLimit = target.allocationMinor;
    if (sourceLimit == null || targetLimit == null || input.amountMinor > sourceLimit) {
      throw ArgumentError('budget_limit_exceeded');
    }
    BudgetMonthRow replace(BudgetMonthRow row, int limit) => BudgetMonthRow(
      categoryId: row.categoryId,
      categoryName: row.categoryName,
      allocationPresent: true,
      allocationMinor: limit,
      netUseMinor: row.netUseMinor,
    );
    heldBudgets[sourceIndex] = replace(source, sourceLimit - input.amountMinor);
    heldBudgets[targetIndex] = replace(target, targetLimit + input.amountMinor);
    return BudgetTransferReport(
      sourceLimitMinor: sourceLimit - input.amountMinor,
      targetLimitMinor: targetLimit + input.amountMinor,
    );
  }

  @override
  Future<int> reconcileAccount(ReconcileAccount input) async {
    final row = heldAccounts.firstWhere((account) => account.id == input.accountId);
    final difference = input.actualBalanceMinor - row.balanceMinor;
    _replaceAccount(
      input.accountId,
      (account) => Account(
        id: account.id,
        name: account.name,
        accountType: account.accountType,
        currency: account.currency,
        balanceMinor: input.actualBalanceMinor,
        creditLimitMinor: account.creditLimitMinor,
        archivedAtMs: account.archivedAtMs,
        createdAtMs: account.createdAtMs,
        updatedAtMs: input.nowMs,
      ),
    );
    heldReconciliations.insert(
      0,
      ReconciliationRow(
        id: 'reconciliation-${heldReconciliations.length + 1}',
        accountId: input.accountId,
        previousBalanceMinor: row.balanceMinor,
        actualBalanceMinor: input.actualBalanceMinor,
        differenceMinor: difference,
        reconciledAtMs: input.reconciledAtMs,
        reconciledOn: input.reconciledOn,
        createdAtMs: input.nowMs,
      ),
    );
    return difference;
  }

  @override
  Future<List<ReconciliationRow>> reconciliations(String accountId, int limit) async =>
      heldReconciliations.where((row) => row.accountId == accountId).take(limit).toList();

  @override
  Future<String> createRecurringRule(NewRecurringRule input) async {
    createdRules.add(input);
    final id = 'created-rule-${createdRules.length}';
    heldRecurringRules.add(
      RecurringRuleRow(
        id: id,
        title: input.title,
        amountMinor: input.amountMinor,
        currency: input.currency,
        entryType: input.entryType,
        categoryId: input.categoryId,
        accountId: input.accountId,
        cadence: input.cadence,
        nextDueOn: input.nextDueOn,
        active: input.active,
        automationEnabled: input.automationEnabled,
        anchorDayOfMonth: input.anchorDayOfMonth,
        updatedAtMs: input.nowMs,
      ),
    );
    return id;
  }

  RecurringRuleRow _replaceRule(
    String id,
    RecurringRuleRow Function(RecurringRuleRow row) replace,
  ) {
    final index = heldRecurringRules.indexWhere((row) => row.id == id);
    final next = replace(heldRecurringRules[index]);
    heldRecurringRules[index] = next;
    return next;
  }

  @override
  Future<void> editRecurringRule(EditRecurringRule input) async {
    _replaceRule(
      input.ruleId,
      (row) => RecurringRuleRow(
        id: row.id,
        title: input.title,
        amountMinor: input.amountMinor,
        currency: input.currency,
        entryType: input.entryType,
        categoryId: input.categoryId,
        accountId: input.accountId,
        cadence: input.cadence,
        nextDueOn: input.nextDueOn,
        active: row.active,
        automationEnabled: row.automationEnabled,
        anchorDayOfMonth: input.anchorDayOfMonth,
        updatedAtMs: input.nowMs,
        archivedAtMs: row.archivedAtMs,
      ),
    );
  }

  String _nextDue(RecurringRuleRow rule) {
    final due = DateTime.parse(rule.nextDueOn);
    final next = switch (rule.cadence) {
      Cadence.weekly => due.add(const Duration(days: 7)),
      Cadence.biweekly => due.add(const Duration(days: 14)),
      Cadence.semiMonthly => due.add(const Duration(days: 15)),
      Cadence.monthly => DateTime(due.year, due.month + 1, rule.anchorDayOfMonth),
    };
    return next.toIso8601String().substring(0, 10);
  }

  void _closeOccurrence(
    RecurringRuleRow rule, {
    required bool log,
    required String periodKey,
    required int nowMs,
  }) {
    if (log) {
      heldTransactions.insert(
        0,
        TransactionRow(
          id: 'recurring-transaction-${heldTransactions.length + 1}',
          title: rule.title,
          amountMinor: rule.amountMinor,
          currency: rule.currency,
          categoryId: rule.categoryId,
          occurredOn: periodKey,
          entryType: rule.entryType,
          accountId: rule.accountId,
          reconciliationAdjustment: false,
          isPreTaxIncome: false,
          isTaxDeductible: false,
          createdAtMs: nowMs,
        ),
      );
    }
    if (periodKey == rule.nextDueOn) {
      _replaceRule(
        rule.id,
        (row) => RecurringRuleRow(
          id: row.id,
          title: row.title,
          amountMinor: row.amountMinor,
          currency: row.currency,
          entryType: row.entryType,
          categoryId: row.categoryId,
          accountId: row.accountId,
          cadence: row.cadence,
          nextDueOn: _nextDue(row),
          active: row.active,
          automationEnabled: row.automationEnabled,
          anchorDayOfMonth: row.anchorDayOfMonth,
          updatedAtMs: nowMs,
          archivedAtMs: row.archivedAtMs,
        ),
      );
    }
    heldReviewItems.removeWhere((item) => item.ruleId == rule.id && item.periodKey == periodKey);
  }

  @override
  Future<String> logRecurringOccurrence(LogRecurringOccurrence input) async {
    final rule = heldRecurringRules.firstWhere((row) => row.id == input.ruleId);
    _closeOccurrence(rule, log: true, periodKey: input.periodKey, nowMs: input.nowMs);
    return 'recurring-transaction-${heldTransactions.length}';
  }

  @override
  Future<void> skipRecurringOccurrence(SkipRecurringOccurrence input) async {
    final rule = heldRecurringRules.firstWhere((row) => row.id == input.ruleId);
    _closeOccurrence(rule, log: false, periodKey: input.periodKey, nowMs: input.nowMs);
  }

  @override
  Future<List<RecurringRuleRow>> recurringRulesVisible(ArchiveVisibility visibility) async => [
    for (final row in heldRecurringRules)
      if (visibility == ArchiveVisibility.all ||
          (visibility == ArchiveVisibility.active) == (row.archivedAtMs == null))
        row,
  ];

  @override
  Future<List<RecurringReviewItem>> recurringReviewItems() async => heldReviewItems;

  @override
  Future<RecurringAutomationReport> processDueRecurring(ProcessDueRecurring input) async {
    var logged = 0;
    for (final rule in [...heldRecurringRules]) {
      if (rule.active &&
          rule.automationEnabled &&
          rule.archivedAtMs == null &&
          rule.nextDueOn.compareTo('2026-12-30') <= 0) {
        _closeOccurrence(rule, log: true, periodKey: rule.nextDueOn, nowMs: input.nowMs);
        logged += 1;
      }
    }
    return RecurringAutomationReport(
      processed: logged,
      logged: logged,
      alreadyRecorded: 0,
      remainingDue: false,
      transactionIds: const [],
      reviewItems: const [],
    );
  }

  @override
  Future<void> archiveRecurringRule(ArchiveRecurringRule input) async {
    _replaceRule(
      input.ruleId,
      (row) => RecurringRuleRow(
        id: row.id,
        title: row.title,
        amountMinor: row.amountMinor,
        currency: row.currency,
        entryType: row.entryType,
        categoryId: row.categoryId,
        accountId: row.accountId,
        cadence: row.cadence,
        nextDueOn: row.nextDueOn,
        active: false,
        automationEnabled: row.automationEnabled,
        anchorDayOfMonth: row.anchorDayOfMonth,
        updatedAtMs: input.nowMs,
        archivedAtMs: input.nowMs,
      ),
    );
  }

  @override
  Future<void> restoreRecurringRule(RestoreRecurringRule input) async {
    _replaceRule(
      input.ruleId,
      (row) => RecurringRuleRow(
        id: row.id,
        title: row.title,
        amountMinor: row.amountMinor,
        currency: row.currency,
        entryType: row.entryType,
        categoryId: row.categoryId,
        accountId: row.accountId,
        cadence: row.cadence,
        nextDueOn: row.nextDueOn,
        active: false,
        automationEnabled: row.automationEnabled,
        anchorDayOfMonth: row.anchorDayOfMonth,
        updatedAtMs: input.nowMs,
      ),
    );
  }

  @override
  Future<void> setRecurringAutomation(SetRecurringAutomation input) async {
    _replaceRule(
      input.ruleId,
      (row) => RecurringRuleRow(
        id: row.id,
        title: row.title,
        amountMinor: row.amountMinor,
        currency: row.currency,
        entryType: row.entryType,
        categoryId: row.categoryId,
        accountId: row.accountId,
        cadence: row.cadence,
        nextDueOn: row.nextDueOn,
        active: row.active,
        automationEnabled: input.automationEnabled,
        anchorDayOfMonth: row.anchorDayOfMonth,
        updatedAtMs: input.nowMs,
        archivedAtMs: row.archivedAtMs,
      ),
    );
  }

  @override
  Future<void> setRecurringActive(SetRecurringActive input) async {
    _replaceRule(
      input.ruleId,
      (row) => RecurringRuleRow(
        id: row.id,
        title: row.title,
        amountMinor: row.amountMinor,
        currency: row.currency,
        entryType: row.entryType,
        categoryId: row.categoryId,
        accountId: row.accountId,
        cadence: row.cadence,
        nextDueOn: row.nextDueOn,
        active: input.active,
        automationEnabled: row.automationEnabled,
        anchorDayOfMonth: row.anchorDayOfMonth,
        updatedAtMs: input.nowMs,
        archivedAtMs: row.archivedAtMs,
      ),
    );
  }

  GeneratedArtifact _artifact(String kind, List<int> bytes) {
    final artifact = GeneratedArtifact(
      artifactId: '$kind-${heldArtifactReceipts.length + 1}',
      bytes: Uint8List.fromList(bytes),
      sizeBytes: bytes.length,
      sha256: 'test-sha-${heldArtifactReceipts.length + 1}',
    );
    heldArtifactReceipts.add(
      ArtifactReceipt(
        id: 'receipt-generated-${heldArtifactReceipts.length + 1}',
        artifactId: artifact.artifactId,
        artifactKind: kind,
        eventKind: 'generated',
        sizeBytes: bytes.length,
        sha256: artifact.sha256,
        createdAtMs: 1,
      ),
    );
    return artifact;
  }

  @override
  Future<GeneratedArtifact> exportBackup(String passphrase, int nowMs) async =>
      _artifact('native_backup', utf8.encode('backup:$passphrase'));

  @override
  Future<BackupPreviewReport> previewBackup(String passphrase, List<int> bytes) async =>
      backupPreview;

  @override
  Future<BackupRestoreReport> restoreBackup(RestoreBackupInput input) async {
    restoredBackups.add(input);
    return const BackupRestoreReport(
      artifactId: 'restore-1',
      insertedRows: 2,
      identicalRows: 0,
      adoptedVaultIdentity: true,
      mergedDifferentVault: false,
    );
  }

  @override
  Future<GeneratedArtifact> exportCsv(CsvExportInput input) async =>
      _artifact('csv_export', utf8.encode('title,amount'));

  @override
  Future<void> markArtifact(MarkArtifactInput input) async {
    markedArtifacts.add(input);
    heldArtifactReceipts.add(
      ArtifactReceipt(
        id: 'receipt-marked-${heldArtifactReceipts.length + 1}',
        artifactId: input.artifactId,
        artifactKind: input.artifactId.startsWith('csv') ? 'csv_export' : 'native_backup',
        eventKind: input.outcome.name,
        errorCode: input.errorCode,
        createdAtMs: input.nowMs,
      ),
    );
  }

  @override
  Future<List<ArtifactReceipt>> artifactReceipts() async => heldArtifactReceipts;

  @override
  Future<void> eraseLocalData() async {
    eraseCalls += 1;
    heldAccounts.clear();
    heldCategories.clear();
    heldTransactions.clear();
    heldBudgets.clear();
    heldRecurringRules.clear();
    heldReviewItems.clear();
    heldReconciliations.clear();
  }

  @override
  void disposeCore() {}
}

Account account({int balance = 123456}) => Account(
  id: 'account-1',
  name: 'Everyday',
  accountType: AccountType.chequing,
  currency: 'CAD',
  balanceMinor: balance,
  creditLimitMinor: 0,
  createdAtMs: 1,
  updatedAtMs: 1,
);

Category category({String id = 'category-1', String name = 'Groceries'}) =>
    Category(id: id, name: name, iconKey: 'groceries', colorKey: 'sage', currency: 'CAD');

TransactionRow transaction({
  String id = 'transaction-1',
  String title = 'Groceries',
  int amount = 1234,
  String? note,
  String? mood = 'treat',
  String occurredOn = '2026-12-30',
  EntryType type = EntryType.expense,
  bool taxDeductible = true,
}) => TransactionRow(
  id: id,
  title: title,
  amountMinor: amount,
  currency: 'CAD',
  categoryId: 'category-1',
  moodTag: mood,
  note: note,
  occurredOn: occurredOn,
  occurredAtMs: 1798622523456,
  entryType: type,
  accountId: 'account-1',
  reconciliationAdjustment: false,
  isPreTaxIncome: false,
  isTaxDeductible: taxDeductible,
  taxCategory: taxDeductible ? 'work' : null,
  createdAtMs: 1,
);

BudgetMonthRow budgetRow({
  String categoryId = 'category-1',
  String? categoryName = 'Groceries',
  int? limit = 50000,
  int use = 1234,
  bool present = true,
}) => BudgetMonthRow(
  categoryId: categoryId,
  categoryName: categoryName,
  allocationPresent: present,
  allocationMinor: limit,
  netUseMinor: use,
);

RecurringRuleRow recurringRule({
  String id = 'rule-1',
  String title = 'Rent',
  int amount = 150000,
  EntryType type = EntryType.expense,
  String? accountId = 'account-1',
  String nextDueOn = '2026-12-30',
  bool active = true,
  bool automation = false,
}) => RecurringRuleRow(
  id: id,
  title: title,
  amountMinor: amount,
  currency: 'CAD',
  entryType: type,
  categoryId: type == EntryType.income ? null : 'category-1',
  accountId: accountId,
  cadence: Cadence.monthly,
  nextDueOn: nextDueOn,
  active: active,
  automationEnabled: automation,
  anchorDayOfMonth: 30,
  updatedAtMs: 1,
);

Future<Workspace> boot(FakeCore core) => Workspace.open(core);

Future<void> pumpFrames(WidgetTester tester, [int count = 15]) async {
  for (var index = 0; index < count; index += 1) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

Future<Workspace> pumpEconomie(
  WidgetTester tester,
  FakeCore core, {
  Locale? locale,
  Size size = const Size(390, 844),
  bool setupDone = true,
  Set<AccessSetting> access = const {AccessSetting.lowStimulation},
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final workspace = boot(core);
  await tester.pumpWidget(
    EconomieApp(
      boot: workspace,
      aiSurfaceEnabled: true,
      prefs: Prefs(locale: locale, setupDone: setupDone, access: AccessSettings(access)),
    ),
  );
  await tester.pumpAndSettle();
  return workspace;
}

Future<void> scrollPageUntilVisible(WidgetTester tester, Finder finder) async {
  await tester.scrollUntilVisible(finder, 240, scrollable: find.byType(Scrollable).first);
}

Future<void> pumpBriefly(WidgetTester tester) async {
  for (var index = 0; index < 12; index += 1) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

AiEndpointReport testEndpoint({AiEndpointNetwork network = AiEndpointNetwork.cloud}) =>
    AiEndpointReport(
      url: network == AiEndpointNetwork.cloud
          ? 'https://ai.example.test/v1'
          : 'http://localhost:11434/v1',
      host: network == AiEndpointNetwork.cloud ? 'ai.example.test' : 'localhost:11434',
      model: 'test-model',
      credentialState: AiCredentialState.present,
      network: network,
    );

void main() {
  test('stable setup operation identifiers change only with their payload', () {
    final first = stableOperationId('account|Everyday|123456');
    expect(stableOperationId('account|Everyday|123456'), first);
    expect(stableOperationId('account|Everyday|123457'), isNot(first));
    expect(first.length, lessThanOrEqualTo(128));
  });

  test('palette and setup completion stay in device-local preferences', () async {
    final writes = <String, String?>{};
    final prefs = Prefs.fromStored(
      palette: 'navy',
      write: (key, value) async => writes[key] = value,
    );

    expect(prefs.palette, EconomiePaletteChoice.navy);
    await prefs.setPalette(EconomiePaletteChoice.clay);
    expect(writes[paletteKey], 'clay');
    await prefs.setPalette(EconomiePaletteChoice.forest);
    expect(writes[paletteKey], isNull);
    expect(prefs.setupDone, isFalse);
    await prefs.markSetupDone();
    expect(writes[setupDoneKey], 'done');
  });

  testWidgets('narrow shell shows the four restored destinations and manual cash truth', (
    tester,
  ) async {
    final core = FakeCore(
      accounts: [account()],
      summary: const AccountSummary(
        liquidCashMinor: 123456,
        savingsMinor: 0,
        creditCardOwedMinor: 0,
        payoffReserveMinor: 0,
        shortfallMinor: 0,
        netSpendableCashMinor: 123456,
        archivedNonzeroBalances: [],
      ),
    );
    await pumpEconomie(tester, core);

    expect(find.text('Today'), findsWidgets);
    expect(find.text('Activity'), findsOneWidget);
    expect(find.text('Goals'), findsOneWidget);
    expect(find.text('Coach'), findsOneWidget);
    expect(find.text('Tracked cash'), findsOneWidget);
    expect(find.text('CA\$1,234.56'), findsWidgets);
    expect(find.textContaining('not live bank truth'), findsOneWidget);
  });

  testWidgets('deferred AI surface stays hidden by default', (tester) async {
    final core =
        FakeCore(accounts: [account()], categories: [category()], transactions: [transaction()])
          ..endpoint = testEndpoint()
          ..ownEndpointConsent = AiConsentState.given;
    final workspace = boot(core);
    await tester.pumpWidget(
      EconomieApp(
        boot: workspace,
        prefs: Prefs(setupDone: true, access: const AccessSettings({AccessSetting.lowStimulation})),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('nav-1')));
    await tester.pumpAndSettle();
    expect(find.text('AI insights'), findsNothing);
    expect(find.byKey(const ValueKey('generate-ai-insight')), findsNothing);
  });

  testWidgets('low stimulation removes splash emphasis at the theme root', (tester) async {
    await pumpEconomie(tester, FakeCore(accounts: [account()]));

    final app = tester.widget<MaterialApp>(find.byType(MaterialApp));
    expect(app.theme?.splashFactory, NoSplash.splashFactory);
    expect(app.theme?.highlightColor, Colors.transparent);
    expect(app.darkTheme?.splashFactory, NoSplash.splashFactory);
  });

  testWidgets('wide shell uses a rail and keeps honest previews non-functional', (tester) async {
    await pumpEconomie(tester, FakeCore(accounts: [account()]), size: const Size(1100, 800));
    expect(find.byType(NavigationRail), findsOneWidget);
    expect(find.byType(NavigationBar), findsNothing);

    await tester.tap(find.text('Coach').first);
    await tester.pumpAndSettle();
    expect(find.text('Planned — not available yet'), findsOneWidget);
    expect(find.textContaining('does not use AI'), findsOneWidget);
  });

  testWidgets('French shell uses the catalogue', (tester) async {
    await pumpEconomie(tester, FakeCore(), locale: const Locale('fr', 'CA'));
    expect(find.text('Aujourd’hui'), findsWidgets);
    expect(find.text('Activité'), findsOneWidget);
    expect(find.text('Objectifs'), findsOneWidget);
    expect(find.text('Privé et local d’abord'), findsOneWidget);
  });

  testWidgets('quiet settings open from Today and expose real access controls', (tester) async {
    await pumpEconomie(tester, FakeCore());
    await tester.tap(find.byKey(const ValueKey('today-settings')));
    await tester.pumpAndSettle();

    expect(find.text('Settings'), findsWidgets);
    expect(find.text('Comfort and access'), findsOneWidget);
    expect(find.byKey(const ValueKey('access-low_stimulation')), findsOneWidget);
    expect(find.byKey(const ValueKey('access-reduce_motion')), findsOneWidget);
    expect(find.text('Accent colour'), findsOneWidget);
    expect(find.text('Sunset Clay'), findsOneWidget);
    await scrollPageUntilVisible(tester, find.text('Data controls'));
    await tester.pumpAndSettle();
    expect(find.text('Create encrypted backup'), findsWidgets);
    expect(find.text('Exact CSV export'), findsOneWidget);
    expect(find.text('Erase local data'), findsWidgets);
  });

  testWidgets('first run offers calm setup without fake money state', (tester) async {
    await pumpEconomie(tester, FakeCore(), setupDone: false);

    expect(find.text('First setup'), findsOneWidget);
    expect(find.textContaining('stays with you'), findsOneWidget);
    expect(find.text('Soft Sage'), findsOneWidget);
    expect(find.text('Cool Mist'), findsOneWidget);
    expect(find.text('Low-stimulation mode'), findsOneWidget);
    expect(find.text('Language'), findsOneWidget);
    expect(find.text('Theme'), findsOneWidget);
    expect(find.text('Skip setup'), findsOneWidget);
  });

  testWidgets('skipping setup leaves a real way back into it', (tester) async {
    await pumpEconomie(tester, FakeCore(), setupDone: false);
    await tester.tap(find.text('Skip setup'));
    await tester.pumpAndSettle();

    expect(find.text('No accounts yet. Open setup when you are ready to add one.'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('open-setup')));
    await tester.pumpAndSettle();
    expect(find.text('First setup'), findsOneWidget);
  });

  testWidgets('guided setup creates reviewed account buckets limits and income', (tester) async {
    final core = FakeCore();
    await pumpEconomie(tester, core, setupDone: false);

    await tester.tap(find.byKey(const ValueKey('setup-next')));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, 'Account name'), 'Everyday');
    await tester.enterText(find.widgetWithText(TextField, 'Current balance'), '1234.56');
    await tester.tap(find.byKey(const ValueKey('setup-next')));
    await tester.pumpAndSettle();

    expect(find.text('Essentials & Bills'), findsOneWidget);
    await tester.enterText(find.widgetWithText(TextField, 'Monthly income amount'), '2400.00');
    await tester.enterText(find.widgetWithText(TextField, 'Payday day of month'), '15');
    await tester.ensureVisible(find.byKey(const ValueKey('setup-next')));
    await tester.tap(find.byKey(const ValueKey('setup-next')));
    await tester.pumpAndSettle();

    expect(core.createdAccounts, hasLength(1));
    expect(core.createdAccounts.single.openingBalanceMinor, 123456);
    expect(core.createdCategories, hasLength(5));
    expect(core.createdCategories.map((c) => c.name), contains('Groceries & Food'));
    expect(core.createdAllocations, hasLength(5));
    expect(core.createdRules, hasLength(1));
    expect(core.createdRules.single.amountMinor, 240000);
    expect(core.createdRules.single.anchorDayOfMonth, 15);
  });

  testWidgets('quick entry creates an exact expense with mood through the core', (tester) async {
    final core = FakeCore(accounts: [account()], categories: [category()]);
    final workspace = await pumpEconomie(tester, core);

    await tester.tap(find.byKey(const ValueKey('today-add-entry')));
    await tester.pumpAndSettle();
    expect(find.text('Quick entry'), findsOneWidget);

    await tester.enterText(find.widgetWithText(TextField, 'Title'), 'Market basket');
    await tester.enterText(find.widgetWithText(TextField, 'Amount'), '12.34');
    await tester.tap(find.byKey(const ValueKey('mood-treat')));
    await tester.ensureVisible(find.byKey(const ValueKey('save-entry')));
    await tester.tap(find.byKey(const ValueKey('save-entry')));
    await tester.pumpAndSettle();

    expect(core.createdTransactions, hasLength(1));
    final created = core.createdTransactions.single;
    expect(created.title, 'Market basket');
    expect(created.amountMinor, 1234);
    expect(created.entryType, EntryType.expense);
    expect(created.moodTag, MoodTag.treat);
    expect(created.categoryId, 'category-1');
    expect(created.occurredAtMs, created.nowMs);

    await tester.tap(find.byKey(const ValueKey('nav-1')));
    await tester.pumpAndSettle();
    expect(find.text('History'), findsOneWidget);
    expect(workspace.recentTransactions.map((row) => row.title), contains('Market basket'));
    expect(find.text('Market basket'), findsOneWidget);
  });

  testWidgets('reduce motion opens the ledger sheet at its final position', (tester) async {
    final core = FakeCore(accounts: [account()], categories: [category()]);
    await pumpEconomie(
      tester,
      core,
      access: const {AccessSetting.lowStimulation, AccessSetting.reduceMotion},
    );

    await tester.tap(find.byKey(const ValueKey('today-add-entry')));
    await tester.pump(const Duration(milliseconds: 1));

    expect(
      tester.getRect(find.byKey(const ValueKey('save-entry'))).top,
      lessThan(844),
      reason: 'the reduced-motion sheet is present immediately rather than travelling upward',
    );
  });

  testWidgets('fractional helper result requires explicit rounding confirmation', (tester) async {
    final core = FakeCore(accounts: [account()], categories: [category()]);
    await pumpEconomie(tester, core);

    await tester.tap(find.byKey(const ValueKey('today-add-entry')));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, 'Title'), 'Shared meal');
    await tester.enterText(find.widgetWithText(TextField, 'Amount'), '10.01');
    await tester.tap(find.byKey(const ValueKey('helper-split2')));
    await tester.ensureVisible(find.byKey(const ValueKey('save-entry')));
    await tester.tap(find.byKey(const ValueKey('save-entry')));
    await tester.pumpAndSettle();

    expect(find.text('This needs rounding'), findsOneWidget);
    await tester.tap(find.text('Use rounded amount'));
    await tester.pumpAndSettle();
    expect(core.createdTransactions.single.amountMinor, 501);
  });

  testWidgets('accounts and buckets can be edited through their contextual sheets', (tester) async {
    final core = FakeCore(accounts: [account()], categories: [category()]);
    await pumpEconomie(tester, core);

    await tester.ensureVisible(find.byKey(const ValueKey('account-account-1')));
    await tester.tap(find.byKey(const ValueKey('account-account-1')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('account-name-field')), 'Everyday chequing');
    await tester.tap(find.byKey(const ValueKey('save-account')));
    await tester.pumpAndSettle();
    expect(core.heldAccounts.single.name, 'Everyday chequing');

    await tester.tap(find.byKey(const ValueKey('account-account-1')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('archive-account')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('confirm-archive-account')));
    await tester.pumpAndSettle();
    expect(core.heldAccounts.single.archivedAtMs, isNotNull);

    await tester.tap(find.byKey(const ValueKey('account-account-1')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('archive-account')));
    await tester.pumpAndSettle();
    expect(core.heldAccounts.single.archivedAtMs, isNull);

    await tester.tap(find.text('Activity').first);
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const ValueKey('bucket-category-1')));
    await tester.tap(find.byKey(const ValueKey('bucket-category-1')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('bucket-name-field')), 'Food at home');
    await tester.tap(find.byKey(const ValueKey('save-bucket')));
    await tester.pumpAndSettle();
    expect(core.heldCategories.single.name, 'Food at home');

    await tester.tap(find.byKey(const ValueKey('bucket-category-1')));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const ValueKey('archive-bucket')));
    await tester.tap(find.byKey(const ValueKey('archive-bucket')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('confirm-archive-bucket')));
    await tester.pumpAndSettle();
    expect(core.heldCategories.single.archivedAtMs, isNotNull);

    await tester.tap(find.byKey(const ValueKey('bucket-category-1')));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const ValueKey('archive-bucket')));
    await tester.tap(find.byKey(const ValueKey('archive-bucket')));
    await tester.pumpAndSettle();
    expect(core.heldCategories.single.archivedAtMs, isNull);
  });

  testWidgets('an entry can be corrected then deleted with confirmation', (tester) async {
    final core = FakeCore(
      accounts: [account()],
      categories: [category()],
      transactions: [transaction()],
    );
    await pumpEconomie(tester, core);

    await tester.tap(find.text('Activity').first);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('transaction-transaction-1')));
    await tester.pumpAndSettle();
    expect(find.text('Edit entry'), findsOneWidget);

    await tester.enterText(find.widgetWithText(TextField, 'Title'), 'Corrected groceries');
    await tester.enterText(find.widgetWithText(TextField, 'Amount'), '15.50');
    await tester.ensureVisible(find.byKey(const ValueKey('save-entry')));
    await tester.tap(find.byKey(const ValueKey('save-entry')));
    await tester.pumpAndSettle();
    expect(core.editedTransactions.single.isTaxDeductible, isTrue);
    expect(core.editedTransactions.single.taxCategory, 'work');
    expect(core.editedTransactions.single.occurredAtMs, 1798622523456);
    expect(core.heldTransactions.single.amountMinor, 1550);

    await tester.tap(find.byKey(const ValueKey('transaction-transaction-1')));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const ValueKey('delete-entry')));
    await tester.tap(find.byKey(const ValueKey('delete-entry')));
    await tester.pumpAndSettle();
    expect(find.text('Delete this entry?'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('confirm-delete-entry')));
    await tester.pumpAndSettle();
    expect(core.heldTransactions, isEmpty);
    expect(core.deletedTransactions.single.transactionId, 'transaction-1');
  });

  testWidgets('quick transfer records the destination through the core contract', (tester) async {
    final savings = Account(
      id: 'account-2',
      name: 'Savings',
      accountType: AccountType.savings,
      currency: 'CAD',
      balanceMinor: 5000,
      creditLimitMinor: 0,
      createdAtMs: 1,
      updatedAtMs: 1,
    );
    final core = FakeCore(accounts: [account(), savings], categories: [category()]);
    await pumpEconomie(tester, core);

    await tester.tap(find.byKey(const ValueKey('today-add-entry')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Transfer'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, 'Title'), 'Move to savings');
    await tester.enterText(find.widgetWithText(TextField, 'Amount'), '25.00');
    await tester.ensureVisible(find.byKey(const ValueKey('save-entry')));
    await tester.tap(find.byKey(const ValueKey('save-entry')));
    await tester.pumpAndSettle();

    final created = core.createdTransactions.single;
    expect(created.entryType, EntryType.transfer);
    expect(created.accountId, 'account-1');
    expect(created.transferToAccountId, 'account-2');
    expect(created.transferToAmountMinor, 2500);
  });

  testWidgets('monthly bucket limits are visible and editable with an effective month', (
    tester,
  ) async {
    final core = FakeCore(accounts: [account()], categories: [category()], budgets: [budgetRow()]);
    await pumpEconomie(tester, core);

    await tester.tap(find.byKey(const ValueKey('nav-1')));
    await tester.pumpAndSettle();
    expect(find.text('CA\$12.34 used of CA\$500.00'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('budget-limit-category-1')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('budget-month-field')), '2027-01');
    await tester.enterText(find.byKey(const ValueKey('budget-limit-field')), '450.25');
    await tester.tap(find.byKey(const ValueKey('save-budget-limit')));
    await tester.pumpAndSettle();

    expect(core.createdAllocations.single.effectiveMonth, '2027-01');
    expect(core.createdAllocations.single.limitMinor, 45025);
    expect(core.heldBudgets.single.allocationMinor, 45025);
  });

  testWidgets('exact budget room can move between two limited buckets', (tester) async {
    final second = category(id: 'category-2', name: 'Fun');
    final core = FakeCore(
      accounts: [account()],
      categories: [category(), second],
      budgets: [
        budgetRow(limit: 50000),
        budgetRow(categoryId: 'category-2', categoryName: 'Fun', limit: 10000, use: 0),
      ],
    );
    await pumpEconomie(tester, core);

    await tester.tap(find.byKey(const ValueKey('nav-1')));
    await tester.pumpAndSettle();
    await scrollPageUntilVisible(tester, find.byKey(const ValueKey('move-budget-room')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('move-budget-room')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('budget-transfer-amount')), '25.00');
    await tester.tap(find.byKey(const ValueKey('save-budget-transfer')));
    await tester.pumpAndSettle();

    expect(core.heldBudgets[0].allocationMinor, 52500);
    expect(core.heldBudgets[1].allocationMinor, 7500);
  });

  testWidgets('a recurring item can be created for manual review', (tester) async {
    final core = FakeCore(accounts: [account()], categories: [category()]);
    await pumpEconomie(tester, core);

    await tester.tap(find.byKey(const ValueKey('nav-1')));
    await tester.pumpAndSettle();
    await scrollPageUntilVisible(tester, find.byKey(const ValueKey('add-recurring')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('add-recurring')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('recurring-title-field')), 'Rent');
    await tester.enterText(find.byKey(const ValueKey('recurring-amount-field')), '1500.00');
    await tester.ensureVisible(find.byKey(const ValueKey('recurring-automation-switch')));
    await tester.tap(find.byKey(const ValueKey('recurring-automation-switch')));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const ValueKey('save-recurring')));
    await tester.tap(find.byKey(const ValueKey('save-recurring')));
    await tester.pumpAndSettle();

    expect(core.createdRules, hasLength(1));
    final created = core.createdRules.single;
    expect(created.title, 'Rent');
    expect(created.amountMinor, 150000);
    expect(created.automationEnabled, isFalse);
    expect(created.active, isTrue);
    expect(find.text('Rent'), findsWidgets);
  });

  testWidgets('a manual due occurrence can be logged exactly once through review', (tester) async {
    final core = FakeCore(
      accounts: [account()],
      categories: [category()],
      recurringRules: [recurringRule()],
    );
    await pumpEconomie(tester, core);

    await tester.tap(find.byKey(const ValueKey('nav-1')));
    await tester.pumpAndSettle();
    expect(find.text('Due now'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('log-occurrence-rule-1')));
    await tester.pumpAndSettle();

    expect(core.heldTransactions.single.title, 'Rent');
    expect(core.heldTransactions.single.amountMinor, 150000);
    expect(core.heldRecurringRules.single.nextDueOn, isNot('2026-12-30'));
  });

  testWidgets('exact automatic recurring occurrences commit during workspace reload', (
    tester,
  ) async {
    final core = FakeCore(
      accounts: [account()],
      categories: [category()],
      recurringRules: [recurringRule(automation: true, nextDueOn: '2026-12-29')],
    );
    await pumpEconomie(tester, core);

    expect(core.heldTransactions.single.title, 'Rent');
    expect(core.heldRecurringRules.single.nextDueOn, isNot('2026-12-29'));
  });

  testWidgets('friendly account check records the exact difference and history', (tester) async {
    final core = FakeCore(accounts: [account(balance: 100000)]);
    await pumpEconomie(tester, core);

    await tester.tap(find.byKey(const ValueKey('account-account-1')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('check-account')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('observed-balance-field')), '950.00');
    await tester.tap(find.byKey(const ValueKey('save-account-check')));
    await tester.pumpAndSettle();

    expect(core.heldAccounts.single.balanceMinor, 95000);
    expect(core.heldReconciliations.single.differenceMinor, -5000);
    expect(find.textContaining('Économie applied an exact correction'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('close-check-result')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('account-check-history')));
    await tester.pumpAndSettle();
    expect(find.text('Check history'), findsWidgets);
    expect(find.textContaining('Ledger was'), findsOneWidget);
    expect(find.text('−CA\$50.00'), findsOneWidget);
  });

  testWidgets('review-required recurring occurrences stay visible after their due date advances', (
    tester,
  ) async {
    final core = FakeCore(
      accounts: [account()],
      categories: [category()],
      recurringRules: [recurringRule(nextDueOn: '2027-01-30', automation: true)],
      reviewItems: const [
        RecurringReviewItem(ruleId: 'rule-1', periodKey: '2026-12-30', reason: 'account_archived'),
      ],
    );
    await pumpEconomie(tester, core);

    await tester.tap(find.byKey(const ValueKey('nav-1')));
    await tester.pumpAndSettle();
    expect(find.text('Due now'), findsOneWidget);
    expect(find.textContaining('Review needed'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('log-occurrence-rule-1')));
    await tester.pumpAndSettle();

    expect(core.heldTransactions.single.occurredOn, '2026-12-30');
    expect(core.heldRecurringRules.single.nextDueOn, '2027-01-30');
    expect(core.heldReviewItems, isEmpty);
  });

  testWidgets('budget rows distinguish no row no limit and explicit zero', (tester) async {
    final second = category(id: 'category-2', name: 'Fun');
    final third = category(id: 'category-3', name: 'Buffer');
    final core = FakeCore(
      accounts: [account()],
      categories: [category(), second, third],
      budgets: [
        budgetRow(limit: null),
        budgetRow(categoryId: 'category-2', categoryName: 'Fun', limit: 0, use: 0),
        budgetRow(
          categoryId: 'category-3',
          categoryName: 'Buffer',
          limit: null,
          use: 0,
          present: false,
        ),
      ],
    );
    await pumpEconomie(tester, core);

    await tester.tap(find.byKey(const ValueKey('nav-1')));
    await tester.pumpAndSettle();
    expect(find.text('No monthly limit; spending is still tracked'), findsOneWidget);
    expect(find.text('Explicit zero: nothing is planned here this month'), findsOneWidget);
    expect(find.text('No monthly plan row yet'), findsOneWidget);
  });

  testWidgets('recurring rules can be edited archived and restored inactive', (tester) async {
    final core = FakeCore(
      accounts: [account()],
      categories: [category()],
      recurringRules: [recurringRule(nextDueOn: '2027-01-30')],
    );
    await pumpEconomie(tester, core);

    await tester.tap(find.byKey(const ValueKey('nav-1')));
    await tester.pumpAndSettle();
    await scrollPageUntilVisible(tester, find.byKey(const ValueKey('recurring-rule-1')));
    await pumpBriefly(tester);
    await tester.tap(find.byKey(const ValueKey('recurring-rule-1')));
    await pumpBriefly(tester);
    await tester.enterText(find.byKey(const ValueKey('recurring-title-field')), 'Rent updated');
    await tester.enterText(find.byKey(const ValueKey('recurring-amount-field')), '1510.00');
    await tester.ensureVisible(find.byKey(const ValueKey('save-recurring')));
    await tester.tap(find.byKey(const ValueKey('save-recurring')));
    await tester.pumpAndSettle();
    expect(core.heldRecurringRules.single.title, 'Rent updated');
    expect(core.heldRecurringRules.single.amountMinor, 151000);

    await scrollPageUntilVisible(tester, find.byKey(const ValueKey('recurring-rule-1')));
    await pumpBriefly(tester);
    await tester.tap(find.byKey(const ValueKey('recurring-rule-1')));
    await pumpBriefly(tester);
    await tester.ensureVisible(find.byKey(const ValueKey('archive-recurring')));
    await tester.tap(find.byKey(const ValueKey('archive-recurring')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('confirm-archive-recurring')));
    await pumpBriefly(tester);
    expect(core.heldRecurringRules.single.archivedAtMs, isNotNull);

    await scrollPageUntilVisible(tester, find.byKey(const ValueKey('recurring-rule-1')));
    await pumpBriefly(tester);
    await tester.tap(find.byKey(const ValueKey('recurring-rule-1')));
    await pumpBriefly(tester);
    await tester.ensureVisible(find.byKey(const ValueKey('restore-recurring')));
    await tester.tap(find.byKey(const ValueKey('restore-recurring')));
    await pumpBriefly(tester);
    expect(core.heldRecurringRules.single.archivedAtMs, isNull);
    expect(core.heldRecurringRules.single.active, isFalse);
  });

  testWidgets('editing an accountless recurring rule does not silently gain an account', (
    tester,
  ) async {
    final core = FakeCore(
      accounts: [account()],
      categories: [category()],
      recurringRules: [recurringRule(accountId: null, nextDueOn: '2027-01-30')],
    );
    await pumpEconomie(tester, core);

    await tester.tap(find.byKey(const ValueKey('nav-1')));
    await tester.pumpAndSettle();
    await scrollPageUntilVisible(tester, find.byKey(const ValueKey('recurring-rule-1')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('recurring-rule-1')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('recurring-title-field')), 'Accountless rent');
    await tester.ensureVisible(find.byKey(const ValueKey('save-recurring')));
    await tester.tap(find.byKey(const ValueKey('save-recurring')));
    await tester.pumpAndSettle();

    expect(core.heldRecurringRules.single.accountId, isNull);
  });
  testWidgets('activity shows exact facts pace evidence and detailed facts', (tester) async {
    const measure = ActivityPaceMeasure(
      currentExpenseMinor: 1234,
      currentRefundMinor: 0,
      currentNetExpenseMinor: 1234,
      currentTransactionCount: 1,
      previousExpenseMinor: 2000,
      previousRefundMinor: 0,
      previousNetExpenseMinor: 2000,
      previousTransactionCount: 2,
      netChangeMinor: -766,
      projectedMonthNetExpenseMinor: 1273,
    );
    final core = FakeCore(
      accounts: [account()],
      categories: [category()],
      transactions: [transaction()],
      paceReport: const ActivityPaceReport(
        month: '2026-12',
        currentStartOn: '2026-12-01',
        currentEndOn: '2026-12-30',
        previousStartOn: '2026-11-01',
        previousEndOn: '2026-11-30',
        elapsedDays: 30,
        daysInMonth: 31,
        currency: 'CAD',
        total: measure,
        buckets: [],
        moods: [],
      ),
    );
    await pumpEconomie(tester, core);

    await tester.tap(find.byKey(const ValueKey('nav-1')));
    await tester.pumpAndSettle();

    expect(find.textContaining('Net spending: CA\$12.34'), findsOneWidget);
    expect(find.text('Entries: 1'), findsOneWidget);
    expect(find.text('Deterministic pace'), findsOneWidget);
    expect(
      find.textContaining('CA\$12.34 net so far; CA\$20.00 in the previous 30 days.'),
      findsOneWidget,
    );
    expect(find.textContaining('Evidence:'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('open-activity-detailed-facts')));
    await tester.pumpAndSettle();
    expect(find.text('Detailed facts'), findsWidgets);
    expect(find.text('Top buckets this month'), findsOneWidget);
    expect(find.text('Spending by feeling'), findsOneWidget);
    expect(find.text('Monthly record'), findsOneWidget);
  });

  testWidgets('hide counts quiets overview amounts but keeps exact rounding confirmation', (
    tester,
  ) async {
    final core = FakeCore(
      accounts: [account()],
      categories: [category()],
      transactions: [transaction()],
      summary: const AccountSummary(
        liquidCashMinor: 123456,
        savingsMinor: 0,
        creditCardOwedMinor: 0,
        payoffReserveMinor: 0,
        shortfallMinor: 0,
        netSpendableCashMinor: 123456,
        archivedNonzeroBalances: [],
      ),
    );
    await pumpEconomie(
      tester,
      core,
      access: const {AccessSetting.lowStimulation, AccessSetting.hideCounts},
    );

    expect(find.text('CA\$1,234.56'), findsNothing);
    expect(find.text('•••'), findsWidgets);

    await tester.tap(find.byKey(const ValueKey('today-add-entry')));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, 'Title'), 'Shared meal');
    await tester.enterText(find.widgetWithText(TextField, 'Amount'), '10.01');
    await tester.tap(find.byKey(const ValueKey('helper-split2')));
    await tester.ensureVisible(find.byKey(const ValueKey('save-entry')));
    await tester.tap(find.byKey(const ValueKey('save-entry')));
    await tester.pumpAndSettle();

    expect(find.textContaining('Use CA\$5.01, rounded half-up?'), findsOneWidget);
  });

  testWidgets('focus mode keeps exact facts and tucks pace detail away', (tester) async {
    const measure = ActivityPaceMeasure(
      currentExpenseMinor: 1234,
      currentRefundMinor: 0,
      currentNetExpenseMinor: 1234,
      currentTransactionCount: 1,
      previousExpenseMinor: 2000,
      previousRefundMinor: 0,
      previousNetExpenseMinor: 2000,
      previousTransactionCount: 2,
      netChangeMinor: -766,
      projectedMonthNetExpenseMinor: 1273,
    );
    final core = FakeCore(
      accounts: [account()],
      categories: [category()],
      transactions: [transaction()],
      paceReport: const ActivityPaceReport(
        month: '2026-12',
        currentStartOn: '2026-12-01',
        currentEndOn: '2026-12-30',
        previousStartOn: '2026-11-01',
        previousEndOn: '2026-11-30',
        elapsedDays: 30,
        daysInMonth: 31,
        currency: 'CAD',
        total: measure,
        buckets: [],
        moods: [],
      ),
    );
    await pumpEconomie(
      tester,
      core,
      access: const {AccessSetting.lowStimulation, AccessSetting.focusMode},
    );

    await tester.tap(find.byKey(const ValueKey('nav-1')));
    await tester.pumpAndSettle();

    expect(find.textContaining('Net spending: CA\$12.34'), findsOneWidget);
    expect(find.text('Entries: 1'), findsOneWidget);
    expect(find.text('Deterministic pace'), findsNothing);
    expect(find.byKey(const ValueKey('open-activity-detailed-facts')), findsNothing);
    expect(find.text('AI insights'), findsNothing);
  });

  testWidgets('history search matches title and note text', (tester) async {
    final core = FakeCore(
      accounts: [account()],
      categories: [category()],
      transactions: [
        transaction(note: 'weekly market'),
        transaction(id: 'transaction-2', title: 'Coffee', note: 'work meeting'),
      ],
    );
    await pumpEconomie(tester, core);

    await tester.tap(find.byKey(const ValueKey('nav-1')));
    await tester.pumpAndSettle();
    expect(find.text('Groceries'), findsWidgets);
    expect(find.text('Coffee'), findsOneWidget);

    await tester.enterText(find.byKey(const ValueKey('search-history')), 'market');
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();

    expect(find.text('Groceries'), findsWidgets);
    expect(find.text('Coffee'), findsNothing);
  });

  testWidgets('history date filters narrow exact results', (tester) async {
    final core = FakeCore(
      accounts: [account()],
      categories: [category()],
      transactions: [
        transaction(),
        transaction(id: 'transaction-2', title: 'Older coffee', occurredOn: '2026-11-15'),
      ],
    );
    await pumpEconomie(tester, core);

    await tester.tap(find.byKey(const ValueKey('nav-1')));
    await tester.pumpAndSettle();
    expect(find.text('Older coffee'), findsOneWidget);

    await scrollPageUntilVisible(tester, find.byKey(const ValueKey('open-history-filters')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('open-history-filters')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('filter-start-date')), '2026-12-01');
    await tester.tap(find.byKey(const ValueKey('apply-history-filters')));
    await tester.pumpAndSettle();

    expect(find.text('1 filters on'), findsOneWidget);
    expect(find.text('Groceries'), findsWidgets);
    expect(find.text('Older coffee'), findsNothing);
  });

  testWidgets('history pages stable transaction results with load more', (tester) async {
    final rows = [
      for (var index = 1; index <= 30; index += 1)
        transaction(id: 'transaction-$index', title: 'Entry $index'),
    ];
    final core = FakeCore(accounts: [account()], categories: [category()], transactions: rows);
    await pumpEconomie(tester, core);

    await tester.tap(find.byKey(const ValueKey('nav-1')));
    await tester.pumpAndSettle();
    expect(find.text('Entry 1'), findsOneWidget);
    expect(find.text('Entry 25'), findsOneWidget);
    expect(find.text('Entry 26'), findsNothing);

    await scrollPageUntilVisible(tester, find.byKey(const ValueKey('load-more-history')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('load-more-history')));
    await tester.pumpAndSettle();

    expect(find.text('Entry 26'), findsOneWidget);
    expect(find.text('Entry 30'), findsOneWidget);
    expect(find.byKey(const ValueKey('load-more-history')), findsNothing);
  });

  testWidgets('encrypted backup generation records the platform save outcome', (tester) async {
    String? sharedName;
    Uint8List? sharedBytes;
    artifactSharerOverride = (name, bytes, mimeType) async {
      sharedName = name;
      sharedBytes = bytes;
      return ArtifactOutcome.saved;
    };
    addTearDown(() => artifactSharerOverride = null);
    final core = FakeCore();
    await pumpEconomie(tester, core);

    await tester.tap(find.byKey(const ValueKey('today-settings')));
    await tester.pumpAndSettle();
    await scrollPageUntilVisible(tester, find.byKey(const ValueKey('create-backup')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('create-backup')));
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byKey(const ValueKey('backup-passphrase')),
      'correct horse battery',
    );
    await tester.enterText(
      find.byKey(const ValueKey('backup-passphrase-confirm')),
      'correct horse battery',
    );
    await tester.ensureVisible(find.byKey(const ValueKey('create-backup-save')));
    await tester.tap(find.byKey(const ValueKey('create-backup-save')));
    await pumpFrames(tester);

    expect(sharedName, startsWith('economie-backup-'));
    expect(sharedBytes, isNotEmpty);
    expect(core.markedArtifacts, hasLength(1));
    expect(core.markedArtifacts.single.outcome, ArtifactOutcome.saved);
    expect(find.textContaining('backup file was finished'), findsOneWidget);
  });

  testWidgets('restore preview then restore uses merge-only core input', (tester) async {
    backupPickerOverride = () async =>
        PickedBackup(name: 'old.dutivabak', bytes: Uint8List.fromList(utf8.encode('encrypted')));
    addTearDown(() => backupPickerOverride = null);
    final core = FakeCore();
    await pumpEconomie(tester, core);

    await tester.tap(find.byKey(const ValueKey('today-settings')));
    await tester.pumpAndSettle();
    await scrollPageUntilVisible(tester, find.byKey(const ValueKey('restore-backup')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('restore-backup')));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('choose-backup-file')));
    await tester.pumpAndSettle();
    expect(find.text('File chosen: old.dutivabak'), findsOneWidget);
    await tester.enterText(
      find.byKey(const ValueKey('restore-passphrase')),
      'correct horse battery',
    );
    await tester.ensureVisible(find.byKey(const ValueKey('review-backup')));
    await tester.tap(find.byKey(const ValueKey('review-backup')));
    await pumpFrames(tester);

    expect(find.textContaining('Rows that can be added: 2'), findsOneWidget);
    await tester.ensureVisible(find.byKey(const ValueKey('restore-backup-now')));
    await tester.tap(find.byKey(const ValueKey('restore-backup-now')));
    await pumpFrames(tester);

    expect(core.restoredBackups, hasLength(1));
    expect(core.restoredBackups.single.allowVaultMerge, isFalse);
    expect(find.textContaining('Restore finished'), findsOneWidget);
  });

  testWidgets('a different-vault restore requires explicit merge confirmation', (tester) async {
    backupPickerOverride = () async =>
        PickedBackup(name: 'other.dutivabak', bytes: Uint8List.fromList(utf8.encode('encrypted')));
    addTearDown(() => backupPickerOverride = null);
    final core = FakeCore(
      backupPreview: const BackupPreviewReport(
        sizeBytes: 12,
        sha256: 'test-sha',
        relation: BackupVaultRelation.differentVault,
        insertableRows: 2,
        identicalRows: 0,
        conflictingRows: 0,
        tombstonedRows: 0,
        requiresMergeConfirmation: true,
      ),
    );
    await pumpEconomie(tester, core);

    await tester.tap(find.byKey(const ValueKey('today-settings')));
    await tester.pumpAndSettle();
    await scrollPageUntilVisible(tester, find.byKey(const ValueKey('restore-backup')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('restore-backup')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('choose-backup-file')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('restore-passphrase')),
      'correct horse battery',
    );
    await tester.tap(find.byKey(const ValueKey('review-backup')));
    await pumpFrames(tester);

    expect(find.textContaining('different ledger'), findsOneWidget);
    final restoreButton = tester.widget<FilledButton>(
      find.ancestor(of: find.text('Restore now'), matching: find.byType(FilledButton)),
    );
    expect(restoreButton.onPressed, isNull);
    await tester.ensureVisible(find.byKey(const ValueKey('confirm-backup-merge')));
    await tester.tap(find.byKey(const ValueKey('confirm-backup-merge')));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const ValueKey('restore-backup-now')));
    await tester.tap(find.byKey(const ValueKey('restore-backup-now')));
    await pumpFrames(tester);

    expect(core.restoredBackups, hasLength(1));
    expect(core.restoredBackups.single.allowVaultMerge, isTrue);
  });

  testWidgets('CSV export records completion through artifact receipts', (tester) async {
    artifactSharerOverride = (name, bytes, mimeType) async => ArtifactOutcome.shared;
    addTearDown(() => artifactSharerOverride = null);
    final core = FakeCore();
    await pumpEconomie(tester, core);

    await tester.tap(find.byKey(const ValueKey('today-settings')));
    await tester.pumpAndSettle();
    await scrollPageUntilVisible(tester, find.byKey(const ValueKey('create-csv')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('create-csv')));
    await tester.pumpAndSettle();

    await tester.enterText(find.byKey(const ValueKey('csv-start')), '2026-12-01');
    await tester.enterText(find.byKey(const ValueKey('csv-end')), '2026-12-31');
    await tester.ensureVisible(find.byKey(const ValueKey('create-csv-save')));
    await tester.tap(find.byKey(const ValueKey('create-csv-save')));
    await pumpFrames(tester);

    expect(core.markedArtifacts, hasLength(1));
    expect(core.markedArtifacts.single.outcome, ArtifactOutcome.shared);
    expect(find.textContaining('CSV file was finished'), findsOneWidget);
  });

  testWidgets('local erase is confirmed and reloads an empty vault workspace', (tester) async {
    vaultEraserOverride = (workspace) async {
      await workspace.core.eraseLocalData();
      await workspace.reload();
    };
    addTearDown(() => vaultEraserOverride = null);
    final core = FakeCore(
      accounts: [account()],
      categories: [category()],
      transactions: [transaction()],
    );
    final workspace = await pumpEconomie(tester, core);

    await tester.tap(find.byKey(const ValueKey('today-settings')));
    await tester.pumpAndSettle();
    await scrollPageUntilVisible(tester, find.byKey(const ValueKey('erase-local-data')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('erase-local-data')));
    await tester.pumpAndSettle();
    expect(find.text('Erase permanently'), findsWidgets);
    await tester.tap(find.byKey(const ValueKey('erase-confirm')));
    await tester.pumpAndSettle();

    expect(core.eraseCalls, 1);
    expect(workspace.accounts, isEmpty);
    expect(workspace.categories, isEmpty);
    expect(workspace.recentTransactions, isEmpty);
    expect(find.textContaining('Local ledger data was erased'), findsOneWidget);
  });

  testWidgets('AI endpoint consent requires clear outside-endpoint disclosure', (tester) async {
    final core = FakeCore();
    await pumpEconomie(tester, core);

    await tester.tap(find.byKey(const ValueKey('today-settings')));
    await tester.pumpAndSettle();
    await scrollPageUntilVisible(tester, find.byKey(const ValueKey('ai-endpoint-url')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('ai-endpoint-url')),
      'https://ai.example.test',
    );
    await tester.enterText(find.byKey(const ValueKey('ai-endpoint-model')), 'test-model');
    await tester.enterText(find.byKey(const ValueKey('ai-endpoint-key')), 'endpoint-secret');
    await tester.ensureVisible(find.byKey(const ValueKey('save-ai-endpoint')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('save-ai-endpoint')));
    await tester.pumpAndSettle();

    expect(core.endpoint?.host, 'ai.example.test');
    expect(core.endpoint?.credentialState, AiCredentialState.present);

    await tester.ensureVisible(find.byKey(const ValueKey('ai-endpoint-consent')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('ai-endpoint-consent')));
    await tester.pumpAndSettle();
    expect(find.text('What may be sent'), findsOneWidget);
    expect(find.textContaining('the included details leave this device'), findsOneWidget);
    expect(find.textContaining('ai.example.test'), findsWidgets);
    await tester.tap(find.byKey(const ValueKey('accept-ai-endpoint-consent')));
    await tester.pumpAndSettle();

    expect(core.ownEndpointConsent, AiConsentState.given);
    expect(find.textContaining('Validated interpretations recorded locally: 0'), findsOneWidget);
  });

  testWidgets('AI interpretation shows evidence and provisional uncertainty', (tester) async {
    final core =
        FakeCore(accounts: [account()], categories: [category()], transactions: [transaction()])
          ..endpoint = testEndpoint()
          ..ownEndpointConsent = AiConsentState.given;
    final workspace = await pumpEconomie(tester, core);

    await tester.tap(find.byKey(const ValueKey('nav-1')));
    await tester.pumpAndSettle();
    expect(find.textContaining('Net spending: CA\$12.34'), findsOneWidget);
    await scrollPageUntilVisible(tester, find.byKey(const ValueKey('generate-ai-insight')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('generate-ai-insight')));
    await tester.pumpAndSettle();

    expect(find.text('Spending needs a careful look'), findsOneWidget);
    expect(find.text('Exact facts beside this interpretation'), findsOneWidget);
    expect(find.text('Recent activity is concentrated in a few places.'), findsOneWidget);
    expect(find.text('transaction.1'), findsOneWidget);
    expect(find.text('Provisional, not permission to spend'), findsOneWidget);
    expect(find.textContaining('not exact safe-to-spend'), findsOneWidget);

    await workspace.reload();
    await tester.pumpAndSettle();
    expect(find.text('Spending needs a careful look'), findsNothing);
    expect(find.textContaining('may be out of date'), findsOneWidget);
  });

  testWidgets('AI failure leaves deterministic facts as the visible fallback', (tester) async {
    final core =
        FakeCore(accounts: [account()], categories: [category()], transactions: [transaction()])
          ..endpoint = testEndpoint()
          ..ownEndpointConsent = AiConsentState.given
          ..failInsightGeneration = true;
    await pumpEconomie(tester, core);

    await tester.tap(find.byKey(const ValueKey('nav-1')));
    await tester.pumpAndSettle();
    expect(find.textContaining('Net spending: CA\$12.34'), findsOneWidget);
    expect(find.text('Entries: 1'), findsOneWidget);
    await scrollPageUntilVisible(tester, find.byKey(const ValueKey('generate-ai-insight')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('generate-ai-insight')));
    await tester.pumpAndSettle();

    expect(find.textContaining('could not produce a safe AI interpretation'), findsOneWidget);
  });
}
