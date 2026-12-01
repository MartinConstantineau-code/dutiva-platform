// A check-up's structure in words (the web's src/i18n/thesis.ts): each
// finding as a fix-it line, how a business check is measured, the
// normal drop and the next review. The core decides what's left to
// finish; these only say it.

import 'package:dutiva_bridge/dutiva_bridge.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:dutiva_l10n/invest.dart';
import 'package:material_ui/material_ui.dart';

/// One finding as its fix-it line, with the count it carries.
String findingText(BuildContext context, ThesisFinding f) {
  final m = InvestThesis.finding[f.id];
  if (m == null) return f.id;
  return context.tf(m, {'n': '${f.count ?? 0}'});
}

/// A number as the reader writes it: `0.5` / `0,5`.
String _number(BuildContext context, String n) =>
    context.isFrench && double.tryParse(n) != null ? n.replaceAll('.', ',') : n;

/// A level's unit: the saved one, else a `%` the check's own words write
/// after that number ("below 47%"): "below 47" alone reads as nothing.
String _levelUnit(BusinessCheck c) {
  final u = c.unit?.trim() ?? '';
  if (u.isNotEmpty) return u;
  final n = RegExp.escape(c.threshold ?? '');
  final words = '${c.ownLabel ?? ''} ${c.question}';
  return RegExp('(^|[^\\d.])$n\\s?%').hasMatch(words) ? '%' : '';
}

/// "Gross margin below 47% · 2 quarters in a row · Results report"; ''
/// when the check has no measure.
String triggerDetail(BuildContext context, BusinessCheck c) {
  final parts = <String>[];
  final metric = c.metric?.trim() ?? '';
  if (metric.isNotEmpty) {
    final op = InvestThesis.operators[c.operator_ ?? ''];
    final x = c.threshold?.trim() ?? '';
    var level = '';
    if (op != null && x.isNotEmpty) {
      final unit = _levelUnit(c);
      final shown = unit == '%'
          ? formatPct(x, french: context.isFrench)
          : unit.isEmpty
          ? _number(context, x)
          : '${_number(context, x)} $unit';
      level = ' ${context.t(op)} $shown';
    }
    parts.add('$metric$level');
  }
  final p = c.persistence;
  if (p != null && p != 'single_event') {
    parts.add(context.t(InvestThesis.persistence[p] ?? Msg(p, p)));
  }
  if (c.source case final s?) parts.add(context.t(InvestThesis.source[s] ?? Msg(s, s)));
  return parts.join(' · ');
}

/// "20–35% from a high" / "20 à 35 % depuis un sommet".
String drawdownText(BuildContext context, int min, int max) =>
    context.tf(InvestThesis.drawdownValue, {'min': '$min', 'max': '$max'});

/// When the next review is, and who gave its day; null when unset.
String? reviewText(BuildContext context, Checkup c) {
  final kind = c.reviewKind;
  if (kind == null) return null;
  final parts = [context.t(InvestThesis.reviewKind[kind] ?? Msg(kind, kind))];
  if (c.reviewDate case final d?) {
    var day = formatDay(d.length >= 10 ? d.substring(0, 10) : d, french: context.isFrench);
    if (c.reviewFrom == 'market') {
      final from = c.reviewEstimate ? InvestThesis.reviewExpected : InvestThesis.reviewConfirmed;
      day = '$day (${context.t(from)})';
    }
    parts.add(day);
  }
  return parts.join(' · ');
}
