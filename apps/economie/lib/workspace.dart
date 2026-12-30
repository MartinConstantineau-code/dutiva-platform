// The product state the shell renders. Wave R1 scaffolding only reads the
// already-owned exact ledger; entry, management and intelligence slices add
// their own narrow methods rather than moving rules into Flutter.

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
  AccountSummary? summary;

  Future<void> reload() async {
    final nextAccounts = await core.accounts();
    final nextSummary = await core.accountSummary();
    accounts = nextAccounts;
    summary = nextSummary;
    notifyListeners();
  }
}
