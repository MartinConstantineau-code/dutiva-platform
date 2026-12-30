// Shared labels and exact calendar helpers for Économie's ledger screens.

import 'package:dutiva_bridge/economie.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:dutiva_l10n/economie.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

Msg entryTypeText(EntryType type) => switch (type) {
  EntryType.expense => EconomieCommon.expense,
  EntryType.refund => EconomieCommon.refund,
  EntryType.income => EconomieCommon.income,
  EntryType.transfer => EconomieCommon.transfer,
};

Msg moodText(MoodTag mood) => switch (mood) {
  MoodTag.planned => EconomieCommon.moodPlanned,
  MoodTag.essential => EconomieCommon.moodEssential,
  MoodTag.treat => EconomieCommon.moodTreat,
  MoodTag.impulse => EconomieCommon.moodImpulse,
};

Msg accountTypeText(AccountType type) => switch (type) {
  AccountType.chequing => EconomieCommon.typeChequing,
  AccountType.creditCard => EconomieCommon.typeCreditCard,
  AccountType.savings => EconomieCommon.typeSavings,
  AccountType.cash => EconomieCommon.typeCash,
};

String categoryLabel(BuildContext context, Category category) {
  if (category.name case final name?) return name;
  if (category.semanticKey == 'uncategorized') return context.t(EconomieCommon.uncategorized);
  return category.semanticKey ?? category.id;
}

IconData categoryIcon(String key) => switch (key) {
  'home' => LucideIcons.house,
  'groceries' => LucideIcons.shoppingBasket,
  'sparkles' => LucideIcons.sparkles,
  'heart' => LucideIcons.heart,
  'umbrella' => LucideIcons.umbrella,
  _ => LucideIcons.tag,
};

String isoDate(DateTime date) =>
    '${date.year.toString().padLeft(4, '0')}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';

DateTime? parseIsoDate(String text) {
  final parts = text.split('-');
  if (parts.length != 3) return null;
  return DateTime(int.parse(parts[0]), int.parse(parts[1]), int.parse(parts[2]));
}

String displayDate(BuildContext context, String iso) {
  final date = parseIsoDate(iso);
  return date == null ? iso : MaterialLocalizations.of(context).formatShortDate(date);
}
