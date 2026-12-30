// Économie's thin-client seam: every screen speaks to this small port, while
// the Rust core owns the exact ledger rules behind it.

import 'package:dutiva_bridge/economie.dart';

abstract interface class EconomieCorePort {
  Future<List<Account>> accounts();
  Future<AccountSummary> accountSummary();
}

/// The real product binding over the generated Flutter Rust Bridge surface.
class RustEconomieCore implements EconomieCorePort {
  const RustEconomieCore(this.core);

  final EconomieCore core;

  @override
  Future<List<Account>> accounts() => core.accounts();

  @override
  Future<AccountSummary> accountSummary() => core.accountSummary();
}
