// The product state the shell renders. Screens read the core's exact records
// through this one reload point; they never calculate ledger rules locally.

import 'package:dutiva_bridge/economie.dart';
import 'package:material_ui/material_ui.dart';

import 'core_port.dart';

class Workspace extends ChangeNotifier {
  Workspace._(this.core);

  /// Opens the workspace and reads the records the shell needs now.
  static Future<Workspace> open(EconomieCorePort core) async {
    final workspace = Workspace._(core);
    await workspace.reload();
    return workspace;
  }

  final EconomieCorePort core;
  List<Account> accounts = const [];
  List<Category> categories = const [];
  List<TransactionRow> recentTransactions = const [];
  AccountSummary? summary;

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
  List<Category> get manageableActiveCategories => [
    for (final category in activeCategories)
      if (category.semanticKey == null) category,
  ];
  List<Category> get manageableArchivedCategories => [
    for (final category in archivedCategories)
      if (category.semanticKey == null) category,
  ];

  Account? accountById(String? id) =>
      id == null ? null : accounts.where((account) => account.id == id).firstOrNull;
  Category? categoryById(String? id) =>
      id == null ? null : categories.where((category) => category.id == id).firstOrNull;

  Future<void> reload() async {
    final nextAccounts = await core.accountsVisible(ArchiveVisibility.all);
    final nextCategories = await core.categoriesVisible(ArchiveVisibility.all);
    final nextTransactions = await core.recentTransactions(30);
    final nextSummary = await core.accountSummary();
    accounts = nextAccounts;
    categories = nextCategories;
    recentTransactions = nextTransactions;
    summary = nextSummary;
    notifyListeners();
  }
}
