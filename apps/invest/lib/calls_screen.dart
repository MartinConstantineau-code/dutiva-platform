// Invest's calls (ADR-0036): the server's stance, levels and reasons, and
// the measured track record. The app renders the core's copy; it never
// computes a call here.

import 'package:dutiva_bridge/invest.dart';
import 'package:dutiva_design/dutiva_design.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:dutiva_l10n/invest.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import 'amounts.dart';
import 'book.dart';
import 'calibration_report.dart';
import 'failures.dart';

InvestCall? callFor(Book book, String assetClass, String symbol) {
  for (final c in book.calls?.current ?? const <InvestCall>[]) {
    if (c.assetClass == assetClass && c.symbol == symbol) return c;
  }
  return null;
}

Msg stanceMsg(String stance) => investCallStance(stance);

String _money(BuildContext context, String? amount, String currency) =>
    amount == null ? '—' : formatMoney(amount, currency, french: context.isFrench);

/// Today's compact card: the few live calls, opening the full track record.
class CallsTodayCard extends StatelessWidget {
  const CallsTodayCard({super.key, required this.book});
  final Book book;

  @override
  Widget build(BuildContext context) {
    final calls = book.calls?.current ?? const <InvestCall>[];
    // An empty read is also what the external tier gets: it must see
    // nothing new, so there is no empty-state card on Today.
    if (calls.isEmpty) return const SizedBox.shrink();
    final t = DutivaTokens.of(context);
    return Card(
      key: const ValueKey('today-calls'),
      margin: const EdgeInsets.only(bottom: Space.lg),
      child: InkWell(
        borderRadius: BorderRadius.circular(Radii.panel),
        onTap: () =>
            Navigator.of(context)
                .push(MaterialPageRoute<void>(builder: (_) => CallsScreen(book: book))),
        child: Padding(
          padding: const EdgeInsets.all(Space.lg),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(LucideIcons.compass, size: 18, color: t.signal),
                  const SizedBox(width: Space.sm),
                  Expanded(
                    child: Text(
                      context.t(InvestCallCopy.thisWeek),
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                  ),
                  Icon(LucideIcons.chevronRight, size: 18, color: t.text3),
                ],
              ),
              const SizedBox(height: Space.sm),
              for (final c in calls.take(3)) ...[
                const SizedBox(height: Space.xs),
                Row(
                  children: [
                    Expanded(
                      child: Text(c.symbol, style: const TextStyle(fontWeight: FontWeight.w600)),
                    ),
                    Text(
                      context.t(stanceMsg(c.stance)),
                      style: TextStyle(color: t.text2, fontWeight: FontWeight.w600),
                    ),
                  ],
                ),
              ],
              const SizedBox(height: Space.sm),
              Text(
                context.t(InvestCallCopy.serverLine),
                style: TextStyle(color: t.text2, fontSize: TypeScale.bodySmall),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The full calls surface: live calls first, then the measured record.
class CallsScreen extends StatelessWidget {
  const CallsScreen({super.key, required this.book, this.focusSymbol});
  final Book book;
  final String? focusSymbol;

  @override
  Widget build(BuildContext context) {
    final t = DutivaTokens.of(context);
    final calls = book.calls?.current ?? const <InvestCall>[];
    final scores = book.calls?.scores ?? const <InvestCallScore>[];
    final ordered = [...calls]
      ..sort((a, b) {
        final focus = focusSymbol;
        if (focus != null && a.symbol != b.symbol) {
          if (a.symbol == focus) return -1;
          if (b.symbol == focus) return 1;
        }
        return b.issuedAt.compareTo(a.issuedAt);
      });
    return Scaffold(
      appBar: AppBar(title: Text(context.t(InvestCallCopy.title))),
      body: ListView(
        padding: const EdgeInsets.all(Space.lg),
        children: [
          Text(
            context.t(InvestCallCopy.serverLine),
            style: TextStyle(color: t.text2, fontSize: TypeScale.bodySmall),
          ),
          const SizedBox(height: Space.md),
          Wrap(
            spacing: Space.sm,
            runSpacing: Space.sm,
            children: [
              FilledButton.tonalIcon(
                key: const ValueKey('ask-invest-ideas'),
                onPressed: () => _askIdeas(context, book),
                icon: const Icon(LucideIcons.sparkles, size: 18),
                label: Text(context.t(InvestCallCopy.askIdeas)),
              ),
              OutlinedButton.icon(
                key: const ValueKey('edit-invest-idea-themes'),
                onPressed: () => _editThemes(context, book),
                icon: const Icon(LucideIcons.pencil, size: 18),
                label: Text(context.t(InvestCallCopy.editThemes)),
              ),
            ],
          ),
          const SizedBox(height: Space.lg),
          if (ordered.isEmpty)
            _Empty()
          else
            for (final c in ordered) _CallCard(book: book, call: c),
          CalibrationReportCard(reportJson: book.calls?.calibrationReportJson),
          const SizedBox(height: Space.lg),
          Text(
            context.t(InvestCallCopy.trackRecord),
            style: const TextStyle(fontSize: TypeScale.title, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: Space.sm),
          if (scores.isEmpty)
            Text(context.t(InvestCallCopy.noScore), style: TextStyle(color: t.text2))
          else ...[
            _ScoreTotals(scores: scores),
            for (final s in scores.take(30)) _ScoreRow(score: s),
          ],
        ],
      ),
    );
  }
}

Future<void> _askIdeas(BuildContext context, Book book) async {
  final messenger = ScaffoldMessenger.of(context);
  try {
    await book.requestInvestIdeas();
    if (!context.mounted) return;
    messenger.showSnackBar(SnackBar(content: Text(context.t(InvestCallCopy.ideasAsked))));
  } on Failure catch (f) {
    if (!context.mounted) return;
    messenger.showSnackBar(SnackBar(content: Text(context.t(failureMessage(f)))));
  }
}

Future<void> _editThemes(BuildContext context, Book book) async {
  final controller = TextEditingController(text: (book.calls?.ideaThemes ?? const []).join('\n'));
  final themes = await showDialog<List<String>>(
    context: context,
    animationStyle: motionStyle(context),
    builder: (dialogContext) => AlertDialog(
      title: Text(dialogContext.t(InvestCallCopy.themes)),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            dialogContext.t(InvestCallCopy.themesHelp),
            style: TextStyle(
              color: DutivaTokens.of(dialogContext).text2,
              fontSize: TypeScale.bodySmall,
            ),
          ),
          const SizedBox(height: Space.md),
          TextField(
            key: const ValueKey('invest-idea-themes-field'),
            controller: controller,
            minLines: 4,
            maxLines: 8,
            decoration: const InputDecoration(border: OutlineInputBorder()),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(dialogContext).pop(),
          child: Text(dialogContext.t(InvestCallCopy.cancel)),
        ),
        FilledButton(
          key: const ValueKey('save-invest-idea-themes'),
          onPressed: () {
            final themes = controller.text
                .split('\n')
                .map((x) => x.trim())
                .where((x) => x.isNotEmpty)
                .toList();
            if (themes.isEmpty || themes.length > 8 || themes.any((x) => x.length < 2)) {
              ScaffoldMessenger.of(dialogContext).showSnackBar(
                SnackBar(content: Text(dialogContext.t(InvestCallCopy.invalidThemes))),
              );
              return;
            }
            Navigator.of(dialogContext).pop(themes);
          },
          child: Text(dialogContext.t(InvestCallCopy.saveThemes)),
        ),
      ],
    ),
  );
  controller.dispose();
  if (themes == null || !context.mounted) return;
  final messenger = ScaffoldMessenger.of(context);
  try {
    await book.saveInvestIdeaThemes(themes);
  } on Failure catch (f) {
    if (!context.mounted) return;
    messenger.showSnackBar(SnackBar(content: Text(context.t(failureMessage(f)))));
  }
}

class _Empty extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final t = DutivaTokens.of(context);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(Space.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              context.t(InvestCallCopy.none),
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: Space.xs),
            Text(context.t(InvestCallCopy.noneBody), style: TextStyle(color: t.text2)),
          ],
        ),
      ),
    );
  }
}

class _CallCard extends StatelessWidget {
  const _CallCard({required this.book, required this.call});
  final Book book;
  final InvestCall call;

  @override
  Widget build(BuildContext context) {
    final t = DutivaTokens.of(context);
    final label = TextStyle(color: t.text3, fontSize: TypeScale.label);
    final body = TextStyle(color: t.text2, fontSize: TypeScale.bodySmall);
    final currency = call.placement.listingCurrency.isEmpty
        ? 'CAD'
        : call.placement.listingCurrency;
    final accountTypeKey = call.placement.accountType;
    final accountType = accountTypeKey == null ? null : investCallAccountType(accountTypeKey);
    return Card(
      key: ValueKey('call-${call.symbol}'),
      margin: const EdgeInsets.only(bottom: Space.md),
      child: Padding(
        padding: const EdgeInsets.all(Space.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    call.symbol,
                    style: const TextStyle(fontSize: TypeScale.title, fontWeight: FontWeight.w700),
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: Space.sm, vertical: 4),
                  decoration: BoxDecoration(
                    border: Border.all(color: t.lineStrong),
                    borderRadius: BorderRadius.circular(Radii.pill),
                  ),
                  child: Text(
                    context.t(stanceMsg(call.stance)),
                    style: TextStyle(color: t.text1, fontWeight: FontWeight.w700),
                  ),
                ),
              ],
            ),
            if (call.defaultsUsed) ...[
              const SizedBox(height: Space.xs),
              Text(context.t(InvestCallCopy.defaults), style: body),
            ],
            if (call.missing.isNotEmpty) ...[
              const SizedBox(height: Space.xs),
              Text(
                context.tf(InvestCallCopy.missing, {
                  'items': call.missing
                      .map((code) => context.t(investCallMissingLabel(code)))
                      .join(', '),
                }),
                style: TextStyle(color: t.warn, fontSize: TypeScale.bodySmall),
              ),
            ],
            const SizedBox(height: Space.md),
            Text(context.t(InvestCallCopy.reasons), style: label),
            for (final r in call.reasons.take(4))
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Text('• ${context.t(investCallReason(r.code))}', style: body),
              ),
            if (call.entry.isNotEmpty) ...[
              const SizedBox(height: Space.md),
              Text(context.t(InvestCallCopy.entry), style: label),
              for (final tr in call.entry)
                Padding(
                  padding: const EdgeInsets.only(top: 3),
                  child: Text(
                    context.tf(InvestCallCopy.trancheLine, {
                      'n': '${tr.n}',
                      'qty': tr.quantity ?? '—',
                      'level': _money(context, tr.level, currency),
                      'state': context.t(
                        tr.open ? InvestCallCopy.trancheOpen : InvestCallCopy.trancheWaiting,
                      ),
                    }),
                    style: body,
                  ),
                ),
            ],
            if (call.exit != null) ...[
              const SizedBox(height: Space.md),
              Text(context.t(InvestCallCopy.exitPlan), style: label),
              if (call.exit!.trailingLine != null)
                Text(
                  context.tf(InvestCallCopy.trailingLine, {
                    'price': _money(context, call.exit!.trailingLine, currency),
                  }),
                  style: body,
                ),
              if (call.exit!.trimAbovePct != null && call.exit!.trimToPct != null)
                Text(
                  context.tf(InvestCallCopy.trimLine, {
                    'above': formatPct(call.exit!.trimAbovePct!, french: context.isFrench),
                    'to': formatPct(call.exit!.trimToPct!, french: context.isFrench),
                  }),
                  style: body,
                ),
              if (call.exit!.reviewDate != null)
                Text(
                  context.tf(InvestCallCopy.reviewDate, {
                    'date': formatDay(call.exit!.reviewDate!, french: context.isFrench),
                  }),
                  style: body,
                ),
              if (call.exit!.tax != null) _TaxDetails(tax: call.exit!.tax!, book: book),
            ],
            const SizedBox(height: Space.md),
            Text(context.t(InvestCallCopy.size), style: label),
            if (call.size.budgetBase != null)
              Text(
                context.tf(InvestCallCopy.budget, {
                  'amount': shownMoney(context, book, call.size.budgetBase!, 'CAD'),
                }),
                style: body,
              ),
            if (call.size.sellQuantity != null)
              Text(
                context.tf(InvestCallCopy.sellQty, {'qty': call.size.sellQuantity!}),
                style: body,
              ),
            const SizedBox(height: Space.sm),
            Text(context.t(InvestCallCopy.account), style: label),
            Text(
              [
                if (accountType != null) context.t(accountType),
                if (call.placement.rule != null) call.placement.rule!,
                if (call.placement.conversion) context.t(InvestCallCopy.conversion),
                if (!call.placement.orderable) context.t(InvestCallCopy.notOrderable),
              ].join(' · '),
              style: body,
            ),
            if (call.benchmarkSymbol != null) ...[
              const SizedBox(height: Space.sm),
              Text(
                context.tf(InvestCallCopy.benchmark, {'symbol': call.benchmarkSymbol!}),
                style: label,
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _TaxDetails extends StatelessWidget {
  const _TaxDetails({required this.tax, required this.book});
  final CallTaxEstimate tax;
  final Book book;

  @override
  Widget build(BuildContext context) {
    final body = TextStyle(color: DutivaTokens.of(context).text2, fontSize: TypeScale.bodySmall);
    final useBase = tax.estimatedGainBase != null;
    final amount = tax.estimatedGainBase ?? tax.estimatedGainListing;
    final currency = useBase ? tax.baseCurrency : tax.listingCurrency;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (amount != null)
          Text(
            context.tf(InvestCallCopy.taxEstimate, {
              'amount': shownMoney(context, book, amount, currency),
            }),
            style: body,
          ),
        if (tax.superficialLossStart != null && tax.superficialLossEnd != null)
          Text(
            context.tf(InvestCallCopy.superficialLossWindow, {
              'start': formatDay(
                tax.superficialLossStart!,
                french: context.isFrench,
              ).replaceAll(' ', '\u00A0'),
              'end': formatDay(
                tax.superficialLossEnd!,
                french: context.isFrench,
              ).replaceAll(' ', '\u00A0'),
            }),
            style: body,
          ),
      ],
    );
  }
}

class _ScoreTotals extends StatelessWidget {
  const _ScoreTotals({required this.scores});
  final List<InvestCallScore> scores;

  double? _number(String? value) => value == null ? null : double.tryParse(value);

  Map<String, List<double>> _group(bool byRule) {
    final out = <String, List<double>>{};
    for (final score in scores) {
      final excess = _number(score.excessVsDoingNothingPct);
      if (excess == null) continue;
      final keys = byRule
          ? (score.reasons.isEmpty ? const ['unknown'] : score.reasons.toSet())
          : {score.stance};
      for (final key in keys) {
        out.putIfAbsent(key, () => []).add(excess);
      }
    }
    return out;
  }

  Iterable<Widget> _lines(BuildContext context, bool byRule) sync* {
    final groups = _group(byRule).entries.toList()
      ..sort((a, b) => b.value.length.compareTo(a.value.length));
    for (final group in groups.take(6)) {
      final average = group.value.reduce((a, b) => a + b) / group.value.length;
      final name = byRule
          ? context.t(investCallReason(group.key))
          : context.t(stanceMsg(group.key));
      yield Padding(
        padding: const EdgeInsets.only(top: 2),
        child: Text(
          context.tf(
            plural(group.value.length, InvestCallCopy.totalLineOne, InvestCallCopy.totalLine),
            {
              'name': name,
              'count': '${group.value.length}',
              'excess': formatPct(average.toString(), french: context.isFrench),
            },
          ),
          style: TextStyle(color: DutivaTokens.of(context).text2, fontSize: TypeScale.bodySmall),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = DutivaTokens.of(context);
    final label = TextStyle(color: t.text3, fontSize: TypeScale.label);
    return Card(
      margin: const EdgeInsets.only(bottom: Space.md),
      child: Padding(
        padding: const EdgeInsets.all(Space.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              context.t(InvestCallCopy.totals),
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: Space.xs),
            Text(context.t(InvestCallCopy.byStance), style: label),
            ..._lines(context, false),
            const SizedBox(height: Space.sm),
            Text(context.t(InvestCallCopy.byRule), style: label),
            ..._lines(context, true),
          ],
        ),
      ),
    );
  }
}

class _ScoreRow extends StatelessWidget {
  const _ScoreRow({required this.score});
  final InvestCallScore score;

  @override
  Widget build(BuildContext context) {
    final t = DutivaTokens.of(context);
    final french = context.isFrench;
    String pct(String? v) => v == null ? '—' : formatPct(v, french: french);
    return Card(
      margin: const EdgeInsets.only(bottom: Space.sm),
      child: Padding(
        padding: const EdgeInsets.all(Space.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(score.symbol, style: const TextStyle(fontWeight: FontWeight.w700)),
                ),
                Text(
                  context.tf(InvestCallCopy.horizon, {'n': '${score.horizonMonths}'}),
                  style: TextStyle(color: t.text2, fontSize: TypeScale.bodySmall),
                ),
              ],
            ),
            const SizedBox(height: Space.xs),
            Text(
              context.tf(InvestCallCopy.scoreLine, {
                'symbol': context.t(stanceMsg(score.stance)),
                'symbolReturn': pct(score.symbolReturnPct),
                'benchmarkReturn': pct(score.benchmarkReturnPct),
                'excess': pct(score.excessVsDoingNothingPct),
              }),
              style: TextStyle(color: t.text2, fontSize: TypeScale.bodySmall),
            ),
          ],
        ),
      ),
    );
  }
}
