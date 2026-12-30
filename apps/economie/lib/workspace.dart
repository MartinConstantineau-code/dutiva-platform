// The product state the shell renders. Screens read the core's exact records
// through this one reload point; they never calculate ledger rules locally.

import 'package:dutiva_bridge/economie.dart';
import 'package:material_ui/material_ui.dart';

import 'core_port.dart';
import 'operation.dart';

int _compareCategoryNames(Category a, Category b) {
  final byName = (a.name ?? '').toLowerCase().compareTo((b.name ?? '').toLowerCase());
  return byName != 0 ? byName : a.id.compareTo(b.id);
}

class Workspace extends ChangeNotifier {
  Workspace._(this.core, this.vaultGeneration);

  /// Opens the workspace and reads the records the shell needs now.
  static Future<Workspace> open(EconomieCorePort core, {int vaultGeneration = 0}) async {
    final workspace = Workspace._(core, vaultGeneration);
    await workspace.reload();
    return workspace;
  }

  EconomieCorePort core;
  int vaultGeneration;
  List<Account> accounts = const [];
  List<Category> categories = const [];
  List<TransactionRow> recentTransactions = const [];
  List<BudgetMonthRow> budgetRows = const [];
  List<RecurringRuleRow> recurringRules = const [];
  List<RecurringReviewItem> recurringReviewItems = const [];
  AccountSummary? summary;
  AiSettingsReport? aiSettings;
  int revision = 0;
  String? todayIso;
  String? currentMonth;

  List<Account> get activeAccounts => [
    for (final account in accounts)
      if (account.archivedAtMs == null) account,
  ];
  List<Account> get archivedAccounts => [
    for (final account in accounts)
      if (account.archivedAtMs != null) account,
  ];
  List<Category> get activeCategories => [
    for (final category in categories)
      if (category.archivedAtMs == null) category,
  ];
  List<Category> get archivedCategories => [
    for (final category in categories)
      if (category.archivedAtMs != null) category,
  ];
  List<Category> get manageableActiveCategories {
    final rows = [
      for (final category in activeCategories)
        if (category.semanticKey == null) category,
    ];
    rows.sort(_compareCategoryNames);
    return rows;
  }

  List<Category> get manageableArchivedCategories {
    final rows = [
      for (final category in archivedCategories)
        if (category.semanticKey == null) category,
    ];
    rows.sort(_compareCategoryNames);
    return rows;
  }

  Account? accountById(String? id) =>
      id == null ? null : accounts.where((account) => account.id == id).firstOrNull;
  Category? categoryById(String? id) =>
      id == null ? null : categories.where((category) => category.id == id).firstOrNull;
  BudgetMonthRow? budgetByCategoryId(String? id) =>
      id == null ? null : budgetRows.where((row) => row.categoryId == id).firstOrNull;
  RecurringRuleRow? recurringRuleById(String? id) =>
      id == null ? null : recurringRules.where((rule) => rule.id == id).firstOrNull;

  List<RecurringRuleRow> get activeRecurringRules => [
    for (final rule in recurringRules)
      if (rule.archivedAtMs == null) rule,
  ];
  List<RecurringRuleRow> get archivedRecurringRules => [
    for (final rule in recurringRules)
      if (rule.archivedAtMs != null) rule,
  ];
  List<RecurringRuleRow> get dueRecurringRules {
    final today = todayIso;
    if (today == null) return const [];
    return [
      for (final rule in activeRecurringRules)
        if (rule.active && rule.nextDueOn.compareTo(today) <= 0) rule,
    ];
  }

  Future<void> replaceCore(EconomieCorePort next, {required int vaultGeneration}) async {
    core = next;
    this.vaultGeneration = vaultGeneration;
    await reload();
  }

  Future<void> reload() async {
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    final timezone = await core.deviceTimezone();
    String? nextToday;
    String? nextMonth;
    if (timezone != null && timezone.isNotEmpty) {
      nextToday = await core.civilDate(nowMs, timezone);
      nextMonth = nextToday.substring(0, 7);
      final beforeAutomation = await core.recurringRulesVisible(ArchiveVisibility.all);
      final hasDueAutomation = beforeAutomation.any(
        (rule) =>
            rule.archivedAtMs == null &&
            rule.active &&
            rule.automationEnabled &&
            rule.nextDueOn.compareTo(nextToday!) <= 0,
      );
      if (hasDueAutomation) {
        await core.processDueRecurring(
          ProcessDueRecurring(operationId: newOperationId(), nowMs: nowMs, timezone: timezone),
        );
      }
    }
    final nextAccounts = await core.accountsVisible(ArchiveVisibility.all);
    final nextCategories = await core.categoriesVisible(ArchiveVisibility.all);
    final nextTransactions = await core.recentTransactions(30);
    final nextSummary = await core.accountSummary();
    final nextBudgetRows = nextMonth == null
        ? const <BudgetMonthRow>[]
        : await core.budgetMonth(nextMonth, 'CAD');
    final nextRecurringRules = await core.recurringRulesVisible(ArchiveVisibility.all);
    final nextRecurringReviewItems = await core.recurringReviewItems();
    final nextAiSettings = await core.aiSettings();
    accounts = nextAccounts;
    categories = nextCategories;
    recentTransactions = nextTransactions;
    summary = nextSummary;
    budgetRows = nextBudgetRows;
    recurringRules = nextRecurringRules;
    recurringReviewItems = nextRecurringReviewItems;
    aiSettings = nextAiSettings;
    todayIso = nextToday;
    currentMonth = nextMonth;
    revision += 1;
    notifyListeners();
  }
}
