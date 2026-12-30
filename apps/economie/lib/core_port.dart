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
  Future<String> createRecurringRule(NewRecurringRule input);
  Future<String> setBudgetAllocation(SetBudgetAllocation input);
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
  Future<String> createRecurringRule(NewRecurringRule input) =>
      core.createRecurringRule(input: input);

  @override
  Future<String> setBudgetAllocation(SetBudgetAllocation input) =>
      core.setBudgetAllocation(input: input);
}
