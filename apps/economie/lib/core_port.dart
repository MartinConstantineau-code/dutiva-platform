// The narrow port screens use. It mirrors core capability without turning
// Flutter into a second ledger: implementation slices add methods here only
// when their screens genuinely need them.

import 'package:dutiva_bridge/economie.dart';

abstract interface class EconomieCorePort {
  Future<List<Account>> accounts();
  Future<List<Account>> accountsVisible(ArchiveVisibility visibility);
  Future<AccountSummary> accountSummary();
  Future<List<Category>> categories();
  Future<List<Category>> categoriesVisible(ArchiveVisibility visibility);
  Future<List<TransactionRow>> recentTransactions(int limit);
  Future<TransactionPage> transactionPage(TransactionPageInput input);
  Future<ActivitySummaryReport> activitySummary(ActivitySummaryInput input);
  Future<ActivityPaceReport> activityPace(ActivityPaceInput input);
  Future<AiSettingsReport> aiSettings();
  Future<void> aiSetConsent(AiConsentInput input);
  Future<void> aiSetEndpoint(AiEndpointInput input);
  Future<void> aiClearEndpoint(int nowMs);
  Future<AiInsightReport> aiGenerateInsight(AiInsightInput input);
  Future<String?> deviceTimezone();
  Future<String> civilDate(int nowMs, String timezone);
  Future<String> nextMonthlyDueOn(int nowMs, String timezone, int anchorDay);
  Future<int> parseAmountMinor(String text, int minorUnitExponent);
  Future<int> parseNonnegativeAmountMinor(String text, int minorUnitExponent);
  Future<int> parseSignedAmountMinor(String text, int minorUnitExponent);
  Future<AmountEvaluation> evaluateAmountExpression(String expression, int minorUnitExponent);
  Future<AmountEvaluation> evaluateAmountHelper(
    String expression,
    String helper,
    int minorUnitExponent,
  );
  Future<String> createAccount(NewAccount input);
  Future<void> editAccount(EditAccount input);
  Future<void> archiveAccount(ArchiveAccount input);
  Future<void> restoreAccount(RestoreAccount input);
  Future<String> createCategory(NewCategory input);
  Future<void> editCategory(EditCategory input);
  Future<void> archiveCategory(ArchiveCategory input);
  Future<void> restoreCategory(RestoreCategory input);
  Future<String> createTransaction(NewTransaction input);
  Future<void> editTransaction(EditTransaction input);
  Future<void> deleteTransaction(DeleteTransaction input);
  Future<List<BudgetMonthRow>> budgetMonth(String month, String currency);
  Future<String> setBudgetAllocation(SetBudgetAllocation input);
  Future<BudgetTransferReport> transferBudgetLimit(TransferBudgetLimit input);
  Future<int> reconcileAccount(ReconcileAccount input);
  Future<List<ReconciliationRow>> reconciliations(String accountId, int limit);
  Future<String> createRecurringRule(NewRecurringRule input);
  Future<void> editRecurringRule(EditRecurringRule input);
  Future<String> logRecurringOccurrence(LogRecurringOccurrence input);
  Future<void> skipRecurringOccurrence(SkipRecurringOccurrence input);
  Future<List<RecurringRuleRow>> recurringRulesVisible(ArchiveVisibility visibility);
  Future<List<RecurringReviewItem>> recurringReviewItems();
  Future<RecurringAutomationReport> processDueRecurring(ProcessDueRecurring input);
  Future<void> archiveRecurringRule(ArchiveRecurringRule input);
  Future<void> restoreRecurringRule(RestoreRecurringRule input);
  Future<void> setRecurringAutomation(SetRecurringAutomation input);
  Future<void> setRecurringActive(SetRecurringActive input);
  Future<GeneratedArtifact> exportBackup(String passphrase, int nowMs);
  Future<BackupPreviewReport> previewBackup(String passphrase, List<int> bytes);
  Future<BackupRestoreReport> restoreBackup(RestoreBackupInput input);
  Future<GeneratedArtifact> exportCsv(CsvExportInput input);
  Future<void> markArtifact(MarkArtifactInput input);
  Future<List<ArtifactReceipt>> artifactReceipts();
  Future<void> eraseLocalData();
  void disposeCore();
}

class RustEconomieCore implements EconomieCorePort {
  const RustEconomieCore(this.core);
  final EconomieCore core;

  @override
  Future<List<Account>> accounts() => core.accounts();

  @override
  Future<List<Account>> accountsVisible(ArchiveVisibility visibility) =>
      core.accountsVisible(visibility: visibility);

  @override
  Future<AccountSummary> accountSummary() => core.accountSummary();

  @override
  Future<List<Category>> categories() => core.categories();

  @override
  Future<List<Category>> categoriesVisible(ArchiveVisibility visibility) =>
      core.categoriesVisible(visibility: visibility);

  @override
  Future<List<TransactionRow>> recentTransactions(int limit) =>
      core.recentTransactions(limit: limit);

  @override
  Future<TransactionPage> transactionPage(TransactionPageInput input) =>
      core.transactionPage(input: input);

  @override
  Future<ActivitySummaryReport> activitySummary(ActivitySummaryInput input) =>
      core.activitySummary(input: input);

  @override
  Future<ActivityPaceReport> activityPace(ActivityPaceInput input) =>
      core.activityPace(input: input);

  @override
  Future<AiSettingsReport> aiSettings() => core.aiSettings();

  @override
  Future<void> aiSetConsent(AiConsentInput input) => core.aiSetConsent(input: input);

  @override
  Future<void> aiSetEndpoint(AiEndpointInput input) => core.aiSetEndpoint(input: input);

  @override
  Future<void> aiClearEndpoint(int nowMs) => core.aiClearEndpoint(nowMs: nowMs);

  @override
  Future<AiInsightReport> aiGenerateInsight(AiInsightInput input) =>
      core.aiGenerateInsight(input: input);

  @override
  Future<String?> deviceTimezone() => EconomieCore.deviceTimezone();

  @override
  Future<String> civilDate(int nowMs, String timezone) =>
      EconomieCore.civilDate(nowMs: nowMs, timezone: timezone);

  @override
  Future<String> nextMonthlyDueOn(int nowMs, String timezone, int anchorDay) =>
      EconomieCore.nextMonthlyDueOn(nowMs: nowMs, timezone: timezone, anchorDay: anchorDay);

  @override
  Future<int> parseAmountMinor(String text, int minorUnitExponent) =>
      EconomieCore.parseAmountMinor(text: text, minorUnitExponent: minorUnitExponent);

  @override
  Future<int> parseNonnegativeAmountMinor(String text, int minorUnitExponent) =>
      EconomieCore.parseNonnegativeAmountMinor(text: text, minorUnitExponent: minorUnitExponent);

  @override
  Future<int> parseSignedAmountMinor(String text, int minorUnitExponent) =>
      EconomieCore.parseSignedAmountMinor(text: text, minorUnitExponent: minorUnitExponent);

  @override
  Future<AmountEvaluation> evaluateAmountExpression(String expression, int minorUnitExponent) =>
      EconomieCore.evaluateAmountExpression(
        expression: expression,
        minorUnitExponent: minorUnitExponent,
      );

  @override
  Future<AmountEvaluation> evaluateAmountHelper(
    String expression,
    String helper,
    int minorUnitExponent,
  ) => EconomieCore.evaluateAmountHelper(
    expression: expression,
    helper: helper,
    minorUnitExponent: minorUnitExponent,
  );

  @override
  Future<String> createAccount(NewAccount input) => core.createAccount(input: input);

  @override
  Future<void> editAccount(EditAccount input) => core.editAccount(input: input);

  @override
  Future<void> archiveAccount(ArchiveAccount input) => core.archiveAccount(input: input);

  @override
  Future<void> restoreAccount(RestoreAccount input) => core.restoreAccount(input: input);

  @override
  Future<String> createCategory(NewCategory input) => core.createCategory(input: input);

  @override
  Future<void> editCategory(EditCategory input) => core.editCategory(input: input);

  @override
  Future<void> archiveCategory(ArchiveCategory input) => core.archiveCategory(input: input);

  @override
  Future<void> restoreCategory(RestoreCategory input) => core.restoreCategory(input: input);

  @override
  Future<String> createTransaction(NewTransaction input) => core.createTransaction(input: input);

  @override
  Future<void> editTransaction(EditTransaction input) => core.editTransaction(input: input);

  @override
  Future<void> deleteTransaction(DeleteTransaction input) => core.deleteTransaction(input: input);

  @override
  Future<List<BudgetMonthRow>> budgetMonth(String month, String currency) =>
      core.budgetMonth(month: month, currency: currency);

  @override
  Future<String> setBudgetAllocation(SetBudgetAllocation input) =>
      core.setBudgetAllocation(input: input);

  @override
  Future<BudgetTransferReport> transferBudgetLimit(TransferBudgetLimit input) =>
      core.transferBudgetLimit(input: input);

  @override
  Future<int> reconcileAccount(ReconcileAccount input) => core.reconcileAccount(input: input);

  @override
  Future<List<ReconciliationRow>> reconciliations(String accountId, int limit) =>
      core.reconciliations(accountId: accountId, limit: limit);

  @override
  Future<String> createRecurringRule(NewRecurringRule input) =>
      core.createRecurringRule(input: input);

  @override
  Future<void> editRecurringRule(EditRecurringRule input) => core.editRecurringRule(input: input);

  @override
  Future<String> logRecurringOccurrence(LogRecurringOccurrence input) =>
      core.logRecurringOccurrence(input: input);

  @override
  Future<void> skipRecurringOccurrence(SkipRecurringOccurrence input) =>
      core.skipRecurringOccurrence(input: input);

  @override
  Future<List<RecurringRuleRow>> recurringRulesVisible(ArchiveVisibility visibility) =>
      core.recurringRulesVisible(visibility: visibility);

  @override
  Future<List<RecurringReviewItem>> recurringReviewItems() => core.recurringReviewItems();

  @override
  Future<RecurringAutomationReport> processDueRecurring(ProcessDueRecurring input) =>
      core.processDueRecurring(input: input);

  @override
  Future<void> archiveRecurringRule(ArchiveRecurringRule input) =>
      core.archiveRecurringRule(input: input);

  @override
  Future<void> restoreRecurringRule(RestoreRecurringRule input) =>
      core.restoreRecurringRule(input: input);

  @override
  Future<void> setRecurringAutomation(SetRecurringAutomation input) =>
      core.setRecurringAutomation(input: input);

  @override
  Future<void> setRecurringActive(SetRecurringActive input) =>
      core.setRecurringActive(input: input);

  @override
  Future<GeneratedArtifact> exportBackup(String passphrase, int nowMs) =>
      core.exportBackup(passphrase: passphrase, nowMs: nowMs);

  @override
  Future<BackupPreviewReport> previewBackup(String passphrase, List<int> bytes) =>
      core.previewBackup(passphrase: passphrase, bytes: bytes);

  @override
  Future<BackupRestoreReport> restoreBackup(RestoreBackupInput input) =>
      core.restoreBackup(input: input);

  @override
  Future<GeneratedArtifact> exportCsv(CsvExportInput input) => core.exportCsv(input: input);

  @override
  Future<void> markArtifact(MarkArtifactInput input) => core.markArtifact(input: input);

  @override
  Future<List<ArtifactReceipt>> artifactReceipts() => core.artifactReceipts();

  @override
  Future<void> eraseLocalData() => core.eraseLocalData();

  @override
  void disposeCore() => core.dispose();
}
