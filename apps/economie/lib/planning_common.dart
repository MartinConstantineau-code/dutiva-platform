// Shared wording and validation helpers for Économie's planning surfaces.

import 'package:dutiva_bridge/economie.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:dutiva_l10n/economie.dart';
import 'package:material_ui/material_ui.dart';

import 'ui.dart';

Msg cadenceText(Cadence cadence) => switch (cadence) {
  Cadence.weekly => EconomieCommon.cadenceWeekly,
  Cadence.biweekly => EconomieCommon.cadenceBiweekly,
  Cadence.semiMonthly => EconomieCommon.cadenceSemiMonthly,
  Cadence.monthly => EconomieCommon.cadenceMonthly,
};

bool validMonth(String text) {
  final match = RegExp(r'^(\d{4})-(\d{2})$').firstMatch(text);
  if (match == null) return false;
  final month = int.parse(match.group(2)!);
  return month >= 1 && month <= 12;
}

String budgetStatus(BuildContext context, BudgetMonthRow? row, String currency) {
  if (row == null || !row.allocationPresent) return context.t(EconomieCommon.noBudgetRow);
  final limit = row.allocationMinor;
  if (limit == null) return context.t(EconomieCommon.noMonthlyLimit);
  if (limit == 0) return context.t(EconomieCommon.explicitZeroLimit);
  return context.tf(EconomieCommon.budgetUsedOf, {
    'used': moneyText(context, row.netUseMinor, currency),
    'limit': moneyText(context, limit, currency),
  });
}
