// The narrow port screens use. It mirrors core capability without turning
// Flutter into a second ledger: implementation slices add methods here only
// when their screens genuinely need them.

import 'package:dutiva_bridge/economie.dart';

abstract interface class EconomieCorePort {
  Future<List<Account>> accounts();
  Future<AccountSummary> accountSummary();
  Future<String?> deviceTimezone();
  Future<String> civilDate(int nowMs, String timezone);
  Future<String> nextMonthlyDueOn(int nowMs, String timezone, int anchorDay);
  Future<int> parseAmountMinor(String text, int minorUnitExponent);
  Future<int> parseNonnegativeAmountMinor(String text, int minorUnitExponent);
  Future<int> parseSignedAmountMinor(String text, int minorUnitExponent);
  Future<String> createAccount(NewAccount input);
  Future<String> createCategory(NewCategory input);
  Future<String> createRecurringRule(NewRecurringRule input);
  Future<String> setBudgetAllocation(SetBudgetAllocation input);
}

class RustEconomieCore implements EconomieCorePort {
  const RustEconomieCore(this.core);
  final EconomieCore core;

  @override
  Future<List<Account>> accounts() => core.accounts();

  @override
  Future<AccountSummary> accountSummary() => core.accountSummary();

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
  Future<String> createAccount(NewAccount input) => core.createAccount(input: input);

  @override
  Future<String> createCategory(NewCategory input) => core.createCategory(input: input);

  @override
  Future<String> createRecurringRule(NewRecurringRule input) =>
      core.createRecurringRule(input: input);

  @override
  Future<String> setBudgetAllocation(SetBudgetAllocation input) =>
      core.setBudgetAllocation(input: input);
}
